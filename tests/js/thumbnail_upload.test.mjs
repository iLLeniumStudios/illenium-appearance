// server/thumbnails/upload.js: the capture studio's HTTP upload route checks (token, expiry, plan, size, image type,
// multipart). From tests/: bun test js
import { describe, expect, it } from "bun:test";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";
import { fileURLToPath } from "node:url";
import vm from "node:vm";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const context = { require: createRequire(import.meta.url), Buffer, URL, URLSearchParams, Number, String, Object, Set, Map, JSON, globalThis: {} };
for (const file of ["server/thumbnails/manifest.js", "server/thumbnails/upload.js"]) {
    vm.runInNewContext(readFileSync(path.join(root, file), "utf8"), context);
}
const Upload = context.globalThis.IlleniumThumbnailUpload;

const PNG = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2, 3]);
const MB = 1024 * 1024;
const NOW = 1_000_000;

function settings(scope = "missing") {
    return { scope, overlays: true, size: 256, maxPerSession: 100, maxUploadBytes: 10 * MB };
}

function run(scope) {
    const sessions = new Map();
    const session = Upload.createSession(sessions, "7", settings(scope), NOW);
    return { sessions, session };
}

function query(fields) {
    return `/thumbs/upload?${new URLSearchParams(fields).toString()}`;
}

const garment = (token, extra = {}) => ({
    token, mode: "garment", baselineKey: "male:component:11:none", gender: "male", kind: "component", id: "11", drawable: "5", texture: "0", canvas: "0.8", ...extra,
});

describe("admit", () => {
    it("lets a shot of the run's plan through with its token, as screenshot-basic posts it", () => {
        const { sessions, session } = run();
        const result = Upload.admit(sessions, { method: "POST", path: query(garment(session.token)), headers: { "Content-Length": "5000" } }, NOW + 10);
        expect(result.error).toBeUndefined();
        expect(result.shot).toMatchObject({ mode: "garment", kind: "component", id: 11, drawable: 5, canvas: 0.8 });
        expect(result.session).toBe(session);
    });

    it("also matches the route with the resource prefix and reads the token from a header", () => {
        const { sessions, session } = run();
        const fields = garment(session.token);
        delete fields.token;
        const result = Upload.admit(sessions, { method: "POST", path: `/illenium-appearance${query(fields)}`, headers: { "X-Illenium-Token": session.token } }, NOW);
        expect(result.error).toBeUndefined();
    });

    it("refuses missing, unknown and expired tokens", () => {
        const { sessions, session } = run();
        expect(Upload.admit(sessions, { method: "POST", path: query(garment("")), headers: {} }, NOW)).toMatchObject({ status: 403, error: "token" });
        expect(Upload.admit(sessions, { method: "POST", path: query(garment("f".repeat(32))), headers: {} }, NOW)).toMatchObject({ status: 403, error: "token" });
        expect(Upload.admit(sessions, { method: "POST", path: query(garment(session.token)), headers: {} }, NOW + Upload.IDLE_MS + 1)).toMatchObject({ status: 403, error: "expired" });
        expect(sessions.size).toBe(0);
    });

    it("ends a player's previous run when a new one starts", () => {
        const sessions = new Map();
        const first = Upload.createSession(sessions, "7", settings(), NOW);
        const second = Upload.createSession(sessions, "7", settings(), NOW);
        expect(sessions.has(first.token)).toBe(false);
        expect(sessions.has(second.token)).toBe(true);
        expect(second.token).toMatch(/^[0-9a-f]{32}$/);
    });

    it("refuses shots outside the run's plan", () => {
        const { sessions, session } = run("component:11");
        const admit = (fields) => Upload.admit(sessions, { method: "POST", path: query(fields), headers: {} }, NOW);
        expect(admit(garment(session.token)).error).toBeUndefined();
        expect(admit(garment(session.token, { kind: "component", id: "4", baselineKey: "male:component:4:none" }))).toMatchObject({ status: 403, error: "plan" });
        expect(admit(garment(session.token, { baselineKey: "male:component:4:none" }))).toMatchObject({ status: 403, error: "plan" });
        expect(admit({ token: session.token, mode: "baseline", baselineKey: "male:prop:0:none" })).toMatchObject({ status: 403, error: "plan" });
        expect(admit({ token: session.token, mode: "baseline", baselineKey: "male:component:11:15_0" }).error).toBeUndefined();
        const female = run("female");
        expect(Upload.admit(female.sessions, { method: "POST", path: query(garment(female.session.token)), headers: {} }, NOW)).toMatchObject({ error: "plan" });
    });

    it("takes re-shots from farther away only with the baseline of their framing step, and reads the capture fields", () => {
        const { sessions, session } = run("component:11");
        const admit = (fields) => Upload.admit(sessions, { method: "POST", path: query(fields), headers: {} }, NOW);
        expect(admit({ token: session.token, mode: "baseline", baselineKey: "male:component:11:none:z2" }).error).toBeUndefined();
        expect(admit({ token: session.token, mode: "baseline", baselineKey: "male:component:11:none:zz" })).toMatchObject({ error: "plan" });
        const reshot = admit(garment(session.token, { baselineKey: "male:component:11:none:z2", step: "2", attempt: "2", loaded: "0", neck: "0.21" }));
        expect(reshot.error).toBeUndefined();
        expect(reshot.shot).toMatchObject({ step: 2, attempt: 2, loaded: false, neck: 0.21, canvas: 0.8 });
        expect(admit(garment(session.token, { baselineKey: "male:component:11:none:z2", step: "1" }))).toMatchObject({ error: "plan" });
        expect(admit(garment(session.token, { step: "1" }))).toMatchObject({ error: "plan" });
        expect(admit(garment(session.token)).shot).toMatchObject({ step: 0, attempt: 1, loaded: true, neck: undefined });
    });

    it("leaves skipped slots (decals) out of broad scopes but not out of a scope naming them", () => {
        expect(Upload.createPlan("missing", true, undefined, ["component:10"]).slots.has("component:10")).toBe(false);
        expect(Upload.createPlan("missing", true, undefined, ["component:10"]).slots.has("component:11")).toBe(true);
        expect(Upload.createPlan("component:10", true, undefined, ["component:10"]).slots.has("component:10")).toBe(true);
    });

    it("limits a slot scope to one gender when the command names it", () => {
        const sessions = new Map();
        const session = Upload.createSession(sessions, "7", { ...settings("component:11"), gender: "male" }, NOW);
        expect([...session.plan.genders]).toEqual(["male"]);
        const female = garment(session.token, { gender: "female", baselineKey: "female:component:11:none" });
        expect(Upload.admit(sessions, { method: "POST", path: query(female), headers: {} }, NOW)).toMatchObject({ error: "plan" });
    });

    it("refuses malformed shots, other routes and methods, and bodies declared too large", () => {
        const { sessions, session } = run();
        expect(Upload.admit(sessions, { method: "POST", path: query(garment(session.token, { drawable: "-1" })), headers: {} }, NOW)).toMatchObject({ status: 400 });
        expect(Upload.admit(sessions, { method: "POST", path: query(garment(session.token, { gender: "other" })), headers: {} }, NOW)).toMatchObject({ status: 400 });
        expect(Upload.admit(sessions, { method: "POST", path: "/other", headers: {} }, NOW)).toMatchObject({ status: 404 });
        expect(Upload.admit(sessions, { method: "GET", path: query(garment(session.token)), headers: {} }, NOW)).toMatchObject({ status: 405 });
        expect(Upload.admit(sessions, { method: "POST", path: query(garment(session.token)), headers: { "content-length": String(11 * MB) } }, NOW)).toMatchObject({ status: 413 });
    });

    it("stops pieces at the run's limit but still takes baselines", () => {
        const { sessions, session } = run();
        session.written = 100;
        expect(Upload.admit(sessions, { method: "POST", path: query(garment(session.token)), headers: {} }, NOW)).toMatchObject({ status: 429 });
        expect(Upload.admit(sessions, { method: "POST", path: query({ token: session.token, mode: "baseline", baselineKey: "male:component:11:none" }), headers: {} }, NOW).error).toBeUndefined();
    });
});

describe("readImage", () => {
    function multipart(field, bytes) {
        const boundary = "----WebKitFormBoundaryabc123";
        const body = Buffer.concat([
            Buffer.from(`--${boundary}\r\nContent-Disposition: form-data; name="other"\r\n\r\nx\r\n`, "latin1"),
            Buffer.from(`--${boundary}\r\nContent-Disposition: form-data; name="${field}"; filename="screenshot.png"\r\nContent-Type: image/png\r\n\r\n`, "latin1"),
            bytes,
            Buffer.from(`\r\n--${boundary}--\r\n`, "latin1"),
        ]);
        return { body, headers: { "Content-Type": `multipart/form-data; boundary=${boundary}` } };
    }

    it("takes the file field of screenshot-basic's multipart post, byte for byte", () => {
        const { body, headers } = multipart("file", PNG);
        const result = Upload.readImage(body, headers, MB);
        expect(result.type).toBe("png");
        expect(result.image.equals(PNG)).toBe(true);
    });

    it("takes a raw body too and recognises JPEG and WebP", () => {
        expect(Upload.readImage(PNG, { "content-type": "image/png" }, MB).type).toBe("png");
        expect(Upload.imageType(Buffer.from([0xff, 0xd8, 0xff, 0xe0]))).toBe("jpeg");
        expect(Upload.imageType(Buffer.from("RIFF\0\0\0\0WEBPVP8 ", "latin1"))).toBe("webp");
    });

    it("refuses bodies that are too large, empty, without the field, or not images", () => {
        expect(Upload.readImage(Buffer.alloc(2 * MB), {}, MB)).toMatchObject({ status: 413 });
        expect(Upload.readImage(Buffer.alloc(0), {}, MB)).toMatchObject({ status: 400 });
        const other = multipart("image", PNG);
        expect(Upload.readImage(other.body, other.headers, MB)).toMatchObject({ status: 400 });
        expect(Upload.readImage(Buffer.from("<html>"), {}, MB)).toMatchObject({ status: 415 });
    });
});
