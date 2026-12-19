// server/thumbnails/image.js difference matting and server/thumbnails/manifest.js, on synthetic frames.
// From tests/: bun test js
import { describe, expect, it } from "bun:test";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";
import { fileURLToPath } from "node:url";
import vm from "node:vm";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const context = { require: createRequire(import.meta.url), Buffer, Uint8Array, Uint32Array, Math, Error, JSON, Set, Number, String, globalThis: {} };
for (const file of ["server/thumbnails/image.js", "server/thumbnails/manifest.js"]) {
    vm.runInNewContext(readFileSync(path.join(root, file), "utf8"), context);
}
const Image = context.globalThis.IlleniumThumbnailImage;
const Manifest = context.globalThis.IlleniumThumbnailManifest;

const BACKDROP = [0, 177, 64, 255];
const SKIN = [225, 190, 165, 255];

function frame(width, height, rgba) {
    const data = new Uint8Array(width * height * 4);
    for (let i = 0; i < data.length; i += 4) data.set(rgba, i);
    return { width, height, data };
}

function copy(image) {
    return { width: image.width, height: image.height, data: new Uint8Array(image.data) };
}

function paint(image, x0, y0, x1, y1, rgba) {
    for (let y = y0; y < y1; y++) for (let x = x0; x < x1; x++) image.data.set(rgba, (y * image.width + x) * 4);
}

const alphaAt = (image, x, y) => image.data[(y * image.width + x) * 4 + 3];

// A body (skin rectangle) in front of the backdrop: the baseline of a slot
function bodyFrame() {
    const image = frame(80, 80, BACKDROP);
    paint(image, 25, 10, 55, 75, SKIN);
    return image;
}

describe("matteDifference", () => {
    it("keeps the garment and drops the body and the backdrop that both frames show", () => {
        const baseline = bodyFrame();
        const shot = copy(baseline);
        paint(shot, 20, 20, 60, 50, [40, 60, 160, 255]); // a top wider than the body
        const matte = Image.matteDifference(baseline, shot, { threshold: 24, open: 1, feather: 1 });
        expect(alphaAt(matte, 40, 35)).toBe(255); // garment over the body
        expect(alphaAt(matte, 22, 35)).toBe(255); // garment over the backdrop
        expect(alphaAt(matte, 40, 65)).toBe(0); // body below the top
        expect(alphaAt(matte, 5, 5)).toBe(0); // backdrop
        expect(Array.from(matte.data.subarray((35 * 80 + 40) * 4, (35 * 80 + 40) * 4 + 3))).toEqual([40, 60, 160]);
    });

    it("ignores soft shadows and lighting noise below the threshold, and thin halos", () => {
        const baseline = bodyFrame();
        const shot = copy(baseline);
        paint(shot, 30, 20, 50, 40, [200, 40, 40, 255]); // garment
        paint(shot, 30, 40, 50, 48, [205, 172, 150, 255]); // its shadow on the skin: -20 per channel
        paint(shot, 10, 10, 11, 60, [90, 90, 90, 255]); // a 1 px edge flicker from idle sway
        const matte = Image.matteDifference(baseline, shot, { threshold: 24, open: 1, feather: 0 });
        expect(alphaAt(matte, 40, 30)).toBe(255);
        expect(alphaAt(matte, 40, 44)).toBe(0);
        expect(alphaAt(matte, 10, 30)).toBe(0);
    });

    it("keeps dark garments against a light skin", () => {
        const baseline = bodyFrame();
        const shot = copy(baseline);
        paint(shot, 30, 20, 50, 40, [18, 18, 20, 255]);
        const matte = Image.matteDifference(baseline, shot, {});
        expect(alphaAt(matte, 40, 30)).toBe(255);
    });

    it("feathers the edge inward only", () => {
        const baseline = frame(40, 40, BACKDROP);
        const shot = copy(baseline);
        paint(shot, 10, 10, 30, 30, [250, 250, 250, 255]);
        const matte = Image.matteDifference(baseline, shot, { feather: 1, open: 0 });
        expect(alphaAt(matte, 9, 20)).toBe(0);
        expect(alphaAt(matte, 10, 20)).toBeGreaterThan(0);
        expect(alphaAt(matte, 10, 20)).toBeLessThan(255);
        expect(alphaAt(matte, 20, 20)).toBe(255);
    });

    it("refuses frames of different sizes", () => {
        expect(() => Image.matteDifference(frame(10, 10, BACKDROP), frame(12, 10, BACKDROP))).toThrow();
    });
});

describe("processGarment", () => {
    it("centres the piece on the slot canvas, keeping the same scale for small pieces", () => {
        const baseline = bodyFrame();
        const small = copy(baseline);
        paint(small, 38, 30, 42, 34, [10, 10, 200, 255]); // 4 px piece
        const output = Image.decodePng(Image.processGarment(baseline, Image.encodePng(small), { size: 32, canvas: 0.5 }));
        expect(output.width).toBe(32);
        // canvas = 40 px of the 80 px frame: the 4 px piece covers ~1/10 of the image, centred
        expect(alphaAt(output, 16, 16)).toBeGreaterThan(200);
        expect(alphaAt(output, 2, 16)).toBe(0);
        expect(alphaAt(output, 16, 2)).toBe(0);
    });

    it("answers null when the piece changed nothing", () => {
        const baseline = bodyFrame();
        expect(Image.processGarment(baseline, Image.encodePng(copy(baseline)), { size: 16 })).toBeNull();
    });
});

describe("manifest", () => {
    it("accepts garments only with their baseline, ped shots and baselines, and nothing out of range", () => {
        const shot = { mode: "garment", baselineKey: "male:component:11:none", gender: "male", kind: "component", id: 11, drawable: 5, texture: 0 };
        expect(Manifest.validShot(shot)).toMatchObject({ mode: "garment", id: 11 });
        expect(Manifest.validShot({ ...shot, baselineKey: undefined })).toBeNull();
        expect(Manifest.validShot({ ...shot, baselineKey: "../../x" })).toBeNull();
        expect(Manifest.validShot({ ...shot, id: 12 })).toBeNull();
        expect(Manifest.validShot({ ...shot, kind: "prop", id: 3 })).toBeNull();
        expect(Manifest.validShot({ ...shot, mode: "garment", kind: "overlay", id: 1 })).toBeNull();
        expect(Manifest.validShot({ mode: "ped", gender: "female", kind: "overlay", id: 1, drawable: 4, texture: 0 })).toMatchObject({ kind: "overlay" });
        expect(Manifest.validShot({ mode: "baseline", baselineKey: "male:prop:0:none" })).toEqual({ mode: "baseline", baselineKey: "male:prop:0:none" });
        expect(Manifest.validShot({ mode: "other" })).toBeNull();
    });

    it("records textures, the kind of image and addon collections", () => {
        const manifest = Manifest.create();
        const shot = { mode: "garment", gender: "male", kind: "component", id: 11, drawable: 400, texture: 2, collection: "addon_tops", localIndex: 3 };
        Manifest.record(manifest, shot);
        Manifest.record(manifest, { ...shot, texture: 0 });
        Manifest.record(manifest, { mode: "ped", gender: "male", kind: "component", id: 2, drawable: 7, texture: 0 });
        expect(manifest.items.male.component["11"]["400"]).toEqual({ t: [0, 2], k: "garment", c: "addon_tops", l: 3 });
        expect(manifest.items.male.component["2"]["7"]).toEqual({ t: [0], k: "ped" });
        expect(Manifest.file(shot)).toBe("thumbnails/male/component/11/400_2.png");
    });

    it("starts over from a manifest of another version", () => {
        expect(Manifest.parse(JSON.stringify({ version: 1, items: { male: {} } })).items).toEqual({});
        expect(Manifest.parse("nope").version).toBe(2);
    });
});
