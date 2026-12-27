if not Framework.ESX() then return end

local ESX = exports["es_extended"]:getSharedObject()

function Framework.GetPlayerID(src)
    local Player = ESX.GetPlayerFromId(src)
    if Player then
        return Player.identifier
    end
end

-- ESX calls the cash account "money"
local function getAccount(src, type)
    local Player = ESX.GetPlayerFromId(src)
    if not Player then
        return
    end
    return Player, Player.getAccount(type == "cash" and "money" or type)
end

function Framework.HasMoney(src, type, money)
    local _, account = getAccount(src, type)
    return account ~= nil and account.money >= money
end

function Framework.RemoveMoney(src, type, money)
    local Player, account = getAccount(src, type)
    if not account or account.money < money then
        return false
    end
    -- Balance is checked above; es_extended < 1.16 returns nothing on success
    return Player.removeAccountMoney(account.name, money, "illenium-appearance") ~= false
end

function Framework.AddMoney(src, type, money)
    -- addAccountMoney errors (instead of returning false) on an unknown account, so resolve it first
    local Player, account = getAccount(src, type)
    if not account then
        return false
    end
    -- es_extended < 1.16 returns nothing on success
    return Player.addAccountMoney(account.name, money, "illenium-appearance") ~= false
end

-- Copy (never mutate the xPlayer's job): the shape shared by every framework layer, grade = { level }
local function normalizeGrade(job)
    return {
        name = job.name,
        label = job.label,
        onduty = job.onDuty,
        grade = {
            level = job.grade,
            name = job.grade_name
        }
    }
end

-- ESX has no gangs: the job doubles as the gang
local function getJob(src)
    local Player = ESX.GetPlayerFromId(src)
    if Player then
        return normalizeGrade(Player.getJob())
    end
end

Framework.GetJob = getJob
Framework.GetGang = getJob

---Every job for the pickers of staff: { { name, label, type = "job" } }
function Framework.GetGroups()
    return Framework.ListGroups(ESX.GetJobs(), {})
end

-- Group outfits: ESX has one job, which also serves as the gang. groupType: nil, "job" or "gang"
function Framework.GetGroupMembership(src, groupName, groupType)
    local job = getJob(src)
    if job and job.name == groupName then
        return job, groupType == "gang" and "Gang" or "Job"
    end
end

-- ESX has no boss flag: the "boss" grade name (ESX convention) or the highest grade of the job is the boss
function Framework.IsBoss(src)
    local Player = ESX.GetPlayerFromId(src)
    if not Player then
        return false
    end
    local job = Player.getJob()
    if job.grade_name == "boss" then
        return true
    end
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

-- true when stored (oxmysql throws on query errors)
function Framework.SaveAppearance(appearance, citizenID)
    local ok, affectedRows = pcall(Database.Users.UpdateSkinForUser, citizenID, json.encode(appearance))
    return ok and type(affectedRows) == "number"
end

-- ESX drops the player object right after this event, so the per-character outfit cache is cleared here (logout and disconnect)
AddEventHandler("esx:playerDropped", function(playerId)
    ResetOutfitCache(Framework.GetPlayerID(playerId))
    EndTattooVisit(playerId)
end)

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
