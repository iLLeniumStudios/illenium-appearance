if not Framework.QBLike() then return end

local client = client

-- Backwards Compatible Events

RegisterNetEvent("qb-clothing:client:openMenu", function()
    local config = GetDefaultConfig()
    config.ped = true
    config.headBlend = true
    config.faceFeatures = true
    config.headOverlays = true
    config.components = true
    config.props = true
    config.tattoos = true
    OpenShop(config, true, "all")
end)

RegisterNetEvent("qb-clothing:client:openOutfitMenu", function()
    OpenMenu(nil, "outfit")
end)

RegisterNetEvent("qb-clothing:client:loadOutfit", LoadJobOutfit)

-- qb-multicharacter character-select preview: data is the decoded active playerskins.skin (illenium appearance) for its own preview ped.
-- It spawns a random freemode model because it tonumber()s the stored model name, so only dress the ped when the model matches.
AddEventHandler("qb-clothing:client:loadPlayerClothing", function(data, ped)
    if type(data) ~= "table" or not ped or not DoesEntityExist(ped) then
        return
    end
    local model = data.model
    if type(model) == "string" then
        model = joaat(model)
    end
    if model and GetEntityModel(ped) ~= model then
        return
    end
    client.setPedAppearance(ped, data)
end)

RegisterNetEvent("qb-multicharacter:client:chooseChar", function()
    client.setPedTattoos(cache.ped, {})
    ClearPedDecorations(cache.ped)

    TriggerServerEvent("illenium-appearance:server:resetOutfitCache")
end)
