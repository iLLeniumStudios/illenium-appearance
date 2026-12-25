-- Server-side appearance validation: shapes and size, per-character save ordering, server-granted edit windows and
-- what each save path may change (README "Appearance save rules").
-- Shop-scoped merges and clothing-only free saves follow ma3iich/pure_appearance (MIT); edit windows, model rules,
-- tattoos rebuilt from Config.Tattoos and ordered saves follow Heritage-RP/hrp-illenium-appearance.
Validation = {}

local MAX_APPEARANCE_JSON_LENGTH = 60000 -- playerskins.skin is TEXT (65535 bytes)
local MAX_NAME_LENGTH = 64 -- models, tattoo names, hashes and collections
local MAX_LABEL_LENGTH = 128
local MAX_EYE_COLOR = 31 -- game/constants.lua EYE_COLORS has 32 entries
local NUMBER_TOLERANCE = 0.011 -- the client reads mixes and face features back truncated / rounded
local OVERLAY_OPACITY_TOLERANCE = 0.051 -- the client reads overlay opacity back rounded to one decimal

local FREEMODE_MODELS = { mp_m_freemode_01 = true, mp_f_freemode_01 = true }
local COMPONENT_IDS = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 }
local PROP_IDS = { 0, 1, 2, 6, 7 }
local VALID_PROP_IDS = { [0] = true, [1] = true, [2] = true, [6] = true, [7] = true }
local HEAD_BLEND_INDEXES = { "shapeFirst", "shapeSecond", "shapeThird", "skinFirst", "skinSecond", "skinThird" }
local HEAD_BLEND_MIXES = { "shapeMix", "skinMix", "thirdMix" }
local HEAD_BLEND_KEYS = { "shapeFirst", "shapeSecond", "shapeThird", "skinFirst", "skinSecond", "skinThird", "shapeMix", "skinMix", "thirdMix" }
-- Same names as game/constants.lua (client only)
local FACE_FEATURES = {
    "noseWidth", "nosePeakHigh", "nosePeakSize", "noseBoneHigh", "nosePeakLowering", "noseBoneTwist", "eyeBrownHigh",
    "eyeBrownForward", "cheeksBoneHigh", "cheeksBoneWidth", "cheeksWidth", "eyesOpening", "lipsThickness", "jawBoneWidth",
    "jawBoneBackSize", "chinBoneLowering", "chinBoneLenght", "chinBoneSize", "chinHole", "neckThickness"
}
local HEAD_OVERLAYS = {
    "blemishes", "beard", "eyebrows", "ageing", "makeUp", "blush", "complexion", "sunDamage", "lipstick",
    "moleAndFreckles", "chestHair", "bodyBlemishes", "addBodyBlemishes"
}
local EMPTY = {}

-- Client values become SQL parameters: accept only scalars of the expected type (tables expand inside `?` placeholders)
local function toInteger(value)
    local number = tonumber(value)
    return number and math.tointeger(number)
end

-- Drawable, texture and color indexes; the bounds keep the stored JSON small
local function toIndex(value)
    local number = toInteger(value)
    return number and number >= -1 and number <= 65535 and number or nil
end

-- Number clamped to [min, max] and rounded to two decimals; nil when not a number (NaN included)
local function toFraction(value, min, max)
    local number = tonumber(value)
    if not number or number ~= number then
        return
    end
    number = math.min(math.max(number, min), max)
    return math.floor(number * 100 + 0.5) / 100
end

-- Printable ASCII without quotes / backslashes (names, hashes and collections end up inside JSON columns)
local function isPlainString(value, allowEmpty)
    return type(value) == "string" and (allowEmpty or value ~= "") and #value <= MAX_NAME_LENGTH
        and not value:find("[^\32-\126]") and not value:find("[\"\\]")
end

local function isValidModel(model)
    return type(model) == "string" and model ~= "" and #model <= MAX_NAME_LENGTH and not model:find("[^%w_%-]")
end

local function shallowCopy(source)
    local copy = {}
    for key, value in pairs(source) do
        copy[key] = value
    end
    return copy
end

local function getTattooKey(zone, name)
    return ("%s:%s"):format(zone, name)
end

local configTattoos -- [zone:name] = Config.Tattoos entry

local function getConfigTattoo(zone, name)
    if not configTattoos then
        configTattoos = {}
        for zoneKey, zoneTattoos in pairs(Config.Tattoos) do
            for i = 1, #zoneTattoos do
                local tattoo = zoneTattoos[i]
                configTattoos[getTattooKey(tattoo.zone or zoneKey, tattoo.name)] = tattoo
            end
        end
    end
    return configTattoos[getTattooKey(zone, name)]
end

-- Optional addon collection reference ("" = base game) so a drawable survives index shifts; nil when invalid.
-- collectionDrawable is the drawable the reference was read for; the client only uses the reference while they match.
local function getCollectionReference(entry)
    local collection, localIndex, collectionDrawable = entry.collection, toInteger(entry.localIndex), toInteger(entry.collectionDrawable)
    if not isPlainString(collection, true) or not localIndex or localIndex < 0 or localIndex > 65535
        or not collectionDrawable or collectionDrawable < 0 or collectionDrawable > 65535 then
        return
    end
    return collection, localIndex, collectionDrawable
end

-- Strict hair check for outfits (OutfitFeatures): nil when absent, false when malformed
local function sanitizeHair(hair)
    if hair == nil then
        return
    end
    if type(hair) ~= "table" then
        return false
    end
    local style, texture, color, highlight = toIndex(hair.style), toIndex(hair.texture), toIndex(hair.color), toIndex(hair.highlight)
    if not (style and texture and color and highlight) then
        return false
    end
    local collection, localIndex, collectionDrawable = getCollectionReference(hair)
    return { style = style, texture = texture, color = color, highlight = highlight, collection = collection, localIndex = localIndex, collectionDrawable = collectionDrawable }
end

-- Appearance sections. Only a section of the wrong type rejects the save (false); inside it, unusable entries are
-- dropped and missing or invalid optional fields fall back to defaults, so data written by older versions, ESX
-- skinchanger conversions and qb-clothing migrations still loads. nil = nothing to store.

-- Components (idKey "component_id") or props ("prop_id"): one entry per valid slot id
local function sanitizeSlots(slots, idKey)
    if slots == nil then
        return
    end
    if type(slots) ~= "table" then
        return false
    end
    local isProp = idKey == "prop_id"
    local sanitized, seen = {}, {}
    for _, slot in pairs(slots) do
        if type(slot) == "table" then
            local id, drawable, texture = toInteger(slot[idKey]), toIndex(slot.drawable), toIndex(slot.texture or 0)
            local validId = id and (isProp and VALID_PROP_IDS[id] or (not isProp and id >= 0 and id <= 11))
            if validId and not seen[id] and drawable and (isProp or drawable >= 0) then
                seen[id] = true
                local collection, localIndex, collectionDrawable = getCollectionReference(slot)
                sanitized[#sanitized + 1] = {
                    [idKey] = id,
                    drawable = drawable,
                    texture = texture or 0,
                    collection = collection,
                    localIndex = localIndex,
                    collectionDrawable = collectionDrawable
                }
            end
        end
    end
    return sanitized
end

local function sanitizeComponents(components)
    return sanitizeSlots(components, "component_id")
end

local function sanitizeProps(props)
    return sanitizeSlots(props, "prop_id")
end

local function sanitizeHeadBlend(headBlend)
    if headBlend == nil then
        return
    end
    if type(headBlend) ~= "table" then
        return false
    end
    local sanitized = {}
    for i = 1, #HEAD_BLEND_INDEXES do
        local key = HEAD_BLEND_INDEXES[i]
        sanitized[key] = toIndex(headBlend[key]) or 0
    end
    for i = 1, #HEAD_BLEND_MIXES do
        local key = HEAD_BLEND_MIXES[i]
        sanitized[key] = toFraction(headBlend[key], 0, 1) or 0
    end
    return sanitized
end

local function sanitizeFaceFeatures(faceFeatures)
    if faceFeatures == nil then
        return
    end
    if type(faceFeatures) ~= "table" then
        return false
    end
    local sanitized = {}
    for i = 1, #FACE_FEATURES do
        local key = FACE_FEATURES[i]
        sanitized[key] = toFraction(faceFeatures[key], -1, 1) or 0
    end
    return sanitized
end

local function sanitizeHeadOverlays(headOverlays)
    if headOverlays == nil then
        return
    end
    if type(headOverlays) ~= "table" then
        return false
    end
    local sanitized = {}
    for i = 1, #HEAD_OVERLAYS do
        local name = HEAD_OVERLAYS[i]
        local overlay = headOverlays[name]
        local style = type(overlay) == "table" and toIndex(overlay.style or 0)
        if style then
            sanitized[name] = {
                style = style,
                opacity = toFraction(overlay.opacity, 0, 1) or 0,
                color = toIndex(overlay.color),
                secondColor = toIndex(overlay.secondColor)
            }
        end
    end
    return sanitized
end

-- Unusable hair (no style) counts as absent
local function sanitizeAppearanceHair(hair)
    if hair == nil then
        return
    end
    if type(hair) ~= "table" then
        return false
    end
    local style = toIndex(hair.style)
    if not style then
        return
    end
    local collection, localIndex, collectionDrawable = getCollectionReference(hair)
    return {
        style = style,
        texture = toIndex(hair.texture) or 0,
        color = toIndex(hair.color) or 0,
        highlight = toIndex(hair.highlight) or 0,
        collection = collection,
        localIndex = localIndex,
        collectionDrawable = collectionDrawable
    }
end

local function sanitizeEyeColor(eyeColor)
    local index = toInteger(eyeColor)
    return index and index >= 0 and index <= MAX_EYE_COLOR and index or nil
end

-- { [zone] = { { name, zone, opacity, [collection, hashMale, hashFemale, label] }, ... } } without duplicates.
-- Entries are only identified here (zone + name); resolveTattoos decides which are kept and where their data comes from.
local function sanitizeTattoos(tattoos)
    if tattoos == nil then
        return
    end
    if type(tattoos) ~= "table" then
        return false
    end
    local sanitized, seen = {}, {}
    for zoneKey, zoneTattoos in pairs(tattoos) do
        if isPlainString(zoneKey) and type(zoneTattoos) == "table" then
            sanitized[zoneKey] = sanitized[zoneKey] or {}
            for i = 1, #zoneTattoos do
                local tattoo = zoneTattoos[i]
                local name = type(tattoo) == "table" and tattoo.name
                if isPlainString(name) then
                    local zone = isPlainString(tattoo.zone) and tattoo.zone or zoneKey
                    local key = getTattooKey(zone, name)
                    if not seen[key] then
                        seen[key] = true
                        sanitized[zone] = sanitized[zone] or {}
                        local list = sanitized[zone]
                        local complete = isPlainString(tattoo.collection) and isPlainString(tattoo.hashMale, true) and isPlainString(tattoo.hashFemale, true)
                        list[#list + 1] = {
                            name = name,
                            zone = zone,
                            opacity = toFraction(tattoo.opacity, 0, 1),
                            collection = complete and tattoo.collection or nil,
                            hashMale = complete and tattoo.hashMale or nil,
                            hashFemale = complete and tattoo.hashFemale or nil,
                            label = complete and type(tattoo.label) == "string" and #tattoo.label <= MAX_LABEL_LENGTH and tattoo.label or nil
                        }
                    end
                end
            end
        end
    end
    return sanitized
end

-- Keeps the entries for which pick(tattoo, key, configTattoo) returns the tattoo data to store; the others are dropped
local function resolveTattoos(tattoos, pick)
    if not tattoos then
        return
    end
    local resolved = {}
    for zone, zoneTattoos in pairs(tattoos) do
        resolved[zone] = resolved[zone] or {}
        for i = 1, #zoneTattoos do
            local tattoo = zoneTattoos[i]
            local source = pick(tattoo, getTattooKey(tattoo.zone, tattoo.name), getConfigTattoo(tattoo.zone, tattoo.name))
            if source then
                resolved[tattoo.zone] = resolved[tattoo.zone] or {}
                local list = resolved[tattoo.zone]
                list[#list + 1] = {
                    name = tattoo.name,
                    label = source.label,
                    hashMale = source.hashMale,
                    hashFemale = source.hashFemale,
                    zone = tattoo.zone,
                    collection = source.collection,
                    opacity = tattoo.opacity
                }
            end
        end
    end
    return resolved
end

-- Trusted callers: Config.Tattoos data, else the entry's own complete data (tattoos of other resources)
local function pickTrustedTattoo(tattoo, _, configTattoo)
    return configTattoo or (tattoo.collection and tattoo)
end

local SECTIONS = {
    { key = "components", sanitize = sanitizeComponents, required = true },
    { key = "props", sanitize = sanitizeProps, required = true },
    { key = "headBlend", sanitize = sanitizeHeadBlend },
    { key = "faceFeatures", sanitize = sanitizeFaceFeatures },
    { key = "headOverlays", sanitize = sanitizeHeadOverlays },
    { key = "hair", sanitize = sanitizeAppearanceHair },
    { key = "eyeColor", sanitize = sanitizeEyeColor },
    { key = "tattoos", sanitize = sanitizeTattoos }
}

local function checkSize(appearance)
    if #json.encode(appearance) > MAX_APPEARANCE_JSON_LENGTH then
        return nil, "too_large"
    end
    return appearance
end

-- Known sections only; tattoos are identified but not resolved yet
local function sanitizeShape(appearance, partial)
    if type(appearance) ~= "table" then
        return nil, "invalid_appearance"
    end
    if not (partial and appearance.model == nil) and not isValidModel(appearance.model) then
        return nil, "invalid_appearance"
    end
    local sanitized = { model = appearance.model }
    for i = 1, #SECTIONS do
        local section = SECTIONS[i]
        local value = section.sanitize(appearance[section.key])
        if value == false or (value == nil and section.required and not partial) then
            return nil, "invalid_appearance"
        end
        sanitized[section.key] = value
    end
    return sanitized
end

---Validates the shape of an appearance and returns a new table with only the known sections (never mutates the input).
---opts.partial: every section, the model included, is optional. Tattoos keep Config.Tattoos data, or the entry's own
---when it is complete (other resources' tattoos); incomplete unknown ones are dropped.
---@return table|nil sanitized, string|nil err "invalid_appearance" | "too_large"
function Validation.SanitizeAppearance(appearance, opts)
    local sanitized, err = sanitizeShape(appearance, opts and opts.partial)
    if not sanitized then
        return nil, err
    end
    sanitized.tattoos = resolveTattoos(sanitized.tattoos, pickTrustedTattoo)
    return checkSize(sanitized)
end

-- No stored appearance with a model yet (ESX may store '{}' for new characters)
local function isNewCharacter(stored)
    return type(stored) ~= "table" or type(stored.model) ~= "string"
end
Validation.IsNewCharacter = isNewCharacter

-- Ordered saves: one read-merge-write per character at a time

local saveQueues = {} -- [key] = promise resolved when the last queued call finishes

---Runs fn(...) after every earlier call queued for this key has finished; returns fn's results and rethrows its errors.
---Blocking: call from a coroutine (event, callback, export handler or thread).
function Validation.RunInOrder(key, fn, ...)
    local previous = saveQueues[key]
    local current = promise.new()
    saveQueues[key] = current
    if previous then
        Citizen.Await(previous)
    end
    local results = table.pack(pcall(fn, ...))
    if saveQueues[key] == current then
        saveQueues[key] = nil
    end
    current:resolve()
    if not results[1] then
        error(results[2], 0)
    end
    return table.unpack(results, 2, results.n)
end

-- Stores a sanitized appearance of a trusted caller; runs in the character's save order. stored: the appearance stored
-- before, nil to read it when Config.ClothingItems needs it.
local function storeTrusted(src, citizenID, sanitized, stored)
    if Framework.GetPlayerID(src) ~= citizenID then
        return false, "no_character"
    end
    local result, clothingPlan = sanitized, nil
    if ClothingItems.IsActive(sanitized.model) then
        result, clothingPlan = ClothingItems.Resolve(src, citizenID, stored or Framework.GetAppearance(citizenID), sanitized, "trusted")
        ClothingItems.Commit(src, clothingPlan, result)
    end
    if not ClothingItems.SaveLook(clothingPlan, result, citizenID) then
        if clothingPlan then
            ClothingItems.Rollback(src, clothingPlan)
        end
        print(("^1[illenium-appearance] Failed to store the appearance of player %s (export save)^0"):format(src))
        return false, "save_failed"
    end
    if clothingPlan then
        ClothingItems.Finish(src, clothingPlan)
    end
    return true, nil, result
end

---Saves a full appearance from a trusted server caller (exports): shape and size checks only, ordered per character.
---With Config.ClothingItems the look is kept whole (mode "trusted"): pieces the player holds as items are taken out of
---the inventory, owned pieces it replaces go back to it, other pieces are worn unowned.
---Blocking (awaits the database write).
---@return boolean ok, string|nil err "no_character" | "invalid_appearance" | "too_large" | "save_failed", table|nil stored the appearance stored
function Validation.SaveTrusted(src, appearance)
    local citizenID = Framework.GetPlayerID(src)
    if not citizenID then
        return false, "no_character"
    end
    local sanitized, err = Validation.SanitizeAppearance(appearance)
    if not sanitized then
        return false, err
    end
    return Validation.RunInOrder(citizenID, storeTrusted, src, citizenID, sanitized)
end

---SaveTrusted for an appearance built from the stored one: build(stored) runs in the character's save order (so no other
---save lands between the read and the write) and returns the full appearance to save, or nil and a reason.
---Blocking (awaits the database write).
---@return boolean ok, string|nil err "no_character" | the reason of build | "invalid_appearance" | "too_large" | "save_failed", table|nil stored the appearance stored
function Validation.SaveTrustedFrom(src, build)
    local citizenID = Framework.GetPlayerID(src)
    if not citizenID then
        return false, "no_character"
    end
    return Validation.RunInOrder(citizenID, function()
        local stored = Framework.GetAppearance(citizenID)
        local appearance, err = build(stored)
        if not appearance then
            return false, err
        end
        local sanitized
        sanitized, err = Validation.SanitizeAppearance(appearance)
        if not sanitized then
            return false, err
        end
        return storeTrusted(src, citizenID, sanitized, stored)
    end)
end

-- Edit windows: the next free save of that character may change more than clothes (/pedmenu, /skin, exports)

local editWindows = {} -- [src] = { citizenID, expires (GetGameTimer ms) }

---Lets the player's next free save (within `seconds`, same character) change the model, face, hair and tattoos.
function Validation.GrantEditWindow(src, seconds)
    local citizenID = Framework.GetPlayerID(src)
    if not citizenID then
        return false
    end
    editWindows[src] = { citizenID = citizenID, expires = GetGameTimer() + seconds * 1000 }
    return true
end

---Takes the player's edit window; true when it was still open for this character
function Validation.ConsumeEditWindow(src, citizenID)
    local window = editWindows[src]
    if not window then
        return false
    end
    editWindows[src] = nil
    return window.citizenID == citizenID and GetGameTimer() <= window.expires
end

AddEventHandler("playerDropped", function()
    editWindows[source] = nil
end)

-- Models and tattoos

local pedEntriesByModel

-- Config.Peds.pedConfig entries that list the model, gated by IsEntryAllowedForPlayer (server/permissions.lua)
local function isPedAllowedForPlayer(src, model)
    if not pedEntriesByModel then
        pedEntriesByModel = {}
        local pedConfig = Config.Peds and Config.Peds.pedConfig or {}
        for i = 1, #pedConfig do
            local peds = pedConfig[i].peds or {}
            for j = 1, #peds do
                local entries = pedEntriesByModel[peds[j]] or {}
                entries[#entries + 1] = pedConfig[i]
                pedEntriesByModel[peds[j]] = entries
            end
        end
    end
    local entries = pedEntriesByModel[model]
    if not entries then
        return false
    end
    for i = 1, #entries do
        if IsEntryAllowedForPlayer(src, entries[i]) then
            return true
        end
    end
    return false
end

-- Freemode models, the stored model, or (unless freemodeOnly) a ped the player may pick from Config.Peds
local function isModelAllowed(src, model, stored, freemodeOnly)
    if FREEMODE_MODELS[model] or (type(stored) == "table" and model == stored.model) then
        return true
    end
    return not freemodeOnly and isPedAllowedForPlayer(src, model)
end

Validation.GetTattooKey = getTattooKey

---Config.Tattoos entry of a client tattoo ({ zone, name }), or nil
function Validation.GetConfigTattoo(tattoo)
    if type(tattoo) ~= "table" or type(tattoo.zone) ~= "string" or type(tattoo.name) ~= "string" then
        return
    end
    return getConfigTattoo(tattoo.zone, tattoo.name)
end

---Tattoos of a (stored) appearance by key; malformed entries are ignored
function Validation.GetOwnedTattoos(appearance)
    local owned = {}
    local tattoos = type(appearance) == "table" and appearance.tattoos
    if type(tattoos) ~= "table" then
        return owned
    end
    for zone, zoneTattoos in pairs(tattoos) do
        if type(zoneTattoos) == "table" then
            for i = 1, #zoneTattoos do
                local tattoo = zoneTattoos[i]
                if type(tattoo) == "table" and type(tattoo.name) == "string" then
                    owned[getTattooKey(type(tattoo.zone) == "string" and tattoo.zone or zone, tattoo.name)] = tattoo
                end
            end
        end
    end
    return owned
end

-- Hair fades: with Config.AutomaticFade off the barber menu's Fade slider is a ZONE_HAIR tattoo of Config.Tattoos. It is
-- part of the hair (never paid per tattoo): one fade at most, taken from the submitted look where the hair may change.
local HAIR_FADE_ZONE = "ZONE_HAIR"

local function managesHairFades()
    return not Config.AutomaticFade and not Config.RCoreTattoosCompatibility
end

-- A pick for resolveTattoos accepting the first Config.Tattoos hair fade, else deferring to `fallback`
local function withHairFade(fallback)
    local taken = false
    return function(tattoo, key, configTattoo)
        if tattoo.zone == HAIR_FADE_ZONE and configTattoo and managesHairFades() then
            if taken then
                return
            end
            taken = true
            return configTattoo
        end
        if fallback then
            return fallback(tattoo, key, configTattoo)
        end
    end
end

-- Player saves: the tattoos the character owned before (stored copy) and those canAdd(key, configTattoo) accepts
-- (Config.Tattoos data); the client's hashes, collections and labels are never used. freeFade: a Config.Tattoos hair
-- fade is kept without payment (the hair may change in this save). With rcore_tattoos the tattoos are not ours: the
-- stored field is kept untouched.
local function resolvePlayerTattoos(submitted, stored, paidTattoos, freeTattoos, freeFade)
    if Config.RCoreTattoosCompatibility then
        return type(stored) == "table" and stored.tattoos or nil
    end
    local owned = Validation.GetOwnedTattoos(stored)
    local pick = function(_, key, configTattoo)
        if owned[key] then
            return configTattoo or owned[key]
        end
        if configTattoo and ((paidTattoos ~= nil and paidTattoos[key] ~= nil) or freeTattoos) then
            return configTattoo
        end
    end
    return resolveTattoos(submitted.tattoos, freeFade and withHairFade(pick) or pick)
end

-- Barber: the stored tattoos with the hair fade replaced by the submitted one (none when the client sent none)
local function mergeHairFade(storedTattoos, submittedTattoos)
    if not managesHairFades() or submittedTattoos == nil then
        return storedTattoos
    end
    local merged = {}
    if type(storedTattoos) == "table" then
        for zone, zoneTattoos in pairs(storedTattoos) do
            if zone ~= HAIR_FADE_ZONE then
                merged[zone] = zoneTattoos
            end
        end
    end
    local fade = resolveTattoos(submittedTattoos and { [HAIR_FADE_ZONE] = submittedTattoos[HAIR_FADE_ZONE] }, withHairFade())
    merged[HAIR_FADE_ZONE] = fade and fade[HAIR_FADE_ZONE] or {}
    return merged
end

-- Slots

local function indexSlots(slots, idKey)
    local byId = {}
    if type(slots) ~= "table" then
        return byId
    end
    for _, slot in pairs(slots) do
        local id = type(slot) == "table" and toInteger(slot[idKey])
        if id then
            byId[id] = slot
        end
    end
    return byId
end

-- Slots for which useSubmitted(id) is true come from the submitted list, the others stay as stored
local function mergeSlots(storedSlots, submittedSlots, idKey, ids, useSubmitted)
    local stored, submitted = indexSlots(storedSlots, idKey), indexSlots(submittedSlots, idKey)
    local merged = {}
    for i = 1, #ids do
        local id = ids[i]
        local slot
        if useSubmitted(id) then
            slot = submitted[id] or stored[id]
        else
            slot = stored[id]
        end
        if slot then
            merged[#merged + 1] = slot
        end
    end
    return merged
end

-- Components 0 (head) and 2 (hair) of the freemode peds belong to the face and the hair, not to the clothes
local function isClothingComponent(model, componentId)
    return not FREEMODE_MODELS[model] or (componentId ~= 0 and componentId ~= 2)
end

local function sameSlot(a, b)
    if a == nil or b == nil then
        return a == b
    end
    return a.drawable == b.drawable and a.texture == b.texture and a.collection == b.collection and a.localIndex == b.localIndex
end

---Clothing pieces that differ between two appearances: components (except the freemode head and hair) and props.
---The seam for clothing as items. Returns { { kind = "component"|"prop", id, previous = slot|nil, current = slot|nil }, ... }
function Validation.GetChangedPieces(previous, current)
    local changes = {}
    local model = type(current) == "table" and current.model
    local function compare(kind, idKey, ids, previousSlots, currentSlots)
        local before, after = indexSlots(previousSlots, idKey), indexSlots(currentSlots, idKey)
        for i = 1, #ids do
            local id = ids[i]
            if (kind == "prop" or isClothingComponent(model, id)) and not sameSlot(before[id], after[id]) then
                changes[#changes + 1] = { kind = kind, id = id, previous = before[id], current = after[id] }
            end
        end
    end
    previous = type(previous) == "table" and previous or {}
    current = type(current) == "table" and current or {}
    compare("component", "component_id", COMPONENT_IDS, previous.components, current.components)
    compare("prop", "prop_id", PROP_IDS, previous.props, current.props)
    return changes
end

-- Comparisons. Values come from the client or the database: missing numbers count as 0.

local function sameNumber(a, b, tolerance)
    return math.abs((tonumber(a) or 0) - (tonumber(b) or 0)) <= (tolerance or NUMBER_TOLERANCE)
end

local function sameNumbers(a, b, keys)
    a, b = type(a) == "table" and a or EMPTY, type(b) == "table" and b or EMPTY
    for i = 1, #keys do
        if not sameNumber(a[keys[i]], b[keys[i]]) then
            return false
        end
    end
    return true
end

local function sameHair(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then
        return a == b
    end
    return sameNumber(a.style, b.style) and sameNumber(a.texture, b.texture) and sameNumber(a.color, b.color)
        and sameNumber(a.highlight, b.highlight)
end

-- A missing overlay is what the client reads for an unset one (style and opacity 0)
local function sameOverlay(a, b)
    a, b = type(a) == "table" and a or EMPTY, type(b) == "table" and b or EMPTY
    return sameNumber(a.style, b.style) and sameNumber(a.color, b.color) and sameNumber(a.secondColor, b.secondColor)
        and sameNumber(a.opacity, b.opacity, OVERLAY_OPACITY_TOLERANCE)
end

-- Same drawable and texture (texture ignored for empty props)
local function sameWornSlots(aSlots, bSlots, idKey, ids, include)
    local a, b = indexSlots(aSlots, idKey), indexSlots(bSlots, idKey)
    for i = 1, #ids do
        local id = ids[i]
        if include(id) then
            local x, y = a[id] or EMPTY, b[id] or EMPTY
            local drawable = toInteger(x.drawable)
            if drawable ~= toInteger(y.drawable) or (drawable and drawable >= 0 and (toInteger(x.texture) or 0) ~= (toInteger(y.texture) or 0)) then
                return false
            end
        end
    end
    return true
end

-- Tattoo keys, without the hair fades the client manages itself with Config.AutomaticFade
local function getTattooKeySet(appearance)
    local keys = Validation.GetOwnedTattoos(appearance)
    if Config.AutomaticFade then
        for key in pairs(keys) do
            if key:find("^ZONE_HAIR:") then
                keys[key] = nil
            end
        end
    end
    return keys
end

local function sameKeySets(aKeys, bKeys)
    for key in pairs(aKeys) do
        if not bKeys[key] then
            return false
        end
    end
    for key in pairs(bKeys) do
        if not aKeys[key] then
            return false
        end
    end
    return true
end

local function sameTattoos(a, b)
    return sameKeySets(getTattooKeySet(a), getTattooKeySet(b))
end

local function getHairFadeKeys(appearance)
    local keys = {}
    for key in pairs(Validation.GetOwnedTattoos(appearance)) do
        if key:find("^ZONE_HAIR:") then
            keys[key] = true
        end
    end
    return keys
end

local SECTION_COMPARES = {
    model = function(a, b)
        return a.model == b.model
    end,
    clothes = function(a, b)
        local model = b.model
        return sameWornSlots(a.components, b.components, "component_id", COMPONENT_IDS, function(id)
            return isClothingComponent(model, id)
        end) and sameWornSlots(a.props, b.props, "prop_id", PROP_IDS, function()
            return true
        end)
    end,
    headBlend = function(a, b)
        return sameNumbers(a.headBlend, b.headBlend, HEAD_BLEND_KEYS)
    end,
    faceFeatures = function(a, b)
        return sameNumbers(a.faceFeatures, b.faceFeatures, FACE_FEATURES)
    end,
    headOverlays = function(a, b)
        local aOverlays = type(a.headOverlays) == "table" and a.headOverlays or EMPTY
        local bOverlays = type(b.headOverlays) == "table" and b.headOverlays or EMPTY
        for i = 1, #HEAD_OVERLAYS do
            if not sameOverlay(aOverlays[HEAD_OVERLAYS[i]], bOverlays[HEAD_OVERLAYS[i]]) then
                return false
            end
        end
        return true
    end,
    hair = function(a, b)
        return sameHair(a.hair, b.hair)
    end,
    eyeColor = function(a, b)
        return sameNumber(a.eyeColor, b.eyeColor)
    end,
    tattoos = function(a, b)
        return Config.RCoreTattoosCompatibility or sameTattoos(a, b)
    end,
    hairFade = function(a, b)
        return not managesHairFades() or sameKeySets(getHairFadeKeys(a), getHairFadeKeys(b))
    end
}

local ALL_SECTIONS = { "model", "clothes", "headBlend", "faceFeatures", "headOverlays", "hair", "eyeColor", "tattoos" }
-- Head blend, face, overlays, hair colours and tattoos only exist on the freemode peds
local NON_FREEMODE_SECTIONS = { "model", "clothes" }

-- Whether the stored result differs from the look the client submitted in the given sections, i.e. the server dropped
-- or refused part of it and the client has to re-apply the result
local function diverges(submitted, result, sections)
    if not FREEMODE_MODELS[result.model] or not FREEMODE_MODELS[submitted.model] then
        sections = NON_FREEMODE_SECTIONS
    end
    for i = 1, #sections do
        if not SECTION_COMPARES[sections[i]](submitted, result) then
            return true
        end
    end
    return false
end

-- Hair and makeup worn from saved outfits (Config.OutfitsIncludeHairAndMakeup)

-- The hair of the character's saved outfit matching `hair`, or nil
local function findOutfitHair(outfits, model, hair)
    for i = 1, #outfits do
        if outfits[i].model == model and type(outfits[i].hair) == "table" and sameHair(outfits[i].hair, hair) then
            return outfits[i].hair
        end
    end
end

local function isOutfitOverlay(outfits, model, name, overlay)
    for i = 1, #outfits do
        local outfitOverlays = outfits[i].headOverlays
        if outfits[i].model == model and type(outfitOverlays) == "table" and outfitOverlays[name] ~= nil
            and sameOverlay(outfitOverlays[name], overlay) then
            return true
        end
    end
    return false
end

local function mergeOutfitOverlays(storedOverlays, submittedOverlays, outfits, model)
    if type(storedOverlays) ~= "table" or not submittedOverlays then
        return storedOverlays
    end
    local merged = shallowCopy(storedOverlays)
    for i = 1, #Config.OutfitHeadOverlays do
        local name = Config.OutfitHeadOverlays[i]
        local overlay = submittedOverlays[name]
        if overlay and not sameOverlay(overlay, storedOverlays[name]) and isOutfitOverlay(outfits, model, name, overlay) then
            merged[name] = overlay
        end
    end
    return merged
end

-- Save rules

local SLOT_LISTS = { component = { "components", "component_id", 0 }, prop = { "props", "prop_id", -1 } }

-- Config.Blacklist / Config.Whitelist (and the store's own lists) hold for a changed client too: a changed piece or hair
-- the editor hides from the player goes back to what `baseline` wears in that slot. ownership: Config.ClothingItems decides
-- about the clothes instead (it gates what a shop sells). Changes `result`. May yield (Discord roles).
local function refuseHidden(src, result, baseline, storeIndex, ownership)
    local model = result.model
    if not FREEMODE_MODELS[model] then
        return
    end
    if type(baseline) ~= "table" or baseline.model ~= model then
        baseline = EMPTY
    end
    for _, change in ipairs(ownership and EMPTY or Validation.GetChangedPieces({ components = baseline.components, props = baseline.props }, result)) do
        local piece = ClothingItems.PieceFromSlot(model, change.kind, change.id, change.current)
        if piece and piece.drawable >= 0 and not ClothingItems.IsPieceAllowed(src, piece, storeIndex) then
            local listKey, idKey, none = table.unpack(SLOT_LISTS[change.kind])
            local slots = {}
            for _, slot in pairs(result[listKey]) do
                slots[#slots + 1] = toInteger(slot[idKey]) == change.id
                    and (change.previous or { [idKey] = change.id, drawable = none, texture = 0 }) or slot
            end
            result[listKey] = slots
        end
    end
    local hair = result.hair
    if type(hair) == "table" and not sameHair(hair, baseline.hair) and not ClothingItems.IsPieceAllowed(src,
        { model = model, kind = "component", id = 2, drawable = toInteger(hair.style), texture = toInteger(hair.texture) or 0 }, storeIndex) then
        result.hair = baseline.hair
    end
end

-- What a new character starts from (Config.InitialPlayerClothes): never refused, whatever the lists say
local function getInitialLook(model)
    local initial = Config.InitialPlayerClothes[model == "mp_f_freemode_01" and "Female" or "Male"]
    return { model = model, components = initial.Components, props = initial.Props, hair = initial.Hair }
end

-- Character creation (kind "creation") or an edit window ("edit"): the submitted look is kept whole, except the model
-- (freemode, the stored model or a permitted Config.Peds ped; creation without NewCharacterSections.Ped: freemode only)
-- and the tattoos (owned, paid this visit, or any Config.Tattoos entry when tattoos are free there).
local function resolveEditSave(src, submitted, stored, paidTattoos, kind)
    local isCreation = kind == "creation"
    if not isModelAllowed(src, submitted.model, stored, isCreation and not Config.NewCharacterSections.Ped) then
        return nil, "model_not_allowed"
    end
    local freeTattoos = not Config.ChargePerTattoo and (not isCreation or Config.NewCharacterSections.Tattoos)
    submitted.tattoos = resolvePlayerTattoos(submitted, stored, paidTattoos, freeTattoos, true)
    return submitted
end

-- Outside any window only clothes change: components (except the freemode head and hair) and props. The model must be the
-- stored one, or one the character has its own saved look for (per-model skins on qb-core, Qbox and ox_core: outfits of
-- another model). With Config.OutfitsIncludeHairAndMakeup, hair and Config.OutfitHeadOverlays may also take the values of
-- one of the character's saved outfits. Everything else comes from the stored appearance.
local function resolveClothingSave(src, citizenID, submitted, stored, outfits)
    local baseline = stored
    if submitted.model ~= stored.model then
        baseline = Framework.GetAppearance(citizenID, submitted.model)
        if type(baseline) ~= "table" or baseline.model ~= submitted.model then
            return nil, "model_not_allowed"
        end
    end
    local model = baseline.model
    local result = shallowCopy(baseline)
    local outfitHair
    if Config.OutfitsIncludeHairAndMakeup and FREEMODE_MODELS[model] and outfits then
        outfitHair = submitted.hair ~= nil and not sameHair(submitted.hair, baseline.hair)
            and sanitizeHair(findOutfitHair(outfits, model, submitted.hair)) or nil
        result.headOverlays = mergeOutfitOverlays(baseline.headOverlays, submitted.headOverlays, outfits, model)
    end
    result.components = mergeSlots(baseline.components, submitted.components, "component_id", COMPONENT_IDS, function(id)
        return isClothingComponent(model, id)
    end)
    if outfitHair then
        -- The outfit's own hair, component 2 and collection reference: nothing of the client's hair is kept
        result.hair = outfitHair
        local hairSlot = {
            component_id = 2,
            drawable = outfitHair.style,
            texture = outfitHair.texture,
            collection = outfitHair.collection,
            localIndex = outfitHair.localIndex,
            collectionDrawable = outfitHair.collectionDrawable
        }
        local components = {}
        for _, slot in ipairs(result.components) do
            if toInteger(slot.component_id) ~= 2 then
                components[#components + 1] = slot
            end
        end
        components[#components + 1] = hairSlot
        result.components = components
    end
    result.props = submitted.props
    refuseHidden(src, result, baseline, nil, ClothingItems.IsActive(model))
    return result
end

---Free saves (saveAppearance, esx_skin:save). context = { stored = active stored appearance, editWindow = boolean,
---paidTattoos = tattoo ledger keys or nil, outfits = the character's saved outfits or nil }.
---Blocking (may read the database, the inventory and Discord roles). With Config.ClothingItems, changed clothing outside
---creation and the ped menu must be owned or free (ClothingItems.Resolve); the plan is carried out by ClothingItems.Commit.
---@return table|nil appearance to store, string|nil err, boolean|nil diverged true when the stored look differs from the submitted one, table|nil clothingPlan
function Validation.ResolveFreeSave(src, citizenID, appearance, context)
    local submitted, err = sanitizeShape(appearance)
    if not submitted then
        return nil, err
    end
    local stored = context.stored
    local result
    if isNewCharacter(stored) or context.editWindow then
        result, err = resolveEditSave(src, submitted, stored, context.paidTattoos, isNewCharacter(stored) and "creation" or "edit")
        if result and isNewCharacter(stored) then
            refuseHidden(src, result, getInitialLook(result.model))
        end
    else
        result, err = resolveClothingSave(src, citizenID, submitted, stored, context.outfits)
    end
    if not result then
        return nil, err
    end
    local clothingPlan
    result, clothingPlan = ClothingItems.Resolve(src, citizenID, stored, result,
        isNewCharacter(stored) and "creation" or (context.editWindow and "edit" or "wardrobe"))
    result, err = checkSize(result)
    if not result then
        return nil, err
    end
    return result, nil, diverges(appearance, result, ALL_SECTIONS), clothingPlan
end

local function sameFreemodeModel(submitted, stored)
    return submitted.model == stored.model and FREEMODE_MODELS[stored.model] == true
end

-- Every paid shop starts from the stored appearance and takes only the sections its menu edits
-- (client/common.lua OpenBarberShop / OpenSurgeonShop / OpenTattooShop, client/client.lua OpenClothingShop)
local SHOP_MERGES = {}
-- The sections each shop takes from the client: a difference there means part of the purchase was refused
local SHOP_SECTIONS = {
    clothing = { "model", "clothes" },
    barber = { "hair", "headOverlays", "eyeColor", "hairFade" },
    surgeon = { "headBlend", "faceFeatures" },
    tattoo = { "tattoos" }
}

-- Components (except the freemode head and hair) and props; another model only with Config.EnablePedsInClothingShops
function SHOP_MERGES.clothing(src, submitted, stored)
    local result = shallowCopy(stored)
    if submitted.model ~= stored.model then
        if not Config.EnablePedsInClothingShops or not isModelAllowed(src, submitted.model, stored, false) then
            return nil, "model_not_allowed"
        end
        -- Another ped: every component belongs to the new model
        result.model = submitted.model
        result.components = submitted.components
    else
        result.components = mergeSlots(stored.components, submitted.components, "component_id", COMPONENT_IDS, function(id)
            return isClothingComponent(stored.model, id)
        end)
    end
    result.props = submitted.props
    return result
end

-- Hair (and component 2), every head overlay and the eye colour: the barber menu's section
function SHOP_MERGES.barber(_, submitted, stored)
    if not sameFreemodeModel(submitted, stored) then
        return nil, "model_not_allowed"
    end
    local result = shallowCopy(stored)
    result.hair = submitted.hair or stored.hair
    result.headOverlays = submitted.headOverlays or stored.headOverlays
    result.eyeColor = submitted.eyeColor or stored.eyeColor
    result.components = mergeSlots(stored.components, submitted.components, "component_id", COMPONENT_IDS, function(id)
        return id == 2
    end)
    result.tattoos = mergeHairFade(stored.tattoos, submitted.tattoos)
    return result
end

-- Head blend (heritage) and face features
function SHOP_MERGES.surgeon(_, submitted, stored)
    if not sameFreemodeModel(submitted, stored) then
        return nil, "model_not_allowed"
    end
    local result = shallowCopy(stored)
    result.headBlend = submitted.headBlend or stored.headBlend
    result.faceFeatures = submitted.faceFeatures or stored.faceFeatures
    return result
end

-- Tattoos: owned, paid this visit, or (shop price without Config.ChargePerTattoo) any Config.Tattoos entry
function SHOP_MERGES.tattoo(_, submitted, stored, paidTattoos)
    if not sameFreemodeModel(submitted, stored) then
        return nil, "model_not_allowed"
    end
    local result = shallowCopy(stored)
    result.tattoos = resolvePlayerTattoos(submitted, stored, paidTattoos, not Config.ChargePerTattoo)
    return result
end

---Paid shop saves (purchaseAppearance): the shop type's sections merged into the stored appearance. A character without a
---stored appearance is resolved like character creation. Blocking (may read Discord roles, the database and the inventory).
---With Config.ClothingItems, clothing shops price every changed piece (clothingPlan.price, ClothingItems.Resolve).
---storeIndex: the validated Config.Stores index (its blacklist / whitelist gate the pieces sold), or nil.
---@return table|nil appearance to store, string|nil err, boolean|nil diverged true when the shop's sections differ from the submitted ones, table|nil clothingPlan
function Validation.ResolvePurchase(src, appearance, shopType, stored, paidTattoos, storeIndex)
    local merge = SHOP_MERGES[shopType]
    if not merge then
        return nil, "invalid_shop"
    end
    local submitted, err = sanitizeShape(appearance)
    if not submitted then
        return nil, err
    end
    local result, sections
    if isNewCharacter(stored) then
        result, err = resolveEditSave(src, submitted, stored, paidTattoos, "creation")
        if result then
            refuseHidden(src, result, getInitialLook(result.model), storeIndex)
        end
        sections = ALL_SECTIONS
    else
        result, err = merge(src, submitted, stored, paidTattoos)
        if result then
            refuseHidden(src, result, stored, storeIndex, ClothingItems.IsActive(result.model))
        end
        sections = SHOP_SECTIONS[shopType]
    end
    if not result then
        return nil, err
    end
    local clothingPlan
    if shopType == "clothing" or isNewCharacter(stored) then
        result, clothingPlan = ClothingItems.Resolve(src, Framework.GetPlayerID(src), stored, result,
            isNewCharacter(stored) and "creation" or "shop", { storeIndex = storeIndex })
    end
    result, err = checkSize(result)
    if not result then
        return nil, err
    end
    return result, nil, diverges(appearance, result, sections), clothingPlan
end

Validation.ToInteger = toInteger
Validation.ToIndex = toIndex
Validation.SanitizeHair = sanitizeHair
Validation.SanitizeComponents = sanitizeComponents
Validation.SanitizeProps = sanitizeProps
