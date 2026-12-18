-- Outfit bag items (Config.OutfitBag; idea from Epixx1337/qbx_appearance, reimplemented). Item definitions: README "Outfit bag".
if not Config.OutfitBag.enabled then return end

local inventory = Inventory.Get()
if not inventory then return end

if Config.OutfitBag.item then
    inventory.RegisterUsableItem(Config.OutfitBag.item, function(src)
        TriggerClientEvent("illenium-appearance:client:openOutfitMenu", src)
    end)
end

local outfitItem = Config.OutfitBag.outfitItem
if not outfitItem or not Inventory.GetWithMetadata("Config.OutfitBag.outfitItem") then return end

-- The item metadata holds the clothes of a saved outfit (hair and makeup stay with the wearer):
-- { outfitName = string, outfit = { model = string, components = table, props = table } }
inventory.RegisterUsableItem(outfitItem, function(src, item)
    local outfit = item.metadata.outfit
    if type(outfit) ~= "table" or type(outfit.model) ~= "string" or type(outfit.components) ~= "table" or type(outfit.props) ~= "table" then
        return
    end
    TriggerClientEvent("illenium-appearance:client:wearPackedOutfit", src, {
        name = item.metadata.outfitName,
        model = outfit.model,
        components = outfit.components,
        props = outfit.props
    })
end)

local function notify(src, key, notifyType, ...)
    lib.notify(src, {
        title = _L(("outfits.pack.%s.title"):format(key)),
        description = string.format(_L(("outfits.pack.%s.description"):format(key)), ...),
        type = notifyType,
        position = Config.NotifyOptions.position
    })
end

local PACK_INTERVAL_MS = 2000
local lastPack = {} -- [src] = GetGameTimer() of the last packed outfit

AddEventHandler("playerDropped", function()
    lastPack[source] = nil
end)

local function holdsBag(src)
    for _, stack in ipairs(inventory.GetItems(src, Config.OutfitBag.item) or {}) do
        if (tonumber(stack.count) or 0) > 0 then
            return true
        end
    end
    return false
end

-- Packs a copy of one of the player's saved outfits into an outfitItem. Needs the bag item when Config.OutfitBag.item
-- is set; one outfit per PACK_INTERVAL_MS.
RegisterNetEvent("illenium-appearance:server:packOutfit", function(outfitID)
    local src = source
    local citizenID = Framework.GetPlayerID(src)
    outfitID = Validation.ToInteger(outfitID)
    if not citizenID or not outfitID then
        return
    end
    local now = GetGameTimer()
    if lastPack[src] and now - lastPack[src] < PACK_INTERVAL_MS then
        return
    end
    lastPack[src] = now
    if Config.OutfitBag.item and not holdsBag(src) then
        notify(src, "noBag", "error")
        return
    end
    local outfit = Database.PlayerOutfits.GetByIDAndCitizenID(outfitID, citizenID)
    if not outfit then
        return
    end
    -- Rows saved before slots were sanitized may hold anything: only valid slots reach the item
    local okComponents, components = pcall(json.decode, outfit.components)
    local okProps, props = pcall(json.decode, outfit.props)
    components = okComponents and Validation.SanitizeComponents(components)
    props = okProps and Validation.SanitizeProps(props)
    if not components or not props then
        notify(src, "failure", "error")
        return
    end
    -- Item descriptions are rendered as markdown by inventories
    local name = SanitizeDisplayText(outfit.outfitname, 50)
    local metadata = {
        description = string.format(_L("outfits.pack.itemDescription"), name),
        outfitName = name,
        outfit = {
            model = outfit.model,
            components = components,
            props = props
        }
    }
    if inventory.AddItem(src, outfitItem, 1, metadata) then
        notify(src, "success", "success", name)
    else
        notify(src, "failure", "error")
    end
end)
