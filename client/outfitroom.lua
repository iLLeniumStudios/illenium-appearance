-- Outfit and locker rooms in the editor (NUI contract feature outfitRooms, Config.OutfitsInEditor): the player's outfits
-- or the work outfits of a job / gang on live figures instead of the ox_lib menu. Choosing one closes the editor and puts
-- it on through the same events the menu uses, so the server checks it exactly as before.
local client = client

local FEATURE = "outfitsInEditor"
local OWN = "own"

-- The work outfits this locker room was opened with ({ config = the session's config, outfits }); nil in other editors
local locker

local function lowestGrade(grades)
    local lowest
    for _, grade in pairs(grades or {}) do
        grade = tonumber(grade)
        if grade and (not lowest or grade < lowest) then
            lowest = grade
        end
    end
    return lowest
end

-- The player's own job or gang when the outfits are of that group, with its grade names
local function getOwnGroup(outfits)
    local first = outfits[1]
    if not first then
        return
    end
    local name = first.groupName or first.jobName
    local isJob = first.groupType ~= "gang" and first.type ~= "Gang"
    local group = isJob and client.job or client.gang
    if not name or not group or group.name ~= name then
        return
    end
    local labels = {}
    for _, rank in ipairs(Framework.GetRankInputValues(isJob and "job" or "gang") or {}) do
        labels[tonumber(rank.value)] = rank.label
    end
    return group, isJob, labels
end

-- Names of the group's outfits above the player's grade: something to work towards, never their clothes
local function getLockedOutfits(group, isJob)
    if Config.BossManagedOutfits then
        return lib.callback.await("illenium-appearance:server:getLockedOutfits", false, isJob and "Job" or "Gang", Framework.GetGender()) or {}
    end
    local locked = {}
    local level = tonumber(isJob and Framework.GetJobGrade() or Framework.GetGangGrade()) or 0
    local outfits = Config.Outfits[group.name] and Config.Outfits[group.name][Framework.GetGender()] or {}
    for i = 1, #outfits do
        local grade = lowestGrade(outfits[i].grades)
        if grade and grade > level then
            locked[#locked + 1] = { name = outfits[i].name, grade = grade }
        end
    end
    return locked
end

-- The saved clothes of the character, also under a uniform
local function addOwnClothes(list)
    local own = lib.callback.await("illenium-appearance:server:getAppearance", false)
    local fits = type(own) == "table" and own.model == client.getPedModel(cache.ped)
    client.offerOutfit(OWN, fits and { components = own.components, props = own.props } or { model = false }, FEATURE)
    list[1] = { id = OWN, name = "", source = OWN }
end

local function getLockerList()
    local list = {}
    addOwnClothes(list)
    local work = locker.outfits
    local group, isJob, labels = getOwnGroup(work)
    local groupLabel = group and (group.label or group.name) or nil
    local ranked = {}
    for i = 1, #work do
        local outfit = work[i]
        local components, props = outfit.components, outfit.props
        if outfit.outfitData then
            components, props = client.fromJobOutfitData(outfit.outfitData)
        end
        local id = ("work:%d"):format(i)
        client.offerOutfit(id, { model = outfit.model, components = components or {}, props = props or {}, work = outfit }, FEATURE)
        local grade = outfit.grade or lowestGrade(outfit.grades)
        ranked[i] = {
            id = id,
            name = tostring(outfit.name),
            source = (outfit.groupType == "gang" or outfit.type == "Gang") and "gang" or "job",
            group = groupLabel or outfit.groupName or outfit.jobName or outfit.group,
            grade = grade,
            gradeLabel = labels and grade and labels[grade] or nil,
        }
    end
    if group then
        for _, outfit in ipairs(getLockedOutfits(group, isJob)) do
            ranked[#ranked + 1] = {
                id = ("locked:%d"):format(#ranked + 1),
                name = tostring(outfit.name),
                source = isJob and "job" or "gang",
                group = groupLabel,
                grade = outfit.grade,
                gradeLabel = labels[outfit.grade],
                locked = true,
            }
        end
    end
    table.sort(ranked, function(a, b)
        if (a.grade or 0) ~= (b.grade or 0) then
            return (a.grade or 0) < (b.grade or 0)
        end
        return a.name < b.name
    end)
    for i = 1, #ranked do
        list[#list + 1] = ranked[i]
    end
    return { outfits = list, saved = 0, max = 0 }
end

---The list of an open locker room (client/editor.lua, appearance_get_outfits), nil in every other editor
function client.getLockerList()
    if locker and locker.config == client.getConfig() then
        return getLockerList()
    end
end

---Opens the outfits (menu "outfits") or the work outfits (menu "locker") in the editor. False: not with this UI or not in
---this state, the ox_lib menu does it.
function client.openOutfitRoom(menu, workOutfits)
    if not client.isUIFeatureActive("outfitRooms") or client.isPlayerCustomizing() or client.isAppearanceLocked()
        or Framework.CheckPlayerMeta() or cache.vehicle or IsPedFalling(cache.ped) then
        return false
    end
    local config = GetDefaultConfig()
    config.components = true
    config.props = true
    config.clothingItemsMode = "wardrobe"
    config.menu = menu
    locker = menu == "locker" and { config = config, outfits = workOutfits or {} } or nil
    client.startPlayerCustomization(function()
        locker = nil
    end, config)
    return true
end

-- { id } -> boolean: closes the editor, which puts the look from before it back, and wears the outfit
RegisterNUICallback("appearance_wear_outfit", function(data, cb)
    local config = client.getConfig()
    local entry = type(data) == "table" and config and (config.menu == "outfits" or config.menu == "locker") and client.getOfferedOutfit(data.id)
    if not entry then
        cb(false)
        return
    end
    cb(true)
    local outfit = entry.outfit
    client.exitPlayerCustomization(nil, client.EditorOutcome.closed)
    if data.id == OWN then
        TriggerEvent("illenium-appearance:client:reloadSkin", true)
    elseif outfit.work then
        TriggerEvent(outfit.work.outfitData and "illenium-appearance:client:loadJobOutfit" or "illenium-appearance:client:changeOutfit", outfit.work)
    else
        TriggerEvent("illenium-appearance:client:changeOutfit", {
            name = outfit.name,
            model = outfit.model,
            components = outfit.components,
            props = outfit.props,
            hair = outfit.hair,
            headOverlays = outfit.headOverlays,
            disableSave = false
        })
    end
end)

-- { figures = { { place, id? | look? } } } -> { figures = { { place, x, y } } } (feature outfitFigures, game/figures.lua)
RegisterNUICallback("appearance_show_figures", function(data, cb)
    local wanted = {}
    if client.isUIFeatureActive("outfitFigures") and client.isPlayerCustomizing() and type(data) == "table" and type(data.figures) == "table" then
        local model = client.getPedModel(cache.ped)
        for _, figure in ipairs(data.figures) do
            local place = tonumber(figure.place)
            local entry = client.getOfferedOutfit(figure.id)
            local look = entry and entry.outfit
                or type(figure.look) == "table" and { components = figure.look.components or {}, props = figure.look.props or {} }
            if place and place ~= 0 and look and (look.model == nil or look.model == model) then
                wanted[#wanted + 1] = { place = place, key = figure.id or "now", look = look }
            end
        end
    end
    if #wanted == 0 then
        client.clearFigures()
        cb({ figures = {} })
        return
    end
    cb({ figures = client.showFigures(wanted) })
end)
