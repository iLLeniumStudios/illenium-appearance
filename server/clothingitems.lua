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
        localIndex = piece.localIndex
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
    if piece.texture > 0 then
        return ("%s #%d (%d)"):format(name, number, piece.texture)
    end
    return ("%s #%d"):format(name, number)
end

local function toItemMetadata(piece)
    local metadata = encodePiece(piece)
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

local function writeState(citizenID, model, state)
    local worn, pending = {}, {}
    for key, piece in pairs(state.worn) do
        worn[key] = encodePiece(piece)
    end
    for i = 1, #state.pending do
        pending[i] = encodePiece(state.pending[i])
    end
    Database.WornClothing.Set(citizenID, model, json.encode(worn), #pending > 0 and json.encode(pending) or nil)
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

local function getPrice(piece)
    local prices = settings.prices[LIST_KEYS[piece.kind]]
    local price = prices and tonumber(prices[piece.id]) or 0
    return math.max(price, 0)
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
                        entry.source, entry.price = "buy", getPrice(after)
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
        local took = entry.source == "take" and inventory.RemoveItem(src, settings.item, 1, entry.ref)
        if entry.source == "take" and not took and plan.mode == "trusted" then
            -- A trusted look is stored whole: the piece is worn unowned
            entry.source = "unowned"
        end
        if entry.source ~= "take" or took then
            entry.taken = took or nil
            if entry.returned then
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
    writeState(plan.citizenID, plan.model, state)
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
    if #plan.missing > 0 then
        notify(src, "missing", "error", getMissingLabels(plan.missing))
    end
    if #plan.blocked > 0 then
        notify(src, "blocked", "error", getMissingLabels(plan.blocked))
    end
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
            owned[#owned + 1] = { kind = piece.kind, slot = slotFromPiece(piece), label = getPieceLabel(piece), count = 0, worn = true }
        end
        for _, stack in ipairs(getStacks(source)) do
            if stack.piece.model == model then
                owned[#owned + 1] = { kind = stack.piece.kind, slot = slotFromPiece(stack.piece), label = getPieceLabel(stack.piece), count = stack.count, worn = false }
            end
        end
        return owned
    end)
end)

if not inventory then return end

-- Single-slot changes: wearing an item, taking a piece off

local function getActiveAppearance(src, citizenID)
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
    return stored
end

-- Stores `piece` in its slot of the stored appearance with the wardrobe rules and puts it on the player's ped.
-- Returns the committed plan, or nil when nothing changed.
local function changeSlot(src, citizenID, stored, piece, preferredRef)
    local wanted = copyAppearance(stored)
    setSlot(wanted, piece.kind, piece.id, slotFromPiece(piece))
    local result, plan = ClothingItems.Resolve(src, citizenID, stored, wanted, "wardrobe", { preferredRef = preferredRef })
    if #plan.changes == 0 then
        ClothingItems.Finish(src, plan)
        return
    end
    if ClothingItems.Commit(src, plan, result) then
        ClothingItems.Finish(src, plan)
        return
    end
    if not Framework.SaveAppearance(result, citizenID) then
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
    TriggerClientEvent("illenium-appearance:client:clothingItemsApply", src, piece.kind, findSlot(result, piece.kind, piece.id))
    return plan
end

-- Items need `consume = 0` on ox_inventory: the item is taken out here, only when the piece was put on
inventory.RegisterUsableItem(settings.item, function(src, item)
    local citizenID = Framework.GetPlayerID(src)
    local piece = pieceFromMetadata(item.metadata)
    if not citizenID or not piece then
        return
    end
    Validation.RunInOrder(citizenID, function()
        local stored = getActiveAppearance(src, citizenID)
        if not stored then
            return
        end
        if stored.model ~= piece.model then
            notify(src, "wrongModel", "error")
            return
        end
        if samePiece(piece, pieceFromSlot(stored.model, piece.kind, piece.id, findSlot(stored, piece.kind, piece.id))) then
            notify(src, "alreadyWorn", "inform")
            return
        end
        if changeSlot(src, citizenID, stored, piece, item.slot) then
            notify(src, "worn", "success", getPieceLabel(piece))
        end
    end)
end)

RegisterNetEvent("illenium-appearance:server:clothingItemsTakeOff", function(kind, id)
    local src = source
    local citizenID = Framework.GetPlayerID(src)
    id = toInteger(id)
    if not citizenID or not ID_KEYS[kind] or not id then
        return
    end
    Validation.RunInOrder(citizenID, function()
        local stored = getActiveAppearance(src, citizenID)
        if not stored or not isClothingSlot(stored.model, kind, id) then
            return
        end
        local state = loadState(src, citizenID, stored.model, stored)
        local worn = state.worn[slotKey(kind, id)]
        if not worn then
            return
        end
        local off = getTakeOffPiece(stored.model, kind, id)
        if not off then
            notify(src, "cannotTakeOff", "error", getPieceLabel(worn))
            return
        end
        if changeSlot(src, citizenID, stored, off) then
            notify(src, "takenOff", "success", getPieceLabel(worn))
        end
    end)
end)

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
        local stored = Framework.GetAppearance(citizenID)
        if not Validation.IsNewCharacter(stored) and ClothingItems.IsActive(stored.model) then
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

-- What the editor and the clothing menu show: the owned pieces of the active model, worn and in the inventory, as
-- appearance slots ({ kind, slot, label, count, worn }); nil when the model has no clothing items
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
            owned[#owned + 1] = { kind = piece.kind, slot = slotFromPiece(piece), label = getPieceLabel(piece), count = 0, worn = true }
        end
        for _, stack in ipairs(getStacks(source)) do
            if stack.piece.model == model then
                owned[#owned + 1] = { kind = stack.piece.kind, slot = slotFromPiece(stack.piece), label = getPieceLabel(stack.piece), count = stack.count, worn = false }
            end
        end
        return owned
    end)
end)
