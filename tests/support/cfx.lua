-- luacheck: ignore
-- FiveM server environment for the specs (environment / stub approach after Heritage-RP/hrp-illenium-appearance's
-- tests/lua/harness.lua, MIT, by DrHurel). Cfx.new() loads the resource's real shared and server files, unmodified,
-- into a fresh global table with:
--   * FiveM natives and globals the server files use (events, callbacks, exports, players, peds, routing buckets, aces,
--     convars, timers), with a cooperative scheduler: handlers run in coroutines, Citizen.Await yields until its promise
--     is resolved, and specs can hold a handler at any database / money call with a gate to interleave requests
--   * ox_lib (callback.register, notify, addCommand), json, oxmysql (an in-memory database answering exactly the queries
--     of server/database/*.lua; anything else raises), ox_inventory, and the framework cores (qbx_core by default,
--     qb-core, es_extended or ox_core) behind the resource's own framework layer
-- Nothing is stubbed by name pattern: a native the code starts using without a stub here fails loudly.
local json = require("support.json")

local Cfx = {}

Cfx.json = json

local unexpectedErrors = {} -- errors of tasks (handlers, threads, timers) of every environment, see Cfx.takeErrors

---Returns and forgets the script errors raised in any environment since the last call. Specs check it after each test:
---an error in a thread nobody awaits (CreateThread, timers) would otherwise only print, like on a real server.
function Cfx.takeErrors()
    local list = unexpectedErrors
    unexpectedErrors = {}
    return list
end

local RESOURCE_NAME = "illenium-appearance"

local SHARED_FILES = {
    "shared/config.lua",
    "shared/defaults.lua",
    "shared/pricing.lua",
    "shared/glovearms.lua",
    "shared/armsdata.lua",
    "shared/layering.lua",
    "shared/drafts.lua",
    "shared/stock.lua",
    "shared/pieces.lua",
    "shared/storeoutfits.lua",
    "shared/thumbnails.lua",
    "shared/blacklist.lua",
    "shared/whitelist.lua",
    "shared/peds.lua",
    "shared/tattoos.lua",
    "shared/framework/framework.lua",
    "shared/framework/esx/util.lua",
    "locales/locales.lua",
    "locales/en.lua",
}

-- fxmanifest server_scripts in order (Lua only), without the ESX-only callback / management files
local SERVER_FILES = {
    "server/database/database.lua",
    "server/database/jobgrades.lua",
    "server/database/managementoutfits.lua",
    "server/database/playeroutfitcodes.lua",
    "server/database/playeroutfits.lua",
    "server/database/players.lua",
    "server/database/playerskins.lua",
    "server/database/starteroutfits.lua",
    "server/database/users.lua",
    "server/database/wornclothing.lua",
    "server/framework/qb/main.lua",
    "server/framework/qbx/main.lua",
    "server/framework/esx/main.lua",
    "server/framework/esx/migrate.lua",
    "server/framework/ox/main.lua",
    "server/util.lua",
    "server/validation.lua",
    "server/server.lua",
    "server/inventory/inventory.lua",
    "server/inventory/ox.lua",
    "server/inventory/framework.lua",
    "server/prices.lua",
    "server/clothingitems.lua",
    "server/issuedoutfits.lua",
    "server/outfitbag.lua",
    "server/starteroutfits.lua",
    "server/migrate.lua",
    "server/staffmode.lua",
    "server/thumbnails.lua",
    "server/discord.lua",
    "server/permissions.lua",
    "server/exports.lua",
    "server/framework/esx/compatibility.lua",
}

-- Pure data files, parsed once (shared/tattoos.lua is ~7000 lines) and deep-copied into every environment
local DATA_FILES = { ["shared/tattoos.lua"] = "Tattoos", ["shared/peds.lua"] = "Peds" }

local FRAMEWORK_RESOURCES = { qbx = "qbx_core", qb = "qb-core", esx = "es_extended", ox = "ox_core" }

local function deepCopy(value, seen)
    if type(value) ~= "table" then
        return value
    end
    seen = seen or {}
    if seen[value] then
        return seen[value]
    end
    local copy = {}
    seen[value] = copy
    for key, item in pairs(value) do
        copy[deepCopy(key, seen)] = deepCopy(item, seen)
    end
    return setmetatable(copy, getmetatable(value))
end
Cfx.deepCopy = deepCopy

-- Vectors (only what the server files use: fields, -, +, * and # for the length)

local vectorMeta = {}

local function makeVector(x, y, z, w)
    return setmetatable({ x = x + 0.0, y = y + 0.0, z = z and z + 0.0, w = w and w + 0.0 }, vectorMeta)
end

vectorMeta.__sub = function(a, b)
    return makeVector(a.x - b.x, a.y - b.y, (a.z or 0) - (b.z or 0))
end
vectorMeta.__add = function(a, b)
    return makeVector(a.x + b.x, a.y + b.y, (a.z or 0) + (b.z or 0))
end
vectorMeta.__mul = function(a, b)
    if type(a) == "number" then
        a, b = b, a
    end
    return makeVector(a.x * b, a.y * b, (a.z or 0) * b)
end
vectorMeta.__len = function(a)
    return math.sqrt(a.x * a.x + a.y * a.y + (a.z or 0) * (a.z or 0) + (a.w or 0) * (a.w or 0))
end
vectorMeta.__eq = function(a, b)
    return a.x == b.x and a.y == b.y and a.z == b.z and a.w == b.w
end

local function vector3(x, y, z)
    return makeVector(x, y, z)
end

local function vector4(x, y, z, w)
    return makeVector(x, y, z, w)
end
Cfx.vector3 = vector3

-- GetHashKey / joaat (Jenkins one-at-a-time on the lower-cased name), as a signed 32-bit value like the natives return
local function joaat(name)
    local hash = 0
    name = tostring(name):lower()
    for i = 1, #name do
        hash = (hash + name:byte(i)) & 0xFFFFFFFF
        hash = (hash + (hash << 10)) & 0xFFFFFFFF
        hash = hash ~ (hash >> 6)
    end
    hash = (hash + (hash << 3)) & 0xFFFFFFFF
    hash = hash ~ (hash >> 11)
    hash = (hash + (hash << 15)) & 0xFFFFFFFF
    if hash >= 0x80000000 then
        hash = hash - 0x100000000
    end
    return hash
end
Cfx.joaat = joaat

-- Promises (the subset of CfxLua's promise library the server files use)

local promiseMeta = {}
promiseMeta.__index = promiseMeta

function promiseMeta:resolve(value)
    if self.state == "pending" then
        self.state, self.value = "resolved", value
    end
end

function promiseMeta:reject(err)
    if self.state == "pending" then
        self.state, self.value = "rejected", err
    end
end

local promise = {
    new = function()
        return setmetatable({ state = "pending" }, promiseMeta)
    end
}

local dataCache = {}

local function loadInto(env, path)
    local chunk, err = loadfile(path, "t", env)
    if not chunk then
        error(("cannot load %s: %s"):format(path, err), 0)
    end
    chunk()
end

-- Source text of a file: io where it exists (Lua, busted), else the reader tests/run.mjs gives fengari
local function readSource(path)
    if io and io.open then
        local file, err = io.open(path, "rb")
        if not file then
            error(("cannot read %s: %s"):format(path, err), 0)
        end
        local source = file:read("a")
        file:close()
        return source
    end
    local source, err = MINI_BUSTED_READ_FILE(path)
    if not source then
        error(("cannot read %s: %s"):format(path, err), 0)
    end
    return source
end

---Loads a client / game file that uses CfxLua compile-time hashes (`name`) into `env` (a new table unless given) and
---runs it. Each `name` becomes its joaat value, like CfxLua does; backticks inside strings or comments are not
---supported. Returns env and names: [hash] = the name as written, for readable assertions.
function Cfx.loadGameFile(path, env)
    env = env or {}
    local names = {}
    local source = readSource(path):gsub("`([^`\n]*)`", function(name)
        local hash = joaat(name)
        names[hash] = name
        return "(" .. hash .. ")"
    end)
    local chunk, err = load(source, "@" .. path, "t", env)
    if not chunk then
        error(("cannot load %s: %s"):format(path, err), 0)
    end
    chunk()
    return env, names
end

local function loadData(env, path)
    local key = DATA_FILES[path]
    if not dataCache[path] then
        local scratch = setmetatable({ Config = {} }, { __index = _G })
        loadInto(scratch, path)
        dataCache[path] = scratch.Config[key]
    end
    env.Config[key] = deepCopy(dataCache[path])
end

-- In-memory oxmysql

local function newDatabase(H)
    local tables = { playerskins = {}, users = {}, players = {}, player_outfits = {}, player_outfit_codes = {}, player_worn_clothing = {}, management_outfits = {} }
    local nextId = {}

    local function insert(name, row)
        nextId[name] = (nextId[name] or 0) + 1
        row.id = row.id or nextId[name]
        local rows = tables[name]
        rows[#rows + 1] = row
        return row.id
    end

    local function select(name, predicate)
        local found = {}
        for _, row in ipairs(tables[name]) do
            if predicate(row) then
                found[#found + 1] = deepCopy(row)
            end
        end
        return found
    end

    local function update(name, predicate, apply)
        local count = 0
        for _, row in ipairs(tables[name]) do
            if predicate(row) then
                apply(row)
                count = count + 1
            end
        end
        return { affectedRows = count }
    end

    local function delete(name, predicate)
        local kept, count = {}, 0
        for _, row in ipairs(tables[name]) do
            if predicate(row) then
                count = count + 1
            else
                kept[#kept + 1] = row
            end
        end
        tables[name] = kept
        return { affectedRows = count }
    end

    local function newestFirst(rows)
        table.sort(rows, function(a, b)
            return a.id > b.id
        end)
        return { rows[1] }
    end

    -- MySQL's default collations compare strings case-insensitively
    local function sameText(a, b)
        return type(a) == "string" and type(b) == "string" and a:lower() == b:lower()
    end

    local function outfitRow(p, withHair)
        return { citizenid = p[1], outfitname = p[2], model = p[3], components = p[4], props = p[5], hair = withHair and p[6] or nil, headoverlays = withHair and p[7] or nil }
    end

    local QUERIES = {
        -- whole tables (migrations)
        ["SELECT * FROM playerskins"] = function()
            return select("playerskins", function() return true end)
        end,
        ["SELECT * FROM players"] = function()
            return select("players", function() return true end)
        end,
        ["SELECT * FROM users"] = function()
            return select("users", function() return true end)
        end,
        ["SELECT * FROM management_outfits WHERE type = ? AND job_name = ? AND gender = ?"] = function(p)
            return select("management_outfits", function(r) return r.type == p[1] and r.job_name == p[2] and sameText(r.gender, p[3]) end)
        end,
        ["SELECT * FROM management_outfits WHERE id = ?"] = function(p)
            return select("management_outfits", function(r) return r.id == p[1] end)
        end,
        -- playerskins
        ["UPDATE playerskins SET active = 0 WHERE citizenid = ?"] = function(p)
            return update("playerskins", function(r) return r.citizenid == p[1] end, function(r) r.active = 0 end)
        end,
        ["DELETE FROM playerskins WHERE citizenid = ? AND model = ?"] = function(p)
            return delete("playerskins", function(r) return r.citizenid == p[1] and r.model == p[2] end)
        end,
        ["DELETE FROM playerskins WHERE citizenid = ?"] = function(p)
            return delete("playerskins", function(r) return r.citizenid == p[1] end)
        end,
        ["INSERT INTO playerskins (citizenid, model, skin, active) VALUES (?, ?, ?, 1)"] = function(p)
            return { insertId = insert("playerskins", { citizenid = p[1], model = p[2], skin = p[3], active = 1 }) }
        end,
        ["INSERT INTO playerskins (citizenid, model, skin, active) VALUES (?, ?, ?, ?)"] = function(p)
            return { insertId = insert("playerskins", { citizenid = p[1], model = p[2], skin = p[3], active = p[4] }) }
        end,
        ["SELECT skin FROM playerskins WHERE citizenid = ? AND model = ? ORDER BY id DESC LIMIT 1"] = function(p)
            return newestFirst(select("playerskins", function(r) return r.citizenid == p[1] and r.model == p[2] end))
        end,
        ["SELECT skin FROM playerskins WHERE citizenid = ? AND active = ? ORDER BY id DESC LIMIT 1"] = function(p)
            return newestFirst(select("playerskins", function(r) return r.citizenid == p[1] and r.active == p[2] end))
        end,
        -- users (ESX)
        ["UPDATE users SET skin = ? WHERE identifier = ?"] = function(p)
            return update("users", function(r) return r.identifier == p[2] end, function(r) r.skin = p[1] end)
        end,
        ["SELECT skin FROM users WHERE identifier = ?"] = function(p)
            return select("users", function(r) return r.identifier == p[1] end)
        end,
        -- player_outfits
        ["SELECT * FROM player_outfits WHERE citizenid = ?"] = function(p)
            return select("player_outfits", function(r) return r.citizenid == p[1] end)
        end,
        ["SELECT * FROM player_outfits WHERE id = ?"] = function(p)
            return select("player_outfits", function(r) return r.id == p[1] end)
        end,
        ["SELECT * FROM player_outfits WHERE id = ? AND citizenid = ?"] = function(p)
            return select("player_outfits", function(r) return r.id == p[1] and r.citizenid == p[2] end)
        end,
        ["SELECT * FROM player_outfits WHERE outfitname = ? AND citizenid = ?"] = function(p)
            return select("player_outfits", function(r) return sameText(r.outfitname, p[1]) and r.citizenid == p[2] end)
        end,
        ["INSERT INTO player_outfits (citizenid, outfitname, model, components, props) VALUES (?, ?, ?, ?, ?)"] = function(p)
            return { insertId = insert("player_outfits", outfitRow(p, false)) }
        end,
        ["INSERT INTO player_outfits (citizenid, outfitname, model, components, props, hair, headoverlays) VALUES (?, ?, ?, ?, ?, ?, ?)"] = function(p)
            return { insertId = insert("player_outfits", outfitRow(p, true)) }
        end,
        ["UPDATE player_outfits SET model = ?, components = ?, props = ? WHERE id = ? AND citizenid = ?"] = function(p)
            return update("player_outfits", function(r) return r.id == p[4] and r.citizenid == p[5] end, function(r)
                r.model, r.components, r.props = p[1], p[2], p[3]
            end)
        end,
        ["UPDATE player_outfits SET model = ?, components = ?, props = ?, hair = ?, headoverlays = ? WHERE id = ? AND citizenid = ?"] = function(p)
            return update("player_outfits", function(r) return r.id == p[6] and r.citizenid == p[7] end, function(r)
                r.model, r.components, r.props, r.hair, r.headoverlays = p[1], p[2], p[3], p[4], p[5]
            end)
        end,
        ["UPDATE player_outfits SET outfitname = ? WHERE id = ? AND citizenid = ?"] = function(p)
            return update("player_outfits", function(r) return r.id == p[2] and r.citizenid == p[3] end, function(r)
                r.outfitname = p[1]
            end)
        end,
        ["DELETE FROM player_outfits WHERE id = ? AND citizenid = ?"] = function(p)
            return delete("player_outfits", function(r) return r.id == p[1] and r.citizenid == p[2] end)
        end,
        -- player_outfit_codes
        ["SELECT * FROM player_outfit_codes WHERE code = ?"] = function(p)
            return select("player_outfit_codes", function(r) return r.code == p[1] end)
        end,
        ["SELECT * FROM player_outfit_codes WHERE outfitID = ?"] = function(p)
            return select("player_outfit_codes", function(r) return r.outfitid == p[1] end)
        end,
        ["INSERT INTO player_outfit_codes (outfitid, code) VALUES (?, ?)"] = function(p)
            return { insertId = insert("player_outfit_codes", { outfitid = p[1], code = p[2] }) }
        end,
        ["DELETE FROM player_outfit_codes WHERE outfitid = ?"] = function(p)
            return delete("player_outfit_codes", function(r) return r.outfitid == p[1] end)
        end,
        -- player_worn_clothing (primary key citizenid + model)
        ["SELECT pieces, pending FROM player_worn_clothing WHERE citizenid = ? AND model = ?"] = function(p)
            return select("player_worn_clothing", function(r) return r.citizenid == p[1] and r.model == p[2] end)
        end,
        ["DELETE FROM player_worn_clothing WHERE citizenid = ?"] = function(p)
            return delete("player_worn_clothing", function(r) return r.citizenid == p[1] end)
        end,
        ["SELECT model, pending FROM player_worn_clothing WHERE citizenid = ? AND pending IS NOT NULL"] = function(p)
            return select("player_worn_clothing", function(r) return r.citizenid == p[1] and r.pending ~= nil end)
        end,
        ["INSERT INTO player_worn_clothing (citizenid, model, pieces, pending) VALUES (?, ?, ?, ?) ON DUPLICATE KEY UPDATE pieces = VALUES(pieces), pending = VALUES(pending)"] = function(p)
            local result = update("player_worn_clothing", function(r) return r.citizenid == p[1] and r.model == p[2] end, function(r)
                r.pieces, r.pending = p[3], p[4]
            end)
            if result.affectedRows == 0 then
                insert("player_worn_clothing", { citizenid = p[1], model = p[2], pieces = p[3], pending = p[4] })
            end
            return { affectedRows = 1 }
        end,
    }

    local function execute(sql, params)
        local normalized = sql:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
        local handler = QUERIES[normalized]
        if not handler then
            error("fake oxmysql: unhandled query: " .. normalized, 0)
        end
        params = params or {}
        -- oxmysql expands table parameters into SQL: client data must never reach a query as a table
        for key, value in pairs(params) do
            local kind = type(value)
            if kind ~= "string" and kind ~= "number" and kind ~= "boolean" then
                error(("fake oxmysql: parameter %s of %q is a %s"):format(tostring(key), normalized, kind), 0)
            end
        end
        H.queries[#H.queries + 1] = { sql = normalized, params = deepCopy(params) }
        if H.hooks.query then
            H.hooks.query(normalized, params)
        end
        return handler(params)
    end

    local function rowsOf(result)
        return result.affectedRows == nil and result.insertId == nil and result or nil
    end

    local MySQL = {
        -- query.await returns rows for SELECTs and the result object for the other statements
        query = { await = execute },
        single = { await = function(sql, params) return (rowsOf(execute(sql, params)) or {})[1] end },
        scalar = {
            await = function(sql, params)
                local row = (rowsOf(execute(sql, params)) or {})[1]
                if row then
                    local column = sql:match("^%s*SELECT%s+([%w_]+)")
                    return row[column]
                end
            end
        },
        insert = { await = function(sql, params) return execute(sql, params).insertId end },
        update = { await = function(sql, params) return execute(sql, params).affectedRows end },
        transaction = {
            await = function(queries)
                local snapshot = deepCopy(tables)
                local ok, err = pcall(function()
                    for i = 1, #queries do
                        execute(queries[i].query, queries[i].values)
                    end
                end)
                if not ok then
                    for name, rows in pairs(snapshot) do
                        tables[name] = rows
                    end
                    H.log("fake oxmysql transaction rolled back: " .. tostring(err))
                    return false
                end
                return true
            end
        },
        ready = function() end,
    }

    return MySQL, function(name)
        return tables[name]
    end
end

-- Builds the per-framework core resource exports from the generic player records

local function frameworkJob(group)
    group = group or { name = "unemployed", grade = 0 }
    return { name = group.name, label = group.name, isboss = group.isboss == true, onduty = true, grade = { level = group.grade or 0, name = "grade" .. tostring(group.grade or 0) } }
end

local function installFramework(H, name)
    local env = H.env
    local function player(src)
        local p = H.players[tonumber(src)]
        return p and p.loaded and p or nil
    end
    local function removeCash(p, amount)
        if H.hooks.removeMoney then
            H.hooks.removeMoney(p.src, amount)
        end
        if p.cash < amount then
            return false
        end
        p.cash = p.cash - amount
        return true
    end

    if name == "qbx" or name == "qb" then
        local function playerData(p)
            return {
                citizenid = p.citizenid,
                source = p.src,
                money = { cash = p.cash, bank = p.bank },
                job = frameworkJob(p.job),
                gang = frameworkJob(p.gang or { name = "none", grade = 0 }),
                jobs = p.jobs or {},
                gangs = p.gangs or {},
            }
        end
        if name == "qbx" then
            H.resourceExports.qbx_core = {
                GetJobs = function() return { police = { label = "Police" }, mechanic = { label = "Mechanic" } } end,
                GetGangs = function() return { none = { label = "No gang" }, ballas = { label = "Ballas" } } end,
                GetPlayer = function(_, src)
                    local p = player(src)
                    return p and { PlayerData = playerData(p) }
                end,
                GetMoney = function(_, src, moneyType)
                    local p = player(src)
                    if not p then
                        return false
                    end
                    return ({ cash = p.cash, bank = p.bank })[moneyType]
                end,
                RemoveMoney = function(_, src, moneyType, amount)
                    local p = player(src)
                    if p and moneyType == "bank" then
                        if p.bank < amount then
                            return false
                        end
                        p.bank = p.bank - amount
                        return true
                    end
                    return p ~= nil and moneyType == "cash" and removeCash(p, amount)
                end,
                AddMoney = function(_, src, moneyType, amount)
                    local p = player(src)
                    if not p or (moneyType ~= "cash" and moneyType ~= "bank") then
                        return false
                    end
                    p[moneyType] = p[moneyType] + amount
                    return true
                end,
                CreateUseableItem = function(_, itemName, fn)
                    H.usableItems[itemName] = fn
                end,
            }
        else
            local QBCore = { Functions = {} }
            function QBCore.Functions.GetPlayer(src)
                local p = player(src)
                if not p then
                    return nil
                end
                return {
                    PlayerData = playerData(p),
                    Functions = {
                        RemoveMoney = function(moneyType, amount)
                            return moneyType == "cash" and removeCash(p, amount)
                        end,
                        AddMoney = function(moneyType, amount)
                            if moneyType ~= "cash" then
                                return false
                            end
                            p.cash = p.cash + amount
                            return true
                        end,
                    }
                }
            end
            function QBCore.Functions.CreateUseableItem(itemName, fn)
                H.usableItems[itemName] = fn
            end
            H.resourceExports["qb-core"] = { GetCoreObject = function() return QBCore end }
        end
    elseif name == "esx" then
        -- es_extended's own inventory (esx_inventory): one count per item name, H.esxItems[src][name]
        local function esxItems(src)
            H.esxItems[src] = H.esxItems[src] or {}
            return H.esxItems[src]
        end
        local ESX = {}
        function ESX.GetPlayerFromId(src)
            local p = player(src)
            if not p then
                return nil
            end
            local job = p.job or { name = "unemployed", grade = 0 }
            local items = esxItems(p.src)
            return {
                identifier = p.citizenid,
                getInventoryItem = function(itemName)
                    return { name = itemName, count = items[itemName] or 0 }
                end,
                canCarryItem = function(_, count)
                    return count <= (H.esxCarryLimit or math.huge)
                end,
                addInventoryItem = function(itemName, count)
                    items[itemName] = (items[itemName] or 0) + count
                    return true
                end,
                removeInventoryItem = function(itemName, count)
                    if (items[itemName] or 0) < count then
                        return false
                    end
                    items[itemName] = items[itemName] - count
                    return true
                end,
                job2 = p.job2 and { name = p.job2.name, grade = p.job2.grade } or nil,
                getAccount = function(account)
                    if account == "money" then
                        return { name = "money", money = p.cash }
                    end
                end,
                removeAccountMoney = function(_, amount)
                    removeCash(p, amount)
                end,
                addAccountMoney = function(_, amount)
                    p.cash = p.cash + amount
                end,
                getJob = function()
                    return { name = job.name, label = job.name, grade = job.grade or 0, grade_name = job.gradeName or ("grade" .. tostring(job.grade or 0)), onDuty = true }
                end,
            }
        end
        function ESX.RegisterUsableItem(itemName, fn)
            H.usableItems[itemName] = fn
        end
        H.resourceExports.es_extended = { getSharedObject = function() return ESX end }
    elseif name == "ox" then
        -- ox_core: groups { [name] = grade }, H.oxGroups[name] = { label, type, grades = { ... } } (grades start at 1)
        local Ox = {}
        function Ox.GetPlayer(src)
            local p = player(src)
            if not p then
                return nil
            end
            local groups = p.groups or {}
            return {
                source = p.src,
                charId = p.charId,
                getGroup = function(groupName)
                    return groups[groupName]
                end,
                getGroupByType = function(groupType)
                    local names = {}
                    for groupName in pairs(groups) do
                        if H.oxGroups[groupName] and H.oxGroups[groupName].type == groupType then
                            names[#names + 1] = groupName
                        end
                    end
                    table.sort(names)
                    if names[1] then
                        return names[1], groups[names[1]]
                    end
                end,
                hasPermission = function(permission)
                    return p.permissions ~= nil and p.permissions[permission] == true
                end,
            }
        end
        function Ox.GetGroup(groupName)
            return H.oxGroups[groupName]
        end
        H.Ox = Ox
        env.require = function(module)
            if module == "@ox_core.lib.init" then
                return Ox
            end
            return require(module)
        end
    end
end

-- ox_inventory: per player { slots = { [slot] = { name, count, metadata } }, maxSlots }; identical metadata stacks.
-- Under ox_core the cash item "money" is the player's cash.
local function installInventory(H)
    local function inventory(src)
        local inv = H.inventories[src]
        if not inv then
            inv = { slots = {}, maxSlots = 20 }
            H.inventories[src] = inv
        end
        return inv
    end
    local function sameMetadata(a, b)
        return json.encode(a or {}) == json.encode(b or {})
    end
    local function addItem(src, name, count, metadata)
        if name == "money" and H.players[src] then
            H.players[src].cash = H.players[src].cash + count
            return true
        end
        local inv = inventory(src)
        for slot = 1, inv.maxSlots do
            local item = inv.slots[slot]
            if item and item.name == name and sameMetadata(item.metadata, metadata) then
                item.count = item.count + count
                return true, slot
            end
        end
        for slot = 1, inv.maxSlots do
            if not inv.slots[slot] then
                inv.slots[slot] = { name = name, count = count, metadata = deepCopy(metadata or {}) }
                return true, slot
            end
        end
        return false, "inventory_full"
    end
    H.giveItem = function(src, name, count, metadata)
        local ok, slot = addItem(src, name, count or 1, metadata)
        assert(ok, "fake ox_inventory: inventory full")
        return slot
    end
    H.items = function(src, name)
        local list = {}
        local inv = inventory(src)
        for slot = 1, inv.maxSlots do
            local item = inv.slots[slot]
            if item and (name == nil or item.name == name) then
                list[#list + 1] = { slot = slot, name = item.name, count = item.count, metadata = deepCopy(item.metadata) }
            end
        end
        return list
    end
    H.setInventorySize = function(src, maxSlots)
        inventory(src).maxSlots = maxSlots
    end
    H.removeSlot = function(src, slot)
        inventory(src).slots[slot] = nil
    end
    H.resourceExports.ox_inventory = {
        AddItem = function(_, src, name, count, metadata)
            return addItem(src, name, count, metadata)
        end,
        RemoveItem = function(_, src, name, count, _, slot)
            if name == "money" then
                local p = H.players[src]
                if not p or p.cash < count then
                    return false
                end
                p.cash = p.cash - count
                return true
            end
            if H.hooks.removeItem then
                H.hooks.removeItem(src, name, count, slot)
            end
            local inv = inventory(src)
            local item = slot and inv.slots[slot]
            if not item or item.name ~= name or item.count < count then
                return false, "not_enough_items"
            end
            item.count = item.count - count
            if item.count == 0 then
                inv.slots[slot] = nil
            end
            return true
        end,
        GetSlotsWithItem = function(_, src, name)
            local list = {}
            for _, item in ipairs(H.items(src, name)) do
                list[#list + 1] = item
            end
            return list
        end,
        -- Hooks other resources register (H.oxHooks: { event, fn, options })
        registerHook = function(_, event, fn, options)
            H.oxHooks[#H.oxHooks + 1] = { event = event, fn = fn, options = options }
            return #H.oxHooks
        end,
        GetItemCount = function(_, src, name)
            if name == "money" then
                return H.players[src] and H.players[src].cash or 0
            end
            local count = 0
            for _, item in ipairs(H.items(src, name)) do
                count = count + item.count
            end
            return count
        end,
    }
    -- ox_inventory's server-side usedItem event for an item with `consume = 0` (metadata nil when empty)
    H.useItem = function(src, slot)
        local item = inventory(src).slots[slot]
        assert(item, "fake ox_inventory: empty slot " .. tostring(slot))
        return H.emit("ox_inventory:usedItem", nil, src, item.name, slot, next(item.metadata) and deepCopy(item.metadata) or nil)
    end
end

---Creates an environment with the resource loaded.
---opts.framework: "qbx" (default), "qb", "esx" or "ox"
---opts.config(Config, H): edits Config after the shared files (config, peds, tattoos, ...), before any server file runs
---opts.before(H): runs before the server files (players, resources, exports of other resources)
---opts.resources: extra resource names started (e.g. Badger_Discord_API)
function Cfx.new(opts)
    opts = opts or {}
    local frameworkName = opts.framework or "qbx"
    local H = {
        clock = 0,
        osTime = 1700000000,
        players = {},
        peds = {},
        inventories = {},
        esxItems = {},
        handlers = {},
        netEvents = {},
        callbacks = {},
        commands = {},
        ownExports = {},
        resourceExports = {},
        usableItems = {},
        notifications = {},
        clientEvents = {},
        localEvents = {},
        prints = {},
        queries = {},
        errors = {},
        timers = {},
        tasks = {},
        hooks = {},
        convars = {},
        oxGroups = {},
        oxHooks = {},
        http = nil,
        resourceList = {},
    }

    local env = setmetatable({}, { __index = _G })
    env._G = env
    H.env = env

    function H.log(message)
        H.prints[#H.prints + 1] = message
        if os.getenv and os.getenv("CFX_VERBOSE") then
            io.write("[cfx] ", message, "\n")
        end
    end

    -- Resources

    function H.startResource(name, exportsTable)
        if not H.resourceList[name] then
            H.resourceList[#H.resourceList + 1] = name
            H.resourceList[name] = "started"
        end
        if exportsTable then
            H.resourceExports[name] = exportsTable
        end
    end
    for _, name in ipairs({ RESOURCE_NAME, "oxmysql", "ox_lib", "ox_inventory", FRAMEWORK_RESOURCES[frameworkName] }) do
        H.startResource(name)
    end
    for _, name in ipairs(opts.resources or {}) do
        H.startResource(name)
    end

    -- Scheduler: every handler, callback, thread and timer runs in a task (coroutine). A task yields a waiter
    -- ({ promise } / { gate } / { wait }); settle() resumes the tasks whose waiter is ready until none progresses.

    local function step(task, ...)
        local ok, waiter = coroutine.resume(task.co, ...)
        if not ok then
            task.done, task.err = true, debug.traceback(task.co, tostring(waiter))
            -- FiveM prints script errors of threads and handlers; specs check H.errors for the ones nobody awaited
            H.errors[#H.errors + 1] = task.err
            unexpectedErrors[#unexpectedErrors + 1] = task.err
            H.log("SCRIPT ERROR: " .. task.err)
        elseif coroutine.status(task.co) == "dead" then
            task.done, task.results = true, waiter
        else
            task.waiter = waiter
        end
    end

    local function isReady(waiter)
        if waiter == nil or waiter.wait then
            return true
        elseif waiter.promise then
            return waiter.promise.state ~= "pending"
        elseif waiter.gate then
            return waiter.gate.isOpen
        end
        return true
    end

    function H.spawn(fn, ...)
        local task = {
            co = coroutine.create(function(...)
                return table.pack(fn(...))
            end)
        }
        H.tasks[#H.tasks + 1] = task
        step(task, ...)
        return task
    end

    function H.settle()
        local progressed = true
        local rounds = 0
        while progressed do
            progressed = false
            rounds = rounds + 1
            assert(rounds < 100000, "scheduler: tasks never settle")
            local tasks = H.tasks
            H.tasks = {}
            for _, task in ipairs(tasks) do
                if not task.done and isReady(task.waiter) then
                    step(task)
                    progressed = true
                end
                if not task.done then
                    H.tasks[#H.tasks + 1] = task
                end
            end
        end
    end

    ---Settles and returns the task's results; raises its error, or when it is still blocked
    function H.result(task)
        H.settle()
        if not task.done then
            error("task is still blocked on " .. (task.waiter and task.waiter.gate and "a gate" or "a promise"), 2)
        end
        if task.err then
            error(task.err, 0)
        end
        return table.unpack(task.results, 1, task.results.n)
    end

    function H.run(fn, ...)
        return H.result(H.spawn(fn, ...))
    end

    ---A gate holds every task that calls gate:wait() until gate:open()
    function H.gate()
        local gate = { isOpen = false, waiting = 0 }
        function gate.wait()
            gate.waiting = gate.waiting + 1
            while not gate.isOpen do
                coroutine.yield({ gate = gate })
            end
        end
        function gate.open()
            gate.isOpen = true
            H.settle()
        end
        return gate
    end

    local function await(p)
        while p.state == "pending" do
            coroutine.yield({ promise = p })
        end
        if p.state == "rejected" then
            error(p.value, 2)
        end
        return p.value
    end

    local function wait(ms)
        H.clock = H.clock + (ms or 0)
        coroutine.yield({ wait = true })
    end

    local function setTimeout(ms, fn)
        H.timers[#H.timers + 1] = { at = H.clock + ms, fn = fn }
    end

    ---Moves the game timer and os.time forward and runs the timers that are due
    function H.advance(ms)
        H.clock = H.clock + ms
        H.osTime = H.osTime + ms // 1000
        local due, pending = {}, {}
        for _, timer in ipairs(H.timers) do
            if timer.at <= H.clock then
                due[#due + 1] = timer
            else
                pending[#pending + 1] = timer
            end
        end
        H.timers = pending
        table.sort(due, function(a, b) return a.at < b.at end)
        for _, timer in ipairs(due) do
            H.spawn(timer.fn)
        end
        H.settle()
    end

    -- Events

    local function addHandler(name, fn)
        local list = H.handlers[name] or {}
        list[#list + 1] = fn
        H.handlers[name] = list
    end

    local function dispatch(name, src, ...)
        local tasks = {}
        for _, fn in ipairs(H.handlers[name] or {}) do
            env.source = src
            tasks[#tasks + 1] = H.spawn(fn, ...)
        end
        return tasks
    end

    ---A client triggers a net event; runs its handlers to completion
    function H.emitNet(name, src, ...)
        assert(H.netEvents[name], "not a net event: " .. name)
        for _, task in ipairs(dispatch(name, src, ...)) do
            H.result(task)
        end
    end

    ---Starts a net event's handlers without settling (for interleaving); returns the tasks
    function H.emitNetAsync(name, src, ...)
        assert(H.netEvents[name], "not a net event: " .. name)
        return dispatch(name, src, ...)
    end

    ---A server-side event (TriggerEvent of another resource / FiveM); runs its handlers to completion
    function H.emit(name, src, ...)
        for _, task in ipairs(dispatch(name, src, ...)) do
            H.result(task)
        end
    end

    ---A client awaits a lib.callback; returns the callback's results
    function H.callback(name, src, ...)
        return H.result(H.callbackAsync(name, src, ...))
    end

    function H.callbackAsync(name, src, ...)
        local fn = assert(H.callbacks[name], "no callback " .. name)
        env.source = src
        return H.spawn(fn, src, ...)
    end

    ---Runs a lib.addCommand command for src (ox_lib checks `restricted` before; not emulated)
    function H.command(name, src, args)
        local command = assert(H.commands[name], "no command " .. name)
        H.result(H.spawn(command.fn, src, args or {}, ""))
    end

    function H.export(name, ...)
        local fn = assert(H.ownExports[name], "no export " .. name)
        return H.run(fn, ...)
    end

    -- Players

    ---spec: citizenid, cash (1000), bank, job / gang ({ name, grade, isboss }), jobs / gangs ({ [name] = grade }),
    ---job2 (ESX), groups / charId / permissions (ox_core), coords (vector3), model, bucket, name, discord (user id), aces
    ---({ [ace] = true }), onesync (false: no server-side ped), loaded (false: no character)
    function H.addPlayer(src, spec)
        spec = spec or {}
        local p = {
            src = src,
            citizenid = spec.citizenid or ("CID" .. src),
            charId = spec.charId or src,
            cash = spec.cash or 1000,
            bank = spec.bank or 0,
            job = spec.job,
            gang = spec.gang,
            jobs = spec.jobs,
            gangs = spec.gangs,
            job2 = spec.job2,
            groups = spec.groups,
            permissions = spec.permissions,
            name = spec.name or ("Player" .. src),
            discord = spec.discord,
            aces = spec.aces or {},
            bucket = spec.bucket or 0,
            loaded = spec.loaded ~= false,
            ped = spec.onesync == false and 0 or (1000 + src),
        }
        H.players[src] = p
        if p.ped ~= 0 then
            H.peds[p.ped] = { coords = spec.coords or vector3(0, 0, 0), model = spec.model or "mp_m_freemode_01" }
        end
        return p
    end

    function H.setCoords(src, coords)
        H.peds[H.players[src].ped].coords = coords
    end

    function H.setPedModel(src, model)
        H.peds[H.players[src].ped].model = model
    end

    function H.dropPlayer(src)
        H.emit("playerDropped", src, "disconnect")
        H.players[src] = nil
    end

    function H.cash(src)
        return H.players[src].cash
    end

    ---lib.notify calls sent to src (optionally only those with this type / title)
    function H.notified(src, notifyType)
        local list = {}
        for _, n in ipairs(H.notifications) do
            if n.src == src and (notifyType == nil or n.data.type == notifyType) then
                list[#list + 1] = n.data
            end
        end
        return list
    end

    ---Number of notifications sent to src for a locale entry (title + description, format arguments matched loosely)
    function H.notifiedKey(src, key)
        local title = env._L(key .. ".title")
        local description = env._L(key .. ".description")
        local pattern = "^" .. description:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"):gsub("%%[sd]", ".-") .. "$"
        local count = 0
        for _, n in ipairs(H.notifications) do
            if n.src == src and n.data.title == title and type(n.data.description) == "string" and n.data.description:find(pattern) then
                count = count + 1
            end
        end
        return count
    end

    function H.clientEventsFor(src, name)
        local list = {}
        for _, e in ipairs(H.clientEvents) do
            if e.target == src and e.name == name then
                list[#list + 1] = e.args
            end
        end
        return list
    end

    function H.clearRecords()
        H.notifications, H.clientEvents, H.localEvents = {}, {}, {}
    end

    -- Natives and globals

    env.print = function(...)
        local parts = table.pack(...)
        for i = 1, parts.n do
            parts[i] = tostring(parts[i])
        end
        H.log(table.concat(parts, "\t"))
    end
    env.json = json
    env.promise = promise
    env.vector3 = vector3
    env.vector4 = vector4
    env.vec3 = vector3
    env.joaat = joaat
    env.GetHashKey = joaat
    env.os = setmetatable({
        time = function(t)
            if t then
                return os.time(t)
            end
            return H.osTime
        end
    }, { __index = os })
    env.Citizen = { Await = await, Wait = wait, SetTimeout = setTimeout, CreateThread = function(fn) H.spawn(fn) end }
    env.Wait = wait
    env.SetTimeout = setTimeout
    env.CreateThread = env.Citizen.CreateThread
    -- Replicated state bags: a plain table here (H.globalState) that specs can read
    H.globalState = {}
    env.GlobalState = H.globalState
    env.IsDuplicityVersion = function() return true end
    env.GetGameTimer = function() return H.clock end
    env.GetConvar = function(name, default)
        local value = H.convars[name]
        if value == nil then
            return default
        end
        return value
    end
    env.GetCurrentResourceName = function() return RESOURCE_NAME end
    env.GetResourceState = function(name)
        return H.resourceList[name] or "missing"
    end
    env.GetResourcePath = function(name)
        return H.resourceList[name] and ("resources/" .. name) or nil
    end
    env.GetNumResources = function() return #H.resourceList end
    env.GetResourceByFindIndex = function(i) return H.resourceList[i + 1] end
    -- Files of this resource (H.resourceFiles[path] = text), e.g. thumbnails/manifest.json; set them in opts.before
    H.resourceFiles = {}
    env.LoadResourceFile = function(resource, path) return resource == RESOURCE_NAME and H.resourceFiles[path] or nil end
    env.SaveResourceFile = function(resource, path, data)
        assert(resource == RESOURCE_NAME, "SaveResourceFile of another resource")
        H.resourceFiles[path] = data
        return true
    end
    -- Resource KVP of the server (H.kvp, readable by specs)
    H.kvp = {}
    env.GetResourceKvpString = function(key) return H.kvp[key] end
    env.SetResourceKvp = function(key, value) H.kvp[key] = value end
    env.DeleteResourceKvp = function(key) H.kvp[key] = nil end
    -- Player state bags: H.playerStates[src] = { key = value }
    H.playerStates = {}
    env.Player = function(src)
        local key = tonumber(src)
        H.playerStates[key] = H.playerStates[key] or {}
        return { state = H.playerStates[key] }
    end
    env.AddEventHandler = addHandler
    env.RegisterNetEvent = function(name, fn)
        H.netEvents[name] = true
        if fn then
            addHandler(name, fn)
        end
    end
    env.RegisterServerEvent = env.RegisterNetEvent
    env.TriggerClientEvent = function(name, target, ...)
        if name == "illenium-appearance:client:notify" then -- Notify (server/util.lua)
            H.notifications[#H.notifications + 1] = { src = target, data = deepCopy((...)) }
            return
        end
        H.clientEvents[#H.clientEvents + 1] = { name = name, target = target, args = deepCopy(table.pack(...)) }
    end
    env.TriggerLatentClientEvent = function(name, target, _, ...)
        H.clientEvents[#H.clientEvents + 1] = { name = name, target = target, args = deepCopy(table.pack(...)) }
    end
    env.TriggerEvent = function(name, ...)
        H.localEvents[#H.localEvents + 1] = { name = name, args = deepCopy(table.pack(...)) }
        dispatch(name, "", ...)
    end
    env.exports = setmetatable({}, {
        __call = function(_, name, fn)
            H.ownExports[name] = fn
        end,
        __index = function(_, resource)
            local resourceExports = H.resourceExports[resource]
            if not resourceExports then
                error(("exports.%s: resource not started in the test environment"):format(tostring(resource)), 2)
            end
            return resourceExports
        end
    })
    env.PerformHttpRequest = function(url, cb, method, data, headers)
        assert(H.http, "PerformHttpRequest without H.http")
        local status, body, responseHeaders = H.http(url, method, data, headers)
        cb(status, body, responseHeaders or {})
    end

    local function playerOf(src)
        return H.players[tonumber(src)]
    end
    env.DoesPlayerExist = function(src) return playerOf(src) ~= nil end
    env.GetPlayerName = function(src) local p = playerOf(src) return p and p.name end
    env.GetPlayerPed = function(src) local p = playerOf(src) return p and p.ped or 0 end
    env.GetEntityCoords = function(ped) return H.peds[ped] and H.peds[ped].coords or vector3(0, 0, 0) end
    env.GetEntityModel = function(ped) return H.peds[ped] and joaat(H.peds[ped].model) or 0 end
    env.GetEntityHeading = function(ped) return H.peds[ped] and H.peds[ped].heading or 0.0 end
    env.GetPlayerRoutingBucket = function(src) local p = playerOf(src) return p and p.bucket or 0 end
    env.SetPlayerRoutingBucket = function(src, bucket) playerOf(src).bucket = bucket end
    env.IsPlayerAceAllowed = function(src, ace) local p = playerOf(src) return p ~= nil and p.aces[ace] == true end
    env.GetPlayerIdentifierByType = function(src, kind)
        local p = playerOf(src)
        if kind == "discord" and p and p.discord then
            return "discord:" .. p.discord
        end
    end

    -- ox_lib
    env.lib = {
        callback = {
            register = function(name, fn)
                H.callbacks[name] = fn
            end
        },
        notify = function(src, data)
            H.notifications[#H.notifications + 1] = { src = src, data = deepCopy(data) }
        end,
        addCommand = function(names, params, fn)
            if type(names) ~= "table" then
                names = { names }
            end
            for _, name in ipairs(names) do
                H.commands[name] = { params = params, fn = fn }
            end
        end,
        versionCheck = function() end,
    }

    local MySQL, dbTable = newDatabase(H)
    env.MySQL = MySQL
    H.dbTable = dbTable

    installFramework(H, frameworkName)
    installInventory(H)

    -- Stored appearances (playerskins on qbx / qb / ox, users.skin on ESX), written and read like the framework layer does

    function H.setAppearance(citizenID, appearance)
        if frameworkName == "esx" then
            local rows = dbTable("users")
            rows[#rows + 1] = { identifier = citizenID, skin = json.encode(appearance) }
            return
        end
        assert(MySQL.transaction.await({
            { query = "UPDATE playerskins SET active = 0 WHERE citizenid = ?", values = { citizenID } },
            { query = "DELETE FROM playerskins WHERE citizenid = ? AND model = ?", values = { citizenID, appearance.model } },
            { query = "INSERT INTO playerskins (citizenid, model, skin, active) VALUES (?, ?, ?, 1)", values = { citizenID, appearance.model, json.encode(appearance) } },
        }))
    end

    ---The stored appearance (active one, or the one of `model`) as the framework layer reads it
    function H.getAppearance(citizenID, model)
        return H.run(function()
            return env.Framework.GetAppearance(citizenID, model)
        end)
    end

    -- Load the resource

    env.Config = nil
    for _, path in ipairs(SHARED_FILES) do
        if DATA_FILES[path] then
            loadData(env, path)
        else
            loadInto(env, path)
        end
    end
    if opts.config then
        opts.config(env.Config, H)
    end
    if opts.before then
        opts.before(H)
    end
    for _, path in ipairs(SERVER_FILES) do
        loadInto(env, path)
    end
    H.settle()
    return H
end

-- Appearance fixtures

local FACE_FEATURES = {
    "noseWidth", "nosePeakHigh", "nosePeakSize", "noseBoneHigh", "nosePeakLowering", "noseBoneTwist", "eyeBrownHigh",
    "eyeBrownForward", "cheeksBoneHigh", "cheeksBoneWidth", "cheeksWidth", "eyesOpening", "lipsThickness", "jawBoneWidth",
    "jawBoneBackSize", "chinBoneLowering", "chinBoneLenght", "chinBoneSize", "chinHole", "neckThickness"
}
local HEAD_OVERLAYS = {
    "blemishes", "beard", "eyebrows", "ageing", "makeUp", "blush", "complexion", "sunDamage", "lipstick",
    "moleAndFreckles", "chestHair", "bodyBlemishes", "addBodyBlemishes"
}

---A complete appearance as the client sends it: every component (drawable 0 unless given), every prop off,
---a neutral face. overrides: { components = { [id] = drawable | { drawable, texture } }, props = { [id] = ... } } plus
---any top-level section to replace (model, hair, headBlend, tattoos, ...)
function Cfx.appearance(overrides)
    overrides = overrides or {}
    local components, props = {}, {}
    local componentOverrides, propOverrides = overrides.components or {}, overrides.props or {}
    for id = 0, 11 do
        local value = componentOverrides[id]
        local drawable, texture = 0, 0
        if type(value) == "table" then
            drawable, texture = value[1], value[2] or 0
        elseif value then
            drawable = value
        end
        components[#components + 1] = { component_id = id, drawable = drawable, texture = texture }
    end
    for _, id in ipairs({ 0, 1, 2, 6, 7 }) do
        local value = propOverrides[id]
        local drawable, texture = -1, 0
        if type(value) == "table" then
            drawable, texture = value[1], value[2] or 0
        elseif value then
            drawable = value
        end
        props[#props + 1] = { prop_id = id, drawable = drawable, texture = texture }
    end
    local faceFeatures = {}
    for _, name in ipairs(FACE_FEATURES) do
        faceFeatures[name] = 0
    end
    local headOverlays = {}
    for _, name in ipairs(HEAD_OVERLAYS) do
        headOverlays[name] = { style = 0, opacity = 0, color = 0, secondColor = 0 }
    end
    local appearance = {
        model = "mp_m_freemode_01",
        components = components,
        props = props,
        headBlend = { shapeFirst = 0, shapeSecond = 0, shapeThird = 0, skinFirst = 0, skinSecond = 0, skinThird = 0, shapeMix = 0.5, skinMix = 0.5, thirdMix = 0 },
        faceFeatures = faceFeatures,
        headOverlays = headOverlays,
        hair = { style = 1, texture = 0, color = 0, highlight = 0 },
        eyeColor = 0,
        tattoos = {},
    }
    for key, value in pairs(overrides) do
        if key ~= "components" and key ~= "props" then
            appearance[key] = deepCopy(value)
        end
    end
    return appearance
end

---Slot of an appearance (kind "component" / "prop")
function Cfx.slot(appearance, kind, id)
    local list = appearance[kind == "prop" and "props" or "components"] or {}
    local idKey = kind == "prop" and "prop_id" or "component_id"
    for _, slot in ipairs(list) do
        if slot[idKey] == id then
            return slot
        end
    end
end

---Copy of `appearance` with one slot replaced
function Cfx.with(appearance, kind, id, drawable, texture)
    local copy = deepCopy(appearance)
    local slot = Cfx.slot(copy, kind, id)
    slot.drawable, slot.texture = drawable, texture or 0
    slot.collection, slot.localIndex, slot.collectionDrawable = nil, nil, nil
    return copy
end

---A Config.Tattoos entry by name, with its zone key
function Cfx.tattoo(H, name)
    for zone, list in pairs(H.env.Config.Tattoos) do
        for _, tattoo in ipairs(list) do
            if tattoo.name == name then
                return deepCopy(tattoo), zone
            end
        end
    end
    error("no tattoo " .. name)
end

---Tattoos section of an appearance from Config.Tattoos names ({ "TAT_AR_000", ... }); opacity 0.5 unless given
function Cfx.tattoos(H, names)
    local section = {}
    for _, name in ipairs(names) do
        local tattoo, zone = Cfx.tattoo(H, name)
        tattoo.opacity = 0.5
        section[zone] = section[zone] or {}
        table.insert(section[zone], tattoo)
    end
    return section
end

return Cfx
