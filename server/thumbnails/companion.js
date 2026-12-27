// The opt-in companion resource (illenium-appearance-thumbnails; README "Clothing thumbnails"): a copy of the captured
// images with only a `files` block, so players download images on join only when the server owner starts it.
// No FiveM globals: tests/js loads it with Bun. Exposed as globalThis.IlleniumThumbnailCompanion.
"use strict";

(() => {
    const fs = require("fs");
    const path = require("path");
    const MARKER = "-- Written by illenium-appearance (`appearancethumbs companion`)";

    // Only folders that have images are listed: a pattern matching no file prints "could not find file" on every start
    function fxmanifest(genders) {
        return [
            `${MARKER}: do not edit, every export rewrites it`,
            'fx_version "cerulean"',
            'game "gta5"',
            "",
            "files {",
            '  "manifest.json",',
            ...genders.map((gender) => `  "${gender}/**/*",`),
            "}",
            "",
        ].join("\n");
    }

    /** Whether the folder is free to write: missing, empty, or written by an earlier export (never someone's own images) */
    function isOurs(target) {
        if (!fs.existsSync(target) || fs.readdirSync(target).length === 0) return true;
        const file = path.join(target, "fxmanifest.lua");
        return fs.existsSync(file) && fs.readFileSync(file, "utf8").startsWith(MARKER);
    }

    /**
     * Copies every image `manifest` lists from `source` (thumbnails/, only read) to `target`, replacing an earlier
     * export. The written manifest.json lists only the images copied; `missing` counts the others (published with
     * keepLocal = false). Returns { images, missing } or, leaving `target` untouched, { error: "no_images" | "not_ours" }.
     */
    function write(source, target, manifest) {
        if (!isOurs(target)) return { error: "not_ours" };
        const copy = JSON.parse(JSON.stringify(manifest));
        const files = [];
        const genders = new Set();
        let missing = 0;
        for (const [gender, byKind] of Object.entries(copy.items)) {
            for (const [kind, byId] of Object.entries(byKind ?? {})) {
                for (const [id, byDrawable] of Object.entries(byId ?? {})) {
                    for (const [drawable, entry] of Object.entries(byDrawable ?? {})) {
                        entry.t = (entry.t ?? []).filter((texture) => {
                            const file = path.join(gender, kind, id, `${drawable}_${texture}.${copy.format ?? "png"}`);
                            if (!fs.existsSync(path.join(source, file))) {
                                missing++;
                                return false;
                            }
                            files.push(file);
                            genders.add(gender);
                            return true;
                        });
                    }
                }
            }
        }
        if (files.length === 0) return { error: "no_images" };
        fs.rmSync(target, { recursive: true, force: true });
        fs.mkdirSync(target, { recursive: true });
        // First, so an export that fails halfway is still recognised as ours
        fs.writeFileSync(path.join(target, "fxmanifest.lua"), fxmanifest([...genders]));
        for (const file of files) {
            fs.mkdirSync(path.dirname(path.join(target, file)), { recursive: true });
            fs.copyFileSync(path.join(source, file), path.join(target, file));
        }
        fs.writeFileSync(path.join(target, "manifest.json"), JSON.stringify(copy));
        return { images: files.length, missing };
    }

    globalThis.IlleniumThumbnailCompanion = { write };
})();
