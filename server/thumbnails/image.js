// Image processing of the thumbnail capture studio (README "Clothing thumbnails"): PNG decode / encode with Node's zlib,
// chroma key removal, trimming to the piece and resizing. No dependencies: FiveM's server runtime is Node, and the
// resource must not need a yarn install. Pure (no FiveM globals): tests/js/thumbnail_image.test.mjs loads it with Bun.
// Exposed as globalThis.IlleniumThumbnailImage for server/thumbnails/capture.js (one JS context per resource).
"use strict";

(() => {
    const zlib = require("zlib");

    const PNG_SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

    const CRC_TABLE = (() => {
        const table = new Uint32Array(256);
        for (let n = 0; n < 256; n++) {
            let c = n;
            for (let k = 0; k < 8; k++) {
                c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
            }
            table[n] = c >>> 0;
        }
        return table;
    })();

    function crc32(buffers) {
        let crc = 0xffffffff;
        for (const buffer of buffers) {
            for (let i = 0; i < buffer.length; i++) {
                crc = CRC_TABLE[(crc ^ buffer[i]) & 0xff] ^ (crc >>> 8);
            }
        }
        return (crc ^ 0xffffffff) >>> 0;
    }

    function paeth(a, b, c) {
        const p = a + b - c;
        const pa = Math.abs(p - a);
        const pb = Math.abs(p - b);
        const pc = Math.abs(p - c);
        if (pa <= pb && pa <= pc) return a;
        return pb <= pc ? b : c;
    }

    /**
     * Decodes an 8-bit, non-interlaced RGB or RGBA PNG (what screenshot-basic writes).
     * @returns {{ width: number, height: number, data: Uint8Array }} RGBA pixels
     */
    function decodePng(buffer) {
        if (!Buffer.isBuffer(buffer) || buffer.length < 33 || !buffer.subarray(0, 8).equals(PNG_SIGNATURE)) {
            throw new Error("not a PNG");
        }
        let offset = 8;
        let width = 0;
        let height = 0;
        let colorType = -1;
        const idat = [];
        while (offset + 8 <= buffer.length) {
            const length = buffer.readUInt32BE(offset);
            const type = buffer.toString("latin1", offset + 4, offset + 8);
            const body = buffer.subarray(offset + 8, offset + 8 + length);
            if (body.length !== length) throw new Error("truncated PNG");
            if (type === "IHDR") {
                width = body.readUInt32BE(0);
                height = body.readUInt32BE(4);
                const bitDepth = body[8];
                colorType = body[9];
                const interlace = body[12];
                if (bitDepth !== 8 || (colorType !== 2 && colorType !== 6) || interlace !== 0) {
                    throw new Error(`unsupported PNG (bit depth ${bitDepth}, colour type ${colorType}, interlace ${interlace})`);
                }
            } else if (type === "IDAT") {
                idat.push(body);
            } else if (type === "IEND") {
                break;
            }
            offset += 12 + length;
        }
        if (!width || !height || colorType < 0 || idat.length === 0) throw new Error("incomplete PNG");
        if (width * height > 8192 * 8192) throw new Error("PNG too large");

        const channels = colorType === 6 ? 4 : 3;
        const stride = width * channels;
        const raw = zlib.inflateSync(Buffer.concat(idat));
        if (raw.length < (stride + 1) * height) throw new Error("truncated PNG data");

        const pixels = new Uint8Array(stride * height);
        for (let y = 0; y < height; y++) {
            const filter = raw[y * (stride + 1)];
            const source = y * (stride + 1) + 1;
            const row = y * stride;
            const previous = row - stride;
            for (let x = 0; x < stride; x++) {
                const value = raw[source + x];
                const left = x >= channels ? pixels[row + x - channels] : 0;
                const up = y > 0 ? pixels[previous + x] : 0;
                const upLeft = y > 0 && x >= channels ? pixels[previous + x - channels] : 0;
                let decoded;
                switch (filter) {
                    case 0: decoded = value; break;
                    case 1: decoded = value + left; break;
                    case 2: decoded = value + up; break;
                    case 3: decoded = value + ((left + up) >> 1); break;
                    case 4: decoded = value + paeth(left, up, upLeft); break;
                    default: throw new Error(`bad PNG filter ${filter}`);
                }
                pixels[row + x] = decoded & 0xff;
            }
        }
        if (channels === 4) return { width, height, data: pixels };
        const rgba = new Uint8Array(width * height * 4);
        for (let i = 0, j = 0; i < pixels.length; i += 3, j += 4) {
            rgba[j] = pixels[i];
            rgba[j + 1] = pixels[i + 1];
            rgba[j + 2] = pixels[i + 2];
            rgba[j + 3] = 255;
        }
        return { width, height, data: rgba };
    }

    function chunk(type, body) {
        const header = Buffer.alloc(8);
        header.writeUInt32BE(body.length, 0);
        header.write(type, 4, "latin1");
        const crc = Buffer.alloc(4);
        crc.writeUInt32BE(crc32([header.subarray(4), body]), 0);
        return Buffer.concat([header, body, crc]);
    }

    /** Encodes RGBA pixels as an 8-bit RGBA PNG (Sub filter on every row). */
    function encodePng({ width, height, data }) {
        const stride = width * 4;
        const raw = Buffer.alloc((stride + 1) * height);
        for (let y = 0; y < height; y++) {
            const target = y * (stride + 1);
            raw[target] = 1;
            for (let x = 0; x < stride; x++) {
                const value = data[y * stride + x];
                const left = x >= 4 ? data[y * stride + x - 4] : 0;
                raw[target + 1 + x] = (value - left) & 0xff;
            }
        }
        const ihdr = Buffer.alloc(13);
        ihdr.writeUInt32BE(width, 0);
        ihdr.writeUInt32BE(height, 4);
        ihdr[8] = 8;
        ihdr[9] = 6;
        return Buffer.concat([
            PNG_SIGNATURE,
            chunk("IHDR", ihdr),
            chunk("IDAT", zlib.deflateSync(raw, { level: 9 })),
            chunk("IEND", Buffer.alloc(0)),
        ]);
    }

    /**
     * Makes pixels close to the key colour transparent (in place). Within `tolerance` (RGB distance) a pixel is fully
     * transparent, beyond tolerance + softness fully opaque, partly transparent between. Edge pixels lose the key
     * colour's spill: its dominant channel is capped at the brightest other channel.
     */
    function removeKey(image, key, tolerance = 90, softness = 60) {
        const { data } = image;
        const [kr, kg, kb] = key;
        const dominant = kg >= kr && kg >= kb ? 1 : kr >= kb ? 0 : 2;
        for (let i = 0; i < data.length; i += 4) {
            const dr = data[i] - kr;
            const dg = data[i + 1] - kg;
            const db = data[i + 2] - kb;
            const distance = Math.sqrt(dr * dr + dg * dg + db * db);
            if (distance <= tolerance) {
                data[i + 3] = 0;
                continue;
            }
            if (distance < tolerance + softness) {
                data[i + 3] = Math.round((data[i + 3] * (distance - tolerance)) / softness);
            }
            if (distance < tolerance + softness * 3) {
                const others = [data[i], data[i + 1], data[i + 2]].filter((_, channel) => channel !== dominant);
                const cap = Math.max(others[0], others[1]);
                if (data[i + dominant] > cap) data[i + dominant] = cap;
            }
        }
        return image;
    }

    /**
     * The smallest square around the visible pixels (alpha above `threshold`), grown by `padding` (fraction of the
     * side) and centred; may extend past the image. null when nothing is visible.
     */
    function visibleSquare(image, threshold = 8, padding = 0.06) {
        const { width, height, data } = image;
        let minX = width;
        let minY = height;
        let maxX = -1;
        let maxY = -1;
        for (let y = 0; y < height; y++) {
            for (let x = 0; x < width; x++) {
                if (data[(y * width + x) * 4 + 3] > threshold) {
                    if (x < minX) minX = x;
                    if (x > maxX) maxX = x;
                    if (y < minY) minY = y;
                    if (y > maxY) maxY = y;
                }
            }
        }
        if (maxX < 0) return null;
        const side = Math.ceil(Math.max(maxX - minX + 1, maxY - minY + 1) * (1 + 2 * padding));
        const centerX = (minX + maxX + 1) / 2;
        const centerY = (minY + maxY + 1) / 2;
        return { x: Math.round(centerX - side / 2), y: Math.round(centerY - side / 2), side };
    }

    /**
     * Resamples the square region of `image` to size x size (box filter with alpha-weighted colour, so transparent
     * pixels do not darken edges). Pixels outside the image count as transparent.
     */
    function resampleSquare(image, region, size) {
        const { width, height, data } = image;
        const out = new Uint8Array(size * size * 4);
        const scale = region.side / size;
        for (let oy = 0; oy < size; oy++) {
            const y0 = region.y + oy * scale;
            const y1 = y0 + scale;
            for (let ox = 0; ox < size; ox++) {
                const x0 = region.x + ox * scale;
                const x1 = x0 + scale;
                let r = 0;
                let g = 0;
                let b = 0;
                let a = 0;
                let area = 0;
                for (let sy = Math.floor(y0); sy < Math.ceil(y1); sy++) {
                    const wy = Math.min(y1, sy + 1) - Math.max(y0, sy);
                    for (let sx = Math.floor(x0); sx < Math.ceil(x1); sx++) {
                        const w = (Math.min(x1, sx + 1) - Math.max(x0, sx)) * wy;
                        area += w;
                        if (sx < 0 || sy < 0 || sx >= width || sy >= height) continue;
                        const i = (sy * width + sx) * 4;
                        const alpha = data[i + 3] * w;
                        r += data[i] * alpha;
                        g += data[i + 1] * alpha;
                        b += data[i + 2] * alpha;
                        a += alpha;
                    }
                }
                const o = (oy * size + ox) * 4;
                if (a > 0) {
                    out[o] = Math.round(r / a);
                    out[o + 1] = Math.round(g / a);
                    out[o + 2] = Math.round(b / a);
                    out[o + 3] = Math.round(a / area);
                }
            }
        }
        return { width: size, height: size, data: out };
    }

    /**
     * A screenshot (PNG buffer) to a size x size transparent PNG of the piece: key removal, trim, resample.
     * @returns {Buffer|null} null when nothing but the backdrop was visible
     */
    function processShot(png, { key, size, tolerance, softness }) {
        const image = removeKey(decodePng(png), key, tolerance, softness);
        const region = visibleSquare(image);
        if (!region) return null;
        return encodePng(resampleSquare(image, region, size));
    }

    /** The bytes of a `data:image/png;base64,...` URI, or null */
    function fromDataUri(uri) {
        if (typeof uri !== "string") return null;
        const match = /^data:image\/png;base64,([A-Za-z0-9+/=]+)$/.exec(uri);
        return match ? Buffer.from(match[1], "base64") : null;
    }

    globalThis.IlleniumThumbnailImage = { decodePng, encodePng, removeKey, visibleSquare, resampleSquare, processShot, fromDataUri };
})();
