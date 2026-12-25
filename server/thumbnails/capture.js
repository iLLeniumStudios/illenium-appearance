// Thumbnail capture studio, server side of the images (README "Clothing thumbnails", docs/capture-studio.md).
// server/thumbnails.lua owns the command and the routing bucket and opens a run with the export
// createThumbnailSession(src, settings) -> token. The client then has screenshot-basic post every frame over HTTP to
//   POST /<resource>/thumbs/upload?token=…&mode=…&gender=…&kind=…&id=…&drawable=…&texture=…[&baselineKey&canvas&collection&localIndex]
// (server/thumbnails/upload.js checks token, plan, size and type). Frames:
//   mode "baseline": the slot's frame without the piece (same ped, pose, camera, light, arms), kept per key;
//   mode "garment": a frame wearing the piece, difference-matted against its baseline, placed on the slot's canvas.
//     A piece that shows nothing is answered { retry: "empty" } on its first attempt (the client waits longer and
//     shoots again) and then recorded without an image ("empty" or "not_loaded"); a piece that reaches the frame's
//     border is answered { retry: "edge" } (the client shoots it from farther away) until the last framing step;
//   mode "skinkey": a piece worn on the head shot with another skin and eye colour just before its garment frame; what
//     differs between the two is face, not piece (image.js removeSkin);
//   mode "ped": hair and head overlays, kept on the head (key colour removed).
// Images go to thumbnails/<gender>/<kind>/<id>/<drawable>_<texture>.png and thumbnails/manifest.json lists them
// (server/thumbnails/manifest.js), merged with earlier runs. Answers are JSON { ok, error? } with CORS for the NUI page.
// Config.Thumbnails.publish mode "http": every image written is also uploaded to the media host by the server
// (server/thumbnails/publish.js) and its URL recorded in data/thumbnails.json; publishThumbnails uploads the images
// already on disk. A finished batch raises illenium-appearance:thumbnails:published for server/thumbnails.lua.
"use strict";

(() => {
    const fs = require("fs");
    const path = require("path");
    // The sibling modules publish themselves on globalThis; read them when used, not when this file loads, and say
    // which one is missing instead of failing on `undefined`.
    function module(name) {
        const found = globalThis[name];
        // FXServer caches a resource's file list until `refresh`: after an update that adds files, a plain restart
        // does not load them.
        if (!found) throw new Error(`illenium-appearance: ${name} is not loaded (after updating the resource run \`refresh\`, then restart it)`);
        return found;
    }
    const lazy = (name) => new Proxy({}, { get: (_, key) => module(name)[key] });
    const Image = lazy("IlleniumThumbnailImage");
    const Manifest = lazy("IlleniumThumbnailManifest");
    const Upload = lazy("IlleniumThumbnailUpload");
    const Arms = lazy("IlleniumArmsAnalysis");
    const Publish = lazy("IlleniumThumbnailPublish");
    const Companion = lazy("IlleniumThumbnailCompanion");
    const TOOL_WIDTH = 480; // arms and gloves frames are analysed at this width
    const MAX_GLOVE_FRAMES = 1024;

    const RESOURCE = GetCurrentResourceName();
    const ROOT = GetResourcePath(RESOURCE);
    const MANIFEST = path.join(ROOT, "thumbnails", "manifest.json");
    const PUBLISHED = path.join(ROOT, "data", "thumbnails.json");
    const MANIFEST_WRITE_EVERY = 25;
    const MAX_BASELINES = 512; // baseline frames kept per run as PNG (mostly backdrop: small)
    const DECODED_BASELINES = 4; // of which decoded (~25 MB each at 3840x1600)
    const SKIN_KEYS = 2; // skin-key frames kept decoded (the piece being shot, and its retry)

    const sessions = new Map(); // [token] = session (upload.js createSession)
    let manifest = null;
    let published = null; // data/thumbnails.json (publish.js)
    let publisher = null; // { signature, instance } of the target last used
    let publishRun = null; // the running publishThumbnails batch

    function loadManifest() {
        if (!manifest) {
            let text = "";
            try {
                text = fs.readFileSync(MANIFEST, "utf8");
            } catch {
                // no manifest yet
            }
            manifest = Manifest.parse(text);
        }
        return manifest;
    }

    function writeManifest(size) {
        const data = loadManifest();
        data.size = size;
        data.updated = Math.floor(Date.now() / 1000);
        fs.mkdirSync(path.dirname(MANIFEST), { recursive: true });
        fs.writeFileSync(MANIFEST, JSON.stringify(data));
    }

    function loadPublished() {
        if (!published) {
            let text = "";
            try {
                text = fs.readFileSync(PUBLISHED, "utf8");
            } catch {
                // nothing published yet
            }
            published = Publish.parse(text);
        }
        return published;
    }

    function savePublished(data) {
        fs.mkdirSync(path.dirname(PUBLISHED), { recursive: true });
        fs.writeFileSync(PUBLISHED, JSON.stringify(data));
    }

    // The layering step reads the undershirt images (texture 0) from disk (analyseUndershirts): kept with keepLocal false
    const keepLocalFor = (shot) => shot.kind === "component" && shot.id === 8 && shot.texture === 0;

    /**
     * The publisher of `publish` = { target, keepLocal } (server/thumbnails.lua; target: Thumbnails.PublishTarget), or
     * { error: "no_key" } when the target needs a key and its convar is empty. The key is read from the server convar
     * here and never leaves this file.
     */
    function publisherFor(publish) {
        const { target } = publish;
        const key = target.authConvar ? GetConvar(target.authConvar, "") : "";
        if (target.authConvar && !key) return { error: "no_key" };
        const signature = JSON.stringify(publish);
        if (publisher && publisher.signature === signature && publisher.key === key) return publisher;
        const instance = Publish.createPublisher({
            target,
            key,
            keepLocal: publish.keepLocal !== false,
            keepLocalFor,
            manifest: loadPublished(),
            fetch: (url, init) => fetch(url, init),
            sleep: (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
            read: (shot) => fs.promises.readFile(path.join(ROOT, Manifest.file(shot))).catch(() => null),
            removeLocal: (shot) => fs.rmSync(path.join(ROOT, Manifest.file(shot)), { force: true }),
            save: savePublished,
            log: (message) => console.log(`[illenium-appearance] ${message}`),
        });
        publisher = { signature, key, instance };
        return publisher;
    }

    // A piece whose image is gone: no published URL either (the host keeps the file)
    function forgetPublished(shot) {
        if (publisher) {
            publisher.instance.forget(shot);
        } else if (Publish.remove(loadPublished(), shot)) {
            savePublished(loadPublished());
        }
    }

    const hostOf = (target) => {
        try {
            return new URL(target.url).origin;
        } catch {
            return "?";
        }
    };

    function reportPublished(src, target, results, what) {
        const summary = Publish.summarize(results);
        console.log(`[illenium-appearance] Thumbnail publish to ${hostOf(target)} (${what}, player ${src}): ${summary.published} published, ${summary.unchanged} unchanged, ${summary.failed} failed${summary.missing ? `, ${summary.missing} not on disk` : ""}.`);
        emit("illenium-appearance:thumbnails:published", Number(src) || 0, summary);
        return summary;
    }

    /**
     * Uploads every image of thumbnails/manifest.json found on disk (called by server/thumbnails.lua for the studio's
     * Results action and `/appearancethumbs publish`): unchanged ones are skipped by hash. Returns { images } at once and
     * reports the outcome with illenium-appearance:thumbnails:published; { error: "running" | "no_key" } otherwise.
     */
    exports("publishThumbnails", (src, publish) => {
        if (publishRun) return { error: "running" };
        const current = publisherFor(publish);
        if (current.error) return current;
        const shots = [];
        for (const [gender, byKind] of Object.entries(loadManifest().items)) {
            for (const [kind, byId] of Object.entries(byKind ?? {})) {
                for (const [id, byDrawable] of Object.entries(byId ?? {})) {
                    for (const [drawable, entry] of Object.entries(byDrawable ?? {})) {
                        for (const texture of entry.t ?? []) shots.push({ gender, kind, id: Number(id), drawable: Number(drawable), texture });
                    }
                }
            }
        }
        publishRun = Promise.all(shots.map((shot) => current.instance.publish(shot)))
            .then((results) => reportPublished(src, publish.target, results, "existing images"))
            .finally(() => {
                publishRun = null;
            });
        return { images: shots.length };
    });

    /**
     * Writes the opt-in companion resource (companion.js) `name` next to this one from the captured images, called by
     * `appearancethumbs companion`. Returns { images, missing, path } or { error: "no_images" | "not_ours" }.
     */
    exports("writeThumbnailsCompanion", (name) => {
        const target = path.join(ROOT, "..", name);
        return { ...Companion.write(path.join(ROOT, "thumbnails"), target, loadManifest()), path: target };
    });

    exports("isPublishingThumbnails", () => publishRun !== null || (publisher?.instance.busy() ?? false));

    function findSession(src) {
        for (const session of sessions.values()) {
            if (session.src === String(src)) return session;
        }
    }

    // A run for player `src` (called by server/thumbnails.lua); returns the token only that player gets
    exports("createThumbnailSession", (src, settings) => {
        const session = Upload.createSession(sessions, String(src), settings, Date.now());
        if (settings.publish && settings.steps?.thumbnails) {
            const current = publisherFor(settings.publish);
            if (current.error) {
                console.log(`[illenium-appearance] Config.Thumbnails.publish: the convar ${settings.publish.target.authConvar} is empty (set it in server.cfg with \`set\`); this run's images stay in the resource only.`);
            } else {
                session.publisher = current.instance;
                session.publishing = [];
            }
        }
        return session.token;
    });

    /**
     * Post-processing of the images already written that needs no new frames: the "nothing worn" drawable 0 of masks,
     * bags, chains, armour and decals loses its image (earlier versions captured the bare head or neck for it) and is
     * recorded as empty. Returns how many pieces changed. Pieces that need new frames (tiny pieces enlarged, eyes beside
     * head pieces, cut-off coats) are fixed by capturing their slot again.
     */
    function reprocess(size) {
        const data = loadManifest();
        const shots = Manifest.nothingShots(data);
        for (const shot of shots) {
            fs.rmSync(path.join(ROOT, Manifest.file(shot)), { force: true });
            Manifest.recordEmpty(data, shot, "empty");
            forgetPublished(shot);
        }
        if (shots.length > 0) writeManifest(size ?? data.size);
        return shots.length;
    }
    exports("reprocessThumbnails", () => reprocess());

    let measuring = false;

    /**
     * Main colours of garment images captured before they were measured (`appearancethumbs colours`): read from the images
     * on disk a few at a time, so the server keeps running. Returns { images } at once and raises
     * illenium-appearance:thumbnails:measured (measured, missing) when done; { error: "running" } while one runs.
     */
    exports("measureThumbnailColours", () => {
        if (measuring) return { error: "running" };
        const data = loadManifest();
        const pieces = Manifest.uncoloured(data);
        const total = pieces.length;
        let measured = 0;
        measuring = true;
        const step = () => {
            for (const { entry, shot } of pieces.splice(0, 5)) {
                try {
                    Manifest.setColour(entry, shot.texture, Image.mainColour(Image.decodePng(fs.readFileSync(path.join(ROOT, Manifest.file(shot))))));
                    measured++;
                } catch {
                    // Published without a local copy, or damaged: no colour
                }
            }
            if (pieces.length > 0) {
                setTimeout(step, 0);
                return;
            }
            measuring = false;
            if (measured > 0) writeManifest(data.size);
            emit("illenium-appearance:thumbnails:measured", measured, total - measured);
        };
        setTimeout(step, 0);
        return { images: total };
    });

    // A garment texture recorded without an image, re-marked by staff (server/thumbnails.lua review): "confirmed" = it
    // really shows nothing. Returns whether the piece was found.
    exports("markThumbnail", (gender, kind, id, drawable, texture, reason) => {
        const shot = Manifest.validShot({ mode: "garment", baselineKey: "x", gender, kind, id, drawable, texture });
        const data = loadManifest();
        const entry = shot && data.items[gender]?.[kind]?.[String(id)]?.[String(drawable)];
        if (!entry?.x || !Object.hasOwn(entry.x, String(texture)) || !["confirmed", "empty", "not_loaded"].includes(reason)) return false;
        entry.x[String(texture)] = reason;
        writeManifest(data.size);
        return true;
    });

    function endSession(src) {
        const session = findSession(src);
        if (!session) return;
        sessions.delete(session.token);
        if (!session.steps.thumbnails) return;
        reprocess(session.settings.size);
        if (session.written > 0 || session.empty.length > 0) writeManifest(session.settings.size);
        console.log(`[illenium-appearance] Thumbnail capture by player ${src}: ${session.written} images written, ${session.empty.length} pieces without an image, ${session.failed} failed. Restart the resource so FiveM serves the new images.`);
        if (session.empty.length > 0) {
            console.log(`[illenium-appearance] Pieces recorded without an image (empty: the drawable shows nothing; not_loaded: it never streamed in):\n  ${session.empty.join("\n  ")}`);
        }
        if (session.publisher && session.publishing.length > 0) {
            const target = session.publisher.target;
            Promise.all(session.publishing).then((results) => reportPublished(src, target, results, "captured images"));
        }
    }

    on("illenium-appearance:thumbnails:sessionEnd", endSession);
    on("playerDropped", () => endSession(global.source));

    // A baseline frame decoded, the most recently used ones kept decoded
    function getBaseline(session, key) {
        let image = session.decoded.get(key);
        if (image) {
            session.decoded.delete(key);
        } else {
            const png = session.baselines.get(key);
            if (!png) return null;
            image = Image.decodePng(png);
        }
        session.decoded.set(key, image);
        while (session.decoded.size > DECODED_BASELINES) session.decoded.delete(session.decoded.keys().next().value);
        return image;
    }

    function noteWrite(session) {
        if (++session.sinceManifest >= MANIFEST_WRITE_EVERY) {
            session.sinceManifest = 0;
            writeManifest(session.settings.size);
        }
    }

    function store(session, shot, output, scale, colour) {
        const file = path.join(ROOT, Manifest.file(shot));
        fs.mkdirSync(path.dirname(file), { recursive: true });
        fs.writeFileSync(file, output);
        Manifest.record(loadManifest(), shot, scale, colour);
        session.publishing?.push(session.publisher.publish(shot, output));
        session.seen.add(Upload.pieceKey(shot));
        session.written++;
        noteWrite(session);
    }

    // A piece that shows nothing: no image (an earlier run's image of it is removed), listed in the manifest and summary
    function storeEmpty(session, shot, reason) {
        fs.rmSync(path.join(ROOT, Manifest.file(shot)), { force: true });
        Manifest.recordEmpty(loadManifest(), shot, reason);
        forgetPublished(shot);
        session.seen.add(Upload.pieceKey(shot));
        session.empty.push(`${shot.gender} ${shot.kind} ${shot.id}/${shot.drawable}_${shot.texture} ${reason}`);
        noteWrite(session);
    }

    // { status, error?, retry?, empty? } for an admitted shot and its image
    function processShot(session, shot, image, type) {
        if (type !== "png") return { status: 415, error: "png_only" };
        const { settings } = session;
        if (shot.mode === "baseline") {
            Image.decodePng(image); // refuse a broken frame now, not at its first piece
            session.baselines.delete(shot.baselineKey);
            session.baselines.set(shot.baselineKey, Buffer.from(image));
            session.decoded.delete(shot.baselineKey);
            while (session.baselines.size > MAX_BASELINES) session.baselines.delete(session.baselines.keys().next().value);
            return { status: 200 };
        }
        if (shot.mode === "skinkey") {
            // Kept for the piece's frame that follows (the client waits for this answer before shooting it)
            const keys = (session.skinKeys ??= new Map());
            keys.delete(Upload.pieceKey(shot));
            keys.set(Upload.pieceKey(shot), Image.decodePng(image));
            while (keys.size > SKIN_KEYS) keys.delete(keys.keys().next().value);
            return { status: 200 };
        }
        if (session.seen.has(Upload.pieceKey(shot))) return { status: 409, error: "duplicate" };
        if (shot.mode === "garment") {
            const baseline = getBaseline(session, shot.baselineKey);
            if (!baseline) return { status: 409, error: "no_baseline" };
            const maxSteps = settings.reframe.steps;
            if (Manifest.isNothing(shot.kind, shot.id, shot.drawable)) {
                storeEmpty(session, shot, "empty");
                return { status: 200, empty: "empty" };
            }
            const result = Image.processGarment(baseline, image, {
                size: settings.size,
                canvas: shot.canvas ?? 0.6,
                zoom: settings.reframe.factor ** Math.min(shot.step, maxSteps),
                threshold: settings.threshold,
                open: settings.open,
                feather: settings.feather,
                neck: shot.neck,
                head: shot.head,
                skinKey: session.skinKeys?.get(Upload.pieceKey(shot)),
                skinKeyThreshold: settings.skinKeyThreshold,
                minArea: settings.minArea,
                minExtent: settings.minExtent,
                allowEdge: shot.step >= maxSteps,
            });
            if (result.status === "empty") {
                if (shot.attempt < 2) return { status: 200, retry: "empty" };
                const reason = shot.loaded ? "empty" : "not_loaded";
                storeEmpty(session, shot, reason);
                return { status: 200, empty: reason };
            }
            if (result.status === "edge") return { status: 200, retry: "edge" };
            store(session, shot, result.png, result.scale, result.colour);
            return { status: 200 };
        }
        const output = Image.processShot(image, { key: settings.keyColor, size: settings.size, tolerance: 90, softness: 60 });
        if (!output) return { status: 422, error: "empty" };
        store(session, shot, output);
        return { status: 200 };
    }

    // { status, error?, score? } for a frame of the arms or gloves step (server/thumbnails/arms.js)
    function processTool(session, shot, png, type) {
        if (type !== "png") return { status: 415, error: "png_only" };
        const image = Arms.downsample(Image.decodePng(png), TOOL_WIDTH);
        const { arms, gloves, layering } = session;
        switch (shot.mode) {
            case "layerbase":
                layering.base[shot.gender] = image;
                return { status: 200 };
            case "layernone":
                layering.top = { gender: shot.gender, top: shot.top, none: image, probe: null, layer: null };
                return { status: 200 };
            case "layerprobe":
            case "layerpair": {
                const current = layering.top;
                const base = layering.base[shot.gender];
                if (!base || !current || current.gender !== shot.gender || current.top !== shot.top) return { status: 409, error: "no_baseline" };
                if (shot.mode === "layerprobe") {
                    if (shot.probe === 1) {
                        current.probe = image;
                        return { status: 200 };
                    }
                    if (!current.probe) return { status: 409, error: "no_baseline" };
                    current.layer = Arms.classifyLayering({ base, none: current.none, a: current.probe, b: image }, { closedBelow: session.settings.closedBelow });
                    if (!current.layer) return { status: 422, error: "no_top" };
                    const { mode, confidence, visible } = current.layer;
                    return { status: 200, layer: { mode, confidence, visible } };
                }
                if (!current.layer) return { status: 409, error: "no_baseline" };
                return { status: 200, clip: Arms.layeringClip({ none: current.none, pair: image, layer: current.layer }) };
            }
            case "armsbase":
                arms.base[shot.gender] = image;
                return { status: 200 };
            case "armstop":
                arms.top = { gender: shot.gender, top: shot.top, image };
                return { status: 200 };
            case "armscand": {
                const bare = arms.base[shot.gender];
                if (!bare || !arms.top || arms.top.gender !== shot.gender || arms.top.top !== shot.top) return { status: 409, error: "no_baseline" };
                const score = Arms.scoreArms({ bare, top: arms.top.image, candidate: image });
                if (!score) return { status: 422, error: "no_top" };
                return { status: 200, score };
            }
            case "glovebase":
                gloves.base[shot.gender] = image;
                gloves.frames[shot.gender] = new Map();
                return { status: 200 };
            default: {
                const frames = gloves.frames[shot.gender];
                if (!frames) return { status: 409, error: "no_baseline" };
                if (frames.size >= MAX_GLOVE_FRAMES && !frames.has(shot.arms)) return { status: 429, error: "limit" };
                frames.set(shot.arms, image);
                return { status: 200 };
            }
        }
    }

    // Undershirt families and the layering step's probe undershirts, from the captured undershirt images (component 8,
    // texture 0, slot scale) of `gender` (called by server/thumbnails.lua): { families, review, probes } (probes null
    // when no family has two members); { error } without images
    exports("analyseUndershirts", (gender, options) => {
        const slot = loadManifest().items[gender]?.component?.["8"];
        const none = options?.none;
        const items = [];
        for (const [key, entry] of Object.entries(slot ?? {})) {
            const drawable = Number(key);
            if (drawable === none || !entry.t?.includes(0) || entry.s) continue;
            try {
                const png = fs.readFileSync(path.join(ROOT, Manifest.file({ gender, kind: "component", id: 8, drawable, texture: 0 })));
                items.push({ drawable, image: Image.decodePng(png) });
            } catch {
                // image missing on disk: left out
            }
        }
        if (items.length < 2) return { error: "no_images" };
        const grouped = Arms.groupUndershirts(items, { iou: options?.iou ?? 0.85 });
        return { families: grouped.families, review: grouped.review, probes: Arms.chooseProbes(items, grouped.families) };
    });

    // Glove styles of the frames player `src`'s run sent for `gender` (called by server/thumbnails.lua once the client
    // sent them all): { shapes, styles, review, skipped } or { error }
    exports("analyseGloves", (src, gender, options) => {
        const session = findSession(src);
        const base = session?.gloves.base[gender];
        const frames = session?.gloves.frames[gender];
        if (!base || !frames) return { error: "no_frames" };
        const list = [...frames].map(([drawable, image]) => ({ drawable, image }));
        const result = Arms.groupGloves(base, list, options || {});
        session.gloves.frames[gender] = new Map();
        return result;
    });

    const CORS = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Methods": "POST, OPTIONS", "Access-Control-Allow-Headers": "Content-Type, X-Illenium-Token" };

    SetHttpHandler((req, res) => {
        const reply = (status, error, extra) => {
            res.writeHead(status, { ...CORS, "Content-Type": "application/json" });
            res.send(JSON.stringify(error ? { ok: false, error } : { ok: true, ...extra }));
        };
        if (req.method === "OPTIONS") {
            res.writeHead(204, CORS);
            res.send("");
            return;
        }
        const admitted = Upload.admit(sessions, { method: req.method, path: req.path, headers: req.headers }, Date.now());
        if (admitted.error) {
            reply(admitted.status, admitted.error);
            return;
        }
        const { session, shot } = admitted;
        req.setDataHandler((data) => {
            let result;
            try {
                const read = Upload.readImage(Buffer.from(data), req.headers, session.settings.maxUploadBytes);
                const process = shot.tool ? processTool : processShot;
                result = read.error ? read : process(session, shot, read.image, read.type);
            } catch (error) {
                console.log(`[illenium-appearance] Thumbnail ${shot.mode} ${shot.baselineKey ?? `${shot.gender} ${shot.kind} ${shot.id}/${shot.drawable}`} failed: ${error.message}`);
                result = { status: 500, error: "processing" };
            }
            if (result.error && shot.mode !== "baseline") session.failed++;
            const extra = result.retry ? { retry: result.retry } : result.empty ? { empty: result.empty } : result.score ? { score: result.score }
                : result.layer ? { layer: result.layer } : result.clip !== undefined ? { clip: result.clip } : undefined;
            reply(result.status, result.error, extra);
        }, "binary");
    });
})();
