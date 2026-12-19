-- Thumbnail capture studio, client side (Config.Thumbnails.capture; README "Clothing thumbnails"). Started by the server
-- (/appearancethumbs, server/thumbnails.lua) in a private routing bucket: a local stand-in ped in the sky wears one
-- drawable at a time with nothing else, a scripted camera frames the slot the same way for every drawable, a key-colour
-- backdrop is drawn behind it, and screenshot-basic photographs the screen. The server keys, trims and stores the image.
-- X cancels. Covers every drawable the client has streamed, addon packs included.
local client = client

local STUDIO = vector3(-1600.0, -3200.0, 900.0) -- open sky over the sea, away from map geometry
local STUDIO_HEADING = 180.0
local MAX_PENDING_UPLOADS = 2
local UPLOAD_BYTES_PER_SECOND = 4000000
local SETTLE_MS = 120 -- after streaming finished, before the shot (cloth physics, LOD)
local CANCEL_CONTROL = 73 -- X

local MODELS = { male = "mp_m_freemode_01", female = "mp_f_freemode_01" }
-- Nothing worn: every slot of the stand-in shows skin, so a shot shows only the captured piece
local BASE_OUTFIT = {
    male = { [1] = 0, [3] = 15, [4] = 61, [5] = 0, [6] = 34, [7] = 0, [8] = 15, [9] = 0, [10] = 0, [11] = 15 },
    female = { [1] = 0, [3] = 15, [4] = 15, [5] = 0, [6] = 35, [7] = 0, [8] = 14, [9] = 0, [10] = 0, [11] = 15 },
}
local SLOTS = {
    { kind = "component", id = 1 }, { kind = "component", id = 3 }, { kind = "component", id = 4 },
    { kind = "component", id = 5 }, { kind = "component", id = 6 }, { kind = "component", id = 7 },
    { kind = "component", id = 8 }, { kind = "component", id = 9 }, { kind = "component", id = 10 },
    { kind = "component", id = 11 },
    { kind = "prop", id = 0 }, { kind = "prop", id = 1 }, { kind = "prop", id = 2 }, { kind = "prop", id = 6 }, { kind = "prop", id = 7 },
}

local BONES = { head = 31086, spine = 24818, pelvis = 11816, leftHand = 18905, rightHand = 57005 }
-- Camera per slot: the bone it looks at, metres above it, distance, field of view and angle around the ped (0 = front,
-- 90 = the ped's left side, 180 = back). The same for every drawable, so images of one slot line up.
local CAMERAS = {
    component = {
        [1] = { bone = "head", up = 0.02, distance = 0.8, fov = 32.0, angle = 0.0 },
        [3] = { bone = "spine", up = -0.15, distance = 1.9, fov = 38.0, angle = 0.0 },
        [4] = { bone = "pelvis", up = -0.38, distance = 2.0, fov = 38.0, angle = 0.0 },
        [5] = { bone = "spine", up = -0.05, distance = 1.5, fov = 38.0, angle = 180.0 },
        [6] = { bone = "pelvis", up = -0.86, distance = 1.1, fov = 34.0, angle = 20.0 },
        [7] = { bone = "spine", up = 0.18, distance = 0.95, fov = 34.0, angle = 0.0 },
        [8] = { bone = "spine", up = -0.05, distance = 1.35, fov = 38.0, angle = 0.0 },
        [9] = { bone = "spine", up = -0.05, distance = 1.4, fov = 38.0, angle = 0.0 },
        [10] = { bone = "spine", up = -0.05, distance = 1.4, fov = 38.0, angle = 0.0 },
        [11] = { bone = "spine", up = -0.08, distance = 1.5, fov = 38.0, angle = 0.0 },
    },
    prop = {
        [0] = { bone = "head", up = 0.08, distance = 0.85, fov = 32.0, angle = 15.0 },
        [1] = { bone = "head", up = 0.03, distance = 0.55, fov = 30.0, angle = 0.0 },
        [2] = { bone = "head", up = 0.0, distance = 0.5, fov = 30.0, angle = 90.0 },
        [6] = { bone = "leftHand", up = 0.0, distance = 0.5, fov = 32.0, angle = 90.0 },
        [7] = { bone = "rightHand", up = 0.0, distance = 0.5, fov = 32.0, angle = -90.0 },
    },
}

local running = false
local pendingUploads = 0

RegisterNetEvent("illenium-appearance:client:thumbnailAck", function()
    pendingUploads = math.max(0, pendingUploads - 1)
end)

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
local frame = { target = nil, direction = nil, key = nil }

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

local function pointCamera(cam, ped, kind, id)
    local preset = CAMERAS[kind][id]
    local bone = GetPedBoneCoords(ped, BONES[preset.bone], 0.0, 0.0, 0.0)
    local target = vector3(bone.x, bone.y, bone.z + preset.up)
    local forward = GetEntityForwardVector(ped)
    local direction = normalize(rotateZ(vector3(forward.x, forward.y, 0.0), preset.angle))
    local position = target + direction * preset.distance
    SetCamCoord(cam, position.x, position.y, position.z)
    PointCamAtCoord(cam, target.x, target.y, target.z)
    SetCamFov(cam, preset.fov)
    frame.target, frame.direction = target, direction
end

local function dressBase(ped, gender)
    for id = 0, 11 do
        if id ~= 0 and id ~= 2 then
            SetPedComponentVariation(ped, id, BASE_OUTFIT[gender][id] or 0, 0, 0)
        end
    end
    SetPedComponentVariation(ped, 2, 0, 0, 0)
    for _, id in ipairs({ 0, 1, 2, 6, 7 }) do
        ClearPedProp(ped, id)
    end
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
    else
        SetPedPreloadPropData(ped, id, drawable, texture)
        while not HasPedPreloadPropDataFinished(ped) and GetGameTimer() < deadline do
            Wait(0)
        end
        SetPedPropIndex(ped, id, drawable, texture, true)
        ReleasePedPreloadPropData(ped)
    end
    Wait(SETTLE_MS)
end

local function takeScreenshot()
    local p = promise.new()
    exports["screenshot-basic"]:requestScreenshot({ encoding = "png" }, function(data)
        p:resolve(data)
    end)
    return Citizen.Await(p)
end

-- Every shot of the scope: { gender, kind, id, drawable, texture }, built per gender once its ped exists
local function plannedSlots(scope)
    local kind, id = scope:match("^(%a+):(%d+)$")
    if kind then
        return { { kind = kind, id = tonumber(id) } }
    end
    return SLOTS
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
    ClearWeatherTypePersist()
    FreezeEntityPosition(state.playerPed, false)
    SetEntityCoordsNoOffset(state.playerPed, state.coords.x, state.coords.y, state.coords.z, false, false, false)
    SetEntityHeading(state.playerPed, state.heading)
    SetEntityVisible(state.playerPed, true, false)
    SetEntityInvincible(state.playerPed, false)
end

local function capture(plan)
    local cancelled = false
    local shots, failed = 0, 0
    frame.key = plan.keyColor
    local manifest = plan.scope == "missing" and Thumbnails.Decode(LoadResourceFile(GetCurrentResourceName(), Thumbnails.MANIFEST_FILE)) or nil

    local playerPed = cache.ped
    studio = { playerPed = playerPed, coords = GetEntityCoords(playerPed), heading = GetEntityHeading(playerPed) }
    SetEntityVisible(playerPed, false, false)
    SetEntityInvincible(playerPed, true)
    SetEntityCoordsNoOffset(playerPed, STUDIO.x, STUDIO.y, STUDIO.z - 20.0, false, false, false)
    FreezeEntityPosition(playerPed, true)
    NetworkOverrideClockTime(12, 0, 0)
    SetWeatherTypeNowPersist("EXTRASUNNY")

    local cam = CreateCamWithParams("DEFAULT_SCRIPTED_CAMERA", STUDIO.x, STUDIO.y, STUDIO.z, 0.0, 0.0, 0.0, 35.0, false, 0)
    studio.cam = cam
    SetCamActive(cam, true)
    RenderScriptCams(true, false, 0, true, true)

    CreateThread(function()
        while running do
            HideHudAndRadarThisFrame()
            drawBackdrop()
            if IsControlJustPressed(0, CANCEL_CONTROL) then
                cancelled = true
            end
            Wait(0)
        end
    end)

    for _, gender in ipairs(plannedGenders(plan.scope)) do
        if cancelled then break end
        local model = joaat(MODELS[gender])
        lib.requestModel(model, 10000)
        local ped = CreatePed(4, model, STUDIO.x, STUDIO.y, STUDIO.z, STUDIO_HEADING, false, false)
        studio.ped = ped
        SetModelAsNoLongerNeeded(model)
        FreezeEntityPosition(ped, true)
        SetEntityInvincible(ped, true)
        SetBlockingOfNonTemporaryEvents(ped, true)
        SetPedHeadBlendData(ped, 0, 0, 0, 0, 0, 0, 0.0, 0.0, 0.0, false)
        TaskStandStill(ped, -1)
        local index = manifest and Thumbnails.Index(manifest, gender)

        for _, slot in ipairs(plannedSlots(plan.scope)) do
            if cancelled then break end
            local kind, id, isProp = slot.kind, slot.id, slot.kind == "prop"
            local count = isProp and GetNumberOfPedPropDrawableVariations(ped, id) or GetNumberOfPedDrawableVariations(ped, id)
            for drawable = 0, count - 1 do
                if cancelled then break end
                local textureCount = plan.perTexture and (isProp and GetNumberOfPedPropTextureVariations(ped, id, drawable) or GetNumberOfPedTextureVariations(ped, id, drawable)) or 1
                for texture = 0, math.max(textureCount, 1) - 1 do
                    if cancelled then break end
                    if not isCaptured(index, kind, id, drawable, texture) then
                        dressBase(ped, gender)
                        waitForStreaming(ped, kind, id, drawable, texture)
                        if kind == "component" and id == 11 then
                            local arms = client.getForcedArms(ped, drawable, texture)
                            if arms then
                                SetPedComponentVariation(ped, 3, arms.drawable, arms.texture, 0)
                            end
                        end
                        pointCamera(cam, ped, kind, id)
                        lib.showTextUI(string.format(_L("thumbnails.progress"), gender, kind, id, drawable, count - 1, shots))
                        Wait(0)
                        while pendingUploads >= MAX_PENDING_UPLOADS and not cancelled do
                            Wait(50)
                        end
                        local image = takeScreenshot()
                        if type(image) == "string" and image ~= "" then
                            local collection, localIndex = client.getCollectionData(ped, id, drawable, isProp)
                            pendingUploads = pendingUploads + 1
                            TriggerLatentServerEvent("illenium-appearance:server:thumbnailShot", UPLOAD_BYTES_PER_SECOND, {
                                token = plan.token,
                                gender = gender,
                                kind = kind,
                                id = id,
                                drawable = drawable,
                                texture = texture,
                                collection = collection ~= "" and collection or nil,
                                localIndex = collection ~= "" and localIndex or nil,
                                image = image
                            })
                            shots = shots + 1
                        else
                            failed = failed + 1
                        end
                    end
                end
            end
            if kind == "prop" then
                ClearPedProp(ped, id)
            end
        end
        DeleteEntity(ped)
        studio.ped = nil
    end

    -- Let the last uploads arrive before the server closes the session
    local deadline = GetGameTimer() + 30000
    while pendingUploads > 0 and GetGameTimer() < deadline do
        Wait(100)
    end

    restore()
    TriggerServerEvent("illenium-appearance:server:thumbnailStudioEnd", plan.token)
    lib.notify({
        title = _L("thumbnails.title"),
        description = string.format(_L(cancelled and "thumbnails.cancelled" or "thumbnails.done"), shots, failed),
        type = cancelled and "inform" or "success",
        position = Config.NotifyOptions.position
    })
end

RegisterNetEvent("illenium-appearance:client:thumbnailStudio", function(plan)
    if running or type(plan) ~= "table" or type(plan.token) ~= "string" or client.isPlayerCustomizing() then
        if type(plan) == "table" then
            TriggerServerEvent("illenium-appearance:server:thumbnailStudioEnd", plan.token)
        end
        return
    end
    running = true
    pendingUploads = 0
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
