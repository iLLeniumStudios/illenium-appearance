-- UI variant selection and feature negotiation (NUI contract: illenium-appearance-source/docs/nui-contract.md)
-- web/dist/index.html is a loader: it asks appearance_get_ui which variant to open, then navigates to web/dist/<variant>/

local DEFAULT_VARIANT = "default"
local READY_TIMEOUT_SECONDS = 10

-- Server-side switches for the optional UI features; a feature is only used when the running variant reports it too
local SERVER_FEATURES = {
    orbitCamera = function() return Config.EnableOrbitCamera end,
    randomize = function() return Config.EnableRandomize end,
    clothingGroups = function() return Config.ClothingGroups ~= nil and #Config.ClothingGroups > 0 end,
    autoArms = function() return Config.AutoArms end,
    pedsInClothingShops = function() return Config.EnablePedsInClothingShops end,
    clothingItems = function() return Config.ClothingItems ~= nil and Config.ClothingItems.enabled end,
    cameraLight = function() return Config.CameraLight end,
    cameraPoses = function() return Config.CameraPoses end,
    cameraTurnPed = function() return Config.EnableOrbitCamera and Config.CameraTurnPed end,
    thumbnails = function() return Config.Thumbnails ~= nil and Config.Thumbnails.enabled end,
    outfitsInEditor = function() return Config.OutfitsInEditor end,
    starterOutfits = function() return Config.StarterOutfits ~= nil and Config.StarterOutfits.enabled end,
    randomOutfit = function() return Config.RandomOutfit ~= nil and Config.RandomOutfit.enabled end,
    faceImportExport = function() return Config.FaceImportExport end,
}

local variant
local uiReady -- what the running variant reported through appearance_ui_ready
local readyWaitTimedOut = false

local function variantExists(name)
    return type(name) == "string" and name:match("^[%w_%-]+$") ~= nil
        and LoadResourceFile(GetCurrentResourceName(), ("web/dist/%s/index.html"):format(name)) ~= nil
end

-- Config.UI, overridden by the replicated convar `setr illenium-appearance:ui <variant>`
local function resolveVariant()
    local requested = GetConvar("illenium-appearance:ui", "")
    if requested == "" then
        requested = Config.UI or DEFAULT_VARIANT
    end

    if variantExists(requested) then
        return requested
    end

    print(("^3[illenium-appearance] UI variant '%s' not found (web/dist/%s/index.html); using '%s'.^0"):format(tostring(requested), tostring(requested), DEFAULT_VARIANT))
    return DEFAULT_VARIANT
end

function client.getUIVariant()
    variant = variant or resolveVariant()
    return variant
end

-- Whether Lua may rely on an optional UI feature: enabled by the server config and reported by the running variant
function client.isUIFeatureActive(name)
    local enabled = SERVER_FEATURES[name]
    if not enabled or not enabled() or not uiReady then
        return false
    end
    return uiReady.features[name] == true
end

-- `features` of the appearance_display payload: every known feature mapped to whether the UI should offer it
function client.getUIFeatures()
    local features = {}
    for name in pairs(SERVER_FEATURES) do
        features[name] = client.isUIFeatureActive(name)
    end
    return features
end

-- The loader navigates to the variant shortly after resource start; a menu opened before it reports ready would lose its
-- appearance_display message. Waits once per page load at most READY_TIMEOUT_SECONDS (variants that never report ready).
function client.waitForUIReady()
    if uiReady or readyWaitTimedOut then return end

    local deadline = GetGameTimer() + READY_TIMEOUT_SECONDS * 1000
    while not uiReady do
        if GetGameTimer() > deadline then
            readyWaitTimedOut = true
            print(("^3[illenium-appearance] UI variant '%s' did not report appearance_ui_ready within %d s; optional UI features stay off.^0"):format(client.getUIVariant(), READY_TIMEOUT_SECONDS))
            return
        end
        Wait(50)
    end
end

RegisterNUICallback("appearance_get_ui", function(_, cb)
    -- The loader only runs on a (re)load of the NUI page: the previous variant's report no longer applies
    uiReady = nil
    readyWaitTimedOut = false
    cb({ variant = client.getUIVariant() })
end)

RegisterNUICallback("appearance_ui_ready", function(data, cb)
    cb(1)
    local features = {}
    if type(data) == "table" and type(data.features) == "table" then
        for _, name in ipairs(data.features) do
            if type(name) == "string" then
                features[name] = true
            end
        end
    end

    local reportedVariant = type(data) == "table" and tostring(data.variant) or "?"
    if reportedVariant ~= client.getUIVariant() then
        print(("^3[illenium-appearance] Loaded UI reports variant '%s', configured '%s'.^0"):format(reportedVariant, client.getUIVariant()))
    end

    uiReady = {
        variant = reportedVariant,
        version = type(data) == "table" and tostring(data.version) or "?",
        features = features,
    }
end)
