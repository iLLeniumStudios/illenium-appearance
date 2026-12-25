// server/thumbnails/image.js: PNG codec, chroma key and trimming of the thumbnail capture studio.
// From tests/: bun test js
import { describe, expect, it } from "bun:test";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";
import { fileURLToPath } from "node:url";
import zlib from "node:zlib";
import vm from "node:vm";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const context = { require: createRequire(import.meta.url), Buffer, Uint8Array, Uint32Array, Math, Error, globalThis: {} };
vm.runInNewContext(readFileSync(path.join(root, "server/thumbnails/image.js"), "utf8"), context);
const Image = context.globalThis.IlleniumThumbnailImage;

const KEY = [0, 177, 64];

function solid(width, height, rgba) {
    const data = new Uint8Array(width * height * 4);
    for (let i = 0; i < data.length; i += 4) data.set(rgba, i);
    return { width, height, data };
}

function paint(image, x0, y0, x1, y1, rgba) {
    for (let y = y0; y < y1; y++) for (let x = x0; x < x1; x++) image.data.set(rgba, (y * image.width + x) * 4);
}

// An RGB PNG written with the Up (2) and Paeth (4) filters, like other encoders produce
function rgbPng(width, height, pixel) {
    const stride = width * 3;
    const rows = [];
    let previous = new Uint8Array(stride);
    for (let y = 0; y < height; y++) {
        const row = new Uint8Array(stride);
        for (let x = 0; x < width; x++) row.set(pixel(x, y), x * 3);
        const filter = y % 2 === 0 ? 2 : 4;
        const encoded = new Uint8Array(stride + 1);
        encoded[0] = filter;
        for (let i = 0; i < stride; i++) {
            const left = i >= 3 ? row[i - 3] : 0;
            const up = previous[i];
            const upLeft = i >= 3 ? previous[i - 3] : 0;
            let predictor = up;
            if (filter === 4) {
                const p = left + up - upLeft;
                const pa = Math.abs(p - left);
                const pb = Math.abs(p - up);
                const pc = Math.abs(p - upLeft);
                predictor = pa <= pb && pa <= pc ? left : pb <= pc ? up : upLeft;
            }
            encoded[i + 1] = (row[i] - predictor) & 0xff;
        }
        rows.push(encoded);
        previous = row;
    }
    const png = Image.encodePng(solid(width, height, [0, 0, 0, 255]));
    // Reuse the encoder's chunk layout: swap IHDR colour type and IDAT
    const ihdr = Buffer.alloc(13);
    ihdr.writeUInt32BE(width, 0);
    ihdr.writeUInt32BE(height, 4);
    ihdr[8] = 8;
    ihdr[9] = 2;
    const chunk = (type, body) => {
        const header = Buffer.alloc(8);
        header.writeUInt32BE(body.length, 0);
        header.write(type, 4, "latin1");
        return Buffer.concat([header, body, Buffer.alloc(4)]);
    };
    return Buffer.concat([png.subarray(0, 8), chunk("IHDR", ihdr), chunk("IDAT", zlib.deflateSync(Buffer.concat(rows))), chunk("IEND", Buffer.alloc(0))]);
}

describe("PNG codec", () => {
    it("round-trips RGBA pixels", () => {
        const image = solid(7, 5, [10, 20, 30, 255]);
        paint(image, 2, 1, 5, 4, [200, 100, 50, 128]);
        const decoded = Image.decodePng(Image.encodePng(image));
        expect(decoded.width).toBe(7);
        expect(decoded.height).toBe(5);
        expect(Array.from(decoded.data)).toEqual(Array.from(image.data));
    });

    it("decodes RGB PNGs with Up and Paeth filters", () => {
        const pixel = (x, y) => [(x * 37 + y) & 0xff, (y * 53) & 0xff, (x * y) & 0xff];
        const decoded = Image.decodePng(rgbPng(9, 6, pixel));
        for (let y = 0; y < 6; y++) {
            for (let x = 0; x < 9; x++) {
                expect(Array.from(decoded.data.subarray((y * 9 + x) * 4, (y * 9 + x) * 4 + 4))).toEqual([...pixel(x, y), 255]);
            }
        }
    });

    it("refuses what is not a PNG", () => {
        expect(() => Image.decodePng(Buffer.from("hello world, this is not a png file"))).toThrow();
        expect(Image.fromDataUri("data:image/jpeg;base64,AAAA")).toBeNull();
    });
});

describe("processShot", () => {
    it("removes the backdrop and trims a square around the piece", () => {
        const shot = solid(200, 100, [...KEY, 255]);
        paint(shot, 120, 20, 160, 60, [180, 30, 30, 255]);
        const output = Image.decodePng(Image.processShot(Image.encodePng(shot), { key: KEY, size: 32, tolerance: 90, softness: 60 }));
        expect(output.width).toBe(32);
        expect(output.height).toBe(32);
        // corners are backdrop (transparent), the centre is the piece (opaque red)
        expect(output.data[3]).toBe(0);
        const centre = (16 * 32 + 16) * 4;
        expect(Array.from(output.data.subarray(centre, centre + 4))).toEqual([180, 30, 30, 255]);
    });

    it("answers null when only the backdrop is visible", () => {
        expect(Image.processShot(Image.encodePng(solid(20, 20, [...KEY, 255])), { key: KEY, size: 16 })).toBeNull();
    });

    it("takes the key colour's spill off edge pixels", () => {
        const image = solid(1, 1, [120, 200, 110, 255]);
        Image.removeKey(image, KEY, 90, 60);
        expect(image.data[1]).toBe(120);
    });

    it("reads screenshot-basic data URIs", () => {
        const png = Image.encodePng(solid(2, 2, [1, 2, 3, 255]));
        expect(Image.fromDataUri(`data:image/png;base64,${png.toString("base64")}`).equals(png)).toBe(true);
    });
});

describe("main colour", () => {
    it("is the cloth's, not its print's, its shadow's or the transparent surroundings'", () => {
        const image = solid(40, 40, [0, 255, 0, 0]);
        paint(image, 5, 5, 35, 35, [40, 44, 90, 255]);
        paint(image, 5, 30, 35, 35, [10, 12, 30, 255]);
        paint(image, 12, 12, 24, 24, [230, 30, 30, 255]);
        expect(Image.mainColour(image)).toBe("282c5a");
        expect(Image.mainColour(solid(4, 4, [255, 0, 0, 40]))).toBeNull();
    });
});
