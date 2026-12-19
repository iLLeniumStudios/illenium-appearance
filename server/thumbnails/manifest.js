// thumbnails/manifest.json of the capture studio (README "Clothing thumbnails"; read by shared/thumbnails.lua):
//   { version: 2, format: "png", size, updated,
//     items: { [gender]: { [kind]: { "<id>": { "<drawable>": { t: [textures], k: "garment" | "ped", c?, l? } } } } } }
// kind "component" / "prop" (clothing; hair is component 2) or "overlay" (head overlay index, drawable = style).
// k "garment": the piece alone (difference matte), for item icons and shop tiles; "ped": on the head (hair, beards,
// makeup), for barber and creator grids. c / l: the addon collection and the index inside it.
// Pure (no FiveM globals): tests/js loads it with Bun. Exposed as globalThis.IlleniumThumbnailManifest.
"use strict";

(() => {
    const VERSION = 2;
    const PROP_IDS = new Set([0, 1, 2, 6, 7]);
    const OVERLAY_IDS = new Set([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
    const MODES = new Set(["garment", "ped", "baseline"]);

    const isIndex = (value, max) => Number.isInteger(value) && value >= 0 && value <= max;

    function create() {
        return { version: VERSION, format: "png", items: {} };
    }

    /** The parsed manifest when it is one of this version, else a new one */
    function parse(text) {
        try {
            const parsed = JSON.parse(text);
            if (parsed && parsed.version === VERSION && parsed.items && typeof parsed.items === "object") return parsed;
        } catch {
            // missing or broken: start over
        }
        return create();
    }

    /**
     * The identity of a shot from a client, or null when any part is out of range (file names are built from it).
     * mode "baseline" frames carry a `baselineKey` instead of a piece; "garment" frames name the baseline they use.
     */
    function validShot(shot) {
        if (!shot || typeof shot !== "object" || !MODES.has(shot.mode)) return null;
        const key = shot.baselineKey;
        const validKey = typeof key === "string" && /^[\w:.\-]{1,96}$/.test(key);
        if (shot.mode === "baseline") return validKey ? { mode: "baseline", baselineKey: key } : null;
        if (shot.mode === "garment" && !validKey) return null;
        const { gender, kind, id, drawable, texture, collection, localIndex } = shot;
        if (gender !== "male" && gender !== "female") return null;
        if (kind === "component" ? !isIndex(id, 11) : kind === "prop" ? !PROP_IDS.has(id) : kind !== "overlay" || !OVERLAY_IDS.has(id)) {
            return null;
        }
        if (shot.mode === "garment" && kind === "overlay") return null;
        if (!isIndex(drawable, 9999) || !isIndex(texture, 255)) return null;
        const valid = { mode: shot.mode, gender, kind, id, drawable, texture };
        if (validKey) valid.baselineKey = key;
        if (typeof collection === "string" && /^[\w.\-]{1,64}$/.test(collection) && isIndex(localIndex, 9999)) {
            valid.collection = collection;
            valid.localIndex = localIndex;
        }
        return valid;
    }

    /** Path of the image inside the resource */
    function file(shot) {
        return `thumbnails/${shot.gender}/${shot.kind}/${shot.id}/${shot.drawable}_${shot.texture}.png`;
    }

    /** Records an image written for `shot` */
    function record(manifest, shot) {
        const byKind = ((manifest.items[shot.gender] ??= {})[shot.kind] ??= {});
        const bySlot = (byKind[String(shot.id)] ??= {});
        const entry = (bySlot[String(shot.drawable)] ??= { t: [] });
        if (!entry.t.includes(shot.texture)) {
            entry.t.push(shot.texture);
            entry.t.sort((a, b) => a - b);
        }
        entry.k = shot.mode;
        if (shot.collection) {
            entry.c = shot.collection;
            entry.l = shot.localIndex;
        } else {
            delete entry.c;
            delete entry.l;
        }
        return manifest;
    }

    globalThis.IlleniumThumbnailManifest = { VERSION, create, parse, validShot, file, record };
})();
