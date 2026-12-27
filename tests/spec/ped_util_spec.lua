-- luacheck: ignore
-- game/util.lua on stub natives: the barber's "No fade" and the 0.01 steps of the face sliders
local Cfx = require("support.cfx")

local MALE = 0x705E61F2

-- Loads game/constants.lua and game/util.lua; natives without an override record their calls and return nothing
local function load(overrides)
    local calls, exported = {}, {}
    local env
    env = setmetatable({
        Config = { AutomaticFade = false },
        client = {},
        exports = function(name, fn) exported[name] = fn end,
        cache = { ped = 1 },
        vec2 = Cfx.vector3,
        vec3 = Cfx.vector3,
        table = setmetatable({ create = function() return {} end }, { __index = table }),
    }, {
        __index = function(_, key)
            if overrides[key] then return overrides[key] end
            if _G[key] ~= nil then return _G[key] end
            return function(...)
                calls[#calls + 1] = { key, ... }
            end
        end,
    })
    Cfx.loadGameFile("game/constants.lua", env)
    Cfx.loadGameFile("game/util.lua", env)
    env.exported = exported
    return env, function(name)
        local found = {}
        for _, call in ipairs(calls) do
            if call[1] == name then found[#found + 1] = call end
        end
        return found
    end
end

local FADE = { name = "fade", zone = "ZONE_HAIR", collection = "multiplayer_overlays", hashMale = "NG_M_Hair_001", hashFemale = "NG_F_Hair_001", opacity = 0.1 }

describe("ped util", function()
    local overrides = {
        GetEntityModel = function() return MALE end,
        PlayerPedId = function() return 1 end,
        joaat = function(name) return name end,
    }

    it("'No fade' (an empty hair zone) clears the fade decoration and adds none back", function()
        local env, called = load(overrides)
        env.client.setPedTattoos(1, { ZONE_HAIR = { FADE } })
        assert.are.equal(1, #called("AddPedDecorationFromHashes"))
        env.client.setPedTattoos(1, { ZONE_HAIR = {} })
        assert.are.equal(2, #called("ClearPedDecorations"))
        assert.are.equal(1, #called("AddPedDecorationFromHashes"))
        assert.are.same({}, env.client.getPedTattoos().ZONE_HAIR)
    end)

    it("reads mixes and face features to 0.01", function()
        local env = load(setmetatable({
            GetPedFaceFeature = function() return 0.34999999 end,
            Citizen = { InvokeNative = function() return 0, 1, 0, 0, 1, 0, 0.34999999, 0.71000001, 1.0000001 end, PointerValueIntInitialized = function() end, PointerValueFloatInitialized = function() end },
        }, { __index = overrides }))
        local blend = env.exported.getPedHeadBlend(1)
        assert.are.same({ 0.35, 0.71, 1 }, { blend.shapeMix, blend.skinMix, blend.thirdMix })
        assert.are.equal(0.35, env.exported.getPedFaceFeatures(1).noseWidth)
    end)
end)
