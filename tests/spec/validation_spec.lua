-- luacheck: ignore
-- server/validation.lua: appearance shapes and limits, the free save rules (creation, edit window, wardrobe), the paid
-- shop merges, changed pieces, tattoo resolution, ordered saves and edit windows
local Cfx = require("support.cfx")

after_each(function()
    assert.are.same({}, Cfx.takeErrors())
end)

local TORSO_KEY = "ZONE_TORSO:TAT_AR_000"
local PEDS = {
    pedConfig = {
        { peds = { "a_c_chop" } },
        { peds = { "s_m_y_cop_01" }, jobs = { police = 2 } },
    }
}

local function new(config)
    local H = Cfx.new({
        config = function(Config, H)
            Config.Peds = Cfx.deepCopy(PEDS)
            if config then
                config(Config, H)
            end
        end
    })
    H.addPlayer(1, { citizenid = "CID1" })
    return H, H.env.Validation
end

local function sanitize(V, appearance, opts)
    return V.SanitizeAppearance(appearance, opts)
end

local function freeSave(H, appearance, context)
    return H.run(H.env.Validation.ResolveFreeSave, 1, "CID1", appearance, context)
end

local function purchase(H, appearance, shopType, stored, paid)
    return H.run(H.env.Validation.ResolvePurchase, 1, appearance, shopType, stored, paid)
end

-- Slots by id: the sanitizer walks lists with pairs, whose order Lua leaves unspecified (fengari differs from PUC Lua)
local function sortedSlots(list, idKey)
    local copy = Cfx.deepCopy(list)
    table.sort(copy, function(a, b)
        return a[idKey] < b[idKey]
    end)
    return copy
end

local function tattooNames(appearance, zone)
    local names = {}
    for _, tattoo in ipairs(appearance.tattoos and appearance.tattoos[zone] or {}) do
        names[#names + 1] = tattoo.name
    end
    return names
end

describe("Validation.SanitizeAppearance", function()
    local H, V
    before_each(function()
        H, V = new()
    end)

    it("rejects a missing or malformed model", function()
        local models = { "", 5, "a b", 'x"y', string.rep("a", 65), {}, false }
        for i = 1, #models do
            local appearance = Cfx.appearance({ model = models[i] })
            local result, err = sanitize(V, appearance)
            assert.is_nil(result)
            assert.are.equal("invalid_appearance", err)
        end
        local appearance = Cfx.appearance()
        appearance.model = nil
        assert.are.same({ nil, "invalid_appearance" }, { sanitize(V, appearance) })
    end)

    it("rejects missing components / props and sections of the wrong type", function()
        local cases = {
            { components = false },
            { props = "x" },
            { headBlend = "x" },
            { faceFeatures = 1 },
            { headOverlays = true },
            { hair = 1 },
            { tattoos = 5 },
        }
        for _, case in ipairs(cases) do
            local appearance = Cfx.appearance()
            for key, value in pairs(case) do
                appearance[key] = value
            end
            assert.are.same({ nil, "invalid_appearance" }, { sanitize(V, appearance) })
        end
        local missing = Cfx.appearance()
        missing.components = nil
        assert.are.same({ nil, "invalid_appearance" }, { sanitize(V, missing) })
        assert.are.same({ nil, "invalid_appearance" }, { sanitize(V, "appearance") })
    end)

    it("accepts a partial appearance without model or sections", function()
        local result = sanitize(V, { props = { { prop_id = 0, drawable = 4, texture = 1 } } }, { partial = true })
        assert.are.same({ props = { { prop_id = 0, drawable = 4, texture = 1 } } }, result)
    end)

    it("keeps only known sections and fields and never mutates the input", function()
        local appearance = Cfx.appearance()
        appearance.evil = { payload = true }
        appearance.components[1].injected = "DROP TABLE"
        appearance.headBlend.extra = 1
        local before = Cfx.deepCopy(appearance)
        local result = sanitize(V, appearance)
        assert.are.same(before, appearance)
        assert.is_nil(result.evil)
        assert.is_nil(result.components[1].injected)
        assert.is_nil(result.headBlend.extra)
        assert.are.equal("mp_m_freemode_01", result.model)
        assert.are.equal(12, #result.components)
        assert.are.equal(5, #result.props)
    end)

    it("drops unusable component and prop entries and defaults the texture", function()
        local appearance = Cfx.appearance()
        appearance.components = {
            { component_id = 0, drawable = 1 },
            { component_id = 0, drawable = 2 }, -- duplicate id: the first one wins
            { component_id = 12, drawable = 1 },
            { component_id = -1, drawable = 1 },
            { component_id = "3", drawable = "4", texture = "1" },
            { component_id = 4, drawable = -1 }, -- components cannot be empty
            { component_id = 5, drawable = 1.5 },
            { component_id = 6, drawable = {} }, -- tables would expand inside SQL parameters
            { component_id = 7, drawable = 70000 },
            { component_id = 8, drawable = 3, texture = {} },
            "garbage",
        }
        appearance.props = {
            { prop_id = 0, drawable = -1 },
            { prop_id = 3, drawable = 1 },
            { prop_id = 1, drawable = 5, texture = 2 },
            { prop_id = 6, drawable = -2 },
        }
        local result = sanitize(V, appearance)
        local components = sortedSlots(result.components, "component_id")
        -- one entry per id; which duplicate wins follows the list order
        assert.are.equal(3, #components)
        assert.are.equal(0, components[1].component_id)
        assert.are.same({ component_id = 3, drawable = 4, texture = 1 }, components[2])
        assert.are.same({ component_id = 8, drawable = 3, texture = 0 }, components[3])
        assert.are.same({
            { prop_id = 0, drawable = -1, texture = 0 },
            { prop_id = 1, drawable = 5, texture = 2 },
        }, sortedSlots(result.props, "prop_id"))
    end)

    it("keeps a valid addon collection reference and drops an invalid one", function()
        local appearance = Cfx.appearance()
        appearance.components = {
            { component_id = 11, drawable = 300, texture = 0, collection = "mp_m_addon", localIndex = 4, collectionDrawable = 300 },
            { component_id = 4, drawable = 5, texture = 0, collection = 'bad"name', localIndex = 1, collectionDrawable = 5 },
            { component_id = 6, drawable = 5, texture = 0, collection = "x", localIndex = -1, collectionDrawable = 5 },
            { component_id = 7, drawable = 2, texture = 0, collection = "", localIndex = 2, collectionDrawable = 2 },
        }
        local result = sanitize(V, appearance)
        assert.are.same({
            { component_id = 4, drawable = 5, texture = 0 },
            { component_id = 6, drawable = 5, texture = 0 },
            { component_id = 7, drawable = 2, texture = 0, collection = "", localIndex = 2, collectionDrawable = 2 },
            { component_id = 11, drawable = 300, texture = 0, collection = "mp_m_addon", localIndex = 4, collectionDrawable = 300 },
        }, sortedSlots(result.components, "component_id"))
    end)

    it("clamps and rounds face values; unusable numbers become 0", function()
        local appearance = Cfx.appearance({
            headBlend = { shapeFirst = 21, shapeSecond = 0 / 0, skinFirst = "x", shapeMix = 1.7, skinMix = -0.3, thirdMix = 0.123456 },
            faceFeatures = { noseWidth = -2, chinHole = 0.555, unknownFeature = 1 },
            headOverlays = {
                beard = { style = 3, opacity = 2, color = 5 },
                evilOverlay = { style = 1, opacity = 1 },
                blush = "x",
                ageing = { style = "bad" },
            },
            eyeColor = 32,
            hair = { style = 5, color = "x" },
        })
        local result = sanitize(V, appearance)
        assert.are.same({ shapeFirst = 21, shapeSecond = 0, shapeThird = 0, skinFirst = 0, skinSecond = 0, skinThird = 0, shapeMix = 1, skinMix = 0, thirdMix = 0.12 }, result.headBlend)
        assert.are.equal(-1, result.faceFeatures.noseWidth)
        assert.are.equal(0.56, result.faceFeatures.chinHole)
        assert.are.equal(0, result.faceFeatures.neckThickness)
        assert.is_nil(result.faceFeatures.unknownFeature)
        assert.are.same({ beard = { style = 3, opacity = 1, color = 5 } }, result.headOverlays)
        assert.is_nil(result.eyeColor)
        assert.are.same({ style = 5, texture = 0, color = 0, highlight = 0 }, result.hair)
    end)

    it("bounds the eye colour to 0-31 and treats hair without a style as absent", function()
        assert.are.equal(31, sanitize(V, Cfx.appearance({ eyeColor = 31 })).eyeColor)
        assert.are.equal(5, sanitize(V, Cfx.appearance({ eyeColor = "5" })).eyeColor)
        assert.is_nil(sanitize(V, Cfx.appearance({ eyeColor = -1 })).eyeColor)
        assert.is_nil(sanitize(V, Cfx.appearance({ hair = { color = 3 } })).hair)
    end)

    it("rebuilds known tattoos from Config.Tattoos and keeps other resources' complete tattoos", function()
        local appearance = Cfx.appearance({
            tattoos = {
                ZONE_TORSO = {
                    { name = "TAT_AR_000", zone = "ZONE_TORSO", hashMale = "FAKE", hashFemale = "FAKE", collection = "evil", label = "x", opacity = 0.7 },
                    { name = "TAT_AR_000" }, -- duplicate
                    { name = "custom", zone = "ZONE_TORSO", collection = "mycoll", hashMale = "m", hashFemale = "f", label = "Custom" },
                    { name = "incomplete", hashMale = "m" },
                },
                ['bad"zone'] = { { name = "TAT_AR_001" } },
                ZONE_HEAD = { { name = "TAT_AR_001", zone = "ZONE_TORSO" } }, -- the entry's own zone wins
            }
        })
        local result = sanitize(V, appearance)
        local byName = {}
        for _, tattoo in ipairs(result.tattoos.ZONE_TORSO) do
            byName[tattoo.name] = tattoo
        end
        assert.are.same({
            TAT_AR_000 = { name = "TAT_AR_000", label = "Turbulence", hashMale = "MP_Airraces_Tattoo_000_M", hashFemale = "MP_Airraces_Tattoo_000_F", zone = "ZONE_TORSO", collection = "mpairraces_overlays", opacity = 0.7 },
            custom = { name = "custom", label = "Custom", hashMale = "m", hashFemale = "f", zone = "ZONE_TORSO", collection = "mycoll" },
            TAT_AR_001 = { name = "TAT_AR_001", label = "Pilot Skull", hashMale = "MP_Airraces_Tattoo_001_M", hashFemale = "MP_Airraces_Tattoo_001_F", zone = "ZONE_TORSO", collection = "mpairraces_overlays" },
        }, byName)
        assert.are.equal(3, #result.tattoos.ZONE_TORSO)
        assert.is_nil(result.tattoos['bad"zone'])
        assert.are.same({}, result.tattoos.ZONE_HEAD)
    end)

    it("refuses an appearance over 60000 bytes of JSON", function()
        local list = {}
        for i = 1, 400 do
            list[i] = { name = "custom" .. i, zone = "ZONE_TORSO", collection = "collection_" .. i, hashMale = string.rep("m", 60), hashFemale = string.rep("f", 60), label = string.rep("l", 100) }
        end
        assert.are.same({ nil, "too_large" }, { sanitize(V, Cfx.appearance({ tattoos = { ZONE_TORSO = list } })) })
    end)
end)

describe("Validation.GetChangedPieces", function()
    local V
    before_each(function()
        local _
        _, V = new()
    end)

    it("lists nothing for identical clothes", function()
        assert.are.same({}, V.GetChangedPieces(Cfx.appearance(), Cfx.appearance()))
    end)

    it("ignores the freemode head and hair and lists changed components and props", function()
        local before = Cfx.appearance()
        local after = Cfx.with(Cfx.with(Cfx.with(Cfx.with(before, "component", 0, 4), "component", 2, 9), "component", 11, 20, 1), "prop", 0, 5)
        local changes = V.GetChangedPieces(before, after)
        assert.are.equal(2, #changes)
        assert.are.same({ kind = "component", id = 11, previous = Cfx.slot(before, "component", 11), current = Cfx.slot(after, "component", 11) }, changes[1])
        assert.are.same({ kind = "prop", id = 0, previous = Cfx.slot(before, "prop", 0), current = Cfx.slot(after, "prop", 0) }, changes[2])
    end)

    it("counts the head of a non-freemode ped, texture and collection changes", function()
        local before = Cfx.appearance({ model = "a_c_chop" })
        local after = Cfx.with(before, "component", 0, 1)
        assert.are.equal(1, #V.GetChangedPieces(before, after))
        local textured = Cfx.with(Cfx.appearance(), "component", 4, 0, 3)
        assert.are.equal(4, V.GetChangedPieces(Cfx.appearance(), textured)[1].id)
        local addon = Cfx.deepCopy(Cfx.appearance())
        local slot = Cfx.slot(addon, "component", 6)
        slot.collection, slot.localIndex = "addon", 0
        assert.are.equal(6, V.GetChangedPieces(Cfx.appearance(), addon)[1].id)
    end)

    it("lists every clothing slot against nothing", function()
        assert.are.equal(15, #V.GetChangedPieces(nil, Cfx.appearance()))
    end)
end)

describe("Validation.ResolveFreeSave", function()
    describe("character creation", function()
        it("keeps the whole submitted look for a character without a stored appearance", function()
            local H = new()
            local submitted = Cfx.appearance({ eyeColor = 7, headBlend = { shapeFirst = 3, shapeMix = 0.2 } })
            local result, err, diverged = freeSave(H, submitted, { stored = nil })
            assert.is_nil(err)
            assert.are.equal(7, result.eyeColor)
            assert.are.equal(3, result.headBlend.shapeFirst)
            assert.is_false(diverged)
            -- ESX may store '{}' for new characters
            assert.are.equal(7, freeSave(H, submitted, { stored = {} }).eyeColor)
        end)

        it("refuses a ped when NewCharacterSections.Ped is off", function()
            local H = new(function(Config)
                Config.NewCharacterSections.Ped = false
            end)
            assert.are.same({ nil, "model_not_allowed" }, { freeSave(H, Cfx.appearance({ model = "a_c_chop" }), {}) })
            assert.is_table(freeSave(H, Cfx.appearance({ model = "mp_f_freemode_01" }), {}))
        end)

        it("allows Config.Peds peds by their gates", function()
            local H = new()
            assert.are.equal("a_c_chop", freeSave(H, Cfx.appearance({ model = "a_c_chop" }), {}).model)
            assert.are.same({ nil, "model_not_allowed" }, { freeSave(H, Cfx.appearance({ model = "s_m_y_cop_01" }), {}) })
            assert.are.same({ nil, "model_not_allowed" }, { freeSave(H, Cfx.appearance({ model = "u_m_m_unlisted" }), {}) })
            H.players[1].job = { name = "police", grade = 1 }
            assert.are.same({ nil, "model_not_allowed" }, { freeSave(H, Cfx.appearance({ model = "s_m_y_cop_01" }), {}) })
            H.players[1].job = { name = "police", grade = 2 }
            assert.are.equal("s_m_y_cop_01", freeSave(H, Cfx.appearance({ model = "s_m_y_cop_01" }), {}).model)
        end)

        it("keeps only paid tattoos with ChargePerTattoo and rebuilds them from Config.Tattoos", function()
            local H = new()
            local submitted = Cfx.appearance({ tattoos = Cfx.tattoos(H, { "TAT_AR_000", "TAT_AR_001" }) })
            submitted.tattoos.ZONE_TORSO[1].hashMale = "EVIL"
            local result, _, diverged = freeSave(H, submitted, { paidTattoos = { [TORSO_KEY] = 100 } })
            assert.are.same({ "TAT_AR_000" }, tattooNames(result, "ZONE_TORSO"))
            assert.are.equal("MP_Airraces_Tattoo_000_M", result.tattoos.ZONE_TORSO[1].hashMale)
            assert.is_true(diverged)
        end)

        it("keeps any Config.Tattoos entry when tattoos are free in creation, never unknown ones", function()
            local H = new(function(Config)
                Config.ChargePerTattoo = false
            end)
            local submitted = Cfx.appearance({ tattoos = Cfx.tattoos(H, { "TAT_AR_000", "TAT_AR_001" }) })
            table.insert(submitted.tattoos.ZONE_TORSO, { name = "custom", zone = "ZONE_TORSO", collection = "c", hashMale = "m", hashFemale = "f" })
            local result, _, diverged = freeSave(H, submitted, {})
            assert.are.same({ "TAT_AR_000", "TAT_AR_001" }, tattooNames(result, "ZONE_TORSO"))
            assert.is_true(diverged)

            local closed = new(function(Config)
                Config.ChargePerTattoo = false
                Config.NewCharacterSections.Tattoos = false
            end)
            assert.are.same({}, tattooNames(freeSave(closed, Cfx.appearance({ tattoos = Cfx.tattoos(closed, { "TAT_AR_000" }) }), {}), "ZONE_TORSO"))
        end)

        it("rejects a malformed appearance", function()
            local H = new()
            assert.are.same({ nil, "invalid_appearance" }, { freeSave(H, { model = "mp_m_freemode_01" }, {}) })
        end)
    end)

    describe("edit window (ped menu)", function()
        local stored
        before_each(function()
            stored = Cfx.appearance({ components = { [11] = 5 }, eyeColor = 2 })
        end)

        it("keeps face, hair and an allowed model", function()
            local H = new()
            local submitted = Cfx.appearance({ eyeColor = 9, hair = { style = 20, texture = 0, color = 3, highlight = 1 } })
            local result, _, diverged = freeSave(H, submitted, { stored = stored, editWindow = true })
            assert.are.equal(9, result.eyeColor)
            assert.are.equal(20, result.hair.style)
            assert.is_false(diverged)
            assert.are.equal("a_c_chop", freeSave(H, Cfx.appearance({ model = "a_c_chop" }), { stored = stored, editWindow = true }).model)
            assert.are.same({ nil, "model_not_allowed" }, { freeSave(H, Cfx.appearance({ model = "s_m_y_cop_01" }), { stored = stored, editWindow = true }) })
        end)

        it("keeps owned tattoos from the stored copy, including other resources' tattoos", function()
            local H = new()
            stored.tattoos = Cfx.tattoos(H, { "TAT_AR_000" })
            table.insert(stored.tattoos.ZONE_TORSO, { name = "custom", zone = "ZONE_TORSO", collection = "c", hashMale = "m", hashFemale = "f", label = "Custom" })
            local submitted = Cfx.appearance({ tattoos = Cfx.deepCopy(stored.tattoos) })
            submitted.tattoos.ZONE_TORSO[2].hashMale = "EVIL"
            table.insert(submitted.tattoos.ZONE_TORSO, (Cfx.tattoo(H, "TAT_AR_001")))
            local result, _, diverged = freeSave(H, submitted, { stored = stored, editWindow = true })
            assert.are.same({ "TAT_AR_000", "custom" }, tattooNames(result, "ZONE_TORSO"))
            assert.are.equal("m", result.tattoos.ZONE_TORSO[2].hashMale)
            assert.is_true(diverged)
        end)

        it("leaves the stored tattoos untouched with RCoreTattoosCompatibility", function()
            local H = new(function(Config)
                Config.RCoreTattoosCompatibility = true
            end)
            stored.tattoos = { ZONE_HEAD = { { name = "rcore_tattoo" } } }
            local result, _, diverged = freeSave(H, Cfx.appearance({ tattoos = Cfx.tattoos(H, { "TAT_AR_000" }) }), { stored = stored, editWindow = true })
            assert.are.same(stored.tattoos, result.tattoos)
            assert.is_false(diverged)
        end)
    end)

    describe("wardrobe (no window)", function()
        local H, stored
        before_each(function()
            H = new()
            stored = Cfx.appearance({ components = { [0] = 4, [2] = 9, [11] = 5 }, eyeColor = 2, tattoos = Cfx.tattoos(H, { "TAT_AR_000" }) })
        end)

        it("takes only the clothes: components except head and hair, and props", function()
            local submitted = Cfx.appearance({
                components = { [0] = 1, [2] = 1, [4] = 7, [11] = 20 },
                props = { [0] = 3 },
                eyeColor = 30,
                headBlend = { shapeFirst = 40 },
                hair = { style = 40, texture = 0, color = 0, highlight = 0 },
                tattoos = Cfx.tattoos(H, { "TAT_AR_000", "TAT_AR_001" }),
            })
            local result, err, diverged = freeSave(H, submitted, { stored = stored })
            assert.is_nil(err)
            assert.are.equal(4, Cfx.slot(result, "component", 0).drawable)
            assert.are.equal(9, Cfx.slot(result, "component", 2).drawable)
            assert.are.equal(7, Cfx.slot(result, "component", 4).drawable)
            assert.are.equal(20, Cfx.slot(result, "component", 11).drawable)
            assert.are.equal(3, Cfx.slot(result, "prop", 0).drawable)
            assert.are.equal(2, result.eyeColor)
            assert.are.same(stored.headBlend, result.headBlend)
            assert.are.same(stored.hair, result.hair)
            assert.are.same({ "TAT_AR_000" }, tattooNames(result, "ZONE_TORSO"))
            assert.is_true(diverged)
        end)

        it("does not report a divergence for a clothes-only change or client rounding", function()
            local submitted = Cfx.deepCopy(stored)
            submitted = Cfx.with(submitted, "component", 11, 21)
            submitted.headBlend.shapeMix = stored.headBlend.shapeMix + 0.009
            submitted.headOverlays.beard.opacity = 0.05
            local _, _, diverged = freeSave(H, submitted, { stored = stored })
            assert.is_false(diverged)
            submitted.faceFeatures.noseWidth = 0.02
            local _, _, divergedFace = freeSave(H, submitted, { stored = stored })
            assert.is_true(divergedFace)
        end)

        it("refuses another model unless the character has its own saved look for it", function()
            assert.are.same({ nil, "model_not_allowed" }, { freeSave(H, Cfx.appearance({ model = "a_c_chop" }), { stored = stored }) })
            local female = Cfx.appearance({ model = "mp_f_freemode_01", eyeColor = 12, components = { [11] = 3 } })
            H.setAppearance("CID1", female)
            H.setAppearance("CID1", stored)
            local result = freeSave(H, Cfx.appearance({ model = "mp_f_freemode_01", eyeColor = 1, components = { [11] = 8 } }), { stored = stored })
            assert.are.equal("mp_f_freemode_01", result.model)
            assert.are.equal(12, result.eyeColor)
            assert.are.equal(8, Cfx.slot(result, "component", 11).drawable)
        end)

        it("takes hair and makeup only from the character's saved outfits (OutfitsIncludeHairAndMakeup)", function()
            local O = new(function(Config)
                Config.OutfitsIncludeHairAndMakeup = true
            end)
            local outfitHair = { style = 12, texture = 1, color = 4, highlight = 4 }
            local outfits = { { model = "mp_m_freemode_01", hair = outfitHair, headOverlays = { beard = { style = 6, opacity = 0.8, color = 1, secondColor = 1 } } } }
            local submitted = Cfx.with(Cfx.deepCopy(stored), "component", 2, 12, 1)
            submitted.hair = Cfx.deepCopy(outfitHair)
            submitted.headOverlays.beard = { style = 6, opacity = 0.8, color = 1, secondColor = 1 }
            submitted.headOverlays.ageing = { style = 3, opacity = 1, color = 0, secondColor = 0 }
            local result, _, diverged = freeSave(O, submitted, { stored = stored, outfits = outfits })
            assert.are.same(outfitHair, result.hair)
            assert.are.equal(12, Cfx.slot(result, "component", 2).drawable)
            assert.are.equal(6, result.headOverlays.beard.style)
            assert.are.equal(0, result.headOverlays.ageing.style)
            assert.is_true(diverged)

            submitted.hair = { style = 13, texture = 0, color = 0, highlight = 0 }
            local refused = freeSave(O, submitted, { stored = stored, outfits = outfits })
            assert.are.same(stored.hair, refused.hair)
            assert.are.equal(9, Cfx.slot(refused, "component", 2).drawable)
        end)
    end)
end)

describe("Validation.ResolvePurchase", function()
    local H, stored
    before_each(function()
        H = new()
        stored = Cfx.appearance({ components = { [0] = 4, [2] = 9, [11] = 5 }, eyeColor = 2, tattoos = Cfx.tattoos(H, { "TAT_AR_000" }) })
    end)

    it("refuses an unknown shop type", function()
        assert.are.same({ nil, "invalid_shop" }, { purchase(H, Cfx.appearance(), "pawnshop", stored) })
    end)

    it("clothing: takes clothes only, ignores face edits without flagging them", function()
        local submitted = Cfx.with(Cfx.with(Cfx.with(Cfx.deepCopy(stored), "component", 11, 20), "component", 0, 1), "prop", 0, 3)
        submitted.headBlend.shapeFirst = 30
        local result, err, diverged = purchase(H, submitted, "clothing", stored)
        assert.is_nil(err)
        assert.are.equal(20, Cfx.slot(result, "component", 11).drawable)
        assert.are.equal(4, Cfx.slot(result, "component", 0).drawable)
        assert.are.equal(3, Cfx.slot(result, "prop", 0).drawable)
        assert.are.same(stored.headBlend, result.headBlend)
        assert.is_false(diverged)
    end)

    it("clothing: another model only with EnablePedsInClothingShops and an allowed ped", function()
        assert.are.same({ nil, "model_not_allowed" }, { purchase(H, Cfx.appearance({ model = "a_c_chop" }), "clothing", stored) })
        local P = new(function(Config)
            Config.EnablePedsInClothingShops = true
        end)
        local chop = Cfx.appearance({ model = "a_c_chop", components = { [0] = 2 } })
        local result = purchase(P, chop, "clothing", stored)
        assert.are.equal("a_c_chop", result.model)
        assert.are.equal(2, Cfx.slot(result, "component", 0).drawable)
        assert.are.same({ nil, "model_not_allowed" }, { purchase(P, Cfx.appearance({ model = "s_m_y_cop_01" }), "clothing", stored) })
    end)

    it("barber: hair, component 2, every overlay and eye colour; nothing else", function()
        local submitted = Cfx.with(Cfx.with(Cfx.deepCopy(stored), "component", 2, 15), "component", 11, 30)
        submitted.hair = { style = 15, texture = 0, color = 5, highlight = 2 }
        submitted.headOverlays.ageing = { style = 2, opacity = 0.5, color = 0, secondColor = 0 }
        submitted.eyeColor = 8
        submitted.headBlend.shapeFirst = 30
        local result, _, diverged = purchase(H, submitted, "barber", stored)
        assert.are.equal(15, result.hair.style)
        assert.are.equal(15, Cfx.slot(result, "component", 2).drawable)
        assert.are.equal(5, Cfx.slot(result, "component", 11).drawable)
        assert.are.equal(2, result.headOverlays.ageing.style)
        assert.are.equal(8, result.eyeColor)
        assert.are.same(stored.headBlend, result.headBlend)
        assert.is_false(diverged)
    end)

    it("barber / surgeon / tattoo: refuse a model other than the stored freemode one", function()
        for _, shop in ipairs({ "barber", "surgeon", "tattoo" }) do
            assert.are.same({ nil, "model_not_allowed" }, { purchase(H, Cfx.appearance({ model = "mp_f_freemode_01" }), shop, stored) })
            local ped = Cfx.appearance({ model = "a_c_chop" })
            assert.are.same({ nil, "model_not_allowed" }, { purchase(H, ped, shop, ped) })
        end
    end)

    it("surgeon: head blend and face features only", function()
        local submitted = Cfx.deepCopy(stored)
        submitted.headBlend.shapeFirst = 30
        submitted.faceFeatures.noseWidth = 0.5
        submitted.hair.style = 33
        local result, _, diverged = purchase(H, submitted, "surgeon", stored)
        assert.are.equal(30, result.headBlend.shapeFirst)
        assert.are.equal(0.5, result.faceFeatures.noseWidth)
        assert.are.equal(stored.hair.style, result.hair.style)
        assert.is_false(diverged)
    end)

    it("tattoo: owned and paid tattoos kept, unpaid ones dropped and flagged", function()
        local submitted = Cfx.deepCopy(stored)
        submitted.tattoos = Cfx.tattoos(H, { "TAT_AR_000", "TAT_AR_001", "TAT_AR_002" })
        local result, _, diverged = purchase(H, submitted, "tattoo", stored, { ["ZONE_TORSO:TAT_AR_001"] = 100 })
        local names = tattooNames(result, "ZONE_TORSO")
        table.sort(names)
        assert.are.same({ "TAT_AR_000", "TAT_AR_001" }, names)
        assert.is_true(diverged)
        assert.are.same(stored.components, result.components)
    end)

    it("tattoo: a flat-price shop keeps any Config.Tattoos entry", function()
        local F = new(function(Config)
            Config.ChargePerTattoo = false
        end)
        local submitted = Cfx.deepCopy(stored)
        submitted.tattoos = Cfx.tattoos(F, { "TAT_AR_000", "TAT_AR_001" })
        local result, _, diverged = purchase(F, submitted, "tattoo", stored)
        assert.are.equal(2, #result.tattoos.ZONE_TORSO)
        assert.is_false(diverged)
    end)

    it("resolves a character without a stored appearance with the creation rules", function()
        local submitted = Cfx.appearance({ eyeColor = 11, components = { [11] = 40 } })
        local result, _, diverged = purchase(H, submitted, "barber", nil)
        assert.are.equal(11, result.eyeColor)
        assert.are.equal(40, Cfx.slot(result, "component", 11).drawable)
        assert.is_false(diverged)
    end)
end)

describe("Validation.RunInOrder", function()
    local H, V
    before_each(function()
        H, V = new()
    end)

    it("runs calls for one key one after the other, other keys in parallel", function()
        local gate, log = H.gate(), {}
        local first = H.spawn(V.RunInOrder, "CID1", function()
            gate.wait()
            log[#log + 1] = "first"
            return "a", "b"
        end)
        local second = H.spawn(V.RunInOrder, "CID1", function()
            log[#log + 1] = "second"
        end)
        local other = H.spawn(V.RunInOrder, "CID2", function()
            log[#log + 1] = "other"
        end)
        H.settle()
        assert.are.same({ "other" }, log)
        gate.open()
        assert.are.same({ "other", "first", "second" }, log)
        assert.are.same({ "a", "b" }, { H.result(first) })
        H.result(second)
        H.result(other)
    end)

    it("rethrows an error and releases the queue", function()
        local failing = H.spawn(V.RunInOrder, "CID1", function()
            error("boom", 0)
        end)
        assert.has_error(function()
            H.result(failing)
        end)
        Cfx.takeErrors()
        assert.are.equal(7, H.run(V.RunInOrder, "CID1", function()
            return 7
        end))
    end)
end)

describe("Validation edit windows", function()
    local H, V
    before_each(function()
        H, V = new()
    end)

    it("open once for the same character", function()
        assert.is_true(V.GrantEditWindow(1, 60))
        assert.is_true(V.ConsumeEditWindow(1, "CID1"))
        assert.is_false(V.ConsumeEditWindow(1, "CID1"))
    end)

    it("expire after the given seconds", function()
        V.GrantEditWindow(1, 10)
        H.advance(10001)
        assert.is_false(V.ConsumeEditWindow(1, "CID1"))
    end)

    it("do not carry over to another character or past a disconnect", function()
        V.GrantEditWindow(1, 60)
        assert.is_false(V.ConsumeEditWindow(1, "CID2"))
        V.GrantEditWindow(1, 60)
        H.emit("playerDropped", 1, "quit")
        assert.is_false(V.ConsumeEditWindow(1, "CID1"))
    end)

    it("need a loaded character", function()
        H.players[1].loaded = false
        assert.is_false(V.GrantEditWindow(1, 60))
    end)
end)
