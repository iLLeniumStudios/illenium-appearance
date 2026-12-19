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
        const result = Image.processGarment(baseline, Image.encodePng(small), { size: 32, canvas: 0.5, minArea: 0 });
        expect(result).toMatchObject({ status: "ok", scale: 1, edge: false });
        const output = Image.decodePng(result.png);
        expect(output.width).toBe(32);
        // canvas = 40 px of the 80 px frame: the 4 px piece covers ~1/10 of the image, centred
        expect(alphaAt(output, 16, 16)).toBeGreaterThan(200);
        expect(alphaAt(output, 2, 16)).toBe(0);
        expect(alphaAt(output, 16, 2)).toBe(0);
    });

    it("calls a piece empty when it changed nothing or covers less than minArea of the canvas", () => {
        const baseline = bodyFrame();
        expect(Image.processGarment(baseline, Image.encodePng(copy(baseline)), { size: 16 })).toEqual({ status: "empty", area: 0 });
        const stub = copy(baseline);
        paint(stub, 38, 30, 41, 33, [10, 10, 200, 255]); // 9 px collar line on a 40 px canvas: 0.56 %
        expect(Image.processGarment(baseline, Image.encodePng(stub), { size: 16, canvas: 0.5, open: 0, minArea: 0.01 }).status).toBe("empty");
        expect(Image.processGarment(baseline, Image.encodePng(stub), { size: 16, canvas: 0.5, open: 0, minArea: 0.002 }).status).toBe("ok");
    });

    it("asks for a wider framing when the piece reaches the frame's border, and records the smaller scale at the last step", () => {
        const baseline = frame(80, 80, BACKDROP);
        const coat = copy(baseline);
        paint(coat, 20, 10, 60, 80, [90, 60, 30, 255]); // runs off the bottom of the frame
        const png = Image.encodePng(coat);
        expect(Image.processGarment(baseline, png, { size: 16, canvas: 0.5, allowEdge: false })).toEqual({ status: "edge" });
        const kept = Image.processGarment(baseline, png, { size: 16, canvas: 0.5, allowEdge: true });
        expect(kept).toMatchObject({ status: "ok", edge: true });
        expect(kept.scale).toBeLessThan(1);

        // Shot from 1.35x farther: it fits; the canvas shrinks by the zoom, so a piece that fits keeps scale 1
        const far = copy(baseline);
        paint(far, 30, 25, 50, 55, [90, 60, 30, 255]);
        const reframed = Image.processGarment(baseline, Image.encodePng(far), { size: 16, canvas: 0.75, zoom: 1.35, allowEdge: false });
        expect(reframed).toMatchObject({ status: "ok", edge: false, scale: 1 });
    });

    it("tells a piece touching any side of the frame within the margin", () => {
        const mask = new Uint8Array(20 * 10);
        expect(Image.touchesBorder(mask, 20, 10, 2)).toBe(false);
        mask[5 * 20 + 10] = 1;
        expect(Image.touchesBorder(mask, 20, 10, 2)).toBe(false);
        mask[5 * 20 + 18] = 1; // 2nd column from the right
        expect(Image.touchesBorder(mask, 20, 10, 2)).toBe(true);
        mask[5 * 20 + 18] = 0;
        mask[9 * 20 + 3] = 1; // bottom row
        expect(Image.touchesBorder(mask, 20, 10, 2)).toBe(true);
    });
});

describe("removeRemnants", () => {
    const HEAD = [210, 160, 130, 255];
    const TOP = [40, 60, 160, 255];

    // The stand-in without body meshes: a head above the neck line (row 30), backdrop everywhere else
    function headFrame() {
        const image = frame(80, 80, BACKDROP);
        paint(image, 32, 4, 48, 26, HEAD);
        return image;
    }

    it("drops neck skin that belongs to the garment, a head that moved and islands above the neck, but keeps the garment and its hood", () => {
        const baseline = headFrame();
        const shot = frame(80, 80, BACKDROP);
        paint(shot, 34, 6, 50, 28, HEAD); // the head 2 px off
        paint(shot, 36, 26, 46, 32, [196, 150, 122, 255]); // neck skin of the top's model, a little darker
        paint(shot, 20, 30, 60, 70, TOP); // the top, below the neck line
        paint(shot, 28, 14, 32, 31, TOP); // its hood, above the neck line and joined to the top
        paint(shot, 60, 8, 63, 11, [30, 30, 30, 255]); // a dark speck alone above the neck (an eye, a blink)
        const mask = Image.differenceMask(baseline, shot, 24, 0);
        Image.removeRemnants(mask, baseline, shot, { zoneBottom: 30 });
        const at = (x, y) => mask[y * 80 + x];
        expect(at(49, 27)).toBe(0); // moved head edge
        expect(at(40, 29)).toBe(0); // neck skin
        expect(at(61, 9)).toBe(0); // island
        expect(at(30, 20)).toBe(1); // hood
        expect(at(40, 50)).toBe(1); // top
    });

    it("leaves the head and neck to the matte when the neck line is unknown", () => {
        const baseline = headFrame();
        const shot = frame(80, 80, BACKDROP);
        paint(shot, 36, 26, 46, 32, [196, 150, 122, 255]);
        paint(shot, 20, 30, 60, 70, TOP);
        const png = Image.encodePng(shot);
        const withNeck = Image.processGarment(baseline, png, { size: 32, canvas: 0.6, open: 0, feather: 0, neck: 30 / 80, minArea: 0 });
        const without = Image.processGarment(baseline, png, { size: 32, canvas: 0.6, open: 0, feather: 0, minArea: 0 });
        expect(Image.decodePng(withNeck.png).data).not.toEqual(Image.decodePng(without.png).data);
    });

    it("turns a stub of neck skin and a thin collar line into an empty piece", () => {
        const baseline = headFrame();
        const shot = copy(baseline);
        paint(shot, 36, 26, 46, 31, [196, 150, 122, 255]); // neck stub
        paint(shot, 36, 31, 46, 32, [60, 70, 90, 255]); // 1 px collar line below the neck line
        const result = Image.processGarment(baseline, Image.encodePng(shot), { size: 16, canvas: 0.85, open: 0, neck: 31 / 80, minArea: 0.005 });
        expect(result.status).toBe("empty");
        // Without the clean-up the stub would have been an image
        expect(Image.processGarment(baseline, Image.encodePng(shot), { size: 16, canvas: 0.85, open: 0, minArea: 0.005 }).status).toBe("ok");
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

    it("records a smaller scale for pieces that needed a bigger canvas, and textures without an image", () => {
        const manifest = Manifest.create();
        const shot = { mode: "garment", gender: "male", kind: "component", id: 11, drawable: 204, texture: 0 };
        Manifest.record(manifest, shot, 0.6123);
        expect(manifest.items.male.component["11"]["204"]).toEqual({ t: [0], k: "garment", s: 0.612 });
        Manifest.record(manifest, shot, 1);
        expect(manifest.items.male.component["11"]["204"].s).toBeUndefined();

        Manifest.recordEmpty(manifest, shot, "empty");
        Manifest.recordEmpty(manifest, { ...shot, texture: 1 }, "not_loaded");
        expect(manifest.items.male.component["11"]["204"]).toEqual({ t: [], k: "garment", x: { 0: "empty", 1: "not_loaded" } });
        // A later run that gets an image replaces the empty note
        Manifest.record(manifest, { ...shot, texture: 1 });
        expect(manifest.items.male.component["11"]["204"]).toEqual({ t: [1], k: "garment", x: { 0: "empty" } });
    });

    it("starts over from a manifest of another version", () => {
        expect(Manifest.parse(JSON.stringify({ version: 1, items: { male: {} } })).items).toEqual({});
        expect(Manifest.parse("nope").version).toBe(2);
    });
});
