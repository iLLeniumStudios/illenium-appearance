local outfitCache = {}
local uniformCache = {}
local routingBuckets = {}
local tattooLedgers = {} -- [src] = tattoos paid since the last settle (one shop visit), see payForTattoo / settleTattoos

local MAX_NAME_LENGTH = 50 -- outfitname / name columns are varchar(50)
local MAX_HAIR_JSON_LENGTH = 255 -- player_outfits.hair is varchar(255)
local MAX_HEAD_OVERLAYS_JSON_LENGTH = 1000 -- player_outfits.headoverlays is varchar(1000)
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

local MAX_OUTFIT_JSON_LENGTH = 60000 -- outfit components / props columns are text (65535 bytes)

local function isValidOutfitData(model, components, props)
    return isValidString(model, MAX_NAME_LENGTH) and type(components) == "table" and type(props) == "table"
        and #json.encode(components) <= MAX_OUTFIT_JSON_LENGTH and #json.encode(props) <= MAX_OUTFIT_JSON_LENGTH
end

local function isValidAppearance(appearance)
    return type(appearance) == "table" and type(appearance.model) == "string"
end

-- Drawable, texture and color indexes; the bounds keep the stored JSON small
local function toIndex(value)
    local number = toInteger(value)
    return number and number >= -1 and number <= 65535 and number or nil
end

-- The sanitizers return nil when there is nothing to store and false when the data is malformed
local function sanitizeHair(hair)
    if hair == nil then
        return
    end
    if type(hair) ~= "table" then
        return false
    end
    local style, texture, color, highlight = toIndex(hair.style), toIndex(hair.texture), toIndex(hair.color), toIndex(hair.highlight)
    if not (style and texture and color and highlight) then
        return false
    end
    -- Optional addon collection reference ("" = base game) so the hair survives drawable index shifts; dropped when invalid
    -- collectionDrawable is the style the reference was read for; the client only uses the reference while they match
    local collection, localIndex, collectionDrawable = hair.collection, toInteger(hair.localIndex), toInteger(hair.collectionDrawable)
    -- Printable ASCII without quotes / backslashes, so the JSON stays within the varchar(255) column
    if type(collection) ~= "string" or #collection > 64 or collection:find("[^\32-\126]") or collection:find("[\"\\]") or not localIndex or localIndex < 0 or localIndex > 65535
        or not collectionDrawable or collectionDrawable < 0 or collectionDrawable > 65535 then
        collection, localIndex, collectionDrawable = nil, nil, nil
    end
    return { style = style, texture = texture, color = color, highlight = highlight, collection = collection, localIndex = localIndex, collectionDrawable = collectionDrawable }
end

-- Keeps only the overlays listed in Config.OutfitHeadOverlays
local function sanitizeHeadOverlays(headOverlays)
    if headOverlays == nil then
        return
    end
    if type(headOverlays) ~= "table" then
        return false
    end
    local sanitized, count = {}, 0
    for i = 1, #Config.OutfitHeadOverlays do
        local name = Config.OutfitHeadOverlays[i]
        local overlay = headOverlays[name]
        if overlay ~= nil then
            if type(overlay) ~= "table" then
                return false
            end
            local style, color, secondColor, opacity = toIndex(overlay.style), toIndex(overlay.color), toIndex(overlay.secondColor), tonumber(overlay.opacity)
            if not (style and color and secondColor and opacity and opacity >= 0 and opacity <= 1) then
                return false
            end
            sanitized[name] = { style = style, opacity = math.floor(opacity * 100 + 0.5) / 100, color = color, secondColor = secondColor }
            count = count + 1
        end
    end
    return count > 0 and sanitized or nil
end

-- Hair and makeup sent with a player outfit (Config.OutfitsIncludeHairAndMakeup). Returns the sanitized tables and their JSON columns,
-- or nil when the data is malformed. Both are optional: non-freemode peds send neither.
local function getOutfitHairAndMakeup(hair, headOverlays)
    local data = { hair = sanitizeHair(hair), headOverlays = sanitizeHeadOverlays(headOverlays) }
    if data.hair == false or data.headOverlays == false then
        return
    end
    local columns = {
        hair = data.hair and json.encode(data.hair),
        headOverlays = data.headOverlays and json.encode(data.headOverlays)
    }
    if (columns.hair and #columns.hair > MAX_HAIR_JSON_LENGTH) or (columns.headOverlays and #columns.headOverlays > MAX_HEAD_OVERLAYS_JSON_LENGTH) then
        return
    end
    return data, columns
end

local function decodeColumn(value)
    return value and json.decode(value)
end

local SHOP_COST_KEYS = {
    clothing = "ClothingCost",
    barber = "BarberCost",
    tattoo = "TattooCost",
    surgeon = "SurgeonCost"
}
local STORE_DISTANCE_TOLERANCE = 15.0 -- metres around the store zone (target distance, peds standing at the edge)

-- Distance from the player to the store's zone edge, or nil when the store has no position
local function getStoreDistance(playerCoords, store)
    if not store.coords then
        return
    end
    local center = vector3(store.coords.x, store.coords.y, store.coords.z)
    local radius = store.size and #(vector3(store.size.x, store.size.y, store.size.z)) / 2 or 0.0
    if store.points then
        for i = 1, #store.points do
            local point = store.points[i]
            radius = math.max(radius, #(vector3(point.x, point.y, point.z or center.z) - center))
        end
    end
    return #(playerCoords - center) - radius
end

-- The store is resolved on the server: the client's index is used when the player is at that store, otherwise the
-- nearest store of this type the player is at. Nil (default prices) away from every store or without OneSync.
local function getValidStoreIndex(src, storeIndex, shopType)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then
        return
    end
    local playerCoords = GetEntityCoords(ped)

    storeIndex = toInteger(storeIndex)
    local store = storeIndex and Config.Stores[storeIndex]
    if store and store.type == shopType then
        local distance = getStoreDistance(playerCoords, store)
        if distance and distance <= STORE_DISTANCE_TOLERANCE then
            return storeIndex
        end
    end

    local nearestIndex, nearestDistance
    for i = 1, #Config.Stores do
        if Config.Stores[i].type == shopType then
            local distance = getStoreDistance(playerCoords, Config.Stores[i])
            if distance and distance <= STORE_DISTANCE_TOLERANCE and (not nearestDistance or distance < nearestDistance) then
                nearestIndex, nearestDistance = i, distance
            end
        end
    end
    return nearestIndex
end

-- Config.Stores[i].cost overrides the shop type's price; storeIndex must come from getValidStoreIndex
local function getShopTypeCost(shopType, storeIndex)
    local storeCost = storeIndex and Config.Stores[storeIndex].cost
    if type(storeCost) == "number" and storeCost >= 0 then
        return storeCost
    end
    return Config[SHOP_COST_KEYS[shopType]] or 0
end

local function getMoneyForShop(shopType, storeIndex)
    if not SHOP_COST_KEYS[shopType] then
        return 0
    end
    -- With ChargePerTattoo every tattoo is paid through payForTattoo, so the shop itself is free
    if shopType == "tattoo" and Config.ChargePerTattoo then
        return 0
    end
    return getShopTypeCost(shopType, storeIndex)
end

local function chargePlayer(src, money)
    if money <= 0 then
        return true
    end
    return Framework.RemoveMoney(src, "cash", money)
end

local function getTattooKey(zone, name)
    return ("%s:%s"):format(zone, name)
end

-- Set of tattoo keys in an appearance; malformed entries are ignored
local function getAppearanceTattooKeys(appearance)
    local keys = {}
    local tattoos = type(appearance) == "table" and appearance.tattoos
    if type(tattoos) ~= "table" then
        return keys
    end
    for zone, zoneTattoos in pairs(tattoos) do
        if type(zoneTattoos) == "table" then
            for i = 1, #zoneTattoos do
                local tattoo = zoneTattoos[i]
                if type(tattoo) == "table" and type(tattoo.name) == "string" then
                    keys[getTattooKey(type(tattoo.zone) == "string" and tattoo.zone or zone, tattoo.name)] = true
                end
            end
        end
    end
    return keys
end

-- Ends a tattoo visit: refunds what was paid in it but is not in the kept appearance (nil = nothing kept).
-- Amounts only ever come from the ledger, so a settle can never pay out more than was charged.
local function settleTattoos(src, keptAppearance)
    local ledger = tattooLedgers[src]
    if not ledger then
        return
    end
    tattooLedgers[src] = nil

    local kept = keptAppearance and getAppearanceTattooKeys(keptAppearance) or {}
    local refund, count = 0, 0
    for key, cost in pairs(ledger.paid) do
        if not kept[key] and cost > 0 then
            refund = refund + cost
            count = count + 1
        end
    end
    if refund <= 0 then
        return
    end
    if Framework.AddMoney(src, "cash", refund) then
        lib.notify(src, {
            title = _L("purchase.tattoo.refund.title"),
            description = string.format(_L("purchase.tattoo.refund.description"), refund, count),
            type = "inform",
            position = Config.NotifyOptions.position
        })
    else
        print(("^1[illenium-appearance] Failed to refund $%s of unused tattoos to player %s^0"):format(refund, src))
    end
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
            props = json.decode(result[i].props),
            hair = Config.OutfitsIncludeHairAndMakeup and decodeColumn(result[i].hair) or nil,
            headOverlays = Config.OutfitsIncludeHairAndMakeup and decodeColumn(result[i].headoverlays) or nil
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

    -- Shared outfits keep the hair and makeup they were saved with (already validated on save)
    local id = Database.PlayerOutfits.Add(citizenID, outfitName, playerOutfit.model, playerOutfit.components, playerOutfit.props, playerOutfit.hair, playerOutfit.headoverlays)

    if not id then
        print("Something went wrong while importing the outfit")
        return
    end

    outfits[#outfits + 1] = {
        id = id,
        name = outfitName,
        model = playerOutfit.model,
        components = json.decode(playerOutfit.components),
        props = json.decode(playerOutfit.props),
        hair = Config.OutfitsIncludeHairAndMakeup and decodeColumn(playerOutfit.hair) or nil,
        headOverlays = Config.OutfitsIncludeHairAndMakeup and decodeColumn(playerOutfit.headoverlays) or nil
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

lib.callback.register("illenium-appearance:server:hasMoney", function(source, shopType, storeIndex)
    local money = getMoneyForShop(shopType, getValidStoreIndex(source, storeIndex, shopType))
    if Framework.HasMoney(source, "cash", money) then
        return true, money
    else
        return false, money
    end
end)

lib.callback.register("illenium-appearance:server:payForTattoo", function(source, tattoo, storeIndex)
    local src = source
    -- Price and label come from the shared tattoo list, never from the client
    local configTattoo = getConfigTattoo(tattoo)
    if not configTattoo then
        return false
    end
    local key = getTattooKey(tattoo.zone, configTattoo.name)

    local ledger = tattooLedgers[src]
    if not ledger then
        ledger = { paid = {} }
        tattooLedgers[src] = ledger
        -- Tattoos the character already owns are free to re-apply after removing them in the shop
        local citizenID = Framework.GetPlayerID(src)
        local savedAppearance = citizenID and Framework.GetAppearance(citizenID)
        -- The database call yields: the visit may have been settled meanwhile
        if tattooLedgers[src] ~= ledger then
            return false
        end
        ledger.owned = getAppearanceTattooKeys(savedAppearance)
    end
    if not ledger.owned or ledger.owned[key] or ledger.paid[key] then
        -- Owned or already paid during this visit (removed and re-added); not ready yet: refuse without charging
        return ledger.owned ~= nil
    end

    local cost = configTattoo.cost or getShopTypeCost("tattoo", getValidStoreIndex(src, storeIndex, "tattoo"))
    -- Reserve the entry before charging so a parallel request for the same tattoo cannot charge twice
    ledger.paid[key] = 0
    if chargePlayer(src, cost) then
        ledger.paid[key] = cost
        lib.notify(src, {
            title = _L("purchase.tattoo.success.title"),
            description = string.format(_L("purchase.tattoo.success.description"), configTattoo.label, cost),
            type = "success",
            position = Config.NotifyOptions.position
        })
        return true
    else
        ledger.paid[key] = nil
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

-- manage: the boss management menu lists every outfit of the group, regardless of the grade range
lib.callback.register("illenium-appearance:server:getManagementOutfits", function(source, mType, gender, manage)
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
    local showAll = manage == true and Framework.IsBoss(source, mType)
    local managementOutfits = {}
    local result = Database.ManagementOutfits.GetAllByJob(mType, job.name, gender)

    for i = 1, #result, 1 do
        local maxRank = result[i].maxrank
        if showAll or (grade >= result[i].minrank and (maxRank == nil or grade <= maxRank)) then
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
        -- Settle before the saving yield so a cancel arriving meanwhile cannot refund what is being saved
        settleTattoos(src, appearance)
        Framework.SaveAppearance(appearance, citizenID)
    else
        settleTattoos(src)
    end
end)

-- Customization closed without saving: refund every tattoo paid during the visit
RegisterNetEvent("illenium-appearance:server:cancelTattoos", function()
    settleTattoos(source)
end)

-- Charges the shop price and saves the appearance only if the payment succeeded
lib.callback.register("illenium-appearance:server:purchaseAppearance", function(source, appearance, shopType, storeIndex)
    local src = source
    local citizenID = Framework.GetPlayerID(src)
    if not citizenID or not isValidAppearance(appearance) then
        settleTattoos(src)
        return false
    end

    storeIndex = getValidStoreIndex(src, storeIndex, shopType)
    local money = getMoneyForShop(shopType, storeIndex)
    if not chargePlayer(src, money) then
        -- The client restores the look from before the shop, so nothing paid in it is kept
        settleTattoos(src)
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
    -- The stored look before this purchase, read on the server so event consumers can trust it
    local previousAppearance = Framework.GetAppearance(citizenID)
    settleTattoos(src, appearance)
    Framework.SaveAppearance(appearance, citizenID)

    -- Local event for other server resources (e.g. clothes as items); never registered as a net event
    TriggerEvent("illenium-appearance:server:shopPurchased", src, {
        shopType = shopType,
        storeIndex = storeIndex,
        price = money,
        previousAppearance = previousAppearance,
        appearance = appearance
    })
    return true
end)

RegisterNetEvent("illenium-appearance:server:saveOutfit", function(name, model, components, props, hair, headOverlays)
    local src = source
    local citizenID = Framework.GetPlayerID(src)
    if not citizenID or not isValidString(name, MAX_NAME_LENGTH) or not isValidOutfitData(model, components, props) then
        return
    end
    local hairAndMakeup, hairAndMakeupColumns = {}, {}
    if Config.OutfitsIncludeHairAndMakeup then
        hairAndMakeup, hairAndMakeupColumns = getOutfitHairAndMakeup(hair, headOverlays)
        if not hairAndMakeup then
            return
        end
    end
    local outfits = getOutfitsForPlayer(citizenID)
    if hasReachedOutfitLimit(src, outfits) then
        return
    end
    local id = Database.PlayerOutfits.Add(citizenID, name, model, json.encode(components), json.encode(props), hairAndMakeupColumns.hair, hairAndMakeupColumns.headOverlays)
    if not id then
        return
    end
    outfits[#outfits + 1] = {
        id = id,
        name = name,
        model = model,
        components = components,
        props = props,
        hair = hairAndMakeup.hair,
        headOverlays = hairAndMakeup.headOverlays
    }
    lib.notify(src, {
        title = _L("outfits.save.success.title"),
        description = string.format(_L("outfits.save.success.description"), name),
        type = "success",
        position = Config.NotifyOptions.position
    })
end)

RegisterNetEvent("illenium-appearance:server:updateOutfit", function(id, model, components, props, hair, headOverlays)
    local src = source
    local citizenID = Framework.GetPlayerID(src)
    id = toInteger(id)
    if not citizenID or not id or not isValidOutfitData(model, components, props) then
        return
    end
    -- With the option off, the stored hair and makeup are left untouched
    local hairAndMakeup, hairAndMakeupColumns
    if Config.OutfitsIncludeHairAndMakeup then
        hairAndMakeup, hairAndMakeupColumns = getOutfitHairAndMakeup(hair, headOverlays)
        if not hairAndMakeup then
            return
        end
    end
    local outfits = getOutfitsForPlayer(citizenID)
    local affectedRows = Database.PlayerOutfits.Update(id, citizenID, model, json.encode(components), json.encode(props), hairAndMakeupColumns)
    if not affectedRows or affectedRows < 1 then return end
    local outfitName = ""
    for i = 1, #outfits, 1 do
        local outfit = outfits[i]
        if outfit.id == id then
            outfit.model = model
            outfit.components = components
            outfit.props = props
            if hairAndMakeup then
                outfit.hair = hairAndMakeup.hair
                outfit.headOverlays = hairAndMakeup.headOverlays
            end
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
    -- Optional upper bound: nil shows the outfit to every grade from minRank up
    local maxRank = outfitData.MaxRank ~= nil and toInteger(outfitData.MaxRank) or nil
    if outfitData.MaxRank ~= nil and (not maxRank or not minRank or maxRank < minRank) then
        return
    end
    if not minRank or minRank < 0 or not isValidString(outfitData.Name, MAX_NAME_LENGTH)
        or (outfitData.Gender ~= "male" and outfitData.Gender ~= "female")
        or not isValidOutfitData(outfitData.Model, outfitData.Components, outfitData.Props) then
        return
    end
    -- The outfit always belongs to the boss's own job / gang
    outfitData.JobName = getGroup(src, mType).name
    outfitData.MinRank = minRank
    outfitData.MaxRank = maxRank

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
    -- Only new characters (no saved appearance yet) may enter the private creation bucket
    local citizenID = Framework.GetPlayerID(src)
    if not citizenID then
        return
    end
    -- ESX may store an empty skin ('{}') for new characters: only an appearance with a model counts as saved
    local savedAppearance = Framework.GetAppearance(citizenID)
    if type(savedAppearance) == "table" and savedAppearance.model then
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
    tattooLedgers[source] = nil
end)

-- Whether a resource with exactly this name runs; GetResourceState alone also reports resources that only `provide` it
local function isResourceRunning(name)
    for i = 0, GetNumResources() - 1 do
        if GetResourceByFindIndex(i) == name then
            local state = GetResourceState(name)
            return state == "started" or state == "starting"
        end
    end
    return false
end

if Config.EnablePedMenu then
    local pedMenuCommands = "pedmenu"
    -- ESX players know the menu as esx_skin's /skin; only take the name when esx_skin itself is not running
    if Framework.ESX() and not isResourceRunning("esx_skin") then
        pedMenuCommands = { "pedmenu", "skin" }
    end
    lib.addCommand(pedMenuCommands, {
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
        TriggerClientEvent("illenium-appearance:client:outfitsCommand", source, true)
    end)

    lib.addCommand("gangoutfits", { help = _L("commands.gangoutfits.title"), }, function(source)
        TriggerClientEvent("illenium-appearance:client:outfitsCommand", source)
    end)
end

lib.addCommand("reloadskin", { help = _L("commands.reloadskin.title") }, function(source)
    TriggerClientEvent("illenium-appearance:client:reloadSkin", source)
end)

lib.addCommand("clearstuckprops", { help = _L("commands.clearstuckprops.title") }, function(source)
    TriggerClientEvent("illenium-appearance:client:ClearStuckProps", source)
end)

lib.versionCheck("iLLeniumStudios/illenium-appearance")
