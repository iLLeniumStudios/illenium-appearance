-- luacheck: ignore
-- Size of the interface (game/scale.lua): the theme's, or with illenium-framework the player's own, else the server's
local Cfx = require("support.cfx")

-- opts.theme: illume.scale, opts.server: the framework's ui settings, opts.player: what illenium-hub kept
local function load(opts)
    local state = { sent = {}, handlers = {} }
    local env = setmetatable({
        client = {},
        json = Cfx.json,
        Config = { Theme = { currentTheme = "illume", themes = { { id = "old" }, { id = "illume", illume = { scale = opts.theme } } } } },
        GlobalState = { ["illenium:config:ui"] = opts.server },
        GetExternalKvpString = function(resource, key)
            return resource == "illenium-hub" and key == "access" and opts.player and Cfx.json.encode(opts.player) or nil
        end,
        AddStateBagChangeHandler = function(key, bag, fn) state.setServer = function(value) fn(bag, key, value) end end,
        AddEventHandler = function(name, fn) state.handlers[name] = fn end,
        SendNuiMessage = function(message) state.sent[#state.sent + 1] = Cfx.json.decode(message) end,
    }, { __index = _G })
    Cfx.loadGameFile("game/scale.lua", env)
    state.scale = env.client.getInterfaceScale
    state.setPlayer = state.handlers["illenium:access"]
    return state
end

describe("size of the interface", function()
    it("is the theme's without illenium-framework, 1 when it is missing or out of range", function()
        assert.are.equal(1, load({}).scale())
        assert.are.equal(0.9, load({ theme = 0.9 }).scale())
        assert.are.equal(1, load({ theme = 3 }).scale())
        assert.are.equal(1, load({ theme = "0.8" }).scale())
    end)

    it("ignores what the player set on a framework server while on another one", function()
        local state = load({ theme = 0.9, player = { scale = 0.7 } })
        assert.are.equal(0.9, state.scale())
    end)

    it("is the player's own on a framework server, else the server's, else the theme's", function()
        assert.are.equal(0.7, load({ theme = 0.9, server = { scale = 0.8 }, player = { scale = 0.7 } }).scale())
        assert.are.equal(0.8, load({ theme = 0.9, server = { scale = 0.8 }, player = { contrast = true } }).scale())
        assert.are.equal(0.8, load({ theme = 0.9, server = { scale = 0.8 } }).scale())
        assert.are.equal(0.9, load({ theme = 0.9, server = { accent = "#ffffff" } }).scale())
    end)

    it("tells the page every change, and nothing when it stays the same", function()
        local state = load({})
        state.setServer({ scale = 0.8 })
        state.setPlayer({ scale = 1.2 })
        state.setServer({ scale = 0.9 })
        state.setPlayer({ contrast = true })
        state.setPlayer({ contrast = false })
        local told = {}
        for i, message in ipairs(state.sent) do
            assert.are.equal("appearance_scale", message.type)
            told[i] = message.payload.scale
        end
        assert.are.same({ 0.8, 1.2, 0.9 }, told)
    end)
end)
