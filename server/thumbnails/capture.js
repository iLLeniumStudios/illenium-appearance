// Thumbnail capture studio, server side of the images (README "Clothing thumbnails"). server/thumbnails.lua owns the
// command, the permission and the session (routing bucket); it announces sessions here with the local event
// illenium-appearance:thumbnails:session. Shots arrive as latent net events from the session's player only; each is keyed,
// trimmed and written to thumbnails/<gender>/<kind>/<id>/<drawable>_<texture>.png, and thumbnails/manifest.json lists
// every image (merged with earlier sessions).
"use strict";

(() => {
    const fs = require("fs");
    const path = require("path");
    const Image = globalThis.IlleniumThumbnailImage;

    const RESOURCE = GetCurrentResourceName();
    const ROOT = GetResourcePath(RESOURCE);
    const MANIFEST = path.join(ROOT, "thumbnails", "manifest.json");
    const VERSION = 1;
    const PROP_IDS = new Set([0, 1, 2, 6, 7]);
    const MANIFEST_WRITE_EVERY = 25;

    const sessions = new Map(); // [src] = { token, settings, written, failed, sinceManifest }
    let manifest = null;

    function loadManifest() {
        if (manifest) return manifest;
        try {
            const parsed = JSON.parse(fs.readFileSync(MANIFEST, "utf8"));
            if (parsed && parsed.version === VERSION && typeof parsed.items === "object") manifest = parsed;
        } catch {
            // no manifest yet
        }
        manifest = manifest || { version: VERSION, format: "png", items: {} };
        return manifest;
    }

    function writeManifest(size) {
        const data = loadManifest();
        data.size = size;
        data.updated = Math.floor(Date.now() / 1000);
        fs.mkdirSync(path.dirname(MANIFEST), { recursive: true });
        fs.writeFileSync(MANIFEST, JSON.stringify(data));
    }

    const isIndex = (value, max) => Number.isInteger(value) && value >= 0 && value <= max;

    // The shot's identity, or null when any part is out of range (file names are built from it)
    function validShot(shot) {
        if (!shot || typeof shot !== "object") return null;
        const { gender, kind, id, drawable, texture, collection, localIndex } = shot;
        if (gender !== "male" && gender !== "female") return null;
        if (kind === "component" ? !isIndex(id, 11) : kind !== "prop" || !PROP_IDS.has(id)) return null;
        if (!isIndex(drawable, 9999) || !isIndex(texture, 255)) return null;
        const valid = { gender, kind, id, drawable, texture };
        if (typeof collection === "string" && /^[\w.\-]{1,64}$/.test(collection) && isIndex(localIndex, 9999)) {
            valid.collection = collection;
            valid.localIndex = localIndex;
        }
        return valid;
    }

    function record(shot) {
        const items = loadManifest().items;
        const byKind = ((items[shot.gender] ??= {})[shot.kind] ??= {});
        const bySlot = (byKind[String(shot.id)] ??= {});
        const entry = (bySlot[String(shot.drawable)] ??= { t: [] });
        if (!entry.t.includes(shot.texture)) {
            entry.t.push(shot.texture);
            entry.t.sort((a, b) => a - b);
        }
        if (shot.collection) {
            entry.c = shot.collection;
            entry.l = shot.localIndex;
        } else {
            delete entry.c;
            delete entry.l;
        }
    }

    on("illenium-appearance:thumbnails:session", (src, token, settings) => {
        sessions.set(String(src), { token, settings, written: 0, failed: 0, sinceManifest: 0 });
    });

    on("illenium-appearance:thumbnails:sessionEnd", (src) => {
        const session = sessions.get(String(src));
        if (!session) return;
        sessions.delete(String(src));
        if (session.written > 0) writeManifest(session.settings.size);
        console.log(`[illenium-appearance] Thumbnail capture by player ${src}: ${session.written} images written, ${session.failed} failed. Restart the resource so FiveM serves the new images.`);
    });

    onNet("illenium-appearance:server:thumbnailShot", (payload) => {
        const src = String(global.source);
        const session = sessions.get(src);
        const ack = (ok) => emitNet("illenium-appearance:client:thumbnailAck", src, ok);
        if (!session || !payload || payload.token !== session.token) return;
        if (session.written >= session.settings.maxPerSession) {
            ack(false);
            return;
        }
        const shot = validShot(payload);
        const png = shot && Image.fromDataUri(payload.image);
        if (!png) {
            session.failed++;
            ack(false);
            return;
        }
        try {
            const keyColor = session.settings.keyColor;
            const output = Image.processShot(png, { key: keyColor, size: session.settings.size, tolerance: 90, softness: 60 });
            if (!output) {
                session.failed++;
                ack(false);
                return;
            }
            const file = path.join(ROOT, "thumbnails", shot.gender, shot.kind, String(shot.id), `${shot.drawable}_${shot.texture}.png`);
            fs.mkdirSync(path.dirname(file), { recursive: true });
            fs.writeFileSync(file, output);
            record(shot);
            session.written++;
            if (++session.sinceManifest >= MANIFEST_WRITE_EVERY) {
                session.sinceManifest = 0;
                writeManifest(session.settings.size);
            }
            ack(true);
        } catch (error) {
            session.failed++;
            console.log(`[illenium-appearance] Thumbnail ${shot.gender} ${shot.kind} ${shot.id}/${shot.drawable}_${shot.texture} failed: ${error.message}`);
            ack(false);
        }
    });

    on("playerDropped", () => {
        const src = String(global.source);
        if (sessions.has(src)) emit("illenium-appearance:thumbnails:sessionEnd", src);
    });
})();
