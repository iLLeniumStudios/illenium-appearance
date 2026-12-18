-- Inventories whose usable items are registered through the framework (qb-core / Qbox / ESX)

-- qb-inventory, qs-inventory and codem-inventory list a player's items of one name as qb-core item tables:
-- { name, amount, slot, info }; info is the metadata (codem-inventory may store "" for none)
local function listQBItems(items)
    local list = {}
    for _, item in pairs(type(items) == "table" and items or {}) do
        if type(item) == "table" and item.slot then
            list[#list + 1] = {
                ref = item.slot,
                count = tonumber(item.amount) or 1,
                metadata = type(item.info) == "table" and item.info or {}
            }
        end
    end
    return list
end

Inventory.RegisterAdapter("qb-inventory", {
    RegisterUsableItem = Inventory.RegisterFrameworkUsableItem,
    AddItem = function(src, itemName, count, metadata)
        return exports["qb-inventory"]:AddItem(src, itemName, count, nil, metadata, "illenium-appearance") and true or false
    end,
    GetItems = function(src, itemName)
        return listQBItems(exports["qb-inventory"]:GetItemsByName(src, itemName))
    end,
    RemoveItem = function(src, itemName, count, ref)
        return exports["qb-inventory"]:RemoveItem(src, itemName, count, ref, "illenium-appearance") and true or false
    end
})

Inventory.RegisterAdapter("qs-inventory", {
    RegisterUsableItem = Inventory.RegisterFrameworkUsableItem,
    AddItem = function(src, itemName, count, metadata)
        return exports["qs-inventory"]:AddItem(src, itemName, count, nil, metadata) and true or false
    end,
    GetItems = function(src, itemName)
        return listQBItems(exports["qs-inventory"]:GetItemsByName(src, itemName))
    end,
    RemoveItem = function(src, itemName, count, ref)
        return exports["qs-inventory"]:RemoveItem(src, itemName, count, ref) and true or false
    end
})

Inventory.RegisterAdapter("codem-inventory", {
    RegisterUsableItem = Inventory.RegisterFrameworkUsableItem,
    AddItem = function(src, itemName, count, metadata)
        return exports["codem-inventory"]:AddItem(src, itemName, count, nil, metadata) and true or false
    end,
    GetItems = function(src, itemName)
        return listQBItems(exports["codem-inventory"]:GetItemsByName(src, itemName))
    end,
    RemoveItem = function(src, itemName, count, ref)
        return exports["codem-inventory"]:RemoveItem(src, itemName, count, ref) and true or false
    end
})

-- esx_inventory is the UI of es_extended's own inventory, which keeps one count per item name and no metadata: the
-- outfit bag works, packed outfits and clothing items are disabled (Inventory.GetWithMetadata). The stack ref is the name.
local ESX

local function getESXPlayer(src)
    ESX = ESX or exports["es_extended"]:getSharedObject()
    return ESX.GetPlayerFromId(src)
end

local function getESXItemCount(player, itemName)
    local item = player.getInventoryItem(itemName)
    return item and tonumber(item.count) or 0
end

Inventory.RegisterAdapter("esx_inventory", {
    metadata = false,
    RegisterUsableItem = Inventory.RegisterFrameworkUsableItem,
    -- es_extended before 1.16 returns nothing from addInventoryItem / removeInventoryItem: the count tells what happened
    AddItem = function(src, itemName, count)
        local player = getESXPlayer(src)
        if not player or not player.canCarryItem(itemName, count) then
            return false
        end
        local before = getESXItemCount(player, itemName)
        player.addInventoryItem(itemName, count)
        return getESXItemCount(player, itemName) == before + count
    end,
    GetItems = function(src, itemName)
        local player = getESXPlayer(src)
        local count = player and getESXItemCount(player, itemName) or 0
        if count < 1 then
            return {}
        end
        return { { ref = itemName, count = count, metadata = {} } }
    end,
    RemoveItem = function(src, itemName, count)
        local player = getESXPlayer(src)
        if not player then
            return false
        end
        local before = getESXItemCount(player, itemName)
        if before < count then
            return false
        end
        player.removeInventoryItem(itemName, count)
        return getESXItemCount(player, itemName) == before - count
    end
})

-- core_inventory takes the player id as the inventory and has no slot parameter; a stack is addressed by its unique id
-- ("<item>-<unique string>"), which removeItemExact takes
Inventory.RegisterAdapter("core_inventory", {
    RegisterUsableItem = Inventory.RegisterFrameworkUsableItem,
    AddItem = function(src, itemName, count, metadata)
        return exports.core_inventory:addItem(src, itemName, count, metadata) and true or false
    end,
    GetItems = function(src, itemName)
        local list = {}
        for _, item in pairs(exports.core_inventory:getItems(src, itemName) or {}) do
            if type(item) == "table" and item.id then
                list[#list + 1] = {
                    ref = item.id,
                    count = tonumber(item.amount) or 1,
                    metadata = type(item.metadata) == "table" and item.metadata or {}
                }
            end
        end
        return list
    end,
    RemoveItem = function(src, _, count, ref)
        return exports.core_inventory:removeItemExact(src, ref, count) and true or false
    end
})
