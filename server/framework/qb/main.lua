if not Framework.QBCore() then return end

local QBCore = exports["qb-core"]:GetCoreObject()

function Framework.GetPlayerID(src)
    local Player = QBCore.Functions.GetPlayer(src)
    if Player then
        return Player.PlayerData.citizenid
    end
end

function Framework.HasMoney(src, type, money)
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then
        return false
    end
    local balance = Player.PlayerData.money[type]
    return balance ~= nil and balance >= money
end

function Framework.RemoveMoney(src, type, money)
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then
        return false
    end
    return Player.Functions.RemoveMoney(type, money, "illenium-appearance") == true
end

function Framework.AddMoney(src, type, money)
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then
        return false
    end
    return Player.Functions.AddMoney(type, money, "illenium-appearance") == true
end

function Framework.GetJob(src)
    local Player = QBCore.Functions.GetPlayer(src)
    if Player then
        return Player.PlayerData.job
    end
end

function Framework.GetGang(src)
    local Player = QBCore.Functions.GetPlayer(src)
    if Player then
        return Player.PlayerData.gang
    end
end

---Every job and gang for the pickers of staff: { { name, label, type = "job" | "gang" } }
function Framework.GetGroups()
    return Framework.ListGroups(QBCore.Shared.Jobs, QBCore.Shared.Gangs)
end

-- Group outfits: the player's job or gang called groupName (qb-core has one of each). groupType: nil (either), "job" or "gang"
function Framework.GetGroupMembership(src, groupName, groupType)
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then
        return
    end
    local job, gang = Player.PlayerData.job, Player.PlayerData.gang
    if groupType ~= "gang" and job and job.name == groupName then
        return job, "Job"
    end
    if groupType ~= "job" and gang and gang.name == groupName then
        return gang, "Gang"
    end
end

function Framework.IsBoss(src, type)
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then
        return false
    end
    local group = type == "Gang" and Player.PlayerData.gang or Player.PlayerData.job
    return group ~= nil and group.isboss == true
end

-- true when stored (a failed transaction returns false, a connection error throws)
function Framework.SaveAppearance(appearance, citizenID)
    local ok, committed = pcall(Database.PlayerSkins.SaveActive, citizenID, appearance.model, json.encode(appearance))
    return ok and committed == true
end

function Framework.GetAppearance(citizenID, model)
    local result = Database.PlayerSkins.GetByCitizenID(citizenID, model)
    if result then
        return json.decode(result)
    end
end
