// Thumbnail capture studio, server side of the images (README "Clothing thumbnails"). server/thumbnails.lua owns the
// command, the permission and the session (routing bucket); it announces sessions here with the local event
// illenium-appearance:thumbnails:session. Frames arrive as latent net events from the session's player only:
//   mode "baseline": the slot's frame without the piece (same ped, pose, camera, light, arms), kept in memory per key;
//   mode "garment": a frame wearing the piece, difference-matted against its baseline, placed on the slot's canvas;
//   mode "ped": hair and head overlays, kept on the head (key colour removed).
// Images go to thumbnails/<gender>/<kind>/<id>/<drawable>_<texture>.png and thumbnails/manifest.json lists them
// (server/thumbnails/manifest.js), merged with earlier sessions.
"use strict";

(() => {
    const fs = require("fs");
    const path = require("path");
    const Image = globalThis.IlleniumThumbnailImage;
    const Manifest = globalThis.IlleniumThumbnailManifest;

    const RESOURCE = GetCurrentResourceName();
    const ROOT = GetResourcePath(RESOURCE);
    const MANIFEST = path.join(ROOT, "thumbnails", "manifest.json");
    const MANIFEST_WRITE_EVERY = 25;
    const MAX_BASELINES = 512; // baseline frames kept per session as PNG (mostly backdrop: small)
    const DECODED_BASELINES = 4; // of which decoded (~8 MB each at 1080p)

    const sessions = new Map(); // [src] = { token, settings, written, failed, sinceManifest, baselines: Map }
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

    const clampCanvas = (value) => (typeof value === "number" && value >= 0.05 && value <= 1 ? value : 0.6);

    on("illenium-appearance:thumbnails:session", (src, token, settings) => {
        sessions.set(String(src), { token, settings, written: 0, failed: 0, sinceManifest: 0, baselines: new Map(), decoded: new Map() });
    });

    on("illenium-appearance:thumbnails:sessionEnd", (src) => {
        const session = sessions.get(String(src));
        if (!session) return;
        sessions.delete(String(src));
        if (session.written > 0) writeManifest(session.settings.size);
        console.log(`[illenium-appearance] Thumbnail capture by player ${src}: ${session.written} images written, ${session.failed} failed. Restart the resource so FiveM serves the new images.`);
    });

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

    function store(session, shot, output) {
        const file = path.join(ROOT, Manifest.file(shot));
        fs.mkdirSync(path.dirname(file), { recursive: true });
        fs.writeFileSync(file, output);
        Manifest.record(loadManifest(), shot);
        session.written++;
        if (++session.sinceManifest >= MANIFEST_WRITE_EVERY) {
            session.sinceManifest = 0;
            writeManifest(session.settings.size);
        }
    }

    onNet("illenium-appearance:server:thumbnailShot", (payload) => {
        const src = String(global.source);
        const session = sessions.get(src);
        const ack = (ok) => emitNet("illenium-appearance:client:thumbnailAck", src, ok);
        if (!session || !payload || payload.token !== session.token) return;
        if (session.written >= session.settings.maxPerSession) {
            ack(false);
            return;
        }
        const shot = Manifest.validShot(payload);
        const png = shot && Image.fromDataUri(payload.image);
        if (!png) {
            session.failed++;
            ack(false);
            return;
        }
        const { settings } = session;
        try {
            if (shot.mode === "baseline") {
                const baselines = session.baselines;
                Image.decodePng(png); // refuse a broken frame now, not at its first piece
                baselines.delete(shot.baselineKey);
                baselines.set(shot.baselineKey, png);
                session.decoded.delete(shot.baselineKey);
                while (baselines.size > MAX_BASELINES) baselines.delete(baselines.keys().next().value);
                ack(true);
                return;
            }
            let output;
            if (shot.mode === "garment") {
                const baseline = getBaseline(session, shot.baselineKey);
                if (!baseline) throw new Error(`no baseline ${shot.baselineKey}`);
                output = Image.processGarment(baseline, png, {
                    size: settings.size,
                    canvas: clampCanvas(payload.canvas),
                    threshold: settings.threshold,
                    open: settings.open,
                    feather: settings.feather,
                });
            } else {
                output = Image.processShot(png, { key: settings.keyColor, size: settings.size, tolerance: 90, softness: 60 });
            }
            if (!output) {
                session.failed++;
                ack(false);
                return;
            }
            store(session, shot, output);
            ack(true);
        } catch (error) {
            session.failed++;
            console.log(`[illenium-appearance] Thumbnail ${shot.mode} ${shot.gender ?? ""} ${shot.kind ?? ""} ${shot.id ?? ""}/${shot.drawable ?? ""} failed: ${error.message}`);
            ack(false);
        }
    });

    on("playerDropped", () => {
        const src = String(global.source);
        if (sessions.has(src)) emit("illenium-appearance:thumbnails:sessionEnd", src);
    });
})();
