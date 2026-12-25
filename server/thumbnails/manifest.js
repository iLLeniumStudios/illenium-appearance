// thumbnails/manifest.json of the capture studio (README "Clothing thumbnails"; read by shared/thumbnails.lua):
//   { version: 2, format: "png", size, updated,
//     items: { [gender]: { [kind]: { "<id>": { "<drawable>": { t: [textures], k: "garment" | "ped", c?, l?, s?, m?, x? } } } } } }
// kind "component" / "prop" (clothing; hair is component 2) or "overlay" (head overlay index, drawable = style).
// k "garment": the piece alone (difference matte), for item icons and shop tiles; "ped": on the head (hair, beards,
// makeup), for barber and creator grids. c / l: the addon collection and the index inside it. s: the image's scale
// against the slot's standard: below 1 when the piece needed a bigger canvas (long coats), above 1 when a tiny piece
// was enlarged (badges, pins); absent = 1. m: main colour of garment images, { "<texture>": "rrggbb" }. x: textures captured
// without an image, { "<texture>": "empty" (the drawable shows nothing) | "not_loaded" (it never streamed in) }.
// Pure (no FiveM globals): tests/js loads it with Bun. Exposed as globalThis.IlleniumThumbnailManifest.
"use strict";

(() => {
    const VERSION = 2;
    const PROP_IDS = new Set([0, 1, 2, 6, 7]);
    const OVERLAY_IDS = new Set([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
    // skinkey: the frame of a head piece with the stand-in's skin and eyes changed (image.js removeSkin)
    const MODES = new Set(["garment", "ped", "baseline", "skinkey"]);

    const isIndex = (value, max) => Number.isInteger(value) && value >= 0 && value <= max;
    // Slots whose drawable 0 is "nothing worn" (mask, bag, chain, armour, decal): never an image
    const NOTHING_SLOTS = new Set(["component:1", "component:5", "component:7", "component:9", "component:10"]);

    /** Whether a piece is the "nothing worn" drawable of its slot */
    function isNothing(kind, id, drawable) {
        return drawable === 0 && NOTHING_SLOTS.has(`${kind}:${id}`);
    }

    /** The garment shots of a manifest that have an image but are "nothing worn" (written by earlier versions) */
    function nothingShots(manifest) {
        const shots = [];
        for (const [gender, byKind] of Object.entries(manifest.items ?? {})) {
            for (const slot of NOTHING_SLOTS) {
                const [kind, id] = slot.split(":");
                const entry = byKind?.[kind]?.[id]?.["0"];
                for (const texture of entry?.t ?? []) {
                    shots.push({ mode: "garment", gender, kind, id: Number(id), drawable: 0, texture, collection: entry.c, localIndex: entry.l });
                }
            }
        }
        return shots;
    }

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
        if ((shot.mode === "garment" || shot.mode === "skinkey") && kind === "overlay") return null;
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

    function entryOf(manifest, shot) {
        const byKind = ((manifest.items[shot.gender] ??= {})[shot.kind] ??= {});
        const bySlot = (byKind[String(shot.id)] ??= {});
        return (bySlot[String(shot.drawable)] ??= { t: [] });
    }

    function setCollection(entry, shot) {
        if (shot.collection) {
            entry.c = shot.collection;
            entry.l = shot.localIndex;
        } else {
            delete entry.c;
            delete entry.l;
        }
    }

    function setColour(entry, texture, colour) {
        if (colour) {
            (entry.m ??= {})[String(texture)] = colour;
        } else if (entry.m) {
            delete entry.m[String(texture)];
            if (Object.keys(entry.m).length === 0) delete entry.m;
        }
    }

    /**
     * Records an image written for `shot`; `scale` (garments): below 1 for a bigger canvas, above 1 when enlarged;
     * `colour` (garments): image.js mainColour
     */
    function record(manifest, shot, scale = 1, colour = null) {
        const entry = entryOf(manifest, shot);
        if (!entry.t.includes(shot.texture)) {
            entry.t.push(shot.texture);
            entry.t.sort((a, b) => a - b);
        }
        if (entry.x) {
            delete entry.x[String(shot.texture)];
            if (Object.keys(entry.x).length === 0) delete entry.x;
        }
        entry.k = shot.mode;
        if (Math.abs(scale - 1) >= 0.005) {
            entry.s = Math.round(scale * 1000) / 1000;
        } else {
            delete entry.s;
        }
        setColour(entry, shot.texture, colour);
        setCollection(entry, shot);
        return manifest;
    }

    /** Records a garment texture that shows nothing: no image, `reason` "empty" | "not_loaded" */
    function recordEmpty(manifest, shot, reason) {
        const entry = entryOf(manifest, shot);
        entry.t = entry.t.filter((texture) => texture !== shot.texture);
        (entry.x ??= {})[String(shot.texture)] = reason;
        entry.k = shot.mode;
        if (entry.t.length === 0) delete entry.s;
        setColour(entry, shot.texture, null);
        setCollection(entry, shot);
        return manifest;
    }

    /** The garment images without a measured main colour (captured by an earlier version): [{ entry, shot }] */
    function uncoloured(manifest) {
        const found = [];
        for (const [gender, byKind] of Object.entries(manifest.items ?? {})) {
            for (const [kind, byId] of Object.entries(byKind ?? {})) {
                for (const [id, byDrawable] of Object.entries(byId ?? {})) {
                    for (const [drawable, entry] of Object.entries(byDrawable ?? {})) {
                        if (entry.k !== "garment") continue;
                        for (const texture of entry.t ?? []) {
                            if (!entry.m?.[String(texture)]) found.push({ entry, shot: { gender, kind, id: Number(id), drawable: Number(drawable), texture } });
                        }
                    }
                }
            }
        }
        return found;
    }

    globalThis.IlleniumThumbnailManifest = { VERSION, create, parse, validShot, file, record, recordEmpty, setColour, uncoloured, isNothing, nothingShots };
})();
