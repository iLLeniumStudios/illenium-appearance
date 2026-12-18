if not Framework.ESX() then return end

local client = client
-- Same default as esx_skin: the first esx_skin:playerRegistered opens the creator for characters without a stored skin
local firstSpawn = true
local lastSkin

AddEventHandler("esx_skin:resetFirstSpawn", function()
    firstSpawn = true
end)

AddEventHandler("esx_skin:playerRegistered", function()
    while not Framework.PlayerData do
        Wait(100)
    end
    if not firstSpawn then
        return
    end
    firstSpawn = false
    -- The stored appearance was already applied by InitAppearance on esx:playerLoaded
    if not lib.callback.await("illenium-appearance:server:getAppearance", false) then
        InitializeCharacter(Framework.GetGender(true))
    end
end)

RegisterNetEvent("skinchanger:loadSkin2", function(ped, skin)
    if not skin.model then skin.model = "mp_m_freemode_01" end
    client.setPedAppearance(ped, skin)
    if ped == cache.ped then
        -- Required pieces (server export setRequiredAppearance) stay on top of the loaded skin
        client.reapplyRequiredAppearance("skinchanger")
    end
    Framework.CachePed()
end)

-- Like skinchanger, returns the current look of the player, not the stored one: the appearance plus skinchanger's flat
-- fields (sex, tshirt_1, helmet_1, hair_1, ...), which ESX scripts (esx_accessories, esx_society, ...) read
local function getSkin()
    return Framework.AddSkinchangerFields(client.getPedAppearance(cache.ped))
end

AddEventHandler("skinchanger:getSkin", function(cb)
    cb(getSkin())
    Framework.CachePed()
end)

local function LoadSkin(skin, cb)
    if type(skin) == "table" and skin.model then
        -- Puts the required pieces back on top and fires appearanceApplied
        client.applyPlayerAppearance(skin, "skinchanger")
    else -- add validation invisible when failed registration (maybe server restarted when apply skin)
        SetInitialClothes(Config.InitialPlayerClothes[Framework.GetGender(true)])
        client.reapplyRequiredAppearance("skinchanger")
    end
    -- es_extended restores the weapon loadout on it once the player is loaded
    TriggerEvent("skinchanger:modelLoaded")
    Framework.CachePed()
	if cb ~= nil then
		cb()
	end
end

RegisterNetEvent("skinchanger:loadSkin", function(skin, cb)
    LoadSkin(skin, cb)
end)

AddEventHandler("skinchanger:loadDefaultModel", function(loadMale, cb)
    client.setPlayerModel(loadMale and "mp_m_freemode_01" or "mp_f_freemode_01")
    TriggerEvent("skinchanger:modelLoaded")
    Framework.CachePed()
    if cb then
        cb()
    end
end)

local function loadClothes(_, clothes)
    -- Like the qb outfit events: a required appearance keeps duty / job clothes off
    if client.isAppearanceLocked() then
        return
    end
    local components = Framework.ConvertComponents(clothes, client.getPedComponents(cache.ped))
    local props = Framework.ConvertProps(clothes, client.getPedProps(cache.ped))

    client.setPedComponents(cache.ped, components)
    client.setPedProps(cache.ped, props)
end

RegisterNetEvent("skinchanger:loadClothes", function(_, clothes)
    loadClothes(_, clothes)
end)

RegisterNetEvent("esx_skin:openSaveableMenu", function(onSubmit, onCancel)
    InitializeCharacter(Framework.GetGender(true), onSubmit, onCancel)
end)

-- skinchanger component names (without the _1/_2/... suffix) mapped to the illenium-appearance menu section that edits them
local skinchangerSections = {
    sex = "ped",
    mom = "headBlend",
    dad = "headBlend",
    grandparents = "headBlend",
    face_md_weight = "headBlend",
    face_g_weight = "headBlend",
    skin_md_weight = "headBlend",
    nose = "faceFeatures",
    cheeks = "faceFeatures",
    lip_thickness = "faceFeatures",
    jaw = "faceFeatures",
    chin = "faceFeatures",
    neck_thickness = "faceFeatures",
    eye_squint = "faceFeatures",
    eyebrows_5 = "faceFeatures",
    eyebrows_6 = "faceFeatures",
    hair = "headOverlays",
    hair_color = "headOverlays",
    eye_color = "headOverlays",
    eyebrows = "headOverlays",
    makeup = "headOverlays",
    lipstick = "headOverlays",
    beard = "headOverlays",
    blush = "headOverlays",
    age = "headOverlays",
    blemishes = "headOverlays",
    complexion = "headOverlays",
    sun = "headOverlays",
    moles = "headOverlays",
    chest = "headOverlays",
    bodyb = "headOverlays",
    tshirt = "components",
    torso = "components",
    decals = "components",
    arms = "components",
    pants = "components",
    shoes = "components",
    mask = "components",
    bproof = "components",
    chain = "components",
    bags = "components",
    helmet = "props",
    glasses = "props",
    ears = "props",
    watches = "props",
    bracelets = "props"
}

local function getSkinMenuConfig(restrict)
    local config = GetDefaultConfig()
    if not restrict then
        config.ped = true
        config.headBlend = true
        config.faceFeatures = true
        config.headOverlays = true
        config.components = true
        config.props = true
        return config
    end

    local hasSection = false
    for i = 1, #restrict do
        local name = restrict[i]
        if type(name) == "string" then
            local section = skinchangerSections[name] or skinchangerSections[(name:gsub("_%d+$", ""))]
            if section then
                config[section] = true
                hasSection = true
            end
        end
    end
    -- Like esx_skin, nothing opens when the restriction leaves no editable element
    return hasSection and config or nil
end

-- esx_skin passes (data, menu) to its callbacks; the illenium-appearance UI is already closed when they run
local menuHandle = {
    close = function() end,
    update = function() end,
    refresh = function() end
}

local function openSkinMenu(submitCb, cancelCb, restrict, saveable)
    local config = getSkinMenuConfig(restrict)
    if not config then
        return
    end
    lastSkin = getSkin()
    client.startPlayerCustomization(function(appearance)
        local data = { elements = {} }
        if appearance then
            if saveable then
                TriggerServerEvent("illenium-appearance:server:saveAppearance", appearance)
                lastSkin = getSkin()
            end
            if submitCb then
                submitCb(data, menuHandle)
            end
        elseif cancelCb then
            cancelCb(data, menuHandle)
        end
        Framework.CachePed()
    end, config)
end

RegisterNetEvent("esx_skin:openMenu", function(submitCb, cancelCb)
    openSkinMenu(submitCb, cancelCb, nil, false)
end)

RegisterNetEvent("esx_skin:openRestrictedMenu", function(submitCb, cancelCb, restrict)
    openSkinMenu(submitCb, cancelCb, type(restrict) == "table" and restrict or nil, false)
end)

RegisterNetEvent("esx_skin:openSaveableRestrictedMenu", function(submitCb, cancelCb, restrict)
    openSkinMenu(submitCb, cancelCb, type(restrict) == "table" and restrict or nil, true)
end)

AddEventHandler("esx_skin:getLastSkin", function(cb)
    cb(lastSkin)
end)

AddEventHandler("esx_skin:setLastSkin", function(skin)
    lastSkin = skin
end)

local function exportHandler(exportName, func)
  AddEventHandler(('__cfx_export_skinchanger_%s'):format(exportName), function(setCB)
      setCB(func)
  end)
end

exportHandler("GetSkin", getSkin)

exportHandler("LoadSkin", function(skin)
    return LoadSkin(skin)
end)

exportHandler("LoadClothes", function(playerSkin, clothesSkin)
    return loadClothes(playerSkin, clothesSkin)
end)
