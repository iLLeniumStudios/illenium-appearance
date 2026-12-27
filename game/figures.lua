-- Outfits on live figures (NUI contract feature outfitFigures, Config.OutfitFigures): stand-ins left and right of the ped
-- that wear the neighbours of the outfit the player looks at. They exist on this client only and go with the editor.
local client = client

-- Distance between two figures: 316 of 1080 lines at the "default" camera, which the page's names are laid out for
local APART = 0.587
-- Feet below the ped's origin
local FEET = 0.95

local figures = {} -- [place] = { ped, key, look }
local request = 0 -- bumped by every request, so an older one stops putting figures up

local function remove(figure)
    if DoesEntityExist(figure.ped) then
        DeleteEntity(figure.ped)
    end
end

function client.clearFigures()
    request = request + 1
    for _, figure in pairs(figures) do
        remove(figure)
    end
    figures = {}
end

-- Screen-right of the camera the editor opened with: the player may have turned the ped since
local function standAt(place)
    local heading = math.rad(client.getHeading())
    local coords = GetEntityCoords(cache.ped)
    return coords.x - math.cos(heading) * APART * place, coords.y - math.sin(heading) * APART * place, coords.z
end

local function spawn()
    -- A clone has the face, hair and body already; local only (not networked)
    local ped = ClonePed(cache.ped, false, false, true)
    if not ped or ped == 0 then
        return
    end
    SetEntityAsMissionEntity(ped, true, true)
    SetEntityCollision(ped, false, false)
    FreezeEntityPosition(ped, true)
    SetEntityInvincible(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    TaskStandStill(ped, -1)
    return ped
end

local function dress(ped, look)
    -- What the outfit leaves alone is what the player came in with, not what is being tried on
    local before = client.getAppearance()
    client.setPedComponents(ped, before.components)
    client.setPedProps(ped, before.props)
    client.applyOutfit(ped, look, client.getConfig())
end

---wanted: { { place, key, look = { components, props, hair?, headOverlays? } } }. Figures already standing are kept and
---only moved or dressed again. Returns { { place, x, y } }: where their feet are on the screen.
function client.showFigures(wanted)
    request = request + 1
    local current = request
    table.sort(wanted, function(a, b)
        return math.abs(a.place) < math.abs(b.place)
    end)
    for i = #wanted, Config.OutfitFigures.count + 1, -1 do
        wanted[i] = nil
    end
    -- Nobody stands in a wall or a wardrobe: that outfit stays in the list only
    for i = #wanted, 1, -1 do
        local place = wanted[i].place
        if not client.hasRoom(client.getHeading() + (place > 0 and 90 or -90), math.abs(place) * APART) then
            table.remove(wanted, i)
        end
    end

    local standing = {}
    for _, figure in pairs(figures) do
        standing[#standing + 1] = figure
    end
    local kept, nextFigures = {}, {}
    -- The same outfit first (nothing to load), then any figure left over
    for _, entry in ipairs(wanted) do
        for _, figure in ipairs(standing) do
            if not kept[figure] and figure.key == entry.key and DoesEntityExist(figure.ped) then
                kept[figure], nextFigures[entry.place] = true, figure
                break
            end
        end
    end
    for _, entry in ipairs(wanted) do
        if not nextFigures[entry.place] then
            for _, figure in ipairs(standing) do
                if not kept[figure] and DoesEntityExist(figure.ped) then
                    kept[figure], nextFigures[entry.place] = true, figure
                    break
                end
            end
        end
    end
    for _, figure in ipairs(standing) do
        if not kept[figure] then
            remove(figure)
        end
    end
    figures = nextFigures

    local places = {}
    for _, entry in ipairs(wanted) do
        local figure = figures[entry.place]
        if not figure then
            local ped = spawn()
            if ped then
                figure = { ped = ped }
                figures[entry.place] = figure
            end
        end
        if figure then
            local x, y, z = standAt(entry.place)
            SetEntityCoordsNoOffset(figure.ped, x, y, z, false, false, false)
            SetEntityHeading(figure.ped, client.getHeading())
            if figure.look ~= entry.look then
                figure.key, figure.look = entry.key, entry.look
                dress(figure.ped, entry.look)
            end
            local visible, screenX, screenY = GetScreenCoordFromWorldCoord(x, y, z - FEET)
            if visible then
                places[#places + 1] = { place = entry.place, x = screenX, y = screenY }
            end
            -- One figure per frame: cloning and dressing several at once is a visible hitch
            Wait(0)
            if current ~= request then
                return places
            end
        end
    end
    return places
end

-- The figures stand in for the ped the editor opened with
AddEventHandler("illenium-appearance:client:customizationEnded", client.clearFigures)

AddEventHandler("onResourceStop", function(resource)
    if resource == GetCurrentResourceName() then
        client.clearFigures()
    end
end)
