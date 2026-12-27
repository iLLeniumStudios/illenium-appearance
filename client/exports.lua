-- Client integration API: exports and local events for other resources (documented in README.md, "Integration API")
local client = client

local APPLIED_EVENT = "illenium-appearance:client:appearanceApplied"
local STARTED_EVENT = "illenium-appearance:client:customizationStarted"
local ENDED_EVENT = "illenium-appearance:client:customizationEnded"

-- Pieces the server forces on this character (server export setRequiredAppearance); nil when none
local requiredAppearance
-- Config of the open editor, from customizationStarted
local editorConfig
-- A required appearance changed while a mandatory editor (character creation) stayed open: put it on when it ends
local requiredChangedInEditor = false

local function putRequiredAppearance()
    if not requiredAppearance then
        return false
    end
    local model = requiredAppearance.model
    if model and GetEntityModel(cache.ped) ~= joaat(model) then
        client.setPlayerModel(model)
    end
    client.setPedAppearance(cache.ped, requiredAppearance)
    return true
end

-- Tells other resources what the player ped wears now. appearance defaults to the ped's current appearance
-- (outfits only change some pieces).
function client.appearanceApplied(source, appearance)
    -- What the top lets show of the undershirt (Config.Layering); the appearance keeps the worn undershirt
    client.applyLayering(cache.ped)
    TriggerEvent(APPLIED_EVENT, appearance or client.getPedAppearance(cache.ped), source)
end

-- Puts an appearance on the player ped, the required pieces on top, and fires appearanceApplied
function client.applyPlayerAppearance(appearance, source)
    if source == "load" then
        -- A character was loaded: its required pieces (if any) come from the server, never from another character
        requiredAppearance = lib.callback.await("illenium-appearance:server:getRequiredAppearance", false)
    end
    client.setPlayerAppearance(appearance)
    if putRequiredAppearance() then
        appearance = nil
    end
    client.appearanceApplied(source, appearance)
end

-- Puts the required pieces back after something else changed the player ped (skinchanger compatibility); fires
-- appearanceApplied when it did
function client.reapplyRequiredAppearance(source)
    if putRequiredAppearance() then
        client.appearanceApplied(source)
    end
end

function client.isAppearanceRequired()
    return requiredAppearance ~= nil
end

-- True (and tells the player) while a required appearance blocks the player's own changes: shops, outfits
function client.isAppearanceLocked()
    if not requiredAppearance then
        return false
    end
    Interface.notify({
        title = _L("requiredAppearance.title"),
        description = _L("requiredAppearance.description"),
        type = "error",
        position = Config.NotifyOptions.position
    })
    return true
end

-- The server changes the look while the editor is open: close it without saving first (refunding the visit's
-- tattoos, as the exit button does). A mandatory editor (character creation) stays open, except with `always`;
-- false = leave the ped alone.
local function closeEditor(always)
    if not client.isPlayerCustomizing() then
        return true
    end
    if not always and editorConfig and editorConfig.enableExit == false then
        return false
    end
    client.exitPlayerCustomization()
    if Config.ChargePerTattoo then
        TriggerServerEvent("illenium-appearance:server:cancelTattoos")
    end
    return true
end

-- Death and cuffs close the editor: the page holds the keyboard, and the player could neither call for help nor be moved.
-- Not one that was opened for a player already in that state (staff's ped menu), nor character creation.
local RESTRAINED_CHECK_MS = 500
local restrainedBefore = false

local function isRestrained()
    return IsEntityDead(cache.ped) or Framework.CheckPlayerMeta()
end

---Called when an editor is asked for: opening waits for screen fades and the server
function client.rememberRestraints()
    restrainedBefore = isRestrained()
end

local editorVisit -- a table per open editor, nil while none is

local function watchRestraints()
    local visit = {}
    editorVisit = visit
    if restrainedBefore or (editorConfig and editorConfig.enableExit == false) then
        return
    end
    CreateThread(function()
        while true do
            Wait(RESTRAINED_CHECK_MS)
            if editorVisit ~= visit then
                return
            end
            if isRestrained() then
                -- Closing puts back the health noted at the start: not for somebody who went down since
                BackupPlayerStats()
                closeEditor()
                return
            end
        end
    end)
end

-- Server export setPlayerAppearance: the appearance is already saved
RegisterNetEvent("illenium-appearance:client:setPlayerAppearance", function(appearance)
    if type(appearance) ~= "table" or not closeEditor() then
        return
    end
    BackupPlayerStats()
    client.applyPlayerAppearance(appearance, "server")
    RestorePlayerStats()
    Framework.CachePed()
end)

-- Server export setRequiredAppearance: nil puts the saved appearance back
RegisterNetEvent("illenium-appearance:client:setRequiredAppearance", function(appearance)
    requiredAppearance = type(appearance) == "table" and appearance or nil
    if not closeEditor() then
        requiredChangedInEditor = true
        return
    end
    BackupPlayerStats()
    if requiredAppearance then
        putRequiredAppearance()
        client.appearanceApplied("required")
    else
        local saved = lib.callback.await("illenium-appearance:server:getAppearance", false)
        if saved then
            client.applyPlayerAppearance(saved, "requiredCleared")
        end
    end
    RestorePlayerStats()
    Framework.CachePed()
end)

-- Required pieces belong to one character: forget them when the character is unloaded
local function forgetRequiredAppearance()
    requiredAppearance = nil
    requiredChangedInEditor = false
    -- Whatever the page would save now belongs to nobody, or to the next character
    client.cancelOpening()
    if client.isPlayerCustomizing() then
        closeEditor(true)
        client.setPedTattoos(cache.ped, {})
    end
end

if Framework.QBLike() then
    RegisterNetEvent("QBCore:Client:OnPlayerUnload", forgetRequiredAppearance)
    RegisterNetEvent("qb-multicharacter:client:chooseChar", forgetRequiredAppearance)
elseif Framework.ESX() then
    RegisterNetEvent("esx:onPlayerLogout", forgetRequiredAppearance)
elseif Framework.Ox() then
    AddEventHandler("ox:playerLogout", forgetRequiredAppearance)
end

-- qs-inventory turns worn clothes into items; it asks clothing menus to pause that while open
-- (https://www.quasar-store.com/docs/inventory/integrations)
local function setQsInventoryInClothing(inClothing)
    if GetResourceState("qs-inventory") == "started" then
        exports["qs-inventory"]:setInClothing(inClothing)
    end
end

AddEventHandler(STARTED_EVENT, function(config)
    editorConfig = config
    watchRestraints()
    setQsInventoryInClothing(true)
end)

AddEventHandler(ENDED_EVENT, function()
    editorConfig, editorVisit = nil, nil
    setQsInventoryInClothing(false)
    if requiredChangedInEditor then
        requiredChangedInEditor = false
        -- Cleared meanwhile: the look the editor ended with stays
        if requiredAppearance then
            BackupPlayerStats()
            putRequiredAppearance()
            client.appearanceApplied("required")
            RestorePlayerStats()
            Framework.CachePed()
        end
    end
end)

exports("isPlayerCustomizing", function()
    return client.isPlayerCustomizing()
end)

-- Worn and rendered undershirt (Config.Layering) for inventories' paper dolls: { worn = { drawable, texture }, visual,
-- hidden = the worn undershirt is not what shows (under a closed top, swapped or refused), refused }
exports("getLayering", function()
    return client.getLayering()
end)

exports("getPedTattoos", function()
    return client.getPedTattoos()
end)

exports("setPlayerAppearance", function(appearance)
    if type(appearance) == "table" then
        client.applyPlayerAppearance(appearance, "export")
    end
end)

-- client/outfits.lua (job and gang outfits)
exports("getGroupOutfits", function(...)
    return GetGroupOutfits(...)
end)

exports("openGroupOutfits", function(...)
    return OpenGroupOutfits(...)
end)
