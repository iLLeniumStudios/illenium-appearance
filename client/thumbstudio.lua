-- Thumbnail capture studio, client side (Config.Thumbnails.capture; README "Clothing thumbnails", docs/capture-studio.md).
-- Started by the server (/appearancethumbs, server/thumbnails.lua) in a private routing bucket. A local stand-in ped in
-- the sky, in front of a drawn backdrop, with time, weather and camera frozen:
--   garments (clothing and props): per slot (and arms) one baseline frame without the piece, then one frame per piece;
--   the server keeps what differs (difference matting), so the image shows the garment alone. With body = "hidden" the
--   stand-in has no body meshes (components set to -1), so the inside of a garment shows instead of skin;
--   hair and barber overlays: photographed on the head (kept on the ped, key colour removed), for barber / creator grids.
-- X cancels; scope "missing" continues where a run stopped. Covers every drawable the client has, add-on packs included.
-- Frames never travel over the game connection: screenshot-basic posts each one over HTTP to the server's upload route
-- (server/thumbnails/capture.js) with the run's token; failed uploads are retried once, repeated failures stop the run.
local client = client
local settings = Config.Thumbnails.capture

local STUDIO = Thumbnails.STUDIO -- open sky over the sea, away from map geometry
local STUDIO_HEADING = 180.0
local SETTLE_MS = 150 -- after streaming finished, before the shot (cloth physics, LOD)
local STREAM_MS = 3000 -- longest wait for a drawable to stream in
local PATIENT_STREAM_MS, PATIENT_SETTLE_MS = 10000, 1000 -- second attempt at a piece that showed nothing
local CAPTURE_FRAMES = 3 -- screenshot-basic grabs the frame on its next rendered frame; the scene must not change before
-- Watchdog: a piece (streaming, settling, shot, upload) or a baseline taking longer than this fails as "timeout" and the
-- run moves on (screenshot-basic never answers when its request fails or its page hangs)
local PIECE_TIMEOUT_MS = math.max(5, tonumber(settings.pieceTimeout) or 15) * 1000
local MAX_CONSECUTIVE_FAILURES = 5
local CANCEL_CONTROL = 73 -- X
local DEFAULT_MS_PER_GAME_MINUTE = 2000

local MODELS = { male = "mp_m_freemode_01", female = "mp_f_freemode_01" }
-- Body of the stand-in. "skin": nothing worn, skin everywhere. "hidden": no body meshes (-1), only the head remains (and
-- with settings.headCollection not even that); masks, bags, chains, armour and decals use their "nothing" drawable 0.
local SKIN_BODY = {
    male = { [1] = 0, [3] = 15, [4] = 61, [5] = 0, [6] = 34, [7] = 0, [8] = 15, [9] = 0, [10] = 0, [11] = 15 },
    female = { [1] = 0, [3] = 15, [4] = 15, [5] = 0, [6] = 35, [7] = 0, [8] = 14, [9] = 0, [10] = 0, [11] = 15 },
}
local HIDDEN_BODY = { [1] = 0, [3] = -1, [4] = -1, [5] = 0, [6] = -1, [7] = 0, [8] = -1, [9] = 0, [10] = 0, [11] = -1 }
local PROP_IDS = { 0, 1, 2, 6, 7 }
local OVERLAY_IDS = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 }

local GARMENT_SLOTS = {
    { kind = "component", id = 1 }, { kind = "component", id = 3 }, { kind = "component", id = 4 },
    { kind = "component", id = 5 }, { kind = "component", id = 6 }, { kind = "component", id = 7 },
    { kind = "component", id = 8 }, { kind = "component", id = 9 }, { kind = "component", id = 10 },
    { kind = "component", id = 11 },
    { kind = "prop", id = 0 }, { kind = "prop", id = 1 }, { kind = "prop", id = 2 }, { kind = "prop", id = 6 }, { kind = "prop", id = 7 },
}
-- On the head: hair (component 2) and the barber's overlays; colour type 1 = hair colours, 2 = makeup colours
local PED_SLOTS = {
    { kind = "component", id = 2 },
    { kind = "overlay", id = 1, colorType = 1 }, { kind = "overlay", id = 2, colorType = 1 },
    { kind = "overlay", id = 4, colorType = 0 }, { kind = "overlay", id = 5, colorType = 2 },
    { kind = "overlay", id = 8, colorType = 2 }, { kind = "overlay", id = 10, colorType = 1 },
}
local PED_COLORS = { hair = 3, overlay = 3 } -- a mid brown hair colour / a visible makeup colour

local BONES = {
    head = 31086, neck = 39317, spine = 24818, pelvis = 11816, leftHand = 18905, rightHand = 57005,
    leftClavicle = 64729, rightClavicle = 10706,
}
-- Camera per slot: the bone it looks at, metres above it, distance, field of view, angle around the ped (0 = front,
-- 90 = the ped's left side, 180 = back) and canvas: the share of the frame's shorter side one image covers, so every
-- piece of a slot keeps the same scale (bigger pieces grow it; pieces leaving the frame are shot again from farther away,
-- settings.reframe). The same for every drawable of a slot. Front views, except bags and parachutes (5: from behind,
-- where the bag is), hair (2) and hats (prop 0) slightly turned, ears (prop 2) and the wrists (props 6, 7) from the side.
-- Tops (11) are framed for knee-length coats with a hood.
local CAMERAS = {
    component = {
        [1] = { bone = "head", up = 0.02, distance = 0.8, fov = 32.0, angle = 0.0, canvas = 0.55 },
        [2] = { bone = "head", up = 0.04, distance = 0.75, fov = 32.0, angle = 25.0, canvas = 0.7 },
        [3] = { bone = "spine", up = -0.15, distance = 1.9, fov = 38.0, angle = 0.0, canvas = 0.9 },
        [4] = { bone = "pelvis", up = -0.38, distance = 2.0, fov = 38.0, angle = 0.0, canvas = 0.85 },
        [5] = { bone = "spine", up = -0.05, distance = 1.5, fov = 38.0, angle = 180.0, canvas = 0.7 },
        [6] = { bone = "pelvis", up = -0.86, distance = 1.1, fov = 34.0, angle = 20.0, canvas = 0.6 },
        [7] = { bone = "spine", up = 0.18, distance = 0.95, fov = 34.0, angle = 0.0, canvas = 0.6 },
        [8] = { bone = "spine", up = -0.05, distance = 1.35, fov = 38.0, angle = 0.0, canvas = 0.75 },
        [9] = { bone = "spine", up = -0.05, distance = 1.4, fov = 38.0, angle = 0.0, canvas = 0.75 },
        [10] = { bone = "spine", up = -0.05, distance = 1.4, fov = 38.0, angle = 0.0, canvas = 0.6 },
        [11] = { bone = "spine", up = -0.22, distance = 1.95, fov = 38.0, angle = 0.0, canvas = 0.85 },
    },
    prop = {
        [0] = { bone = "head", up = 0.08, distance = 0.85, fov = 32.0, angle = 15.0, canvas = 0.6 },
        [1] = { bone = "head", up = 0.03, distance = 0.55, fov = 30.0, angle = 0.0, canvas = 0.6 },
        [2] = { bone = "head", up = 0.0, distance = 0.5, fov = 30.0, angle = 90.0, canvas = 0.45 },
        [6] = { bone = "leftHand", up = 0.0, distance = 0.5, fov = 32.0, angle = 90.0, canvas = 0.5 },
        [7] = { bone = "rightHand", up = 0.0, distance = 0.5, fov = 32.0, angle = -90.0, canvas = 0.5 },
    },
    overlay = {
        [1] = { bone = "head", up = 0.0, distance = 0.7, fov = 30.0, angle = 0.0 },
        [2] = { bone = "head", up = 0.05, distance = 0.6, fov = 30.0, angle = 0.0 },
        [4] = { bone = "head", up = 0.03, distance = 0.6, fov = 30.0, angle = 0.0 },
        [5] = { bone = "head", up = 0.0, distance = 0.6, fov = 30.0, angle = 0.0 },
        [8] = { bone = "head", up = -0.03, distance = 0.6, fov = 30.0, angle = 0.0 },
        [10] = { bone = "spine", up = 0.1, distance = 1.0, fov = 34.0, angle = 0.0 },
    },
}

-- Slots worn below the head: the head and neck above them are cleaned out of their images (the neck's height on screen
-- goes with every frame, server/thumbnails/image.js removeRemnants)
local BELOW_HEAD = { [3] = true, [4] = true, [5] = true, [6] = true, [7] = true, [8] = true, [9] = true, [10] = true, [11] = true }
-- Slots worn on the head: face parts the piece does not cover are dropped from their images (removeIslands)
local ON_HEAD = { component = { [1] = true }, prop = { [0] = true, [1] = true, [2] = true } }
-- Slots whose drawable 0 is "nothing worn": never photographed (server/thumbnails/manifest.js NOTHING_SLOTS)
local NOTHING_SLOTS = { [1] = true, [5] = true, [7] = true, [9] = true, [10] = true }

local running = false

local function rotateZ(vector, degrees)
    local radians = math.rad(degrees)
    local c, s = math.cos(radians), math.sin(radians)
    return vector3(vector.x * c - vector.y * s, vector.x * s + vector.y * c, 0.0)
end

local function normalize(v)
    local length = math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
    return length > 0 and vector3(v.x / length, v.y / length, v.z / length) or v
end

local function cross(a, b)
    return vector3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
end

-- Frame state shared with the draw thread. pose: the frozen pose it keeps on the ped; reposed: bumped whenever it had
-- to start the pose again (the baselines are taken again then)
local frame = { target = nil, direction = nil, key = nil, ped = nil, pose = nil, posePending = false, reposed = 0 }

local function drawBackdrop()
    local target, direction, key = frame.target, frame.direction, frame.key
    if not target then
        return
    end
    local up = vector3(0.0, 0.0, 1.0)
    local right = normalize(cross(direction, up))
    local center = target - direction * 2.5
    local half = 4.0
    local a = center + (right * half) + (up * half)
    local b = center - (right * half) + (up * half)
    local c = center - (right * half) - (up * half)
    local d = center + (right * half) - (up * half)
    -- Both windings: DrawPoly only draws the side facing the camera
    DrawPoly(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z, key[1], key[2], key[3], 255)
    DrawPoly(c.x, c.y, c.z, b.x, b.y, b.z, a.x, a.y, a.z, key[1], key[2], key[3], 255)
    DrawPoly(c.x, c.y, c.z, d.x, d.y, d.z, a.x, a.y, a.z, key[1], key[2], key[3], 255)
    DrawPoly(a.x, a.y, a.z, d.x, d.y, d.z, c.x, c.y, c.z, key[1], key[2], key[3], 255)
    -- Soft front light, the same for every shot
    local light = target + direction * 1.2 + up * 0.6
    DrawLightWithRange(light.x, light.y, light.z, 255, 255, 255, 4.0, 1.5)
end

-- Where the ped's chest faces, from its skeleton (clavicles: left to right, turned a quarter towards the front), so the
-- camera finds the front whatever the entity's heading or the pose animation's root does
local function frontOf(ped)
    local left = GetPedBoneCoords(ped, BONES.leftClavicle, 0.0, 0.0, 0.0)
    local right = GetPedBoneCoords(ped, BONES.rightClavicle, 0.0, 0.0, 0.0)
    local across = vector3(right.x - left.x, right.y - left.y, 0.0)
    if math.sqrt(across.x * across.x + across.y * across.y) < 0.05 then
        local forward = GetEntityForwardVector(ped)
        return normalize(vector3(forward.x, forward.y, 0.0))
    end
    return normalize(cross(vector3(0.0, 0.0, 1.0), across))
end

-- Camera of a preset ({ bone, up, distance, fov, angle, canvas }), computed from the ped's bones once and then reused
-- unchanged, so a baseline and its pieces are pixel-aligned. neck: the neck's world position for slots worn below the head
local function viewFor(ped, preset, kind, id)
    local bone = GetPedBoneCoords(ped, BONES[preset.bone], 0.0, 0.0, 0.0)
    local target = vector3(bone.x, bone.y, bone.z + preset.up)
    local direction = normalize(rotateZ(frontOf(ped), preset.angle))
    local neck = kind == "component" and BELOW_HEAD[id] and GetPedBoneCoords(ped, BONES.neck, 0.0, 0.0, 0.0) or nil
    return {
        target = target, direction = direction, distance = preset.distance, position = target + direction * preset.distance,
        fov = preset.fov, canvas = preset.canvas, neck = neck,
    }
end

-- Camera of a slot (CAMERAS)
local function cameraFor(ped, kind, id)
    return viewFor(ped, CAMERAS[kind][id], kind, id)
end

-- The same view from `zoom` times farther away (a piece that left the frame)
local function pulledBack(view, zoom)
    local distance = view.distance * zoom
    return {
        target = view.target, direction = view.direction, distance = distance, position = view.target + view.direction * distance,
        fov = view.fov, canvas = view.canvas, neck = view.neck,
    }
end

local function applyCamera(cam, view)
    SetCamCoord(cam, view.position.x, view.position.y, view.position.z)
    PointCamAtCoord(cam, view.target.x, view.target.y, view.target.z)
    SetCamFov(cam, view.fov)
    frame.target, frame.direction = view.target, view.direction
end

-- The empty head of the optional capture asset (settings.headCollection), or nil when it is not streamed
local function hiddenHead(ped)
    if type(settings.headCollection) ~= "string" or settings.headCollection == "" then
        return
    end
    return client.getGlobalIndexFromCollection(ped, 0, settings.headCollection, 0, false)
end

local function clearOverlays(ped)
    for _, id in ipairs(OVERLAY_IDS) do
        SetPedHeadOverlay(ped, id, 255, 0.0)
    end
end

-- Puts the stand-in back to its empty look. body: "hidden" | "skin"; arms: { drawable, texture } or nil (body's own)
local function dress(ped, gender, body, arms)
    local outfit = body == "hidden" and HIDDEN_BODY or SKIN_BODY[gender]
    for id = 1, 11 do
        if id ~= 2 then
            SetPedComponentVariation(ped, id, outfit[id] or 0, 0, 0)
        end
    end
    if arms then
        SetPedComponentVariation(ped, 3, arms.drawable, arms.texture, 0)
    end
    SetPedComponentVariation(ped, 2, body == "hidden" and -1 or 0, 0, 0)
    local head = body == "hidden" and hiddenHead(ped)
    SetPedComponentVariation(ped, 0, head or 0, 0, 0)
    for _, id in ipairs(PROP_IDS) do
        ClearPedProp(ped, id)
    end
    clearOverlays(ped)
end

-- The neck's height on screen (0 top, 1 bottom) with the view's camera rendering, or nil
local function neckOnScreen(view)
    if not view.neck then
        return
    end
    local onScreen, _, y = GetScreenCoordFromWorldCoord(view.neck.x, view.neck.y, view.neck.z)
    if onScreen and y > 0.01 and y < 0.99 then
        return tonumber(("%.4f"):format(y))
    end
end

-- Streams a piece onto the stand-in and lets it settle. Returns whether it streamed in and is the variation worn.
-- patient: the second attempt at a piece that showed nothing (longer deadline and settling)
local function waitForStreaming(ped, kind, id, drawable, texture, patient)
    local deadline = GetGameTimer() + (patient and PATIENT_STREAM_MS or STREAM_MS)
    local loaded = true
    if kind == "component" then
        SetPedPreloadVariationData(ped, id, drawable, texture)
        while not HasPedPreloadVariationDataFinished(ped) do
            if GetGameTimer() >= deadline then
                loaded = false
                break
            end
            Wait(0)
        end
        SetPedComponentVariation(ped, id, drawable, texture, 0)
        ReleasePedPreloadVariationData(ped)
        loaded = loaded and IsPedComponentVariationValid(ped, id, drawable, texture) and GetPedDrawableVariation(ped, id) == drawable
    elseif kind == "prop" then
        SetPedPreloadPropData(ped, id, drawable, texture)
        while not HasPedPreloadPropDataFinished(ped) do
            if GetGameTimer() >= deadline then
                loaded = false
                break
            end
            Wait(0)
        end
        SetPedPropIndex(ped, id, drawable, texture, true)
        ReleasePedPreloadPropData(ped)
        loaded = loaded and GetPedPropIndex(ped, id) == drawable
    end
    Wait(patient and PATIENT_SETTLE_MS or SETTLE_MS)
    return loaded
end

-- The stand-in's pose (settings.pose), frozen at one moment so every frame of a slot is identical outside the piece
local function poseSettings()
    local pose = settings.pose
    if type(pose) ~= "table" or type(pose.dict) ~= "string" or type(pose.anim) ~= "string" then
        return
    end
    return { dict = pose.dict, anim = pose.anim, time = math.max(0.0, math.min(1.0, tonumber(pose.time) or 0.0)) }
end

local function loadAnimDict(dict)
    RequestAnimDict(dict)
    local deadline = GetGameTimer() + 5000
    while not HasAnimDictLoaded(dict) do
        if GetGameTimer() > deadline then
            return false
        end
        Wait(0)
    end
    return true
end

-- No idle variations, head turns, IK, facial idles or reactions on the stand-in
local function stillPed(ped, gender)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedCanPlayAmbientAnims(ped, false)
    SetPedCanPlayAmbientBaseAnims(ped, false)
    SetPedCanPlayGestureAnims(ped, false)
    SetPedCanPlayVisemeAnims(ped, false, false)
    SetPedCanHeadIk(ped, false)
    SetPedCanArmIk(ped, false)
    SetPedCanLegIk(ped, false)
    SetPedCanTorsoIk(ped, false)
    SetPedCanRagdoll(ped, false)
    SetFacialIdleAnimOverride(ped, "mood_normal_1", ("facials@gen_%s@base"):format(gender))
    ClearPedTasksImmediately(ped)
end

-- Starts the pose and freezes it at its moment; false when it did not start
local function holdPose(ped, pose)
    TaskPlayAnim(ped, pose.dict, pose.anim, 1000.0, 1000.0, -1, 1, 0.0, false, false, false)
    local deadline = GetGameTimer() + 2000
    while not IsEntityPlayingAnim(ped, pose.dict, pose.anim, 3) do
        if GetGameTimer() > deadline then
            return false
        end
        Wait(0)
    end
    SetEntityAnimCurrentTime(ped, pose.dict, pose.anim, pose.time)
    SetEntityAnimSpeed(ped, pose.dict, pose.anim, 0.0)
    for _ = 1, 5 do
        Wait(0)
    end
    return true
end

-- Run by the draw thread every frame: puts a pose back that something stopped (the baselines are taken again)
local function keepPose(ped)
    local pose = frame.pose
    if not pose then
        -- No pose: clear the idle variations every frame (the frames can still differ a little)
        ClearPedTasksImmediately(ped)
        return
    end
    if IsEntityPlayingAnim(ped, pose.dict, pose.anim, 3) then
        if frame.posePending then
            SetEntityAnimCurrentTime(ped, pose.dict, pose.anim, pose.time)
            SetEntityAnimSpeed(ped, pose.dict, pose.anim, 0.0)
            frame.posePending = false
            frame.reposed = frame.reposed + 1
        end
    elseif not frame.posePending then
        TaskPlayAnim(ped, pose.dict, pose.anim, 1000.0, 1000.0, -1, 1, 0.0, false, false, false)
        frame.posePending = true
    end
end

-- Uploads. A run: { base, limit, inFlight = { upload }, retries = { piece }, shots, failed, consecutive, lastError,
-- aborted, isCancelled, empty = { "<piece> <reason>" }, failedPieces = { "<piece> <error>" }, reframeSteps }.
-- An upload: { done, ok, error, retry ("edge" | "empty"), empty (reason), started, piece? }.
-- A piece: { gender, slot, drawable, texture, step (framing pulled back this many times), attempt, retried }.

---Where frames go: the configured URL, else the HTTP endpoint of the server this client is connected to
local function uploadBase(plan)
    return plan.uploadUrl or ("http://%s/%s/thumbs/upload"):format(GetCurrentServerEndpoint(), GetCurrentResourceName())
end

-- Integers as integers in the query (upload.js only reads digits)
local function queryFields(fields)
    local out = {}
    for key, value in pairs(fields) do
        out[key] = math.type(value) == "float" and math.tointeger(value) or value
    end
    return out
end

-- Asks screenshot-basic to grab the screen and post it; returns once the frame is grabbed (the upload continues)
-- The watchdog gives it PIECE_TIMEOUT_MS from the shot (streaming before it has its own deadlines, STREAM_MS)
local function startUpload(run, fields)
    local now = GetGameTimer()
    local upload = { done = false, started = now, deadline = now + PIECE_TIMEOUT_MS }
    exports["screenshot-basic"]:requestScreenshotUpload(Thumbnails.UploadUrl(run.base, queryFields(fields)), "file", { encoding = "png", headers = {} }, function(body)
        local ok, answer = pcall(json.decode, type(body) == "string" and body or "")
        upload.ok = ok and type(answer) == "table" and answer.ok == true
        upload.error = ok and type(answer) == "table" and answer.error or ("bad answer: " .. tostring(body):sub(1, 80))
        if upload.ok then
            upload.retry, upload.empty, upload.score, upload.layer, upload.clip = answer.retry, answer.empty, answer.score, answer.layer, answer.clip
        end
        upload.done = true
    end)
    for _ = 1, CAPTURE_FRAMES do
        Wait(0)
    end
    return upload
end

-- screenshot-basic never calls back when the request itself fails (server unreachable, blocked): time it out
local function isFinished(upload)
    if not upload.done and GetGameTimer() > upload.deadline then
        upload.done, upload.ok, upload.timedOut = true, false, true
        upload.error = "timeout (is the server's HTTP port reachable? Config.Thumbnails.capture.uploadUrl / pieceTimeout)"
    end
    return upload.done
end

local function noteFailure(run, upload)
    run.consecutive = run.consecutive + 1
    run.lastError = upload.error
    if run.consecutive >= MAX_CONSECUTIVE_FAILURES then
        run.aborted = upload.error
    end
end

local function describe(piece)
    return ("%s %s %d/%d_%d"):format(piece.gender, piece.slot.kind, piece.slot.id, piece.drawable, piece.texture)
end

-- Collects finished uploads: successes count; a piece the server wants again (it left the frame: one framing step
-- farther; it showed nothing: once more after a longer wait) and a piece's first failure are queued for the slot's
-- re-shoots; pieces recorded without an image are listed
local function collect(run)
    local still = {}
    for _, upload in ipairs(run.inFlight) do
        if isFinished(upload) then
            local piece = upload.piece
            if upload.onDone then
                -- Arms and gloves frames: their step handles the answer
                if upload.ok then
                    run.consecutive = 0
                else
                    noteFailure(run, upload)
                end
                upload.onDone(upload)
            elseif upload.ok then
                run.consecutive = 0
                if piece and upload.retry == "edge" and piece.step < run.reframeSteps then
                    piece.step = piece.step + 1
                    run.retries[#run.retries + 1] = piece
                elseif piece and upload.retry == "empty" and piece.attempt < 2 then
                    piece.attempt = 2
                    run.retries[#run.retries + 1] = piece
                elseif upload.empty then
                    run.empty[#run.empty + 1] = ("%s %s"):format(describe(piece), tostring(upload.empty))
                else
                    run.shots = run.shots + 1
                end
            else
                noteFailure(run, upload)
                -- A piece that timed out is not tried again: the run must go on
                if piece and not piece.retried and not upload.timedOut then
                    piece.retried = true
                    run.retries[#run.retries + 1] = piece
                else
                    run.failed = run.failed + 1
                    if piece then
                        run.failedPieces[#run.failedPieces + 1] = ("%s %s"):format(describe(piece), tostring(upload.error))
                    end
                end
            end
        else
            still[#still + 1] = upload
        end
    end
    run.inFlight = still
end

local function isStopped(run)
    return run.aborted ~= nil or run.isCancelled()
end

-- Waits until fewer than `limit` uploads are in flight (limit 1: all done)
local function waitForSlot(run, limit)
    collect(run)
    while #run.inFlight >= limit and not isStopped(run) do
        Wait(50)
        collect(run)
    end
end

-- Head blend skin and eye colour of the stand-in (same face shape), applied before the next frame
local function setFace(ped, skin, eyeColor)
    skin = math.floor(tonumber(skin) or 0)
    SetPedHeadBlendData(ped, 0, 0, 0, skin, skin, 0, 0.0, 1.0, 0.0, false)
    SetPedEyeColor(ped, math.floor(tonumber(eyeColor) or 0))
    local deadline = GetGameTimer() + 3000
    repeat
        Wait(0)
    until HasPedHeadBlendFinished(ped) or GetGameTimer() > deadline
    Wait(SETTLE_MS)
end

-- Uploads a frame and waits for its answer (baselines and skin keys: the piece's frame needs it on the server); one
-- retry, then the run stops
local function sendBaseline(run, fields)
    waitForSlot(run, 1)
    for attempt = 1, 2 do
        if isStopped(run) then
            return false
        end
        local upload = startUpload(run, fields)
        while not isFinished(upload) and not isStopped(run) do
            Wait(50)
        end
        if upload.ok then
            run.consecutive = 0
            return true, upload
        end
        noteFailure(run, upload)
        if attempt == 2 then
            run.aborted = run.aborted or upload.error
        end
    end
    return false
end

local function slotCount(ped, kind, id)
    if kind == "prop" then
        return GetNumberOfPedPropDrawableVariations(ped, id)
    elseif kind == "overlay" then
        return GetPedHeadOverlayNum(id)
    end
    return GetNumberOfPedDrawableVariations(ped, id)
end

local function textureCount(ped, kind, id, drawable)
    if kind == "prop" then
        return GetNumberOfPedPropTextureVariations(ped, id, drawable)
    elseif kind == "overlay" then
        return 1
    end
    return GetNumberOfPedTextureVariations(ped, id, drawable)
end

-- Which slots a scope covers: "all" / "missing" / "male" / "female" every slot, "<kind>:<id>" one
-- Slots left out of broad scopes (settings.skip, e.g. decals: jobs apply them, they are no items); a scope naming the
-- slot still captures it
local SKIPPED = {}
for _, entry in ipairs(type(settings.skip) == "table" and settings.skip or {}) do
    SKIPPED[tostring(entry)] = true
end

local function plannedSlots(scope)
    local kind, id = scope:match("^(%a+):(%d+)$")
    local slots = {}
    if kind then
        id = tonumber(id)
        for _, list in ipairs({ GARMENT_SLOTS, PED_SLOTS }) do
            for _, slot in ipairs(list) do
                if slot.kind == kind and slot.id == id then
                    slots[1] = slot
                end
            end
        end
        return slots
    end
    for _, slot in ipairs(GARMENT_SLOTS) do
        if not SKIPPED[slot.kind .. ":" .. slot.id] then
            slots[#slots + 1] = slot
        end
    end
    if settings.overlays then
        for _, slot in ipairs(PED_SLOTS) do
            slots[#slots + 1] = slot
        end
    end
    return slots
end

local function plannedGenders(scope, gender)
    if scope == "male" or scope == "female" then
        return { scope }
    end
    if gender == "male" or gender == "female" then
        return { gender }
    end
    return { "male", "female" }
end

-- Has an image, or was found empty (pieces that never streamed in are tried again)
local function isCaptured(index, kind, id, drawable, texture)
    local slot = index and index[kind] and index[kind][id]
    local entry = slot and slot.drawables[drawable]
    return entry ~= nil and (entry.hasTexture[texture] == true or entry.empty[texture] == "empty" or entry.empty[texture] == "confirmed")
end

local function isGarment(slot)
    return slot.kind ~= "overlay" and not (slot.kind == "component" and slot.id == 2)
end

-- Arms of the baseline and the shot of a garment: tops keep the game's arms with topArms = "forced", gloves (arms
-- drawables) are compared with the bare arms of their style (Config.GloveArms), so only the glove remains
local function armsFor(ped, gender, slot, drawable, texture)
    if slot.kind == "component" and slot.id == 11 and settings.topArms == "forced" then
        local arms = client.getForcedArms(ped, drawable, texture)
        return arms, arms
    end
    if slot.kind == "component" and slot.id == 3 then
        local _, bare = GloveArms.FindStyle(Config.GloveArms[gender], drawable)
        local baseline = bare and { drawable = bare, texture = 0 } or (settings.body ~= "hidden" and { drawable = 15, texture = 0 } or nil)
        return baseline, { drawable = drawable, texture = texture }
    end
end

local function armsKey(arms)
    return arms and ("%d_%d"):format(arms.drawable, arms.texture) or "none"
end

-- What the session changed, put back by restore() (also after an error)
local studio

local function restore()
    running = false
    frame.target = nil
    if not studio then
        return
    end
    local state = studio
    studio = nil
    frame.ped, frame.pose, frame.posePending = nil, nil, false
    Interface.hideTextUI()
    if state.pose then
        RemoveAnimDict(state.pose.dict)
    end
    if state.ped and DoesEntityExist(state.ped) then
        DeleteEntity(state.ped)
    end
    RenderScriptCams(false, false, 0, true, true)
    if state.cam then
        DestroyCam(state.cam, false)
    end
    NetworkClearClockTimeOverride()
    NetworkOverrideClockMillisecondsPerGameMinute(DEFAULT_MS_PER_GAME_MINUTE)
    ClearWeatherTypePersist()
    ClearFocus()
    if state.vehicle and DoesEntityExist(state.vehicle) then
        FreezeEntityPosition(state.vehicle, false)
    end
    FreezeEntityPosition(state.playerPed, false)
    -- The ped stayed where it was; only put it back when something moved it
    if not state.vehicle and #(GetEntityCoords(state.playerPed) - state.coords) > 2.0 then
        SetEntityCoordsNoOffset(state.playerPed, state.coords.x, state.coords.y, state.coords.z, false, false, false)
        SetEntityHeading(state.playerPed, state.heading)
    end
    SetEntityVisible(state.playerPed, true, false)
    SetEntityInvincible(state.playerPed, false)
end

-- Dresses the stand-in for one piece and points the camera; returns the upload fields, or nil when the run stopped
-- (a garment's baseline is uploaded first when its key is new). piece = { gender, slot, drawable, texture }.
local function preparePiece(run, ctx, piece)
    local ped, gender, slot, drawable, texture = ctx.ped, piece.gender, piece.slot, piece.drawable, piece.texture
    local kind, id = slot.kind, slot.id
    local collection, localIndex
    if kind ~= "overlay" then
        collection, localIndex = client.getCollectionData(ped, id, drawable, kind == "prop")
    end
    local fields = {
        token = ctx.token,
        gender = gender,
        kind = kind,
        id = id,
        drawable = drawable,
        texture = texture,
        collection = collection ~= "" and collection or nil,
        localIndex = collection ~= "" and localIndex or nil,
    }
    if isGarment(slot) then
        local baselineArms, shotArms = armsFor(ped, gender, slot, drawable, texture)
        local key = ("%s:%s:%d:%s"):format(gender, kind, id, armsKey(baselineArms))
        dress(ped, gender, ctx.body, baselineArms)
        Wait(SETTLE_MS)
        ctx.views[key] = ctx.views[key] or cameraFor(ped, kind, id)
        local view = ctx.views[key]
        -- A piece that left the frame: the same view from farther away, with its own baseline
        if piece.step > 0 then
            local zoomed = ("%s:z%d"):format(key, piece.step)
            ctx.views[zoomed] = ctx.views[zoomed] or pulledBack(view, ctx.reframe.factor ^ piece.step)
            key, view = zoomed, ctx.views[zoomed]
        end
        applyCamera(ctx.cam, view)
        Wait(0)
        if view.neck and view.neckY == nil then
            Wait(0)
            view.neckY = neckOnScreen(view) or false
        end
        -- The pose had to be started again: every baseline is taken again
        if ctx.reposed ~= frame.reposed then
            ctx.reposed = frame.reposed
            ctx.baselines = {}
        end
        -- A fresh baseline when the key is new and every settings.rebaselineEvery pieces (absorbs any drift)
        local since = ctx.baselines[key]
        if not since or (ctx.rebaselineEvery > 0 and since >= ctx.rebaselineEvery) then
            if not sendBaseline(run, { token = ctx.token, mode = "baseline", baselineKey = key }) then
                return
            end
            since = 0
        end
        ctx.baselines[key] = since + 1
        -- Gloves are the piece itself (streamed below); tops may bring their arms
        if shotArms and not (kind == "component" and id == 3) then
            SetPedComponentVariation(ped, 3, shotArms.drawable, shotArms.texture, 0)
        end
        local loaded = waitForStreaming(ped, kind, id, drawable, texture, piece.attempt > 1)
        fields.mode, fields.baselineKey, fields.canvas = "garment", key, view.canvas
        fields.step, fields.attempt, fields.loaded = piece.step, piece.attempt, loaded and 1 or 0
        fields.neck = view.neckY or nil
        fields.head = ON_HEAD[kind] and ON_HEAD[kind][id] and 1 or nil
        -- Skin key: the same frame with another skin and eye colour, uploaded (and kept by the server) before the piece's
        -- frame; whatever differs between the two is face, not piece
        if fields.head and type(settings.skinKey) == "table" then
            setFace(ped, settings.skinKey.skin, settings.skinKey.eyeColor)
            local sent = sendBaseline(run, {
                token = ctx.token, mode = "skinkey", gender = gender, kind = kind, id = id, drawable = drawable, texture = texture,
            })
            setFace(ped, settings.skinTone, 0)
            if not sent then
                return
            end
        end
    else
        dress(ped, gender, "skin", nil)
        if kind == "overlay" then
            SetPedHeadOverlay(ped, id, drawable, 1.0)
            if slot.colorType > 0 then
                SetPedHeadOverlayColor(ped, id, slot.colorType, PED_COLORS.overlay, PED_COLORS.overlay)
            end
            Wait(SETTLE_MS)
        else
            waitForStreaming(ped, kind, id, drawable, texture)
            SetPedHairColor(ped, PED_COLORS.hair, PED_COLORS.hair)
        end
        local viewKey = ("%s:%s:%d"):format(gender, kind, id)
        ctx.views[viewKey] = ctx.views[viewKey] or cameraFor(ped, kind, id)
        applyCamera(ctx.cam, ctx.views[viewKey])
        fields.mode = "ped"
    end
    Wait(0)
    return fields
end

local function shootPiece(run, ctx, piece)
    local fields = preparePiece(run, ctx, piece)
    if not fields or isStopped(run) then
        return
    end
    waitForSlot(run, run.limit)
    if isStopped(run) then
        return
    end
    local upload = startUpload(run, fields)
    upload.piece = piece
    run.inFlight[#run.inFlight + 1] = upload
end

-- Pauses a run while run.paused (the panel's pause button); returns whether the run may go on
local function checkpoint(run)
    while run.paused and not isStopped(run) do
        Wait(100)
    end
    return not isStopped(run)
end

-- Progress for the panel (run.onProgress) or, without the panel, the text UI
local function report(run, progress)
    progress.shots, progress.empty, progress.failed = run.shots, #run.empty, run.failed
    if run.onProgress then
        run.onProgress(progress)
    elseif progress.text then
        Interface.showTextUI(progress.text)
    end
end

-- The run state every step shares (uploads, stop, pause, results). plan: the server's plan (server/thumbnails.lua)
local function newRun(plan)
    local run = {
        plan = plan,
        base = uploadBase(plan),
        limit = plan.uploadsInFlight or 2,
        inFlight = {},
        retries = {},
        shots = 0,
        failed = 0,
        consecutive = 0,
        cancelled = false,
        paused = false,
        empty = {},
        failedPieces = {},
        reframeSteps = plan.reframe and plan.reframe.steps or 0,
        results = {}, -- per step: what the arms and gloves steps reported
    }
    run.isCancelled = function() return run.cancelled end
    return run
end

-- Opens the studio: the player hidden and frozen where they stand (never moved: frameworks save the ped's position, a
-- crash mid-run must not leave the character in the sky), the game's streaming focus on the studio, noon and clear
-- weather with the clock (almost) stopped, the scripted camera, the draw thread (backdrop, pose, X to stop) and the
-- stand-in's pose animation
local function openStudio(run)
    frame.key = run.plan.keyColor or settings.keyColor
    local playerPed = cache.ped
    local vehicle = GetVehiclePedIsIn(playerPed, false)
    studio = {
        playerPed = playerPed, coords = GetEntityCoords(playerPed), heading = GetEntityHeading(playerPed),
        vehicle = vehicle ~= 0 and vehicle or nil,
    }
    SetEntityVisible(playerPed, false, false)
    SetEntityInvincible(playerPed, true)
    FreezeEntityPosition(playerPed, true)
    if studio.vehicle then
        FreezeEntityPosition(studio.vehicle, true)
    end
    SetFocusPosAndVel(STUDIO.x, STUDIO.y, STUDIO.z, 0.0, 0.0, 0.0)
    -- Baselines and pieces must be lit the same: noon, clear, the clock (almost) stopped
    NetworkOverrideClockTime(12, 0, 0)
    NetworkOverrideClockMillisecondsPerGameMinute(1000000)
    SetWeatherTypeNowPersist("EXTRASUNNY")

    local cam = CreateCamWithParams("DEFAULT_SCRIPTED_CAMERA", STUDIO.x, STUDIO.y, STUDIO.z, 0.0, 0.0, 0.0, 35.0, false, 0)
    studio.cam = cam
    SetCamActive(cam, true)
    RenderScriptCams(true, false, 0, true, true)

    CreateThread(function()
        while running do
            HideHudAndRadarThisFrame()
            drawBackdrop()
            if frame.ped and DoesEntityExist(frame.ped) then
                keepPose(frame.ped)
            end
            if IsControlJustPressed(0, CANCEL_CONTROL) then
                run.cancelled = true
            end
            Wait(0)
        end
    end)

    local pose = poseSettings()
    if pose and not loadAnimDict(pose.dict) then
        print(("^3[illenium-appearance] Capture pose %s could not be loaded: the stand-in is not frozen (Config.Thumbnails.capture.pose).^0"):format(pose.dict))
        pose = nil
    end
    studio.pose = pose
    return cam
end

-- The stand-in of a gender, frozen in its pose and fully streamed in (the first baseline needs the head too)
local function spawnStandIn(gender)
    local model = joaat(MODELS[gender])
    lib.requestModel(model, 10000)
    local ped = CreatePed(4, model, STUDIO.x, STUDIO.y, STUDIO.z, STUDIO_HEADING, false, false)
    studio.ped = ped
    SetModelAsNoLongerNeeded(model)
    FreezeEntityPosition(ped, true)
    SetEntityHeading(ped, STUDIO_HEADING)
    SetEntityInvincible(ped, true)
    stillPed(ped, gender)
    setFace(ped, settings.skinTone, 0)
    local pose = studio.pose
    if pose and not holdPose(ped, pose) then
        print(("^3[illenium-appearance] Capture pose %s/%s did not start: the stand-in is not frozen.^0"):format(pose.dict, pose.anim))
    end
    local deadline = GetGameTimer() + 8000
    while (not HasPedHeadBlendFinished(ped) or not HaveAllStreamingRequestsCompleted(ped)) and GetGameTimer() < deadline do
        Wait(0)
    end
    Wait(500)
    frame.pose = pose and IsEntityPlayingAnim(ped, pose.dict, pose.anim, 3) and pose or nil
    frame.posePending = false
    frame.ped = ped
    return ped
end

local function removeStandIn(ped)
    frame.ped, frame.pose = nil, nil
    if DoesEntityExist(ped) then
        DeleteEntity(ped)
    end
    studio.ped = nil
end

-- The slot's re-shoots while its baselines are still on the server: failed uploads (once), pieces that left the frame
-- (one framing step farther each round) and pieces that showed nothing (once, after a longer wait)
local function finishSlot(run, ctx)
    waitForSlot(run, 1)
    for _ = 1, run.reframeSteps + 2 do
        if #run.retries == 0 or isStopped(run) then break end
        local retries = run.retries
        run.retries = {}
        for _, piece in ipairs(retries) do
            if isStopped(run) then break end
            shootPiece(run, ctx, piece)
        end
        waitForSlot(run, 1)
    end
    for _, piece in ipairs(run.retries) do
        run.failedPieces[#run.failedPieces + 1] = describe(piece) .. " not finished"
    end
    run.failed = run.failed + #run.retries
    run.retries = {}
end

local function findSlot(kind, id)
    for _, list in ipairs({ GARMENT_SLOTS, PED_SLOTS }) do
        for _, slot in ipairs(list) do
            if slot.kind == kind and slot.id == id then
                return slot
            end
        end
    end
end

-- Thumbnails step: every drawable of the planned slots and genders (or only plan.pieces), photographed and matted
local function captureThumbnails(run, cam)
    local plan = run.plan
    local body = settings.body == "skin" and "skin" or "hidden"
    -- plan.pieces ("capture these again"): [gender] = list of { slot, drawable, texture }, in slot order
    local listed
    if plan.pieces then
        listed = { male = {}, female = {} }
        for _, piece in ipairs(plan.pieces) do
            local slot = findSlot(piece.kind, piece.id)
            if slot then
                local list = listed[piece.gender]
                list[#list + 1] = { slot = slot, drawable = piece.drawable, texture = piece.texture }
            end
        end
    end
    for _, gender in ipairs(listed and { "male", "female" } or plannedGenders(plan.scope, plan.gender)) do
        if isStopped(run) then break end
        if not listed or #listed[gender] > 0 then
            local ped = spawnStandIn(gender)
            -- baselines: [key] = pieces shot since that baseline was sent; views: the camera of each slot / baseline key
            local ctx = {
                ped = ped, cam = cam, token = plan.token, body = body, baselines = {}, views = {}, reposed = frame.reposed,
                reframe = plan.reframe or { factor = 1.35, steps = 0 },
                rebaselineEvery = math.max(0, math.floor(tonumber(settings.rebaselineEvery) or 0)),
            }
            local function shoot(slot, drawable, texture, count)
                report(run, {
                    step = "thumbnails", gender = gender, kind = slot.kind, id = slot.id, drawable = drawable, total = count,
                    text = string.format(_L("thumbnails.progress"), gender, slot.kind, slot.id, drawable, count - 1, run.shots),
                })
                shootPiece(run, ctx, { gender = gender, slot = slot, drawable = drawable, texture = texture, step = 0, attempt = 1 })
            end
            if listed then
                local current
                for _, piece in ipairs(listed[gender]) do
                    if not checkpoint(run) then break end
                    if current and current ~= piece.slot then
                        finishSlot(run, ctx)
                    end
                    current = piece.slot
                    shoot(piece.slot, piece.drawable, piece.texture, slotCount(ped, piece.slot.kind, piece.slot.id))
                end
                finishSlot(run, ctx)
            else
                for _, slot in ipairs(plannedSlots(plan.scope)) do
                    if isStopped(run) then break end
                    local kind, id = slot.kind, slot.id
                    local count = slotCount(ped, kind, id)
                    local index
                    if plan.scope == "missing" then
                        local captured = lib.callback.await("illenium-appearance:server:capturedSlot", false, gender, kind, id)
                        index = Thumbnails.Index({ items = { [gender] = { [kind] = { [tostring(id)] = captured } } } }, gender)
                    end
                    for drawable = 0, count - 1 do
                        if not checkpoint(run) then break end
                        local textures = plan.perTexture and textureCount(ped, kind, id, drawable) or 1
                        for texture = 0, math.max(textures, 1) - 1 do
                            if isStopped(run) then break end
                            if not (kind == "component" and drawable == 0 and NOTHING_SLOTS[id]) and not isCaptured(index, kind, id, drawable, texture) then
                                shoot(slot, drawable, texture, count)
                            end
                        end
                    end
                    finishSlot(run, ctx)
                end
            end
            removeStandIn(ped)
        end
    end
end

-- Lets the last uploads finish before the server closes the run
local function drain(run)
    while #run.inFlight > 0 do
        Wait(50)
        collect(run)
    end
    run.failed = run.failed + #run.retries
    run.retries = {}
end

-- Steps after the thumbnails, registered by client/studio.lua: CaptureStudio.steps.arms / .gloves = function(run, cam)
local steps = {}

-- Runs a plan's steps (thumbnails, arms, gloves) in the studio, then closes it and reports. hooks: { onProgress(progress),
-- onEnd(summary) } for the panel. Returns once the run ended.
local function startRun(plan, hooks)
    if running or type(plan) ~= "table" or type(plan.token) ~= "string" or client.isPlayerCustomizing() then
        if type(plan) == "table" and type(plan.token) == "string" then
            TriggerServerEvent("illenium-appearance:server:thumbnailStudioEnd", plan.token)
        end
        return
    end
    running = true
    local run = newRun(plan)
    run.onProgress = hooks and hooks.onProgress
    CaptureStudio.current = run
    local ok, err = pcall(function()
        local cam = openStudio(run)
        if plan.steps == nil or plan.steps.thumbnails then
            captureThumbnails(run, cam)
        end
        for _, name in ipairs({ "arms", "gloves", "layering" }) do
            if plan.steps and plan.steps[name] and steps[name] and not isStopped(run) then
                drain(run)
                steps[name](run, cam)
            end
        end
        drain(run)
    end)
    CaptureStudio.current = nil
    restore()
    TriggerServerEvent("illenium-appearance:server:thumbnailStudioEnd", plan.token)
    if not ok then
        print(("^1[illenium-appearance] Capture studio stopped: %s^0"):format(tostring(err)))
        run.error = tostring(err)
    end
    local description
    if run.aborted then
        description = string.format(_L("thumbnails.failedUploads"), run.shots, tostring(run.aborted))
    else
        description = string.format(_L(run.cancelled and "thumbnails.cancelled" or "thumbnails.done"), run.shots, run.failed)
    end
    Interface.notify({
        title = _L("thumbnails.title"),
        description = description,
        type = (run.aborted or run.error) and "error" or (run.cancelled and "inform" or "success"),
        position = Config.NotifyOptions.position,
        duration = run.aborted and 15000 or nil
    })
    if run.aborted then
        print(("^1[illenium-appearance] Capture stopped after repeated upload failures (%s). Upload URL: %s^0"):format(tostring(run.aborted), run.base))
    end
    -- Run summary for review: pieces without an image (empty drawable / never streamed in) and pieces that failed
    print(("[illenium-appearance] Capture studio: %d images, %d pieces without an image, %d failed."):format(run.shots, #run.empty, run.failed))
    for _, line in ipairs(run.empty) do
        print("  no image: " .. line)
    end
    for _, line in ipairs(run.failedPieces) do
        print("  failed: " .. line)
    end
    if hooks and hooks.onEnd then
        hooks.onEnd({
            shots = run.shots, failed = run.failed, empty = run.empty, failedPieces = run.failedPieces,
            cancelled = run.cancelled, aborted = run.aborted, error = run.error, results = run.results,
        })
    end
end

-- Opens the studio without a run (the panel's review: the live stand-in, no uploads); returns the camera
local function openReview(plan)
    if running then
        return
    end
    running = true
    return openStudio(newRun(plan))
end

-- What client/studio.lua builds the arms and gloves steps and the review from
CaptureStudio = {
    steps = steps,
    startRun = startRun,
    openReview = openReview,
    closeReview = restore,
    isRunning = function() return running end,
    spawnStandIn = spawnStandIn,
    removeStandIn = removeStandIn,
    dress = dress,
    applyCamera = applyCamera,
    cameraFor = cameraFor,
    viewFor = viewFor,
    waitForStreaming = waitForStreaming,
    plannedGenders = plannedGenders,
    startUpload = startUpload,
    collect = collect,
    waitForSlot = waitForSlot,
    sendBaseline = sendBaseline,
    isStopped = isStopped,
    checkpoint = checkpoint,
    report = report,
    current = nil, -- the run in progress
}

RegisterNetEvent("illenium-appearance:client:thumbnailStudio", function(plan)
    startRun(plan)
end)

AddEventHandler("onResourceStop", function(resource)
    if resource == GetCurrentResourceName() then
        restore()
    end
end)
