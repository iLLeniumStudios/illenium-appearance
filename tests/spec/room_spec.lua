-- luacheck: ignore
-- Room for the editor's camera and figures (game/room.lua), in a world of flat walls
local Cfx = require("support.cfx")

-- walls: { axis, at } with axis "x" or "y"; the ped stands at the origin
local function open(heading, walls)
    local rays = {}
    local env
    env = setmetatable({
        client = {}, cache = { ped = 1 },
        GetEntityCoords = function() return Cfx.vector3(0, 0, 0) end,
        GetEntityHeading = function() return heading end,
        SetEntityHeading = function(_, value) heading = value end,
        StartExpensiveSynchronousShapeTestLosProbe = function(_, _, _, x, y)
            local nearest
            for _, wall in ipairs(walls) do
                local reach = wall[1] == "x" and x or y
                local share = reach ~= 0 and wall[2] / reach or -1
                if share > 0 and share < 1 and (not nearest or share < nearest) then nearest = share end
            end
            rays[#rays + 1] = nearest and { true, Cfx.vector3(x * nearest, y * nearest, 0) } or { false, Cfx.vector3(0, 0, 0) }
            return #rays
        end,
        GetShapeTestResult = function(ray) return 2, rays[ray][1], rays[ray][2] end,
    }, { __index = _G })
    assert(loadfile("game/room.lua", "t", env))()
    return env.client, function() return heading end
end

describe("room for the editor", function()
    it("leaves the ped as it stands in the open", function()
        local client, heading = open(30.0, {})
        client.faceRoom()
        assert.are.equal(30.0, heading())
    end)

    it("turns away from the wardrobe it faces, with room on both sides", function()
        local client, heading = open(0.0, { { "y", 0.5 } })
        client.faceRoom()
        assert.are.equal(180.0, heading())
    end)

    it("looks along a narrow corridor, where the camera fits", function()
        local client, heading = open(90.0, { { "x", 0.6 }, { "x", -0.6 } })
        client.faceRoom()
        assert.is_true(heading() == 0.0 or heading() == 180.0)
    end)

    it("knows where a figure would stand in the wall", function()
        local client = open(0.0, { { "x", 1.0 } })
        assert.is_false(client.hasRoom(-90, 1.174))
        assert.is_true(client.hasRoom(-90, 0.587))
        assert.is_true(client.hasRoom(90, 1.174))
    end)
end)
