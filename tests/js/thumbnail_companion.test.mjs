// server/thumbnails/companion.js: the opt-in companion resource with the captured images. From tests/: bun test js
import { afterEach, beforeEach, describe, expect, it } from "bun:test";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import vm from "node:vm";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const context = { require: createRequire(import.meta.url), globalThis: {} };
vm.runInNewContext(readFileSync(path.join(root, "server/thumbnails/companion.js"), "utf8"), context);
const Companion = context.globalThis.IlleniumThumbnailCompanion;

let folder, source, target;
const put = (base, file, text) => {
    mkdirSync(path.dirname(path.join(base, file)), { recursive: true });
    writeFileSync(path.join(base, file), text);
};
const read = (base, file) => readFileSync(path.join(base, file), "utf8");
const manifest = (textures) => ({ version: 2, format: "png", items: { male: { component: { 11: { 5: { t: textures, k: "garment" } } } }, female: {} } });

beforeEach(() => {
    folder = mkdtempSync(path.join(tmpdir(), "companion-"));
    source = path.join(folder, "thumbnails");
    target = path.join(folder, "illenium-appearance-thumbnails");
    put(source, "male/component/11/5_0.png", "zero");
    put(source, "male/component/11/5_1.png", "one");
});
afterEach(() => rmSync(folder, { recursive: true, force: true }));

describe("companion resource", () => {
    it("lists only genders with images and images on disk, and leaves the captured images alone", () => {
        expect({ ...Companion.write(source, target, manifest([0, 1, 2])) }).toEqual({ images: 2, missing: 1 });
        expect(read(target, "male/component/11/5_1.png")).toBe("one");
        expect(read(source, "male/component/11/5_1.png")).toBe("one");
        expect(JSON.parse(read(target, "manifest.json")).items.male.component[11][5].t).toEqual([0, 1]);
        const lua = read(target, "fxmanifest.lua");
        expect(lua).toContain('"male/**/*"');
        expect(lua).not.toContain("female");
    });

    it("drops images removed since the last export, and keeps the last export when there is nothing to copy", () => {
        Companion.write(source, target, manifest([0, 1]));
        Companion.write(source, target, manifest([0]));
        expect(existsSync(path.join(target, "male/component/11/5_1.png"))).toBe(false);
        expect({ ...Companion.write(source, target, manifest([])) }).toEqual({ error: "no_images" });
        expect(read(target, "male/component/11/5_0.png")).toBe("zero");
    });

    it("never touches a folder someone else made", () => {
        put(target, "fxmanifest.lua", 'fx_version "cerulean"');
        put(target, "male/component/11/9_0.webp", "own");
        expect({ ...Companion.write(source, target, manifest([0])) }).toEqual({ error: "not_ours" });
        expect(read(target, "male/component/11/9_0.webp")).toBe("own");
    });
});
