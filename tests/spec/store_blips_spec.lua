-- luacheck: ignore
-- Store blips (client/blips.lua): what a resource with a map of its own gets, and when the blips here come back
local Cfx = require("support.cfx")

local function load(nearestOnly)
    local state = { blips = {}, changed = {}, handlers = {}, exported = {}, job = "unemployed" }
    local last = 0
    local none = function() end
    local env = setmetatable({
        client = { job = { name = "unemployed" }, gang = { name = "none" } },
        Config = {
            ShowNearestShopOnly = nearestOnly,
            Blips = { clothing = { Show = true, Name = "Clothing Store" }, barber = { Show = false, Name = "Barber" } },
            Stores = {
                { type = "clothing", coords = { x = 1, y = 2, z = 3 } },
                { type = "barber", coords = { x = 4, y = 5, z = 6 } },
                { type = "clothing", coords = { x = 7, y = 8, z = 9 }, job = "police" },
            },
        },
        vector3 = function() error("a vector does not reach a JavaScript resource") end,
        AddBlipForCoord = function() last = last + 1 state.blips[last] = true return last end,
        RemoveBlip = function(blip) state.blips[blip] = nil end,
        SetBlipSprite = none, SetBlipColour = none, SetBlipScale = none, SetBlipAsShortRange = none,
        AddTextEntry = none, BeginTextCommandSetBlipName = none, EndTextCommandSetBlipName = none, CreateThread = none,
        GetInvokingResource = function() return "city_map" end,
        TriggerEvent = function(_, stores) state.changed[#state.changed + 1] = stores end,
        AddEventHandler = function(name, fn) state.handlers[name] = fn end,
        exports = function(name, fn) state.exported[name] = fn end,
    }, { __index = _G })
    Cfx.loadGameFile("client/blips.lua", env)
    state.env = env
    state.count = function()
        local count = 0
        for _ in pairs(state.blips) do count = count + 1 end
        return count
    end
    return state
end

describe("store blips", function()
    it("hands the visible stores over and takes them back when the resource stops", function()
        local state = load(false)
        state.env.ResetBlips()
        assert.are.equal(1, state.count())

        local stores = state.exported.claimStoreBlips()
        assert.are.same({ { type = "clothing", name = "Clothing Store", coords = { x = 1, y = 2, z = 3 } } }, stores)
        assert.are.equal(0, state.count())

        state.env.client.job.name = "police"
        state.env.ResetBlips()
        assert.are.equal(0, state.count())
        assert.are.equal(2, #state.changed[1])

        state.handlers.onClientResourceStop("another")
        assert.are.equal(0, state.count())
        state.handlers.onClientResourceStop("city_map")
        assert.are.equal(2, state.count())
    end)

    it("has nothing to hand over before the player is known", function()
        assert.are.same({}, load(false).exported.claimStoreBlips())
    end)

    it("keeps its own blips when only the nearest shop is shown", function()
        assert.is_nil(load(true).exported.claimStoreBlips())
    end)
end)
