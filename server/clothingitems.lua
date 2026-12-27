-- Clothing as inventory items (Config.ClothingItems; README "Clothing items").
-- A piece is one drawable + texture of a component or prop of a ped model (plus its addon collection reference). Every
-- piece is the same item (Config.ClothingItems.item) with server-written metadata. Pieces in the inventory are items;
-- worn pieces are on the ped: player_worn_clothing records, per character and model, which worn pieces are owned items.
-- Shops sell pieces (Validation.ResolvePurchase), free saves keep only owned or free pieces (Validation.ResolveFreeSave),
-- using an item wears it and taking a piece off puts it back. Whatever an owned piece is replaced with, the replaced
-- piece goes back to the inventory, so a piece is either worn or in the inventory, never both.
ClothingItems = {}

local settings = Config.ClothingItems
local inventory = settings.enabled and Inventory.GetWithMetadata("Config.ClothingItems")
-- Replicated to the clients: their item features (clothing items, packing outfits) need item metadata, so they only
-- show while a supported inventory that stores it runs
local itemInventory = (settings.enabled or Config.OutfitBag.enabled) and Inventory.Get()
GlobalState["illenium-appearance:inventory"] = itemInventory ~= false and itemInventory.metadata ~= false

local FREEMODE_MODELS = { mp_m_freemode_01 = true, mp_f_freemode_01 = true }
local VALID_PROP_IDS = { [0] = true, [1] = true, [2] = true, [6] = true, [7] = true }
local SLOT_IDS = { component = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 }, prop = { 0, 1, 2, 6, 7 } }
local ID_KEYS = { component = "component_id", prop = "prop_id" }
local LIST_KEYS = { component = "components", prop = "props" }
local MAX_NAME_LENGTH = 64

local toInteger, toIndex = Validation.ToInteger, Validation.ToIndex

---Whether saves of this model go through clothing ownership: the feature is on, an inventory was found and
---Config.ClothingItems.freePieces lists the model
function ClothingItems.IsActive(model)
    return inventory and type(model) == "string" and settings.freePieces[model] ~= nil or false
end

local function notify(src, key, notifyType, ...)
    lib.notify(src, {
        title = _L(("clothingItems.%s.title"):format(key)),
        description = string.format(_L(("clothingItems.%s.description"):format(key)), ...),
        type = notifyType,
        position = Config.NotifyOptions.position
    })
end

-- Pieces

local function slotKey(kind, id)
    return kind .. ":" .. id
end

-- Components 0 (head) and 2 (hair) of the freemode peds are not clothing
local function isClothingSlot(model, kind, id)
    if kind == "prop" then
        return VALID_PROP_IDS[id] == true
    end
    return kind == "component" and id >= 0 and id <= 11 and (not FREEMODE_MODELS[model] or (id ~= 0 and id ~= 2))
end

-- Printable ASCII without quotes / backslashes, like the appearance's collection names (server/validation.lua)
local function isCollectionName(value)
    return type(value) == "string" and #value <= MAX_NAME_LENGTH and not value:find("[^\32-\126]") and not value:find("[\"\\]")
end

-- The piece an appearance slot holds, nil for a missing slot. The collection reference is kept only while it belongs to
-- the slot's drawable (collectionDrawable), exactly as the client uses it.
local function pieceFromSlot(model, kind, id, slot)
    if type(slot) ~= "table" then
        return
    end
    local drawable = toIndex(slot.drawable)
    if not drawable then
        return
    end
    local piece = { model = model, kind = kind, id = id, drawable = drawable, texture = drawable >= 0 and toIndex(slot.texture) or 0 }
    local localIndex = toInteger(slot.localIndex)
    if drawable >= 0 and isCollectionName(slot.collection) and localIndex and localIndex >= 0 and toInteger(slot.collectionDrawable) == drawable then
        piece.collection, piece.localIndex = slot.collection, localIndex
    end
    return piece
end

local function slotFromPiece(piece)
    return {
        [ID_KEYS[piece.kind]] = piece.id,
        drawable = piece.drawable,
        texture = piece.texture,
        collection = piece.collection,
        localIndex = piece.localIndex,
        collectionDrawable = piece.collection and piece.drawable or nil
    }
end

-- Wear and tear (Config.ClothingItems.wear): 100 = new, 0 = worn out; nil reads as new
local function toCondition(value)
    value = tonumber(value)
    if not value or value ~= value then
        return
    end
    return math.max(0, math.min(100, math.floor(value * 10 + 0.5) / 10))
end

-- Item metadata, also the stored form of worn / pending pieces. Never taken from a client.
local function pieceFromMetadata(metadata)
    if type(metadata) ~= "table" or type(metadata.model) ~= "string" or #metadata.model > MAX_NAME_LENGTH then
        return
    end
    local kind, id = metadata.kind, toInteger(metadata.slotId)
    if not ID_KEYS[kind] or not id or not isClothingSlot(metadata.model, kind, id) then
        return
    end
    local piece = pieceFromSlot(metadata.model, kind, id, {
        drawable = metadata.drawable,
        texture = metadata.texture,
        collection = metadata.collection,
        localIndex = metadata.localIndex,
        collectionDrawable = metadata.drawable
    })
    if piece then
        -- `durability` is what ox_inventory draws as a condition bar; stored records use the same key
        local condition = toCondition(metadata.durability)
        piece.condition = condition ~= 100 and condition or nil
    end
    return piece and piece.drawable >= 0 and piece or nil
end

local function encodePiece(piece)
    return {
        model = piece.model,
        kind = piece.kind,
        slotId = piece.id,
        drawable = piece.drawable,
        texture = piece.texture,
        collection = piece.collection,
        localIndex = piece.localIndex,
        durability = piece.condition
    }
end

-- Addon pieces compare by collection while both sides have one (global drawable indices shift between clients)
local function samePiece(a, b)
    if a == nil or b == nil then
        return a == b
    end
    if a.kind ~= b.kind or a.id ~= b.id or a.texture ~= b.texture then
        return false
    end
    if a.collection and b.collection then
        return a.collection == b.collection and a.localIndex == b.localIndex
    end
    return a.drawable == b.drawable
end

local function getPieceLabel(piece)
    local name = _L(("clothingItems.slots.%s_%d"):format(piece.kind, piece.id))
    local number = piece.collection and piece.localIndex or piece.drawable
    local written = Pieces.Find(piece)
    local label = written and written.name and (piece.texture > 0 and ("%s (%d)"):format(written.name, piece.texture) or written.name)
        or piece.texture > 0 and ("%s #%d (%d)"):format(name, number, piece.texture) or ("%s #%d"):format(name, number)
    if piece.condition == 0 then
        label = string.format(_L("clothingItems.wornOut"), label)
    end
    return label
end

-- Garment images for items (Config.ClothingItems.itemImages): the capture manifest as it was at resource start. An image
-- published to the media host (Config.Thumbnails.publish mode "http"; data/thumbnails.json, read again after every
-- publish batch) is used by its URL, else its nui:// URL in the companion resource while that is started; no image otherwise.
local imageIndexes, imageFormat
local publishedUrls -- Thumbnails.PackUrls; nil = not read yet, false = none
local publishing = Thumbnails.PublishTarget((Thumbnails.PublishConfig(Config.Thumbnails.publish, GetConvar))) ~= nil
if settings.itemImages then
    local manifest = Thumbnails.Decode(LoadResourceFile(GetCurrentResourceName(), Thumbnails.MANIFEST_FILE))
    if manifest then
        imageIndexes = { male = Thumbnails.Index(manifest, "male"), female = Thumbnails.Index(manifest, "female") }
        imageFormat = type(manifest.format) == "string" and manifest.format or "png"
    end
end

-- URL of the piece's garment image, published or nui:// (ox_inventory shows metadata.imageurl instead of the item's icon), or nil
local function getPieceImage(piece)
    if not imageIndexes then
        return
    end
    if publishing and publishedUrls == nil then
        publishedUrls = Thumbnails.PackUrls(Thumbnails.DecodePublished(LoadResourceFile(GetCurrentResourceName(), Thumbnails.PUBLISHED_FILE))) or false
    end
    local companion = GetResourceState(Thumbnails.COMPANION) == "started" and Thumbnails.COMPANION or nil
    return Thumbnails.GarmentUrl(companion, imageIndexes, imageFormat, piece, publishedUrls or nil)
end

AddEventHandler("illenium-appearance:thumbnails:published", function()
    publishedUrls = nil
end)

local function toItemMetadata(piece)
    local metadata = encodePiece(piece)
    if metadata.durability then
        metadata.durability = math.floor(metadata.durability)
    end
    metadata.imageurl = getPieceImage(piece)
    metadata.label = getPieceLabel(piece)
    if piece.model == "mp_m_freemode_01" then
        metadata.description = _L("clothingItems.fitsMale")
    elseif piece.model == "mp_f_freemode_01" then
        metadata.description = _L("clothingItems.fitsFemale")
    else
        metadata.description = string.format(_L("clothingItems.fitsModel"), piece.model)
    end
    return metadata
end

-- Free pieces (Config.ClothingItems.freePieces)

local function getSlotRule(model, kind, id)
    local rules = settings.freePieces[model]
    local slots = rules and rules[LIST_KEYS[kind]]
    return slots and slots[id]
end

-- "slot" when every piece of the slot is free (no prop, [id] = true), "drawable" when the drawable is listed, else false
local function isFree(piece)
    if piece.kind == "prop" and piece.drawable < 0 then
        return "slot"
    end
    local rule = getSlotRule(piece.model, piece.kind, piece.id)
    if rule == true then
        return "slot"
    end
    if type(rule) == "table" then
        for i = 1, #rule do
            if rule[i] == piece.drawable then
                return "drawable"
            end
        end
    end
    return false
end

-- Config.Blacklist / Config.Whitelist and the store's own lists, as the client applies them (game/customization.lua
-- getBlacklistSettings): pieces the editor hides cannot be bought. Freemode peds only. May yield (Discord roles).
local GATE_GENDERS = { mp_m_freemode_01 = "male", mp_f_freemode_01 = "female" }
local GATE_GROUPS = { component = "components", prop = "props" }
local GATE_SLOTS = {
    component = { [1] = "masks", [3] = "upperBody", [4] = "lowerBody", [5] = "bags", [6] = "shoes", [7] = "scarfAndChains", [8] = "shirts", [9] = "bodyArmor", [10] = "decals", [11] = "jackets" },
    prop = { [0] = "hats", [1] = "glasses", [2] = "ear", [6] = "watches", [7] = "bracelets" }
}

local function isGated(entry)
    return entry.jobs or entry.gangs or entry.aces or entry.citizenids or entry.discordRoles
end

local function listHas(list, value)
    for i = 1, #list do
        if list[i] == value then
            return true
        end
    end
    return false
end

local function getGateEntries(lists, piece)
    local gender, slot = GATE_GENDERS[piece.model], GATE_SLOTS[piece.kind][piece.id]
    if type(lists) == "table" and gender and piece.kind == "component" and piece.id == 2 then
        return type(lists[gender]) == "table" and type(lists[gender].hair) == "table" and lists[gender].hair or nil
    end
    local group = type(lists) == "table" and gender and slot and lists[gender] and lists[gender][GATE_GROUPS[piece.kind]]
    local entries = type(group) == "table" and group[slot]
    return type(entries) == "table" and entries or nil
end

-- Blacklist entries hide their drawables (or with textures only those textures) unless the player passes a gate
local function isBlacklisted(src, entries, piece)
    for i = 1, #entries do
        local entry = entries[i]
        if type(entry.drawables) == "table" and listHas(entry.drawables, piece.drawable)
            and (type(entry.textures) ~= "table" or #entry.textures == 0 or listHas(entry.textures, piece.texture))
            and not (isGated(entry) and IsEntryAllowedForPlayer(src, entry)) then
            return true
        end
    end
    return false
end

-- Whitelist entries that apply to the player restrict the slot to their drawables (and textures)
local function isOutsideWhitelist(src, entries, piece)
    local applies, allowed = false, false
    for i = 1, #entries do
        local entry = entries[i]
        if type(entry.drawables) == "table" and #entry.drawables > 0 and IsEntryAllowedForPlayer(src, entry) then
            applies = true
            if listHas(entry.drawables, piece.drawable)
                and (type(entry.textures) ~= "table" or #entry.textures == 0 or listHas(entry.textures, piece.texture)) then
                allowed = true
            end
        end
    end
    return applies and not allowed
end

local function isPieceAllowed(src, piece, storeIndex)
    local store = storeIndex and Config.Stores[storeIndex]
    local lists = { { Config.Blacklist, Config.Whitelist } }
    if store then
        lists[2] = { store.blacklist, store.whitelist }
    end
    if store and Stock.IsHidden(store, piece) then
        return false
    end
    local written = Pieces.Find(piece)
    if written and isGated(written) and not IsEntryAllowedForPlayer(src, written) then
        return false
    end
    for i = 1, #lists do
        local blacklist, whitelist = getGateEntries(lists[i][1], piece), getGateEntries(lists[i][2], piece)
        if (blacklist and isBlacklisted(src, blacklist, piece)) or (whitelist and isOutsideWhitelist(src, whitelist, piece)) then
            return false
        end
    end
    return true
end

-- What taking the piece of a slot off puts on: no prop, or the last free drawable of the slot; nil when there is none
local function getTakeOffPiece(model, kind, id)
    if kind == "prop" then
        return { model = model, kind = kind, id = id, drawable = -1, texture = 0 }
    end
    local rule = getSlotRule(model, kind, id)
    if type(rule) == "table" and #rule > 0 then
        return { model = model, kind = kind, id = id, drawable = rule[#rule], texture = 0 }
    end
end

-- Appearance slot lists

local function findSlot(appearance, kind, id)
    local slots = type(appearance) == "table" and appearance[LIST_KEYS[kind]]
    for _, slot in pairs(type(slots) == "table" and slots or {}) do
        if type(slot) == "table" and toInteger(slot[ID_KEYS[kind]]) == id then
            return slot
        end
    end
end

-- Replaces (or with slot nil: removes) the entry of one slot in a copied list of `appearance`
local function setSlot(appearance, kind, id, slot)
    local listKey, idKey = LIST_KEYS[kind], ID_KEYS[kind]
    local list = {}
    local replaced = false
    for _, entry in pairs(type(appearance[listKey]) == "table" and appearance[listKey] or {}) do
        if type(entry) == "table" and toInteger(entry[idKey]) == id then
            if slot and not replaced then
                list[#list + 1] = slot
                replaced = true
            end
        else
            list[#list + 1] = entry
        end
    end
    if slot and not replaced then
        list[#list + 1] = slot
    end
    appearance[listKey] = list
end

local function copyAppearance(appearance)
    local copy = {}
    for key, value in pairs(appearance) do
        copy[key] = value
    end
    return copy
end

-- Worn state per character and model: { worn = { [kind:id] = piece }, pending = { piece, ... } }.
-- Only read and written inside Validation.RunInOrder(citizenID), like the appearance itself.

local states = {} -- [citizenID] = { [model] = state }
local citizenBySource = {} -- [src] = citizenID whose states are cached, cleared when the player leaves

-- A character without a stored appearance starts without worn records: rows left by a deleted character whose
-- identifier was reused (ESX multicharacter slots) must not hand its pieces out again
local function resetCharacter(citizenID)
    states[citizenID] = nil
    Database.WornClothing.DeleteByCitizenID(citizenID)
end

-- Returns whether it was stored (oxmysql throws on query errors); the cached state stays right either way and the next
-- change writes it again
local function writeState(citizenID, model, state)
    local worn, pending = {}, {}
    for key, piece in pairs(state.worn) do
        worn[key] = encodePiece(piece)
    end
    for i = 1, #state.pending do
        pending[i] = encodePiece(state.pending[i])
    end
    local ok, err = pcall(Database.WornClothing.Set, citizenID, model, json.encode(worn), #pending > 0 and json.encode(pending) or nil)
    if not ok then
        print(("^1[illenium-appearance] Failed to store the worn clothing of character %s: %s^0"):format(citizenID, tostring(err)))
    end
    return ok
end

---Stores the look of a committed plan (nil: a model without clothing items); false when it or the worn records could not
---be stored: Rollback then
function ClothingItems.SaveLook(plan, appearance, citizenID)
    return not (plan and plan.unsaved) and Framework.SaveAppearance(appearance, citizenID)
end

local function decodeColumn(value)
    local ok, decoded = pcall(json.decode, value or "")
    return ok and type(decoded) == "table" and decoded or {}
end

-- The state of a model; `appearance` is the character's stored appearance of that model, or nil when it has none.
-- Owned pieces the stored look no longer wears (another resource or an admin save replaced them) become pending
-- returns, so the stored look and the worn records always agree.
local function loadState(src, citizenID, model, appearance)
    citizenBySource[src] = citizenID
    local byModel = states[citizenID] or {}
    states[citizenID] = byModel
    local state = byModel[model]
    if not state then
        local row = Database.WornClothing.Get(citizenID, model)
        state = byModel[model]
        if state then
            -- Loaded by a reader while the query yielded
            return state
        end
        state = { worn = {}, pending = {} }
        if row then
            for key, data in pairs(decodeColumn(row.pieces)) do
                local piece = pieceFromMetadata(data)
                if piece and piece.model == model and slotKey(piece.kind, piece.id) == key then
                    state.worn[key] = piece
                end
            end
            for _, data in ipairs(decodeColumn(row.pending)) do
                local piece = pieceFromMetadata(data)
                if piece then
                    state.pending[#state.pending + 1] = piece
                end
            end
        elseif appearance and settings.ownExistingClothes then
            -- First time this character is seen with clothing items: it owns what it wears
            for kind, ids in pairs(SLOT_IDS) do
                for i = 1, #ids do
                    local piece = isClothingSlot(model, kind, ids[i]) and pieceFromSlot(model, kind, ids[i], findSlot(appearance, kind, ids[i]))
                    if piece and piece.drawable >= 0 and not isFree(piece) then
                        state.worn[slotKey(kind, ids[i])] = piece
                    end
                end
            end
        end
        byModel[model] = state
        if not row then
            writeState(citizenID, model, state)
        end
    end
    if appearance then
        local changed = false
        for key, piece in pairs(state.worn) do
            if not samePiece(piece, pieceFromSlot(model, piece.kind, piece.id, findSlot(appearance, piece.kind, piece.id))) then
                state.worn[key] = nil
                state.pending[#state.pending + 1] = piece
                changed = true
            end
        end
        if changed then
            writeState(citizenID, model, state)
        end
    end
    return state
end

AddEventHandler("playerDropped", function()
    local citizenID = citizenBySource[source]
    citizenBySource[source] = nil
    if citizenID then
        states[citizenID] = nil
    end
end)

-- Inventory

-- The player's clothing items: { { piece, ref, count }, ... }; items with unusable metadata are ignored
local function getStacks(src)
    local stacks = {}
    for _, stack in ipairs(inventory.GetItems(src, settings.item) or {}) do
        local piece = pieceFromMetadata(stack.metadata)
        local count = toInteger(stack.count) or 0
        if piece and count > 0 then
            stacks[#stacks + 1] = { piece = piece, ref = stack.ref, count = count }
        end
    end
    return stacks
end

-- A stack holding `piece` with a copy not yet claimed by this plan; `preferredRef` (the slot of a used item) first
local function claimStack(stacks, claimed, piece, preferredRef)
    local found
    for i = 1, #stacks do
        local stack = stacks[i]
        if stack.piece.model == piece.model and samePiece(stack.piece, piece) and (claimed[stack] or 0) < stack.count then
            if stack.ref == preferredRef then
                found = stack
                break
            end
            found = found or stack
        end
    end
    if found then
        claimed[found] = (claimed[found] or 0) + 1
    end
    return found
end

-- Takes the item a plan claimed, found again by its piece: charging may yield, and by then the player can have put
-- another item in that slot. Returns the piece taken, nil when it is gone.
local function takeItem(src, entry)
    local stack = claimStack(getStacks(src), {}, entry.piece, entry.ref)
    return stack and inventory.RemoveItem(src, settings.item, 1, stack.ref) and stack.piece or nil
end

local function getPrice(piece, storeIndex)
    return Pricing.GetPiecePrice(piece, storeIndex and Config.Stores[storeIndex], Prices.GetOverrides())
end

-- Plans

---Ownership rules of a save. Every changed clothing slot needs a free piece, an item from the inventory (taken out),
---a purchase (mode "shop", gated by the blacklists / whitelists) or nothing (modes "creation" and "edit": character
---creation and the ped menu stay free; creation pieces become owned with Config.ClothingItems.grantOnCreation). In mode
---"trusted" (exports) a slot without an item is worn unowned; in mode "wardrobe" (any other save) it keeps the stored
---piece. `stored`: the character's active stored appearance (nil for a new one). opts: { preferredRef = slot of a used
---item, storeIndex = validated Config.Stores index of a shop }.
---Free pieces are stored without their collection reference (free drawables are global indexes); unchanged and taken
---pieces keep the stored slot's or the item's own reference, never the client's.
---Blocking (database and inventory reads); call inside Validation.RunInOrder.
---@return table appearance a copy with the refused slots reverted (the input when the model has no clothing items)
---@return table|nil plan for Commit / Finish; plan.price is what the pieces cost
function ClothingItems.Resolve(src, citizenID, stored, appearance, mode, opts)
    local model = appearance.model
    if inventory and citizenID and mode == "creation" and Validation.IsNewCharacter(stored) then
        resetCharacter(citizenID)
    end
    if not citizenID or not ClothingItems.IsActive(model) then
        return appearance
    end
    opts = opts or {}
    local previous = stored
    if type(previous) ~= "table" or previous.model ~= model then
        previous = not Validation.IsNewCharacter(stored) and Framework.GetAppearance(citizenID, model) or nil
        if type(previous) ~= "table" or previous.model ~= model then
            previous = nil
        end
    end

    local state = loadState(src, citizenID, model, previous)
    local result = copyAppearance(appearance)
    local plan = { citizenID = citizenID, model = model, mode = mode, state = state, changes = {}, missing = {}, blocked = {}, price = 0 }
    local stacks, claimed = nil, {}
    for _, change in ipairs(Validation.GetChangedPieces(previous, appearance)) do
        local before = pieceFromSlot(model, change.kind, change.id, change.previous)
        local after = pieceFromSlot(model, change.kind, change.id, change.current)
        if samePiece(before, after) then
            -- Same piece under another reference: the stored slot stays (a forged reference would swap the piece)
            setSlot(result, change.kind, change.id, change.previous)
        else
            local key = slotKey(change.kind, change.id)
            local entry = { key = key, kind = change.kind, id = change.id, piece = after, previousSlot = change.previous, returned = state.worn[key] }
            local free = not after or isFree(after)
            if free then
                entry.source = "free"
                if free == "drawable" then
                    setSlot(result, change.kind, change.id, { [ID_KEYS[change.kind]] = change.id, drawable = after.drawable, texture = after.texture })
                end
            elseif mode == "creation" then
                entry.source = settings.grantOnCreation and "grant" or "unowned"
            elseif mode == "edit" then
                entry.source = "unowned"
            else
                stacks = stacks or getStacks(src)
                local stack = claimStack(stacks, claimed, after, opts.preferredRef)
                if stack then
                    -- The worn record and the stored slot keep the item's own identity, so taking it off gives back the same item
                    entry.source, entry.ref, entry.piece = "take", stack.ref, stack.piece
                    setSlot(result, change.kind, change.id, slotFromPiece(stack.piece))
                elseif mode == "shop" then
                    if isPieceAllowed(src, after, opts.storeIndex) then
                        entry.source, entry.price = "buy", getPrice(after, opts.storeIndex)
                        plan.price = plan.price + entry.price
                    else
                        entry.blocked = true
                    end
                elseif mode == "trusted" then
                    entry.source = "unowned"
                end
            end
            if entry.source then
                plan.changes[#plan.changes + 1] = entry
            else
                local refused = entry.blocked and plan.blocked or plan.missing
                refused[#refused + 1] = after
                setSlot(result, change.kind, change.id, change.previous)
            end
        end
    end
    return result, plan
end

---Whether Finish tells the player about refused pieces (the save correction can then stay quiet)
function ClothingItems.HasNotice(plan)
    return #plan.missing > 0 or #plan.blocked > 0
end

---Carries out a plan inside the same ordered save, after any charge: takes the items out of the inventory and records the
---owned worn pieces; replaced owned pieces become pending returns (handed out by Finish). A take whose item is gone
---meanwhile reverts that slot in `appearance`. Blocking.
---@return boolean reverted true when `appearance` changed (the client must be corrected)
function ClothingItems.Commit(src, plan, appearance)
    local state = plan.state
    local reverted = false
    -- What Rollback puts back when the appearance cannot be stored
    local worn, pending = {}, {}
    for key, piece in pairs(state.worn) do
        worn[key] = piece
    end
    for i = 1, #state.pending do
        pending[i] = state.pending[i]
    end
    plan.snapshot = { worn = worn, pending = pending }
    for _, entry in ipairs(plan.changes) do
        local took = entry.source == "take" and takeItem(src, entry)
        if entry.source == "take" and not took and plan.mode == "trusted" then
            -- A trusted look is stored whole: the piece is worn unowned
            entry.source = "unowned"
        end
        if entry.source ~= "take" or took then
            entry.taken = took and true or nil
            entry.piece = took or entry.piece
            -- Worn-out pieces are thrown away instead of returned when the server is set to (Config.ClothingItems.wear)
            if entry.returned and not (settings.wear.destroyWornOut and entry.returned.condition == 0) then
                state.pending[#state.pending + 1] = entry.returned
            end
            local owned = entry.source == "take" or entry.source == "buy" or entry.source == "grant"
            state.worn[entry.key] = owned and entry.piece or nil
        else
            entry.failed = true
            plan.missing[#plan.missing + 1] = entry.piece
            setSlot(appearance, entry.kind, entry.id, entry.previousSlot)
            reverted = true
        end
    end
    plan.unsaved = not writeState(plan.citizenID, plan.model, state)
    return reverted
end

---Undoes a committed plan whose appearance could not be stored: the worn records go back to before Commit and the
---items it took out return to the inventory (or, when it is full, become pending returns). Blocking.
function ClothingItems.Rollback(src, plan)
    local state, snapshot = plan.state, plan.snapshot
    if not snapshot then
        return
    end
    state.worn, state.pending = snapshot.worn, snapshot.pending
    for _, entry in ipairs(plan.changes) do
        if entry.taken and not inventory.AddItem(src, settings.item, 1, toItemMetadata(entry.piece)) then
            state.pending[#state.pending + 1] = entry.piece
        end
    end
    plan.snapshot = nil
    writeState(plan.citizenID, plan.model, state)
end

-- Hands pending returns of every cached model to the inventory; what does not fit stays pending (next load / save)
local function deliver(src, citizenID)
    local undelivered = 0
    for model, state in pairs(states[citizenID] or {}) do
        if #state.pending > 0 then
            local kept = {}
            for i = 1, #state.pending do
                if not inventory.AddItem(src, settings.item, 1, toItemMetadata(state.pending[i])) then
                    kept[#kept + 1] = state.pending[i]
                end
            end
            if #kept < #state.pending then
                state.pending = kept
                writeState(citizenID, model, state)
            end
            undelivered = undelivered + #kept
        end
    end
    if undelivered > 0 then
        notify(src, "inventoryFull", "error", undelivered)
    end
end

local function getMissingLabels(pieces)
    local labels = {}
    for i = 1, #pieces do
        labels[i] = getPieceLabel(pieces[i])
    end
    return table.concat(labels, ", ")
end

---After the appearance is stored: returns replaced pieces to the inventory and tells the player which pieces were kept
---off because they are not owned
function ClothingItems.Finish(src, plan)
    deliver(src, plan.citizenID)
    if #plan.changes > 0 then
        -- Server-local: inventories with a paper doll refresh the worn pieces
        TriggerEvent("illenium-appearance:clothingChanged", src)
    end
    if #plan.missing > 0 then
        notify(src, "missing", "error", getMissingLabels(plan.missing))
    end
    if #plan.blocked > 0 then
        notify(src, "blocked", "error", getMissingLabels(plan.blocked))
    end
end

---Whether a piece never needs an item: "slot", "drawable" or false (Config.ClothingItems.freePieces; props off)
ClothingItems.IsFreePiece = isFree
ClothingItems.PieceFromSlot = pieceFromSlot
---Whether the player may pick the piece (hair: component 2) by the global lists and those of the store
ClothingItems.IsPieceAllowed = isPieceAllowed
ClothingItems.GetPieceLabel = getPieceLabel

---Cart lines of a resolved (not committed) shop plan: { kind, id, drawable, texture, label, price, status } with status
---"free", "owned" (taken from the inventory), "buy", "missing" (wardrobe: not owned) or "blocked" (not sold to the player)
function ClothingItems.Lines(plan)
    local lines = {}
    local function add(piece, kind, id, status, price)
        lines[#lines + 1] = {
            kind = kind,
            id = id,
            drawable = piece and piece.drawable or -1,
            texture = piece and piece.texture or 0,
            label = piece and piece.drawable >= 0 and getPieceLabel(piece) or _L(("clothingItems.slots.%s_%d"):format(kind, id)),
            price = price or 0,
            status = status
        }
    end
    local statuses = { free = "free", take = "owned", buy = "buy", grant = "free", unowned = "free" }
    for _, entry in ipairs(plan.changes) do
        add(entry.piece, entry.kind, entry.id, statuses[entry.source], entry.price)
    end
    for _, piece in ipairs(plan.missing) do
        add(piece, piece.kind, piece.id, "missing")
    end
    for _, piece in ipairs(plan.blocked) do
        add(piece, piece.kind, piece.id, "blocked")
    end
    return lines
end

---Item metadata of what a committed plan bought, took from the inventory and gave back (shopPurchased)
function ClothingItems.Summary(plan)
    local summary = { bought = {}, taken = {}, returned = {}, price = plan.price }
    for _, entry in ipairs(plan.changes) do
        if not entry.failed then
            if entry.source == "buy" then
                summary.bought[#summary.bought + 1] = toItemMetadata(entry.piece)
            elseif entry.source == "take" then
                summary.taken[#summary.taken + 1] = toItemMetadata(entry.piece)
            end
            if entry.returned then
                summary.returned[#summary.returned + 1] = toItemMetadata(entry.returned)
            end
        end
    end
    return summary
end

-- What the editor and the clothing menu show: the owned pieces of the active model, worn and in the inventory, as
-- appearance slots ({ kind, slot, label, count, worn }); nil when the model has no clothing items. Registered without
-- an inventory too, so the client's await gets nil instead of an unknown callback.
lib.callback.register("illenium-appearance:server:getClothingItems", function(source, model)
    local citizenID = Framework.GetPlayerID(source)
    if not citizenID or not ClothingItems.IsActive(model) then
        return
    end
    return Validation.RunInOrder(citizenID, function()
        local stored = Framework.GetAppearance(citizenID, model)
        if type(stored) ~= "table" or stored.model ~= model then
            stored = nil
        end
        local state = loadState(source, citizenID, model, stored)
        local owned = {}
        for _, piece in pairs(state.worn) do
            owned[#owned + 1] = { kind = piece.kind, slot = slotFromPiece(piece), label = getPieceLabel(piece), count = 0, worn = true, condition = piece.condition }
        end
        for _, stack in ipairs(getStacks(source)) do
            if stack.piece.model == model then
                owned[#owned + 1] = { kind = stack.piece.kind, slot = slotFromPiece(stack.piece), label = getPieceLabel(stack.piece), count = stack.count, worn = false, condition = stack.piece.condition }
            end
        end
        return owned
    end)
end)

-- The character's active model, set whenever its stored look is read for a clothing change (wear and tear only ages the
-- pieces of the look the character wears)
local activeModels = {} -- [citizenID] = model

AddEventHandler("playerDropped", function()
    local citizenID = citizenBySource[source]
    if citizenID then
        activeModels[citizenID] = nil
    end
end)

local function sortPieces(list)
    table.sort(list, function(a, b)
        if a.kind ~= b.kind then
            return a.kind < b.kind
        end
        return a.id < b.id
    end)
    return list
end

---Server export getWornClothing(source): the owned pieces the character wears on its active model, for inventories
---(paper doll) and other resources: { { kind, id, label, metadata = item metadata, state = "owned", condition }, ... }.
---Empty while clothing items are off, without a character or for a model without clothing items. Blocking.
exports("getWornClothing", function(src)
    local citizenID = inventory and Framework.GetPlayerID(src)
    if not citizenID then
        return {}
    end
    return Validation.RunInOrder(citizenID, function()
        local stored = Framework.GetAppearance(citizenID)
        if Validation.IsNewCharacter(stored) or not ClothingItems.IsActive(stored.model) then
            return {}
        end
        activeModels[citizenID] = stored.model
        local state = loadState(src, citizenID, stored.model, stored)
        local list = {}
        for _, piece in pairs(state.worn) do
            list[#list + 1] = {
                kind = piece.kind,
                id = piece.id,
                label = getPieceLabel(piece),
                metadata = toItemMetadata(piece),
                state = "owned",
                condition = piece.condition or 100
            }
        end
        return sortPieces(list)
    end)
end)

---Server export clothingItemsEnabled(): true when clothing items are on (Config.ClothingItems.enabled and a supported inventory), so inventories show clothing slots.
exports("clothingItemsEnabled", function()
    return inventory ~= nil and inventory ~= false
end)

if not inventory then
    exports("wearClothingItem", function() return false end)
    exports("takeOffClothing", function() return false end)
    exports("repairClothing", function() return false end)
    return
end

-- Single-slot changes: wearing an item, taking a piece off

local function getActiveAppearance(src, citizenID)
    -- Another character by the time this queued change runs: its inventory is not the one the change is about
    if Framework.GetPlayerID(src) ~= citizenID then
        return
    end
    if IsAppearanceRequired(src) then
        lib.notify(src, {
            title = _L("requiredAppearance.title"),
            description = _L("requiredAppearance.description"),
            type = "error",
            position = Config.NotifyOptions.position
        })
        return
    end
    local stored = Framework.GetAppearance(citizenID)
    if Validation.IsNewCharacter(stored) or not ClothingItems.IsActive(stored.model) then
        return
    end
    activeModels[citizenID] = stored.model
    return stored
end

-- Stores `pieces` in their slots of the stored appearance with the wardrobe rules and puts them on the player's ped.
-- Returns the committed plan and the stored look, or nil when nothing changed.
local function changeSlots(src, citizenID, stored, pieces, preferredRef)
    local wanted = copyAppearance(stored)
    for i = 1, #pieces do
        setSlot(wanted, pieces[i].kind, pieces[i].id, slotFromPiece(pieces[i]))
    end
    local result, plan = ClothingItems.Resolve(src, citizenID, stored, wanted, "wardrobe", { preferredRef = preferredRef })
    if #plan.changes == 0 then
        ClothingItems.Finish(src, plan)
        return
    end
    local reverted = ClothingItems.Commit(src, plan, result)
    local applied = 0
    for _, entry in ipairs(plan.changes) do
        if not entry.failed then
            applied = applied + 1
        end
    end
    if applied == 0 then
        ClothingItems.Finish(src, plan)
        return
    end
    if not ClothingItems.SaveLook(plan, result, citizenID) then
        ClothingItems.Rollback(src, plan)
        print(("^1[illenium-appearance] Failed to store the appearance of player %s (clothing item)^0"):format(src))
        lib.notify(src, {
            title = _L("saveFailed.title"),
            description = _L("saveFailed.description"),
            type = "error",
            position = Config.NotifyOptions.position
        })
        return
    end
    ClothingItems.Finish(src, plan)
    if #pieces == 1 and not reverted then
        TriggerClientEvent("illenium-appearance:client:clothingItemsApply", src, pieces[1].kind, findSlot(result, pieces[1].kind, pieces[1].id))
    else
        TriggerClientEvent("illenium-appearance:client:setPlayerAppearance", src, result)
    end
    return plan, result
end

-- Puts on the piece of an item ({ slot, metadata }); true when it was put on
local function wearItem(src, item)
    local citizenID = Framework.GetPlayerID(src)
    local piece = type(item) == "table" and pieceFromMetadata(item.metadata)
    if not citizenID or not piece then
        return false
    end
    return Validation.RunInOrder(citizenID, function()
        local stored = getActiveAppearance(src, citizenID)
        if not stored then
            return false
        end
        if stored.model ~= piece.model then
            notify(src, "wrongModel", "error")
            return false
        end
        if samePiece(piece, pieceFromSlot(stored.model, piece.kind, piece.id, findSlot(stored, piece.kind, piece.id))) then
            notify(src, "alreadyWorn", "inform")
            return false
        end
        if changeSlots(src, citizenID, stored, { piece }, item.slot) then
            notify(src, "worn", "success", getPieceLabel(piece))
            return true
        end
        return false
    end) == true
end

-- Items need `consume = 0` on ox_inventory: the item is taken out here, only when the piece was put on
inventory.RegisterUsableItem(settings.item, wearItem)

---Server export wearClothingItem(source, inventorySlot): like using the clothing item in that slot; true when worn
exports("wearClothingItem", function(src, slot)
    for _, stack in ipairs(inventory.GetItems(src, settings.item) or {}) do
        if stack.ref == slot and (toInteger(stack.count) or 0) > 0 then
            return wearItem(src, { slot = stack.ref, metadata = stack.metadata })
        end
    end
    return false
end)

-- Takes the owned piece of a slot off into the inventory; true when it went back
local function takeOff(src, kind, id)
    local citizenID = Framework.GetPlayerID(src)
    id = toInteger(id)
    if not citizenID or not ID_KEYS[kind] or not id then
        return false
    end
    return Validation.RunInOrder(citizenID, function()
        local stored = getActiveAppearance(src, citizenID)
        if not stored or not isClothingSlot(stored.model, kind, id) then
            return false
        end
        local state = loadState(src, citizenID, stored.model, stored)
        local worn = state.worn[slotKey(kind, id)]
        if not worn then
            return false
        end
        local off = getTakeOffPiece(stored.model, kind, id)
        if not off then
            notify(src, "cannotTakeOff", "error", getPieceLabel(worn))
            return false
        end
        if changeSlots(src, citizenID, stored, { off }) then
            notify(src, "takenOff", "success", getPieceLabel(worn))
            return true
        end
        return false
    end) == true
end

RegisterNetEvent("illenium-appearance:server:clothingItemsTakeOff", function(kind, id)
    takeOff(source, kind, id)
end)

---Server export takeOffClothing(source, kind, id): like the clothing menu's take off; true when the piece went back
exports("takeOffClothing", takeOff)

-- Arms the client picked for a top worn from an item (Config.AutoArms); only a free arms piece is stored
RegisterNetEvent("illenium-appearance:server:clothingItemsArms", function(drawable, texture)
    local src = source
    local citizenID = Framework.GetPlayerID(src)
    drawable, texture = toIndex(drawable), toIndex(texture)
    if not citizenID or not drawable or drawable < 0 or not texture or texture < 0 then
        return
    end
    Validation.RunInOrder(citizenID, function()
        local stored = getActiveAppearance(src, citizenID)
        if not stored or not isFree({ model = stored.model, kind = "component", id = 3, drawable = drawable, texture = texture }) then
            return
        end
        local result = copyAppearance(stored)
        setSlot(result, "component", 3, { component_id = 3, drawable = drawable, texture = texture })
        if not Framework.SaveAppearance(result, citizenID) then
            print(("^1[illenium-appearance] Failed to store the arms of player %s^0"):format(src))
        end
    end)
end)

-- Character loaded: reconcile the worn records with the stored look and hand out pending returns
RegisterNetEvent("illenium-appearance:server:clothingItemsLoaded", function()
    local src = source
    local citizenID = Framework.GetPlayerID(src)
    if not citizenID then
        return
    end
    Validation.RunInOrder(citizenID, function()
        if Framework.GetPlayerID(src) ~= citizenID then
            return
        end
        local stored = Framework.GetAppearance(citizenID)
        if not Validation.IsNewCharacter(stored) and ClothingItems.IsActive(stored.model) then
            activeModels[citizenID] = stored.model
            loadState(src, citizenID, stored.model, stored)
        end
        local rows = Database.WornClothing.GetAllPending(citizenID)
        for i = 1, #rows do
            loadState(src, citizenID, rows[i].model, nil)
        end
        deliver(src, citizenID)
    end)
end)

if settings.command then
    lib.addCommand(settings.command, { help = _L("clothingItems.menu.help") }, function(source)
        TriggerClientEvent("illenium-appearance:client:clothingItemsMenu", source)
    end)
end

-- Outfit items (Config.ClothingItems.outfitItem): every owned worn piece in one item. The item's metadata holds the pieces
-- (written by the server); using it hands the pieces back as clothing items and wears them with the wardrobe rules.

local bundleItem = settings.outfitItem
local MAX_BUNDLE_NAME_LENGTH = 50

if bundleItem then
    local lastBundleId = 0

    local function findBundle(src, bundleId)
        for _, stack in ipairs(bundleId and inventory.GetItems(src, bundleItem) or {}) do
            if type(stack.metadata) == "table" and stack.metadata.bundleId == bundleId then
                return stack
            end
        end
    end

    RegisterNetEvent("illenium-appearance:server:clothingItemsPack", function(name)
        local src = source
        local citizenID = Framework.GetPlayerID(src)
        if not citizenID then
            return
        end
        name = type(name) == "string" and SanitizeDisplayText(name, MAX_BUNDLE_NAME_LENGTH) or ""
        if name == "" then
            name = _L("clothingItems.bundle.defaultName")
        end
        Validation.RunInOrder(citizenID, function()
            local stored = getActiveAppearance(src, citizenID)
            if not stored then
                return
            end
            local state = loadState(src, citizenID, stored.model, stored)
            local wanted, pieces = copyAppearance(stored), {}
            for _, piece in pairs(state.worn) do
                local off = getTakeOffPiece(stored.model, piece.kind, piece.id)
                if off then
                    setSlot(wanted, piece.kind, piece.id, slotFromPiece(off))
                    pieces[#pieces + 1] = piece
                end
            end
            if #pieces == 0 then
                notify(src, "bundle.empty", "error")
                return
            end
            sortPieces(pieces)
            local encoded = {}
            for i = 1, #pieces do
                encoded[i] = encodePiece(pieces[i])
            end
            lastBundleId = lastBundleId + 1
            local bundleId = ("%d-%d"):format(os.time(), lastBundleId)
            -- The outfit item shows the top (or the first piece with an image)
            local imageurl
            for i = 1, #pieces do
                local image = getPieceImage(pieces[i])
                if image and (not imageurl or (pieces[i].kind == "component" and pieces[i].id == 11)) then
                    imageurl = image
                end
            end
            local metadata = {
                label = name,
                description = string.format(_L("clothingItems.bundle.description"), #pieces),
                model = stored.model,
                pieces = encoded,
                bundleId = bundleId,
                imageurl = imageurl
            }
            if not inventory.AddItem(src, bundleItem, 1, metadata) then
                notify(src, "bundle.full", "error")
                return
            end
            local worn = {}
            for key, piece in pairs(state.worn) do
                worn[key] = piece
            end
            for i = 1, #pieces do
                state.worn[slotKey(pieces[i].kind, pieces[i].id)] = nil
            end
            if not writeState(citizenID, stored.model, state) or not Framework.SaveAppearance(wanted, citizenID) then
                -- Handed on meanwhile: the pieces stay in the outfit, the player wears them unowned
                local bundle = findBundle(src, bundleId)
                if bundle and inventory.RemoveItem(src, bundleItem, 1, bundle.ref) then
                    state.worn = worn
                    writeState(citizenID, stored.model, state)
                end
                notify(src, "bundle.failed", "error")
                return
            end
            TriggerClientEvent("illenium-appearance:client:setPlayerAppearance", src, wanted)
            TriggerEvent("illenium-appearance:clothingChanged", src)
            notify(src, "bundle.packed", "success", name)
        end)
    end)

    inventory.RegisterUsableItem(bundleItem, function(src, item)
        local citizenID = Framework.GetPlayerID(src)
        local encoded = type(item.metadata) == "table" and item.metadata.pieces
        if not citizenID or type(encoded) ~= "table" then
            return
        end
        local pieces = {}
        for _, data in ipairs(encoded) do
            local piece = pieceFromMetadata(data)
            if piece then
                pieces[#pieces + 1] = piece
            end
        end
        if #pieces == 0 then
            return
        end
        Validation.RunInOrder(citizenID, function()
            local stored = getActiveAppearance(src, citizenID)
            if not stored then
                return
            end
            for i = 1, #pieces do
                if pieces[i].model ~= stored.model then
                    notify(src, "wrongModel", "error")
                    return
                end
            end
            -- Read before the outfit is gone: a failed query ends here with nothing lost
            local state = loadState(src, citizenID, stored.model, stored)
            -- The outfit that was used, wherever it lies by now: never what took its slot meanwhile
            local bundle = findBundle(src, item.metadata.bundleId)
            if not bundle or not inventory.RemoveItem(src, bundleItem, 1, bundle.ref) then
                return
            end
            -- The pieces become clothing items again (what does not fit is handed out later), then the wardrobe wears them
            local pendingAdded = false
            for i = 1, #pieces do
                if not inventory.AddItem(src, settings.item, 1, toItemMetadata(pieces[i])) then
                    state.pending[#state.pending + 1] = pieces[i]
                    pendingAdded = true
                end
            end
            if pendingAdded then
                writeState(citizenID, stored.model, state)
            end
            changeSlots(src, citizenID, stored, pieces)
        end)
    end)
end

-- Stealing (Config.ClothingItems.stealing): owned worn pieces of a nearby player who is dead, cuffed or has hands up.
-- getStealableClothing opens a session with the victim; each piece needs `duration` ms of that session (the client shows a
-- progress bar meanwhile), so a forged request cannot strip a player instantly.

local stealing = settings.stealing
if stealing.enabled then
    local stealSessions = {} -- [thief] = { victim, started = GetGameTimer() }
    local SESSION_TIMEOUT_MS = 60000

    local function isStealableSlot(kind, id)
        local list = kind == "prop" and stealing.props or stealing.components
        for i = 1, #(list or {}) do
            if list[i] == id then
                return true
            end
        end
        return false
    end

    local function victimAllows(thief, victim)
        if type(stealing.canSteal) == "function" then
            return stealing.canSteal(thief, victim) == true
        end
        local state = Player(victim).state
        for _, key in ipairs(stealing.victimStates or {}) do
            if state[key] then
                return true
            end
        end
        return false
    end

    local function areNear(a, b)
        local pedA, pedB = GetPlayerPed(a), GetPlayerPed(b)
        if pedA == 0 or pedB == 0 or GetPlayerRoutingBucket(a) ~= GetPlayerRoutingBucket(b) then
            return false
        end
        return #(GetEntityCoords(pedA) - GetEntityCoords(pedB)) <= stealing.distance
    end

    local function canStealFrom(thief, victim)
        return victim ~= thief and Framework.GetPlayerID(thief) ~= nil and areNear(thief, victim) and victimAllows(thief, victim)
    end

    AddEventHandler("playerDropped", function()
        stealSessions[source] = nil
    end)

    -- { { kind, id, label }, ... } of the victim, or false when the player may not take anything from them
    lib.callback.register("illenium-appearance:server:getStealableClothing", function(source, victim)
        victim = toInteger(victim)
        local victimCitizenID = victim and Framework.GetPlayerID(victim)
        if not victimCitizenID or not canStealFrom(source, victim) then
            return false
        end
        local list = Validation.RunInOrder(victimCitizenID, function()
            local stored = Framework.GetAppearance(victimCitizenID)
            if IsAppearanceRequired(victim) or Validation.IsNewCharacter(stored) or not ClothingItems.IsActive(stored.model) then
                return {}
            end
            local state = loadState(victim, victimCitizenID, stored.model, stored)
            local pieces = {}
            for _, piece in pairs(state.worn) do
                if isStealableSlot(piece.kind, piece.id) and getTakeOffPiece(stored.model, piece.kind, piece.id) then
                    pieces[#pieces + 1] = { kind = piece.kind, id = piece.id, label = getPieceLabel(piece) }
                end
            end
            return sortPieces(pieces)
        end)
        stealSessions[source] = { victim = victim, started = GetGameTimer() }
        return list
    end)

    -- true when the piece moved to the thief's inventory
    lib.callback.register("illenium-appearance:server:stealClothing", function(source, victim, kind, id)
        victim, id = toInteger(victim), toInteger(id)
        local session = stealSessions[source]
        local now = GetGameTimer()
        if not session or session.victim ~= victim or not ID_KEYS[kind] or not id or not isStealableSlot(kind, id)
            or now - session.started < stealing.duration - 250 or now - session.started > stealing.duration + SESSION_TIMEOUT_MS then
            return false
        end
        local victimCitizenID = Framework.GetPlayerID(victim)
        if not victimCitizenID or not canStealFrom(source, victim) then
            stealSessions[source] = nil
            return false
        end
        -- The next piece needs a full duration again
        session.started = now
        return Validation.RunInOrder(victimCitizenID, function()
            if Framework.GetPlayerID(victim) ~= victimCitizenID then
                return false
            end
            local stored = Framework.GetAppearance(victimCitizenID)
            if IsAppearanceRequired(victim) or Validation.IsNewCharacter(stored) or not ClothingItems.IsActive(stored.model) then
                return false
            end
            local state = loadState(victim, victimCitizenID, stored.model, stored)
            local key = slotKey(kind, id)
            local piece = state.worn[key]
            local off = piece and getTakeOffPiece(stored.model, kind, id)
            if not off then
                return false
            end
            if not inventory.AddItem(source, settings.item, 1, toItemMetadata(piece)) then
                notify(source, "inventoryFull", "error", 1)
                return false
            end
            local wanted = copyAppearance(stored)
            setSlot(wanted, kind, id, slotFromPiece(off))
            state.worn[key] = nil
            if not writeState(victimCitizenID, stored.model, state) or not Framework.SaveAppearance(wanted, victimCitizenID) then
                if takeItem(source, { piece = piece }) then
                    state.worn[key] = piece
                    writeState(victimCitizenID, stored.model, state)
                end
                return false
            end
            TriggerClientEvent("illenium-appearance:client:clothingItemsApply", victim, kind, findSlot(wanted, kind, id))
            TriggerEvent("illenium-appearance:clothingChanged", victim)
            notify(victim, "stolen", "error", getPieceLabel(piece))
            notify(source, "stole", "success", getPieceLabel(piece))
            return true
        end) == true
    end)
end

-- Wear and tear (Config.ClothingItems.wear): every `interval` minutes the owned pieces of each online character's active
-- look lose perHour * interval / 60 condition points

local wear = settings.wear

---Server export repairClothing(source, kind, id, amount?): restores condition of an owned worn piece (all of it without
---amount); true when it changed
exports("repairClothing", function(src, kind, id, amount)
    local citizenID = Framework.GetPlayerID(src)
    id, amount = toInteger(id), tonumber(amount)
    if not citizenID or not ID_KEYS[kind] or not id then
        return false
    end
    return Validation.RunInOrder(citizenID, function()
        local stored = Framework.GetAppearance(citizenID)
        if Validation.IsNewCharacter(stored) or not ClothingItems.IsActive(stored.model) then
            return false
        end
        local state = loadState(src, citizenID, stored.model, stored)
        local piece = state.worn[slotKey(kind, id)]
        if not piece or not piece.condition then
            return false
        end
        local condition = amount and toCondition(piece.condition + amount) or 100
        piece.condition = condition < 100 and condition or nil
        writeState(citizenID, stored.model, state)
        TriggerEvent("illenium-appearance:clothingChanged", src)
        return true
    end) == true
end)

if wear.enabled and tonumber(wear.perHour) and wear.perHour > 0 then
    local intervalMs = math.max(1, tonumber(wear.interval) or 10) * 60000
    local amount = wear.perHour * intervalMs / 3600000

    local function age()
        local online = {}
        for src, citizenID in pairs(citizenBySource) do
            online[#online + 1] = { src = src, citizenID = citizenID }
        end
        for i = 1, #online do
            local src, citizenID = online[i].src, online[i].citizenID
            local model = activeModels[citizenID]
            if model and citizenBySource[src] == citizenID then
                Validation.RunInOrder(citizenID, function()
                    local state = states[citizenID] and states[citizenID][model]
                    if not state then
                        return
                    end
                    local changed = false
                    for _, piece in pairs(state.worn) do
                        local condition = piece.condition or 100
                        if condition > 0 then
                            piece.condition = toCondition(condition - amount)
                            changed = true
                        end
                    end
                    if changed then
                        writeState(citizenID, model, state)
                        TriggerEvent("illenium-appearance:clothingChanged", src)
                    end
                end)
            end
        end
        SetTimeout(intervalMs, age)
    end

    SetTimeout(intervalMs, age)
end
