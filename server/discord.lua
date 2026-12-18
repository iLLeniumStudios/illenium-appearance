-- Discord roles for `discordRoles` entries (Config.Peds, Config.Blacklist, Config.Whitelist, store lists), cached per player.
-- Providers: Badger_Discord_API or zdiscord when started, else the Discord HTTP API with Config.Discord.botToken, else none.
local discordConfig = Config.Discord or {}
local REFRESH_MS = math.max(1, tonumber(discordConfig.refreshMinutes) or 10) * 60000
local ERROR_RETRY_MS = 60000
local FIRST_FETCH_TIMEOUT_MS = 5000
local MAX_HTTP_ATTEMPTS = 3
local EMPTY = {}

local cache = {}    -- src -> { roles = { [roleId] = true }, fetchedAt = GetGameTimer() }
local inflight = {} -- src -> true while a lookup runs

local function warn(message)
    print(("^3[illenium-appearance] %s^0"):format(message))
end

local function getDiscordId(src)
    local identifier = GetPlayerIdentifierByType(src, "discord")
    return identifier and identifier:sub(#"discord:" + 1) or nil
end

-- HTTP provider: one request at a time, honouring Discord's per-route bucket headers and 429 Retry-After
local httpDisabled = false
local rateLimitedUntil = 0
local queue, queueRunning = {}, false

local function getHeader(headers, name)
    if type(headers) ~= "table" then
        return nil
    end
    for key, value in pairs(headers) do
        if type(key) == "string" and key:lower() == name then
            return value
        end
    end
    -- An explicit value: tonumber() of no value throws
    return nil
end

local function httpGet(url, headers)
    local p = promise.new()
    PerformHttpRequest(url, function(status, body, responseHeaders)
        p:resolve({ status = status, body = body, headers = responseHeaders })
    end, "GET", "", headers)
    return Citizen.Await(p)
end

-- Role id list, {} when the user is not in the guild, nil on errors
local function requestMemberRoles(discordId)
    local url = ("https://discord.com/api/v10/guilds/%s/members/%s"):format(discordConfig.guildId, discordId)
    local headers = { Authorization = "Bot " .. discordConfig.botToken }

    for _ = 1, MAX_HTTP_ATTEMPTS do
        local delay = rateLimitedUntil - GetGameTimer()
        if delay > 0 then
            Wait(delay)
        end

        local response = httpGet(url, headers)
        local resetAfter = tonumber(getHeader(response.headers, "x-ratelimit-reset-after"))
        if tonumber(getHeader(response.headers, "x-ratelimit-remaining")) == 0 and resetAfter then
            rateLimitedUntil = GetGameTimer() + math.ceil(resetAfter * 1000)
        end

        local status = response.status
        if status == 200 then
            return json.decode(response.body).roles or {}
        elseif status == 404 then
            return {}
        elseif status == 429 then
            local retryAfter = tonumber(getHeader(response.headers, "retry-after")) or resetAfter or 1
            rateLimitedUntil = GetGameTimer() + math.ceil(retryAfter * 1000)
        elseif status == 401 or status == 403 then
            -- Repeated 401/403 count against Discord's invalid request limit: stop until the resource restarts
            httpDisabled = true
            warn(("Discord API refused the role lookup (HTTP %d): check illenium-appearance:discordToken and that the bot is in guild %s. Role lookups via the bot token are disabled until restart."):format(status, discordConfig.guildId))
            return nil
        else
            warn(("Discord API role lookup failed (HTTP %s)"):format(status))
            return nil
        end
    end
    return nil
end

-- A failing lookup (bad JSON, unexpected response) answers nil for that job only; the queue keeps running
local function processQueue()
    while #queue > 0 do
        local job = table.remove(queue, 1)
        local roles
        if not httpDisabled then
            local ok, result = pcall(requestMemberRoles, job.discordId)
            if ok then
                roles = result
            else
                warn(("Discord API role lookup failed: %s"):format(result))
            end
        end
        job.promise:resolve(roles)
    end
    queueRunning = false
end

local function fetchRolesHttp(discordId)
    local p = promise.new()
    queue[#queue + 1] = { discordId = discordId, promise = p }
    if not queueRunning then
        queueRunning = true
        CreateThread(processQueue)
    end
    return Citizen.Await(p)
end

local providers = {
    Badger_Discord_API = function(src)
        local roles = exports.Badger_Discord_API:GetDiscordRoles(src)
        return type(roles) == "table" and roles or nil
    end,
    zdiscord = function(src)
        return exports.zdiscord:getRoles(src)
    end,
    http = function(_, discordId)
        return fetchRolesHttp(discordId)
    end,
}

local function httpConfigured()
    return not httpDisabled and (discordConfig.guildId or "") ~= "" and (discordConfig.botToken or "") ~= ""
end

local providerName = discordConfig.provider or "auto"
if providerName ~= "auto" and providerName ~= "none" and not providers[providerName] then
    warn(("Unknown Config.Discord.provider %q, using \"auto\""):format(tostring(providerName)))
    providerName = "auto"
end

-- Resolved per lookup: provider resources may start after this one
local function resolveProvider()
    if providerName == "http" then
        return httpConfigured() and "http" or nil
    elseif providerName ~= "auto" then
        return GetResourceState(providerName) == "started" and providerName or nil
    end
    if GetResourceState("Badger_Discord_API") == "started" then
        return "Badger_Discord_API"
    elseif GetResourceState("zdiscord") == "started" then
        return "zdiscord"
    elseif httpConfigured() then
        return "http"
    end
end

local warnedNoProvider = false

local function refresh(src)
    local discordId = getDiscordId(src)
    local roles
    if not discordId or providerName == "none" then
        roles = EMPTY -- no Discord account linked to FiveM, or lookups disabled
    else
        local provider = resolveProvider()
        if provider then
            -- A provider export that throws counts as a failed lookup (retried after ERROR_RETRY_MS)
            local ok, result = pcall(providers[provider], src, discordId)
            if ok then
                roles = type(result) == "table" and result or nil
            else
                warn(("Discord role lookup via %s failed: %s"):format(provider, result))
            end
        elseif not warnedNoProvider then
            -- roles stays nil: retried after ERROR_RETRY_MS, a provider resource may start later
            warnedNoProvider = true
            warn("discordRoles are configured but no Discord provider is available (start Badger_Discord_API or zdiscord, or set Config.Discord.guildId and illenium-appearance:discordToken)")
        end
    end

    if not DoesPlayerExist(src) then
        return
    end

    local previous = cache[src]
    if not roles then
        -- Keep the last known roles and retry sooner than a regular refresh
        cache[src] = {
            roles = previous and previous.roles or EMPTY,
            fetchedAt = GetGameTimer() - REFRESH_MS + ERROR_RETRY_MS
        }
        return
    end

    local roleSet = {}
    for _, role in pairs(roles) do
        roleSet[tostring(role)] = true
    end
    cache[src] = { roles = roleSet, fetchedAt = GetGameTimer() }
end

local function startRefresh(src)
    if inflight[src] then
        return
    end
    inflight[src] = true
    CreateThread(function()
        local ok, err = pcall(refresh, src)
        inflight[src] = nil
        if not ok then
            warn(("Discord role lookup failed: %s"):format(err))
        end
    end)
end

DiscordRoles = {}

-- Starts a background lookup unless one is fresh or running (e.g. on join)
function DiscordRoles.prefetch(src)
    local entry = cache[src]
    if not entry or GetGameTimer() - entry.fetchedAt >= REFRESH_MS then
        startRefresh(src)
    end
end

-- Set of the player's role ids (strings). Stale roles are returned while a refresh runs in the background;
-- the first lookup of a player waits up to FIRST_FETCH_TIMEOUT_MS (yields).
function DiscordRoles.get(src)
    DiscordRoles.prefetch(src)
    local entry = cache[src]
    if not entry then
        local deadline = GetGameTimer() + FIRST_FETCH_TIMEOUT_MS
        repeat
            Wait(50)
            entry = cache[src]
        until entry or not inflight[src] or GetGameTimer() >= deadline
    end
    return entry and entry.roles or EMPTY
end

-- True when the player has any of the role ids (strings or numbers)
function DiscordRoles.hasAny(src, roleIds)
    local roles = DiscordRoles.get(src)
    for i = 1, #roleIds do
        if roles[tostring(roleIds[i])] then
            return true
        end
    end
    return false
end

AddEventHandler("playerDropped", function()
    cache[source] = nil
end)
