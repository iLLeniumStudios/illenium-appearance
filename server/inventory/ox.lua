local usableItems = {}
local listening = false

-- Items need `consume = 0` in their ox_inventory definition: ox_inventory then plays the use animation and fires
-- ox_inventory:usedItem (a server-only event) with the metadata of the slot as stored on the server
local function onItemUsed(playerId, name, slot, metadata)
    local onUse = usableItems[name]
    if onUse and type(playerId) == "number" then
        onUse(playerId, { name = name, slot = slot, metadata = metadata or {} })
    end
end

Inventory.RegisterAdapter("ox_inventory", {
    RegisterUsableItem = function(itemName, onUse)
        usableItems[itemName] = onUse
        if not listening then
            listening = true
            AddEventHandler("ox_inventory:usedItem", onItemUsed)
        end
    end,
    AddItem = function(src, itemName, count, metadata)
        return (exports.ox_inventory:AddItem(src, itemName, count, metadata)) == true
    end,
    GetItems = function(src, itemName)
        local list = {}
        for _, slot in pairs(exports.ox_inventory:GetSlotsWithItem(src, itemName) or {}) do
            list[#list + 1] = { ref = slot.slot, count = slot.count, metadata = type(slot.metadata) == "table" and slot.metadata or {} }
        end
        return list
    end,
    -- Without metadata ox_inventory matches every stack of the item, so `ref` picks the slot
    RemoveItem = function(src, itemName, count, ref)
        return (exports.ox_inventory:RemoveItem(src, itemName, count, nil, ref)) == true
    end
})
