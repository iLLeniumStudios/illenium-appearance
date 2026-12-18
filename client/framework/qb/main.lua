if not Framework.QBCore() then return end

local client = client

local QBCore = exports["qb-core"]:GetCoreObject()

-- Always read through qb-core: since 1.3.0 player data is synced per key (QBCore:Client:OnPlayerUpdated), so a cached copy goes stale
local function getPlayerData()
    return QBCore.Functions.GetPlayerData()
end

-- GetShared returns the live definition (includes jobs/gangs added at runtime); the GetCoreObject copy is a load-time snapshot
local function getSharedGroup(namespace, name)
    local ok, group = pcall(function()
        return exports["qb-core"]:GetShared(namespace, name)
    end)
    if ok then
        return group
    end
    return QBCore.Shared[namespace] and QBCore.Shared[namespace][name]
end

local function getRankInputValues(rankList)
    local levels = {}
    for level in pairs(rankList) do
        levels[#levels + 1] = level
    end
    table.sort(levels, function(a, b)
        return tonumber(a) < tonumber(b)
    end)

    local rankValues = {}
    for i = 1, #levels do
        rankValues[i] = {
            label = rankList[levels[i]].name,
            value = levels[i]
        }
    end
    return rankValues
end

local function setClientParams(playerData)
    client.job = playerData.job
    client.gang = playerData.gang
    client.citizenid = playerData.citizenid
end

function Framework.GetPlayerGender()
    local charinfo = getPlayerData().charinfo
    -- Older character data stores the gender as a string
    if charinfo and tonumber(charinfo.gender) == 1 then
        return "Female"
    end
    return "Male"
end

function Framework.UpdatePlayerData()
    setClientParams(getPlayerData())
end

function Framework.HasTracker()
    local metadata = getPlayerData().metadata
    return metadata and metadata["tracker"]
end

function Framework.CheckPlayerMeta()
    local metadata = getPlayerData().metadata
    return metadata and (metadata["isdead"] or metadata["inlaststand"] or metadata["ishandcuffed"])
end

-- Target canInteract calls this continuously: compare against the cached id instead of fetching PlayerData
function Framework.IsPlayerAllowed(citizenid)
    return citizenid == client.citizenid
end

function Framework.GetRankInputValues(type)
    local group
    if type == "gang" then
        group = getSharedGroup("Gangs", client.gang.name)
    else
        group = getSharedGroup("Jobs", client.job.name)
    end
    return getRankInputValues(group and group.grades or {})
end

function Framework.GetJobGrade()
    return client.job.grade.level
end

function Framework.GetGangGrade()
    return client.gang.grade.level
end

-- qb-core re-emits OnJobUpdate/OnGangUpdate on every full player data sync, so only rebuild blips when the group changed
RegisterNetEvent("QBCore:Client:OnJobUpdate", function(JobInfo)
    local previous = client.job
    client.job = JobInfo
    if not previous or not JobInfo or previous.name ~= JobInfo.name then
        ResetBlips()
    end
end)

RegisterNetEvent("QBCore:Client:OnGangUpdate", function(GangInfo)
    local previous = client.gang
    client.gang = GangInfo
    if not previous or not GangInfo or previous.name ~= GangInfo.name then
        ResetBlips()
    end
end)

RegisterNetEvent("QBCore:Client:SetDuty", function(duty)
    if client.job then
        client.job.onduty = duty
    end
end)

RegisterNetEvent("QBCore:Client:OnPlayerLoaded", function()
    InitAppearance()
end)

RegisterNetEvent("QBCore:Client:OnPlayerUnload", function()
    client.setPedTattoos(cache.ped, {})
    ClearPedDecorations(cache.ped)

    TriggerServerEvent("illenium-appearance:server:resetOutfitCache")
end)

RegisterNetEvent("qb-clothes:client:CreateFirstCharacter", function(onSubmit)
    Framework.UpdatePlayerData()
    InitializeCharacter(Framework.GetGender(true), onSubmit)
end)

function Framework.CachePed()
    return nil
end

function Framework.RestorePlayerArmour()
    local playerData = getPlayerData()
    setClientParams(playerData)
    if playerData.metadata then
        SetPedArmour(cache.ped, playerData.metadata["armor"])
    end
end
