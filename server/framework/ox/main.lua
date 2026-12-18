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

function Framework.HasMoney(playerId, type, amount)
    return exports.ox_inventory:GetItemCount(playerId, moneyItems[type] or type) >= amount
end

-- ox_inventory's RemoveItem takes no reason; it logs the invoking resource instead
function Framework.RemoveMoney(playerId, type, amount)
    return (exports.ox_inventory:RemoveItem(playerId, moneyItems[type] or type, amount))
end

function Framework.AddMoney(playerId, type, amount)
    return (exports.ox_inventory:AddItem(playerId, moneyItems[type] or type, amount))
end

function Framework.GetJob(playerId)
    return (getGroupByType(playerId, "job"))
end

function Framework.GetGang(playerId)
    return (getGroupByType(playerId, "gang"))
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

function Framework.SaveAppearance(appearance, charId)
    Database.PlayerSkins.UpdateActiveField(charId, 0)
    Database.PlayerSkins.DeleteByModel(charId, appearance.model)
    Database.PlayerSkins.Add(charId, appearance.model, json.encode(appearance), 1)
end

function Framework.GetAppearance(charId, model)
    local result = Database.PlayerSkins.GetByCitizenID(charId, model)
    if result then
        return json.decode(result)
    end
end

-- Server-side events from ox_core (server/player/class.ts); the client's ox:playerLogout fires after charId is cleared
AddEventHandler("ox:playerLogout", function(_, _, charId)
    ResetOutfitCache(tostring(charId))
end)

AddEventHandler("ox:deletedCharacter", function(_, _, charId)
    local citizenID = tostring(charId)
    ResetOutfitCache(citizenID)
    Database.PlayerSkins.DeleteByCitizenID(citizenID)
    Database.PlayerOutfits.DeleteByCitizenID(citizenID)
end)
