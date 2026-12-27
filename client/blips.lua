local Blips = {}
local client = client
local ready = false -- the player's job and gang are known
local claimedBy -- the resource that draws the stores on its own map

local function ShowBlip(blipConfig, blip)
    if blip.job and blip.job ~= client.job.name then
        return false
    elseif blip.gang and blip.gang ~= client.gang.name then
        return false
    end

    if Config.RCoreTattoosCompatibility and blip.type == "tattoo" then
        return false
    end

    return (blipConfig.Show and blip.showBlip == nil) or blip.showBlip
end

local function CreateBlip(shopType, coords)
    local blipConfig = Config.Blips[shopType]
    local blip = AddBlipForCoord(coords.x, coords.y, coords.z)
    SetBlipSprite(blip, blipConfig.Sprite)
    SetBlipColour(blip, blipConfig.Color)
    SetBlipScale(blip, blipConfig.Scale)
    SetBlipAsShortRange(blip, true)
    -- A label per type: the game loses the name of many "STRING" blips made in one frame (citizenfx/fivem#3334)
    local label = "illenium_appearance_blip_" .. shopType
    AddTextEntry(label, blipConfig.Name)
    BeginTextCommandSetBlipName(label)
    EndTextCommandSetBlipName(blip)
    return blip
end

local function GetVisibleStores()
    local stores = {}
    for _, store in pairs(Config.Stores) do
        local blipConfig = Config.Blips[store.type]
        if ShowBlip(blipConfig, store) then
            -- Plain numbers: a vector reaches a JavaScript resource as undecoded bytes
            local coords = { x = store.coords.x, y = store.coords.y, z = store.coords.z }
            stores[#stores + 1] = { type = store.type, name = blipConfig.Name, coords = coords }
        end
    end
    return stores
end

function ResetBlips()
    if Config.ShowNearestShopOnly then
        return
    end

    for i = 1, #Blips do
        RemoveBlip(Blips[i])
    end
    Blips = {}
    ready = true

    local stores = GetVisibleStores()
    if claimedBy then
        TriggerEvent("illenium-appearance:client:storeBlipsChanged", stores)
        return
    end
    for i = 1, #stores do
        Blips[i] = CreateBlip(stores[i].type, stores[i].coords)
    end
end

-- A resource with a map of its own draws the stores until it stops: the blips here go, and it gets what they showed
-- (again with the storeBlipsChanged event). nil with Config.ShowNearestShopOnly, which keeps its own blips.
exports("claimStoreBlips", function()
    if Config.ShowNearestShopOnly then
        return nil
    end
    claimedBy = GetInvokingResource()
    for i = 1, #Blips do
        RemoveBlip(Blips[i])
    end
    Blips = {}
    return ready and GetVisibleStores() or {}
end)

AddEventHandler("onClientResourceStop", function(resource)
    if resource == claimedBy then
        claimedBy = nil
        ResetBlips()
    end
end)

local function ShowNearestShopBlip()
    for k in pairs(Config.Blips) do
        Blips[k] = 0
    end
    while true do
        local coords = GetEntityCoords(cache.ped)
        for shopType, blipConfig in pairs(Config.Blips) do
            local closest = 1000000
            local closestCoords

            for _, shop in pairs(Config.Stores) do
                if shop.type == shopType and ShowBlip(blipConfig, shop) then
                    local dist = #(coords - vector3(shop.coords.xyz))
                    if dist < closest then
                        closest = dist
                        closestCoords = shop.coords
                    end
                end
            end
            if DoesBlipExist(Blips[shopType]) then
                RemoveBlip(Blips[shopType])
            end

            if closestCoords then
                Blips[shopType] = CreateBlip(shopType, closestCoords)
            end
        end
        Wait(Config.NearestShopBlipUpdateDelay)
    end
end

if Config.ShowNearestShopOnly then
    CreateThread(ShowNearestShopBlip)
end
