-- Skin migration from other appearance resources (README "Migrating skins"): /migrateskins <source> [apply], admins or
-- the server console. Reads the source's documented database format, converts every skin on the server (no game client
-- needed) and, only with "apply", writes them. Without "apply" it reports what it would do.
--   fivem-appearance  qb-core / Qbox: players.skin -> playerskins (characters without a playerskins row). ESX needs no
--                     migration: illenium-appearance reads fivem-appearance's users.skin as it is
--   qb-clothing       playerskins rows whose model is a hash (qb-clothing's format) -> illenium-appearance rows
--   skinchanger       ESX users.skin in skinchanger / esx_skin format -> illenium-appearance (ESX only)
Importers = {}

local FACE_FEATURES = {
    "noseWidth", "nosePeakHigh", "nosePeakSize", "noseBoneHigh", "nosePeakLowering", "noseBoneTwist", "eyeBrownHigh",
    "eyeBrownForward", "cheeksBoneHigh", "cheeksBoneWidth", "cheeksWidth", "eyesOpening", "lipsThickness", "jawBoneWidth",
    "jawBoneBackSize", "chinBoneLowering", "chinBoneLenght", "chinBoneSize", "chinHole", "neckThickness"
}
local HEAD_OVERLAYS = {
    "blemishes", "beard", "eyebrows", "ageing", "makeUp", "blush", "complexion", "sunDamage", "lipstick",
    "moleAndFreckles", "chestHair", "bodyBlemishes", "addBodyBlemishes"
}
local PROP_IDS = { 0, 1, 2, 6, 7 }

local function decode(skin)
    if type(skin) == "table" then
        return skin
    end
    if type(skin) ~= "string" or skin == "" then
        return
    end
    local ok, decoded = pcall(json.decode, skin)
    return ok and type(decoded) == "table" and decoded or nil
end

local function number(value, default)
    value = tonumber(value)
    return value ~= nil and value == value and value or default
end

local function float(value)
    return number(value, 0) + 0.0
end

local function neutralOverlays()
    local overlays = {}
    for _, name in ipairs(HEAD_OVERLAYS) do
        overlays[name] = { style = 0, opacity = 0.0, color = 0, secondColor = 0 }
    end
    return overlays
end

-- Model names by unsigned hash: the freemode peds and every Config.Peds ped
local modelsByHash
local function modelFromHash(hash)
    if not modelsByHash then
        modelsByHash = {}
        local function add(name)
            modelsByHash[GetHashKey(name) & 0xFFFFFFFF] = name
        end
        add("mp_m_freemode_01")
        add("mp_f_freemode_01")
        for _, entry in ipairs(Config.Peds and Config.Peds.pedConfig or {}) do
            for _, name in ipairs(entry.peds or {}) do
                add(name)
            end
        end
    end
    hash = tonumber(hash)
    return hash and modelsByHash[math.floor(hash) & 0xFFFFFFFF] or nil
end

---fivem-appearance's skin (the format illenium-appearance grew from) with every section illenium-appearance expects.
---Returns the appearance, or nil and a reason ("json", "model").
function Importers.FivemAppearance(skin)
    skin = decode(skin)
    if not skin then
        return nil, "json"
    end
    if type(skin.model) ~= "string" or skin.model == "" then
        return nil, "model"
    end
    local components, props = {}, {}
    for _, component in pairs(type(skin.components) == "table" and skin.components or {}) do
        local id = number(type(component) == "table" and component.component_id)
        if id and id >= 0 and id <= 11 then
            components[#components + 1] = { component_id = id, drawable = number(component.drawable, 0), texture = number(component.texture, 0) }
        end
    end
    for _, prop in pairs(type(skin.props) == "table" and skin.props or {}) do
        local id = number(type(prop) == "table" and prop.prop_id)
        if id then
            props[#props + 1] = { prop_id = id, drawable = number(prop.drawable, -1), texture = number(prop.texture, 0) }
        end
    end
    local headOverlays = neutralOverlays()
    for name, overlay in pairs(type(skin.headOverlays) == "table" and skin.headOverlays or {}) do
        if headOverlays[name] and type(overlay) == "table" then
            headOverlays[name] = {
                style = number(overlay.style, 0),
                opacity = float(overlay.opacity),
                color = number(overlay.color, 0),
                secondColor = number(overlay.secondColor, 0)
            }
        end
    end
    local faceFeatures = {}
    local sourceFeatures = type(skin.faceFeatures) == "table" and skin.faceFeatures or {}
    for _, name in ipairs(FACE_FEATURES) do
        faceFeatures[name] = float(sourceFeatures[name])
    end
    local hair = type(skin.hair) == "table" and skin.hair or {}
    local headBlend = type(skin.headBlend) == "table" and skin.headBlend or {}
    return {
        model = skin.model,
        components = components,
        props = props,
        headBlend = {
            shapeFirst = number(headBlend.shapeFirst, 0),
            shapeSecond = number(headBlend.shapeSecond, 0),
            shapeThird = number(headBlend.shapeThird, 0),
            skinFirst = number(headBlend.skinFirst, 0),
            skinSecond = number(headBlend.skinSecond, 0),
            skinThird = number(headBlend.skinThird, 0),
            shapeMix = float(headBlend.shapeMix),
            skinMix = float(headBlend.skinMix),
            thirdMix = float(headBlend.thirdMix)
        },
        faceFeatures = faceFeatures,
        headOverlays = headOverlays,
        hair = { style = number(hair.style, 0), color = number(hair.color, 0), highlight = number(hair.highlight, 0), texture = number(hair.texture, 0) },
        eyeColor = number(skin.eyeColor, 0),
        tattoos = type(skin.tattoos) == "table" and skin.tattoos or {}
    }
end

-- qb-clothing's keys per component / prop id ({ item, texture })
local QB_COMPONENTS = { [1] = "mask", [3] = "arms", [4] = "pants", [5] = "bag", [6] = "shoes", [7] = "accessory", [8] = "t-shirt", [9] = "vest", [10] = "decals", [11] = "torso2" }
local QB_PROPS = { [0] = "hat", [1] = "glass", [2] = "ear", [6] = "watch", [7] = "bracelet" }
-- qb-clothing's head overlays ({ item = style, texture = colour }), worn at full opacity
local QB_OVERLAYS = { eyebrows = "eyebrows", beard = "beard", blush = "blush", lipstick = "lipstick", makeup = "makeUp", ageing = "ageing" }
-- qb-clothing's face features ({ item = value * 10 }) in GTA's order
local QB_FACE_FEATURES = {
    "nose_0", "nose_1", "nose_2", "nose_3", "nose_4", "nose_5", "eyebrown_high", "eyebrown_forward", "cheek_1", "cheek_2",
    "cheek_3", "eye_opening", "lips_thickness", "jaw_bone_width", "jaw_bone_back_lenght", "chimp_bone_lowering",
    "chimp_bone_lenght", "chimp_bone_width", "chimp_hole", "neck_thikness"
}

local function qbEntry(skin, key)
    local entry = skin[key]
    if type(entry) ~= "table" then
        return { item = 0, texture = 0 }
    end
    return { item = number(entry.item, 0), texture = number(entry.texture, 0) }
end

---A qb-clothing skin (playerskins.skin) with its playerskins.model (the ped's hash). Returns the appearance, or nil and
---a reason ("json", "model": a hash of no ped in shared/peds.lua).
function Importers.QBClothing(skin, modelHash)
    skin = decode(skin)
    if not skin then
        return nil, "json"
    end
    local model = modelFromHash(modelHash)
    if not model then
        return nil, "model"
    end
    local components = { { component_id = 0, drawable = 0, texture = 0 } }
    local hair = qbEntry(skin, "hair")
    components[#components + 1] = { component_id = 2, drawable = hair.item, texture = 0 }
    for id, key in pairs(QB_COMPONENTS) do
        local entry = qbEntry(skin, key)
        components[#components + 1] = { component_id = id, drawable = entry.item, texture = entry.texture }
    end
    table.sort(components, function(a, b) return a.component_id < b.component_id end)
    local props = {}
    for _, id in ipairs(PROP_IDS) do
        local entry = qbEntry(skin, QB_PROPS[id])
        -- qb-clothing takes props off with item 0 or -1
        local removed = entry.item == -1 or entry.item == 0
        props[#props + 1] = { prop_id = id, drawable = removed and -1 or entry.item, texture = removed and 0 or entry.texture }
    end
    local headOverlays = neutralOverlays()
    for key, name in pairs(QB_OVERLAYS) do
        local entry = qbEntry(skin, key)
        if entry.item >= 0 then
            headOverlays[name] = { style = entry.item, opacity = 1.0, color = entry.texture, secondColor = 0 }
        end
    end
    local moles = qbEntry(skin, "moles")
    if moles.item > 0 then
        headOverlays.moleAndFreckles = { style = moles.item, opacity = moles.texture / 10, color = 0, secondColor = 0 }
    end
    local faceFeatures = {}
    for i, key in ipairs(QB_FACE_FEATURES) do
        faceFeatures[FACE_FEATURES[i]] = qbEntry(skin, key).item / 10
    end
    local face, face2 = qbEntry(skin, "face"), qbEntry(skin, "face2")
    local mix = type(skin.facemix) == "table" and skin.facemix or {}
    local eyeColor = qbEntry(skin, "eye_color").item
    return {
        model = model,
        components = components,
        props = props,
        headBlend = {
            shapeFirst = face.item,
            shapeSecond = face2.item,
            shapeThird = 0,
            skinFirst = face.texture,
            skinSecond = face2.texture,
            skinThird = 0,
            shapeMix = float(mix.shapeMix),
            skinMix = float(mix.skinMix),
            thirdMix = 0.0
        },
        faceFeatures = faceFeatures,
        headOverlays = headOverlays,
        -- qb-clothing keeps the hair colour in the hair's texture and uses it for the highlight too
        hair = { style = hair.item, color = hair.texture, highlight = hair.texture, texture = 0 },
        eyeColor = eyeColor > 0 and eyeColor or 0,
        tattoos = {}
    }
end

-- Migrations: each returns { converted, skipped, failed = { "<id>: <reason>" }, write = function() ... end }

local function newReport()
    return { converted = 0, skipped = 0, failed = {}, writes = {} }
end

local MIGRATIONS = {}

MIGRATIONS["fivem-appearance"] = function()
    local report = newReport()
    if Framework.ESX() then
        -- ESX keeps fivem-appearance skins in users.skin, which illenium-appearance reads as they are: rewriting them
        -- would only drop data newer skins carry (addon collections)
        report.failed[#report.failed + 1] = "ESX: users.skin is read as it is, nothing to migrate"
        return report
    end
    if not Framework.QBLike() then
        report.failed[#report.failed + 1] = "fivem-appearance skins are migrated on qb-core / Qbox (players.skin)"
        return report
    end
    local existing = {}
    for _, row in ipairs(Database.PlayerSkins.GetAll() or {}) do
        existing[row.citizenid] = true
    end
    for _, player in ipairs(Database.Players.GetAll() or {}) do
        if player.skin and not existing[player.citizenid] then
            local appearance, reason = Importers.FivemAppearance(player.skin)
            if appearance then
                report.converted = report.converted + 1
                report.writes[#report.writes + 1] = function()
                    Database.PlayerSkins.Add(player.citizenid, appearance.model, json.encode(appearance), 1)
                    return true
                end
            else
                report.failed[#report.failed + 1] = ("%s: %s"):format(player.citizenid, reason)
            end
        else
            report.skipped = report.skipped + 1
        end
    end
    return report
end

MIGRATIONS["qb-clothing"] = function()
    local report = newReport()
    if not Framework.QBLike() then
        report.failed[#report.failed + 1] = "qb-clothing skins only exist on qb-core / Qbox"
        return report
    end
    local byCitizen, order = {}, {}
    for _, row in ipairs(Database.PlayerSkins.GetAll() or {}) do
        if not byCitizen[row.citizenid] then
            byCitizen[row.citizenid] = {}
            order[#order + 1] = row.citizenid
        end
        local rows = byCitizen[row.citizenid]
        rows[#rows + 1] = row
    end
    for _, citizenID in ipairs(order) do
        local rows, converted, failure = byCitizen[citizenID], {}, nil
        local needed = false
        for _, row in ipairs(rows) do
            if tonumber(row.model) then
                needed = true
                local appearance, reason = Importers.QBClothing(row.skin, row.model)
                if not appearance then
                    failure = ("%s (model %s): %s"):format(citizenID, tostring(row.model), reason)
                    break
                end
                converted[#converted + 1] = { model = appearance.model, skin = json.encode(appearance), active = row.active }
            else
                converted[#converted + 1] = { model = row.model, skin = row.skin, active = row.active }
            end
        end
        if failure then
            -- A character is migrated whole or not at all: its rows stay as they are
            report.failed[#report.failed + 1] = failure
        elseif needed then
            report.converted = report.converted + 1
            report.writes[#report.writes + 1] = function()
                Database.PlayerSkins.DeleteByCitizenID(citizenID)
                for _, row in ipairs(converted) do
                    Database.PlayerSkins.Add(citizenID, row.model, row.skin, tonumber(row.active) == 1 and 1 or 0)
                end
                return true
            end
        else
            report.skipped = report.skipped + 1
        end
    end
    return report
end

MIGRATIONS["skinchanger"] = function()
    local report = newReport()
    if not Framework.ESX() then
        report.failed[#report.failed + 1] = "skinchanger skins only exist on ESX"
        return report
    end
    for _, user in ipairs(Database.Users.GetAll() or {}) do
        local skin = decode(user.skin)
        -- skinchanger's flat format; illenium-appearance skins have a model
        if skin and skin.model == nil and skin.hair_1 ~= nil then
            local ok, appearance = pcall(Framework.ConvertSkinchangerSkin, skin, user.sex)
            if ok and type(appearance) == "table" then
                report.converted = report.converted + 1
                report.writes[#report.writes + 1] = function()
                    return Database.Users.UpdateSkinForUser(user.identifier, json.encode(appearance)) ~= nil
                end
            else
                report.failed[#report.failed + 1] = ("%s: %s"):format(user.identifier, tostring(appearance))
            end
        else
            report.skipped = report.skipped + 1
        end
    end
    return report
end

---Runs a migration: the report ({ converted, skipped, failed }) and, with apply, the number of skins written.
---Blocking (database).
function Importers.Migrate(source, apply)
    local migration = MIGRATIONS[source]
    if not migration then
        return
    end
    local report = migration()
    local written = 0
    if apply then
        for _, write in ipairs(report.writes) do
            local ok, stored = pcall(write)
            if ok and stored then
                written = written + 1
            else
                report.failed[#report.failed + 1] = ("write failed: %s"):format(tostring(stored))
            end
        end
    end
    report.writes = nil
    report.written = written
    return report
end

local function tell(src, title, description, notifyType)
    if src > 0 then
        lib.notify(src, { title = title, description = description, type = notifyType, position = Config.NotifyOptions.position })
    end
    print(("[illenium-appearance] %s: %s"):format(title, description))
end

lib.addCommand("migrateskins", {
    help = _L("migrate.help"),
    params = {
        { name = "source", type = "string", help = "fivem-appearance | qb-clothing | skinchanger" },
        { name = "mode", type = "string", help = _L("migrate.modeHelp"), optional = true },
    },
    restricted = "group.admin"
}, function(source, args)
    if not MIGRATIONS[args.source] then
        tell(source, _L("migrate.typeError.title"), _L("migrate.typeError.description"), "error")
        return
    end
    local apply = args.mode == "apply"
    local report = Importers.Migrate(args.source, apply)
    for _, failure in ipairs(report.failed) do
        print(("^3[illenium-appearance] %s: %s^0"):format(args.source, failure))
    end
    if apply then
        tell(source, _L("migrate.success.title"), string.format(_L("migrate.success.description"), tostring(report.written)), "success")
    else
        tell(source, _L("migrate.preview.title"), string.format(_L("migrate.preview.description"), report.converted, #report.failed, report.skipped), "inform")
    end
end)
