if not Framework.ESX() then return end

local ESX = exports["es_extended"]:getSharedObject()

function Framework.GetPlayerID(src)
    local Player = ESX.GetPlayerFromId(src)
    if Player then
        return Player.identifier
    end
end

function Framework.HasMoney(src, type, money)
    if type == "cash" then
        type = "money"
    end
    local Player = ESX.GetPlayerFromId(src)
    return Player.getAccount(type).money >= money
end

function Framework.RemoveMoney(src, type, money)
    if type == "cash" then
        type = "money"
    end
    local Player = ESX.GetPlayerFromId(src)
    if Player.getAccount(type).money >= money then
        Player.removeAccountMoney(type, money)
        return true
    end
    return false
end

function normalizeGrade(job)
    job.grade = {
        level = job.grade
    }
    return job
end

function Framework.GetJob(src)
    local Player = ESX.GetPlayerFromId(src)
    return normalizeGrade(Player.getJob())
end

function Framework.GetGang(src)
    local Player = ESX.GetPlayerFromId(src)
    return normalizeGrade(Player.getJob())
end

-- ESX has no gangs and no boss flag: the highest grade of the job is the boss
function Framework.IsBoss(src)
    local Player = ESX.GetPlayerFromId(src)
    if not Player then
        return false
    end
    local job = Player.getJob()
    local grades = Database.JobGrades.GetByJobName(job.name)
    if not grades or #grades == 0 then
        return false
    end
    local highestGrade = grades[1].grade
    for i = 2, #grades do
        if grades[i].grade > highestGrade then
            highestGrade = grades[i].grade
        end
    end
    return highestGrade == job.grade
end

function Framework.SaveAppearance(appearance, citizenID)
    Database.Users.UpdateSkinForUser(citizenID, json.encode(appearance))
end

function Framework.GetAppearance(citizenID)
    local user = Database.Users.GetSkinByCitizenID(citizenID)
    if user then
        local skin = json.decode(user.skin)
        if skin then
            skin.sex = skin.model == "mp_m_freemode_01" and 0 or 1
            return skin
        end
    end
    return nil
end
