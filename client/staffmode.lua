-- Staff mode in the clothing stores (Config.StaffMode; docs/nui-api.md "Staff mode"): staff choose in the open store which
-- pieces it sells and which arms belong to a top. The server checks the permission again on every change.
local client = client

local permitted = false -- the server's answer for this session
local active = false

CreateThread(function()
    local ok, data = pcall(lib.callback.await, "illenium-appearance:server:stock", false)
    -- A change sent meanwhile is newer
    if ok and type(data) == "table" and not Stock.data then
        Stock.data = data
    end
end)

RegisterNetEvent("illenium-appearance:client:stock", function(data)
    Stock.data = data
end)

---Called by startPlayerCustomization with the session's permissions
function client.setStaffPermission(allowed)
    permitted, active = allowed == true, false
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

---Drawables of a slot the open store does not sell, on this client's numbers
local function hiddenDrawables(store, kind, id)
    local ped, list = cache.ped, {}
    for key, drawable in pairs(store and Stock.Hidden(store, client.getPedModel(ped), kind, id) or {}) do
        local collection, localIndex = key:match("^(.+):(%d+)$")
        if collection then
            -- A pack that is not installed any more hides nothing
            drawable = client.getGlobalIndexFromCollection(ped, id, collection, tonumber(localIndex), kind == "prop")
        end
        if drawable then
            list[#list + 1] = drawable
        end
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
    local state = { hidden = hiddenDrawables(currentStore(), kind, id) }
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

-- { kind, id } -> { hidden: number[], arms? = { source, drawable? } }; arms: what the worn top gets by itself
RegisterNUICallback("appearance_staff_slot", function(data, cb)
    local id = type(data) == "table" and tonumber(data.id)
    if not isStaffMode() or not id or not Stock.IsSlot(data.kind, id) then
        cb({ hidden = {} })
        return
    end
    cb(getSlotState(data.kind, id))
end)

local function withCollection(ped, kind, id, drawable)
    local collection, localIndex, collectionDrawable = client.getCollectionData(ped, id, drawable, kind == "prop")
    return { drawable = drawable, texture = 0, collection = collection, localIndex = localIndex, collectionDrawable = collectionDrawable }
end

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
