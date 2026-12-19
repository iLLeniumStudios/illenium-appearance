if not Framework.Ox() then return end

local client = client

local Ox = require '@ox_core.lib.init'
local player = Ox.GetPlayer()

-- ox_core has no "unemployed" group; keep the same table shape so job/gang lookups never index nil
local function emptyGroup()
    return { grade = { level = 0 }, onduty = false }
end

client.job = emptyGroup()
client.gang = emptyGroup()

-- ox_core grades are 1-based: GlobalState['group.<name>'].grades[grade] is the grade label
local function buildGroup(name, grade)
    if not name or not grade then
        return emptyGroup()
    end
    local group = Ox.GetGroup(name)
    return {
        name = name,
        label = group and group.label or name,
        grade = {
            level = grade,
            name = group and group.grades[grade]
        },
        -- ox_core's duty concept is the player's active group
        onduty = player.get("activeGroup") == name
    }
end

local function setClientParams()
    client.job = buildGroup(player.getGroupByType("job"))
    client.gang = buildGroup(player.getGroupByType("gang"))
    client.citizenid = tostring(player.charId)
end

local function resetClientParams()
    client.job = emptyGroup()
    client.gang = emptyGroup()
    client.citizenid = nil
end

-- A character without a saved appearance gets the creation editor: a new character, or one whose creation was left
-- before the editor saved (quit or crash during a character selection's creation step)
AddEventHandler("ox:playerLoaded", function(_, isNew)
    setClientParams()
    if isNew then
        return InitializeCharacter(Framework.GetGender(true))
    end

    lib.callback("illenium-appearance:server:getAppearance", false, function(appearance)
        if type(appearance) == "table" and appearance.model then
            return InitAppearance()
        end
        InitializeCharacter(Framework.GetGender(true))
    end)
end)

AddEventHandler("ox:playerLogout", function()
    resetClientParams()
    client.setPedTattoos(cache.ped, {})
    ClearPedDecorations(cache.ped)
    ResetBlips()
end)

RegisterNetEvent("ox:setGroup", function(name, grade)
    if not grade then
        if client.job.name == name then
            client.job = emptyGroup()
        elseif client.gang.name == name then
            client.gang = emptyGroup()
        else
            return
        end
        return ResetBlips()
    end

    local group = Ox.GetGroup(name)
    if not group then return end

    if group.type == "job" then
        client.job = buildGroup(name, grade)
    elseif group.type == "gang" then
        client.gang = buildGroup(name, grade)
    else
        return
    end
    ResetBlips()
end)

player.on("activeGroup", function(groupName)
    client.job.onduty = client.job.name ~= nil and client.job.name == groupName
end)

function Framework.GetPlayerGender()
    return player.get('gender') == 'female' and 'Female' or 'Male'
end

function Framework.UpdatePlayerData()
    if player.charId then
        setClientParams()
    else
        resetClientParams()
    end
end

function Framework.HasTracker() return false end

function Framework.CheckPlayerMeta()
    return LocalPlayer.state.isDead or IsPedCuffed(cache.ped)
end

function Framework.IsPlayerAllowed(charId)
    return player.charId ~= nil and tostring(charId) == tostring(player.charId)
end

function Framework.GetRankInputValues(type)
    local rankValues = {}
    local name = client[type].name
    local group = name and Ox.GetGroup(name)
    if not group then
        return rankValues
    end
    for grade = 1, #group.grades do
        rankValues[grade] = {
            label = group.grades[grade],
            value = tostring(grade)
        }
    end
    return rankValues
end

function Framework.GetJobGrade()
    return client.job.grade.level
end

function Framework.GetGangGrade()
    return client.gang.grade.level
end

function Framework.CachePed() end

-- ox_core restores armour itself when the character spawns (client/spawn.ts)
function Framework.RestorePlayerArmour() end
