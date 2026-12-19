local hashesComputed = false
local PED_TATTOOS = {}
local pedModelsByHash = {}

local function tofloat(num)
    return num + 0.0
end

local function isPedFreemodeModel(ped)
    local model = GetEntityModel(ped)
    return model == `mp_m_freemode_01` or model == `mp_f_freemode_01`
end

-- The CFX ped collection natives (client-only, every game build) only exist on recent FiveM clients
local hasCollectionNatives
local function collectionNativesAvailable(ped)
    if hasCollectionNatives == nil then
        hasCollectionNatives = GetPedCollectionNameFromDrawable ~= nil and GetPedCollectionLocalIndexFromDrawable ~= nil
            and GetPedDrawableGlobalIndexFromCollection ~= nil and GetPedCollectionNameFromProp ~= nil
            and GetPedCollectionLocalIndexFromProp ~= nil and GetPedPropGlobalIndexFromCollection ~= nil
            and pcall(GetPedCollectionNameFromDrawable, ped, 11, 0)
    end
    return hasCollectionNatives
end

-- Collection name ("" = base game) and index inside it for a global drawable/prop index; stays valid when addon packs shift global indices
local function getCollectionData(ped, slotId, drawable, isProp)
    if drawable < 0 or not collectionNativesAvailable(ped) then
        return
    end

    local collection, localIndex
    if isProp then
        collection = GetPedCollectionNameFromProp(ped, slotId, drawable)
        localIndex = GetPedCollectionLocalIndexFromProp(ped, slotId, drawable)
    else
        collection = GetPedCollectionNameFromDrawable(ped, slotId, drawable)
        localIndex = GetPedCollectionLocalIndexFromDrawable(ped, slotId, drawable)
    end

    -- The third value (collectionDrawable) records the global index the collection data was read for
    if collection and localIndex >= 0 then
        return collection, localIndex, drawable
    end
end

-- Global index of a collection's local index on this client; nil when the collection is missing or the index is out of range
local function getGlobalIndexFromCollection(ped, slotId, collection, localIndex, isProp)
    if type(collection) ~= "string" or type(localIndex) ~= "number" or not collectionNativesAvailable(ped) then
        return
    end

    local drawable
    if isProp then
        drawable = GetPedPropGlobalIndexFromCollection(ped, slotId, collection, localIndex)
    else
        drawable = GetPedDrawableGlobalIndexFromCollection(ped, slotId, collection, localIndex)
    end
    return drawable >= 0 and drawable or nil
end

-- Global index for saved data: collection + localIndex when that collection exists on this client, otherwise the stored drawable.
-- Collection data only counts while drawable still equals the collectionDrawable it was read for: scripts that change
-- drawable on a table from getPedComponents / getPedAppearance get their new drawable, not the stale collection item.
local function resolveDrawable(ped, slotId, item, isProp)
    if item.collectionDrawable ~= nil and item.collectionDrawable == item.drawable then
        local drawable = getGlobalIndexFromCollection(ped, slotId, item.collection, item.localIndex, isProp)
        if drawable then
            return drawable
        end
    end
    return item.drawable
end

-- Recomputes collection data from each item's drawable, which is authoritative for appearances edited in the NUI
local function refreshCollectionData(ped, appearance)
    for _, component in pairs(appearance.components or {}) do
        component.collection, component.localIndex, component.collectionDrawable = getCollectionData(ped, component.component_id, component.drawable, false)
    end
    for _, prop in pairs(appearance.props or {}) do
        prop.collection, prop.localIndex, prop.collectionDrawable = getCollectionData(ped, prop.prop_id, prop.drawable, true)
    end
    local hair = appearance.hair
    if hair then
        hair.collection, hair.localIndex, hair.collectionDrawable = getCollectionData(ped, 2, hair.style, false)
    end
end

-- Hashes compared as unsigned: natives may hand them out sign-extended
local function u32(hash)
    return hash % 0x100000000
end

local EMPTY_FORCED_NAME_HASH = u32(joaat("0"))
local piecesByShopHash = {} -- [model][component] = { [shop item hash] = { drawable, texture } }

local function findPieceByShopHash(ped, componentId, nameHash)
    local model = GetEntityModel(ped)
    piecesByShopHash[model] = piecesByShopHash[model] or {}
    local pieces = piecesByShopHash[model][componentId]
    if not pieces then
        pieces = {}
        for drawable = 0, GetNumberOfPedDrawableVariations(ped, componentId) - 1 do
            for texture = 0, GetNumberOfPedTextureVariations(ped, componentId, drawable) - 1 do
                local hash = GetHashNameForComponent(ped, componentId, drawable, texture)
                if hash ~= 0 and not pieces[u32(hash)] then
                    pieces[u32(hash)] = { drawable = drawable, texture = texture }
                end
            end
        end
        piecesByShopHash[model][componentId] = pieces
    end
    return pieces[u32(nameHash)]
end

-- The piece of `componentId` GTA's shop data forces for a top (component 11), e.g. arms (3) or the undershirt (8); nil
-- when it forces none or the top has no shop data (most addon clothing)
local function getForcedComponent(ped, drawable, texture, componentId)
    local topHash = GetHashNameForComponent(ped, 11, drawable, texture)
    if topHash == 0 then
        return
    end

    for i = 0, GetShopPedApparelForcedComponentCount(topHash) - 1 do
        local nameHash, enumValue, componentType = GetForcedComponent(topHash, i)
        if componentType == componentId then
            -- Base game pieces are referenced by drawable index, DLC pieces by their shop item hash
            if nameHash == 0 or u32(nameHash) == EMPTY_FORCED_NAME_HASH then
                return { drawable = enumValue, texture = 0 }
            end
            return findPieceByShopHash(ped, componentId, nameHash)
        end
    end
end

-- Arms (component 3) GTA's shop data forces for a top (component 11); nil for tops without shop data
local function getForcedArms(ped, drawable, texture)
    return getForcedComponent(ped, drawable, texture, 3)
end

local function computePedModelsByHash()
    for i = 1, #Config.Peds.pedConfig do
        local peds = Config.Peds.pedConfig[i].peds
        for j = 1, #peds do
            pedModelsByHash[joaat(peds[j])] = peds[j]
        end
    end
end

---@param ped number entity id
---@return string
--- Get the model name from an entity's model hash
local function getPedModel(ped)
    if not hashesComputed then
        computePedModelsByHash()
        hashesComputed = true
    end
    return pedModelsByHash[GetEntityModel(ped)]
end

---@param ped number entity id
---@return table<number, table<string, number>>
local function getPedComponents(ped)
    local size = #constants.PED_COMPONENTS_IDS
    local components = table.create(size, 0)

    for i = 1, size do
        local componentId = constants.PED_COMPONENTS_IDS[i]
        local drawable, texture = GetPedDrawableVariation(ped, componentId), GetPedTextureVariation(ped, componentId)
        if componentId == 8 and client.getWornUndershirt then
            -- A top hiding or replacing the undershirt (Config.Layering): the worn one is what the player has on
            drawable, texture = client.getWornUndershirt(ped, drawable, texture)
        end
        local collection, localIndex, collectionDrawable = getCollectionData(ped, componentId, drawable, false)
        components[i] = {
            component_id = componentId,
            drawable = drawable,
            texture = texture,
            collection = collection,
            localIndex = localIndex,
            collectionDrawable = collectionDrawable,
        }
    end

    return components
end

---@param ped number entity id
---@return table<number, table<string, number>>
local function getPedProps(ped)
    local size = #constants.PED_PROPS_IDS
    local props = table.create(size, 0)

    for i = 1, size do
        local propId = constants.PED_PROPS_IDS[i]
        local drawable = GetPedPropIndex(ped, propId)
        local collection, localIndex, collectionDrawable = getCollectionData(ped, propId, drawable, true)
        props[i] = {
            prop_id = propId,
            drawable = drawable,
            texture = GetPedPropTextureIndex(ped, propId),
            collection = collection,
            localIndex = localIndex,
            collectionDrawable = collectionDrawable,
        }
    end
    return props
end

local function round(number, decimalPlaces)
    return tonumber(string.format("%." .. (decimalPlaces or 0) .. "f", number))
end

---@param ped number entity id
---@return table <number, number>
---```
---{ shapeFirst, shapeSecond, shapeThird, skinFirst, skinSecond, skinThird, shapeMix, skinMix, thirdMix }
---```
local function getPedHeadBlend(ped)
    -- GET_PED_HEAD_BLEND_DATA
    local shapeFirst, shapeSecond, shapeThird, skinFirst, skinSecond, skinThird, shapeMix, skinMix, thirdMix = Citizen.InvokeNative(0x2746BD9D88C5C5D0, ped, Citizen.PointerValueIntInitialized(0), Citizen.PointerValueIntInitialized(0), Citizen.PointerValueIntInitialized(0), Citizen.PointerValueIntInitialized(0), Citizen.PointerValueIntInitialized(0), Citizen.PointerValueIntInitialized(0), Citizen.PointerValueFloatInitialized(0), Citizen.PointerValueFloatInitialized(0), Citizen.PointerValueFloatInitialized(0))

    shapeMix = tonumber(string.sub(shapeMix, 0, 4))
    if shapeMix > 1 then shapeMix = 1 end

    skinMix = tonumber(string.sub(skinMix, 0, 4))
    if skinMix > 1 then skinMix = 1 end

    if not thirdMix then
        thirdMix = 0
    end
    thirdMix = tonumber(string.sub(thirdMix, 0, 4))
    if thirdMix > 1 then thirdMix = 1 end


    return {
        shapeFirst = shapeFirst,
        shapeSecond = shapeSecond,
        shapeThird = shapeThird,
        skinFirst = skinFirst,
        skinSecond = skinSecond,
        skinThird = skinThird,
        shapeMix = shapeMix,
        skinMix = skinMix,
        thirdMix = thirdMix
    }
end

---@param ped number entity id
---@return table<number, table<string, number>>
local function getPedFaceFeatures(ped)
    local size = #constants.FACE_FEATURES
    local faceFeatures = table.create(0, size)

    for i = 1, size do
        local feature = constants.FACE_FEATURES[i]
        faceFeatures[feature] = round(GetPedFaceFeature(ped, i-1), 1)
    end

    return faceFeatures
end

---@param ped number entity id
---@return table<number, table<string, number>>
local function getPedHeadOverlays(ped)
    local size = #constants.HEAD_OVERLAYS
    local headOverlays = table.create(0, size)

    for i = 1, size do
        local overlay = constants.HEAD_OVERLAYS[i]
        local _, value, _, firstColor, secondColor, opacity = GetPedHeadOverlayData(ped, i-1)

        if value ~= 255 then
            opacity = round(opacity, 1)
        else
            value = 0
            opacity = 0
        end

        headOverlays[overlay] = {style = value, opacity = opacity, color = firstColor, secondColor = secondColor}
    end

    return headOverlays
end

---@param ped number entity id
---@return table<string, number>
local function getPedHair(ped)
    local style = GetPedDrawableVariation(ped, 2)
    local collection, localIndex, collectionDrawable = getCollectionData(ped, 2, style, false)
    return {
        style = style,
        color = GetPedHairColor(ped),
        highlight = GetPedHairHighlightColor(ped),
        texture = GetPedTextureVariation(ped, 2),
        collection = collection,
        localIndex = localIndex,
        collectionDrawable = collectionDrawable
    }
end

local function getPedDecorationType(ped)
    ped = ped or cache.ped
    local pedModel = GetEntityModel(ped)
    local decorationType

    if pedModel == `mp_m_freemode_01` then
        decorationType = "male"
    elseif pedModel == `mp_f_freemode_01` then
        decorationType = "female"
    else
        decorationType = IsPedMale(ped) and "male" or "female"
    end

    return decorationType
end

local function getPedAppearance(ped)
    local eyeColor = GetPedEyeColor(ped)

    return {
        model = getPedModel(ped) or "mp_m_freemode_01",
        headBlend = getPedHeadBlend(ped),
        faceFeatures = getPedFaceFeatures(ped),
        headOverlays = getPedHeadOverlays(ped),
        components = getPedComponents(ped),
        props = getPedProps(ped),
        hair = getPedHair(ped),
        tattoos = client.getPedTattoos(),
        eyeColor = eyeColor < #constants.EYE_COLORS and eyeColor or 0
    }
end

local function setPlayerModel(model)
    if type(model) == "string" then model = joaat(model) end

    if IsModelInCdimage(model) then
        -- Bounded wait: a model that never streams in must not hang the caller
        local ok = pcall(lib.requestModel, model, 10000)
        if not ok then
            print(("^3[illenium-appearance] Model %s failed to load; keeping the current model.^0"):format(model))
            return cache.ped
        end

        SetPlayerModel(cache.playerId, model)
        -- SetPlayerModel replaces the player ped; wait until ox_lib's cache.ped points to the new ped
        repeat Wait(0) until cache.ped == PlayerPedId()
        SetModelAsNoLongerNeeded(model)

        if isPedFreemodeModel(cache.ped) then
            SetPedDefaultComponentVariation(cache.ped)
             -- Check if the model is male or female, then change the face mix based on this.
             if model == `mp_m_freemode_01` then
                SetPedHeadBlendData(cache.ped, 0, 0, 0, 0, 0, 0, 0, 0, 0, false)
            elseif model == `mp_f_freemode_01` then
                SetPedHeadBlendData(cache.ped, 45, 21, 0, 20, 15, 0, 0.3, 0.1, 0, false)
            end
        end

        PED_TATTOOS = {}
        return cache.ped
    end

    -- Model not in this client's game build: keep the current ped
    return cache.ped
end

local function setPedHeadBlend(ped, headBlend)
    if headBlend and isPedFreemodeModel(ped) then
        SetPedHeadBlendData(ped, headBlend.shapeFirst or 0, headBlend.shapeSecond or 0, headBlend.shapeThird or 0, headBlend.skinFirst or 0, headBlend.skinSecond or 0, headBlend.skinThird or 0, tofloat(headBlend.shapeMix or 0), tofloat(headBlend.skinMix or 0), tofloat(headBlend.thirdMix or 0), false)
    end
end

local function setPedFaceFeatures(ped, faceFeatures)
    if faceFeatures then
        for k, v in pairs(constants.FACE_FEATURES) do
            local value = faceFeatures[v]
            if value then
                SetPedFaceFeature(ped, k-1, tofloat(value))
            end
        end
    end
end

local function setPedHeadOverlays(ped, headOverlays)
    if headOverlays then
        for k, v in pairs(constants.HEAD_OVERLAYS) do
            local headOverlay = headOverlays[v]
            if headOverlay and headOverlay.style then
                SetPedHeadOverlay(ped, k-1, headOverlay.style, tofloat(headOverlay.opacity or 0))
            end

            if headOverlay and headOverlay.color then
                local colorType = 1
                if v == "blush" or v == "lipstick" or v == "makeUp" then
                    colorType = 2
                end

                SetPedHeadOverlayColor(ped, k-1, colorType, headOverlay.color, headOverlay.secondColor or 0)
            end
        end
    end
end

local function applyAutomaticFade(ped, style)
    local gender = getPedDecorationType(ped)
    local hairDecoration = constants.HAIR_DECORATIONS[gender][style]

    if(hairDecoration) then
        AddPedDecorationFromHashes(ped, hairDecoration[1], hairDecoration[2])
    end
end

-- cache.ped lags a frame behind SetPlayerModel calls made by other resources
local function isPlayerPed(ped)
    return ped == cache.ped or ped == PlayerPedId()
end

local function setTattoos(ped, tattoos, style)
    local isMale = getPedDecorationType(ped) == "male"
    ClearPedDecorations(ped)
    if Config.AutomaticFade then
        tattoos["ZONE_HAIR"] = {}
        if isPlayerPed(ped) then
            PED_TATTOOS["ZONE_HAIR"] = {}
        end
        applyAutomaticFade(ped, style or GetPedDrawableVariation(ped, 2))
    end
    for k in pairs(tattoos) do
        for i = 1, #tattoos[k] do
            local tattoo = tattoos[k][i]
            local tattooGender = isMale and tattoo.hashMale or tattoo.hashFemale
            for _ = 1, (tattoo.opacity or 0.1) * 10 do
                AddPedDecorationFromHashes(ped, joaat(tattoo.collection), joaat(tattooGender))
            end
        end
    end
    if Config.RCoreTattoosCompatibility then
        TriggerEvent("rcore_tattoos:applyOwnedTattoos")
    end
end

local function setPedHair(ped, hair, tattoos)
    if hair then
        local style = resolveDrawable(ped, 2, { drawable = hair.style, collection = hair.collection, localIndex = hair.localIndex, collectionDrawable = hair.collectionDrawable }, false)
        SetPedComponentVariation(ped, 2, style, hair.texture, 0)
        SetPedHairColor(ped, hair.color, hair.highlight)
        -- Only the player ped may fall back to the player's tattoo cache
        local pedTattoos = tattoos or (isPlayerPed(ped) and PED_TATTOOS)
        if pedTattoos and isPedFreemodeModel(ped) then
            setTattoos(ped, pedTattoos, style)
        end
    end
end

local function setPedEyeColor(ped, eyeColor)
    if eyeColor then
        SetPedEyeColor(ped, eyeColor)
    end
end

local VALID_PROP_IDS = { [0] = true, [1] = true, [2] = true, [6] = true, [7] = true }
local warnedInvalidSlots = {}

-- Saved appearances can hold ids the natives reject (e.g. data from other clothing scripts); skip them and warn once per slot
local function isValidSlot(kind, id, drawable)
    local valid
    if kind == "component" then
        valid = type(id) == "number" and id >= 0 and id <= 11 and type(drawable) == "number" and drawable >= 0
    else
        valid = VALID_PROP_IDS[id] == true and type(drawable) == "number" and drawable >= -1
    end
    if not valid then
        local key = ("%s:%s:%s"):format(kind, id, drawable)
        if not warnedInvalidSlots[key] then
            warnedInvalidSlots[key] = true
            print(("^3[illenium-appearance] Skipping invalid %s (id %s, drawable %s) in appearance data.^0"):format(kind, id, drawable))
        end
    end
    return valid
end

local function setPedComponent(ped, component)
    if component then
        if not isValidSlot("component", component.component_id, component.drawable) then
            return
        end
        if isPedFreemodeModel(ped) and (component.component_id == 0 or component.component_id == 2) then
            return
        end

        SetPedComponentVariation(ped, component.component_id, resolveDrawable(ped, component.component_id, component, false), component.texture, 0)
    end
end

local function setPedComponents(ped, components)
    if components then
        for _, v in pairs(components) do
            setPedComponent(ped, v)
        end
    end
end

local function setPedProp(ped, prop)
    if prop then
        if not isValidSlot("prop", prop.prop_id, prop.drawable) then
            return
        end
        local drawable = resolveDrawable(ped, prop.prop_id, prop, true)
        if drawable == -1 then
            ClearPedProp(ped, prop.prop_id)
        else
            SetPedPropIndex(ped, prop.prop_id, drawable, prop.texture, false)
        end
    end
end

local function setPedProps(ped, props)
    if props then
        for _, v in pairs(props) do
            setPedProp(ped, v)
        end
    end
end

local function setPedTattoos(ped, tattoos)
    if isPlayerPed(ped) then
        PED_TATTOOS = tattoos
    end
    setTattoos(ped, tattoos)
end

local function getPedTattoos()
    return PED_TATTOOS
end

-- add/remove receive the full resulting list; keep the player's cache in sync with what is applied
local function addPedTattoo(ped, tattoos)
    setPedTattoos(ped, tattoos)
end

local function removePedTattoo(ped, tattoos)
    setPedTattoos(ped, tattoos)
end

local function setPreviewTattoo(ped, tattoos, tattoo)
    local isMale = getPedDecorationType(ped) == "male"
    local tattooGender = isMale and tattoo.hashMale or tattoo.hashFemale

    ClearPedDecorations(ped)
    for _ = 1, (tattoo.opacity or 0.1) * 10 do
        AddPedDecorationFromHashes(ped, joaat(tattoo.collection), tattooGender)
    end
    for k in pairs(tattoos) do
        for i = 1, #tattoos[k] do
            local aTattoo = tattoos[k][i]
            if aTattoo.name ~= tattoo.name then
                local aTattooGender = isMale and aTattoo.hashMale or aTattoo.hashFemale
                for _ = 1, (aTattoo.opacity or 0.1) * 10 do
                    AddPedDecorationFromHashes(ped, joaat(aTattoo.collection), joaat(aTattooGender))
                end
            end
        end
    end
    if Config.AutomaticFade then
        applyAutomaticFade(ped, GetPedDrawableVariation(ped, 2))
    end
end

local function setPedAppearance(ped, appearance)
    if appearance then
        setPedComponents(ped, appearance.components)
        setPedProps(ped, appearance.props)

        if appearance.headBlend and isPedFreemodeModel(ped) then setPedHeadBlend(ped, appearance.headBlend) end
        if appearance.faceFeatures then setPedFaceFeatures(ped, appearance.faceFeatures) end
        if appearance.headOverlays then setPedHeadOverlays(ped, appearance.headOverlays) end
        if appearance.hair then setPedHair(ped, appearance.hair, appearance.tattoos) end
        if appearance.eyeColor then setPedEyeColor(ped, appearance.eyeColor) end
        if appearance.tattoos then setPedTattoos(ped, appearance.tattoos) end
    end
end

local function setPlayerAppearance(appearance)
    if appearance then
        local model = appearance.model
        if type(model) == "string" then model = joaat(model) end

        -- Swapping the player ped drops weapons/ammo and health/armour state, so only do it when the model differs
        if GetEntityModel(cache.ped) ~= model then
            setPlayerModel(model)
        else
            PED_TATTOOS = {}
        end
        setPedAppearance(cache.ped, appearance)
    end
end

exports("getPedModel", getPedModel)
exports("getPedComponents", getPedComponents)
exports("getPedProps", getPedProps)
exports("getPedHeadBlend", getPedHeadBlend)
exports("getPedFaceFeatures", getPedFaceFeatures)
exports("getPedHeadOverlays", getPedHeadOverlays)
exports("getPedHair", getPedHair)
exports("getPedAppearance", getPedAppearance)

exports("setPlayerModel", setPlayerModel)
exports("setPedHeadBlend", setPedHeadBlend)
exports("setPedFaceFeatures", setPedFaceFeatures)
exports("setPedHeadOverlays", setPedHeadOverlays)
exports("setPedHair", setPedHair)
exports("setPedEyeColor", setPedEyeColor)
exports("setPedComponent", setPedComponent)
exports("setPedComponents", setPedComponents)
exports("setPedProp", setPedProp)
exports("setPedProps", setPedProps)
exports("setPedAppearance", setPedAppearance)
exports("setPedTattoos", setPedTattoos)

client = {
    getPedAppearance = getPedAppearance,
    setPlayerModel = setPlayerModel,
    setPedHeadBlend = setPedHeadBlend,
    setPedFaceFeatures = setPedFaceFeatures,
    setPedHair = setPedHair,
    setPedHeadOverlays = setPedHeadOverlays,
    setPedEyeColor = setPedEyeColor,
    setPedComponent = setPedComponent,
    setPedProp = setPedProp,
    setPlayerAppearance = setPlayerAppearance,
    setPedAppearance = setPedAppearance,
    getPedDecorationType = getPedDecorationType,
    isPedFreemodeModel = isPedFreemodeModel,
    setPreviewTattoo = setPreviewTattoo,
    setPedTattoos = setPedTattoos,
    getPedTattoos = getPedTattoos,
    addPedTattoo = addPedTattoo,
    removePedTattoo = removePedTattoo,
    getPedModel = getPedModel,
    setPedComponents = setPedComponents,
    setPedProps = setPedProps,
    getPedComponents = getPedComponents,
    getPedProps = getPedProps,
    refreshCollectionData = refreshCollectionData,
    getGlobalIndexFromCollection = getGlobalIndexFromCollection,
    getCollectionData = getCollectionData,
    getForcedArms = getForcedArms,
    getForcedComponent = getForcedComponent
}
