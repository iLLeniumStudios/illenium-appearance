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
//   mode "ped": hair and head overlays, kept on the head (key colour removed).
// Images go to thumbnails/<gender>/<kind>/<id>/<drawable>_<texture>.png and thumbnails/manifest.json lists them
// (server/thumbnails/manifest.js), merged with earlier runs. Answers are JSON { ok, error? } with CORS for the NUI page.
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

    const RESOURCE = GetCurrentResourceName();
    const ROOT = GetResourcePath(RESOURCE);
    const MANIFEST = path.join(ROOT, "thumbnails", "manifest.json");
    const MANIFEST_WRITE_EVERY = 25;
    const MAX_BASELINES = 512; // baseline frames kept per run as PNG (mostly backdrop: small)
    const DECODED_BASELINES = 4; // of which decoded (~25 MB each at 3840x1600)

    const sessions = new Map(); // [token] = session (upload.js createSession)
    let manifest = null;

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

    function findSession(src) {
        for (const session of sessions.values()) {
            if (session.src === String(src)) return session;
        }
    }

    // A run for player `src` (called by server/thumbnails.lua); returns the token only that player gets
    exports("createThumbnailSession", (src, settings) => {
        return Upload.createSession(sessions, String(src), settings, Date.now()).token;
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
        }
        if (shots.length > 0) writeManifest(size ?? data.size);
        return shots.length;
    }
    exports("reprocessThumbnails", () => reprocess());

    function endSession(src) {
        const session = findSession(src);
        if (!session) return;
        sessions.delete(session.token);
        reprocess(session.settings.size);
        if (session.written > 0 || session.empty.length > 0) writeManifest(session.settings.size);
        console.log(`[illenium-appearance] Thumbnail capture by player ${src}: ${session.written} images written, ${session.empty.length} pieces without an image, ${session.failed} failed. Restart the resource so FiveM serves the new images.`);
        if (session.empty.length > 0) {
            console.log(`[illenium-appearance] Pieces recorded without an image (empty: the drawable shows nothing; not_loaded: it never streamed in):\n  ${session.empty.join("\n  ")}`);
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

    function store(session, shot, output, scale) {
        const file = path.join(ROOT, Manifest.file(shot));
        fs.mkdirSync(path.dirname(file), { recursive: true });
        fs.writeFileSync(file, output);
        Manifest.record(loadManifest(), shot, scale);
        session.seen.add(Upload.pieceKey(shot));
        session.written++;
        noteWrite(session);
    }

    // A piece that shows nothing: no image (an earlier run's image of it is removed), listed in the manifest and summary
    function storeEmpty(session, shot, reason) {
        fs.rmSync(path.join(ROOT, Manifest.file(shot)), { force: true });
        Manifest.recordEmpty(loadManifest(), shot, reason);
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
            store(session, shot, result.png, result.scale);
            return { status: 200 };
        }
        const output = Image.processShot(image, { key: settings.keyColor, size: settings.size, tolerance: 90, softness: 60 });
        if (!output) return { status: 422, error: "empty" };
        store(session, shot, output);
        return { status: 200 };
    }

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
                result = read.error ? read : processShot(session, shot, read.image, read.type);
            } catch (error) {
                console.log(`[illenium-appearance] Thumbnail ${shot.mode} ${shot.baselineKey ?? `${shot.gender} ${shot.kind} ${shot.id}/${shot.drawable}`} failed: ${error.message}`);
                result = { status: 500, error: "processing" };
            }
            if (result.error && shot.mode !== "baseline") session.failed++;
            reply(result.status, result.error, result.retry ? { retry: result.retry } : result.empty ? { empty: result.empty } : undefined);
        }, "binary");
    });
})();
