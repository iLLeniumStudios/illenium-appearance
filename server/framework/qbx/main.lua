if not Framework.QBX() then return end

local function getPlayerData(src)
    local Player = exports.qbx_core:GetPlayer(src)
    if Player then
        return Player.PlayerData
    end
end

function Framework.GetPlayerID(src)
    local PlayerData = getPlayerData(src)
    if PlayerData then
        return PlayerData.citizenid
    end
end

function Framework.HasMoney(src, moneyType, money)
    -- GetMoney returns false when the player is not loaded and nil for an unknown money type
    local balance = exports.qbx_core:GetMoney(src, moneyType)
    return type(balance) == "number" and balance >= money
end

function Framework.RemoveMoney(src, moneyType, money)
    return exports.qbx_core:RemoveMoney(src, moneyType, money, "illenium-appearance")
end

function Framework.AddMoney(src, moneyType, money)
    return exports.qbx_core:AddMoney(src, moneyType, money, "illenium-appearance")
end

function Framework.GetJob(src)
    local PlayerData = getPlayerData(src)
    return PlayerData and PlayerData.job
end

function Framework.GetGang(src)
    local PlayerData = getPlayerData(src)
    return PlayerData and PlayerData.gang
end

function Framework.IsBoss(src, type)
    local PlayerData = getPlayerData(src)
    if not PlayerData then
        return false
    end
    local group = type == "Gang" and PlayerData.gang or PlayerData.job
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
