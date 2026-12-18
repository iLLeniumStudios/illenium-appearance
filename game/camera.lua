-- Editor camera extras: key light on the ped and poses (NUI contract features cameraLight, cameraPoses).
-- The editor session (game/customization.lua) starts them with the menu and stops them when it closes.
local client = client

-- Animations verified in the game's animation dictionaries; `idle` uses the character creator's loop for the ped's gender
local POSES = {
    idle = {
        male = { dict = "mp_character_creation@customise@male_a", anim = "loop" },
        female = { dict = "mp_character_creation@customise@female_a", anim = "loop" },
    },
    armsOut = { dict = "mp_sleep", anim = "bind_pose_180" },
    handsUp = { dict = "missminuteman_1ig_2", anim = "handsup_base" },
}
local ANIM_LOAD_TIMEOUT_MS = 3000
local ANIM_FLAG_LOOP = 1

-- Warm, soft key light from just above the camera towards the chest
local LIGHT_COLOR = { 255, 241, 224 }
local LIGHT_HEIGHT = 0.6
local LIGHT_TARGET_HEIGHT = 0.3
local LIGHT_BRIGHTNESS = 3.0
local LIGHT_HARDNESS = 0.0
local LIGHT_RADIUS = 35.0
local LIGHT_FALLOFF = 20.0

-- Bumped on every start/stop so light loops and pending pose loads of an earlier session stop
local session = 0
local active = false
local lightOn = false
local pose = "none"

local function getPoseAnimation(name, ped)
    local entry = POSES[name]
    if not entry or entry.dict then return entry end
    return entry[client.getPedDecorationType(ped)]
end

local function loadAnimDict(dict)
    RequestAnimDict(dict)
    local deadline = GetGameTimer() + ANIM_LOAD_TIMEOUT_MS
    while not HasAnimDictLoaded(dict) do
        if GetGameTimer() > deadline then return false end
        Wait(0)
    end
    return true
end

local function applyPose()
    local ped = cache.ped
    local animation = getPoseAnimation(pose, ped)
    if not animation then
        ClearPedTasks(ped)
        TaskStandStill(ped, -1)
        return
    end

    local requestSession, requestedPose = session, pose
    if not loadAnimDict(animation.dict) then
        print(("^3[illenium-appearance] Pose animation %s could not be loaded.^0"):format(animation.dict))
        return
    end
    -- Another pose was picked or the menu closed while the dictionary loaded
    if requestSession ~= session or requestedPose ~= pose or ped ~= cache.ped then
        RemoveAnimDict(animation.dict)
        return
    end

    TaskPlayAnim(ped, animation.dict, animation.anim, 4.0, 4.0, -1, ANIM_FLAG_LOOP, 0.0, false, false, false)
    RemoveAnimDict(animation.dict)
end

-- Bumped by every light start: an off-then-on toggle within one frame must not leave the old loop drawing too
local lightRun = 0

local function startLight()
    lightRun = lightRun + 1
    local run = lightRun
    CreateThread(function()
        while lightOn and run == lightRun do
            local camCoords = GetFinalRenderedCamCoord()
            local target = GetEntityCoords(cache.ped)
            local x, y, z = camCoords.x, camCoords.y, camCoords.z + LIGHT_HEIGHT
            local dx, dy, dz = target.x - x, target.y - y, target.z + LIGHT_TARGET_HEIGHT - z
            local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
            if distance > 0.01 then
                DrawSpotLight(x, y, z, dx / distance, dy / distance, dz / distance,
                    LIGHT_COLOR[1], LIGHT_COLOR[2], LIGHT_COLOR[3],
                    distance + 2.0, LIGHT_BRIGHTNESS, LIGHT_HARDNESS, LIGHT_RADIUS, LIGHT_FALLOFF)
            end
            Wait(0)
        end
    end)
end

local function setLight(enabled)
    if enabled == lightOn then return end
    lightOn = enabled
    if enabled then startLight() end
end

-- Starts the extras of a new editor session; returns the `camera` state of the appearance_display payload
function client.startCameraExtras()
    session = session + 1
    active = true
    lightOn = false
    pose = "none"
    setLight(Config.CameraLight == true)
    return { light = lightOn, pose = pose }
end

-- Ends the light and forgets the pose; the caller clears the ped's tasks
function client.stopCameraExtras()
    session = session + 1
    active = false
    lightOn = false
    lightRun = lightRun + 1
    pose = "none"
end

-- Re-applies the pose to a new ped (model change)
function client.reapplyCameraPose()
    if active and pose ~= "none" then
        applyPose()
    end
end

RegisterNUICallback("appearance_set_light", function(data, cb)
    cb(1)
    if active and client.isUIFeatureActive("cameraLight") and type(data) == "table" then
        setLight(data.enabled == true)
    end
end)

RegisterNUICallback("appearance_set_pose", function(data, cb)
    cb(1)
    if not active or not client.isUIFeatureActive("cameraPoses") or type(data) ~= "table" then return end
    local requested = data.pose
    if requested ~= "none" and not POSES[requested] then return end
    if requested == pose then return end
    pose = requested
    applyPose()
end)
