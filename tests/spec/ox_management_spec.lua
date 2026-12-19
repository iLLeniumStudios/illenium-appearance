-- luacheck: ignore
-- Boss-managed outfits on ox_core (client/management/*.lua): the outfit management item in the boss menu of
-- Config.OxManagementResource (qbx_management-style exports), and the back button to that menu
local Cfx = require("support.cfx")

local MANAGEMENT_FILES = {
    "client/management/management.lua",
    "client/management/common.lua",
    "client/management/qb.lua",
    "client/management/qbx.lua",
    "client/management/esx.lua",
    "client/management/ox.lua",
}

-- Loads the management files on ox_core; `states` maps resource names to GetResourceState values (default "missing")
local function load(opts)
    opts = opts or {}
    local states = opts.states or { ["illenium-jobs"] = "started" }
    local handlers, items, opened, nextId = {}, { job = {}, gang = {} }, {}, 0
    local function add(kind)
        return function(_, item)
            nextId = nextId + 1
            items[kind][nextId] = item
            return nextId
        end
    end
    local management = {
        AddBossMenuItem = add("job"),
        AddGangMenuItem = add("gang"),
        RemoveBossMenuItem = function(_, id) items.job[id] = nil end,
        RemoveGangMenuItem = function(_, id) items.gang[id] = nil end,
        OpenBossMenu = function(_, groupType) opened[#opened + 1] = groupType end,
    }
    local env = setmetatable({
        Config = { BossManagedOutfits = opts.bossManaged ~= false, OxManagementResource = opts.resource or "illenium-jobs" },
        Framework = {
            Ox = function() return true end,
            QBLike = function() return false end,
            ESX = function() return false end,
        },
        client = { citizenid = opts.citizenid },
        exports = setmetatable({}, { __index = function(_, name) return name == (opts.resource or "illenium-jobs") and management or nil end }),
        GetResourceState = function(name) return states[name] or "missing" end,
        AddEventHandler = function(name, fn) handlers[name] = fn end,
        _L = function(key) return key end,
    }, { __index = _G })
    for _, file in ipairs(MANAGEMENT_FILES) do
        Cfx.loadGameFile(file, env)
    end
    return {
        env = env,
        items = items,
        opened = opened,
        states = states,
        count = function(kind)
            local n = 0
            for _ in pairs(items[kind]) do n = n + 1 end
            return n
        end,
        fire = function(name, ...) return handlers[name] and handlers[name](...) end,
    }
end

describe("ox_core management backend", function()
    it("adds the job and gang outfit items to the management resource's boss menus", function()
        local M = load()
        M.env.Management.AddItems()
        local job, gang = M.items.job[M.env.Management.ItemIDs.Boss], M.items.gang[M.env.Management.ItemIDs.Gang]
        assert.are.same({
            title = "outfitManagement.title",
            description = "outfitManagement.jobText",
            icon = "fa-solid fa-shirt",
            event = "illenium-appearance:client:OutfitManagementMenu",
            args = { type = "Job" },
        }, job)
        assert.are.equal("Gang", gang.args.type)
        assert.are.equal("outfitManagement.gangText", gang.description)
    end)

    it("replaces its items on a second character load and removes them on stop", function()
        local M = load()
        M.env.Management.AddItems()
        M.env.Management.AddItems()
        assert.are.equal(1, M.count("job"))
        assert.are.equal(1, M.count("gang"))
        M.env.Management.RemoveItems()
        assert.are.equal(0, M.count("job"))
        assert.are.equal(0, M.count("gang"))
    end)

    it("the back button reopens the boss menu of the same group type", function()
        local M = load()
        local menu = { options = {} }
        M.env.Management.AddBackMenuItem(menu, { type = "Gang" })
        assert.are.equal("menu.returnTitle", menu.options[1].title)
        menu.options[1].onSelect()
        assert.are.same({ "gang" }, M.opened)
    end)

    it("adds the items again when the management resource restarts while a character is loaded", function()
        local M = load({ citizenid = "1" })
        M.env.Management.AddItems()
        -- the restarted resource lost its items
        M.items.job, M.items.gang = {}, {}
        M.fire("onClientResourceStart", "illenium-jobs")
        assert.are.equal(1, M.count("job"))
        assert.are.equal(1, M.count("gang"))
    end)

    it("does nothing until the management resource is started", function()
        local M = load({ states = { ["illenium-jobs"] = "stopped" } })
        M.env.Management.AddItems()
        local menu = { options = {} }
        M.env.Management.AddBackMenuItem(menu, { type = "Job" })
        assert.are.equal(0, M.count("job"))
        assert.are.same({}, menu.options)
    end)

    it("keeps the no-op defaults when the configured resource is missing", function()
        local M = load({ states = {} })
        assert.is_nil(M.env.Management.ResourceName)
        M.env.Management.AddItems()
        assert.are.equal(0, M.count("job"))
    end)

    it("uses the resource named by Config.OxManagementResource", function()
        local M = load({ resource = "my_bossmenu", states = { my_bossmenu = "started" } })
        M.env.Management.AddItems()
        assert.are.equal("my_bossmenu", M.env.Management.ResourceName)
        assert.are.equal(1, M.count("job"))
    end)
end)
