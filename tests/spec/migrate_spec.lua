-- luacheck: ignore
-- server/migrate.lua: skin importers from qb-clothing and fivem-appearance, and /migrateskins (preview, apply, whole
-- characters or nothing)
local Cfx = require("support.cfx")

after_each(function()
    assert.are.same({}, Cfx.takeErrors())
end)

local function qbSkin(overrides)
    local skin = {
        face = { item = 21, texture = 3 }, face2 = { item = 4, texture = 7 }, facemix = { shapeMix = 0.3, skinMix = 0.8 },
        hair = { item = 12, texture = 5 }, pants = { item = 24, texture = 1 }, arms = { item = 19, texture = 0 },
        ["t-shirt"] = { item = 15, texture = 0 }, torso2 = { item = 55, texture = 2 }, vest = { item = 0, texture = 0 },
        shoes = { item = 51, texture = 0 }, mask = { item = 0, texture = 0 }, decals = { item = 0, texture = 0 },
        accessory = { item = 0, texture = 0 }, bag = { item = 0, texture = 0 },
        hat = { item = -1, texture = 0 }, glass = { item = 5, texture = 1 }, ear = { item = 0, texture = 0 },
        watch = { item = 0, texture = 0 }, bracelet = { item = 0, texture = 0 },
        eyebrows = { item = 3, texture = 1 }, beard = { item = -1, texture = 0 }, blush = { item = -1, texture = 0 },
        lipstick = { item = -1, texture = 0 }, makeup = { item = -1, texture = 0 }, ageing = { item = -1, texture = 0 },
        moles = { item = 2, texture = 5 }, eye_color = { item = 4, texture = 0 },
        nose_0 = { item = 5, texture = 0 }, neck_thikness = { item = -3, texture = 0 },
    }
    for key, value in pairs(overrides or {}) do
        skin[key] = value
    end
    return skin
end

local function slot(appearance, kind, id)
    return Cfx.slot(appearance, kind, id)
end

describe("Importers.QBClothing", function()
    local H = Cfx.new()
    local Importers = H.env.Importers
    local maleHash = tostring(H.env.GetHashKey("mp_m_freemode_01"))

    it("converts qb-clothing's items, face, hair and overlays to an appearance", function()
        local appearance = Importers.QBClothing(Cfx.json.encode(qbSkin()), maleHash)
        assert.are.equal("mp_m_freemode_01", appearance.model)
        assert.are.equal(24, slot(appearance, "component", 4).drawable)
        assert.are.equal(1, slot(appearance, "component", 4).texture)
        assert.are.equal(55, slot(appearance, "component", 11).drawable)
        assert.are.equal(12, slot(appearance, "component", 2).drawable)
        assert.are.equal(-1, slot(appearance, "prop", 0).drawable)
        assert.are.equal(5, slot(appearance, "prop", 1).drawable)
        assert.are.equal(-1, slot(appearance, "prop", 2).drawable)
        assert.are.same({ style = 12, color = 5, highlight = 5, texture = 0 }, appearance.hair)
        assert.are.equal(21, appearance.headBlend.shapeFirst)
        assert.are.equal(4, appearance.headBlend.shapeSecond)
        assert.are.equal(7, appearance.headBlend.skinSecond)
        assert.are.equal(0.8, appearance.headBlend.skinMix)
        assert.are.same({ style = 3, opacity = 1.0, color = 1, secondColor = 0 }, appearance.headOverlays.eyebrows)
        assert.are.equal(0, appearance.headOverlays.beard.opacity)
        assert.are.equal(0.5, appearance.headOverlays.moleAndFreckles.opacity)
        assert.are.equal(0.5, appearance.faceFeatures.noseWidth)
        assert.are.equal(-0.3, appearance.faceFeatures.neckThickness)
        assert.are.equal(4, appearance.eyeColor)
    end)

    it("defaults skins saved before face2 / facemix and refuses unknown models and broken JSON", function()
        local skin = qbSkin()
        skin.face2, skin.facemix = nil, nil
        local appearance = Importers.QBClothing(skin, maleHash)
        assert.are.equal(0, appearance.headBlend.shapeSecond)
        assert.are.equal(0, appearance.headBlend.shapeMix)
        assert.are.same({ nil, "model" }, { Importers.QBClothing(skin, "12345") })
        assert.are.same({ nil, "json" }, { Importers.QBClothing("{", maleHash) })
    end)
end)

describe("Importers.FivemAppearance", function()
    it("fills the sections illenium-appearance expects and keeps the rest", function()
        local H = Cfx.new()
        local appearance = H.env.Importers.FivemAppearance(Cfx.json.encode({
            model = "mp_f_freemode_01",
            components = { { component_id = 11, drawable = 7, texture = 2 } },
            props = { { prop_id = 0, drawable = 4, texture = 0 } },
            headOverlays = { beard = { style = 2, opacity = 0.7, color = 3 } },
            hair = { style = 9, color = 2, highlight = 1 },
            eyeColor = 3,
        }))
        assert.are.equal("mp_f_freemode_01", appearance.model)
        assert.are.equal(7, slot(appearance, "component", 11).drawable)
        assert.are.same({ style = 2, opacity = 0.7, color = 3, secondColor = 0 }, appearance.headOverlays.beard)
        assert.are.equal(0, appearance.headOverlays.lipstick.style)
        assert.are.equal(0, appearance.hair.texture)
        assert.are.equal(0, appearance.faceFeatures.chinHole)
        assert.are.same({}, appearance.tattoos)
        assert.are.same({ nil, "model" }, { H.env.Importers.FivemAppearance({ components = {} }) })
    end)
end)

describe("/migrateskins", function()
    local function newWithRows()
        local H = Cfx.new()
        H.addPlayer(1, { citizenid = "ADMIN" })
        local maleHash = tostring(H.env.GetHashKey("mp_m_freemode_01"))
        local rows = H.dbTable("playerskins")
        rows[#rows + 1] = { id = 1, citizenid = "QB1", model = maleHash, skin = Cfx.json.encode(qbSkin()), active = 1 }
        rows[#rows + 1] = { id = 2, citizenid = "QB2", model = maleHash, skin = Cfx.json.encode(qbSkin()), active = 1 }
        rows[#rows + 1] = { id = 3, citizenid = "QB2", model = "999", skin = "{}", active = 0 }
        rows[#rows + 1] = { id = 4, citizenid = "DONE", model = "mp_m_freemode_01", skin = Cfx.json.encode(Cfx.appearance({})), active = 1 }
        return H
    end

    it("previews qb-clothing skins without writing anything", function()
        local H = newWithRows()
        H.command("migrateskins", 1, { source = "qb-clothing" })
        assert.are.equal(4, #H.dbTable("playerskins"))
        local notes = H.notified(1, "inform")
        assert.are.equal(1, #notes)
        assert.are.equal(string.format(H.env._L("migrate.preview.description"), 1, 1, 1), notes[1].description)
    end)

    it("converts whole characters with apply and leaves characters with an unknown model alone", function()
        local H = newWithRows()
        H.command("migrateskins", 1, { source = "qb-clothing", mode = "apply" })
        local qb1 = H.getAppearance("QB1")
        assert.are.equal("mp_m_freemode_01", qb1.model)
        assert.are.equal(55, slot(qb1, "component", 11).drawable)
        local qb2Models = {}
        for _, row in ipairs(H.dbTable("playerskins")) do
            if row.citizenid == "QB2" then
                qb2Models[#qb2Models + 1] = row.model
            end
        end
        table.sort(qb2Models)
        assert.are.same({ tostring(H.env.GetHashKey("mp_m_freemode_01")), "999" }, qb2Models)
        assert.are.equal("mp_m_freemode_01", H.getAppearance("DONE").model)
        assert.are.equal(1, #H.notified(1, "success"))
    end)

    it("moves fivem-appearance skins from players.skin for characters without a playerskins row", function()
        local H = newWithRows()
        local players = H.dbTable("players")
        players[#players + 1] = { id = 1, citizenid = "FA1", skin = Cfx.json.encode({ model = "mp_f_freemode_01", components = {}, props = {} }) }
        players[#players + 1] = { id = 2, citizenid = "DONE", skin = Cfx.json.encode({ model = "mp_f_freemode_01" }) }
        H.command("migrateskins", 1, { source = "fivem-appearance", mode = "apply" })
        assert.are.equal("mp_f_freemode_01", H.getAppearance("FA1").model)
        assert.are.equal("mp_m_freemode_01", H.getAppearance("DONE").model)
    end)

    it("refuses unknown sources", function()
        local H = newWithRows()
        H.command("migrateskins", 1, { source = "rcore_clothing", mode = "apply" })
        assert.are.equal(1, H.notifiedKey(1, "migrate.typeError"))
        assert.are.equal(4, #H.dbTable("playerskins"))
    end)
end)
