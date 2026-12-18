if not Framework.ESX() then return end

local client = client

local ESX = exports["es_extended"]:getSharedObject()
Framework.PlayerData = nil

-- ESX jobs use onDuty and a numeric grade; expose the shape shared by every framework layer
local function setClientJob(job)
    if not job then
        return
    end
    client.job = {
        name = job.name,
        label = job.label,
        onduty = job.onDuty,
        grade = {
            level = job.grade,
            name = job.grade_name
        }
    }
    -- ESX has no gangs: the job doubles as the gang
    client.gang = client.job
end

-- job2 is a non-standard ESX extension (esx:setJob2); it only counts as an extra job (with its grade) for ped/blacklist/whitelist permissions
local function setClientJob2(job2)
    client.job2 = type(job2) == "table" and job2.name and { name = job2.name, grade = { level = tonumber(job2.grade) or 0 } } or nil
end

-- esx_identity, esx_multicharacter or any multicharacter (ESX Config.Multichar) open the creator themselves
local function isRegistrationHandledElsewhere()
    return GetResourceState("esx_identity") == "started" or ESX.GetConfig("Multichar")
end

RegisterNetEvent("esx:playerLoaded", function(xPlayer, isNew)
    Framework.PlayerData = xPlayer
    setClientJob(xPlayer.job)
    setClientJob2(xPlayer.job2)
    client.citizenid = xPlayer.identifier
    InitAppearance()
    if isNew and not isRegistrationHandledElsewhere() then
        -- es_extended spawns the player from this same event; start the creator once the spawn has finished
        while not ESX.IsPlayerLoaded() do
            Wait(100)
        end
        InitializeCharacter(Framework.GetGender(true))
    end
end)

RegisterNetEvent("esx:onPlayerLogout", function()
    Framework.PlayerData = nil
    client.setPedTattoos(cache.ped, {})
    ClearPedDecorations(cache.ped)
end)

local function onJobUpdate(job)
    if Framework.PlayerData then
        Framework.PlayerData.job = job
    end
    setClientJob(job)
    ResetBlips()
end

RegisterNetEvent("esx:setJob", onJobUpdate)
RegisterNetEvent("esx:jobDataRefreshed", onJobUpdate)

RegisterNetEvent("esx:setJob2", function(job2)
    if Framework.PlayerData then
        Framework.PlayerData.job2 = job2
    end
    setClientJob2(job2)
end)

local function getRankInputValues(rankList)
    local rankValues = {}
    for _, v in pairs(rankList) do
        rankValues[#rankValues + 1] = {
            label = v.label,
            value = v.grade
        }
    end
    return rankValues
end

function Framework.GetPlayerGender()
    Framework.PlayerData = ESX.GetPlayerData()
    if Framework.PlayerData.sex == "f" then
        return "Female"
    end
    return "Male"
end

function Framework.UpdatePlayerData()
    local data = ESX.GetPlayerData()
    if not data.job then
        return
    end
    Framework.PlayerData = data
    setClientJob(data.job)
    setClientJob2(data.job2)
    client.citizenid = data.identifier
end

function Framework.HasTracker()
    return false
end

function Framework.CheckPlayerMeta()
    Framework.PlayerData = ESX.GetPlayerData()
    return Framework.PlayerData.dead or IsPedCuffed(Framework.PlayerData.ped)
end

function Framework.IsPlayerAllowed(citizenid)
    return Framework.PlayerData ~= nil and citizenid == Framework.PlayerData.identifier
end

function Framework.GetRankInputValues(type)
    local jobGrades = lib.callback.await("illenium-appearance:server:esx:getGradesForJob", false, client[type].name)
    return getRankInputValues(jobGrades)
end

function Framework.GetJobGrade()
    return client.job.grade.level
end

function Framework.GetGangGrade()
    return client.gang.grade.level
end

function Framework.CachePed()
    ESX.SetPlayerData("ped", cache.ped)
end

function Framework.RestorePlayerArmour()
    return nil
end
