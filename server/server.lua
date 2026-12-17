local outfitCache = {}
local uniformCache = {}
local routingBuckets = {}

local MAX_NAME_LENGTH = 50 -- outfitname / name columns are varchar(50)
local UNIFORM_FIELDS = { "type", "name", "jobName", "gender", "label" }

-- Client values become SQL parameters: accept only scalars of the expected type (tables expand inside `?` placeholders)
local function toInteger(value)
    local number = tonumber(value)
    return number and math.tointeger(number)
end

local function isValidString(value, maxLength)
    if type(value) ~= "string" or value == "" then
        return false
    end
    -- varchar limits count characters, not bytes
    local length = utf8.len(value)
    return length ~= nil and length <= maxLength
end

local function isValidOutfitData(model, components, props)
    return isValidString(model, MAX_NAME_LENGTH) and type(components) == "table" and type(props) == "table"
end

local function isValidAppearance(appearance)
    return type(appearance) == "table" and type(appearance.model) == "string"
end

local function getMoneyForShop(shopType)
    local money = 0
    if shopType == "clothing" then
        money = Config.ClothingCost
    elseif shopType == "barber" then
        money = Config.BarberCost
    elseif shopType == "tattoo" then
        -- With ChargePerTattoo every tattoo is paid through payForTattoo, so the shop itself is free
        money = Config.ChargePerTattoo and 0 or Config.TattooCost
    elseif shopType == "surgeon" then
        money = Config.SurgeonCost
    end

    return money
end

local function chargePlayer(src, money)
    if money <= 0 then
        return true
    end
    return Framework.RemoveMoney(src, "cash", money)
end

local function getConfigTattoo(tattoo)
    if type(tattoo) ~= "table" then
        return
    end
    local zoneTattoos = Config.Tattoos[tattoo.zone]
    if type(zoneTattoos) ~= "table" then
        return
    end
    for i = 1, #zoneTattoos do
        if zoneTattoos[i].name == tattoo.name then
            return zoneTattoos[i]
        end
    end
end

local function getOutfitsForPlayer(citizenid)
    if outfitCache[citizenid] then
        return outfitCache[citizenid]
    end
    local outfits = {}
    local result = Database.PlayerOutfits.GetAllByCitizenID(citizenid) or {}
    for i = 1, #result, 1 do
        outfits[#outfits + 1] = {
            id = result[i].id,
            name = result[i].outfitname,
            model = result[i].model,
            components = json.decode(result[i].components),
            props = json.decode(result[i].props)
        }
    end
    outfitCache[citizenid] = outfits
    return outfits
end

local function hasReachedOutfitLimit(src, outfits)
    local maxOutfits = Config.MaxOutfits or 100
    if #outfits < maxOutfits then
        return false
    end
    lib.notify(src, {
        title = _L("outfits.save.limit.title"),
        description = string.format(_L("outfits.save.limit.description"), maxOutfits),
        type = "error",
        position = Config.NotifyOptions.position
    })
    return true
end

local function getGroup(src, mType)
    if mType == "Gang" then
        return Framework.GetGang(src)
    end
    return Framework.GetJob(src)
end

local function GenerateUniqueCode()
    local code, exists
    repeat
        code = GenerateNanoID(Config.OutfitCodeLength)
        exists = Database.PlayerOutfitCodes.GetByCode(code)
    until not exists
    return code
end

-- Callback(s)

lib.callback.register("illenium-appearance:server:generateOutfitCode", function(source, outfitID)
    local citizenID = Framework.GetPlayerID(source)
    outfitID = toInteger(outfitID)
    if not citizenID or not outfitID or not Database.PlayerOutfits.GetByIDAndCitizenID(outfitID, citizenID) then
        return
    end

    local existingOutfitCode = Database.PlayerOutfitCodes.GetByOutfitID(outfitID)
    if not existingOutfitCode then
        local code = GenerateUniqueCode()
        local id = Database.PlayerOutfitCodes.Add(outfitID, code)
        if not id then
            print("Something went wrong while generating outfit code")
            return
        end
        return code
    end
    return existingOutfitCode.code
end)

lib.callback.register("illenium-appearance:server:importOutfitCode", function(source, outfitName, outfitCode)
    local citizenID = Framework.GetPlayerID(source)
    if not citizenID or not isValidString(outfitName, MAX_NAME_LENGTH) or type(outfitCode) ~= "string" then
        return
    end
    local existingOutfitCode = Database.PlayerOutfitCodes.GetByCode(outfitCode)
    if not existingOutfitCode then
        return nil
    end

    local playerOutfit = Database.PlayerOutfits.GetByID(existingOutfitCode.outfitid)
    if not playerOutfit then
        return
    end

    if playerOutfit.citizenid == citizenID then return end -- Validation when someone tried to duplicate own outfit
    if Database.PlayerOutfits.GetByOutfit(outfitName, citizenID) then return end -- Validation duplicate outfit name, if validate on local id, someone can "spam error" server-sided

    local outfits = getOutfitsForPlayer(citizenID)
    if hasReachedOutfitLimit(source, outfits) then
        return
    end

    local id = Database.PlayerOutfits.Add(citizenID, outfitName, playerOutfit.model, playerOutfit.components, playerOutfit.props)

    if not id then
        print("Something went wrong while importing the outfit")
        return
    end

    outfits[#outfits + 1] = {
        id = id,
        name = outfitName,
        model = playerOutfit.model,
        components = json.decode(playerOutfit.components),
        props = json.decode(playerOutfit.props)
    }

    return true
end)

lib.callback.register("illenium-appearance:server:getAppearance", function(source, model)
    local citizenID = Framework.GetPlayerID(source)
    if not citizenID or (model ~= nil and type(model) ~= "string") then
        return
    end
    return Framework.GetAppearance(citizenID, model)
end)

lib.callback.register("illenium-appearance:server:hasMoney", function(source, shopType)
    local money = getMoneyForShop(shopType)
    if Framework.HasMoney(source, "cash", money) then
        return true, money
    else
        return false, money
    end
end)

lib.callback.register("illenium-appearance:server:payForTattoo", function(source, tattoo)
    local src = source
    -- Price and label come from the shared tattoo list, never from the client
    local configTattoo = getConfigTattoo(tattoo)
    if not configTattoo then
        return false
    end
    local cost = configTattoo.cost or Config.TattooCost

    if chargePlayer(src, cost) then
        lib.notify(src, {
            title = _L("purchase.tattoo.success.title"),
            description = string.format(_L("purchase.tattoo.success.description"), configTattoo.label, cost),
            type = "success",
            position = Config.NotifyOptions.position
        })
        return true
    else
        lib.notify(src, {
            title = _L("purchase.tattoo.failure.title"),
            description = _L("purchase.tattoo.failure.description"),
            type = "error",
            position = Config.NotifyOptions.position
        })
        return false
    end
end)

lib.callback.register("illenium-appearance:server:getOutfits", function(source)
    local citizenID = Framework.GetPlayerID(source)
    if not citizenID then
        return {}
    end
    return getOutfitsForPlayer(citizenID)
end)

lib.callback.register("illenium-appearance:server:getManagementOutfits", function(source, mType, gender)
    -- Clients send Framework.GetGender() ("Male"/"Female"); the column is matched case-insensitively
    if type(gender) == "string" then
        gender = gender:lower()
    end
    if (mType ~= "Job" and mType ~= "Gang") or (gender ~= nil and gender ~= "male" and gender ~= "female") then
        return {}
    end
    local job = getGroup(source, mType)
    if not job then
        return {}
    end

    local grade = tonumber(job.grade.level)
    local managementOutfits = {}
    local result = Database.ManagementOutfits.GetAllByJob(mType, job.name, gender)

    for i = 1, #result, 1 do
        if grade >= result[i].minrank then
            managementOutfits[#managementOutfits + 1] = {
                id = result[i].id,
                name = result[i].name,
                model = result[i].model,
                gender = result[i].gender,
                components = json.decode(result[i].components),
                props = json.decode(result[i].props)
            }
        end
    end
    return managementOutfits
end)

lib.callback.register("illenium-appearance:server:getUniform", function(source)
    local citizenID = Framework.GetPlayerID(source)
    if not citizenID then
        return
    end
    return uniformCache[citizenID]
end)

-- Free saves: character creation, ped menu and outfit changes. Paid shops go through purchaseAppearance.
RegisterServerEvent("illenium-appearance:server:saveAppearance", function(appearance)
    local src = source
    local citizenID = Framework.GetPlayerID(src)
    if citizenID and isValidAppearance(appearance) then
        Framework.SaveAppearance(appearance, citizenID)
    end
end)

-- Charges the shop price and saves the appearance only if the payment succeeded
lib.callback.register("illenium-appearance:server:purchaseAppearance", function(source, appearance, shopType)
    local src = source
    local citizenID = Framework.GetPlayerID(src)
    if not citizenID or not isValidAppearance(appearance) then
        return false
    end

    local money = getMoneyForShop(shopType)
    if not chargePlayer(src, money) then
        lib.notify(src, {
            title = _L("purchase.store.failure.title"),
            description = _L("purchase.store.failure.description"),
            type = "error",
            position = Config.NotifyOptions.position
        })
        return false
    end

    if money > 0 then
        lib.notify(src, {
            title = _L("purchase.store.success.title"),
            description = string.format(_L("purchase.store.success.description"), money, shopType),
            type = "success",
            position = Config.NotifyOptions.position
        })
    end
    Framework.SaveAppearance(appearance, citizenID)
    return true
end)

RegisterNetEvent("illenium-appearance:server:saveOutfit", function(name, model, components, props)
    local src = source
    local citizenID = Framework.GetPlayerID(src)
    if not citizenID or not isValidString(name, MAX_NAME_LENGTH) or not isValidOutfitData(model, components, props) then
        return
    end
    local outfits = getOutfitsForPlayer(citizenID)
    if hasReachedOutfitLimit(src, outfits) then
        return
    end
    local id = Database.PlayerOutfits.Add(citizenID, name, model, json.encode(components), json.encode(props))
    if not id then
        return
    end
    outfits[#outfits + 1] = {
        id = id,
        name = name,
        model = model,
        components = components,
        props = props
    }
    lib.notify(src, {
        title = _L("outfits.save.success.title"),
        description = string.format(_L("outfits.save.success.description"), name),
        type = "success",
        position = Config.NotifyOptions.position
    })
end)

RegisterNetEvent("illenium-appearance:server:updateOutfit", function(id, model, components, props)
    local src = source
    local citizenID = Framework.GetPlayerID(src)
    id = toInteger(id)
    if not citizenID or not id or not isValidOutfitData(model, components, props) then
        return
    end
    local outfits = getOutfitsForPlayer(citizenID)
    local affectedRows = Database.PlayerOutfits.Update(id, citizenID, model, json.encode(components), json.encode(props))
    if not affectedRows or affectedRows < 1 then return end
    local outfitName = ""
    for i = 1, #outfits, 1 do
        local outfit = outfits[i]
        if outfit.id == id then
            outfit.model = model
            outfit.components = components
            outfit.props = props
            outfitName = outfit.name
            break
        end
    end
    lib.notify(src, {
        title = _L("outfits.update.success.title"),
        description = string.format(_L("outfits.update.success.description"), outfitName),
        type = "success",
        position = Config.NotifyOptions.position
    })
end)

RegisterNetEvent("illenium-appearance:server:saveManagementOutfit", function(outfitData)
    local src = source
    if not Config.BossManagedOutfits or type(outfitData) ~= "table" then
        return
    end
    local mType = outfitData.Type
    if (mType ~= "Job" and mType ~= "Gang") or not Framework.IsBoss(src, mType) then
        return
    end
    local minRank = toInteger(outfitData.MinRank)
    if not minRank or minRank < 0 or not isValidString(outfitData.Name, MAX_NAME_LENGTH)
        or (outfitData.Gender ~= "male" and outfitData.Gender ~= "female")
        or not isValidOutfitData(outfitData.Model, outfitData.Components, outfitData.Props) then
        return
    end
    -- The outfit always belongs to the boss's own job / gang
    outfitData.JobName = getGroup(src, mType).name
    outfitData.MinRank = minRank

    local id = Database.ManagementOutfits.Add(outfitData)
    if not id then
        return
    end

    lib.notify(src, {
        title = _L("outfits.save.success.title"),
            description = string.format(_L("outfits.save.success.description"), outfitData.Name),
        type = "success",
        position = Config.NotifyOptions.position
    })
end)

RegisterNetEvent("illenium-appearance:server:deleteManagementOutfit", function(id)
    local src = source
    id = toInteger(id)
    if not Config.BossManagedOutfits or not id then
        return
    end
    local outfit = Database.ManagementOutfits.GetByID(id)
    if not outfit or not Framework.IsBoss(src, outfit.type) or getGroup(src, outfit.type).name ~= outfit.job_name then
        return
    end
    Database.ManagementOutfits.DeleteByID(id)
end)

RegisterNetEvent("illenium-appearance:server:syncUniform", function(uniform)
    local src = source
    local citizenID = Framework.GetPlayerID(src)
    if not citizenID then
        return
    end
    if type(uniform) ~= "table" then
        uniformCache[citizenID] = nil
        return
    end
    local sanitizedUniform = {}
    for i = 1, #UNIFORM_FIELDS do
        local field = UNIFORM_FIELDS[i]
        if isValidString(uniform[field], 100) then
            sanitizedUniform[field] = uniform[field]
        end
    end
    uniformCache[citizenID] = sanitizedUniform
end)

RegisterNetEvent("illenium-appearance:server:deleteOutfit", function(id)
    local src = source
    local citizenID = Framework.GetPlayerID(src)
    id = toInteger(id)
    if not citizenID or not id then
        return
    end
    local affectedRows = Database.PlayerOutfits.DeleteByID(id, citizenID)
    if not affectedRows or affectedRows < 1 then
        return
    end
    Database.PlayerOutfitCodes.DeleteByOutfitID(id)

    local outfits = outfitCache[citizenID]
    if not outfits then
        return
    end
    for k, v in ipairs(outfits) do
        if v.id == id then
            table.remove(outfits, k)
            break
        end
    end
end)

-- Also called by framework layers whose logout clears the character before the client can ask (ox_core)
function ResetOutfitCache(citizenID)
    if citizenID then
        outfitCache[citizenID] = nil
    end
end

RegisterNetEvent("illenium-appearance:server:resetOutfitCache", function()
    ResetOutfitCache(Framework.GetPlayerID(source))
end)

if Framework.QBLike() then
    -- Fired before the player object is removed; the client's reset request can arrive too late
    AddEventHandler("QBCore:Server:OnPlayerUnload", function(src)
        ResetOutfitCache(Framework.GetPlayerID(src))
    end)
end

-- Character creation instance: remember where the player came from so Reset cannot be used to leave another resource's instance
RegisterNetEvent("illenium-appearance:server:ChangeRoutingBucket", function()
    local src = source
    if routingBuckets[src] then
        return
    end
    routingBuckets[src] = GetPlayerRoutingBucket(src)
    SetPlayerRoutingBucket(src, src)
end)

RegisterNetEvent("illenium-appearance:server:ResetRoutingBucket", function()
    local src = source
    local previousBucket = routingBuckets[src]
    if not previousBucket then
        return
    end
    routingBuckets[src] = nil
    -- Already in the creation bucket (e.g. a character selection instance keyed by player id): return to the default bucket
    if previousBucket == src then
        previousBucket = 0
    end
    SetPlayerRoutingBucket(src, previousBucket)
end)

AddEventHandler("playerDropped", function()
    routingBuckets[source] = nil
end)

if Config.EnablePedMenu then
    lib.addCommand("pedmenu", {
        help = _L("commands.pedmenu.title"),
        params = {
            {
                name = "playerID",
                type = "number",
                help = "Target player's server id",
                optional = true
            },
        },
        restricted = Config.PedMenuGroup
    }, function(source, args)
        local target = source
        if args.playerID then
            local citizenID = Framework.GetPlayerID(args.playerID)
            if citizenID then
                target = args.playerID
            else
                lib.notify(source, {
                    title = _L("commands.pedmenu.failure.title"),
                    description = _L("commands.pedmenu.failure.description"),
                    type = "error",
                    position = Config.NotifyOptions.position
                })
                return
            end
        end
        TriggerClientEvent("illenium-appearance:client:openClothingShopMenu", target, true)
    end)
end

if Config.EnableJobOutfitsCommand then
    lib.addCommand("joboutfits", { help = _L("commands.joboutfits.title"), }, function(source)
        TriggerClientEvent("illenium-apearance:client:outfitsCommand", source, true)
    end)

    lib.addCommand("gangoutfits", { help = _L("commands.gangoutfits.title"), }, function(source)
        TriggerClientEvent("illenium-apearance:client:outfitsCommand", source)
    end)
end

lib.addCommand("reloadskin", { help = _L("commands.reloadskin.title") }, function(source)
    TriggerClientEvent("illenium-appearance:client:reloadSkin", source)
end)

lib.addCommand("clearstuckprops", { help = _L("commands.clearstuckprops.title") }, function(source)
    TriggerClientEvent("illenium-appearance:client:ClearStuckProps", source)
end)

lib.versionCheck("iLLeniumStudios/illenium-appearance")
