-- esx_skin's server exports (esx_property's wardrobe, esx_clotheshop, esx_barbershop, ...) when esx_skin itself is not
-- running. A call exports.esx_skin:Name(...) only triggers the event "__cfx_export_esx_skin_Name" and calls the function
-- a handler hands back (citizen scheduler.lua), so these resolve whether or not this resource `provide`s esx_skin.
-- Same arguments, return values and callbacks as esx_skin 1.16. Skins stay in illenium-appearance's format: the ones
-- returned also carry skinchanger's flat fields (Framework.AddSkinchangerFields), and skins in skinchanger's format
-- (tshirt_1, hair_1, ... without a model) are converted. Saves go through Validation like every other save path:
-- SaveSkin as a trusted server save (Validation.SaveTrustedFrom), SaveOutfit as an outfit change (SaveFreeAppearance).
if not Framework.ESX() or IsResourceRunning("esx_skin") then return end

local toInteger, toIndex = Validation.ToInteger, Validation.ToIndex

local FREEMODE_SEX = { mp_m_freemode_01 = 0, mp_f_freemode_01 = 1 }
local LIST_KEYS = { component = "components", prop = "props" }
local ID_KEYS = { component = "component_id", prop = "prop_id" }
-- The slots of esx_skin's save scopes (its Config.SkinEditFields); "barber" is mergeBarber
local SCOPE_SLOTS = {
    clothes = { component = { 3, 4, 5, 6, 7, 8, 10, 11 }, prop = { 0, 1, 6 } },
    outfit = { component = { 1, 3, 4, 5, 6, 7, 8, 9, 10, 11 }, prop = { 0, 1, 2, 6, 7 } }
}
local HAIR_FIELDS = { style = "hair_1", texture = "hair_2", color = "hair_color_1", highlight = "hair_color_2" }

local function provideExport(name, fn)
    AddEventHandler(("__cfx_export_esx_skin_%s"):format(name), function(setCB)
        setCB(fn)
    end)
end

-- Runs a save callback of the caller; like esx_skin, its errors only print
local function reply(callback, ...)
    if not callback then
        return
    end
    local ok, err = pcall(callback, ...)
    if not ok then
        print(("^1[illenium-appearance] esx_skin save callback failed: %s^0"):format(tostring(err)))
    end
end

local function copy(source)
    local result = {}
    for key, value in pairs(source) do
        result[key] = value
    end
    return result
end

-- Whether the skin is for the stored ped: the same model, or for a skinchanger skin the same freemode sex
local function isForModel(skin, stored)
    if type(skin.model) == "string" then
        return skin.model == stored.model
    end
    return (skin.sex == 0 or skin.sex == 1) and FREEMODE_SEX[stored.model] == skin.sex
end

-- A full appearance from a skin in either format, nil when it is neither. skinchanger has no tattoos: a converted skin
-- keeps the stored ones.
local function toAppearance(skin, stored)
    if type(skin.model) == "string" then
        return skin
    end
    if skin.sex ~= 0 and skin.sex ~= 1 then
        return nil, "invalid_appearance"
    end
    local ok, appearance = pcall(Framework.ConvertSkinchangerSkin, skin, skin.sex == 0 and "m" or "f")
    if not ok then
        return nil, "invalid_appearance"
    end
    if type(stored) == "table" and stored.model == appearance.model then
        appearance.tattoos = stored.tattoos
    end
    return appearance
end

local function findSlot(list, idKey, id)
    for _, slot in pairs(type(list) == "table" and list or {}) do
        if type(slot) == "table" and toInteger(slot[idKey]) == id then
            return slot
        end
    end
end

-- The slot a skin sets, nil to keep the stored one: skinchanger's fields (name_1 drawable, name_2 texture; a missing one
-- stays as stored) first, else the entry of its component / prop list. The list entry is also taken when it matches the
-- fields (skins from skinchanger:getSkin carry both): it keeps the addon collection reference.
local function getSkinSlot(skin, kind, id, storedSlot)
    local fields = Framework.SkinchangerSlots[kind][id]
    local listed = findSlot(skin[LIST_KEYS[kind]], ID_KEYS[kind], id)
    local drawable, texture = toIndex(skin[fields[1]]), toIndex(skin[fields[2]])
    if not drawable and not texture then
        return listed
    end
    drawable = drawable or (storedSlot and toIndex(storedSlot.drawable)) or 0
    texture = drawable < 0 and 0 or texture or (storedSlot and toIndex(storedSlot.texture)) or 0
    if listed and toIndex(listed.drawable) == drawable and (drawable < 0 or toIndex(listed.texture) == texture) then
        return listed
    end
    return { [ID_KEYS[kind]] = id, drawable = drawable, texture = texture }
end

-- Copy of the stored list of `kind` and the position of each slot id in it
local function copySlots(stored, kind)
    local idKey = ID_KEYS[kind]
    local list, positions = {}, {}
    for _, slot in ipairs(type(stored[LIST_KEYS[kind]]) == "table" and stored[LIST_KEYS[kind]] or {}) do
        list[#list + 1] = slot
        local id = type(slot) == "table" and toInteger(slot[idKey])
        if id and not positions[id] then
            positions[id] = #list
        end
    end
    return list, positions
end

-- The stored list of `kind` with the slots `ids` taken from the skin
local function mergeSlots(stored, skin, kind, ids)
    local list, positions = copySlots(stored, kind)
    for i = 1, #ids do
        local position = positions[ids[i]]
        local slot = getSkinSlot(skin, kind, ids[i], position and list[position])
        if slot then
            list[position or #list + 1] = slot
        end
    end
    return list
end

local function mergeClothes(stored, skin, slots)
    local result = copy(stored)
    result.components = mergeSlots(stored, skin, "component", slots.component)
    result.props = mergeSlots(stored, skin, "prop", slots.prop)
    return result
end

-- The hair a skin sets (nil = unchanged) and whether it came from skinchanger's fields
local function getSkinHair(skin, storedHair)
    local listed = type(skin.hair) == "table" and skin.hair or nil
    local hair, fromFields = {}, false
    for key, field in pairs(HAIR_FIELDS) do
        local value = toIndex(skin[field])
        fromFields = fromFields or value ~= nil
        hair[key] = value or toIndex(storedHair[key]) or 0
    end
    if not fromFields then
        return listed, false
    end
    for key in pairs(HAIR_FIELDS) do
        if not listed or toIndex(listed[key]) ~= hair[key] then
            return hair, true
        end
    end
    return listed, false
end

-- skinchanger's overlay fields (name_1 style, name_2 opacity 0-10, name_3 / name_4 colours) over the stored overlay;
-- nil when the skin has none of them
local function getOverlayFromFields(skin, name, storedOverlay)
    local style, opacity = toIndex(skin[name .. "_1"]), tonumber(skin[name .. "_2"])
    local color, secondColor = toIndex(skin[name .. "_3"]), toIndex(skin[name .. "_4"])
    if not (style or opacity or color or secondColor) then
        return
    end
    return {
        style = style or storedOverlay.style or 0,
        opacity = opacity and opacity / 10 or storedOverlay.opacity or 0,
        color = color or storedOverlay.color or 0,
        secondColor = secondColor or storedOverlay.secondColor or 0
    }
end

local function sameOverlay(a, b)
    return toIndex(a.style) == b.style and math.floor((tonumber(a.opacity) or 0) * 10 + 0.5) == math.floor(b.opacity * 10 + 0.5)
        and toIndex(a.color) == b.color and toIndex(a.secondColor) == b.secondColor
end

-- esx_skin's "barber" fields: hair (with component 2), beard, eyebrows, makeup, lipstick and the ears prop
local function mergeBarber(stored, skin)
    local result = copy(stored)
    local hair, fromFields = getSkinHair(skin, type(stored.hair) == "table" and stored.hair or {})
    if hair then
        result.hair = hair
        -- Component 2 is the hair drawable
        local hairSlot = fromFields and { component_id = 2, drawable = hair.style, texture = hair.texture }
            or findSlot(skin.components, "component_id", 2)
        if hairSlot then
            local components, positions = copySlots(stored, "component")
            components[positions[2] or #components + 1] = hairSlot
            result.components = components
        end
    end
    local overlays = copy(type(stored.headOverlays) == "table" and stored.headOverlays or {})
    local skinOverlays = type(skin.headOverlays) == "table" and skin.headOverlays or {}
    for name, overlayName in pairs(Framework.SkinchangerOverlays) do
        local storedOverlay = type(overlays[overlayName]) == "table" and overlays[overlayName] or {}
        local listed = type(skinOverlays[overlayName]) == "table" and skinOverlays[overlayName] or nil
        local overlay = getOverlayFromFields(skin, name, storedOverlay)
        if overlay and not (listed and sameOverlay(listed, overlay)) then
            overlays[overlayName] = overlay
        elseif listed then
            overlays[overlayName] = listed
        end
    end
    result.headOverlays = overlays
    result.props = mergeSlots(stored, skin, "prop", { 2 })
    return result
end

---The appearance a SaveSkin call stores, built from the stored one (Validation.SaveTrustedFrom)
local function buildSkin(skin, scope)
    return function(stored)
        if not scope then
            return toAppearance(skin, stored)
        end
        if Validation.IsNewCharacter(stored) then
            return nil, "appearance_unavailable"
        end
        if not isForModel(skin, stored) or (scope == "barber" and not FREEMODE_SEX[stored.model]) then
            return nil, "appearance_scope_mismatch:sex"
        end
        if scope == "barber" then
            return mergeBarber(stored, skin)
        end
        return mergeClothes(stored, skin, SCOPE_SLOTS[scope])
    end
end

-- The server id of a player with a loaded character, or nil
local function getCharacterSource(playerId)
    local src = tonumber(playerId)
    return src and Framework.GetPlayerID(src) and src or nil
end

-- What esx_skin refuses at once (answered through the callback, the export returns false); nil when the save may start
local function getRefusal(src, skin)
    if not src then
        return "player_unavailable"
    end
    if type(skin) ~= "table" then
        return "invalid_appearance"
    end
    -- A look forced by another resource is never stored over the character's own (server/exports.lua)
    if IsAppearanceRequired(src) then
        return "appearance_locked"
    end
end

-- Runs a save in its own thread, then onDone with its results: the export returns at once and answers through the
-- callback, like esx_skin
local function runSave(save, onDone)
    CreateThread(function()
        local results = table.pack(pcall(save))
        if not results[1] then
            print(("^1[illenium-appearance] esx_skin save failed: %s^0"):format(tostring(results[2])))
            return onDone(false, "save_failed")
        end
        onDone(table.unpack(results, 2, results.n))
    end)
end

---Stored skin of the player's character (nil for a new character) and whether it could be read
provideExport("GetSkin", function(playerId)
    local src = tonumber(playerId)
    local citizenID = src and Framework.GetPlayerID(src)
    if not citizenID then
        return nil, false
    end
    local appearance = Framework.GetAppearance(citizenID)
    return appearance and Framework.AddSkinchangerFields(appearance), true
end)

---Validated copy of a skin (either format, with skinchanger's fields), or nil
provideExport("ValidateSkin", function(skin)
    if type(skin) ~= "table" then
        return nil
    end
    local appearance = toAppearance(skin)
    local sanitized = appearance and Validation.SanitizeAppearance(appearance)
    return sanitized and Framework.AddSkinchangerFields(sanitized) or nil
end)

---Saves a skin: whole (scope nil) or only esx_skin's "clothes", "outfit" or "barber" fields of it over the stored one.
---callback(success, reason); returns false when refused at once.
provideExport("SaveSkin", function(playerId, skin, callback, scope)
    if scope ~= nil and not SCOPE_SLOTS[scope] and scope ~= "barber" then
        reply(callback, false, "invalid_edit_scope")
        return false
    end
    local src = getCharacterSource(playerId)
    local refusal = getRefusal(src, skin)
    if refusal then
        reply(callback, false, refusal)
        return false
    end
    runSave(function()
        return Validation.SaveTrustedFrom(src, buildSkin(skin, scope))
    end, function(saved, err)
        reply(callback, saved == true, saved ~= true and err or nil)
    end)
    return true
end)

---Puts a set of clothes (esx_property's wardrobe) on the stored skin, as an outfit change (free save rules).
---callback(saved, appliedSkin); returns false when refused at once.
provideExport("SaveOutfit", function(playerId, clothes, callback)
    local src = getCharacterSource(playerId)
    if getRefusal(src, clothes) then
        reply(callback, false)
        return false
    end
    runSave(function()
        local citizenID = Framework.GetPlayerID(src)
        local stored = citizenID and Framework.GetAppearance(citizenID)
        if Validation.IsNewCharacter(stored) then
            return false
        end
        return SaveFreeAppearance(src, mergeClothes(stored, clothes, SCOPE_SLOTS.outfit))
    end, function(saved, appearance)
        saved = saved == true and type(appearance) == "table"
        reply(callback, saved, saved and Framework.AddSkinchangerFields(appearance) or nil)
    end)
    return true
end)

---Lets the player's next own save change more than clothes (esx_skin's edit session), for Config.PedMenuEditWindow
provideExport("BeginSkinEdit", function(playerId)
    local src = getCharacterSource(playerId)
    return src ~= nil and Validation.GrantEditWindow(src, Config.PedMenuEditWindow)
end)
