-- Whether the server found a supported inventory that stores item metadata (Config.Inventory); clothing items and
-- packing outfits need it
function client.hasItemInventory()
    return GlobalState["illenium-appearance:inventory"] == true
end

function CheckDuty()
    return not Config.OnDutyOnlyClothingRooms or (Config.OnDutyOnlyClothingRooms and client.job.onduty)
end

function IsPlayerAllowedForOutfitRoom(outfitRoom)
    local citizenIDs = outfitRoom.citizenIDs
    if not citizenIDs or #citizenIDs == 0 then
        return true
    end
    for i = 1, #citizenIDs, 1 do
        if Framework.IsPlayerAllowed(citizenIDs[i]) then
            return true
        end
    end
    return false
end

function GetPlayerJobOutfits(job)
    local outfits = {}
    local gender = Framework.GetGender()
    local gradeLevel = job and Framework.GetJobGrade() or Framework.GetGangGrade()
    local jobName = job and client.job.name or client.gang.name

    if Config.BossManagedOutfits then
        local mType = job and "Job" or "Gang"
        local result = lib.callback.await("illenium-appearance:server:getManagementOutfits", false, mType, gender) or {}
        for i = 1, #result, 1 do
            outfits[#outfits + 1] = {
                type = mType,
                -- Config.IssuedOutfits: what "take as item" names
                id = result[i].id,
                grade = result[i].grade,
                groupName = jobName,
                groupType = job and "job" or "gang",
                model = result[i].model,
                components = result[i].components,
                props = result[i].props,
                disableSave = true,
                name = result[i].name
            }
        end
    elseif Config.Outfits[jobName] and Config.Outfits[jobName][gender] then
        for i = 1, #Config.Outfits[jobName][gender], 1 do
            for _, v in pairs(Config.Outfits[jobName][gender][i].grades) do
                if v == gradeLevel then
                    outfits[#outfits + 1] = Config.Outfits[jobName][gender][i]
                    outfits[#outfits].gender = gender
                    outfits[#outfits].jobName = jobName
                    outfits[#outfits].groupType = job and "job" or "gang"
                end
            end
        end
    end

    return outfits
end

function OpenOutfitRoom(outfitRoom)
    local isAllowed = IsPlayerAllowedForOutfitRoom(outfitRoom)
    if isAllowed then
        OpenMenu(nil, "outfit")
    end
end

local SHOP_COST_KEYS = {
    clothing = "ClothingCost",
    barber = "BarberCost",
    tattoo = "TattooCost",
    surgeon = "SurgeonCost"
}

-- Displayed price of a shop type (the per-tattoo price with Config.ChargePerTattoo); Config.Stores[i].cost overrides it.
-- The server computes the charged price the same way.
function GetShopCost(shopType, storeIndex)
    local store = storeIndex and Config.Stores[storeIndex]
    if store and type(store.cost) == "number" and store.cost >= 0 then
        return store.cost
    end
    return Config[SHOP_COST_KEYS[shopType]] or 0
end

-- Store openers take the Config.Stores index of the store they were opened at (nil: default prices)
function OpenBarberShop(storeIndex)
    local config = GetDefaultConfig()
    config.headOverlays = true
    OpenShop(config, false, "barber", storeIndex)
end

function OpenTattooShop(storeIndex)
    local config = GetDefaultConfig()
    config.tattoos = true
    OpenShop(config, false, "tattoo", storeIndex)
end

function OpenSurgeonShop(storeIndex)
    local config = GetDefaultConfig()
    config.headBlend = true
    config.faceFeatures = true
    OpenShop(config, false, "surgeon", storeIndex)
end

-- Opens Config.Stores[storeIndex] (zones, targets and the radial menu)
function OpenStore(storeIndex)
    local storeType = Config.Stores[storeIndex].type
    if storeType == "clothing" then
        OpenMenu(false, "default", nil, storeIndex)
    elseif storeType == "barber" then
        OpenBarberShop(storeIndex)
    elseif storeType == "tattoo" then
        OpenTattooShop(storeIndex)
    elseif storeType == "surgeon" then
        OpenSurgeonShop(storeIndex)
    end
end

AddEventHandler("onResourceStop", function(resource)
    if resource == GetCurrentResourceName() then
        if Config.BossManagedOutfits then
            Management.RemoveItems()
        end
    end
end)
