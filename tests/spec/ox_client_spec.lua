-- luacheck: ignore
-- ox_core client layer (client/framework/ox/main.lua): which editor a loaded character gets
local Cfx = require("support.cfx")

-- Loads the client layer with stubs; `saved` is what the server's getAppearance callback answers
local function load(saved)
    local handlers, calls = {}, {}
    local player = {
        charId = 1,
        get = function() end,
        on = function() end,
        getGroupByType = function() end,
    }
    local env = {
        type = type,
        tostring = tostring,
        client = {},
        cache = { ped = 1 },
        Framework = {
            Ox = function() return true end,
            GetGender = function() return "Male" end,
        },
        require = function() return { GetPlayer = function() return player end, GetGroup = function() end } end,
        AddEventHandler = function(name, fn) handlers[name] = fn end,
        RegisterNetEvent = function(name, fn) handlers[name] = fn end,
        lib = {
            callback = function(name, _, cb)
                calls[#calls + 1] = name
                cb(saved)
            end,
        },
        InitializeCharacter = function(gender) calls[#calls + 1] = "InitializeCharacter:" .. gender end,
        InitAppearance = function() calls[#calls + 1] = "InitAppearance" end,
        ResetBlips = function() end,
    }
    Cfx.loadGameFile("client/framework/ox/main.lua", env)
    return function(isNew)
        handlers["ox:playerLoaded"](player, isNew)
        return calls
    end
end

describe("ox_core character load", function()
    it("opens the creation editor for a new character without asking the server", function()
        assert.are.same({ "InitializeCharacter:Male" }, load(nil)(true))
    end)

    it("loads the saved appearance of an existing character", function()
        assert.are.same(
            { "illenium-appearance:server:getAppearance", "InitAppearance" },
            load({ model = "mp_m_freemode_01" })(false)
        )
    end)

    it("opens the creation editor for an existing character without a saved appearance", function()
        assert.are.same({ "illenium-appearance:server:getAppearance", "InitializeCharacter:Male" }, load(nil)(false))
    end)

    it("treats a saved appearance without a model as missing", function()
        assert.are.same({ "illenium-appearance:server:getAppearance", "InitializeCharacter:Male" }, load({})(false))
    end)
end)
