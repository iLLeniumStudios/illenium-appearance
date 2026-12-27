-- Staff mode in the clothing stores (Config.StaffMode; docs/nui-api.md "Staff mode"): staff choose in the open store which
-- pieces it sells, which arms belong to a top, and the name, price and jobs of a piece. The server checks the permission again on every change.
local client = client

local permitted = false -- the server's answer for this session
local active = false

CreateThread(function()
    local ok, stock, pieces = pcall(lib.callback.await, "illenium-appearance:server:stock", false)
    if not ok then
        return
    end
    -- A change sent meanwhile is newer
    Stock.data = Stock.data or stock
    Pieces.data = Pieces.data or pieces
end)

RegisterNetEvent("illenium-appearance:client:pieces", function(data)
    Pieces.data = data
end)

RegisterNetEvent("illenium-appearance:client:stock", function(data)
    Stock.data = data
end)

---Called by startPlayerCustomization with the session's permissions
function client.setStaffPermission(allowed)
    permitted, active = allowed == true, false
end

---Whether this player may use staff mode, for menus before an editor opens (the server checks every change)
function client.isShopStaff()
    if not Config.StaffMode.enabled or not client.isUIFeatureActive("interface") or not client.isPedFreemodeModel(cache.ped) then
        return false
    end
    local permissions = lib.callback.await("illenium-appearance:server:GetPlayerPermissions", false)
    return permissions and permissions.staff == true
end

---Whether the open editor offers staff mode: a clothing store, on a freemode ped
function client.canUseStaffMode()
    local config = client.getConfig()
    return permitted and config ~= nil and config.shopType == "clothing" and client.isPedFreemodeModel(cache.ped)
end

local function currentStore()
    local config = client.getConfig()
    return config and config.storeIndex and Config.Stores[config.storeIndex] or nil
end

-- A piece key (Stock.PieceKey) as this client's drawable; nil when its pack is not installed any more
local function drawableOfKey(ped, kind, id, key)
    local collection, localIndex = key:match("^(.+):(%d+)$")
    if collection then
        return client.getGlobalIndexFromCollection(ped, id, collection, tonumber(localIndex), kind == "prop")
    end
    return tonumber(key)
end

---Drawables of a slot the open store does not sell, on this client's numbers
local function hiddenDrawables(store, kind, id)
    local ped, list = cache.ped, {}
    for key in pairs(store and Stock.Hidden(store, client.getPedModel(ped), kind, id) or {}) do
        list[#list + 1] = drawableOfKey(ped, kind, id, key)
    end
    table.sort(list)
    return list
end

---What the editor hides on top of the config's lists (game/customization.lua); staff mode shows everything
function client.addStockBlacklist(drawables, store, kind, id)
    if active or not id then
        return
    end
    for _, drawable in ipairs(hiddenDrawables(store, kind, id)) do
        drawables[#drawables + 1] = drawable
    end
end

---Pieces staff kept for some jobs and gangs, for everybody else
function client.addStaffBlacklist(drawables, kind, id, isAllowed)
    if active or not id then
        return
    end
    local ped = cache.ped
    for key, entry in pairs(Pieces.OfSlot(client.getPedModel(ped), kind, id) or {}) do
        if (entry.jobs or entry.gangs) and not isAllowed(entry) then
            drawables[#drawables + 1] = drawableOfKey(ped, kind, id, key)
        end
    end
end

local function withCollection(ped, kind, id, drawable)
    local collection, localIndex, collectionDrawable = client.getCollectionData(ped, id, drawable, kind == "prop")
    return { drawable = drawable, texture = 0, collection = collection, localIndex = localIndex, collectionDrawable = collectionDrawable }
end

local function writtenOn(ped, kind, id, drawable)
    local model = client.getPedModel(ped)
    if not Pieces.OfSlot(model, kind, id) then
        return
    end
    local slot = withCollection(ped, kind, id, drawable)
    return Pieces.Find({ model = model, kind = kind, id = id, drawable = drawable, collection = slot.collection, localIndex = slot.localIndex })
end

---Colours staff gave pieces of a slot: { { drawable, colour } }
function client.getStaffColours(kind, id)
    local list, ped = {}, cache.ped
    for key, entry in pairs(Pieces.OfSlot(client.getPedModel(ped), kind, id) or {}) do
        local drawable = entry.colour and drawableOfKey(ped, kind, id, key)
        if drawable then
            list[#list + 1] = { drawable = drawable, colour = entry.colour }
        end
    end
    return list
end

---The name staff gave a piece, or nil
function client.getStaffName(kind, id, drawable)
    local entry = writtenOn(cache.ped, kind, id, drawable)
    return entry and entry.name
end

local function isStaffMode()
    return active and client.isUIFeatureActive("staffMode")
end

-- { enabled } -> { success, stock, appearanceSettings?, appearanceData? }; stock: the editor belongs to a store
RegisterNUICallback("appearance_staff_mode", function(data, cb)
    if not client.isUIFeatureActive("staffMode") then
        cb({ success = false, stock = false })
        return
    end
    client.restoreRemovedClothes()
    active = type(data) == "table" and data.enabled == true
    cb({
        success = true,
        stock = currentStore() ~= nil,
        appearanceSettings = client.getAppearanceSettings(),
        appearanceData = client.getPedAppearance(cache.ped)
    })
end)

local function getSlotState(kind, id)
    local state = { hidden = hiddenDrawables(currentStore(), kind, id), limited = {} }
    for key, entry in pairs(Pieces.OfSlot(client.getPedModel(cache.ped), kind, id) or {}) do
        if entry.jobs or entry.gangs then
            state.limited[#state.limited + 1] = drawableOfKey(cache.ped, kind, id, key)
        end
    end
    if kind == "component" and id == 11 then
        local ped = cache.ped
        local arms = client.getAutoArms(ped)
        state.arms = {
            source = client.getArmsSource(ped, client.getPedDecorationType(), GetPedDrawableVariation(ped, 11)) or "none",
            drawable = arms and arms.drawable or nil,
        }
    end
    return state
end

-- { kind, id } -> { hidden: number[], limited: number[], arms? = { source, drawable? } }; arms: what the worn top gets by itself
RegisterNUICallback("appearance_staff_slot", function(data, cb)
    local id = type(data) == "table" and tonumber(data.id)
    if not isStaffMode() or not id or not Stock.IsSlot(data.kind, id) then
        cb({ hidden = {}, limited = {} })
        return
    end
    cb(getSlotState(data.kind, id))
end)

-- { kind, id, drawables, sold } -> { success, hidden }
RegisterNUICallback("appearance_staff_stock", function(data, cb)
    local id = type(data) == "table" and tonumber(data.id)
    local store = currentStore()
    if not isStaffMode() or not store or not id or not Stock.IsSlot(data.kind, id) or type(data.drawables) ~= "table" then
        cb({ success = false, hidden = {} })
        return
    end
    local ped, slots = cache.ped, {}
    for i, drawable in ipairs(data.drawables) do
        slots[i] = withCollection(ped, data.kind, id, tonumber(drawable) or -1)
    end
    local model, sold = client.getPedModel(ped), data.sold == true
    local ok, saved = pcall(lib.callback.await, "illenium-appearance:server:staffStock", false, client.getConfig().storeIndex, model, data.kind, id, slots, sold)
    if ok and saved then
        -- The server's own copy is on its way; the page is answered with the change in it
        Stock.data = Stock.data or Stock.Empty()
        local pieces = {}
        for i, slot in ipairs(slots) do
            pieces[i] = { drawable = slot.drawable, collection = slot.collection, localIndex = slot.localIndex }
        end
        Stock.Set(Stock.data, store, model, data.kind, id, pieces, sold)
    end
    cb({ success = ok and saved == true, hidden = hiddenDrawables(store, data.kind, id) })
end)

-- {} saves the worn arms for the worn top; { reset = true } forgets what staff chose for it and puts the usual arms on
-- -> { success, arms?, appearanceSettings?, appearanceData? }
RegisterNUICallback("appearance_staff_arms", function(data, cb)
    if not isStaffMode() then
        cb({ success = false })
        return
    end
    local ped = cache.ped
    local gender, top = client.getPedDecorationType(), GetPedDrawableVariation(ped, 11)
    local reset = type(data) == "table" and data.reset == true
    local fit = withCollection(ped, "component", 3, GetPedDrawableVariation(ped, 3))
    local c, l = client.getCollectionData(ped, 11, top, false)
    local ok, saved = pcall(lib.callback.await, "illenium-appearance:server:staffArms", false, gender, top, {
        drawable = fit.drawable, texture = GetPedTextureVariation(ped, 3), c = c, l = l, ac = fit.collection, al = fit.localIndex, reset = reset
    })
    if not ok or type(saved) ~= "table" then
        cb({ success = false })
        return
    end
    ArmsData.Apply(Config, saved, ArmsData.glovearms or ArmsData.Empty())
    if reset then
        client.applyAutoArms(ped)
    end
    cb({
        success = true,
        arms = getSlotState("component", 11).arms,
        appearanceSettings = client.getAppearanceSettings(),
        appearanceData = client.getPedAppearance(ped)
    })
end)

local function toStaffSlot(data)
    local id, drawable = type(data) == "table" and tonumber(data.id), type(data) == "table" and math.tointeger(tonumber(data.drawable))
    if not isStaffMode() or not id or not drawable or drawable < 0 or not Stock.IsSlot(data.kind, id) then
        return
    end
    return data.kind, id, withCollection(cache.ped, data.kind, id, drawable)
end

-- { kind, id, drawable } -> { success, name?, price?, usualPrice?, colour?, jobs, gangs, groups }: what staff wrote on a piece
RegisterNUICallback("appearance_staff_piece", function(data, cb)
    local kind, id, slot = toStaffSlot(data)
    if not kind then
        cb({ success = false })
        return
    end
    local ped = cache.ped
    local ok, answer = pcall(lib.callback.await, "illenium-appearance:server:staffPiece", false, client.getConfig().storeIndex, client.getPedModel(ped), kind, id, slot)
    if not ok or type(answer) ~= "table" then
        cb({ success = false })
        return
    end
    local entry = writtenOn(ped, kind, id, slot.drawable) or {}
    answer.success, answer.name, answer.colour, answer.jobs, answer.gangs = true, entry.name, entry.colour, entry.jobs or {}, entry.gangs or {}
    cb(answer)
end)

-- { kind, id, drawable, name?, price?, colour?, jobs, gangs } -> { success, limited? }; what is missing goes back to usual
RegisterNUICallback("appearance_staff_save_piece", function(data, cb)
    local kind, id, slot = toStaffSlot(data)
    if not kind then
        cb({ success = false })
        return
    end
    local model = client.getPedModel(cache.ped)
    local written = { name = data.name, price = data.price, jobs = data.jobs, gangs = data.gangs, colour = data.colour }
    local ok, saved = pcall(lib.callback.await, "illenium-appearance:server:staffSavePiece", false, model, kind, id, slot, written)
    if not ok or saved ~= true then
        cb({ success = false })
        return
    end
    -- The server's own copy is on its way; the page is answered with the change in it
    Pieces.data = Pieces.data or Pieces.Empty()
    local function filled(list)
        return type(list) == "table" and #list > 0 and list or nil
    end
    Pieces.Set(Pieces.data, { model = model, kind = kind, id = id, drawable = slot.drawable, collection = slot.collection, localIndex = slot.localIndex },
        type(data.name) == "string" and data.name:find("%S") and data.name or nil, filled(data.jobs), filled(data.gangs), data.colour)
    cb({ success = true, limited = getSlotState(kind, id).limited })
end)

-- Outfits of the store

---What the open store sells as outfits for this ped, offered to the page (client/editor.lua). An outfit with a piece the
---player cannot buy here is left out; staff mode shows every one.
function client.getStoreOutfits()
    local list, store = {}, currentStore()
    if not store or store.type ~= "clothing" then
        return list
    end
    local config = client.getConfig()
    local outfits = lib.callback.await("illenium-appearance:server:storeOutfits", false, config.storeIndex, client.getPedModel(cache.ped)) or {}
    for _, outfit in ipairs(outfits) do
        local refused = not isStaffMode() and StoreOutfits.Any(outfit, function(piece)
            local entry = Pieces.Find(piece)
            return Stock.IsHidden(store, piece) or (entry ~= nil and (entry.jobs or entry.gangs) ~= nil and not client.isAllowedForPlayer(entry))
        end)
        if not refused then
            local id = ("store:%d"):format(outfit.id)
            client.offerOutfit(id, outfit, "outfitsInEditor")
            list[#list + 1] = { id = id, name = outfit.name, source = "store" }
        end
    end
    return list
end

-- { name } -> { success, id?, error? }: the worn clothes become an outfit this store sells
RegisterNUICallback("appearance_staff_save_outfit", function(data, cb)
    if not isStaffMode() or not currentStore() or type(data) ~= "table" then
        cb({ success = false, error = "invalid" })
        return
    end
    local ped = cache.ped
    local ok, id, reason = pcall(lib.callback.await, "illenium-appearance:server:staffSaveOutfit", false, client.getConfig().storeIndex, data.name,
        client.getPedModel(ped), client.getPedComponents(ped), client.getPedProps(ped))
    if not ok or not id then
        cb({ success = false, error = ok and reason or "failed" })
        return
    end
    cb({ success = true, id = ("store:%d"):format(id) })
end)

-- { id } of a store outfit -> { success }
RegisterNUICallback("appearance_staff_delete_outfit", function(data, cb)
    local id = isStaffMode() and currentStore() and type(data) == "table" and type(data.id) == "string" and data.id:match("^store:(%d+)$")
    local ok, deleted = false, false
    if id then
        ok, deleted = pcall(lib.callback.await, "illenium-appearance:server:staffDeleteOutfit", false, client.getConfig().storeIndex, tonumber(id))
    end
    cb({ success = ok and deleted == true })
end)
