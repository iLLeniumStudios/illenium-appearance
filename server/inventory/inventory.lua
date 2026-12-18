-- Inventory adapters: one file per supported inventory resource (server/inventory/*.lua), selected by Config.Inventory.
-- Every item feature (the outfit bag, clothing as items) goes through Inventory.Get(). An adapter implements:
--   RegisterUsableItem(itemName, onUse)       onUse(src, item) runs when the player uses the item;
--                                             item = { name = string, slot = number|nil, metadata = table }
--   AddItem(src, itemName, count, metadata)   gives the item, returns true on success
--   GetItems(src, itemName)                   the player's stacks of the item: { { ref, count, metadata }, ... };
--                                             ref (slot, or core_inventory's stack id) addresses the stack in RemoveItem
--   RemoveItem(src, itemName, count, ref)     takes `count` from that stack, returns true on success
--   metadata = false                          the inventory stores no item metadata: only plain items (the outfit bag)
--                                             work, features that need metadata ask Inventory.GetWithMetadata
Inventory = {}

-- "auto" picks the first started (or starting) inventory in this order, else the first installed one. esx_inventory
-- (no item metadata) comes last, so any inventory with metadata installed next to it wins.
local INVENTORY_ORDER = { "ox_inventory", "qb-inventory", "qs-inventory", "core_inventory", "codem-inventory", "esx_inventory" }

local adapters = {}
local selectedAdapter, selectedName

function Inventory.RegisterAdapter(resourceName, adapter)
    adapters[resourceName] = adapter
end

-- Exact resource name: GetResourceState also answers for resources that only `provide` the name (some inventories provide ox_inventory)
local function isResourceInstalled(name)
    for i = 0, GetNumResources() - 1 do
        if GetResourceByFindIndex(i) == name then
            return true
        end
    end
    return false
end

-- The adapter of Config.Inventory, or false when no supported inventory is installed
function Inventory.Get()
    if selectedAdapter ~= nil then
        return selectedAdapter
    end
    local name = Config.Inventory
    if name == "auto" then
        local chosen
        for i = 1, #INVENTORY_ORDER do
            local candidate = INVENTORY_ORDER[i]
            if isResourceInstalled(candidate) then
                local state = GetResourceState(candidate)
                if state == "started" or state == "starting" then
                    chosen = candidate
                    break
                end
                chosen = chosen or candidate
            end
        end
        name = chosen or name
    end
    selectedAdapter, selectedName = adapters[name] or false, name
    if not selectedAdapter then
        print(("^1[illenium-appearance] No supported inventory found (Config.Inventory = %s); item features are disabled.^0"):format(tostring(Config.Inventory)))
    end
    return selectedAdapter
end

---The adapter when it stores item metadata, which `feature` (named in the console message) needs; else false
function Inventory.GetWithMetadata(feature)
    local adapter = Inventory.Get()
    if adapter and adapter.metadata == false then
        print(("^3[illenium-appearance] %s is disabled: %s stores no item metadata, which it needs (README \"esx_inventory\").^0"):format(feature, selectedName))
        return false
    end
    return adapter
end

-- qb-inventory, qs-inventory, core_inventory, codem-inventory and esx_inventory run usable items through the framework.
-- The item metadata is the item's `info` (qb-inventory, qs-inventory, codem-inventory) or `metadata` (core_inventory).
function Inventory.RegisterFrameworkUsableItem(itemName, onUse)
    local function use(src, item)
        local isTable = type(item) == "table"
        local metadata = isTable and (item.info or item.metadata)
        onUse(src, {
            name = itemName,
            slot = isTable and item.slot or nil,
            metadata = type(metadata) == "table" and metadata or {}
        })
    end
    if Framework.QBCore() then
        exports["qb-core"]:GetCoreObject().Functions.CreateUseableItem(itemName, use)
    elseif Framework.QBX() then
        exports.qbx_core:CreateUseableItem(itemName, use)
    elseif Framework.ESX() then
        -- ESX passes the item name first, the inventory's item data follows it
        exports["es_extended"]:getSharedObject().RegisterUsableItem(itemName, function(src, _, item)
            use(src, item)
        end)
    else
        print(("^1[illenium-appearance] Cannot make %s usable: this framework only supports ox_inventory.^0"):format(itemName))
    end
end
