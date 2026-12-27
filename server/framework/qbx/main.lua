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

---Every job and gang for the pickers of staff: { { name, label, type = "job" | "gang" } }
function Framework.GetGroups()
    return Framework.ListGroups(exports.qbx_core:GetJobs(), exports.qbx_core:GetGangs())
end

-- The primary group, or a secondary one from PlayerData.jobs / gangs ([name] = grade level)
local function findGroup(primary, groups, groupName)
    if primary and primary.name == groupName then
        return primary
    end
    local grade = groups and groups[groupName]
    if grade then
        return { name = groupName, grade = { level = grade } }
    end
end

-- Group outfits: any job or gang of the player called groupName (multi-job). groupType: nil (either), "job" or "gang"
function Framework.GetGroupMembership(src, groupName, groupType)
    local PlayerData = getPlayerData(src)
    if not PlayerData then
        return
    end
    if groupType ~= "gang" then
        local job = findGroup(PlayerData.job, PlayerData.jobs, groupName)
        if job then
            return job, "Job"
        end
    end
    if groupType ~= "job" then
        local gang = findGroup(PlayerData.gang, PlayerData.gangs, groupName)
        if gang then
            return gang, "Gang"
        end
    end
end

function Framework.IsBoss(src, type)
    local PlayerData = getPlayerData(src)
    if not PlayerData then
        return false
    end
    local group = type == "Gang" and PlayerData.gang or PlayerData.job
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
