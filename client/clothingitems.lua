-- Clothing as inventory items (Config.ClothingItems; README "Clothing items"): the editor's ownership data (NUI feature
-- clothingItems), the clothing menu (take off worn pieces, wardrobe) and pieces the server put on from an item.
local client = client
local settings = Config.ClothingItems

local LIST_KEYS = { component = "components", prop = "props" }
local ID_KEYS = { component = "component_id", prop = "prop_id" }

-- appearanceSettings.clothingItems for the open editor (contract ClothingItemsSettings), nil when the ped model has none.
-- Blocking (server callback): call from NUI callbacks.
function client.getClothingItemsSettings(ped)
    if not settings.enabled or not client.hasItemInventory() then
        return
    end
    local model = client.getPedModel(ped)
    local freePieces = settings.freePieces[model]
    if not freePieces then
        return
    end
    -- Called from NUI callbacks: a failing server callback (not registered, timed out) must still let them answer
    local ok, ownedSlots = pcall(lib.callback.await, "illenium-appearance:server:getClothingItems", false, model)
    if not ok then
        print(("^3[illenium-appearance] Clothing items unavailable: %s^0"):format(tostring(ownedSlots)))
        return
    end
    if not ownedSlots then
        return
    end

    -- Worn pieces and inventory stacks of the same piece become one entry
    local owned, byKey = {}, {}
    for _, entry in ipairs(ownedSlots) do
        local slot, isProp = entry.slot, entry.kind == "prop"
        local id = slot[ID_KEYS[entry.kind]]
        local drawable = slot.collection and slot.collectionDrawable == slot.drawable
            and client.getGlobalIndexFromCollection(ped, id, slot.collection, slot.localIndex, isProp) or slot.drawable
        local key = ("%s:%d:%d:%d"):format(entry.kind, id, drawable, slot.texture)
        local piece = byKey[key]
        if piece then
            piece.count = piece.count + entry.count
            piece.worn = piece.worn or entry.worn
            -- Two of the same: the more worn one, so nobody is surprised by it
            if entry.condition and (not piece.condition or entry.condition < piece.condition) then
                piece.condition = entry.condition
            end
        else
            piece = { kind = entry.kind, id = id, drawable = drawable, texture = slot.texture, label = entry.label, count = entry.count, worn = entry.worn, condition = entry.condition }
            byKey[key] = piece
            owned[#owned + 1] = piece
        end
    end

    local config = client.getConfig() or {}
    local mode = config.clothingItemsMode or "wardrobe"
    local prices, free = {}, {}
    for kind, listKey in pairs(LIST_KEYS) do
        for id, price in pairs(Config.ClothingPrices.slots[listKey] or {}) do
            prices[#prices + 1] = { kind = kind, id = id, price = price }
        end
        for id, rule in pairs(freePieces[listKey] or {}) do
            if rule == true then
                free[#free + 1] = { kind = kind, id = id, all = true, drawables = {} }
            elseif type(rule) == "table" then
                free[#free + 1] = { kind = kind, id = id, all = false, drawables = rule, takeOff = kind == "prop" and -1 or rule[#rule] }
            end
        end
    end

    return {
        mode = mode,
        basePrice = mode == "shop" and GetShopCost("clothing", config.storeIndex) or 0,
        prices = prices,
        owned = owned,
        free = free
    }
end

if not settings.enabled then return end

-- The clothing editor limited to what the character owns; saves through the free save rules (owned or free pieces only)
local function openWardrobe()
    if client.isAppearanceLocked() then
        return
    end
    -- Same checks as /reloadskin: never while cuffed, dead, in a vehicle or falling (the editor makes the ped invincible
    -- and clears its tasks on exit)
    if not client.hasItemInventory() or Framework.CheckPlayerMeta() or cache.vehicle or IsPedFalling(cache.ped) then
        Interface.notify({
            title = _L("clothingItems.menu.title"),
            description = _L("clothingItems.menu.wardrobeBlocked"),
            type = "error",
            position = Config.NotifyOptions.position
        })
        return
    end
    local config = GetDefaultConfig()
    config.components = true
    config.props = true
    config.clothingItemsMode = "wardrobe"
    config.menu = "wardrobe"
    client.startPlayerCustomization(function(appearance)
        if appearance then
            TriggerServerEvent("illenium-appearance:server:saveAppearance", appearance)
        end
        Framework.CachePed()
    end, config)
end

-- Local only (outfit menus); never a net event
AddEventHandler("illenium-appearance:client:openWardrobe", openWardrobe)

RegisterNetEvent("illenium-appearance:client:clothingItemsMenu", function()
    local owned = lib.callback.await("illenium-appearance:server:getClothingItems", false, client.getPedModel(cache.ped))
    local options = {
        {
            title = _L("clothingItems.menu.wardrobe"),
            description = _L("clothingItems.menu.wardrobeDescription"),
            icon = "shirt",
            onSelect = openWardrobe
        }
    }
    local worn = 0
    for _, entry in ipairs(owned or {}) do
        if entry.worn then
            worn = worn + 1
            local id = entry.slot[ID_KEYS[entry.kind]]
            options[#options + 1] = {
                title = string.format(_L("clothingItems.menu.takeOff"), entry.label),
                icon = "arrow-down",
                onSelect = function()
                    TriggerServerEvent("illenium-appearance:server:clothingItemsTakeOff", entry.kind, id)
                end
            }
        end
    end
    if worn == 0 then
        options[#options + 1] = { title = _L("clothingItems.menu.nothingWorn"), disabled = true }
    elseif settings.outfitItem then
        options[#options + 1] = {
            title = _L("clothingItems.pack.title"),
            description = _L("clothingItems.pack.description"),
            icon = "box",
            action = true,
            onSelect = function()
                local input = Interface.inputDialog(_L("clothingItems.pack.title"), {
                    { type = "input", label = _L("clothingItems.pack.name"), required = true, max = 50 }
                })
                if input and input[1] then
                    TriggerServerEvent("illenium-appearance:server:clothingItemsPack", input[1])
                end
            end
        }
    end
    Interface.registerContext({ id = "illenium_appearance_clothing_items_menu", title = _L("clothingItems.menu.title"), options = options })
    Interface.showContext("illenium_appearance_clothing_items_menu")
end)

-- Put-on / take-off animations per slot (Config.ClothingItems.animations): { dict, clip, ms }
local ANIMATIONS = {
    component = {
        [1] = { "mp_masks@standard_car@ds@", "put_on_mask", 800 },
        [4] = { "re@construction", "out_of_breath", 1300 },
        [5] = { "anim@heists@ornate_bank@grab_cash", "intro", 1600 },
        [6] = { "random@domestic", "pickup_low", 1200 },
        [7] = { "clothingtie", "try_tie_positive_a", 2100 },
        [8] = { "clothingtie", "try_tie_negative_a", 1200 },
        [9] = { "clothingtie", "try_tie_negative_a", 1200 },
        [11] = { "clothingtie", "try_tie_negative_a", 1200 },
    },
    prop = {
        [0] = { "mp_masks@standard_car@ds@", "put_on_mask", 600 },
        [1] = { "clothingspecs", "take_off", 1400 },
        [2] = { "mp_cp_stolen_tut", "b_think", 900 },
        [6] = { "nmt_3_rcm-10", "cs_nigel_dual-10", 1200 },
        [7] = { "nmt_3_rcm-10", "cs_nigel_dual-10", 1200 },
    }
}

local function playChangeAnimation(kind, id)
    local anim = settings.animations and ANIMATIONS[kind] and ANIMATIONS[kind][id]
    if not anim or cache.vehicle or IsPedRagdoll(cache.ped) then
        return
    end
    local ok = pcall(lib.requestAnimDict, anim[1], 1000)
    if not ok then
        return
    end
    TaskPlayAnim(cache.ped, anim[1], anim[2], 3.0, 3.0, anim[3], 51, 0, false, false, false)
    RemoveAnimDict(anim[1])
    Wait(anim[3])
end

-- The server stored a piece worn from an item (or taken off): put it on; a new top also switches the arms (Config.AutoArms)
RegisterNetEvent("illenium-appearance:client:clothingItemsApply", function(kind, slot)
    if type(slot) ~= "table" then
        return
    end
    playChangeAnimation(kind, kind == "component" and slot.component_id or slot.prop_id)
    if kind == "component" then
        client.setPedComponent(cache.ped, slot)
        local arms = slot.component_id == 11 and client.applyAutoArms(cache.ped)
        if arms then
            TriggerServerEvent("illenium-appearance:server:clothingItemsArms", arms.component.drawable, arms.component.texture)
        end
    elseif kind == "prop" then
        client.setPedProp(cache.ped, slot)
    end
    Framework.CachePed()
    client.appearanceApplied("clothingItem")
end)

-- A character was loaded: the server reconciles its worn pieces and hands out pieces it still owes
AddEventHandler("illenium-appearance:client:appearanceApplied", function(_, source)
    if source == "load" then
        TriggerServerEvent("illenium-appearance:server:clothingItemsLoaded")
    end
end)
