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
if not outfitItem then return end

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

-- Packs a copy of one of the player's saved outfits into an outfitItem
RegisterNetEvent("illenium-appearance:server:packOutfit", function(outfitID)
    local src = source
    local citizenID = Framework.GetPlayerID(src)
    outfitID = Validation.ToInteger(outfitID)
    if not citizenID or not outfitID then
        return
    end
    local outfit = Database.PlayerOutfits.GetByIDAndCitizenID(outfitID, citizenID)
    if not outfit then
        return
    end
    local metadata = {
        description = string.format(_L("outfits.pack.itemDescription"), outfit.outfitname),
        outfitName = outfit.outfitname,
        outfit = {
            model = outfit.model,
            components = json.decode(outfit.components),
            props = json.decode(outfit.props)
        }
    }
    if inventory.AddItem(src, outfitItem, 1, metadata) then
        notify(src, "success", "success", outfit.outfitname)
    else
        notify(src, "failure", "error")
    end
end)
