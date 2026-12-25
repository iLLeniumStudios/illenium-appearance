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
        return { x: Math.round(centerX - side / 2), y: Math.round(centerY - side / 2), side, centerX, centerY };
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
     * A screenshot (PNG buffer) to a size x size transparent PNG of what is on the ped (hair, overlays: kept on the
     * head): key removal, trim, resample.
     * @returns {Buffer|null} null when nothing but the backdrop was visible
     */
    function processShot(png, { key, size, tolerance, softness }) {
        const image = removeKey(decodePng(png), key, tolerance, softness);
        const region = visibleSquare(image);
        if (!region) return null;
        return encodePng(resampleSquare(image, region, size));
    }

    // Square min (erode) or max (dilate) filter of a 0/1 mask
    function morph(mask, width, height, radius, erode) {
        if (radius <= 0) return mask;
        const out = new Uint8Array(mask.length);
        const horizontal = new Uint8Array(mask.length);
        for (let y = 0; y < height; y++) {
            for (let x = 0; x < width; x++) {
                let value = erode ? 1 : 0;
                for (let dx = -radius; dx <= radius; dx++) {
                    const sx = x + dx;
                    const sample = sx < 0 || sx >= width ? 0 : mask[y * width + sx];
                    if (erode ? sample === 0 : sample === 1) {
                        value = erode ? 0 : 1;
                        break;
                    }
                }
                horizontal[y * width + x] = value;
            }
        }
        for (let y = 0; y < height; y++) {
            for (let x = 0; x < width; x++) {
                let value = erode ? 1 : 0;
                for (let dy = -radius; dy <= radius; dy++) {
                    const sy = y + dy;
                    const sample = sy < 0 || sy >= height ? 0 : horizontal[sy * width + x];
                    if (erode ? sample === 0 : sample === 1) {
                        value = erode ? 0 : 1;
                        break;
                    }
                }
                out[y * width + x] = value;
            }
        }
        return out;
    }

    const maxDifference = (a, i, b, j) => Math.max(Math.abs(a[i] - b[j]), Math.abs(a[i + 1] - b[j + 1]), Math.abs(a[i + 2] - b[j + 2]));

    /**
     * The 0/1 mask of the pixels of `shot` (wearing the piece) that differ from `baseline` (same ped, pose, camera and
     * light without it) by more than `threshold` (largest channel difference), after an opening of `open` px that
     * removes specks and thin halos (shadow and lighting noise, edge flicker).
     */
    function differenceMask(baseline, shot, threshold = 24, open = 1) {
        const { width, height } = shot;
        if (baseline.width !== width || baseline.height !== height) {
            throw new Error(`baseline is ${baseline.width}x${baseline.height}, shot is ${width}x${height}`);
        }
        const mask = new Uint8Array(width * height);
        const a = baseline.data;
        const b = shot.data;
        for (let p = 0, i = 0; p < mask.length; p++, i += 4) {
            mask[p] = maxDifference(a, i, b, i) > threshold ? 1 : 0;
        }
        return morph(morph(mask, width, height, open, true), width, height, open, false);
    }

    /** RGBA image of `shot`'s colours where `mask` is set, with a `feather` px soft edge (inward only) */
    function composeMatte(mask, shot, feather = 1) {
        const { width, height } = shot;
        const b = shot.data;
        const out = new Uint8Array(b.length);
        for (let y = 0; y < height; y++) {
            for (let x = 0; x < width; x++) {
                const p = y * width + x;
                if (!mask[p]) continue;
                let alpha = 1;
                if (feather > 0) {
                    let sum = 0;
                    let count = 0;
                    for (let dy = -feather; dy <= feather; dy++) {
                        for (let dx = -feather; dx <= feather; dx++) {
                            const sx = x + dx;
                            const sy = y + dy;
                            count++;
                            if (sx >= 0 && sy >= 0 && sx < width && sy < height) sum += mask[sy * width + sx];
                        }
                    }
                    alpha = sum / count;
                }
                const i = p * 4;
                out[i] = b[i];
                out[i + 1] = b[i + 1];
                out[i + 2] = b[i + 2];
                out[i + 3] = Math.round(alpha * b[i + 3]);
            }
        }
        return { width, height, data: out };
    }

    /** Difference matting (`differenceMask`, then `composeMatte`): a new RGBA image with the shot's colours */
    function matteDifference(baseline, shot, { threshold = 24, open = 1, feather = 1 } = {}) {
        return composeMatte(differenceMask(baseline, shot, threshold, open), shot, feather);
    }

    /**
     * Clean-up of what the head and neck leave in the mask of a piece worn below them (tops, legs, bags, ...), only in
     * the rows above `zoneBottom` (the neck on screen). There a masked pixel is dropped when the baseline explains it:
     *   - its colour is within `tolerance` of a baseline pixel up to `radius` px away (the head moved a little), or
     *   - it has the skin's hue (within `chroma`; the skin is measured on the baseline's non-backdrop pixels of the zone)
     *     at 0.35-1.6 times the skin's brightness (neck skin that belongs to the garment's model, shadows on the head);
     * then every masked region lying entirely in the zone (not joined to the piece below it) is dropped.
     * Changes `mask` in place and returns it.
     */
    function removeRemnants(mask, baseline, shot, { zoneBottom, radius = 3, tolerance = 40, chroma = 0.045 } = {}) {
        const { width, height } = shot;
        const bottom = Math.max(0, Math.min(height, Math.round(zoneBottom ?? 0)));
        if (bottom === 0) return mask;
        const explained = explainer(baseline, shot, bottom, { radius, tolerance, chroma });
        for (let y = 0; y < bottom; y++) {
            for (let x = 0; x < width; x++) {
                if (mask[y * width + x] && explained(x, y)) mask[y * width + x] = 0;
            }
        }
        // Regions of the zone not joined to the piece below the zone (8-connected)
        const visited = new Uint8Array(bottom * width);
        const stack = [];
        const region = [];
        for (let start = 0; start < bottom * width; start++) {
            if (!mask[start] || visited[start]) continue;
            let anchored = false;
            region.length = 0;
            stack.push(start);
            visited[start] = 1;
            while (stack.length) {
                const p = stack.pop();
                region.push(p);
                const x = p % width;
                const y = (p - x) / width;
                for (let dy = -1; dy <= 1; dy++) {
                    const ny = y + dy;
                    if (ny < 0 || ny >= height) continue;
                    for (let dx = -1; dx <= 1; dx++) {
                        const nx = x + dx;
                        if (nx < 0 || nx >= width) continue;
                        const q = ny * width + nx;
                        if (!mask[q]) continue;
                        if (ny >= bottom) {
                            anchored = true;
                        } else if (!visited[q]) {
                            visited[q] = 1;
                            stack.push(q);
                        }
                    }
                }
            }
            if (!anchored) for (const p of region) mask[p] = 0;
        }
        return mask;
    }

    /**
     * `(x, y) => boolean`: whether the baseline explains a shot pixel: within `tolerance` of a baseline pixel up to
     * `radius` px away (the ped moved a little), or the skin's hue (measured on the baseline's non-backdrop pixels of
     * the first `rows` rows) at 0.35-1.6 times the skin's brightness.
     */
    function explainer(baseline, shot, rows, { radius = 3, tolerance = 40, chroma = 0.045 } = {}) {
        const { width, height } = shot;
        const a = baseline.data;
        const b = shot.data;
        // Skin model: the baseline's pixels that differ from the backdrop (its corner pixel)
        let skinR = 0;
        let skinG = 0;
        let skinLuma = 0;
        let skinCount = 0;
        for (let p = 0, end = Math.min(height, rows) * width; p < end; p++) {
            const i = p * 4;
            if (maxDifference(a, i, a, 0) <= 24) continue;
            const sum = a[i] + a[i + 1] + a[i + 2] || 1;
            skinR += a[i] / sum;
            skinG += a[i + 1] / sum;
            skinLuma += sum;
            skinCount++;
        }
        const hasSkin = skinCount >= 16;
        if (hasSkin) {
            skinR /= skinCount;
            skinG /= skinCount;
            skinLuma /= skinCount;
        }
        return (x, y) => {
            const i = (y * width + x) * 4;
            if (hasSkin) {
                const sum = b[i] + b[i + 1] + b[i + 2] || 1;
                const luma = sum / skinLuma;
                if (Math.abs(b[i] / sum - skinR) + Math.abs(b[i + 1] / sum - skinG) <= chroma && luma >= 0.35 && luma <= 1.6) return true;
            }
            for (let sy = Math.max(0, y - radius); sy <= Math.min(height - 1, y + radius); sy++) {
                for (let sx = Math.max(0, x - radius); sx <= Math.min(width - 1, x + radius); sx++) {
                    if (maxDifference(b, i, a, (sy * width + sx) * 4) <= tolerance) return true;
                }
            }
            return false;
        };
    }

    /** The 8-connected regions of a mask: arrays of pixel indices, largest first */
    function regions(mask, width, height) {
        const visited = new Uint8Array(mask.length);
        const found = [];
        const stack = [];
        for (let start = 0; start < mask.length; start++) {
            if (!mask[start] || visited[start]) continue;
            const region = [];
            stack.push(start);
            visited[start] = 1;
            while (stack.length) {
                const p = stack.pop();
                region.push(p);
                const x = p % width;
                const y = (p - x) / width;
                for (let dy = -1; dy <= 1; dy++) {
                    const ny = y + dy;
                    if (ny < 0 || ny >= height) continue;
                    for (let dx = -1; dx <= 1; dx++) {
                        const nx = x + dx;
                        if (nx < 0 || nx >= width) continue;
                        const q = ny * width + nx;
                        if (mask[q] && !visited[q]) {
                            visited[q] = 1;
                            stack.push(q);
                        }
                    }
                }
            }
            found.push(region);
        }
        return found.sort((a, b) => b.length - a.length);
    }

    /**
     * Clean-up for pieces worn on the head (masks, hats, glasses, ears): eyes and face the piece does not cover differ
     * between frames (blinks, eye movement) and would float beside it. Every region smaller than `minShare` of the largest
     * one is dropped when the baseline explains at least half its pixels (`explainer`); earrings, lenses and other parts
     * of the piece are not skin and stay. Changes `mask` in place and returns it.
     */
    function removeIslands(mask, baseline, shot, { minShare = 0.1 } = {}) {
        const { width, height } = shot;
        const found = regions(mask, width, height);
        if (found.length < 2) return mask;
        const explained = explainer(baseline, shot, height);
        const limit = found[0].length * minShare;
        for (const region of found) {
            if (region.length >= limit) continue;
            let count = 0;
            for (const p of region) if (explained(p % width, Math.floor(p / width))) count++;
            if (count * 2 >= region.length) for (const p of region) mask[p] = 0;
        }
        return mask;
    }

    function countMask(mask) {
        let count = 0;
        for (let p = 0; p < mask.length; p++) count += mask[p];
        return count;
    }

    /** The box { x0, y0, x1, y1 } (inclusive) around the mask's set pixels, null when none is set */
    function maskBox(mask, width, height) {
        let x0 = width;
        let y0 = height;
        let x1 = -1;
        let y1 = -1;
        for (let y = 0, p = 0; y < height; y++) {
            for (let x = 0; x < width; x++, p++) {
                if (!mask[p]) continue;
                if (x < x0) x0 = x;
                if (x > x1) x1 = x;
                if (y < y0) y0 = y;
                y1 = y;
            }
        }
        return x1 < 0 ? null : { x0, y0, x1, y1 };
    }

    /**
     * Skin key for pieces worn on the head: `skinKey` is the same frame (piece, pose, camera, light) with only the
     * stand-in's skin tone and eye colour changed.
     * - Every masked pixel that differs between the two by more than `threshold` is skin or eyes seen around or under the
     *   piece (faces, ears, the shadow of a brim on the face), not the piece: it is dropped.
     * - A hole of the mask enclosed by it (not reaching the frame's border) whose pixels mostly (`coveredShare`) stayed
     *   the same through the skin change, over the head (not `backdrop`, its colour), is the piece where its colour
     *   happens to match the skin of the baseline (masks): it is filled. Holes showing skin (a lens) or the backdrop
     *   (an earring's ring) stay.
     * An opening of `open` px then removes what is left of the edges. Changes `mask` in place.
     */
    function removeSkin(mask, shot, skinKey, { threshold = 12, open = 1, backdrop, coveredShare = 0.9 } = {}) {
        const { width, height } = shot;
        if (skinKey.width !== width || skinKey.height !== height) {
            throw new Error(`skin key is ${skinKey.width}x${skinKey.height}, shot is ${width}x${height}`);
        }
        // Everything happens inside the mask's box: a hole reaching the box's edge reaches the outside
        const box = maskBox(mask, width, height);
        if (!box) return mask;
        const a = shot.data;
        const b = skinKey.data;
        const boxWidth = box.x1 - box.x0 + 1;
        const boxHeight = box.y1 - box.y0 + 1;
        const at = (bp) => (box.y0 + Math.floor(bp / boxWidth)) * width + box.x0 + (bp % boxWidth);
        // Unmasked pixels that stayed the same through the skin change over the head (not the backdrop): maybe the piece
        const covered = new Uint8Array(boxWidth * boxHeight);
        const free = new Uint8Array(boxWidth * boxHeight); // unmasked after the skin is dropped
        for (let bp = 0; bp < covered.length; bp++) {
            const p = at(bp);
            const i = p * 4;
            if (maxDifference(a, i, b, i) > threshold) {
                mask[p] = 0;
            } else if (!mask[p] && !(backdrop && maxDifference(a, i, backdrop, 0) <= 24)) {
                covered[bp] = 1;
            }
            free[bp] = mask[p] ? 0 : 1;
        }
        // Holes: 4-connected components of unmasked pixels; the ones touching the box's edge are the outside
        const queue = new Int32Array(covered.length);
        for (let start = 0; start < free.length; start++) {
            if (free[start] !== 1) continue;
            free[start] = 2;
            queue[0] = start;
            let head = 0;
            let tail = 1;
            let coveredCount = 0;
            let enclosed = true;
            while (head < tail) {
                const bp = queue[head++];
                coveredCount += covered[bp];
                const x = bp % boxWidth;
                const y = (bp - x) / boxWidth;
                if (x === 0 || y === 0 || x === boxWidth - 1 || y === boxHeight - 1) enclosed = false;
                if (x > 0 && free[bp - 1] === 1) (free[bp - 1] = 2), (queue[tail++] = bp - 1);
                if (x < boxWidth - 1 && free[bp + 1] === 1) (free[bp + 1] = 2), (queue[tail++] = bp + 1);
                if (y > 0 && free[bp - boxWidth] === 1) (free[bp - boxWidth] = 2), (queue[tail++] = bp - boxWidth);
                if (y < boxHeight - 1 && free[bp + boxWidth] === 1) (free[bp + boxWidth] = 2), (queue[tail++] = bp + boxWidth);
            }
            if (!enclosed || coveredCount < coveredShare * tail) continue;
            for (let k = 0; k < tail; k++) {
                if (covered[queue[k]]) mask[at(queue[k])] = 1;
            }
        }
        const opened = morph(morph(mask, width, height, open, true), width, height, open, false);
        mask.set(opened);
        return mask;
    }

    /** Whether the mask reaches within `margin` px of the frame's border: the piece may go on outside the frame */
    function touchesBorder(mask, width, height, margin = 2) {
        const m = Math.max(1, margin);
        for (let y = 0; y < height; y++) {
            const row = y * width;
            if (y < m || y >= height - m) {
                for (let x = 0; x < width; x++) if (mask[row + x]) return true;
                continue;
            }
            for (let x = 0; x < m; x++) if (mask[row + x] || mask[row + width - 1 - x]) return true;
        }
        return false;
    }

    /**
     * The square region of the output canvas for a slot, centred on the visible pixels: `side` px wide, so every piece of
     * a slot keeps the same scale; grown when the piece is bigger; shrunk (the piece enlarged) when the piece spans less
     * than `minExtent` of it, so badges and pins stay visible. `scale`: the image's scale against the slot's standard.
     */
    function slotSquare(image, side, minExtent = 0) {
        const visible = visibleSquare(image);
        if (!visible) return null;
        if (visible.side >= side) return { ...visible, scale: side / visible.side };
        const target = visible.side < side * minExtent ? visible.side / minExtent : side;
        return {
            x: Math.round(visible.centerX - target / 2),
            y: Math.round(visible.centerY - target / 2),
            side: Math.round(target),
            scale: side / Math.round(target),
        };
    }

    /**
     * A garment: difference matte of `shot` (PNG buffer) against the decoded `baseline`, placed on the slot's canvas and
     * resampled to size x size. Options:
     *   canvas: the slot's canvas as a share of the frame's shorter side at the standard framing (0.05-2);
     *   zoom: how much farther the camera stood than at the standard framing (re-shoot of a piece that left the frame);
     *     the canvas shrinks by it, so the piece keeps the standard scale where it fits;
     *   neck: the neck's height on screen (0-1 from the top) for pieces worn below the head (removeRemnants);
     *   head: a piece worn on the head (removeIslands);
     *   skinKey: the decoded frame of the piece with the stand-in's skin and eyes changed (removeSkin), whose pixels
     *     count as changed above skinKeyThreshold (default 12);
     * Pixels of the shot showing the backdrop (the colour of the baseline's top-left corner) are never the piece.
     *   minExtent: a piece spanning less than this share of the canvas is enlarged to it (scale above 1);
     *   minArea: at or below this share of the standard canvas the piece counts as empty;
     *   allowEdge: keep a piece that touches the frame's border (else answer "edge": shoot it from farther away).
     * @returns {{ status: "ok", png: Buffer, colour: string | null, scale: number, edge: boolean } | { status: "empty", area: number } | { status: "edge" }}
     *   scale: the image's scale against the slot's standard (1; below 1 when the piece needed a bigger canvas, above 1
     *   when it was enlarged)
     */
    function processGarment(baseline, png, {
        size, canvas = 0.6, zoom = 1, threshold, open, feather, neck, head = false, skinKey, skinKeyThreshold = 12, minArea = 0.002,
        minExtent = 0, allowEdge = true, edgeMargin = 2,
    }) {
        const shot = decodePng(png);
        const { width, height } = shot;
        const mask = differenceMask(baseline, shot, threshold, open);
        // Where the shot shows the backdrop, something of the stand-in moved away (hair strands): never the piece
        const backdrop = baseline.data.slice(0, 3);
        for (let p = 0; p < mask.length; p++) {
            if (mask[p] && maxDifference(shot.data, p * 4, backdrop, 0) <= 24) mask[p] = 0;
        }
        if (skinKey) removeSkin(mask, shot, skinKey, { threshold: skinKeyThreshold, open, backdrop });
        if (neck > 0 && neck < 1) removeRemnants(mask, baseline, shot, { zoneBottom: neck * height });
        if (head) removeIslands(mask, baseline, shot);
        const side = Math.max(8, Math.round((Math.max(0.05, Math.min(2, canvas)) * Math.min(width, height)) / Math.max(1, zoom)));
        const area = countMask(mask) / (side * side);
        if (area <= minArea) return { status: "empty", area };
        const edge = touchesBorder(mask, width, height, edgeMargin);
        if (edge && !allowEdge) return { status: "edge" };
        const image = composeMatte(mask, shot, feather);
        const region = slotSquare(image, side, minExtent);
        const output = resampleSquare(image, region, size);
        return { status: "ok", png: encodePng(output), colour: mainColour(output), scale: region.scale, edge };
    }

    /**
     * The colour a garment has the most of, as "rrggbb" (the editor's colour dots and filter), or null when nothing is
     * opaque. Counted in coarse steps of 32 per channel and averaged inside the winner, so folds and shadows of one cloth
     * count together and a print does not mix into it.
     */
    function mainColour({ data }) {
        const counts = new Uint32Array(512);
        const sums = new Float64Array(512 * 3);
        let best = -1;
        for (let i = 0; i < data.length; i += 4) {
            if (data[i + 3] < 200) continue;
            const bin = ((data[i] >> 5) << 6) | ((data[i + 1] >> 5) << 3) | (data[i + 2] >> 5);
            counts[bin]++;
            for (let c = 0; c < 3; c++) sums[bin * 3 + c] += data[i + c];
            if (best < 0 || counts[bin] > counts[best]) best = bin;
        }
        if (best < 0) return null;
        const channel = (c) => Math.round(sums[best * 3 + c] / counts[best]).toString(16).padStart(2, "0");
        return channel(0) + channel(1) + channel(2);
    }

    /** The bytes of a `data:image/png;base64,...` URI, or null */
    function fromDataUri(uri) {
        if (typeof uri !== "string") return null;
        const match = /^data:image\/png;base64,([A-Za-z0-9+/=]+)$/.exec(uri);
        return match ? Buffer.from(match[1], "base64") : null;
    }

    globalThis.IlleniumThumbnailImage = {
        decodePng,
        encodePng,
        removeKey,
        visibleSquare,
        resampleSquare,
        processShot,
        differenceMask,
        composeMatte,
        matteDifference,
        removeRemnants,
        removeIslands,
        removeSkin,
        touchesBorder,
        slotSquare,
        processGarment,
        mainColour,
        fromDataUri,
    };
})();
