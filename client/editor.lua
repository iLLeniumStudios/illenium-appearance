-- Editor extras (NUI contract: illenium-appearance-source/docs/nui-contract.md "Outfits in the editor"):
-- outfits inside the customization menu (feature outfitsInEditor), starter outfits during character creation
-- (starterOutfits, curated with server/starteroutfits.lua) and the random outfit button (randomOutfit; ported from
-- Heritage-RP/hrp-illenium-appearance 621be2f by DrHurel, MIT). Every callback answers only while its feature is active.
local client = client

local MAX_OUTFIT_NAME_LENGTH = 50

-- Outfits listed to the UI in this editor visit: [id] = { outfit, feature }. An id is only honoured in the visit (menu
-- config table) that issued it, and only outfits Lua listed itself can be applied.
local offered, offeredFor = {}, nil

local function offerOutfit(id, outfit, feature)
    local config = client.getConfig()
    if offeredFor ~= config then
        offered, offeredFor = {}, config
    end
    offered[id] = { outfit = outfit, feature = feature }
end

local function getOfferedOutfit(id)
    local config = client.getConfig()
    if not config or offeredFor ~= config or type(id) ~= "string" then
        return
    end
    return offered[id]
end
-- client/nuiapi.lua: outfit management by the ids of appearance_get_outfits ({ outfit, feature }; player outfits carry
-- their database id, work outfits their GetPlayerJobOutfits entry as `work`)
client.getOfferedOutfit, client.offerOutfit = getOfferedOutfit, offerOutfit

-- Clothing slots the current menu edits (the tracker keeps "scarf and chains" locked)
local function isComponentEditable(config, componentId)
    local slot = client.componentSlots[componentId]
    return config.components and slot ~= nil and config.componentConfig ~= nil and config.componentConfig[slot] == true
        and not (componentId == 7 and config.hasTracker)
end

local function isPropEditable(config, propId)
    local slot = client.propSlots[propId]
    return config.props and slot ~= nil and config.propConfig ~= nil and config.propConfig[slot] == true
end

local function getAppearanceUpdate()
    return {
        appearanceSettings = client.getAppearanceSettings(),
        appearanceData = client.getPedAppearance(cache.ped)
    }
end

-- Outfits

-- Config.Outfits entries (client/outfits.lua LoadJobOutfit format) as components and props
local JOB_OUTFIT_COMPONENTS = { mask = 1, arms = 3, pants = 4, bag = 5, shoes = 6, accessory = 7, ["t-shirt"] = 8, vest = 9, decals = 10, torso2 = 11 }
local JOB_OUTFIT_PROPS = { hat = 0, glass = 1, ear = 2, watch = 6, bracelet = 7 }

local function fromJobOutfitData(data)
    if type(data) == "string" then
        data = json.decode(data)
    end
    if type(data) ~= "table" then
        return
    end
    local components, props = {}, {}
    for key, componentId in pairs(JOB_OUTFIT_COMPONENTS) do
        local entry = data[key]
        if type(entry) == "table" and type(entry.item) == "number" then
            components[#components + 1] = { component_id = componentId, drawable = entry.item, texture = tonumber(entry.texture) or 0 }
        end
    end
    for key, propId in pairs(JOB_OUTFIT_PROPS) do
        local entry = data[key]
        if type(entry) == "table" and type(entry.item) == "number" then
            -- Like LoadJobOutfit: drawable 0 or -1 takes the prop off
            local removed = entry.item == -1 or entry.item == 0
            props[#props + 1] = { prop_id = propId, drawable = removed and -1 or entry.item, texture = removed and 0 or (tonumber(entry.texture) or 0) }
        end
    end
    return components, props
end
client.fromJobOutfitData = fromJobOutfitData

-- Work outfits of the player's job (isJob) or gang for the current ped
local function addWorkOutfits(list, isJob, model)
    local group = isJob and client.job or client.gang
    -- ESX has no gangs: client.gang is the job
    if type(group) ~= "table" or type(group.name) ~= "string" or group.name == "" or (not isJob and group == client.job) then
        return
    end
    local source = isJob and "job" or "gang"
    local outfits = GetPlayerJobOutfits(isJob)
    for i = 1, #outfits do
        local outfit = outfits[i]
        local components, props = outfit.components, outfit.props
        if outfit.outfitData then
            components, props = fromJobOutfitData(outfit.outfitData)
        end
        -- Boss-managed outfits carry their model; Config.Outfits only exist per gender, for the freemode peds
        local fits = outfit.model == model or (outfit.model == nil and client.isPedFreemodeModel(cache.ped))
        if type(components) == "table" and fits then
            local id = ("%s:%d"):format(source, i)
            offerOutfit(id, { components = components, props = type(props) == "table" and props or {}, work = outfit }, "outfitsInEditor")
            list[#list + 1] = { id = id, name = tostring(outfit.name), source = source }
        end
    end
end

-- EditorOutfitList: what the store sells (client/staffmode.lua), the player's outfits (all models, from the server) for the current ped, then the work outfits (not in
-- an outfit room: uniforms belong to the locker room)
local function getOutfitList(playerOutfits)
    local model = client.getPedModel(cache.ped)
    local list = client.getStoreOutfits()
    for i = 1, #playerOutfits do
        local outfit = playerOutfits[i]
        if outfit.model == model then
            local id = ("player:%d"):format(outfit.id)
            offerOutfit(id, outfit, "outfitsInEditor")
            list[#list + 1] = { id = id, name = outfit.name, source = "player" }
        end
    end
    if client.getConfig().menu ~= "outfits" then
        addWorkOutfits(list, true, model)
        addWorkOutfits(list, false, model)
    end
    return { outfits = list, saved = #playerOutfits, max = Config.MaxOutfits }
end

local function isOutfitsPanelOpen(config)
    return config ~= nil and config.components and client.isUIFeatureActive("outfitsInEditor")
end

-- Only the clothing sections this menu edits; hair and makeup stored with the outfit only where the menu edits them
local function applyOutfit(ped, outfit, config)
    for _, component in pairs(outfit.components or {}) do
        if type(component) == "table" and isComponentEditable(config, component.component_id) then
            client.setPedComponent(ped, component)
        end
    end
    for _, prop in pairs(outfit.props or {}) do
        if type(prop) == "table" and isPropEditable(config, prop.prop_id) then
            client.setPedProp(ped, prop)
        end
    end
    if config.headOverlays and Config.OutfitsIncludeHairAndMakeup and client.isPedFreemodeModel(ped) then
        if outfit.hair then
            client.setPedHair(ped, outfit.hair)
        end
        if outfit.headOverlays then
            local headOverlays = client.getPedAppearance(ped).headOverlays
            for name, overlay in pairs(outfit.headOverlays) do
                if headOverlays[name] then
                    headOverlays[name] = overlay
                end
            end
            client.setPedHeadOverlays(ped, headOverlays)
        end
    end
end
client.applyOutfit = applyOutfit

RegisterNUICallback("appearance_get_outfits", function(_, cb)
    if not isOutfitsPanelOpen(client.getConfig()) then
        cb({ outfits = {}, saved = 0, max = Config.MaxOutfits })
        return
    end
    cb(client.getLockerList() or getOutfitList(lib.callback.await("illenium-appearance:server:getOutfits", false) or {}))
end)

RegisterNUICallback("appearance_apply_outfit", function(data, cb)
    local config = client.getConfig()
    local entry = type(data) == "table" and getOfferedOutfit(data.id)
    if not entry or not client.isUIFeatureActive(entry.feature)
        or (entry.outfit.model ~= nil and entry.outfit.model ~= client.getPedModel(cache.ped)) then
        cb(false)
        return
    end
    -- The answer comes with every clothes toggle on: slots the outfit leaves alone get back what was taken off
    client.restoreRemovedClothes()
    applyOutfit(cache.ped, entry.outfit, config)
    cb(getAppearanceUpdate())
end)

-- Saves (name) or overwrites (id of a listed player outfit) with the clothes the ped wears now; the server applies the
-- outfit menu's checks (name, Config.MaxOutfits, hair and makeup from the stored appearance)
RegisterNUICallback("appearance_save_outfit", function(data, cb)
    local function respond(success, err, playerOutfits)
        local response = getOutfitList(playerOutfits or lib.callback.await("illenium-appearance:server:getOutfits", false) or {})
        response.success = success
        response.error = not success and (err or "failed") or nil
        cb(response)
    end

    if not isOutfitsPanelOpen(client.getConfig()) or type(data) ~= "table" then
        cb({ success = false, error = "invalid", outfits = {}, saved = 0, max = Config.MaxOutfits })
        return
    end

    local target
    if data.id ~= nil then
        local entry = getOfferedOutfit(data.id)
        local outfitID = entry and type(data.id) == "string" and data.id:match("^player:(%d+)$")
        if not outfitID then
            respond(false, "invalid")
            return
        end
        target = { id = tonumber(outfitID) }
    else
        local name = type(data.name) == "string" and data.name:match("^%s*(.-)%s*$")
        local length = name and utf8.len(name)
        if not length or length < 1 or length > MAX_OUTFIT_NAME_LENGTH then
            respond(false, "invalid")
            return
        end
        target = { name = name }
    end

    local ped = cache.ped
    local success, err, playerOutfits = lib.callback.await("illenium-appearance:server:saveEditorOutfit", false, target,
        client.getPedModel(ped), client.getPedComponents(ped), client.getPedProps(ped))
    respond(success == true, err, playerOutfits)
end)

-- Starter outfits

RegisterNUICallback("appearance_get_starter_outfits", function(_, cb)
    local config = client.getConfig()
    if not config or not config.starterOutfits or not client.isUIFeatureActive("starterOutfits") then
        cb({ outfits = {} })
        return
    end
    local outfits = lib.callback.await("illenium-appearance:server:getStarterOutfits", false, client.getPedModel(cache.ped)) or {}
    local list = {}
    for i = 1, #outfits do
        local id = ("starter:%d"):format(outfits[i].id)
        offerOutfit(id, outfits[i], "starterOutfits")
        list[i] = { id = id, name = outfits[i].name, source = "starter" }
    end
    cb({ outfits = list })
end)

local function addStarterOutfit()
    local response = Interface.inputDialog(_L("starterOutfits.add.title"), {
        { type = "input", label = _L("starterOutfits.add.name"), required = true, min = 1, max = MAX_OUTFIT_NAME_LENGTH }
    })
    if not response or not response[1] then
        return
    end
    local ped = cache.ped
    TriggerServerEvent("illenium-appearance:server:addStarterOutfit", response[1], client.getPedModel(ped), client.getPedComponents(ped), client.getPedProps(ped))
end

local function deleteStarterOutfit(outfit)
    local result = Interface.alertDialog({
        header = _L("starterOutfits.delete.title"),
        content = string.format(_L("starterOutfits.delete.description"), outfit.name),
        centered = true,
        cancel = true
    })
    if result == "confirm" then
        TriggerServerEvent("illenium-appearance:server:deleteStarterOutfit", outfit.id)
    end
end

-- /<Config.StarterOutfits.command> (admins): add the current look, or pick an outfit to delete
RegisterNetEvent("illenium-appearance:client:starterOutfitsMenu", function(outfits)
    local options = {
        {
            title = _L("starterOutfits.add.title"),
            description = _L("starterOutfits.add.description"),
            icon = "plus",
            action = true,
            onSelect = addStarterOutfit
        }
    }
    for i = 1, #outfits do
        local outfit = outfits[i]
        options[#options + 1] = {
            title = outfit.name,
            description = outfit.model,
            icon = "trash",
            onSelect = function()
                deleteStarterOutfit(outfit)
            end
        }
    end
    Interface.registerContext({ id = "illenium_appearance_starter_outfits", title = _L("starterOutfits.title"), options = options })
    Interface.showContext("illenium_appearance_starter_outfits")
end)

-- Random outfit

-- A random value in [min, max] outside `blacklist` for which isUsable(value) holds; nil when there is none
local function pickAllowed(min, max, blacklist, isUsable)
    local blocked = {}
    for i = 1, #blacklist do
        blocked[blacklist[i]] = true
    end
    local allowed = {}
    for value = min, max do
        if not blocked[value] then
            allowed[#allowed + 1] = value
        end
    end
    while #allowed > 0 do
        local index = math.random(#allowed)
        local value = allowed[index]
        if not isUsable or isUsable(value) then
            return value
        end
        allowed[index] = allowed[#allowed]
        allowed[#allowed] = nil
    end
end

-- Drawable first: the texture range and blacklist (Config.Blacklist / Config.Whitelist, store lists) depend on it
local function randomizeComponent(ped, componentId)
    local settings = client.getComponentSettings(ped, componentId)
    local drawable = pickAllowed(settings.drawable.min, settings.drawable.max, settings.blacklist.drawables, function(value)
        return GetNumberOfPedTextureVariations(ped, componentId, value) > 0
    end)
    if not drawable then
        return
    end
    local previous = { component_id = componentId, drawable = GetPedDrawableVariation(ped, componentId), texture = GetPedTextureVariation(ped, componentId) }
    client.setPedComponent(ped, { component_id = componentId, drawable = drawable, texture = 0 })
    settings = client.getComponentSettings(ped, componentId)
    local texture = pickAllowed(settings.texture.min, settings.texture.max, settings.blacklist.textures, function(value)
        return IsPedComponentVariationValid(ped, componentId, drawable, value)
    end)
    client.setPedComponent(ped, texture and { component_id = componentId, drawable = drawable, texture = texture } or previous)
end

local function randomizeProp(ped, propId, chance)
    local drawable
    if math.random() < chance then
        local settings = client.getPropSettings(ped, propId)
        drawable = pickAllowed(0, settings.drawable.max, settings.blacklist.drawables, function(value)
            return GetNumberOfPedPropTextureVariations(ped, propId, value) > 0
        end)
    end
    if not drawable then
        client.setPedProp(ped, { prop_id = propId, drawable = -1, texture = 0 })
        return
    end
    client.setPedProp(ped, { prop_id = propId, drawable = drawable, texture = 0 })
    local settings = client.getPropSettings(ped, propId)
    local texture = pickAllowed(0, settings.texture.max, settings.blacklist.textures)
    client.setPedProp(ped, { prop_id = propId, drawable = drawable, texture = texture or 0 })
end

RegisterNUICallback("appearance_random_outfit", function(_, cb)
    local config = client.getConfig()
    if not config or not client.isUIFeatureActive("randomOutfit") then
        cb(getAppearanceUpdate())
        return
    end
    -- The answer comes with every clothes toggle on: slots left alone get back what was taken off
    client.restoreRemovedClothes()
    local ped = cache.ped
    local options = Config.RandomOutfit
    local topChanged = false
    for _, componentId in ipairs(options.components) do
        -- The arms (3) belong to the top: Config.AutoArms picks them below
        if componentId ~= 3 and isComponentEditable(config, componentId) then
            randomizeComponent(ped, componentId)
            topChanged = topChanged or componentId == 11
        end
    end
    for _, propId in ipairs(options.props) do
        if isPropEditable(config, propId) then
            randomizeProp(ped, propId, options.propChance)
        end
    end
    if topChanged then
        client.applyAutoArms(ped)
    end
    client.applyLayering(ped)
    cb(getAppearanceUpdate())
end)
