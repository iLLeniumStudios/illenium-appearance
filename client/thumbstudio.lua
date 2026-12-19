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

local STUDIO = vector3(-1600.0, -3200.0, 900.0) -- open sky over the sea, away from map geometry
local STUDIO_HEADING = 180.0
local SETTLE_MS = 150 -- after streaming finished, before the shot (cloth physics, LOD)
local CAPTURE_FRAMES = 3 -- screenshot-basic grabs the frame on its next rendered frame; the scene must not change before
local UPLOAD_TIMEOUT_MS = 60000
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

local BONES = { head = 31086, spine = 24818, pelvis = 11816, leftHand = 18905, rightHand = 57005 }
-- Camera per slot: the bone it looks at, metres above it, distance, field of view, angle around the ped (0 = front,
-- 90 = the ped's left side, 180 = back) and canvas: the share of the frame's shorter side one image covers, so every
-- piece of a slot keeps the same scale (bigger pieces grow it). The same for every drawable of a slot.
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
        [11] = { bone = "spine", up = -0.08, distance = 1.5, fov = 38.0, angle = 0.0, canvas = 0.8 },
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

-- Frame state shared with the draw thread
local frame = { target = nil, direction = nil, key = nil, ped = nil }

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

-- Camera of a slot, computed from the ped's bones once and then reused unchanged, so a baseline and its pieces are
-- pixel-aligned even when the idle pose sways
local function cameraFor(ped, kind, id)
    local preset = CAMERAS[kind][id]
    local bone = GetPedBoneCoords(ped, BONES[preset.bone], 0.0, 0.0, 0.0)
    local target = vector3(bone.x, bone.y, bone.z + preset.up)
    local forward = GetEntityForwardVector(ped)
    local direction = normalize(rotateZ(vector3(forward.x, forward.y, 0.0), preset.angle))
    return { target = target, direction = direction, position = target + direction * preset.distance, fov = preset.fov, canvas = preset.canvas }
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

local function waitForStreaming(ped, kind, id, drawable, texture)
    local deadline = GetGameTimer() + 3000
    if kind == "component" then
        SetPedPreloadVariationData(ped, id, drawable, texture)
        while not HasPedPreloadVariationDataFinished(ped) and GetGameTimer() < deadline do
            Wait(0)
        end
        SetPedComponentVariation(ped, id, drawable, texture, 0)
        ReleasePedPreloadVariationData(ped)
    elseif kind == "prop" then
        SetPedPreloadPropData(ped, id, drawable, texture)
        while not HasPedPreloadPropDataFinished(ped) and GetGameTimer() < deadline do
            Wait(0)
        end
        SetPedPropIndex(ped, id, drawable, texture, true)
        ReleasePedPreloadPropData(ped)
    end
    Wait(SETTLE_MS)
end

-- Uploads. A run: { base, limit, inFlight = { upload }, retries = { piece }, shots, failed, consecutive, lastError,
-- aborted, isCancelled }. An upload: { done, ok, error, started, piece? }.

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
local function startUpload(run, fields)
    local upload = { done = false, started = GetGameTimer() }
    exports["screenshot-basic"]:requestScreenshotUpload(Thumbnails.UploadUrl(run.base, queryFields(fields)), "file", { encoding = "png", headers = {} }, function(body)
        local ok, answer = pcall(json.decode, type(body) == "string" and body or "")
        upload.ok = ok and type(answer) == "table" and answer.ok == true
        upload.error = ok and type(answer) == "table" and answer.error or ("bad answer: " .. tostring(body):sub(1, 80))
        upload.done = true
    end)
    for _ = 1, CAPTURE_FRAMES do
        Wait(0)
    end
    return upload
end

-- screenshot-basic never calls back when the request itself fails (server unreachable, blocked): time it out
local function isFinished(upload)
    if not upload.done and GetGameTimer() - upload.started > UPLOAD_TIMEOUT_MS then
        upload.done, upload.ok, upload.error = true, false, "timeout (is the server's HTTP port reachable? Config.Thumbnails.capture.uploadUrl)"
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

-- Collects finished uploads: successes count, a piece's first failure is queued for one retry
local function collect(run)
    local still = {}
    for _, upload in ipairs(run.inFlight) do
        if isFinished(upload) then
            if upload.ok then
                run.shots = run.shots + 1
                run.consecutive = 0
            else
                noteFailure(run, upload)
                if upload.piece and not upload.piece.retried then
                    upload.piece.retried = true
                    run.retries[#run.retries + 1] = upload.piece
                else
                    run.failed = run.failed + 1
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

-- Uploads a baseline and waits for its answer (its pieces need it on the server); one retry, then the run stops
local function sendBaseline(run, fields)
    waitForSlot(run, 1)
    for attempt = 1, 2 do
        if isStopped(run) then
            return false
        end
        local upload = startUpload(run, fields)
        while not isFinished(upload) do
            Wait(50)
        end
        if upload.ok then
            run.consecutive = 0
            return true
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
        slots[#slots + 1] = slot
    end
    if settings.overlays then
        for _, slot in ipairs(PED_SLOTS) do
            slots[#slots + 1] = slot
        end
    end
    return slots
end

local function plannedGenders(scope)
    if scope == "male" or scope == "female" then
        return { scope }
    end
    return { "male", "female" }
end

local function isCaptured(index, kind, id, drawable, texture)
    local slot = index and index[kind] and index[kind][id]
    local entry = slot and slot.drawables[drawable]
    return entry ~= nil and entry.hasTexture[texture] == true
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
    lib.hideTextUI()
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
    FreezeEntityPosition(state.playerPed, false)
    SetEntityCoordsNoOffset(state.playerPed, state.coords.x, state.coords.y, state.coords.z, false, false, false)
    SetEntityHeading(state.playerPed, state.heading)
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
        applyCamera(ctx.cam, ctx.views[key])
        if not ctx.baselines[key] then
            Wait(0)
            if not sendBaseline(run, { token = ctx.token, mode = "baseline", baselineKey = key }) then
                return
            end
            ctx.baselines[key] = true
        end
        -- Gloves are the piece itself (streamed below); tops may bring their arms
        if shotArms and not (kind == "component" and id == 3) then
            SetPedComponentVariation(ped, 3, shotArms.drawable, shotArms.texture, 0)
        end
        waitForStreaming(ped, kind, id, drawable, texture)
        fields.mode, fields.baselineKey, fields.canvas = "garment", key, ctx.views[key].canvas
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

local function capture(plan)
    local cancelled = false
    local function isCancelled() return cancelled end
    local run = {
        base = uploadBase(plan),
        limit = plan.uploadsInFlight or 2,
        inFlight = {},
        retries = {},
        shots = 0,
        failed = 0,
        consecutive = 0,
        isCancelled = isCancelled,
    }
    frame.key = plan.keyColor
    local manifest = plan.scope == "missing" and Thumbnails.Decode(LoadResourceFile(GetCurrentResourceName(), Thumbnails.MANIFEST_FILE)) or nil

    local playerPed = cache.ped
    studio = { playerPed = playerPed, coords = GetEntityCoords(playerPed), heading = GetEntityHeading(playerPed) }
    SetEntityVisible(playerPed, false, false)
    SetEntityInvincible(playerPed, true)
    SetEntityCoordsNoOffset(playerPed, STUDIO.x, STUDIO.y, STUDIO.z - 20.0, false, false, false)
    FreezeEntityPosition(playerPed, true)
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
                -- No idle variations between a baseline and its pieces
                ClearPedTasksImmediately(frame.ped)
            end
            if IsControlJustPressed(0, CANCEL_CONTROL) then
                cancelled = true
            end
            Wait(0)
        end
    end)

    local body = settings.body == "skin" and "skin" or "hidden"
    for _, gender in ipairs(plannedGenders(plan.scope)) do
        if cancelled then break end
        local model = joaat(MODELS[gender])
        lib.requestModel(model, 10000)
        local ped = CreatePed(4, model, STUDIO.x, STUDIO.y, STUDIO.z, STUDIO_HEADING, false, false)
        studio.ped, frame.ped = ped, ped
        SetModelAsNoLongerNeeded(model)
        FreezeEntityPosition(ped, true)
        SetEntityInvincible(ped, true)
        SetBlockingOfNonTemporaryEvents(ped, true)
        SetPedCanPlayAmbientAnims(ped, false)
        SetPedCanPlayGestureAnims(ped, false)
        local skin = math.floor(tonumber(settings.skinTone) or 0)
        SetPedHeadBlendData(ped, 0, 0, 0, skin, skin, 0, 0.0, 1.0, 0.0, false)
        local index = manifest and Thumbnails.Index(manifest, gender)
        -- baselines: keys sent this run; views: the camera of each slot / baseline key
        local ctx = { ped = ped, cam = cam, token = plan.token, body = body, baselines = {}, views = {} }

        for _, slot in ipairs(plannedSlots(plan.scope)) do
            if isStopped(run) then break end
            local kind, id = slot.kind, slot.id
            local count = slotCount(ped, kind, id)
            for drawable = 0, count - 1 do
                if isStopped(run) then break end
                local textures = plan.perTexture and textureCount(ped, kind, id, drawable) or 1
                for texture = 0, math.max(textures, 1) - 1 do
                    if isStopped(run) then break end
                    if not isCaptured(index, kind, id, drawable, texture) then
                        lib.showTextUI(string.format(_L("thumbnails.progress"), gender, kind, id, drawable, count - 1, run.shots))
                        shootPiece(run, ctx, { gender = gender, slot = slot, drawable = drawable, texture = texture })
                    end
                end
            end
            -- The slot's failed pieces get one more try, while the slot's baselines are still on the server
            waitForSlot(run, 1)
            local retries = run.retries
            run.retries = {}
            for _, piece in ipairs(retries) do
                if isStopped(run) then break end
                shootPiece(run, ctx, piece)
            end
            waitForSlot(run, 1)
            run.failed = run.failed + #run.retries
            run.retries = {}
        end
        DeleteEntity(ped)
        studio.ped, frame.ped = nil, nil
    end

    -- Let the last uploads finish before the server closes the run
    while #run.inFlight > 0 do
        Wait(50)
        collect(run)
    end
    run.failed = run.failed + #run.retries

    restore()
    TriggerServerEvent("illenium-appearance:server:thumbnailStudioEnd", plan.token)
    local description
    if run.aborted then
        description = string.format(_L("thumbnails.failedUploads"), run.shots, tostring(run.aborted))
    else
        description = string.format(_L(cancelled and "thumbnails.cancelled" or "thumbnails.done"), run.shots, run.failed)
    end
    lib.notify({
        title = _L("thumbnails.title"),
        description = description,
        type = run.aborted and "error" or (cancelled and "inform" or "success"),
        position = Config.NotifyOptions.position,
        duration = run.aborted and 15000 or nil
    })
    if run.aborted then
        print(("^1[illenium-appearance] Thumbnail capture stopped after repeated upload failures (%s). Upload URL: %s^0"):format(tostring(run.aborted), run.base))
    end
end

RegisterNetEvent("illenium-appearance:client:thumbnailStudio", function(plan)
    if running or type(plan) ~= "table" or type(plan.token) ~= "string" or client.isPlayerCustomizing() then
        if type(plan) == "table" then
            TriggerServerEvent("illenium-appearance:server:thumbnailStudioEnd", plan.token)
        end
        return
    end
    running = true
    local ok, err = pcall(capture, plan)
    if not ok then
        restore()
        print(("^1[illenium-appearance] Thumbnail capture stopped: %s^0"):format(tostring(err)))
        TriggerServerEvent("illenium-appearance:server:thumbnailStudioEnd", plan.token)
    end
end)

AddEventHandler("onResourceStop", function(resource)
    if resource == GetCurrentResourceName() then
        restore()
    end
end)
