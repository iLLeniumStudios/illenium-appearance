local reverseCamera

local function getRgbColors()
    local colors = {
        hair = {},
        makeUp = {}
    }

    for i = 0, GetNumHairColors() - 1 do
        colors.hair[i+1] = {GetPedHairRgbColor(i)}
    end

    for i = 0, GetNumMakeupColors() - 1 do
        colors.makeUp[i+1] = {GetPedMakeupRgbColor(i)}
    end

    return colors
end

local playerAppearance

local function getAppearance()
    if not playerAppearance then
        playerAppearance = client.getPedAppearance(cache.ped)
    end

    return playerAppearance
end
client.getAppearance = getAppearance

local function addToBlacklist(item, drawable, drawableId, blacklistSettings)
    if drawable == drawableId and item.textures then
        for i = 1, #item.textures do
            blacklistSettings.textures[#blacklistSettings.textures + 1] = item.textures[i]
        end
    end
    if not item.textures or #item.textures == 0 then
        blacklistSettings.drawables[#blacklistSettings.drawables + 1] = drawable
    end
end

local function listContains(items, item)
    for i = 1, #items do
        if items[i] == item then
            return true
        end
    end
    return false
end

local function listContainsAny(items, containedItems)
    for i = 1, #items do
        if listContains(containedItems, items[i]) then
            return true
        end
    end
    return false
end

-- Aces and Discord roles the player holds out of those the configs reference; fetched once per customization session (startPlayerCustomization)
local allowedAces = {}
local allowedDiscordRoles = {}

local function isGated(item)
    return item.jobs or item.gangs or item.aces or item.citizenids or item.discordRoles
end

-- jobs / gangs: list form { "police" } (any grade) and/or map form { police = 2 } (minimum grade); server twin in server/permissions.lua
local function groupMatches(rules, group)
    if not group or not group.name then
        return false
    end
    local minGrade = rules[group.name]
    if minGrade == nil then
        return listContains(rules, group.name)
    end
    if type(minGrade) ~= "number" then
        return true
    end
    local level = tonumber(group.grade and group.grade.level)
    return level ~= nil and level >= minGrade
end

-- client.job2 only exists on ESX servers running a job2 extension
local function allowedForPlayer(item)
    return (item.jobs and (groupMatches(item.jobs, client.job) or groupMatches(item.jobs, client.job2)))
        or (item.gangs and groupMatches(item.gangs, client.gang))
        or (item.aces and listContainsAny(item.aces, allowedAces))
        or (item.citizenids and listContains(item.citizenids, client.citizenid))
        or (item.discordRoles and listContainsAny(item.discordRoles, allowedDiscordRoles))
end

client.isAllowedForPlayer = allowedForPlayer

-- Each model once: a ped listed in several entries (an open list and a gated one) would repeat in the UI's model list
local function filterPedModelsForPlayer(pedConfigs)
    local playerPeds, listed = {}, {}

    for i = 1, #pedConfigs do
        local config = pedConfigs[i]
        if not isGated(config) or allowedForPlayer(config) then
            for j = 1, #config.peds do
                local model = config.peds[j]
                if not listed[model] then
                    listed[model] = true
                    playerPeds[#playerPeds + 1] = model
                end
            end
        end
    end
    return playerPeds
end

local function filterTattoosByGender(tattoos)
    local filtered = {}
    local gender = client.getPedDecorationType()
    for k, v in pairs(tattoos) do
        filtered[k] = {}
        for i = 1, #v do
            local tattoo = v[i]
            if tattoo["hash" .. gender:gsub("^%l", string.upper)] ~= "" then
                filtered[k][#filtered[k] + 1] = tattoo
            end
        end
    end
    return filtered
end

-- Blacklist entries hide their drawables (or, with textures, those textures of their drawables) unless the player matches the entry's jobs/gangs/aces/citizenids/discordRoles
local function addBlacklistEntries(blacklistSettings, items, drawableId)
    if not items then
        return
    end

    for i = 1, #items do
        local item = items[i]
        if item.drawables and not allowedForPlayer(item) then
            for j = 1, #item.drawables do
                addToBlacklist(item, item.drawables[j], drawableId, blacklistSettings)
            end
        end
    end
end

-- Whitelist entries apply to everyone, or only to the players matching their jobs/gangs/aces/citizenids/discordRoles.
-- When at least one entry applies, every other drawable of the slot (0..maxDrawable) is blacklisted; an entry with textures
-- also restricts its drawables to those textures. No applicable entry leaves the slot unrestricted.
local function addWhitelistEntries(blacklistSettings, items, drawableId, maxDrawable, maxTexture)
    if not items then
        return
    end

    local allowed -- drawable -> true (every texture) or a set of allowed textures
    for i = 1, #items do
        local item = items[i]
        if item.drawables and #item.drawables > 0 and (not isGated(item) or allowedForPlayer(item)) then
            allowed = allowed or {}
            local textures = item.textures and #item.textures > 0 and item.textures
            for j = 1, #item.drawables do
                local drawable = item.drawables[j]
                if not textures then
                    allowed[drawable] = true
                elseif allowed[drawable] ~= true then
                    local allowedTextures = allowed[drawable] or {}
                    for k = 1, #textures do
                        allowedTextures[textures[k]] = true
                    end
                    allowed[drawable] = allowedTextures
                end
            end
        end
    end

    if not allowed then
        return
    end

    local drawables = blacklistSettings.drawables
    for drawable = 0, maxDrawable do
        if not allowed[drawable] then
            drawables[#drawables + 1] = drawable
        end
    end

    local allowedTextures = allowed[drawableId]
    if type(allowedTextures) == "table" then
        local textures = blacklistSettings.textures
        for texture = 0, maxTexture do
            if not allowedTextures[texture] then
                textures[#textures + 1] = texture
            end
        end
    end
end

local COMPONENT_SLOTS = { [1] = "masks", [3] = "upperBody", [4] = "lowerBody", [5] = "bags", [6] = "shoes", [7] = "scarfAndChains", [8] = "shirts", [9] = "bodyArmor", [10] = "decals", [11] = "jackets" }
local PROP_SLOTS = { [0] = "hats", [1] = "glasses", [2] = "ear", [6] = "watches", [7] = "bracelets" }
-- Clothing slot id -> its key in the menu config's componentConfig / propConfig (client/editor.lua)
client.componentSlots, client.propSlots = COMPONENT_SLOTS, PROP_SLOTS

local slotIds = { components = {}, props = {} } -- the same the other way round
for id, slot in pairs(COMPONENT_SLOTS) do
    slotIds.components[slot] = id
end
for id, slot in pairs(PROP_SLOTS) do
    slotIds.props[slot] = id
end

-- Entries of a Config.Blacklist-shaped table for one slot (slot = nil for hair); every level is optional since per-store lists are usually partial
local function getSlotEntries(lists, gender, group, slot)
    local entries = lists and lists[gender] and lists[gender][group]
    if slot and entries then
        entries = entries[slot]
    end
    return entries
end

-- NUI blacklist payload for one slot of a freemode ped: Config.Blacklist and Config.Whitelist, plus the current store's own lists
local function getBlacklistSettings(group, slot, drawableId, maxDrawable, maxTexture)
    local blacklistSettings = {
        drawables = {},
        textures = {}
    }
    local gender = client.getPedDecorationType()

    addBlacklistEntries(blacklistSettings, getSlotEntries(Config.Blacklist, gender, group, slot), drawableId)
    addWhitelistEntries(blacklistSettings, getSlotEntries(Config.Whitelist, gender, group, slot), drawableId, maxDrawable, maxTexture)
    local kind, id = group == "props" and "prop" or "component", slotIds[group] and slotIds[group][slot]
    client.addStaffBlacklist(blacklistSettings.drawables, kind, id, allowedForPlayer)

    local sessionConfig = client.getConfig()
    local store = sessionConfig and sessionConfig.storeIndex and Config.Stores[sessionConfig.storeIndex]
    if store then
        addBlacklistEntries(blacklistSettings, getSlotEntries(store.blacklist, gender, group, slot), drawableId)
        addWhitelistEntries(blacklistSettings, getSlotEntries(store.whitelist, gender, group, slot), drawableId, maxDrawable, maxTexture)
        client.addStockBlacklist(blacklistSettings.drawables, store, kind, id)
    end

    return blacklistSettings
end

local function getComponentSettings(ped, componentId)
    local drawableId = GetPedDrawableVariation(ped, componentId)
    local maxDrawable = GetNumberOfPedDrawableVariations(ped, componentId) - 1
    local maxTexture = GetNumberOfPedTextureVariations(ped, componentId, drawableId) - 1
    local slot = COMPONENT_SLOTS[componentId]

    local blacklistSettings
    if slot and client.isPedFreemodeModel(ped) then
        blacklistSettings = getBlacklistSettings("components", slot, drawableId, maxDrawable, maxTexture)
    else
        blacklistSettings = {
            drawables = {},
            textures = {}
        }
    end

    return {
        component_id = componentId,
        drawable = {
            min = 0,
            max = maxDrawable
        },
        texture = {
            min = 0,
            max = maxTexture
        },
        blacklist = blacklistSettings
    }
end
client.getComponentSettings = getComponentSettings

-- Arms for the ped's current top: the capture studio's fit by the top's collection (data/autoarms.json, stays right when
-- addon packs shift drawable numbers), Config.AutoArmsOverrides (with the studio's fits by drawable), then GTA's shop data
local function getAutoArms(ped)
    local top = GetPedDrawableVariation(ped, 11)
    local gender = client.getPedDecorationType()
    local fitted = ArmsData.FindByCollection(gender, client.getCollectionData(ped, 11, top, false))
    if fitted then
        local drawable = fitted.armsCollection and client.getGlobalIndexFromCollection(ped, 3, fitted.armsCollection, fitted.armsLocal, false)
        return { drawable = drawable or fitted.drawable, texture = fitted.texture }
    end
    local overrides = Config.AutoArmsOverrides and Config.AutoArmsOverrides[gender]
    local override = overrides and overrides[top]
    if type(override) == "number" then
        return { drawable = override, texture = 0 }
    elseif type(override) == "table" then
        return { drawable = override.drawable, texture = override.texture or 0 }
    end
    return client.getForcedArms(ped, top, GetPedTextureVariation(ped, 11))
end

client.getAutoArms = getAutoArms

-- Layering (Config.Layering, shared/layering.lua): the undershirt the player wears while the top shows another one (or
-- none). worn: the worn undershirt; visual: what the ped renders instead; nil while both are the same.
local layering = {}
local layeringRefused = false

local function samePiece(a, b)
    return a ~= nil and b ~= nil and a.drawable == b.drawable and a.texture == b.texture
end

---Renders the undershirt the worn top allows; the worn one is remembered (and reported as worn by getPedComponents)
---until the top lets it show again. Returns the resolution (Layering.Resolve) or nil when layering is off.
local function applyLayering(ped)
    local settings = Config.Layering
    if not settings or not settings.enabled or ped ~= cache.ped or not client.isPedFreemodeModel(ped) then
        return
    end
    local gender = client.getPedDecorationType(ped)
    local top = GetPedDrawableVariation(ped, 11)
    local current = { drawable = GetPedDrawableVariation(ped, 8), texture = GetPedTextureVariation(ped, 8) }
    local rule = Layering.Rule(gender, top, client.getCollectionData(ped, 11, top, false))
    local result
    result, layering = Layering.Step(layering, current, rule, Layering.Options(settings, gender))
    if not samePiece(result.undershirt, current) then
        SetPedComponentVariation(ped, 8, result.undershirt.drawable, result.undershirt.texture, 0)
    end
    if result.refused and not layeringRefused then
        Interface.notify({ title = _L("layering.title"), description = _L("layering.clips"), type = "inform", position = Config.NotifyOptions.position })
    end
    layeringRefused = result.refused == true
    return result
end
client.applyLayering = applyLayering

---The undershirt to report for the ped's component 8: the worn one while layering renders another
function client.getWornUndershirt(ped, drawable, texture)
    if layering.visual and ped == cache.ped and layering.visual.drawable == drawable and layering.visual.texture == texture then
        return layering.worn.drawable, layering.worn.texture
    end
    return drawable, texture
end

---Worn and rendered undershirt for inventories' paper dolls: { worn, visual, hidden, refused }
function client.getLayering()
    local ped = cache.ped
    local visual = { drawable = GetPedDrawableVariation(ped, 8), texture = GetPedTextureVariation(ped, 8) }
    local worn = layering.visual and samePiece(visual, layering.visual) and layering.worn or visual
    return { worn = worn, visual = visual, hidden = not samePiece(worn, visual), refused = layeringRefused }
end

-- Switches the arms to match a newly picked top (prevents the "torso bug"); returns the arms NUI payload when they changed
local function applyAutoArms(ped)
    if not Config.AutoArms or not client.isPedFreemodeModel(ped) then
        return
    end

    local arms = getAutoArms(ped)
    if not arms or type(arms.drawable) ~= "number" or type(arms.texture) ~= "number" then
        return
    end

    local previousDrawable, previousTexture = GetPedDrawableVariation(ped, 3), GetPedTextureVariation(ped, 3)
    -- Gloves stay on: the same glove style for the new top's arm shape (Config.GloveArms), in the worn glove colour
    local gloved = GloveArms.Fit(Config.GloveArms[client.getPedDecorationType()], previousDrawable, arms.drawable)
    if gloved ~= arms.drawable then
        arms = { drawable = gloved, texture = previousTexture }
    end
    if arms.drawable == previousDrawable and arms.texture == previousTexture then
        return
    end
    if arms.drawable < 0 or arms.drawable >= GetNumberOfPedDrawableVariations(ped, 3)
        or arms.texture < 0 or arms.texture >= GetNumberOfPedTextureVariations(ped, 3, arms.drawable) then
        return
    end

    SetPedComponentVariation(ped, 3, arms.drawable, arms.texture, 0)
    local settings = getComponentSettings(ped, 3)
    if listContains(settings.blacklist.drawables, arms.drawable) or listContains(settings.blacklist.textures, arms.texture) then
        SetPedComponentVariation(ped, 3, previousDrawable, previousTexture, 0)
        return
    end

    return {
        component = { component_id = 3, drawable = arms.drawable, texture = arms.texture },
        settings = settings
    }
end
client.applyAutoArms = applyAutoArms

local function getPropSettings(ped, propId)
    local drawableId = GetPedPropIndex(ped, propId)
    local maxDrawable = GetNumberOfPedPropDrawableVariations(ped, propId) - 1
    local maxTexture = GetNumberOfPedPropTextureVariations(ped, propId, drawableId) - 1
    local slot = PROP_SLOTS[propId]

    local blacklistSettings
    if slot and client.isPedFreemodeModel(ped) then
        blacklistSettings = getBlacklistSettings("props", slot, drawableId, maxDrawable, maxTexture)
    else
        blacklistSettings = {
            drawables = {},
            textures = {}
        }
    end

    local settings = {
        prop_id = propId,
        drawable = {
            min = -1,
            max = maxDrawable
        },
        texture = {
            min = -1,
            max = maxTexture
        },
        blacklist = blacklistSettings
    }
    return settings
end
client.getPropSettings = getPropSettings

local function getHairSettings(ped)
    local colors = getRgbColors()
    local drawableId = GetPedDrawableVariation(ped, 2)
    local maxDrawable = GetNumberOfPedDrawableVariations(ped, 2) - 1
    local maxTexture = GetNumberOfPedTextureVariations(ped, 2, drawableId) - 1

    local blacklistSettings
    if client.isPedFreemodeModel(ped) then
        blacklistSettings = getBlacklistSettings("hair", nil, drawableId, maxDrawable, maxTexture)
    else
        blacklistSettings = {
            drawables = {},
            textures = {}
        }
    end

    local settings = {
        style = {
            min = 0,
            max = maxDrawable
        },
        color = {
            items = colors.hair
        },
        highlight = {
            items = colors.hair
        },
        texture = {
            min = 0,
            max = maxTexture
        },
        blacklist = blacklistSettings
    }

    return settings
end
client.getHairSettings = getHairSettings

-- Drawables of one Config.ClothingGroups entry for the ped's gender: in range, not blacklisted, sorted and unique
local function getClothingGroupDrawables(ped, group, slotId, isProp, slotSettings)
    local entries = group[client.getPedDecorationType()] or group.drawables
    if type(entries) ~= "table" then
        return {}
    end

    local blacklisted = {}
    for i = 1, #slotSettings.blacklist.drawables do
        blacklisted[slotSettings.blacklist.drawables[i]] = true
    end

    local seen, drawables = {}, {}
    local function add(drawable)
        if drawable and drawable >= slotSettings.drawable.min and drawable <= slotSettings.drawable.max and not blacklisted[drawable] and not seen[drawable] then
            seen[drawable] = true
            drawables[#drawables + 1] = drawable
        end
    end

    -- With a collection, entries are indices inside it; nil once past its end or when the collection is missing
    local function resolve(index)
        if not group.collection then
            return index
        end
        return client.getGlobalIndexFromCollection(ped, slotId, group.collection, index, isProp)
    end

    for i = 1, #entries do
        local entry = entries[i]
        if type(entry) == "number" then
            add(resolve(entry))
        elseif type(entry) == "table" and type(entry[1]) == "number" and type(entry[2]) == "number" then
            local last = group.collection and entry[2] or math.min(entry[2], slotSettings.drawable.max)
            for index = entry[1], last do
                local drawable = resolve(index)
                if not drawable then break end
                add(drawable)
            end
        end
    end

    table.sort(drawables)
    return drawables
end

-- NUI payload for Config.ClothingGroups: extra sections stepping only through a group's drawables (freemode peds only)
local function getClothingGroupSettings(ped, components, props)
    if #Config.ClothingGroups == 0 or not client.isPedFreemodeModel(ped) then
        return nil
    end

    local settingsById = { components = {}, props = {} }
    for i = 1, #components do
        settingsById.components[components[i].component_id] = components[i]
    end
    for i = 1, #props do
        settingsById.props[props[i].prop_id] = props[i]
    end

    local groups = {}
    for i = 1, #Config.ClothingGroups do
        local group = Config.ClothingGroups[i]
        local isProp = group.prop ~= nil
        local slotId = isProp and group.prop or group.component
        local valid = isProp and PROP_SLOTS[slotId] or not isProp and COMPONENT_SLOTS[slotId]
        if valid then
            local drawables = getClothingGroupDrawables(ped, group, slotId, isProp, settingsById[isProp and "props" or "components"][slotId])
            if #drawables > 0 then
                groups[#groups + 1] = {
                    id = i,
                    label = group.label or tostring(i),
                    component_id = not isProp and slotId or nil,
                    prop_id = isProp and slotId or nil,
                    drawables = drawables
                }
            end
        end
    end

    return #groups > 0 and groups or nil
end

local function getAppearanceSettings()
    local ped = {
        model = {
            items = filterPedModelsForPlayer(Config.Peds.pedConfig)
        }
    }

    local tattoos = {
        items = filterTattoosByGender(Config.Tattoos),
        opacity = {
            min = 0.1,
            max = 1,
            factor = 0.1,
        }
    }

    local components = {}
    for i = 1, #constants.PED_COMPONENTS_IDS do
        components[i] = getComponentSettings(cache.ped, constants.PED_COMPONENTS_IDS[i])
    end

    local props = {}
    for i = 1, #constants.PED_PROPS_IDS do
        props[i] = getPropSettings(cache.ped, constants.PED_PROPS_IDS[i])
    end

    local headBlend = {
        shapeFirst = {
            min = 0,
            max = 45
        },
        shapeSecond = {
            min = 0,
            max = 45
        },
        shapeThird = {
            min = 0,
            max = 45
        },
        skinFirst = {
            min = 0,
            max = 45
        },
        skinSecond = {
            min = 0,
            max = 45
        },
        skinThird = {
            min = 0,
            max = 45
        },
        shapeMix = {
            min = 0,
            max = 1,
            factor = 0.01,
        },
        skinMix = {
            min = 0,
            max = 1,
            factor = 0.01,
        },
        thirdMix = {
            min = 0,
            max = 1,
            factor = 0.01,
        }
    }

    local size = #constants.FACE_FEATURES
    local faceFeatures = table.create(0, size)
    for i = 1, size do
        local feature = constants.FACE_FEATURES[i]
        faceFeatures[feature] = { min = -1, max = 1, factor = 0.01}
    end

    local colors = getRgbColors()

    local colorMap = {
        beard = colors.hair,
        eyebrows = colors.hair,
        chestHair = colors.hair,
        makeUp = colors.makeUp,
        blush = colors.makeUp,
        lipstick = colors.makeUp,
    }

    size = #constants.HEAD_OVERLAYS
    local headOverlays = table.create(0, size)

    for i = 1, size do
        local overlay = constants.HEAD_OVERLAYS[i]
        local settings = {
            style = {
                min = 0,
                max = GetPedHeadOverlayNum(i - 1) - 1
            },
            opacity = {
                min = 0,
                max = 1,
                factor = 0.1,
            }
        }

        if colorMap[overlay] then
            settings.color = {
                items = colorMap[overlay]
            }
        end

        headOverlays[overlay] = settings
    end

    local eyeColor = {
        min = 0,
        max = #constants.EYE_COLORS - 1
    }

    return {
        ped = ped,
        components = components,
        props = props,
        headBlend = headBlend,
        faceFeatures = faceFeatures,
        headOverlays = headOverlays,
        hair = getHairSettings(cache.ped),
        eyeColor = eyeColor,
        tattoos = tattoos,
        clothingGroups = getClothingGroupSettings(cache.ped, components, props),
        thumbnails = client.getThumbnailSettings(cache.ped),
        clothingItems = client.isUIFeatureActive("clothingItems") and client.getClothingItemsSettings(cache.ped) or nil
    }
end
client.getAppearanceSettings = getAppearanceSettings

local config
function client.getConfig() return config end

local isCameraInterpolating
-- Preset requested while a transition ran; applied once it ends (the UI does not repeat the request)
local queuedCamera
local currentCamera
local cameraHandle
-- Camera being interpolated to; owned by the worker until it becomes cameraHandle
local pendingCamera
-- Bumped on every session start/end so interpolation workers from an earlier session abort
local cameraSession = 0
-- Free mouse orbit on top of the current preset; every preset change resets it
local orbit
-- Where the active camera stands and looks before the view shift
local cameraPosition, cameraPoint
-- NUI feature viewShift: the ped's place on the screen, as a share of its width right of the centre, so the page can use the
-- free side. viewShift is what the page asked for, shownShift what the camera shows (eased)
local viewShift, shownShift = 0.0, 0.0
local MAX_VIEW_SHIFT = 0.4
local FIELD_OF_VIEW = 49.0
-- Cameras of a closed session that still render the ease back to the gameplay camera
local retiringCameras

-- Config.CameraEaseDuration in ms, 0 = cut
local function getEaseDuration()
    return math.max(math.floor(tonumber(Config.CameraEaseDuration) or 0), 0)
end

local function flushRetiringCameras()
    local handles = retiringCameras
    retiringCameras = nil
    if not handles then return end
    for i = 1, #handles do
        if DoesCamExist(handles[i]) then DestroyCam(handles[i], false) end
    end
end

-- Position and look-at point move sideways together: the ped slides on the screen without being seen from another angle
local function placeCamera(camera, position, point)
    local x, y, px, py = position.x, position.y, point.x, point.y
    local dx, dy = px - x, py - y
    local horizontal = math.sqrt(dx * dx + dy * dy)
    if shownShift ~= 0 and horizontal > 0.01 then
        local dz = point.z - position.z
        local screenWidth = 2 * math.sqrt(horizontal * horizontal + dz * dz) * math.tan(math.rad(FIELD_OF_VIEW / 2)) * GetAspectRatio(false)
        local aside = -shownShift * screenWidth / horizontal
        local ox, oy = dy * aside, -dx * aside
        x, y, px, py = x + ox, y + oy, px + ox, py + oy
    end
    SetCamCoord(camera, x, y, position.z)
    PointCamAtCoord(camera, px, py, point.z)
end

local function createCamera(position, point)
    local camera = CreateCameraWithParams("DEFAULT_SCRIPTED_CAMERA", position.x, position.y, position.z, 0.0, 0.0, 0.0, FIELD_OF_VIEW, false, 0)
    cameraPosition, cameraPoint = position, point
    -- The transition to this camera covers the shift too
    shownShift = viewShift
    placeCamera(camera, position, point)
    return camera
end

local function interpolateCamera(camCoords, camPoint)
    local tmpCamera = createCamera(camCoords, camPoint)
    SetCamActiveWithInterp(tmpCamera, cameraHandle, 1000, 1, 1)

    isCameraInterpolating = true
    pendingCamera = tmpCamera
    local session = cameraSession

    CreateThread(function()
        repeat Wait(500)
        until session ~= cameraSession or (not IsCamInterpolating(cameraHandle) and IsCamActive(tmpCamera))
        if session ~= cameraSession then
            -- The menu closed mid-transition: destroyCameras already destroyed tmpCamera (its handle may be reused by now), never adopt it
            return
        end
        DestroyCam(cameraHandle, false)
        cameraHandle = tmpCamera
        pendingCamera = nil
        isCameraInterpolating = false
        if queuedCamera then
            local key = queuedCamera
            queuedCamera = nil
            client.setCamera(key)
        end
    end)
end

-- easeDuration (ms): ease back to the gameplay camera, keeping the session's cameras alive until it ends
local function destroyCameras(easeDuration)
    cameraSession = cameraSession + 1
    orbit = nil
    queuedCamera = nil
    flushRetiringCameras()

    local handles = {}
    if cameraHandle and DoesCamExist(cameraHandle) then handles[#handles + 1] = cameraHandle end
    if pendingCamera and DoesCamExist(pendingCamera) then handles[#handles + 1] = pendingCamera end
    cameraHandle = nil
    pendingCamera = nil

    if easeDuration and easeDuration > 0 and #handles > 0 then
        RenderScriptCams(false, true, easeDuration, true, true)
        retiringCameras = handles
        CreateThread(function()
            Wait(easeDuration)
            -- A new session or a resource stop flushes the batch first; its handles may belong to new cameras by now
            if retiringCameras == handles then flushRetiringCameras() end
        end)
        return
    end

    RenderScriptCams(false, false, 0, true, true)
    for i = 1, #handles do DestroyCam(handles[i], false) end
end
local function setCamera(key)
    if isCameraInterpolating then
        -- The last request wins
        queuedCamera = key
        return
    end
    orbit = nil

    if key ~= "current" then
        currentCamera = key
    end

    local coords, point = table.unpack(constants.CAMERAS[currentCamera])
    local reverseFactor = reverseCamera and -1 or 1

    if cameraHandle then
        -- Turning around mirrors the horizontal offset only; height stays above the pivot
        local camCoords = GetOffsetFromEntityInWorldCoords(cache.ped, coords.x * reverseFactor, coords.y * reverseFactor, coords.z)
        local camPoint = GetOffsetFromEntityInWorldCoords(cache.ped, point.x, point.y, point.z)
        interpolateCamera(camCoords, camPoint)
    else
        local camCoords = GetOffsetFromEntityInWorldCoords(cache.ped, coords.x, coords.y, coords.z)
        local camPoint = GetOffsetFromEntityInWorldCoords(cache.ped, point.x, point.y, point.z)
        cameraHandle = createCamera(camCoords, camPoint)
        SetCamActive(cameraHandle, true)
    end
end
client.setCamera = setCamera

function client.rotateCamera(direction)
    if not isCameraInterpolating then
        orbit = nil

        local coords, point = table.unpack(constants.CAMERAS[currentCamera])
        local offset = constants.OFFSETS[currentCamera]
        local sideFactor = direction == "left" and 1 or -1
        local reverseFactor = reverseCamera and -1 or 1

        local camCoords = GetOffsetFromEntityInWorldCoords(
            cache.ped,
            (coords.x + offset.x) * sideFactor * reverseFactor,
            (coords.y + offset.y) * reverseFactor,
            coords.z
        )

        local camPoint = GetOffsetFromEntityInWorldCoords(cache.ped, point.x, point.y, point.z)
        interpolateCamera(camCoords, camPoint)
    end
end

local ORBIT_MIN_DISTANCE, ORBIT_MAX_DISTANCE = 0.5, 3.5
-- Look-at height limits relative to the ped origin (roughly feet to top of the head)
local ORBIT_MIN_HEIGHT, ORBIT_MAX_HEIGHT = -0.9, 0.75
local ORBIT_EPSILON = 0.001
-- Camera elevation limits around the look-at point (radians): from slightly below up to a view from above
local ORBIT_MIN_ELEVATION, ORBIT_MAX_ELEVATION = math.rad(-35.0), math.rad(65.0)

-- Captures the active camera position as polar coordinates around the current preset's look-at point
local function createOrbit()
    local _, point = table.unpack(constants.CAMERAS[currentCamera])
    local pivot = GetOffsetFromEntityInWorldCoords(cache.ped, point.x, point.y, point.z)
    local camCoords = cameraPosition
    local dx, dy, dz = camCoords.x - pivot.x, camCoords.y - pivot.y, camCoords.z - pivot.z
    local horizontal = math.sqrt(dx * dx + dy * dy)
    local distance = math.sqrt(horizontal * horizontal + dz * dz)
    local angle = math.atan(dy, dx)
    local elevation = math.atan(dz, horizontal)

    return {
        pivot = pivot,
        elevation = elevation,
        targetElevation = elevation,
        angle = angle,
        targetAngle = angle,
        height = 0.0,
        targetHeight = 0.0,
        minHeight = ORBIT_MIN_HEIGHT - point.z,
        maxHeight = ORBIT_MAX_HEIGHT - point.z,
        distance = distance,
        targetDistance = math.min(math.max(distance, ORBIT_MIN_DISTANCE), ORBIT_MAX_DISTANCE),
    }
end

local function applyOrbit(state)
    local horizontal = state.distance * math.cos(state.elevation)
    local pivotZ = state.pivot.z + state.height

    cameraPosition = vector3(
        state.pivot.x + math.cos(state.angle) * horizontal,
        state.pivot.y + math.sin(state.angle) * horizontal,
        pivotZ + state.distance * math.sin(state.elevation)
    )
    cameraPoint = vector3(state.pivot.x, state.pivot.y, pivotZ)
    placeCamera(cameraHandle, cameraPosition, cameraPoint)
end

local shiftingSession -- the camera session whose shift is being eased

-- shift: the ped's place on the screen, a share of its width right (negative: left) of the centre
function client.setViewShift(shift)
    viewShift = math.min(math.max(shift, -MAX_VIEW_SHIFT), MAX_VIEW_SHIFT)
    if not cameraHandle or shiftingSession == cameraSession then return end
    local session = cameraSession
    shiftingSession = session
    CreateThread(function()
        while session == cameraSession and shownShift ~= viewShift do
            -- A running transition ends at its own shift; the rest is eased after it
            if not isCameraInterpolating then
                local rest = viewShift - shownShift
                shownShift = math.abs(rest) < 0.0005 and viewShift or shownShift + rest * math.min(GetFrameTime() * 10.0, 1.0)
                placeCamera(cameraHandle, cameraPosition, cameraPoint)
            end
            Wait(0)
        end
        if shiftingSession == session then shiftingSession = nil end
    end)
end

-- yaw: degrees around the ped, height: metres to raise the view, zoom: wheel steps (positive = further away),
-- pitch: degrees of tilt (positive = view from higher up)
function client.orbitCamera(yaw, height, zoom, pitch)
    pitch = pitch or 0.0
    if yaw == 0 and height == 0 and zoom == 0 and pitch == 0 then return end
    if isCameraInterpolating or not cameraHandle or not currentCamera then return end

    orbit = orbit or createOrbit()
    local state = orbit

    state.targetAngle = state.targetAngle + math.rad(yaw)
    -- Never clamp a preset's own elevation away; only further tilting is limited
    state.targetElevation = math.min(math.max(state.targetElevation + math.rad(pitch),
        math.min(ORBIT_MIN_ELEVATION, state.elevation)), math.max(ORBIT_MAX_ELEVATION, state.elevation))
    state.targetHeight = math.min(math.max(state.targetHeight + height, state.minHeight), state.maxHeight)
    state.targetDistance = math.min(math.max(state.targetDistance * 1.1 ^ zoom, ORBIT_MIN_DISTANCE), ORBIT_MAX_DISTANCE)

    if state.animating then return end
    state.animating = true

    -- Ease towards the target every frame so throttled NUI input still moves the camera smoothly
    CreateThread(function()
        while orbit == state do
            local alpha = math.min(GetFrameTime() * 12.0, 1.0)
            local angleDelta = state.targetAngle - state.angle
            local elevationDelta = state.targetElevation - state.elevation
            local heightDelta = state.targetHeight - state.height
            local distanceDelta = state.targetDistance - state.distance

            if math.abs(angleDelta) < ORBIT_EPSILON and math.abs(elevationDelta) < ORBIT_EPSILON
                and math.abs(heightDelta) < ORBIT_EPSILON and math.abs(distanceDelta) < ORBIT_EPSILON then
                state.angle, state.elevation = state.targetAngle, state.targetElevation
                state.height, state.distance = state.targetHeight, state.targetDistance
                applyOrbit(state)
                break
            end

            state.angle = state.angle + angleDelta * alpha
            state.elevation = state.elevation + elevationDelta * alpha
            state.height = state.height + heightDelta * alpha
            state.distance = state.distance + distanceDelta * alpha
            applyOrbit(state)
            Wait(0)
        end
        state.animating = false
    end)
end

local function pedTurn(ped, angle)
    reverseCamera = not reverseCamera
    SetEntityHeading(ped, GetEntityHeading(ped) - angle)
end
client.pedTurn = pedTurn

-- Degrees of a mouse-drag ped turn still to apply; eased per frame like the orbit
local pedTurnRemaining = 0.0
local pedTurning = false

-- degrees: positive = counter-clockwise (NUI feature cameraTurnPed)
function client.turnPed(degrees)
    if not cameraHandle then return end
    pedTurnRemaining = pedTurnRemaining + degrees
    if pedTurning then return end
    pedTurning = true

    local session = cameraSession
    CreateThread(function()
        while session == cameraSession and math.abs(pedTurnRemaining) > 0.05 do
            local step = pedTurnRemaining * math.min(GetFrameTime() * 12.0, 1.0)
            pedTurnRemaining = pedTurnRemaining - step
            SetEntityHeading(cache.ped, GetEntityHeading(cache.ped) + step)
            Wait(0)
        end
        pedTurnRemaining = 0.0
        pedTurning = false
    end)
end

-- Clothes the UI's toggles took off in this session: [typeClothes] = { components = { [id] = { drawable, texture } },
-- props = { [id] = { drawable, texture } } } with what the ped wore before. Putting them back before an outfit or random
-- outfit keeps the answer (and a later save) from keeping the stripped slots.
local removedClothes = {}

local function wearClothes(data, typeClothes)
    removedClothes[typeClothes] = nil
    local dataClothes = constants.DATA_CLOTHES[typeClothes]
    local animationsOn = dataClothes.animations.on
    local components = dataClothes.components[client.getPedDecorationType()]
    local appliedComponents = data.components
    local props = dataClothes.props[client.getPedDecorationType()]
    local appliedProps = data.props

    RequestAnimDict(animationsOn.dict)
    while not HasAnimDictLoaded(animationsOn.dict) do
        Wait(0)
    end

    for i = 1, #components do
        local componentId = components[i][1]
        for j = 1, #appliedComponents do
            local applied = appliedComponents[j]
            if applied.component_id == componentId then
                SetPedComponentVariation(cache.ped, componentId, applied.drawable, applied.texture, 2)
            end
        end
    end

    for i = 1, #props do
        local propId = props[i][1]
        for j = 1, #appliedProps do
            local applied = appliedProps[j]
            if applied.prop_id == propId then
                SetPedPropIndex(cache.ped, propId, applied.drawable, applied.texture, true)
            end
        end
    end

    TaskPlayAnim(cache.ped, animationsOn.dict, animationsOn.anim, 3.0, 3.0, animationsOn.duration, animationsOn.move, 0, false, false, false)
    RemoveAnimDict(animationsOn.dict)
end
client.wearClothes = wearClothes

local function removeClothes(typeClothes)
    local dataClothes = constants.DATA_CLOTHES[typeClothes]
    local animationsOff = dataClothes.animations.off
    local components = dataClothes.components[client.getPedDecorationType()]
    local props = dataClothes.props[client.getPedDecorationType()]

    -- A repeated toggle must not record the stripped values
    if not removedClothes[typeClothes] then
        local before = { components = {}, props = {} }
        for i = 1, #components do
            local id = components[i][1]
            before.components[id] = { GetPedDrawableVariation(cache.ped, id), GetPedTextureVariation(cache.ped, id) }
        end
        for i = 1, #props do
            local id = props[i][1]
            before.props[id] = { GetPedPropIndex(cache.ped, id), GetPedPropTextureIndex(cache.ped, id) }
        end
        removedClothes[typeClothes] = before
    end

    RequestAnimDict(animationsOff.dict)
    while not HasAnimDictLoaded(animationsOff.dict) do
        Wait(0)
    end

    for i = 1, #components do
        local component = components[i]
        SetPedComponentVariation(cache.ped, component[1], component[2], 0, 2)
    end

    for i = 1, #props do
        ClearPedProp(cache.ped, props[i][1])
    end

    TaskPlayAnim(cache.ped, animationsOff.dict, animationsOff.anim, 3.0, 3.0, animationsOff.duration, animationsOff.move, 0, false, false, false)
    RemoveAnimDict(animationsOff.dict)
end
client.removeClothes = removeClothes

-- Puts back what the clothes toggles took off (no animation); the UI resets its toggles with the answer
function client.restoreRemovedClothes()
    local ped = cache.ped
    for _, before in pairs(removedClothes) do
        for id, value in pairs(before.components) do
            SetPedComponentVariation(ped, id, value[1], value[2], 0)
        end
        for id, value in pairs(before.props) do
            if value[1] == -1 then
                ClearPedProp(ped, id)
            else
                SetPedPropIndex(ped, id, value[1], value[2], true)
            end
        end
    end
    removedClothes = {}
end

-- The menu changed a slot itself (or the model): what was taken off there no longer applies
function client.forgetRemovedSlot(isProp, id)
    local key = isProp and "props" or "components"
    for _, before in pairs(removedClothes) do
        before[key][id] = nil
    end
end

function client.forgetRemovedClothes()
    removedClothes = {}
end

local playerHeading
function client.getHeading() return playerHeading end

local callback
-- Whether the editor is open; other resources follow it through customizationStarted / customizationEnded
local customizing = false
local SCREEN_WAIT_TIMEOUT_SECONDS = 10

function client.isPlayerCustomizing() return customizing end

-- Wait for spawn/teleport/switch fades to finish; multicharacter scripts sometimes leave the screen faded out, so never wait forever
local function waitForScreenReady()
    local deadline = GetGameTimer() + SCREEN_WAIT_TIMEOUT_SECONDS * 1000
    while not IsScreenFadedIn() or IsPlayerTeleportActive() or IsPlayerSwitchInProgress() do
        if GetGameTimer() > deadline then
            print(("^3[illenium-appearance] Screen still faded out, teleporting or switching after %d s; opening the menu anyway.^0"):format(SCREEN_WAIT_TIMEOUT_SECONDS))
            if not IsScreenFadedIn() and not IsScreenFadingIn() then
                DoScreenFadeIn(500)
            end
            return
        end
        Wait(0)
    end
end

-- A start is waiting (screen fade, UI ready, permissions): repeated requests must not stack sessions
local opening = false
local openingCancelled = false

---The character logged out: an editor still waiting to open must not open over the character selection
function client.cancelOpening()
    openingCancelled = opening
end

local function prepareSession()
    waitForScreenReady()
    -- Right after resource start the loader may still be opening the UI variant, which would miss appearance_display
    client.waitForUIReady()
    -- One round trip per session: component, prop and hair changes reuse these
    return lib.callback.await("illenium-appearance:server:GetPlayerPermissions", false)
end

-- Game hours the UI treats as daylight (its plates get denser over bright scenes); NUI appearance_display.light
local DAYLIGHT_FROM, DAYLIGHT_TO = 7, 20

local function getSceneLight()
    local hour = GetClockHours()
    return (hour >= DAYLIGHT_FROM and hour < DAYLIGHT_TO) and "day" or "night"
end

function client.startPlayerCustomization(cb, conf)
    if opening or customizing then
        return
    end
    -- A required appearance (server export setRequiredAppearance) keeps optional editors closed; character creation still opens
    if (not conf or conf.enableExit ~= false) and client.isAppearanceLocked() then
        return
    end

    opening, openingCancelled = true, false
    client.rememberRestraints()
    local ok, permissions = pcall(prepareSession)
    opening = false
    if openingCancelled then
        if cb then
            cb(nil, client.EditorOutcome.closed)
        end
        return
    end
    if not ok then
        print(("^1[illenium-appearance] Could not open the appearance menu: %s^0"):format(tostring(permissions)))
        return
    end
    permissions = permissions or {}
    allowedAces = permissions.aces or {}
    allowedDiscordRoles = permissions.discordRoles or {}
    client.setStaffPermission(permissions.staff)

    playerAppearance = client.getPedAppearance(cache.ped)
    client.faceRoom()
    playerHeading = GetEntityHeading(cache.ped)

    BackupPlayerStats()

    callback = cb
    config = conf
    reverseCamera = false
    isCameraInterpolating = false
    queuedCamera = nil
    removedClothes = {}
    viewShift, shownShift = 0.0, 0.0
    cameraSession = cameraSession + 1
    -- The previous session may still be easing out
    flushRetiringCameras()

    setCamera("default")
    SetNuiFocus(true, true)
    SetNuiFocusKeepInput(false)
    local easeDuration = getEaseDuration()
    RenderScriptCams(true, easeDuration > 0, easeDuration, true, true)
    SetEntityInvincible(cache.ped, Config.InvincibleDuringCustomization)
    TaskStandStill(cache.ped, -1)

    if Config.HideRadar then DisplayRadar(false) end

    -- Config.CreatorDrafts: a look this editor left behind (crash, disconnect) goes back on the ped before the UI reads it
    local draft = client.restoreDraft(conf, permissions.characterId)

    SendNuiMessage(json.encode({
        type = "appearance_display",
        payload = {
            api = client.NUI_API_VERSION,
            menu = conf and conf.menu or nil,
            staff = conf and conf.staffMode or nil,
            asynchronous = Config.AsynchronousLoading,
            camera = client.startCameraExtras(),
            features = client.getUIFeatures(),
            draft = draft,
            light = getSceneLight()
        }
    }))

    customizing = true
    TriggerEvent("illenium-appearance:client:customizationStarted", conf)
end

-- How an editor ended, passed to the editor's callback and to customizationEnded (README, "Client events"):
-- "saved" (appearance saved), "cancelled" (the player chose to leave without saving: the exit button, Escape, or Leave
-- when the editor failed to load), "closed" (closed by a script, e.g. the server changed the look), "stopped" (resource stop)
client.EditorOutcome = { saved = "saved", cancelled = "cancelled", closed = "closed", stopped = "stopped" }

-- outcome: how the editor ended without an appearance (client.EditorOutcome; default "closed"); "saved" with one
function client.exitPlayerCustomization(appearance, outcome)
    outcome = appearance and client.EditorOutcome.saved or outcome or client.EditorOutcome.closed
    client.stopCameraExtras()
    destroyCameras(getEaseDuration())
    SetNuiFocus(false, false)

    if Config.HideRadar then DisplayRadar(true) end

    ClearPedTasksImmediately(cache.ped)
    SetEntityInvincible(cache.ped, false)

    SendNuiMessage(json.encode({
        type = "appearance_hide",
        payload = {}
    }))

    if not appearance then
        client.setPlayerAppearance(getAppearance())
    else
        client.setPedTattoos(cache.ped, appearance.tattoos)
    end

    RestorePlayerStats()

    -- Before the callback and the end event: either may open the next editor, whose session state must survive
    config = nil
    playerAppearance = nil
    currentCamera = nil
    reverseCamera = nil
    isCameraInterpolating = nil
    queuedCamera = nil
    removedClothes = {}

    -- Before the callback: it may yield (purchase) or open the next editor, whose start must follow this end
    if customizing then
        customizing = false
        TriggerEvent("illenium-appearance:client:customizationEnded", appearance ~= nil, outcome)
    end

    -- Clear the session before invoking the callback: it may yield (purchase), and a repeated save must not re-enter it
    local onExit = callback
    callback = nil

    if onExit then
        onExit(appearance, outcome)
    end
end

AddEventHandler("onResourceStop", function(resource)
    if resource == GetCurrentResourceName() then
        SetNuiFocus(false, false)
        SetNuiFocusKeepInput(false)
        -- Stopped mid-menu: undo the session's camera, light, pose, radar and ped state
        client.stopCameraExtras()
        flushRetiringCameras()
        -- An editor may have been opened without a callback
        if customizing or callback then
            destroyCameras()
            if Config.HideRadar then DisplayRadar(true) end
            ClearPedTasksImmediately(cache.ped)
            SetEntityInvincible(cache.ped, false)
        end
        -- Other resources (HUDs, qs-inventory) must not stay in editor mode
        if customizing then
            customizing = false
            TriggerEvent("illenium-appearance:client:customizationEnded", false, client.EditorOutcome.stopped)
        end
    end
end)

exports("startPlayerCustomization", client.startPlayerCustomization)
