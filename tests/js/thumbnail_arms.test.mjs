// server/thumbnails/arms.js: arms fit scoring and glove grouping, on synthetic frames. From tests/: bun test js
import { describe, expect, it } from "bun:test";
import { readFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import vm from "node:vm";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const context = { Uint8Array, Math, Error, Set, Map, Number, String, Object, Infinity, globalThis: {} };
vm.runInNewContext(readFileSync(path.join(root, "server/thumbnails/arms.js"), "utf8"), context);
const Arms = context.globalThis.IlleniumArmsAnalysis;

const BACKDROP = [0, 177, 64, 255];
const SKIN = [210, 160, 130, 255];
const W = 60;
const H = 60;

function frame(rgba = BACKDROP) {
    const data = new Uint8Array(W * H * 4);
    for (let i = 0; i < data.length; i += 4) data.set(rgba, i);
    return { width: W, height: H, data };
}

function copy(image) {
    return { width: image.width, height: image.height, data: new Uint8Array(image.data) };
}

function paint(image, x0, y0, x1, y1, rgba) {
    for (let y = y0; y < y1; y++) for (let x = x0; x < x1; x++) image.data.set(rgba, (y * image.width + x) * 4);
    return image;
}

// The stand-in without body meshes: only the head
const bare = () => paint(frame(), 25, 2, 35, 12, SKIN);

describe("scoreArms", () => {
    // An open jacket: two panels with a gap between them, sleeves down to y 40
    const TOP = [60, 40, 30, 255];
    const jacket = () => {
        const image = bare();
        paint(image, 15, 12, 28, 45, TOP);
        paint(image, 32, 12, 45, 45, TOP);
        paint(image, 8, 12, 15, 40, TOP); // sleeves
        paint(image, 45, 12, 52, 40, TOP);
        return image;
    };

    it("prefers the arms that fill the open front and end at the sleeves over arms that poke through or float", () => {
        const top = jacket();
        // Fits: torso between the panels, hands below the sleeves joined to them
        const good = paint(paint(paint(copy(top), 28, 12, 32, 45, SKIN), 8, 40, 15, 46, SKIN), 45, 40, 52, 46, SKIN);
        // No torso: the gap stays open
        const noTorso = paint(paint(copy(top), 8, 40, 15, 46, SKIN), 45, 40, 52, 46, SKIN);
        // Shoulders through the fabric
        const clipping = paint(paint(copy(good), 15, 14, 20, 20, SKIN), 40, 14, 45, 20, SKIN);
        // Hands hanging below a gap under the sleeves
        const floating = paint(paint(paint(copy(top), 28, 12, 32, 45, SKIN), 8, 50, 15, 55, SKIN), 45, 50, 52, 55, SKIN);
        const score = (candidate) => Arms.scoreArms({ bare: bare(), top, candidate });
        const scores = { good: score(good), noTorso: score(noTorso), clipping: score(clipping), floating: score(floating) };
        expect(scores.good.score).toBeLessThan(scores.noTorso.score);
        expect(scores.good.score).toBeLessThan(scores.clipping.score);
        expect(scores.good.score).toBeLessThan(scores.floating.score);
        expect(scores.clipping.clip).toBeGreaterThan(0);
        expect(scores.floating.floating).toBeGreaterThan(0);
        expect(scores.good.bad).toBe(0);
    });

    it("answers null for a top that shows nothing", () => {
        expect(Arms.scoreArms({ bare: bare(), top: bare(), candidate: bare() })).toBeNull();
    });
});

describe("groupGloves", () => {
    // Two bare arm shapes (thin, thick) and two glove styles (black full gloves, tan fingerless) on each
    const BLACK = [20, 20, 22, 255];
    const TAN = [150, 110, 60, 255];
    const arms = (thick) => {
        const image = bare();
        const w = thick ? 6 : 4;
        paint(image, 10, 12, 10 + w, 45, SKIN);
        paint(image, 50 - w, 12, 50, 45, SKIN);
        return image;
    };
    const gloved = (thick, colour, from) => {
        const image = arms(thick);
        const w = thick ? 6 : 4;
        paint(image, 10, from, 10 + w, 45, colour);
        paint(image, 50 - w, from, 50, 45, colour);
        return image;
    };

    it("finds the bare shapes and groups the gloves by style, one drawable per shape", () => {
        const frames = [
            { drawable: 0, image: arms(false) },
            { drawable: 1, image: arms(true) },
            { drawable: 2, image: bare() }, // an empty drawable
            { drawable: 10, image: gloved(false, BLACK, 36) },
            { drawable: 11, image: gloved(true, BLACK, 36) },
            { drawable: 20, image: gloved(false, TAN, 40) },
            { drawable: 21, image: gloved(true, TAN, 40) },
        ];
        const result = Arms.groupGloves(bare(), frames);
        expect(result.shapes).toEqual([0, 1]);
        expect(result.skipped).toEqual([2]);
        expect(result.review).toEqual([]);
        expect(result.styles.map((style) => style.arms)).toEqual([{ 0: 10, 1: 11 }, { 0: 20, 1: 21 }]);
    });

    it("sends a drawable of an unknown shape to review", () => {
        const odd = bare();
        paint(odd, 2, 12, 20, 30, BLACK); // matches no bare shape
        const result = Arms.groupGloves(bare(), [{ drawable: 0, image: arms(false) }, { drawable: 30, image: odd }]);
        expect(result.review).toMatchObject([{ drawable: 30, reason: "shape", style: null }]);
    });
});

describe("classifyLayering and layeringClip", () => {
    const TOP = [60, 40, 30, 255];
    const RED = [200, 20, 20, 255];
    const BLUE = [20, 20, 200, 255];
    // A top from x 15 to 45; open: a gap from x 27 to 33 where the undershirt shows
    const top = (open) => {
        const image = bare();
        paint(image, 15, 12, 45, 45, TOP);
        if (open) paint(image, 27, 12, 33, 45, BACKDROP);
        return image;
    };
    const under = (image, colour, open) => (open ? paint(copy(image), 27, 12, 33, 45, colour) : copy(image));

    it("calls a top closed when nothing of two contrasting undershirts shows, open when they show", () => {
        const closedTop = top(false);
        const closed = Arms.classifyLayering({ base: bare(), none: closedTop, a: under(closedTop, RED, false), b: under(closedTop, BLUE, false) });
        expect(closed).toMatchObject({ mode: "closed", confidence: 1 });
        const openTop = top(true);
        const open = Arms.classifyLayering({ base: bare(), none: openTop, a: under(openTop, RED, true), b: under(openTop, BLUE, true) });
        expect(open.mode).toBe("open");
        expect(open.confidence).toBe(1);
        expect(Arms.classifyLayering({ base: bare(), none: bare(), a: bare(), b: bare() })).toBeNull();
    });

    it("finds undershirts that show through the fabric outside the opening", () => {
        const openTop = top(true);
        const layer = Arms.classifyLayering({ base: bare(), none: openTop, a: under(openTop, RED, true), b: under(openTop, BLUE, true) });
        const fits = under(openTop, RED, true);
        const clips = paint(under(openTop, RED, true), 16, 20, 22, 30, RED); // through the left panel
        expect(Arms.layeringClip({ none: openTop, pair: fits, layer })).toBe(0);
        expect(Arms.layeringClip({ none: openTop, pair: clips, layer })).toBeGreaterThan(0.02);
    });
});

describe("groupUndershirts and chooseProbes", () => {
    // Captured undershirt images: 128 px transparent mattes; a tee cut (wide), a tank cut (narrow), one-offs
    const matte = (x0, y0, x1, y1, colour, shift = 0) => {
        const data = new Uint8Array(128 * 128 * 4);
        for (let y = y0; y < y1; y++) for (let x = x0 + shift; x < x1 + shift; x++) data.set(colour, (y * 128 + x) * 4);
        return { width: 128, height: 128, data };
    };
    const TEE = [20, 20, 100, 110];
    const TANK = [44, 20, 84, 110];
    const items = [
        { drawable: 0, image: matte(...TEE, [188, 186, 177, 255]) }, // light grey-beige
        { drawable: 1, image: matte(...TEE, [30, 30, 32, 255], 1) }, // black, a pixel off centre
        { drawable: 2, image: matte(...TEE, [120, 40, 40, 255]) },
        { drawable: 5, image: matte(...TANK, [250, 250, 250, 255]) },
        { drawable: 6, image: matte(...TANK, [90, 90, 90, 255]) },
        { drawable: 9, image: matte(10, 40, 118, 70, [200, 200, 0, 255]) }, // a scarf: no family
    ];

    it("groups undershirts of one cut into families and leaves one-offs out", () => {
        const result = Arms.groupUndershirts(items);
        expect(result.families.map((family) => family.drawables)).toEqual([[0, 1, 2], [5, 6]]);
        expect(result.review).toEqual([]);
    });

    it("sends members just over the overlap limit to review", () => {
        const almost = { drawable: 3, image: matte(20, 20, 100, 98, [100, 100, 100, 255]) }; // shorter tee, IoU ~0.88
        const result = Arms.groupUndershirts([...items, almost]);
        expect(result.review).toMatchObject([{ drawable: 3, family: 1 }]);
        expect(result.families[0].drawables).not.toContain(3);
    });

    it("picks a dark and a light probe of the fullest family", () => {
        const { families } = Arms.groupUndershirts(items);
        const probes = Arms.chooseProbes(items, families);
        expect(probes.map((probe) => probe.drawable)).toEqual([1, 0]);
        expect(probes[0].colour).toEqual([30, 30, 32]);
        expect(Arms.chooseProbes(items, [])).toBeNull();
    });
});

describe("downsample", () => {
    it("averages blocks down to the width asked", () => {
        const image = paint(frame([0, 0, 0, 255]), 0, 0, 30, 60, [200, 100, 50, 255]);
        const small = Arms.downsample(image, 6);
        expect(small.width).toBe(6);
        expect(Array.from(small.data.subarray(0, 3))).toEqual([200, 100, 50]);
        expect(Array.from(small.data.subarray(5 * 4, 5 * 4 + 3))).toEqual([0, 0, 0]);
    });
});
