if not Framework.Ox() then return end

local Ox = require '@ox_core.lib.init'

-- Shop prices are charged as "cash"; ox_inventory's cash item is named "money"
local moneyItems = {
    cash = "money"
}

local function getActivePlayer(playerId)
    local player = Ox.GetPlayer(playerId)
    if player and player.charId then
        return player
    end
end

local function getGroupByType(playerId, groupType)
    local player = getActivePlayer(playerId)
    if not player then
        return
    end
    local name, grade = player.getGroupByType(groupType)
    if not name then
        return
    end
    -- ox_core grades are 1-based: GlobalState['group.<name>'].grades[grade] is the grade label
    local group = Ox.GetGroup(name)
    return {
        name = name,
        label = group.label,
        grade = {
            level = grade,
            name = group.grades[grade]
        }
    }, player
end

function Framework.GetPlayerID(playerId)
    local player = getActivePlayer(playerId)
    if player then
        -- citizenid columns are varchar; use the same type so SQL filters and Lua comparisons match
        return tostring(player.charId)
    end
end

-- "bank" is the character's ox_core account (Config.ShopPayment); every other type is an ox_inventory item
local function getBankAccount(playerId)
    local player = getActivePlayer(playerId)
    return player and Ox.GetCharacterAccount(player.charId) or nil
end

function Framework.HasMoney(playerId, moneyType, amount)
    if moneyType == "bank" then
        local account = getBankAccount(playerId)
        return account ~= nil and (tonumber(account.balance) or 0) >= amount
    end
    return exports.ox_inventory:GetItemCount(playerId, moneyItems[moneyType] or moneyType) >= amount
end

-- ox_inventory's RemoveItem takes no reason; it logs the invoking resource instead
function Framework.RemoveMoney(playerId, moneyType, amount)
    if moneyType == "bank" then
        local account = getBankAccount(playerId)
        local result = account and account.removeBalance({ amount = amount, message = "illenium-appearance" })
        return type(result) == "table" and result.success == true
    end
    return (exports.ox_inventory:RemoveItem(playerId, moneyItems[moneyType] or moneyType, amount))
end

function Framework.AddMoney(playerId, moneyType, amount)
    if moneyType == "bank" then
        local account = getBankAccount(playerId)
        local result = account and account.addBalance({ amount = amount, message = "illenium-appearance" })
        return type(result) == "table" and result.success == true
    end
    return (exports.ox_inventory:AddItem(playerId, moneyItems[moneyType] or moneyType, amount))
end

function Framework.GetJob(playerId)
    return (getGroupByType(playerId, "job"))
end

function Framework.GetGang(playerId)
    return (getGroupByType(playerId, "gang"))
end

---Every job and gang for the pickers of staff: { { name, label, type = "job" | "gang" } }
function Framework.GetGroups()
    local lists = { job = {}, gang = {} }
    for _, name in ipairs(GlobalState.groups or {}) do
        local group = Ox.GetGroup(name)
        if group and lists[group.type] then
            lists[group.type][name] = group
        end
    end
    return Framework.ListGroups(lists.job, lists.gang)
end

-- Group outfits: any group of the player called groupName; groups of type "gang" are gangs, every other group counts as a job.
-- groupType: nil (either), "job" or "gang"
function Framework.GetGroupMembership(playerId, groupName, groupType)
    local player = getActivePlayer(playerId)
    local grade = player and player.getGroup(groupName)
    if not grade then
        return
    end
    local group = Ox.GetGroup(groupName)
    local isGang = group.type == "gang"
    if groupType and (groupType == "gang") ~= isGang then
        return
    end
    return {
        name = groupName,
        label = group.label,
        grade = {
            level = grade,
            name = group.grades[grade]
        }
    }, isGang and "Gang" or "Job"
end

-- ox_core has no boss flag: the highest grade of the group is the boss, and lower grades can be
-- granted access with the group permission "manageOutfits" (exports.ox_core:SetGroupPermission)
function Framework.IsBoss(playerId, type)
    local group, player = getGroupByType(playerId, type == "Gang" and "gang" or "job")
    if not group then
        return false
    end
    return group.grade.level >= #Ox.GetGroup(group.name).grades
        or player.hasPermission(("group.%s.manageOutfits"):format(group.name)) == true
end

-- true when stored (a failed transaction returns false, a connection error throws)
function Framework.SaveAppearance(appearance, charId)
    local ok, committed = pcall(Database.PlayerSkins.SaveActive, charId, appearance.model, json.encode(appearance))
    return ok and committed == true
end

function Framework.GetAppearance(charId, model)
    local result = Database.PlayerSkins.GetByCitizenID(charId, model)
    if result then
        return json.decode(result)
    end
end

-- Server-side events from ox_core (server/player/class.ts); the client's ox:playerLogout fires after charId is cleared
AddEventHandler("ox:playerLogout", function(playerId, _, charId)
    ResetOutfitCache(tostring(charId))
    EndTattooVisit(playerId)
end)

AddEventHandler("ox:deletedCharacter", function(_, _, charId)
    local citizenID = tostring(charId)
    ResetOutfitCache(citizenID)
    Database.PlayerSkins.DeleteByCitizenID(citizenID)
    Database.PlayerOutfits.DeleteByCitizenID(citizenID)
    if Config.ClothingItems.enabled then
        Database.WornClothing.DeleteByCitizenID(citizenID)
    end
end)
