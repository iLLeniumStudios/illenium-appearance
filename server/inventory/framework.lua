-- Inventories whose usable items are registered through the framework (qb-core / Qbox / ESX)

Inventory.RegisterAdapter("qb-inventory", {
    RegisterUsableItem = Inventory.RegisterFrameworkUsableItem,
    AddItem = function(src, itemName, count, metadata)
        return exports["qb-inventory"]:AddItem(src, itemName, count, nil, metadata, "illenium-appearance") and true or false
    end
})

Inventory.RegisterAdapter("qs-inventory", {
    RegisterUsableItem = Inventory.RegisterFrameworkUsableItem,
    AddItem = function(src, itemName, count, metadata)
        return exports["qs-inventory"]:AddItem(src, itemName, count, nil, metadata) and true or false
    end
})

Inventory.RegisterAdapter("codem-inventory", {
    RegisterUsableItem = Inventory.RegisterFrameworkUsableItem,
    AddItem = function(src, itemName, count, metadata)
        return exports["codem-inventory"]:AddItem(src, itemName, count, nil, metadata) and true or false
    end
})

-- core_inventory takes the player id as the inventory and has no slot parameter
Inventory.RegisterAdapter("core_inventory", {
    RegisterUsableItem = Inventory.RegisterFrameworkUsableItem,
    AddItem = function(src, itemName, count, metadata)
        return exports.core_inventory:addItem(src, itemName, count, metadata) and true or false
    end
})
