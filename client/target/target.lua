if not Config.UseTarget then return end

local TargetPeds = {}
local TargetZones = {}
local FailedPedModels = {}

Target = {}

function Target.IsOX()
    return GetResourceState("ox_target") ~= "missing"
end

function Target.IsQB()
    return GetResourceState("qb-target") ~= "missing"
end

local function RemoveTargets()
    for i = 1, #TargetPeds, 1 do
        DeletePed(TargetPeds[i])
    end

    for i = 1, #TargetZones, 1 do
        Target.RemoveZone(TargetZones[i])
    end
end

AddEventHandler("onResourceStop", function(resource)
    if resource == GetCurrentResourceName() then
        if Target.IsTargetStarted() then
            RemoveTargets()
        end
    end
end)

local function CreatePedAtCoords(pedModel, coords, scenario)
    pedModel = type(pedModel) == "string" and joaat(pedModel) or pedModel
    if FailedPedModels[pedModel] then
        return nil
    end

    local loaded, err = pcall(lib.requestModel, pedModel)
    if not loaded then
        FailedPedModels[pedModel] = true
        print(("^3[illenium-appearance] Could not load target ped model %s, falling back to target zones: %s^0"):format(pedModel, err))
        return nil
    end

    local ped = CreatePed(0, pedModel, coords.x, coords.y, coords.z - 0.98, coords.w, false, false)
    TaskStartScenarioInPlace(ped, scenario, true)
    FreezeEntityPosition(ped, true)
    SetEntityVisible(ped, true)
    SetEntityInvincible(ped, true)
    PlaceObjectOnGroundProperly(ped)
    SetBlockingOfNonTemporaryEvents(ped, true)
    return ped
end

-- Creates a target ped when enabled; falls back to a zone if peds are disabled or the ped model fails to load
local function AddLocationTarget(usePed, pedModel, scenario, zoneName, v, parameters)
    if usePed then
        local ped = CreatePedAtCoords(pedModel, v.coords, scenario)
        if ped then
            TargetPeds[#TargetPeds + 1] = ped
            Target.AddTargetEntity(ped, parameters)
            return
        end
    end

    if v.usePoly then
        Target.AddPolyZone(zoneName, v.points, parameters)
    else
        Target.AddBoxZone(zoneName, v.coords, v.size, parameters)
    end
    TargetZones[#TargetZones + 1] = zoneName
end

local function SetupStoreTarget(targetConfig, action, k, v)
    local parameters = {
        options = {{
            type = "client",
            action = action,
            icon = targetConfig.icon,
            label = targetConfig.label
        }},
        distance = targetConfig.distance,
        rotation = v.rotation
    }

    AddLocationTarget(Config.EnablePedsForShops, v.targetModel or targetConfig.model, v.targetScenario or targetConfig.scenario, v.type .. k, v, parameters)
end

local function SetupStoreTargets()
    for k, v in pairs(Config.Stores) do
        local targetConfig = Config.TargetConfig[v.type]
        local action

        if v.type == "barber" then
            action = OpenBarberShop
        elseif v.type == "clothing" then
            action = function()
                TriggerEvent("illenium-appearance:client:openClothingShopMenu")
            end
        elseif v.type == "tattoo" then
            action = OpenTattooShop
        elseif v.type == "surgeon" then
            action = OpenSurgeonShop
        end

        if not (Config.RCoreTattoosCompatibility and v.type == "tattoo") then
            SetupStoreTarget(targetConfig, action, k, v)
        end
    end
end

local function SetupClothingRoomTargets()
    for k, v in pairs(Config.ClothingRooms) do
        local targetConfig = Config.TargetConfig["clothingroom"]
        local action = function()
            local outfits = GetPlayerJobOutfits(v.job)
            TriggerEvent("illenium-appearance:client:openJobOutfitsMenu", outfits)
        end

        local parameters = {
            options = {{
                type = "client",
                action = action,
                icon = targetConfig.icon,
                label = targetConfig.label,
                canInteract = v.job and CheckDuty or nil,
                job = v.job,
                gang = v.gang
            }},
            distance = targetConfig.distance,
            rotation = v.rotation
        }

        local key = "clothing_" .. (v.job or v.gang) .. k
        AddLocationTarget(Config.EnablePedsForClothingRooms, v.targetModel or targetConfig.model, v.targetScenario or targetConfig.scenario, key, v, parameters)
    end
end

local function SetupPlayerOutfitRoomTargets()
    for k, v in pairs(Config.PlayerOutfitRooms) do
        local targetConfig = Config.TargetConfig["playeroutfitroom"]

        local parameters = {
            options = {{
                type = "client",
                action = function()
                    OpenOutfitRoom(v)
                end,
                icon = targetConfig.icon,
                label = targetConfig.label,
                canInteract = function()
                    return IsPlayerAllowedForOutfitRoom(v)
                end
            }},
            distance = targetConfig.distance,
            rotation = v.rotation
        }

        AddLocationTarget(Config.EnablePedsForPlayerOutfitRooms, v.targetModel or targetConfig.model, v.targetScenario or targetConfig.scenario, "playeroutfitroom_" .. k, v, parameters)
    end
end

local function SetupTargets()
    SetupStoreTargets()
    SetupClothingRoomTargets()
    SetupPlayerOutfitRoomTargets()
end

CreateThread(function()
    if Config.UseTarget then
        SetupTargets()
    end
end)
