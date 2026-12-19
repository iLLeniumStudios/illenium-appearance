-- illenium-dump server: reassembles the client's latent event chunks, resolves hashes to names by joaat-matching candidate
-- strings and writes <build>-<timestamp>.json to this resource's output/ folder, or to the directory of the
-- illdump_output convar when it is set (written with io.open, so the server process needs write access there).
-- luacheck: read globals Candidates DumpPatterns

local RESOURCE = GetCurrentResourceName()
local OUTPUT_DIR = GetConvar("illdump_output", "")
local MAX_PAYLOAD = 64 * 1024 * 1024

---Jenkins one-at-a-time hash as used by GET_HASH_KEY (case-insensitive)
---@param text string
---@return integer
local function joaat(text)
    local hash = 0
    for i = 1, #text do
        local byte = text:byte(i)
        if byte >= 65 and byte <= 90 then
            byte = byte + 32
        end
        hash = (hash + byte) & 0xFFFFFFFF
        hash = (hash + (hash << 10)) & 0xFFFFFFFF
        hash = hash ~ (hash >> 6)
    end
    hash = (hash + (hash << 3)) & 0xFFFFFFFF
    hash = hash ~ (hash >> 11)
    hash = (hash + (hash << 15)) & 0xFFFFFFFF
    return hash
end

local function buildNames(data)
    local names = {}
    local function add(name)
        local hash = joaat(name)
        names[hash] = names[hash] or name
    end
    for _, list in ipairs({ Candidates.collections, Candidates.overlays, Candidates.updateGroups, Candidates.facings }) do
        for _, name in ipairs(list) do
            add(name)
        end
    end
    local collectionNames = {}
    for _, ped in ipairs(data.freemode or {}) do
        for _, collection in ipairs(ped.collections) do
            collectionNames[#collectionNames + 1] = collection.name
            add(collection.name)
        end
    end
    for _, token in ipairs(DumpPatterns.tokens(collectionNames)) do
        add(DumpPatterns.collection(token))
        DumpPatterns.forEachOverlay(token, add)
    end
    return names
end

local function resolve(data)
    local names = buildNames(data)
    local unresolved = {}
    local function name(hash, kind)
        local found = names[hash]
        if not found and hash ~= 0 then
            unresolved[kind .. ":" .. hash] = { kind = kind, hash = hash }
        end
        return found
    end
    for _, character in ipairs(data.tattoos or {}) do
        for _, item in ipairs(character.items) do
            item.collectionName = name(item.collection, "collection")
            item.presetName = name(item.preset, "preset")
            item.updateGroupName = name(item.updateGroup, "updateGroup")
        end
    end
    for _, ped in ipairs(data.freemode or {}) do
        for _, hair in ipairs(ped.hair) do
            for _, forced in ipairs(hair.shop and hair.shop.forcedComponents or {}) do
                forced.name = name(forced.nameHash, "forced")
            end
        end
    end
    local list = {}
    for _, entry in pairs(unresolved) do
        list[#list + 1] = entry
    end
    table.sort(list, function(a, b)
        if a.kind ~= b.kind then
            return a.kind < b.kind
        end
        return a.hash < b.hash
    end)
    data.unresolved = list
end

local function write(build, payload)
    local file = ("%d-%s.json"):format(build, os.date("!%Y%m%dT%H%M%SZ"))
    if OUTPUT_DIR ~= "" then
        local path = OUTPUT_DIR .. "/" .. file
        local handle = assert(io.open(path, "wb"))
        handle:write(payload)
        handle:close()
        return path
    end
    -- SaveResourceFile does not create folders: output/ ships with the resource; the resource root is the fallback
    if SaveResourceFile(RESOURCE, "output/" .. file, payload, -1) then
        return GetResourcePath(RESOURCE) .. "/output/" .. file
    end
    if SaveResourceFile(RESOURCE, file, payload, -1) then
        return GetResourcePath(RESOURCE) .. "/" .. file
    end
    error(("could not write %s to %s"):format(file, GetResourcePath(RESOURCE)))
end

local pending = {} -- [source:id] = { total, received, parts }

RegisterNetEvent("illenium-dump:chunk", function(id, part, total, chunk)
    local src = source
    local key = src .. ":" .. tostring(id)
    local entry = pending[key]
    if not entry then
        entry = { total = total, received = 0, size = 0, parts = {} }
        pending[key] = entry
    end
    if type(chunk) ~= "string" or part < 1 or part > entry.total then
        return
    end
    TriggerClientEvent("illenium-dump:ack", src, id, part)
    if entry.parts[part] then
        return -- resent after a lost ack
    end
    entry.parts[part] = chunk
    entry.received = entry.received + 1
    entry.size = entry.size + #chunk
    if entry.size > MAX_PAYLOAD then
        pending[key] = nil
        print(("[illenium-dump] payload of %s exceeds %d bytes, dropped"):format(src, MAX_PAYLOAD))
        return
    end
    if part % 25 == 0 then
        print(("[illenium-dump] %s: %d/%d chunks"):format(src, entry.received, entry.total))
    end
    if entry.received < entry.total then
        return
    end
    pending[key] = nil

    local ok, err = pcall(function()
        local data = json.decode(table.concat(entry.parts))
        data.meta.serverBuild = GetGameBuildNumber()
        data.meta.savedAt = os.date("!%Y-%m-%dT%H:%M:%SZ")
        resolve(data)
        local path = write(data.meta.gameBuild, json.encode(data, { indent = true }))
        print(("[illenium-dump] %s: build %d, %d unresolved hashes, saved %s"):format(GetPlayerName(src) or src,
            data.meta.gameBuild, #data.unresolved, path))
        TriggerClientEvent("illenium-dump:saved", src, path)
    end)
    if not ok then
        print(("[illenium-dump] saving the dump of %s failed: %s"):format(src, err))
    end
end)

RegisterNetEvent("illenium-dump:failed", function(message)
    print(("[illenium-dump] client %s failed: %s"):format(source, message))
end)

AddEventHandler("playerDropped", function()
    local prefix = source .. ":"
    for key in pairs(pending) do
        if key:sub(1, #prefix) == prefix then
            pending[key] = nil
        end
    end
end)
