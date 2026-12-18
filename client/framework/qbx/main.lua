if not Framework.QBX() then return end

local client = client

-- Grade keys are integers on qbx_core >= 1.24.1; select values are strings so they match the dialog default ("0") and tonumber() on submit
local function getRankInputValues(grades)
    local levels = {}
    for level in pairs(grades) do
        levels[#levels + 1] = level
    end
    table.sort(levels, function(a, b)
        return tonumber(a) < tonumber(b)
    end)

    local rankValues = {}
    for i = 1, #levels do
        rankValues[i] = {
            label = grades[levels[i]].name,
            value = tostring(levels[i])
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
    local charinfo = exports.qbx_core:GetPlayerData().charinfo
    -- Older character data stores the gender as a string
    if charinfo and tonumber(charinfo.gender) == 1 then
        return "Female"
    end
    return "Male"
end

function Framework.UpdatePlayerData()
    setClientParams(exports.qbx_core:GetPlayerData())
end

function Framework.HasTracker()
    local metadata = exports.qbx_core:GetPlayerData().metadata
    return metadata and metadata["tracker"]
end

function Framework.CheckPlayerMeta()
    local metadata = exports.qbx_core:GetPlayerData().metadata
    return metadata and (metadata["isdead"] or metadata["inlaststand"] or metadata["ishandcuffed"])
end

-- Target canInteract calls this continuously: compare against the cached id instead of fetching PlayerData
function Framework.IsPlayerAllowed(citizenid)
    return citizenid == client.citizenid
end

function Framework.GetRankInputValues(type)
    local group
    if type == "gang" then
        group = exports.qbx_core:GetGang(client.gang.name)
    else
        group = exports.qbx_core:GetJob(client.job.name)
    end
    if not group then
        return {}
    end
    return getRankInputValues(group.grades)
end

function Framework.GetJobGrade()
    return client.job.grade.level
end

function Framework.GetGangGrade()
    return client.gang.grade.level
end

RegisterNetEvent("QBCore:Client:OnJobUpdate", function(JobInfo)
    client.job = JobInfo
    ResetBlips()
end)

RegisterNetEvent("QBCore:Client:OnGangUpdate", function(GangInfo)
    client.gang = GangInfo
    ResetBlips()
end)

RegisterNetEvent("QBCore:Client:SetDuty", function(duty)
    if client.job then
        client.job.onduty = duty
    end
end)

RegisterNetEvent("QBCore:Client:OnPlayerLoaded", function()
    InitAppearance()
end)

-- Qbox logs out through qbx_core (never qb-multicharacter:client:chooseChar), so reset per-character state here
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
    local playerData = exports.qbx_core:GetPlayerData()
    setClientParams(playerData)
    if playerData.metadata then
        SetPedArmour(cache.ped, playerData.metadata["armor"])
    end
end
