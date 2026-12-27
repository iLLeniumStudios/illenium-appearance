-- Outfit bag (Config.OutfitBag): wearing a packed outfit item. The bag item itself opens the outfit menu (client/outfits.lua).
if not Config.OutfitBag.enabled or not Config.OutfitBag.outfitItem then return end

local client = client

RegisterNetEvent("illenium-appearance:client:wearPackedOutfit", function(outfit)
    -- A packed outfit only fits the model it was saved on; changing the model would need a saved appearance for it
    if client.getPedModel(cache.ped) ~= outfit.model then
        Interface.notify({
            title = _L("outfits.pack.wear.failure.title"),
            description = _L("outfits.pack.wear.failure.description"),
            type = "error",
            position = Config.NotifyOptions.position
        })
        return
    end
    TriggerEvent("illenium-appearance:client:changeOutfit", {
        name = outfit.name,
        model = outfit.model,
        components = outfit.components,
        props = outfit.props
    })
end)
