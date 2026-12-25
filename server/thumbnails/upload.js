// Uploads of the thumbnail capture studio (README "Clothing thumbnails", docs/capture-studio.md). Screenshots never
// travel over the game connection: screenshot-basic posts each frame over HTTP to this resource's handler
// (POST /<resource>/thumbs/upload, server/thumbnails/capture.js). Every upload must carry the run's token (128-bit,
// random, bound to the admin's server id, expiring), describe a shot that belongs to the run's plan (scope, genders,
// slots) and be a PNG / JPEG / WebP below the size cap. Pure (no FiveM globals): tests/js loads it with Bun.
// Exposed as globalThis.IlleniumThumbnailUpload.
"use strict";

(() => {
    const crypto = require("crypto");
    const Manifest = globalThis.IlleniumThumbnailManifest;

    const IDLE_MS = 15 * 60 * 1000; // a run expires when nothing arrived for this long
    const LIFETIME_MS = 12 * 60 * 60 * 1000; // and at the latest this long after it started
    const UPLOAD_PATH = "/thumbs/upload";

    const GARMENT_SLOTS = [
        "component:1", "component:3", "component:4", "component:5", "component:6", "component:7", "component:8",
        "component:9", "component:10", "component:11", "prop:0", "prop:1", "prop:2", "prop:6", "prop:7",
    ];
    const PED_SLOTS = ["component:2", "overlay:1", "overlay:2", "overlay:4", "overlay:5", "overlay:8", "overlay:10"];

    const isGender = (value) => value === "male" || value === "female";

    /**
     * What a run may upload: { genders: Set, slots: Set("kind:id") }, like the client's plan of the same scope (and
     * optional gender filter)
     */
    function createPlan(scope, overlays, gender, skip = []) {
        const genders = new Set(isGender(scope) ? [scope] : isGender(gender) ? [gender] : ["male", "female"]);
        const single = /^(component|prop|overlay):(\d+)$/.exec(scope || "");
        let slots;
        if (single) {
            const slot = `${single[1]}:${Number(single[2])}`;
            slots = new Set(GARMENT_SLOTS.includes(slot) || PED_SLOTS.includes(slot) ? [slot] : []);
        } else {
            const skipped = new Set(Array.isArray(skip) ? skip : []);
            slots = new Set((overlays ? [...GARMENT_SLOTS, ...PED_SLOTS] : GARMENT_SLOTS).filter((slot) => !skipped.has(slot)));
        }
        return { genders, slots };
    }

    // Frames of the studio's arms and gloves steps (server/thumbnails/arms.js), by the step that sends them
    const TOOL_MODES = {
        armsbase: "arms", // the stand-in without top and arms
        armstop: "arms", // a top without arms
        armscand: "arms", // the top with a candidate arms drawable
        glovebase: "gloves", // the stand-in without arms
        glove: "gloves", // an arms drawable
        layerbase: "layering", // the stand-in without top and undershirt
        layernone: "layering", // a top without undershirt
        layerprobe: "layering", // the top over probe undershirt 1 or 2 (contrasting colours)
        layerpair: "layering", // the top over an undershirt of a family (clipping test)
    };

    /** A new run for player `src`; returns the session (its `token` goes to that player only) */
    function createSession(sessions, src, settings, now) {
        for (const [token, session] of sessions) {
            if (session.src === src) sessions.delete(token);
        }
        const token = crypto.randomBytes(16).toString("hex");
        const session = {
            token,
            src,
            settings,
            plan: createPlan(settings.scope, settings.overlays, settings.gender, settings.skip),
            started: now,
            lastSeen: now,
            seen: new Set(),
            written: 0,
            failed: 0,
            empty: [], // "<gender> <kind> <id>/<drawable>_<texture> <reason>" of the pieces recorded without an image
            // Studio steps: settings.steps = { thumbnails, arms, gloves } (absent: thumbnails only)
            steps: settings.steps && typeof settings.steps === "object" ? settings.steps : { thumbnails: true },
            arms: { base: {}, top: null }, // arms step: [gender] = frame without top and arms; { gender, top, image }
            gloves: { base: {}, frames: {} }, // gloves step: [gender] = frame without arms; [gender] = Map(drawable -> frame)
            layering: { base: {}, top: null }, // layering step: [gender] = frame without top and undershirt; the top's frames
            sinceManifest: 0,
            baselines: new Map(),
            decoded: new Map(),
        };
        sessions.set(token, session);
        return session;
    }

    function isExpired(session, now) {
        return now - session.lastSeen > IDLE_MS || now - session.started > LIFETIME_MS;
    }

    const toInt = (value) => (value !== null && value !== undefined && /^\d{1,6}$/.test(value) ? Number(value) : undefined);

    // The shot a query describes, in the form Manifest.validShot checks
    function shotFromQuery(query) {
        return {
            mode: query.get("mode"),
            baselineKey: query.get("baselineKey") ?? undefined,
            gender: query.get("gender"),
            kind: query.get("kind"),
            id: toInt(query.get("id")),
            drawable: toInt(query.get("drawable")),
            texture: toInt(query.get("texture")),
            collection: query.get("collection") ?? undefined,
            localIndex: toInt(query.get("localIndex")),
            canvas: query.has("canvas") ? Number(query.get("canvas")) : undefined,
        };
    }

    // Baseline keys: "<gender>:<kind>:<id>:<arms: none | drawable_texture>[:z<step>]" (step: framing pulled back)
    const BASELINE_KEY = /^(male|female):(component|prop):(\d+):(none|\d+_\d+)(?::z([1-9]))?$/;

    // Whether a valid shot belongs to the run's plan
    function inPlan(plan, shot) {
        const key = shot.baselineKey !== undefined ? BASELINE_KEY.exec(shot.baselineKey) : null;
        if (shot.mode === "baseline") {
            return key !== null && plan.genders.has(key[1]) && plan.slots.has(`${key[2]}:${Number(key[3])}`);
        }
        if (!plan.genders.has(shot.gender) || !plan.slots.has(`${shot.kind}:${shot.id}`)) return false;
        if (shot.mode === "garment") {
            return key !== null && key[1] === shot.gender && key[2] === shot.kind && Number(key[3]) === shot.id
                && Number(key[5] ?? 0) === shot.step;
        }
        return true;
    }

    // A frame of the arms or gloves step, or null when a field is out of range
    function toolShot(query) {
        const mode = query.get("mode");
        const gender = query.get("gender");
        if (!Object.hasOwn(TOOL_MODES, mode) || !isGender(gender)) return null;
        const shot = { mode, tool: TOOL_MODES[mode], gender };
        if (mode === "armstop" || mode === "armscand" || mode === "layernone" || mode === "layerprobe" || mode === "layerpair") {
            shot.top = toInt(query.get("top"));
            if (shot.top === undefined || shot.top > 9999) return null;
        }
        if (mode === "armscand" || mode === "glove") {
            shot.arms = toInt(query.get("arms"));
            shot.texture = toInt(query.get("texture")) ?? 0;
            if (shot.arms === undefined || shot.arms > 9999 || shot.texture > 255) return null;
        }
        if (mode === "layerprobe") {
            shot.probe = toInt(query.get("probe"));
            if (shot.probe !== 1 && shot.probe !== 2) return null;
        }
        if (mode === "layerpair") {
            shot.under = toInt(query.get("under"));
            if (shot.under === undefined || shot.under > 9999) return null;
        }
        return shot;
    }

    // A number in [min, max] from the query, else undefined
    const toNumber = (value, min, max) => {
        const number = value === null || value === "" ? NaN : Number(value);
        return number >= min && number <= max ? number : undefined;
    };

    const lower = (headers) => {
        const out = {};
        for (const [key, value] of Object.entries(headers || {})) out[key.toLowerCase()] = String(value);
        return out;
    };

    /**
     * Checks a request before its body is read: route, method, token, run expiry, plan membership, declared size.
     * request = { method, path, headers }. Returns { status, error } or { session, shot }.
     */
    function admit(sessions, request, now) {
        const url = new URL(request.path || "/", "http://local");
        const path = url.pathname.replace(/^\/[^/]+(?=\/thumbs\/)/, "");
        if (path !== UPLOAD_PATH) return { status: 404, error: "not_found" };
        if (request.method !== "POST") return { status: 405, error: "method" };
        const token = url.searchParams.get("token") || lower(request.headers)["x-illenium-token"];
        const session = token ? sessions.get(token) : undefined;
        if (!session) return { status: 403, error: "token" };
        if (isExpired(session, now)) {
            sessions.delete(token);
            return { status: 403, error: "expired" };
        }
        const query = url.searchParams;
        const declared = Number(lower(request.headers)["content-length"]);
        if (Object.hasOwn(TOOL_MODES, query.get("mode"))) {
            const shot = toolShot(query);
            if (!shot) return { status: 400, error: "shot" };
            if (!session.steps[shot.tool] || !session.plan.genders.has(shot.gender)) return { status: 403, error: "plan" };
            if (declared > session.settings.maxUploadBytes) return { status: 413, error: "size" };
            session.lastSeen = now;
            return { session, shot };
        }
        if (!session.steps.thumbnails) return { status: 403, error: "plan" };
        const shot = Manifest.validShot(shotFromQuery(query));
        if (!shot) return { status: 400, error: "shot" };
        // Garment capture details: framing step (0 standard), attempt (2: re-shot after a longer wait), whether the
        // client saw the drawable stream in, the neck's height on screen, the slot's canvas
        shot.step = Math.trunc(toNumber(query.get("step"), 0, 9) ?? 0);
        shot.attempt = Math.trunc(toNumber(query.get("attempt"), 1, 2) ?? 1);
        shot.loaded = query.get("loaded") !== "0";
        shot.neck = toNumber(query.get("neck"), 0.01, 0.99);
        shot.head = query.get("head") === "1";
        shot.canvas = toNumber(query.get("canvas"), 0.05, 2);
        if (!inPlan(session.plan, shot)) return { status: 403, error: "plan" };
        if (shot.mode !== "baseline" && session.written >= session.settings.maxPerSession) return { status: 429, error: "limit" };
        if (declared > session.settings.maxUploadBytes) return { status: 413, error: "size" };
        session.lastSeen = now;
        return { session, shot };
    }

    /** "png", "jpeg", "webp" or null, from the first bytes */
    function imageType(bytes) {
        if (bytes.length >= 8 && bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47) return "png";
        if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return "jpeg";
        if (bytes.length >= 12 && bytes.toString("latin1", 0, 4) === "RIFF" && bytes.toString("latin1", 8, 12) === "WEBP") return "webp";
        return null;
    }

    /** The bytes of form field `field` in a multipart/form-data body, or null */
    function multipartField(body, contentType, field) {
        const match = /boundary=(?:"([^"]+)"|([^;]+))/i.exec(contentType || "");
        if (!match) return null;
        const boundary = Buffer.from(`--${(match[1] || match[2]).trim()}`, "latin1");
        let start = body.indexOf(boundary);
        while (start !== -1) {
            const headerStart = start + boundary.length + 2; // CRLF
            const headerEnd = body.indexOf("\r\n\r\n", headerStart, "latin1");
            if (headerEnd === -1) return null;
            const headers = body.toString("latin1", headerStart, headerEnd);
            const next = body.indexOf(boundary, headerEnd + 4);
            if (next === -1) return null;
            const name = /name="([^"]*)"/i.exec(headers);
            if (name && name[1] === field) return body.subarray(headerEnd + 4, next - 2); // without the CRLF before the boundary
            start = next;
        }
        return null;
    }

    /**
     * The uploaded image: multipart field "file" (screenshot-basic's requestScreenshotUpload) or the raw body.
     * Returns { image, type } or { status, error }.
     */
    function readImage(body, headers, maxBytes) {
        if (body.length > maxBytes) return { status: 413, error: "size" };
        const contentType = lower(headers)["content-type"] || "";
        const image = /^multipart\/form-data/i.test(contentType) ? multipartField(body, contentType, "file") : body;
        if (!image || image.length === 0) return { status: 400, error: "no_image" };
        const type = imageType(image);
        if (!type) return { status: 415, error: "not_an_image" };
        return { image, type };
    }

    /** Key of a piece shot, for refusing a second upload of the same image in one run */
    function pieceKey(shot) {
        return `${shot.gender}:${shot.kind}:${shot.id}:${shot.drawable}:${shot.texture}`;
    }

    globalThis.IlleniumThumbnailUpload = {
        IDLE_MS,
        LIFETIME_MS,
        createPlan,
        createSession,
        isExpired,
        admit,
        imageType,
        multipartField,
        readImage,
        pieceKey,
    };
})();
