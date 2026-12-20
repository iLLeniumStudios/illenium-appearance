// Arms and gloves analysis of the capture studio (README "Capture studio", docs/capture-studio.md), on frames of the
// frozen stand-in without body meshes (components at -1, head kept):
//   scoreArms: how well an arms drawable fits a top (tops without GTA's forced-component data, i.e. addon packs);
//   groupGloves: which arms drawables are bare arm shapes and which are gloves, grouped into glove styles
//     (Config.GloveArms: one gloved drawable per style and shape).
// Frames are downsampled first (`downsample`): the analysis needs shapes and colours, not detail. Pure (no FiveM
// globals): tests/js loads it with Bun. Exposed as globalThis.IlleniumArmsAnalysis.
"use strict";

(() => {
    const maxDifference = (a, i, b, j) => Math.max(Math.abs(a[i] - b[j]), Math.abs(a[i + 1] - b[j + 1]), Math.abs(a[i + 2] - b[j + 2]));

    /** A box-filtered copy at most `maxWidth` px wide (the same image when it is narrower) */
    function downsample(image, maxWidth = 480) {
        const factor = Math.ceil(image.width / maxWidth);
        if (factor <= 1) return image;
        const width = Math.floor(image.width / factor);
        const height = Math.floor(image.height / factor);
        const data = new Uint8Array(width * height * 4);
        const count = factor * factor;
        for (let y = 0; y < height; y++) {
            for (let x = 0; x < width; x++) {
                let r = 0;
                let g = 0;
                let b = 0;
                for (let sy = y * factor; sy < (y + 1) * factor; sy++) {
                    for (let sx = x * factor; sx < (x + 1) * factor; sx++) {
                        const i = (sy * image.width + sx) * 4;
                        r += image.data[i];
                        g += image.data[i + 1];
                        b += image.data[i + 2];
                    }
                }
                const o = (y * width + x) * 4;
                data[o] = Math.round(r / count);
                data[o + 1] = Math.round(g / count);
                data[o + 2] = Math.round(b / count);
                data[o + 3] = 255;
            }
        }
        return { width, height, data };
    }

    /** 0/1 mask of the pixels of `image` that differ from `reference` by more than `threshold` */
    function differs(image, reference, threshold) {
        const mask = new Uint8Array(image.width * image.height);
        for (let p = 0, i = 0; p < mask.length; p++, i += 4) mask[p] = maxDifference(image.data, i, reference.data, i) > threshold ? 1 : 0;
        return mask;
    }

    /** 0/1 mask of the pixels of `image` that are not the backdrop (its corner pixel) */
    function notBackdrop(image, threshold) {
        const mask = new Uint8Array(image.width * image.height);
        for (let p = 0, i = 0; p < mask.length; p++, i += 4) mask[p] = maxDifference(image.data, i, image.data, 0) > threshold ? 1 : 0;
        return mask;
    }

    const count = (mask) => mask.reduce((sum, value) => sum + value, 0);

    /** Total area of the 8-connected regions of `mask` that touch no pixel of `anchor` */
    function unanchoredArea(mask, anchor, width, height) {
        const visited = new Uint8Array(mask.length);
        const stack = [];
        let area = 0;
        for (let start = 0; start < mask.length; start++) {
            if (!mask[start] || visited[start]) continue;
            let size = 0;
            let anchored = false;
            stack.push(start);
            visited[start] = 1;
            while (stack.length) {
                const p = stack.pop();
                size++;
                const x = p % width;
                const y = (p - x) / width;
                for (let dy = -1; dy <= 1; dy++) {
                    for (let dx = -1; dx <= 1; dx++) {
                        const nx = x + dx;
                        const ny = y + dy;
                        if (nx < 0 || ny < 0 || nx >= width || ny >= height) continue;
                        const q = ny * width + nx;
                        if (anchor[q]) anchored = true;
                        if (mask[q] && !visited[q]) {
                            visited[q] = 1;
                            stack.push(q);
                        }
                    }
                }
            }
            if (!anchored) area += size;
        }
        return area;
    }

    /**
     * How badly an arms drawable fits a top; lower is better. Frames (same pose, camera, light, size):
     *   bare: neither top nor arms (only the head); top: the top without arms; candidate: the top with the arms.
     * Components, as shares of the top's area:
     *   clip: pixels of the top the arms changed (skin or arms through the top);
     *   floating: arm parts joined neither to the top nor to the head (hands or forearms hanging in the air);
     *   gaps: backdrop inside the top's outline on each row (an open top without the torso behind it);
     *   seam: arm pixels right at the top's edge (skin showing at the shoulder or sleeve seam).
     * score = 3 clip + 2 floating + gaps + 0.5 seam; bad = 3 clip + 2 floating (what is wrong for every top).
     */
    function scoreArms({ bare, top, candidate }, { threshold = 24 } = {}) {
        const { width, height } = candidate;
        if (bare.width !== width || top.width !== width || bare.height !== height || top.height !== height) {
            throw new Error("frames of different sizes");
        }
        const topMask = differs(top, bare, threshold);
        const topArea = count(topMask);
        if (topArea === 0) return null;
        const changed = differs(candidate, top, threshold);
        const anchor = new Uint8Array(topMask.length);
        const head = notBackdrop(bare, threshold);
        const arms = new Uint8Array(topMask.length);
        let clip = 0;
        for (let p = 0; p < topMask.length; p++) {
            anchor[p] = topMask[p] | head[p];
            if (!changed[p]) continue;
            if (topMask[p]) clip++;
            else arms[p] = 1;
        }
        const floating = unanchoredArea(arms, anchor, width, height);
        const solid = notBackdrop(candidate, threshold);
        let gaps = 0;
        let seam = 0;
        for (let y = 0; y < height; y++) {
            let left = -1;
            let right = -1;
            for (let x = 0; x < width; x++) {
                if (topMask[y * width + x]) {
                    if (left < 0) left = x;
                    right = x;
                }
            }
            for (let x = left; left >= 0 && x <= right; x++) if (!solid[y * width + x]) gaps++;
            for (let x = 0; x < width; x++) {
                const p = y * width + x;
                if (!arms[p]) continue;
                if ((x > 0 && topMask[p - 1]) || (x < width - 1 && topMask[p + 1]) || (y > 0 && topMask[p - width]) || (y < height - 1 && topMask[p + width])) seam++;
            }
        }
        const share = (value) => value / topArea;
        const bad = 3 * share(clip) + 2 * share(floating);
        return {
            score: bad + share(gaps) + 0.5 * share(seam),
            bad,
            clip: share(clip),
            floating: share(floating),
            gaps: share(gaps),
            seam: share(seam),
        };
    }

    // Mean hue (r, g share of the sum) and brightness of the masked pixels
    function colourModel(image, mask) {
        let r = 0;
        let g = 0;
        let luma = 0;
        let n = 0;
        for (let p = 0, i = 0; p < mask.length; p++, i += 4) {
            if (!mask[p]) continue;
            const sum = image.data[i] + image.data[i + 1] + image.data[i + 2] || 1;
            r += image.data[i] / sum;
            g += image.data[i + 1] / sum;
            luma += sum;
            n++;
        }
        return n ? { r: r / n, g: g / n, luma: luma / n } : null;
    }

    function iou(a, b) {
        let both = 0;
        let either = 0;
        for (let p = 0; p < a.length; p++) {
            both += a[p] & b[p];
            either += a[p] | b[p];
        }
        return either ? both / either : 0;
    }

    const clamp01 = (value) => Math.max(0, Math.min(1, value));
    const round3 = (value) => Math.round(value * 1000) / 1000;

    /**
     * Glove styles from frames of every arms drawable. `base`: the stand-in without arms (only the head);
     * `frames`: [{ drawable, image }] with the arms drawable on (texture 0). Options:
     *   bareSkin: largest share of non-skin pixels a bare arms drawable may have (the skin is measured on the head);
     *   minIou: overlap a gloved drawable needs with a bare shape to belong to it;
     *   styleDistance: largest feature distance (glove colour, coverage, height) within one style;
     *   reviewBelow: confidence under which a drawable goes to the staff review instead of a style.
     * Returns { shapes: [bare drawables], styles: [{ name, arms: { [shape]: gloved }, confidence }],
     *   review: [{ drawable, shape, style (1-based suggestion, null: a new style), confidence, reason }], skipped: [drawables] }
     */
    function groupGloves(base, frames, { threshold = 24, bareSkin = 0.01, chroma = 0.05, minIou = 0.75, styleDistance = 0.12, reviewBelow = 0.6 } = {}) {
        const skin = colourModel(base, notBackdrop(base, threshold));
        const isSkin = (data, i) => {
            if (!skin) return false;
            const sum = data[i] + data[i + 1] + data[i + 2] || 1;
            const luma = sum / skin.luma;
            return Math.abs(data[i] / sum - skin.r) + Math.abs(data[i + 1] / sum - skin.g) <= chroma && luma >= 0.35 && luma <= 1.6;
        };
        const items = [];
        const skipped = [];
        for (const { drawable, image } of frames) {
            const mask = differs(image, base, threshold);
            const area = count(mask);
            if (area < 8) {
                skipped.push(drawable);
                continue;
            }
            let other = 0;
            for (let p = 0; p < mask.length; p++) if (mask[p] && !isSkin(image.data, p * 4)) other++;
            items.push({ drawable, image, mask, area, bare: other / area <= bareSkin });
        }
        const shapes = items.filter((item) => item.bare).sort((a, b) => a.drawable - b.drawable);
        const gloved = items.filter((item) => !item.bare).sort((a, b) => a.drawable - b.drawable);
        const clusters = [];
        const members = [];
        for (const item of gloved) {
            const overlaps = shapes.map((shape) => ({ shape, iou: iou(item.mask, shape.mask) })).sort((a, b) => b.iou - a.iou);
            const best = overlaps[0];
            if (!best || best.iou < minIou) {
                members.push({ drawable: item.drawable, shape: best ? best.shape.drawable : null, cluster: null, confidence: 0, reason: "shape" });
                continue;
            }
            const second = overlaps[1];
            const shapeConfidence = second ? clamp01((best.iou - second.iou) / 0.05) : 1;
            // The glove: pixels that differ from the bare shape
            const layer = differs(item.image, best.shape.image, threshold);
            let r = 0;
            let g = 0;
            let b = 0;
            let y = 0;
            let n = 0;
            for (let p = 0; p < layer.length; p++) {
                if (!layer[p] || !item.mask[p]) continue;
                const i = p * 4;
                r += item.image.data[i];
                g += item.image.data[i + 1];
                b += item.image.data[i + 2];
                y += Math.floor(p / item.image.width);
                n++;
            }
            if (n === 0) {
                members.push({ drawable: item.drawable, shape: best.shape.drawable, cluster: null, confidence: 0, reason: "style" });
                continue;
            }
            const feature = [r / n / 255, g / n / 255, b / n / 255, (2 * n) / best.shape.area, (2 * y) / n / item.image.height];
            const distance = (cluster) => Math.sqrt(feature.reduce((sum, value, k) => sum + (value - cluster.mean[k]) ** 2, 0));
            let nearest = null;
            let nearestDistance = Infinity;
            for (const cluster of clusters) {
                if (cluster.shapes.has(best.shape.drawable)) continue;
                const d = distance(cluster);
                if (d < nearestDistance) {
                    nearest = cluster;
                    nearestDistance = d;
                }
            }
            let cluster;
            let styleConfidence;
            if (nearest && nearestDistance <= styleDistance) {
                cluster = nearest;
                styleConfidence = clamp01(1 - nearestDistance / styleDistance);
                const size = cluster.size + 1;
                cluster.mean = cluster.mean.map((value, k) => value + (feature[k] - value) / size);
                cluster.size = size;
            } else {
                cluster = { index: clusters.length, mean: feature, size: 1, shapes: new Set() };
                clusters.push(cluster);
                styleConfidence = nearest ? clamp01((nearestDistance - styleDistance) / styleDistance) : 1;
            }
            cluster.shapes.add(best.shape.drawable);
            const confidence = Math.min(shapeConfidence, styleConfidence);
            members.push({
                drawable: item.drawable,
                shape: best.shape.drawable,
                cluster,
                confidence,
                reason: shapeConfidence <= styleConfidence ? "shape" : "style",
            });
        }
        const styles = clusters.map((cluster) => ({ name: `Gloves ${cluster.index + 1}`, arms: {}, confidence: 1 }));
        const review = [];
        for (const member of members) {
            if (member.cluster && member.confidence >= reviewBelow) {
                const style = styles[member.cluster.index];
                style.arms[String(member.shape)] = member.drawable;
                style.confidence = Math.min(style.confidence, round3(member.confidence));
            } else {
                review.push({
                    drawable: member.drawable,
                    shape: member.shape,
                    style: member.cluster ? member.cluster.index + 1 : null,
                    confidence: round3(member.confidence),
                    reason: member.reason,
                });
            }
        }
        return { shapes: shapes.map((shape) => shape.drawable), styles, review, skipped };
    }

    // Square max filter (dilation) of a 0/1 mask
    function dilate(mask, width, height, radius) {
        const out = new Uint8Array(mask.length);
        for (let y = 0; y < height; y++) {
            for (let x = 0; x < width; x++) {
                if (!mask[y * width + x]) continue;
                for (let dy = -radius; dy <= radius; dy++) {
                    for (let dx = -radius; dx <= radius; dx++) {
                        const nx = x + dx;
                        const ny = y + dy;
                        if (nx >= 0 && ny >= 0 && nx < width && ny < height) out[ny * width + nx] = 1;
                    }
                }
            }
        }
        return out;
    }

    /**
     * Whether a top hides the undershirt. Frames (same pose, camera, light): base: the stand-in without top and
     * undershirt; none: the top without undershirt; a, b: the top over two undershirts of contrasting colour. Where a
     * and b differ, the undershirt shows: below `closedBelow` of the top's area the top is "closed", else "open".
     * confidence: how far the share is from the limit (0 at it, 1 at none or twice it). topMask / opening (where the
     * undershirt shows, grown by 2 px) are kept for the clipping test.
     */
    function classifyLayering({ base, none, a, b }, { threshold = 24, closedBelow = 0.01 } = {}) {
        const { width, height } = none;
        const topMask = differs(none, base, threshold);
        const topArea = count(topMask);
        if (topArea === 0) return null;
        const visible = differs(a, b, threshold);
        const share = count(visible) / topArea;
        const closed = share < closedBelow;
        const confidence = closed ? 1 - share / closedBelow : Math.min(1, (share - closedBelow) / closedBelow);
        return {
            mode: closed ? "closed" : "open",
            confidence: round3(confidence),
            visible: round3(share),
            topMask,
            topArea,
            opening: dilate(visible, width, height, 2),
        };
    }

    /**
     * How much an undershirt clips through an open top: the share of the top's area that changed between the top without
     * undershirt (`none`) and with it (`pair`) outside the top's opening (classifyLayering), i.e. through the fabric.
     */
    function layeringClip({ none, pair, layer }, { threshold = 24 } = {}) {
        const changed = differs(pair, none, threshold);
        let through = 0;
        for (let p = 0; p < changed.length; p++) if (changed[p] && layer.topMask[p] && !layer.opening[p]) through++;
        return round3(through / layer.topArea);
    }

    // Binary matte of a captured image at about `size` px across: blocks whose mean alpha is above half
    function matte(image, size = 64) {
        const factor = Math.max(1, Math.floor(image.width / size));
        const width = Math.floor(image.width / factor);
        const height = Math.floor(image.height / factor);
        const mask = new Uint8Array(width * height);
        for (let y = 0; y < height; y++) {
            for (let x = 0; x < width; x++) {
                let alpha = 0;
                for (let sy = y * factor; sy < (y + 1) * factor; sy++) {
                    for (let sx = x * factor; sx < (x + 1) * factor; sx++) alpha += image.data[(sy * image.width + sx) * 4 + 3];
                }
                mask[y * width + x] = alpha / (factor * factor) > 128 ? 1 : 0;
            }
        }
        return { mask, width, height };
    }

    // Best IoU of two equally sized mattes shifted against each other by up to `shift` px (centring differs by a pixel
    // or two between images of one mesh)
    function shiftedIou(a, b, width, height, shift) {
        let best = 0;
        for (let dy = -shift; dy <= shift; dy++) {
            for (let dx = -shift; dx <= shift; dx++) {
                let both = 0;
                let either = 0;
                for (let y = 0; y < height; y++) {
                    const by = y + dy;
                    for (let x = 0; x < width; x++) {
                        const bx = x + dx;
                        const va = a[y * width + x];
                        const vb = by >= 0 && bx >= 0 && by < height && bx < width ? b[by * width + bx] : 0;
                        both += va & vb;
                        either += va | vb;
                    }
                }
                if (either && both / either > best) best = both / either;
            }
        }
        return best;
    }

    /**
     * Undershirt families from the captured undershirt images (component 8: transparent mattes on the slot's canvas, all at
     * the slot's scale): undershirts whose binarised mattes overlap by at least `iou` (best over ±`shift` px) share a mesh
     * cut. items: [{ drawable, image }] (images of one size, scale 1), compared as 64 px mattes. Greedy in drawable order
     * against each family's first member. Returns { families: [{ name, drawables, confidence }] (two or more members),
     * review: [{ drawable, family (1-based suggestion), confidence }] } — members whose overlap is close to the limit
     * (confidence below `reviewBelow`) go to review instead.
     */
    function groupUndershirts(items, { iou = 0.85, shift = 1, reviewBelow = 0.3 } = {}) {
        const sorted = [...items].sort((a, b) => a.drawable - b.drawable);
        const families = [];
        for (const item of sorted) {
            const { mask, width, height } = matte(item.image);
            if (count(mask) === 0) continue;
            let best = null;
            let bestIou = 0;
            for (const family of families) {
                if (family.width !== width || family.height !== height) continue;
                const overlap = shiftedIou(family.mask, mask, width, height, shift);
                if (overlap > bestIou) {
                    best = family;
                    bestIou = overlap;
                }
            }
            if (best && bestIou >= iou) {
                best.members.push({ drawable: item.drawable, confidence: round3(clamp01((bestIou - iou) / (1 - iou))) });
            } else {
                families.push({ mask, width, height, members: [{ drawable: item.drawable, confidence: 1 }] });
            }
        }
        const result = { families: [], review: [] };
        for (const family of families) {
            if (family.members.length < 2) continue;
            const index = result.families.length + 1;
            const sure = family.members.filter((member) => member.confidence >= reviewBelow);
            for (const member of family.members) {
                if (member.confidence < reviewBelow) result.review.push({ drawable: member.drawable, family: index, confidence: member.confidence });
            }
            result.families.push({
                name: `Undershirts ${index}`,
                drawables: sure.map((member) => member.drawable),
                confidence: round3(Math.min(...sure.map((member) => member.confidence))),
            });
        }
        return result;
    }

    /**
     * The two probe undershirts of the layering step: of the family whose images cover the most (a full-coverage tee),
     * the two plainest-coloured members' pair with the largest mean-colour distance (a dark and a light one). items:
     * [{ drawable, image }]; families: groupUndershirts' families. Returns [{ drawable, texture: 0, colour }] x 2, or null
     * when no family has two members.
     */
    function chooseProbes(items, families, { plainest = 8 } = {}) {
        const byDrawable = new Map(items.map((item) => [item.drawable, item.image]));
        const stats = (image) => {
            let r = 0;
            let g = 0;
            let b = 0;
            let n = 0;
            for (let p = 0, i = 0; p < image.width * image.height; p++, i += 4) {
                if (image.data[i + 3] <= 128) continue;
                r += image.data[i];
                g += image.data[i + 1];
                b += image.data[i + 2];
                n++;
            }
            if (!n) return null;
            const mean = [r / n, g / n, b / n];
            let spread = 0;
            for (let p = 0, i = 0; p < image.width * image.height; p++, i += 4) {
                if (image.data[i + 3] > 128) spread += Math.abs(image.data[i] - mean[0]) + Math.abs(image.data[i + 1] - mean[1]) + Math.abs(image.data[i + 2] - mean[2]);
            }
            return { mean, area: n, spread: spread / n };
        };
        let chosen = null;
        for (const family of families) {
            const members = family.drawables.map((drawable) => ({ drawable, stats: byDrawable.has(drawable) ? stats(byDrawable.get(drawable)) : null }))
                .filter((member) => member.stats);
            if (members.length < 2) continue;
            const area = members.reduce((sum, member) => sum + member.stats.area, 0) / members.length;
            if (!chosen || area > chosen.area) chosen = { area, members };
        }
        if (!chosen) return null;
        const plain = chosen.members.sort((a, b) => a.stats.spread - b.stats.spread).slice(0, plainest);
        let pair = null;
        let distance = -1;
        for (let i = 0; i < plain.length; i++) {
            for (let j = i + 1; j < plain.length; j++) {
                const [a, b] = [plain[i].stats.mean, plain[j].stats.mean];
                const d = Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]);
                if (d > distance) {
                    distance = d;
                    pair = [plain[i], plain[j]];
                }
            }
        }
        return pair
            .sort((a, b) => a.stats.mean.reduce((s, v) => s + v, 0) - b.stats.mean.reduce((s, v) => s + v, 0))
            .map((member) => ({ drawable: member.drawable, texture: 0, colour: member.stats.mean.map(Math.round) }));
    }

    globalThis.IlleniumArmsAnalysis = { downsample, scoreArms, groupGloves, classifyLayering, layeringClip, groupUndershirts, chooseProbes };
})();
