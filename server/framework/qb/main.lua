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

function Framework.IsBoss(src, type)
    local Player = QBCore.Functions.GetPlayer(src)
    if not Player then
        return false
    end
    local group = type == "Gang" and Player.PlayerData.gang or Player.PlayerData.job
    return group ~= nil and group.isboss == true
end

function Framework.SaveAppearance(appearance, citizenID)
    Database.PlayerSkins.UpdateActiveField(citizenID, 0)
    Database.PlayerSkins.DeleteByModel(citizenID, appearance.model)
    Database.PlayerSkins.Add(citizenID, appearance.model, json.encode(appearance), 1)
end

function Framework.GetAppearance(citizenID, model)
    local result = Database.PlayerSkins.GetByCitizenID(citizenID, model)
    if result then
        return json.decode(result)
    end
end
