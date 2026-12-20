// Publishing of captured thumbnails to a media host (Config.Thumbnails.publish mode "http"; README "Clothing thumbnails",
// docs/capture-studio.md). The server uploads every image the capture studio wrote, never the clients: the host's key
// stays in a server convar. Each image goes as multipart/form-data to the target (resolved by shared/thumbnails.lua
// Thumbnails.PublishTarget), its public URL is read from the JSON answer (dotted path) and recorded in data/thumbnails.json:
//   { version: 1, target: "<upload url>", updated, items: { [gender]: { [kind]: { "<id>": { "<drawable>_<texture>": { url, hash } } } } } }
// hash: SHA-256 of the image. An image whose hash is recorded for the same upload URL is not uploaded again; a new upload
// URL (another host) makes every image count as changed. Uploads run a few at a time and are retried on 5xx, 408, 429,
// timeouts and network errors. Pure apart from the I/O handed to createPublisher: tests/js loads it with Bun.
// Exposed as globalThis.IlleniumThumbnailPublish.
"use strict";

(() => {
    const crypto = require("crypto");

    const VERSION = 1;
    const BACKOFF_MS = 1000;
    const MAX_BACKOFF_MS = 30000;
    const SAVE_EVERY = 25; // recorded images between two writes of the manifest while a batch runs

    function create(target = null) {
        return { version: VERSION, target, items: {} };
    }

    /** The parsed manifest when it is one of this version, else a new one */
    function parse(text) {
        try {
            const parsed = JSON.parse(text);
            if (parsed && parsed.version === VERSION && parsed.items && typeof parsed.items === "object") return parsed;
        } catch {
            // missing or broken: start over
        }
        return create();
    }

    const keyOf = (shot) => `${shot.drawable}_${shot.texture}`;

    /** The { url, hash } recorded for a piece, or undefined */
    function find(manifest, shot) {
        return manifest.items[shot.gender]?.[shot.kind]?.[String(shot.id)]?.[keyOf(shot)];
    }

    function record(manifest, shot, value) {
        const byKind = (manifest.items[shot.gender] ??= {});
        const byId = (byKind[shot.kind] ??= {});
        const slot = (byId[String(shot.id)] ??= {});
        slot[keyOf(shot)] = value;
    }

    /** Forgets a piece (its image is gone); returns whether it was recorded */
    function remove(manifest, shot) {
        const byKind = manifest.items[shot.gender];
        const slot = byKind?.[shot.kind]?.[String(shot.id)];
        if (!slot || !Object.hasOwn(slot, keyOf(shot))) return false;
        delete slot[keyOf(shot)];
        if (Object.keys(slot).length === 0) delete byKind[shot.kind][String(shot.id)];
        if (Object.keys(byKind[shot.kind]).length === 0) delete byKind[shot.kind];
        if (Object.keys(byKind).length === 0) delete manifest.items[shot.gender];
        return true;
    }

    /**
     * Points the manifest at an upload URL. Another host than the recorded one: every hash is dropped, so each image
     * is uploaded again (the URLs of the old host stay until then). Returns whether anything changed.
     */
    function retarget(manifest, url) {
        if (manifest.target === url) return false;
        for (const byKind of Object.values(manifest.items)) {
            for (const byId of Object.values(byKind)) {
                for (const slot of Object.values(byId)) {
                    for (const entry of Object.values(slot)) delete entry.hash;
                }
            }
        }
        manifest.target = url;
        return true;
    }

    const hash = (bytes) => crypto.createHash("sha256").update(bytes).digest("hex");

    /** Whether this exact image is already published to the manifest's target */
    function isPublished(manifest, shot, digest) {
        return find(manifest, shot)?.hash === digest;
    }

    /** A template with {gender} {kind} {id} {drawable} {texture} of the piece filled in */
    function fill(template, shot) {
        return String(template).replace(/\{(gender|kind|id|drawable|texture)\}/g, (_, name) => String(shot[name]));
    }

    /** The value at a dotted path ("data.url", "files.0.url") of a parsed JSON answer, or undefined */
    function valueAt(json, dotted) {
        let value = json;
        for (const part of String(dotted).split(".")) {
            if (value === null || typeof value !== "object" || !Object.hasOwn(value, part)) return undefined;
            value = value[part];
        }
        return value;
    }

    /** The public URL in a host's answer: an http(s) URL at the target's responseUrl path, else null */
    function publicUrl(json, dotted) {
        const value = valueAt(json, dotted);
        return typeof value === "string" && /^https?:\/\/\S+$/i.test(value) ? value : null;
    }

    /** Whether a failed attempt ({ status } or { error: "timeout" | "network" }) is worth another one */
    function isRetryable(outcome) {
        if (outcome.error === "timeout" || outcome.error === "network") return true;
        return outcome.status >= 500 || outcome.status === 408 || outcome.status === 429;
    }

    /** Wait before retry number `attempt` (1-based): 1 s, 2 s, 4 s, … up to 30 s */
    function backoff(attempt) {
        return Math.min(MAX_BACKOFF_MS, BACKOFF_MS * 2 ** (attempt - 1));
    }

    /** The multipart body of one image: the target's extra fields, then the file */
    function buildForm(target, shot, bytes) {
        const form = new FormData();
        for (const [name, template] of Object.entries(target.fields ?? {})) form.append(name, fill(template, shot));
        form.append(target.fileField, new Blob([bytes], { type: "image/png" }), fill(target.fileName, shot));
        return form;
    }

    /** One upload: { url } or { status?, error, retry } */
    async function uploadOnce(target, key, shot, bytes, fetchImpl) {
        const headers = {};
        if (target.authHeader && key) headers[target.authHeader] = `${target.authPrefix ?? ""}${key}`;
        let response;
        try {
            response = await fetchImpl(target.url, {
                method: target.method,
                headers,
                body: buildForm(target, shot, bytes),
                signal: AbortSignal.timeout(target.timeout * 1000),
            });
        } catch (error) {
            const outcome = { error: error?.name === "TimeoutError" || error?.name === "AbortError" ? "timeout" : "network" };
            return { ...outcome, retry: true };
        }
        const text = await response.text().catch(() => "");
        if (!response.ok) {
            const outcome = { status: response.status, error: `http_${response.status}` };
            return { ...outcome, retry: isRetryable(outcome) };
        }
        let json;
        try {
            json = JSON.parse(text);
        } catch {
            return { status: response.status, error: "not_json", retry: false };
        }
        const url = publicUrl(json, target.responseUrl);
        return url ? { url } : { status: response.status, error: "no_url", retry: false };
    }

    /**
     * A publisher of one target. options = { target, key, keepLocal, keepLocalFor(shot), fetch, sleep(ms),
     * read(shot) -> Promise<bytes | null>, removeLocal(shot), manifest (parsed), save(manifest), log(message) }.
     * publish(shot, bytes?) queues one image (bytes read with `read` when absent) and resolves with
     * { status: "published", url } | { status: "unchanged" } | { status: "missing" } | { status: "superseded" } |
     * { status: "failed", error }. A newer image of the same piece queued meanwhile supersedes an older one.
     */
    function createPublisher(options) {
        const { target, manifest } = options;
        const concurrency = Math.max(1, Math.min(8, target.concurrency ?? 4));
        const queue = [];
        const latest = new Map();
        let active = 0;
        let unsaved = 0;
        let idleWaiters = [];

        if (retarget(manifest, target.url)) options.save(manifest);

        function flush() {
            if (unsaved === 0) return;
            unsaved = 0;
            manifest.updated = Math.floor(Date.now() / 1000);
            options.save(manifest);
        }

        async function upload(shot, bytes) {
            for (let attempt = 1; ; attempt++) {
                const outcome = await uploadOnce(target, options.key, shot, bytes, options.fetch);
                if (outcome.url) return outcome;
                if (!outcome.retry || attempt > target.retries) return outcome;
                await options.sleep(backoff(attempt));
            }
        }

        async function run(job) {
            const { shot } = job;
            const bytes = job.bytes ?? (await options.read(shot));
            if (!bytes) return { status: "missing" };
            const digest = hash(bytes);
            const dropLocal = !options.keepLocal && !options.keepLocalFor(shot);
            if (isPublished(manifest, shot, digest)) {
                if (dropLocal) options.removeLocal(shot);
                return { status: "unchanged" };
            }
            const outcome = await upload(shot, bytes);
            if (latest.get(job.key) !== job) return { status: "superseded" };
            latest.delete(job.key);
            if (!outcome.url) {
                options.log(`Thumbnail publish of ${shot.gender} ${shot.kind} ${shot.id}/${keyOf(shot)} failed: ${outcome.error}`);
                return { status: "failed", error: outcome.error };
            }
            record(manifest, shot, { url: outcome.url, hash: digest });
            if (++unsaved >= SAVE_EVERY) flush();
            if (dropLocal) options.removeLocal(shot);
            return { status: "published", url: outcome.url };
        }

        function pump() {
            while (active < concurrency && queue.length > 0) {
                const job = queue.shift();
                active++;
                run(job)
                    .catch((error) => ({ status: "failed", error: error?.message ?? String(error) }))
                    .then((result) => {
                        active--;
                        job.resolve(result);
                        pump();
                    });
            }
            if (active === 0 && queue.length === 0) {
                flush();
                const waiters = idleWaiters;
                idleWaiters = [];
                for (const resolve of waiters) resolve();
            }
        }

        function publish(shot, bytes) {
            return new Promise((resolve) => {
                const job = { shot, bytes, key: `${shot.gender}:${shot.kind}:${shot.id}:${keyOf(shot)}`, resolve };
                latest.set(job.key, job);
                queue.push(job);
                pump();
            });
        }

        /** Forgets a piece whose image is gone (the host keeps its file) */
        function forget(shot) {
            latest.delete(`${shot.gender}:${shot.kind}:${shot.id}:${keyOf(shot)}`);
            if (remove(manifest, shot)) {
                unsaved++;
                if (active === 0 && queue.length === 0) flush();
            }
        }

        /** Resolves once nothing is queued or uploading */
        function idle() {
            if (active === 0 && queue.length === 0) return Promise.resolve();
            return new Promise((resolve) => idleWaiters.push(resolve));
        }

        return { target, publish, forget, idle, busy: () => active > 0 || queue.length > 0 };
    }

    /** Counts of publish results: { published, unchanged, missing, failed } (superseded ones are left out) */
    function summarize(results) {
        const summary = { published: 0, unchanged: 0, missing: 0, failed: 0 };
        for (const result of results) {
            if (Object.hasOwn(summary, result.status)) summary[result.status]++;
        }
        return summary;
    }

    globalThis.IlleniumThumbnailPublish = {
        VERSION, create, parse, find, record, remove, retarget, hash, isPublished, fill, valueAt, publicUrl, isRetryable,
        backoff, buildForm, uploadOnce, createPublisher, summarize,
    };
})();
