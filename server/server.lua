local outfitCache = {}
local uniformCache = {}
local routingBuckets = {}
local tattooLedgers = {} -- [src] = tattoos paid since the last settle (one shop visit), see payForTattoo / settleTattoos

local MAX_NAME_LENGTH = 50 -- outfitname / name columns are varchar(50)
local MAX_HAIR_JSON_LENGTH = 255 -- player_outfits.hair is varchar(255)
local MAX_HEAD_OVERLAYS_JSON_LENGTH = 1000 -- player_outfits.headoverlays is varchar(1000)
local UNIFORM_FIELDS = { "type", "name", "jobName", "gender", "label", "group" }

-- Client value checks shared with the appearance saves (server/validation.lua)
local toInteger, toIndex, sanitizeHair = Validation.ToInteger, Validation.ToIndex, Validation.SanitizeHair

local function isValidString(value, maxLength)
    if type(value) ~= "string" or value == "" then
        return false
    end
    -- varchar limits count characters, not bytes
    local length = utf8.len(value)
    return length ~= nil and length <= maxLength
end

local MAX_OUTFIT_JSON_LENGTH = 60000 -- outfit components / props columns are text (65535 bytes)

-- Outfit names are shown to other players (sharing, packed items): see SanitizeDisplayText. nil when the name is not a
-- string of 1 to MAX_NAME_LENGTH characters or nothing is left.
local function sanitizeOutfitName(name)
    if not isValidString(name, MAX_NAME_LENGTH) then
        return
    end
    local sanitized = SanitizeDisplayText(name, MAX_NAME_LENGTH)
    return sanitized ~= "" and sanitized or nil
end

-- The clothes of an outfit with only valid slots (server/validation.lua), as tables and JSON columns; nil when malformed
local function sanitizeOutfitData(model, components, props)
    if not isValidString(model, MAX_NAME_LENGTH) or model:find("[^%w_%-]") then
        return
    end
    components, props = Validation.SanitizeComponents(components), Validation.SanitizeProps(props)
    if not components or not props then
        return
    end
    local data = { components = components, props = props, componentsJson = json.encode(components), propsJson = json.encode(props) }
    if #data.componentsJson > MAX_OUTFIT_JSON_LENGTH or #data.propsJson > MAX_OUTFIT_JSON_LENGTH then
        return
    end
    return data
end

-- Inserts a player outfit; nil when the database refuses it (e.g. a name its collation considers taken)
local function insertPlayerOutfit(...)
    local ok, id = pcall(Database.PlayerOutfits.Add, ...)
    if not ok then
        print(("^1[illenium-appearance] Failed to insert an outfit: %s^0"):format(id))
        return
    end
    return id
end

-- The sanitizers return nil when there is nothing to store and false when the data is malformed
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

-- OneSync knows the player's ped on the server; without it the location of a purchase cannot be checked
local function canLocatePlayer(src)
    local ped = GetPlayerPed(src)
    return ped ~= nil and ped ~= 0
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

local function chargePlayer(src, money, account)
    if money <= 0 then
        return true
    end
    return Framework.RemoveMoney(src, account or "cash", money)
end

-- Config.ShopPayment.accounts: nil picks the first (default) account; an account outside the list is refused (nil)
local function getPaymentAccount(account)
    local accounts = Config.ShopPayment.accounts or {}
    if account == nil then
        return accounts[1] or "cash"
    end
    for i = 1, #accounts do
        if accounts[i] == account then
            return account
        end
    end
end

-- Config.ClothingPrices.perPiece without clothing items: the changed pieces of a clothing purchase, priced like the
-- clothing items shop prices them (free pieces and removed props cost nothing). Returns the cart lines and their total.
local function priceChangedPieces(stored, merged, storeIndex)
    local lines, total = {}, 0
    local store = storeIndex and Config.Stores[storeIndex]
    for _, change in ipairs(Validation.GetChangedPieces(stored, merged)) do
        local piece = ClothingItems.PieceFromSlot(merged.model, change.kind, change.id, change.current)
        local free = not piece or piece.drawable < 0 or ClothingItems.IsFreePiece(piece) ~= false
        local price = free and 0 or Pricing.GetPiecePrice(piece, store, Prices.GetOverrides())
        lines[#lines + 1] = {
            kind = change.kind,
            id = change.id,
            drawable = piece and piece.drawable or -1,
            texture = piece and piece.texture or 0,
            label = piece and piece.drawable >= 0 and ClothingItems.GetPieceLabel(piece) or _L(("clothingItems.slots.%s_%d"):format(change.kind, change.id)),
            price = price,
            status = free and "free" or "buy"
        }
        total = total + price
    end
    return lines, total
end

local function isPricedPerPiece(shopType, stored, clothingPlan)
    return shopType == "clothing" and not clothingPlan and Config.ClothingPrices.perPiece == true and not Validation.IsNewCharacter(stored)
end

local getTattooKey, getAppearanceTattooKeys, getConfigTattoo = Validation.GetTattooKey, Validation.GetOwnedTattoos, Validation.GetConfigTattoo

-- Detaches the player's tattoo visit, so a cancel or another save arriving while a save yields cannot settle it twice
local function takeTattooLedger(src)
    local ledger = tattooLedgers[src]
    tattooLedgers[src] = nil
    return ledger
end

-- Ends a tattoo visit: refunds what was paid in it but is not in the kept appearance (nil = nothing kept).
-- Amounts only ever come from the ledger, so a settle can never pay out more than was charged.
local function settleLedger(src, ledger, keptAppearance)
    if not ledger then
        return
    end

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

local function settleTattoos(src, keptAppearance)
    settleLedger(src, takeTattooLedger(src), keptAppearance)
end

---The character leaves (logout, framework layers): an unfinished tattoo visit is paid back while its money is still loaded
function EndTattooVisit(src)
    settleTattoos(src)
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

-- Management outfits of a job / gang visible at `grade`; showAll lists every outfit regardless of the grade range
local function getManagementOutfitList(mType, jobName, gender, grade, showAll)
    local managementOutfits = {}
    local result = Database.ManagementOutfits.GetAllByJob(mType, jobName, gender)
    for i = 1, #result, 1 do
        local maxRank = result[i].maxrank
        if showAll or (grade >= result[i].minrank and (maxRank == nil or grade <= maxRank)) then
            managementOutfits[#managementOutfits + 1] = {
                id = result[i].id,
                name = result[i].name,
                grade = tonumber(result[i].minrank) or 0,
                model = result[i].model,
                gender = result[i].gender,
                components = json.decode(result[i].components),
                props = json.decode(result[i].props)
            }
        end
    end
    return managementOutfits
end

-- Hair and makeup saved with a player outfit come from the stored appearance of that model, never from the client
-- (a client value could launder any hair into an outfit and then be worn for free). Returns {}, {} when there is none.
local function getStoredOutfitHairAndMakeup(citizenID, model)
    if model ~= "mp_m_freemode_01" and model ~= "mp_f_freemode_01" then
        return {}, {}
    end
    local appearance = Framework.GetAppearance(citizenID, model)
    if type(appearance) ~= "table" or appearance.model ~= model then
        return {}, {}
    end
    local hairAndMakeup, columns = getOutfitHairAndMakeup(appearance.hair, appearance.headOverlays)
    if not hairAndMakeup then
        return {}, {}
    end
    return hairAndMakeup, columns
end

-- name, or name with a " (n)" suffix when the player already has an outfit called that (names are compared
-- case-insensitively, and like the database's collation does)
local function getUniqueOutfitName(citizenID, outfits, name)
    local taken = {}
    for i = 1, #outfits do
        taken[outfits[i].name:lower()] = true
    end
    local function isFree(candidate)
        return not taken[candidate:lower()] and not Database.PlayerOutfits.GetByOutfit(candidate, citizenID)
    end
    if isFree(name) then
        return name
    end
    for n = 2, 99 do
        local suffix = (" (%d)"):format(n)
        local base = name
        local cut = utf8.offset(name, MAX_NAME_LENGTH - #suffix + 1)
        if cut then
            base = name:sub(1, cut - 1)
        end
        local candidate = base .. suffix
        if isFree(candidate) then
            return candidate
        end
    end
end

local function notifyOutfitShare(src, key, notifyType, ...)
    lib.notify(src, {
        title = _L(("outfits.share.%s.title"):format(key)),
        description = string.format(_L(("outfits.share.%s.description"):format(key)), ...),
        type = notifyType,
        position = Config.NotifyOptions.position
    })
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
    outfitName = sanitizeOutfitName(outfitName)
    if not citizenID or not outfitName or type(outfitCode) ~= "string" then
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
    local id = insertPlayerOutfit(citizenID, outfitName, playerOutfit.model, playerOutfit.components, playerOutfit.props, playerOutfit.hair, playerOutfit.headoverlays)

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

-- Opening a shop: true and the price, or false, the price and why ("notAtStore": the purchase would be refused there,
-- see purchaseAppearance; nil: not enough cash). The client ignores the answer for the ped menu.
lib.callback.register("illenium-appearance:server:hasMoney", function(source, shopType, storeIndex)
    storeIndex = getValidStoreIndex(source, storeIndex, shopType)
    local money = getMoneyForShop(shopType, storeIndex)
    if SHOP_COST_KEYS[shopType] and not storeIndex and Config.PurchaseRequiresStore and canLocatePlayer(source) then
        return false, money, "notAtStore"
    end
    -- Any account the shop may charge (Config.ShopPayment)
    for _, account in ipairs(Config.ShopPayment.accounts or {}) do
        if Framework.HasMoney(source, account, money) then
            return true, money
        end
    end
    return false, money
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
        ledger = { paid = {}, pending = {} }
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
    -- Another payment for this tattoo is running: answer with its result once it is known (never charge twice)
    local running = ledger.pending[key]
    if running then
        return Citizen.Await(running)
    end
    if not ledger.owned or ledger.owned[key] or ledger.paid[key] then
        -- Owned or already paid during this visit (removed and re-added); not ready yet: refuse without charging
        return ledger.owned ~= nil
    end

    local cost = configTattoo.cost or getShopTypeCost("tattoo", getValidStoreIndex(src, storeIndex, "tattoo"))
    -- Reserved before charging; only a completed charge enters ledger.paid (what saves keep and settles refund)
    local payment = promise.new()
    ledger.pending[key] = payment
    local charged = chargePlayer(src, cost)
    ledger.pending[key] = nil
    payment:resolve(charged == true)
    if charged and tattooLedgers[src] ~= ledger then
        -- The visit ended while the charge ran: nobody would keep or refund this tattoo
        ledger.paid = { [key] = cost }
        settleLedger(src, ledger)
        return false
    end
    if charged then
        ledger.paid[key] = cost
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

    local showAll = manage == true and Framework.IsBoss(source, mType)
    return getManagementOutfitList(mType, job.name, gender, tonumber(job.grade.level), showAll)
end)

-- Outfits of the player's job / gang that need a higher grade: { { name, grade } }, never their clothes (locker rooms list them)
lib.callback.register("illenium-appearance:server:getLockedOutfits", function(source, mType, gender)
    if (mType ~= "Job" and mType ~= "Gang") or (gender ~= "Male" and gender ~= "Female") then
        return {}
    end
    local group = getGroup(source, mType)
    if not group then
        return {}
    end
    local grade = tonumber(group.grade.level) or 0
    local locked = {}
    for _, outfit in ipairs(Database.ManagementOutfits.GetAllByJob(mType, group.name, gender:lower())) do
        local needed = tonumber(outfit.minrank) or 0
        if needed > grade then
            locked[#locked + 1] = { name = outfit.name, grade = needed }
        end
    end
    return locked
end)

-- Group outfits (exports getGroupOutfits / openGroupOutfits): the work outfits of a job or gang the player belongs to, which
-- need not be their current job / gang. Returns nil when the player is not a member. gender: Framework.GetGender() ("Male" / "Female")
lib.callback.register("illenium-appearance:server:getGroupOutfits", function(source, groupName, groupType, gender)
    if not isValidString(groupName, MAX_NAME_LENGTH) or (groupType ~= nil and groupType ~= "job" and groupType ~= "gang")
        or (gender ~= "Male" and gender ~= "Female") then
        return
    end
    local group, mType = Framework.GetGroupMembership(source, groupName, groupType)
    if not group then
        return
    end
    local grade = tonumber(group.grade.level)
    local outfits = {}
    if Config.BossManagedOutfits then
        local result = getManagementOutfitList(mType, group.name, gender:lower(), grade, false)
        for i = 1, #result do
            outfits[i] = {
                type = mType,
                group = group.name,
                name = result[i].name,
                model = result[i].model,
                components = result[i].components,
                props = result[i].props,
                disableSave = true
            }
        end
        return outfits
    end
    local configOutfits = Config.Outfits[group.name] and Config.Outfits[group.name][gender] or {}
    for i = 1, #configOutfits do
        local outfit = configOutfits[i]
        for _, outfitGrade in pairs(outfit.grades) do
            if outfitGrade == grade then
                outfits[#outfits + 1] = {
                    name = outfit.name,
                    outfitData = outfit.outfitData,
                    grades = outfit.grades,
                    gender = gender,
                    jobName = group.name
                }
                break
            end
        end
    end
    return outfits
end)

lib.callback.register("illenium-appearance:server:getUniform", function(source)
    local citizenID = Framework.GetPlayerID(source)
    if not citizenID then
        return
    end
    return uniformCache[citizenID]
end)

-- Appearance saves (README "Appearance save rules")

-- localeKey: a locale entry with title and description
local function notifyError(src, localeKey)
    lib.notify(src, {
        title = _L(localeKey .. ".title"),
        description = _L(localeKey .. ".description"),
        type = "error",
        position = Config.NotifyOptions.position
    })
end

-- A look forced by another resource (server/exports.lua setRequiredAppearance) must not be stored over the character's own
local function isAppearanceLocked(src)
    if IsAppearanceRequired(src) then
        notifyError(src, "requiredAppearance")
        return true
    end
    return false
end

local function logRejectedSave(src, path, err)
    print(("^3[illenium-appearance] Rejected %s of player %s: %s^0"):format(path, src, err))
end

-- The database did not store the appearance (Framework.SaveAppearance returned false)
local function notifySaveFailed(src, path)
    print(("^1[illenium-appearance] Failed to store the %s of player %s^0"):format(path, src))
    notifyError(src, "saveFailed")
end

-- The server stored (or kept) another look than the one the client shows: re-apply it there and tell the player once.
-- Never sent when nothing was dropped, so the ped is not reloaded for nothing. quiet: the player was already told why
-- (clothing items listed as missing).
local function correctClientAppearance(src, appearance, quiet)
    if not quiet then
        notifyError(src, "saveRejected")
    end
    if type(appearance) == "table" and appearance.model then
        TriggerClientEvent("illenium-appearance:client:setPlayerAppearance", src, appearance)
    end
end

-- Free saves: character creation, the ped menu, outfit changes, esx_skin:save and esx_skin's SaveOutfit export. Outside a
-- creation or edit window only the clothes change (Validation.ResolveFreeSave). Returns true and the stored appearance,
-- or false.
function SaveFreeAppearance(src, appearance)
    local ledger = takeTattooLedger(src)
    local citizenID = Framework.GetPlayerID(src)
    if not citizenID or isAppearanceLocked(src) then
        settleLedger(src, ledger)
        return false
    end
    local editWindow = Validation.ConsumeEditWindow(src, citizenID)
    return Validation.RunInOrder(citizenID, function()
        -- Another character by the time this queued save runs: neither its money nor its items pay for this one
        if Framework.GetPlayerID(src) ~= citizenID then
            settleLedger(src, ledger)
            return false
        end
        local stored = Framework.GetAppearance(citizenID)
        local result, err, diverged, clothingPlan = Validation.ResolveFreeSave(src, citizenID, appearance, {
            stored = stored,
            editWindow = editWindow,
            paidTattoos = ledger and ledger.paid,
            outfits = Config.OutfitsIncludeHairAndMakeup and getOutfitsForPlayer(citizenID) or nil
        })
        if not result then
            settleLedger(src, ledger)
            logRejectedSave(src, "free save", err)
            -- The client already wears the refused look: put the saved one back
            correctClientAppearance(src, stored)
            return false
        end
        -- Config.ClothingItems: worn items leave the inventory, replaced owned pieces go back to it
        if clothingPlan and ClothingItems.Commit(src, clothingPlan, result) then
            diverged = true
        end
        if not ClothingItems.SaveLook(clothingPlan, result, citizenID) then
            -- Nothing of this save is kept: tattoos paid in the visit are refunded, taken items go back
            if clothingPlan then
                ClothingItems.Rollback(src, clothingPlan)
            end
            settleLedger(src, ledger)
            notifySaveFailed(src, "free save")
            correctClientAppearance(src, stored, true)
            return false
        end
        settleLedger(src, ledger, result)
        if clothingPlan then
            ClothingItems.Finish(src, clothingPlan)
        end
        if diverged then
            correctClientAppearance(src, result, clothingPlan and ClothingItems.HasNotice(clothingPlan))
        end
        return true, result
    end)
end

RegisterServerEvent("illenium-appearance:server:saveAppearance", function(appearance)
    SaveFreeAppearance(source, appearance)
end)

-- Customization closed without saving: refund every tattoo paid during the visit
RegisterNetEvent("illenium-appearance:server:cancelTattoos", function()
    settleTattoos(source)
end)

-- Charges the shop price and saves the stored appearance with only the sections this shop type sells
-- (Validation.ResolvePurchase); nothing is charged when the purchase is rejected
-- account: one of Config.ShopPayment.accounts (nil = the first)
lib.callback.register("illenium-appearance:server:purchaseAppearance", function(source, appearance, shopType, storeIndex, account)
    local src = source
    -- The client restores the look from before the shop on failure, so nothing paid in the visit is kept then
    local ledger = takeTattooLedger(src)
    local citizenID = Framework.GetPlayerID(src)
    account = getPaymentAccount(account)
    if not citizenID or not SHOP_COST_KEYS[shopType] or not account or isAppearanceLocked(src) then
        settleLedger(src, ledger)
        return false
    end

    storeIndex = getValidStoreIndex(src, storeIndex, shopType)
    -- Without OneSync (no server-side ped) the location cannot be checked: the purchase is charged at the default price
    if not storeIndex and Config.PurchaseRequiresStore and canLocatePlayer(src) then
        settleLedger(src, ledger)
        notifyError(src, "purchase.store.notAtStore")
        return false
    end

    return Validation.RunInOrder(citizenID, function()
        -- Another character by the time this queued save runs: neither its money nor its items pay for this one
        if Framework.GetPlayerID(src) ~= citizenID then
            settleLedger(src, ledger)
            return false
        end
        -- The stored look before this purchase, read on the server so event consumers can trust it
        local previousAppearance = Framework.GetAppearance(citizenID)
        local merged, err, diverged, clothingPlan = Validation.ResolvePurchase(src, appearance, shopType, previousAppearance, ledger and ledger.paid, storeIndex)
        if not merged then
            settleLedger(src, ledger)
            logRejectedSave(src, ("purchase (%s)"):format(shopType), err)
            -- The client puts back the look from before the shop when the purchase fails
            notifyError(src, "saveRejected")
            return false
        end

        -- Config.ClothingItems / Config.ClothingPrices.perPiece: every new piece is charged on top of the store price
        local pieceLines, piecesPrice
        if clothingPlan then
            pieceLines, piecesPrice = ClothingItems.Lines(clothingPlan), clothingPlan.price
        elseif isPricedPerPiece(shopType, previousAppearance, clothingPlan) then
            pieceLines, piecesPrice = priceChangedPieces(previousAppearance, merged, storeIndex)
        end
        local money = getMoneyForShop(shopType, storeIndex) + (piecesPrice or 0)
        if not chargePlayer(src, money, account) then
            settleLedger(src, ledger)
            notifyError(src, "purchase.store.failure")
            return false
        end

        if clothingPlan and ClothingItems.Commit(src, clothingPlan, merged) then
            diverged = true
        end
        if not ClothingItems.SaveLook(clothingPlan, merged, citizenID) then
            -- Nothing was bought: refund the price and the visit's tattoos, taken items go back; the client restores
            -- the look from before the shop
            if clothingPlan then
                ClothingItems.Rollback(src, clothingPlan)
            end
            if money > 0 and not Framework.AddMoney(src, account, money) then
                print(("^1[illenium-appearance] Failed to refund $%s of a failed purchase to player %s^0"):format(money, src))
            end
            settleLedger(src, ledger)
            notifySaveFailed(src, ("purchase (%s)"):format(shopType))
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
        settleLedger(src, ledger, merged)
        if clothingPlan then
            ClothingItems.Finish(src, clothingPlan)
        end
        if diverged then
            correctClientAppearance(src, merged, clothingPlan and ClothingItems.HasNotice(clothingPlan))
        end

        -- Local event for other server resources (e.g. clothes as items); never registered as a net event
        TriggerEvent("illenium-appearance:server:shopPurchased", src, {
            shopType = shopType,
            storeIndex = storeIndex,
            price = money,
            account = account,
            -- Clothing shops priced per piece: { kind, id, drawable, texture, label, price, status } of every changed slot
            pieces = pieceLines,
            previousAppearance = previousAppearance,
            appearance = merged,
            changedPieces = Validation.GetChangedPieces(previousAppearance, merged),
            -- Config.ClothingItems: item metadata of the pieces bought, taken from the inventory and given back
            clothingItems = clothingPlan and ClothingItems.Summary(clothingPlan) or nil
        })
        return true
    end)
end)

-- What saving `appearance` in this shop would cost, computed like purchaseAppearance without charging or storing
-- anything: { base, total, account, accounts, short, lines = { { kind, id, drawable, texture, label, price, status } } }.
-- account: the one the player picked (nil: the default); short: it does not hold the total.
-- Clothing shops list every changed piece (status "free", "owned", "buy", "missing", "blocked"); other shops only the base.
-- nil when the request is invalid (no character, unknown shop, appearance refused).
lib.callback.register("illenium-appearance:server:quotePurchase", function(source, appearance, shopType, storeIndex, account)
    local citizenID = Framework.GetPlayerID(source)
    account = getPaymentAccount(account)
    if not citizenID or not SHOP_COST_KEYS[shopType] or not account or type(appearance) ~= "table" then
        return
    end
    storeIndex = getValidStoreIndex(source, storeIndex, shopType)
    return Validation.RunInOrder(citizenID, function()
        local stored = Framework.GetAppearance(citizenID)
        local quote = { base = getMoneyForShop(shopType, storeIndex), lines = {}, account = account, accounts = Config.ShopPayment.accounts }
        local function finish(total)
            quote.total = total
            quote.short = total > 0 and not Framework.HasMoney(source, account, total)
            return quote
        end
        if Validation.IsNewCharacter(stored) or shopType ~= "clothing" then
            return finish(quote.base)
        end
        local merged, _, _, clothingPlan = Validation.ResolvePurchase(source, appearance, shopType, stored, nil, storeIndex)
        if not merged then
            return
        end
        local total = 0
        if clothingPlan then
            quote.lines, total = ClothingItems.Lines(clothingPlan), clothingPlan.price
        elseif isPricedPerPiece(shopType, stored, clothingPlan) then
            quote.lines, total = priceChangedPieces(stored, merged, storeIndex)
        end
        return finish(quote.base + total)
    end)
end)

local MAX_PRICED_PIECES = 200

-- Prices of new pieces for the editor's grid (NUI API 2 appearance_get_thumbnails `prices`): the same rules the quote and
-- the purchase use (Pricing.GetPiecePrice with the store and the runtime overrides); free pieces cost 0. Only in
-- clothing stores that price per piece (clothing items or Config.ClothingPrices.perPiece); nil elsewhere.
-- slots: { { drawable, texture, collection?, localIndex?, collectionDrawable? } } of one component / prop slot
lib.callback.register("illenium-appearance:server:pricePieces", function(source, model, kind, id, slots, shopType, storeIndex)
    id = toInteger(id)
    if shopType ~= "clothing" or (kind ~= "component" and kind ~= "prop") or not id or type(model) ~= "string" or type(slots) ~= "table" then
        return
    end
    if not ClothingItems.IsActive(model) and Config.ClothingPrices.perPiece ~= true then
        return
    end
    storeIndex = getValidStoreIndex(source, storeIndex, shopType)
    local store = storeIndex and Config.Stores[storeIndex]
    local overrides = Prices.GetOverrides()
    local prices = {}
    for i = 1, math.min(#slots, MAX_PRICED_PIECES) do
        local piece = ClothingItems.PieceFromSlot(model, kind, id, slots[i])
        local priced = piece and piece.drawable >= 0 and ClothingItems.IsFreePiece(piece) == false
        prices[i] = priced and Pricing.GetPiecePrice(piece, store, overrides) or 0
    end
    return prices
end)

-- Saves a new player outfit; returns true, or nil and the reason: "invalid", "exists" (name taken, compared like the
-- database does), "limit" or "failed"
local function addPlayerOutfit(src, name, model, components, props)
    local citizenID = Framework.GetPlayerID(src)
    name = sanitizeOutfitName(name)
    local data = sanitizeOutfitData(model, components, props)
    if not citizenID or not name or not data then
        return nil, "invalid"
    end
    local hairAndMakeup, hairAndMakeupColumns = {}, {}
    if Config.OutfitsIncludeHairAndMakeup then
        hairAndMakeup, hairAndMakeupColumns = getStoredOutfitHairAndMakeup(citizenID, model)
    end
    local outfits = getOutfitsForPlayer(citizenID)
    for i = 1, #outfits do
        if outfits[i].name:lower() == name:lower() then
            return nil, "exists"
        end
    end
    -- The unique key follows the column's collation (accents, trailing spaces), which Lua's lower() does not
    if Database.PlayerOutfits.GetByOutfit(name, citizenID) then
        return nil, "exists"
    end
    if hasReachedOutfitLimit(src, outfits) then
        return nil, "limit"
    end
    local id = insertPlayerOutfit(citizenID, name, model, data.componentsJson, data.propsJson, hairAndMakeupColumns.hair, hairAndMakeupColumns.headOverlays)
    if not id then
        return nil, "failed"
    end
    outfits[#outfits + 1] = {
        id = id,
        name = name,
        model = model,
        components = data.components,
        props = data.props,
        hair = hairAndMakeup.hair,
        headOverlays = hairAndMakeup.headOverlays
    }
    lib.notify(src, {
        title = _L("outfits.save.success.title"),
        description = string.format(_L("outfits.save.success.description"), name),
        type = "success",
        position = Config.NotifyOptions.position
    })
    return true
end

-- Overwrites the clothes of one of the player's outfits; returns true, or nil and the reason: "invalid" or "failed"
local function updatePlayerOutfit(src, id, model, components, props)
    local citizenID = Framework.GetPlayerID(src)
    id = toInteger(id)
    local data = sanitizeOutfitData(model, components, props)
    if not citizenID or not id or not data then
        return nil, "invalid"
    end
    -- With the option off, the stored hair and makeup are left untouched
    local hairAndMakeup, hairAndMakeupColumns
    if Config.OutfitsIncludeHairAndMakeup then
        hairAndMakeup, hairAndMakeupColumns = getStoredOutfitHairAndMakeup(citizenID, model)
    end
    local outfits = getOutfitsForPlayer(citizenID)
    local affectedRows = Database.PlayerOutfits.Update(id, citizenID, model, data.componentsJson, data.propsJson, hairAndMakeupColumns)
    if not affectedRows or affectedRows < 1 then return nil, "failed" end
    local outfitName = ""
    for i = 1, #outfits, 1 do
        local outfit = outfits[i]
        if outfit.id == id then
            outfit.model = model
            outfit.components = data.components
            outfit.props = data.props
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
    return true
end

RegisterNetEvent("illenium-appearance:server:saveOutfit", function(name, model, components, props)
    local src = source
    local _, err = addPlayerOutfit(src, name, model, components, props)
    -- The outfit menu checks the name against its cached list only; "limit" was already notified
    if err == "exists" then
        notifyError(src, "outfits.save.failure")
    elseif err == "invalid" or err == "failed" then
        notifyError(src, "outfits.save.invalid")
    end
end)

RegisterNetEvent("illenium-appearance:server:updateOutfit", function(id, model, components, props)
    updatePlayerOutfit(source, id, model, components, props)
end)

-- Outfit panel of the editor (Config.OutfitsInEditor, client/editor.lua). target: { name = string } saves a new outfit,
-- { id = number } overwrites one. The clothes are the ones the client reads from its ped; the same checks as the outfit
-- menu apply. Answers success, the error ("invalid", "exists", "limit", "failed") and the player's outfits.
lib.callback.register("illenium-appearance:server:saveEditorOutfit", function(source, target, model, components, props)
    local citizenID = Framework.GetPlayerID(source)
    if not Config.OutfitsInEditor or not citizenID or type(target) ~= "table" then
        return false, "invalid", {}
    end
    local saved, err
    if target.id ~= nil then
        saved, err = updatePlayerOutfit(source, target.id, model, components, props)
    else
        saved, err = addPlayerOutfit(source, target.name, model, components, props)
    end
    return saved == true, err, getOutfitsForPlayer(citizenID)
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
    local name = sanitizeOutfitName(outfitData.Name)
    local data = sanitizeOutfitData(outfitData.Model, outfitData.Components, outfitData.Props)
    if not minRank or minRank < 0 or not name or (outfitData.Gender ~= "male" and outfitData.Gender ~= "female") or not data then
        return
    end
    -- The outfit always belongs to the boss's own job / gang
    outfitData.JobName = getGroup(src, mType).name
    outfitData.MinRank = minRank
    outfitData.MaxRank = maxRank
    outfitData.Name = name
    outfitData.Components = data.components
    outfitData.Props = data.props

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

lib.callback.register("illenium-appearance:server:renameOutfit", function(source, id, name)
    local citizenID = Framework.GetPlayerID(source)
    id = toInteger(id)
    name = sanitizeOutfitName(name)
    if not citizenID or not id or not name then
        return false
    end
    local existing = Database.PlayerOutfits.GetByOutfit(name, citizenID)
    if existing then
        if existing.id ~= id then
            return false, "exists"
        end
        if existing.outfitname == name then
            return true
        end
    end
    local ok, affectedRows = pcall(Database.PlayerOutfits.Rename, id, citizenID, name)
    if not ok or not affectedRows or affectedRows < 1 then
        return false
    end
    local outfits = outfitCache[citizenID]
    if outfits then
        for i = 1, #outfits do
            if outfits[i].id == id then
                outfits[i].name = name
                break
            end
        end
    end
    return true
end)

-- Outfit sharing: [target] = the request waiting for the target's answer (one per target)
local shareRequests = {}
local lastShareRequestID = 0
-- ["sender:target"] = os.time() until which the sender cannot offer that player another outfit (after a decline or
-- expiry; Config.OutfitSharing.cooldown), so an unanswered modal dialog cannot be re-sent in a loop
local shareCooldowns = {}

local function getShareCooldownKey(src, target)
    return ("%d:%d"):format(src, target)
end

local function startShareCooldown(src, target)
    shareCooldowns[getShareCooldownKey(src, target)] = os.time() + Config.OutfitSharing.cooldown
end

-- Both players in the same routing bucket and within Config.OutfitSharing.distance, using server-side coords (OneSync)
local function arePlayersNear(src, target)
    local ped, targetPed = GetPlayerPed(src), GetPlayerPed(target)
    if ped == 0 or targetPed == 0 or GetPlayerRoutingBucket(src) ~= GetPlayerRoutingBucket(target) then
        return false
    end
    return #(GetEntityCoords(ped) - GetEntityCoords(targetPed)) <= Config.OutfitSharing.distance
end

-- Outfits only fit the ped model they were saved on. Hashes are compared as unsigned 32-bit values (signedness differs between natives)
local function isWearingModel(src, model)
    local ped = GetPlayerPed(src)
    return ped ~= 0 and (GetEntityModel(ped) & 0xFFFFFFFF) == (joaat(model) & 0xFFFFFFFF)
end

RegisterNetEvent("illenium-appearance:server:shareOutfit", function(outfitID, target)
    local src = source
    local citizenID = Framework.GetPlayerID(src)
    outfitID, target = toInteger(outfitID), toInteger(target)
    if not Config.OutfitSharing.enabled or not citizenID or not outfitID or not target or target == src then
        return
    end
    local cooldownUntil = shareCooldowns[getShareCooldownKey(src, target)]
    if cooldownUntil and cooldownUntil > os.time() then
        notifyOutfitShare(src, "cooldown", "error", cooldownUntil - os.time())
        return
    end
    local targetCitizenID = Framework.GetPlayerID(target)
    if not targetCitizenID or not arePlayersNear(src, target) then
        notifyOutfitShare(src, "notNearby", "error")
        return
    end
    local pending = shareRequests[target]
    if pending and pending.expires > os.time() then
        notifyOutfitShare(src, "busy", "error")
        return
    end
    local outfit = Database.PlayerOutfits.GetByIDAndCitizenID(outfitID, citizenID)
    if not outfit then
        return
    end
    if not isWearingModel(target, outfit.model) then
        notifyOutfitShare(src, "modelMismatch", "error")
        return
    end
    -- The database call yields: another request may have arrived meanwhile
    pending = shareRequests[target]
    if pending and pending.expires > os.time() then
        notifyOutfitShare(src, "busy", "error")
        return
    end

    local timeout = Config.OutfitSharing.timeout
    lastShareRequestID = lastShareRequestID + 1
    local request = {
        id = lastShareRequestID,
        from = src,
        fromCitizenID = citizenID,
        targetCitizenID = targetCitizenID,
        outfitID = outfitID,
        expires = os.time() + timeout
    }
    shareRequests[target] = request
    -- Both names end up in the target's markdown dialog (names saved before sanitizing included)
    local outfitName = SanitizeDisplayText(outfit.outfitname, MAX_NAME_LENGTH)
    local senderName = SanitizeDisplayText(GetPlayerName(src), 32)
    TriggerClientEvent("illenium-appearance:client:outfitShareRequest", target, {
        id = request.id,
        sender = senderName ~= "" and ("%s (%d)"):format(senderName, src) or tostring(src),
        outfitName = outfitName,
        timeout = timeout
    })
    notifyOutfitShare(src, "sent", "inform", outfitName)

    SetTimeout(timeout * 1000, function()
        if shareRequests[target] == request then
            shareRequests[target] = nil
            startShareCooldown(src, target)
            notifyOutfitShare(src, "expired", "error")
        end
    end)
end)

RegisterNetEvent("illenium-appearance:server:respondOutfitShare", function(requestID, accepted)
    local src = source
    local request = shareRequests[src]
    if not request or request.id ~= requestID then
        return
    end
    shareRequests[src] = nil
    local sender = request.from
    if request.expires < os.time() or Framework.GetPlayerID(src) ~= request.targetCitizenID then
        startShareCooldown(sender, src)
        return
    end
    if accepted ~= true then
        startShareCooldown(sender, src)
        notifyOutfitShare(sender, "declined", "error")
        return
    end
    -- The sender must still be the same character, nearby and own the outfit
    local outfit = Framework.GetPlayerID(sender) == request.fromCitizenID and Database.PlayerOutfits.GetByIDAndCitizenID(request.outfitID, request.fromCitizenID)
    if not outfit or not arePlayersNear(src, sender) then
        notifyOutfitShare(src, "unavailable", "error")
        return
    end
    if not isWearingModel(src, outfit.model) then
        notifyOutfitShare(src, "modelMismatch", "error")
        return
    end
    local outfits = getOutfitsForPlayer(request.targetCitizenID)
    if hasReachedOutfitLimit(src, outfits) then
        notifyOutfitShare(sender, "failed", "error")
        return
    end
    local name = getUniqueOutfitName(request.targetCitizenID, outfits, sanitizeOutfitName(outfit.outfitname) or "Outfit")
    -- Shared outfits keep the hair and makeup they were saved with (taken from the sender's stored appearance on save)
    local id = name and insertPlayerOutfit(request.targetCitizenID, name, outfit.model, outfit.components, outfit.props, outfit.hair, outfit.headoverlays)
    if not id then
        notifyOutfitShare(src, "unavailable", "error")
        notifyOutfitShare(sender, "failed", "error")
        return
    end
    outfits[#outfits + 1] = {
        id = id,
        name = name,
        model = outfit.model,
        components = json.decode(outfit.components),
        props = json.decode(outfit.props),
        hair = Config.OutfitsIncludeHairAndMakeup and decodeColumn(outfit.hair) or nil,
        headOverlays = Config.OutfitsIncludeHairAndMakeup and decodeColumn(outfit.headoverlays) or nil
    }
    notifyOutfitShare(src, "received", "success", name)
    notifyOutfitShare(sender, "accepted", "success", SanitizeDisplayText(outfit.outfitname, MAX_NAME_LENGTH))
end)

AddEventHandler("playerDropped", function()
    local src = source
    shareRequests[src] = nil
    local prefix, suffix = ("%d:"):format(src), (":%d"):format(src)
    for key in pairs(shareCooldowns) do
        if key:sub(1, #prefix) == prefix or key:sub(-#suffix) == suffix then
            shareCooldowns[key] = nil
        end
    end
    for target, request in pairs(shareRequests) do
        if request.from == src then
            shareRequests[target] = nil
            TriggerClientEvent("illenium-appearance:client:outfitShareCancelled", target, request.id)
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
        EndTattooVisit(src)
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
    -- The read yields: a second request may have moved the player meanwhile, keep the first origin
    if routingBuckets[src] or (type(savedAppearance) == "table" and savedAppearance.model) then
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
    local src = source
    routingBuckets[src] = nil
    -- Paid back while the framework still holds the character; the console names the amount when it does not
    EndTattooVisit(src)
end)

AddEventHandler("onResourceStop", function(resource)
    if resource == GetCurrentResourceName() then
        for src in pairs(tattooLedgers) do
            EndTattooVisit(src)
        end
    end
end)

if Config.EnablePedMenu then
    local pedMenuCommands = "pedmenu"
    -- ESX players know the menu as esx_skin's /skin; only take the name when esx_skin itself is not running
    if Framework.ESX() and not IsResourceRunning("esx_skin") then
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
        -- The ped menu saves for free: only a menu opened here may change more than the target's clothes
        Validation.GrantEditWindow(target, Config.PedMenuEditWindow)
        TriggerClientEvent("illenium-appearance:client:openClothingShopMenu", target, true)
    end)
end

-- esx_skin's save event (esx_clotheshop, esx_barbershop and other esx_skin users) when esx_skin itself is not running.
-- Any client can send it, so it follows the free save rules: clothes only outside character creation or the ped menu.
if Framework.ESX() and not IsResourceRunning("esx_skin") then
    RegisterNetEvent("esx_skin:save", function(skin)
        SaveFreeAppearance(source, skin)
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

if Framework.QBLike() then
    -- qb-clothing compatibility: qb-prison and others ask the server to put the saved skin back (e.g. after release)
    RegisterNetEvent("qb-clothes:loadPlayerSkin", function()
        TriggerClientEvent("illenium-appearance:client:reloadSkin", source, true)
    end)
end

lib.addCommand("clearstuckprops", { help = _L("commands.clearstuckprops.title") }, function(source)
    TriggerClientEvent("illenium-appearance:client:ClearStuckProps", source)
end)

lib.versionCheck("iLLeniumStudios/illenium-appearance")
