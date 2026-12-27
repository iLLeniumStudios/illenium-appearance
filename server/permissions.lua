-- Every value of `field` referenced by Config.Peds, Config.Blacklist, Config.Whitelist and the per-store blacklist/whitelist (plus `extra`)
local function collectReferenced(field, extra)
    local values, seen = {}, {}

    local function addValues(list)
        if type(list) ~= "table" then
            return
        end
        for i = 1, #list do
            local value = list[i]
            if (type(value) == "string" or type(value) == "number") and not seen[value] then
                seen[value] = true
                values[#values + 1] = value
            end
        end
    end

    local function addEntryValues(entries)
        if type(entries) ~= "table" then
            return
        end
        for i = 1, #entries do
            addValues(entries[i][field])
        end
    end

    local function addGroupValues(group)
        if type(group) ~= "table" then
            return
        end
        for _, entries in pairs(group) do
            addEntryValues(entries)
        end
    end

    -- { male = { hair = {...}, components = { slot = {...} }, props = { slot = {...} } }, female = ... }
    local function addListValues(lists)
        if type(lists) ~= "table" then
            return
        end
        for _, genderSettings in pairs(lists) do
            addEntryValues(genderSettings.hair)
            addGroupValues(genderSettings.components)
            addGroupValues(genderSettings.props)
        end
    end

    addValues(extra)
    addEntryValues(Config.Peds and Config.Peds.pedConfig)
    addListValues(Config.Blacklist)
    addListValues(Config.Whitelist)
    for i = 1, #Config.Stores do
        addListValues(Config.Stores[i].blacklist)
        addListValues(Config.Stores[i].whitelist)
    end

    return values
end

local referencedAces = collectReferenced("aces", Config.Aces)
local referencedDiscordRoles = collectReferenced("discordRoles")

if #referencedDiscordRoles > 0 then
    AddEventHandler("playerJoining", function()
        DiscordRoles.prefetch(source)
    end)
end

-- Aces and Discord roles the player holds out of those the configs reference (Discord roles keep their config form)
lib.callback.register("illenium-appearance:server:GetPlayerPermissions", function(source)
    local aces = {}
    for i = 1, #referencedAces do
        local ace = referencedAces[i]
        if IsPlayerAceAllowed(source, ace) then
            aces[#aces + 1] = ace
        end
    end

    local discordRoles = {}
    if #referencedDiscordRoles > 0 then
        local playerRoles = DiscordRoles.get(source)
        for i = 1, #referencedDiscordRoles do
            local role = referencedDiscordRoles[i]
            if playerRoles[tostring(role)] then
                discordRoles[#discordRoles + 1] = role
            end
        end
    end

    -- characterId: the player's own character (Config.CreatorDrafts keys its local drafts with it)
    local characterId = Framework.GetPlayerID(source)
    return { aces = aces, discordRoles = discordRoles, characterId = characterId and tostring(characterId) or nil, staff = IsShopStaff(source) }
end)

local function listContains(items, item)
    for i = 1, #items do
        if items[i] == item then
            return true
        end
    end
    return false
end

-- Same rules as allowedForPlayer in game/customization.lua: list form { "police" } (any grade) and/or map form { police = 2 } (minimum grade)
local function groupMatches(rules, group)
    if not group or not group.name then
        return false
    end
    local minGrade = rules[group.name]
    if minGrade == nil then
        return listContains(rules, group.name)
    end
    if type(minGrade) ~= "number" then
        return true
    end
    local level = tonumber(group.grade and group.grade.level)
    return level ~= nil and level >= minGrade
end

local getESXJob2
if Framework.ESX() then
    local ESX
    -- job2 is a non-standard ESX extension; xPlayer.job2 = { name, grade } when installed
    getESXJob2 = function(src)
        ESX = ESX or exports["es_extended"]:getSharedObject()
        local xPlayer = ESX.GetPlayerFromId(src)
        local job2 = xPlayer and xPlayer.job2
        if type(job2) == "table" and job2.name then
            return { name = job2.name, grade = { level = tonumber(job2.grade) or 0 } }
        end
    end
end

local function hasAnyAce(src, aces)
    for i = 1, #aces do
        if IsPlayerAceAllowed(src, aces[i]) then
            return true
        end
    end
    return false
end

-- Server-side twin of the client checks for Config.Peds / blacklist / whitelist entries: true for entries without
-- jobs/gangs/aces/citizenids/discordRoles, else true when the player matches any of them. May yield (first Discord lookup).
function IsEntryAllowedForPlayer(src, entry)
    if not (entry.jobs or entry.gangs or entry.aces or entry.citizenids or entry.discordRoles) then
        return true
    end
    return (entry.jobs and (groupMatches(entry.jobs, Framework.GetJob(src)) or (getESXJob2 ~= nil and groupMatches(entry.jobs, getESXJob2(src)))))
        or (entry.gangs and groupMatches(entry.gangs, Framework.GetGang(src)))
        or (entry.aces and hasAnyAce(src, entry.aces))
        or (entry.citizenids and listContains(entry.citizenids, Framework.GetPlayerID(src)))
        or (entry.discordRoles and DiscordRoles.hasAny(src, entry.discordRoles))
        or false
end
