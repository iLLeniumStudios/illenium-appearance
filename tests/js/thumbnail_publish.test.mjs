// server/thumbnails/publish.js: publishing captured thumbnails to a media host (manifest, hash skip, response URL path,
// retry policy, concurrency, local copies). From tests/: bun test js
import { describe, expect, it } from "bun:test";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";
import { fileURLToPath } from "node:url";
import vm from "node:vm";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const context = { require: createRequire(import.meta.url), Buffer, FormData, Blob, AbortSignal, JSON, Object, String, Math, Date, Promise, Map, globalThis: {} };
vm.runInNewContext(readFileSync(path.join(root, "server/thumbnails/publish.js"), "utf8"), context);
const Publish = context.globalThis.IlleniumThumbnailPublish;

const TARGET = {
    url: "https://media.example.com/v1/files",
    method: "POST",
    authHeader: "Authorization",
    authPrefix: "Bearer ",
    authConvar: "illenium-appearance:thumbnailsKey",
    fileField: "file",
    fileName: "{drawable}_{texture}.png",
    fields: { path: "clothing/{gender}/{kind}/{id}" },
    responseUrl: "url",
    concurrency: 2,
    retries: 2,
    timeout: 30,
};
const TOP = { gender: "male", kind: "component", id: 11, drawable: 5, texture: 0 };
const PNG = Buffer.from([0x89, 0x50, 0x4e, 0x47, 1, 2, 3]);

const json = (status, body) => ({ ok: status >= 200 && status < 300, status, text: async () => JSON.stringify(body) });

/** A host answering with `answers` in order (the last one repeats); records every request */
function host(...answers) {
    const requests = [];
    const fetch = async (url, init) => {
        requests.push({ url, init, fields: Object.fromEntries([...init.body.entries()].filter(([, value]) => typeof value === "string")) });
        const answer = answers[Math.min(requests.length - 1, answers.length - 1)];
        if (answer instanceof Error) throw answer;
        return typeof answer === "function" ? answer(requests.length) : answer;
    };
    return { fetch, requests };
}

function publisher(fetch, overrides = {}) {
    const saved = [];
    const removed = [];
    const sleeps = [];
    const manifest = overrides.manifest ?? Publish.create();
    const instance = Publish.createPublisher({
        target: TARGET,
        key: "secret",
        keepLocal: true,
        keepLocalFor: () => false,
        manifest,
        fetch,
        sleep: async (ms) => sleeps.push(ms),
        read: async () => PNG,
        removeLocal: (shot) => removed.push(shot),
        save: (data) => saved.push(JSON.parse(JSON.stringify(data))),
        log: () => {},
        ...overrides,
    });
    return { instance, manifest, saved, removed, sleeps };
}

describe("published manifest", () => {
    it("records, finds and forgets a piece by gender, kind, slot and drawable_texture", () => {
        const manifest = Publish.create(TARGET.url);
        Publish.record(manifest, TOP, { url: "https://cdn/a.webp", hash: "h" });
        expect(manifest.items.male.component["11"]["5_0"]).toEqual({ url: "https://cdn/a.webp", hash: "h" });
        expect(Publish.find(manifest, { ...TOP, texture: 1 })).toBeUndefined();
        expect(Publish.remove(manifest, TOP)).toBe(true);
        expect(manifest.items).toEqual({});
        expect(Publish.remove(manifest, TOP)).toBe(false);
    });

    it("starts over from a missing, broken or older file", () => {
        expect(Publish.parse("")).toEqual(Publish.create());
        expect(Publish.parse("{")).toEqual(Publish.create());
        expect(Publish.parse(JSON.stringify({ version: 0, items: {} }))).toEqual(Publish.create());
        const kept = { version: 1, target: TARGET.url, items: { male: {} } };
        expect(Publish.parse(JSON.stringify(kept))).toEqual(kept);
    });

    it("drops every hash when the upload URL changes, keeping the URLs until each image is uploaded again", () => {
        const manifest = Publish.create("https://old.example.com/upload");
        Publish.record(manifest, TOP, { url: "https://old/a.webp", hash: "h" });
        expect(Publish.retarget(manifest, TARGET.url)).toBe(true);
        expect(Publish.find(manifest, TOP)).toEqual({ url: "https://old/a.webp" });
        expect(Publish.retarget(manifest, TARGET.url)).toBe(false);
    });
});

describe("response URL path", () => {
    it("reads the public URL at a dotted path (Darkroom url, Fivemanage data.url, arrays by index)", () => {
        expect(Publish.publicUrl({ url: "https://dr/m/1/original" }, "url")).toBe("https://dr/m/1/original");
        expect(Publish.publicUrl({ data: { url: "https://r2/x.png" } }, "data.url")).toBe("https://r2/x.png");
        expect(Publish.publicUrl({ files: [{ url: "http://cdn/y.png" }] }, "files.0.url")).toBe("http://cdn/y.png");
    });

    it("refuses a missing value, a non-URL and other schemes", () => {
        expect(Publish.publicUrl({ data: {} }, "data.url")).toBeNull();
        expect(Publish.publicUrl({ url: "/m/1" }, "url")).toBeNull();
        expect(Publish.publicUrl({ url: "javascript:alert(1)" }, "url")).toBeNull();
        expect(Publish.publicUrl({ data: "https://x" }, "data.url")).toBeNull();
        expect(Publish.publicUrl(null, "url")).toBeNull();
    });
});

describe("retry policy", () => {
    it("retries server errors, 408, 429, timeouts and network errors, not other client errors", () => {
        for (const status of [500, 502, 503, 408, 429]) expect(Publish.isRetryable({ status })).toBe(true);
        for (const status of [400, 401, 403, 413, 415, 422]) expect(Publish.isRetryable({ status })).toBe(false);
        expect(Publish.isRetryable({ error: "timeout" })).toBe(true);
        expect(Publish.isRetryable({ error: "network" })).toBe(true);
    });

    it("backs off exponentially up to 30 s", () => {
        expect([1, 2, 3, 4, 6, 10].map(Publish.backoff)).toEqual([1000, 2000, 4000, 8000, 30000, 30000]);
    });
});

describe("publisher", () => {
    it("uploads with the key header, the form fields and the file, and records URL and hash", async () => {
        const { fetch, requests } = host(json(201, { url: "https://dr/m/abc/original" }));
        const { instance, manifest, saved } = publisher(fetch);
        expect(await instance.publish(TOP, PNG)).toEqual({ status: "published", url: "https://dr/m/abc/original" });
        expect(requests[0].url).toBe(TARGET.url);
        expect(requests[0].init.method).toBe("POST");
        expect(requests[0].init.headers).toEqual({ Authorization: "Bearer secret" });
        expect(requests[0].fields).toEqual({ path: "clothing/male/component/11" });
        const file = requests[0].init.body.get("file");
        expect(file.name).toBe("5_0.png");
        expect(file.type).toBe("image/png");
        expect(Buffer.from(await file.arrayBuffer())).toEqual(PNG);
        expect(Publish.find(manifest, TOP)).toEqual({ url: "https://dr/m/abc/original", hash: Publish.hash(PNG) });
        expect(manifest.target).toBe(TARGET.url);
        expect(Publish.find(saved.at(-1), TOP).url).toBe("https://dr/m/abc/original");
    });

    it("skips an image whose hash is already published to this target, uploads a changed one", async () => {
        const manifest = Publish.create(TARGET.url);
        Publish.record(manifest, TOP, { url: "https://dr/old", hash: Publish.hash(PNG) });
        const { fetch, requests } = host(json(201, { url: "https://dr/new" }));
        const { instance } = publisher(fetch, { manifest });
        expect(await instance.publish(TOP, PNG)).toEqual({ status: "unchanged" });
        expect(requests).toHaveLength(0);
        expect(await instance.publish(TOP, Buffer.from([1, 2, 3]))).toEqual({ status: "published", url: "https://dr/new" });
        expect(requests).toHaveLength(1);
    });

    it("uploads again after the target changed", async () => {
        const manifest = Publish.create("https://old.example.com/upload");
        Publish.record(manifest, TOP, { url: "https://old/a", hash: Publish.hash(PNG) });
        const { fetch, requests } = host(json(201, { url: "https://dr/a" }));
        const { instance } = publisher(fetch, { manifest });
        expect((await instance.publish(TOP, PNG)).status).toBe("published");
        expect(requests).toHaveLength(1);
    });

    it("retries a 503 and a network error with back-off, then succeeds", async () => {
        const { fetch, requests } = host(json(503, {}), new TypeError("fetch failed"), json(201, { url: "https://dr/ok" }));
        const { instance, sleeps } = publisher(fetch);
        expect(await instance.publish(TOP, PNG)).toEqual({ status: "published", url: "https://dr/ok" });
        expect(requests).toHaveLength(3);
        expect(sleeps).toEqual([1000, 2000]);
    });

    it("gives up after the configured retries, and at once on a 4xx or an answer without a URL", async () => {
        const failing = host(json(500, {}));
        const first = publisher(failing.fetch);
        expect(await first.instance.publish(TOP, PNG)).toEqual({ status: "failed", error: "http_500" });
        expect(failing.requests).toHaveLength(1 + TARGET.retries);
        expect(Publish.find(first.manifest, TOP)).toBeUndefined();

        const refused = host(json(401, { error: "bad key" }));
        expect(await publisher(refused.fetch).instance.publish(TOP, PNG)).toEqual({ status: "failed", error: "http_401" });
        expect(refused.requests).toHaveLength(1);

        const noUrl = host(json(201, { id: "x" }));
        expect(await publisher(noUrl.fetch).instance.publish(TOP, PNG)).toEqual({ status: "failed", error: "no_url" });
        expect(noUrl.requests).toHaveLength(1);
    });

    it("treats an aborted request as a timeout and retries it", async () => {
        const timeout = Object.assign(new Error("timed out"), { name: "TimeoutError" });
        const { fetch, requests } = host(timeout, json(201, { url: "https://dr/t" }));
        expect((await publisher(fetch).instance.publish(TOP, PNG)).status).toBe("published");
        expect(requests).toHaveLength(2);
    });

    it("keeps at most `concurrency` uploads in flight", async () => {
        let inFlight = 0;
        let peak = 0;
        const fetch = async () => {
            inFlight++;
            peak = Math.max(peak, inFlight);
            await new Promise((resolve) => setTimeout(resolve, 5));
            inFlight--;
            return json(201, { url: `https://dr/${peak}` });
        };
        const { instance } = publisher(fetch);
        const shots = Array.from({ length: 7 }, (_, drawable) => ({ ...TOP, drawable }));
        const results = await Promise.all(shots.map((shot) => instance.publish(shot, Buffer.from([shot.drawable]))));
        expect(results.every((result) => result.status === "published")).toBe(true);
        expect(peak).toBe(TARGET.concurrency);
        expect(instance.busy()).toBe(false);
    });

    it("reads images from disk when not given and reports the missing ones", async () => {
        const { fetch } = host(json(201, { url: "https://dr/r" }));
        const { instance } = publisher(fetch, { read: async (shot) => (shot.drawable === 5 ? PNG : null) });
        const results = await Promise.all([instance.publish(TOP), instance.publish({ ...TOP, drawable: 6 })]);
        expect(Publish.summarize(results)).toEqual({ published: 1, unchanged: 0, missing: 1, failed: 0 });
    });

    it("drops the local copy after a confirmed publish when keepLocal is off, never after a failure or for kept pieces", async () => {
        const ok = host(json(201, { url: "https://dr/k" }));
        const dropping = publisher(ok.fetch, { keepLocal: false, keepLocalFor: (shot) => shot.id === 8 });
        await dropping.instance.publish(TOP, PNG);
        await dropping.instance.publish({ ...TOP, id: 8 }, PNG);
        expect(dropping.removed).toEqual([TOP]);

        const failed = publisher(host(json(400, {})).fetch, { keepLocal: false });
        await failed.instance.publish(TOP, PNG);
        expect(failed.removed).toEqual([]);

        const keeping = publisher(ok.fetch);
        await keeping.instance.publish(TOP, PNG);
        expect(keeping.removed).toEqual([]);
    });

    it("does not record an older upload of a piece captured again meanwhile, nor one of a piece forgotten", async () => {
        let release;
        const gate = new Promise((resolve) => (release = resolve));
        const fetch = async (_, init) => {
            const bytes = Buffer.from(await init.body.get("file").arrayBuffer());
            if (bytes[0] === 1) await gate;
            return json(201, { url: `https://dr/${bytes[0]}` });
        };
        const { instance, manifest } = publisher(fetch);
        const older = instance.publish(TOP, Buffer.from([1]));
        const newer = instance.publish(TOP, Buffer.from([2]));
        expect(await newer).toEqual({ status: "published", url: "https://dr/2" });
        release();
        expect(await older).toEqual({ status: "superseded" });
        expect(Publish.find(manifest, TOP).url).toBe("https://dr/2");

        const other = { ...TOP, drawable: 9 };
        const pending = instance.publish(other, Buffer.from([3]));
        instance.forget(other);
        expect(await pending).toEqual({ status: "superseded" });
        expect(Publish.find(manifest, other)).toBeUndefined();
    });

    it("sends no auth header when the target needs no key", async () => {
        const { fetch, requests } = host(json(201, { url: "https://dr/n" }));
        await publisher(fetch, { key: "" }).instance.publish(TOP, PNG);
        expect(requests[0].init.headers).toEqual({});
    });
});
