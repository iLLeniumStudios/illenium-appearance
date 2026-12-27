-- Room for the editor: its camera stands in front of the ped, so a ped that faces a wardrobe or a wall is turned towards
-- the room first. Otherwise the camera and the outfit figures (game/figures.lua) stand inside the furniture.
local client = client

-- In front: the "default" camera (constants.CAMERAS) and a little air behind it
local CAMERA_DEPTH = 2.4
-- To each side: the nearest figure and its shoulder
local SIDE = 0.9
-- Knees, chest and the camera's height, relative to the ped's origin
local HEIGHTS = { -0.5, 0.2 }
-- Turns to try, the smallest first
local TURNS = { 0, 45, -45, 90, -90, 135, -135, 180 }
-- What stands in the way: the map, vehicles and objects
local BLOCKING = 1 + 2 + 16
local IGNORE_GLASS_AND_SEE_THROUGH = 7

-- Metres free from the ped's middle to `distance` away in that direction (degrees, GTA heading)
local function freeRoom(coords, heading, distance)
    local radians = math.rad(heading)
    local dx, dy = -math.sin(radians), math.cos(radians)
    local free = distance
    for i = 1, #HEIGHTS do
        local z = coords.z + HEIGHTS[i]
        local ray = StartExpensiveSynchronousShapeTestLosProbe(coords.x, coords.y, z,
            coords.x + dx * distance, coords.y + dy * distance, z, BLOCKING, cache.ped, IGNORE_GLASS_AND_SEE_THROUGH)
        local _, hit, point = GetShapeTestResult(ray)
        if hit == true or hit == 1 then
            local x, y = point.x - coords.x, point.y - coords.y
            free = math.min(free, math.sqrt(x * x + y * y))
        end
    end
    return free
end

-- Whether somebody can stand `distance` metres from the ped in that direction, shoulders included
function client.hasRoom(heading, distance)
    local needed = distance + SIDE - 0.6
    return freeRoom(GetEntityCoords(cache.ped), heading, needed) >= needed
end

-- Turns the ped as little as needed for the camera and a figure on each side to stand free; where nothing fits entirely,
-- to the side with the most room
function client.faceRoom()
    local ped = cache.ped
    local coords, heading = GetEntityCoords(ped), GetEntityHeading(ped)
    local bestTurn, bestScore = 0, -1
    for i = 1, #TURNS do
        local facing = heading + TURNS[i]
        local depth = freeRoom(coords, facing, CAMERA_DEPTH) / CAMERA_DEPTH
        -- The camera counts more than the figures: without it the ped itself cannot be seen
        local score = depth * 2
        if score + 2 > bestScore then
            score = score + (freeRoom(coords, facing + 90, SIDE) + freeRoom(coords, facing - 90, SIDE)) / SIDE
            if score > bestScore + 0.01 then
                bestTurn, bestScore = TURNS[i], score
            end
        end
        if bestScore >= 3.99 then break end
    end
    if bestTurn ~= 0 then
        SetEntityHeading(ped, (heading + bestTurn) % 360)
    end
end
