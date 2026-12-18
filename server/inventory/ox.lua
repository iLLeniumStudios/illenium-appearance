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
    end
})
