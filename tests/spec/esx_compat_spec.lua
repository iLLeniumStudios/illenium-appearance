-- luacheck: ignore
-- ESX compatibility: esx_skin's server exports (server/framework/esx/compatibility.lua) and the esx_inventory adapter
local Cfx = require("support.cfx")

after_each(function()
    assert.are.same({}, Cfx.takeErrors())
end)

local CID = "char1:abc"

local function new(opts)
    opts = opts or {}
    local H = Cfx.new({ framework = "esx", config = opts.config, before = opts.before, resources = opts.resources })
    H.addPlayer(1, { citizenid = CID })
    H.setAppearance(CID, Cfx.appearance({
        components = { [11] = 5, [4] = { 3, 1 } },
        props = { [0] = 4 },
        hair = { style = 7, texture = 1, color = 2, highlight = 3 },
        tattoos = opts.tattoos and Cfx.tattoos(H, opts.tattoos) or {},
    }))
    return H
end

-- What exports.esx_skin:<name> resolves to: the function a handler of its export event hands back
local function esxSkin(H, name)
    local exported
    H.emit("__cfx_export_esx_skin_" .. name, nil, function(fn)
        exported = fn
    end)
    return exported
end

-- Calls a save export of player 1 with a callback; returns the export's result and the callback's arguments
local function saveSkin(H, skin, scope)
    local answer
    local accepted = H.run(esxSkin(H, "SaveSkin"), 1, skin, function(...)
        answer = table.pack(...)
    end, scope)
    H.settle()
    return accepted, answer
end

local function saveOutfit(H, clothes)
    local answer
    local accepted = H.run(esxSkin(H, "SaveOutfit"), 1, clothes, function(...)
        answer = table.pack(...)
    end)
    H.settle()
    return accepted, answer
end

local function stored(H)
    return H.getAppearance(CID)
end

local function drawable(appearance, kind, id)
    local slot = Cfx.slot(appearance, kind, id)
    return slot and slot.drawable, slot and slot.texture
end

describe("esx_skin server exports", function()
    it("are not provided while esx_skin itself runs", function()
        local H = new({ resources = { "esx_skin" } })
        assert.is_nil(esxSkin(H, "SaveSkin"))
        assert.is_nil(esxSkin(H, "GetSkin"))
    end)

    it("GetSkin returns the stored skin with skinchanger's fields", function()
        local H = new()
        local skin, ready = H.run(esxSkin(H, "GetSkin"), 1)
        assert.is_true(ready)
        assert.are.equal("mp_m_freemode_01", skin.model)
        assert.are.equal(0, skin.sex)
        assert.are.equal(5, skin.torso_1)
        assert.are.equal(3, skin.pants_1)
        assert.are.equal(1, skin.pants_2)
        assert.are.equal(4, skin.helmet_1)
        assert.are.equal(-1, skin.glasses_1)
        assert.are.equal(0, skin.glasses_2)
        assert.are.equal(7, skin.hair_1)
        assert.are.equal(3, skin.hair_color_2)
        local missing, missingReady = H.run(esxSkin(H, "GetSkin"), 2)
        assert.is_nil(missing)
        assert.is_false(missingReady)
    end)

    it("ValidateSkin accepts both formats and rejects anything else", function()
        local H = new()
        local validate = esxSkin(H, "ValidateSkin")
        assert.is_nil(H.run(validate, "skin"))
        assert.is_nil(H.run(validate, { sex = 5, torso_1 = 3 }))
        local converted = H.run(validate, { sex = 1, torso_1 = 3, torso_2 = 1 })
        assert.are.equal("mp_f_freemode_01", converted.model)
        assert.are.same({ 3, 1 }, { drawable(converted, "component", 11) })
        assert.are.equal(3, converted.torso_1)
        local appearance = H.run(validate, Cfx.appearance({ components = { [11] = 9 } }))
        assert.are.equal(9, appearance.torso_1)
    end)

    describe("SaveOutfit (esx_property's wardrobe)", function()
        it("puts the outfit's clothes on the stored skin and answers with the applied skin", function()
            local H = new()
            local accepted, answer = saveOutfit(H, { torso_1 = 20, torso_2 = 2, mask_1 = 3, hair_1 = 40 })
            assert.is_true(accepted)
            assert.is_true(answer[1])
            assert.are.equal(20, answer[2].torso_1)
            assert.are.equal(3, answer[2].mask_1)
            local result = stored(H)
            assert.are.same({ 20, 2 }, { drawable(result, "component", 11) })
            assert.are.same({ 3, 0 }, { drawable(result, "component", 1) })
            assert.are.same({ 3, 1 }, { drawable(result, "component", 4) })
            -- hair_1 is not an outfit field
            assert.are.equal(7, result.hair.style)
        end)

        it("is refused while another resource forces an appearance", function()
            local H = new()
            assert.is_true(H.export("setRequiredAppearance", 1, { components = { { component_id = 11, drawable = 1, texture = 0 } } }))
            local accepted, answer = saveOutfit(H, { torso_1 = 20 })
            assert.is_false(accepted)
            assert.is_false(answer[1])
            assert.are.same({ 5, 0 }, { drawable(stored(H), "component", 11) })
        end)
    end)

    describe("SaveSkin", function()
        it("with the clothes scope stores only esx_skin's clothes fields", function()
            local H = new()
            local accepted, answer = saveSkin(H, { sex = 0, torso_1 = 30, mask_1 = 9, hair_1 = 50 }, "clothes")
            assert.is_true(accepted)
            assert.are.same({ true }, { answer[1], answer[2] })
            local result = stored(H)
            assert.are.same({ 30, 0 }, { drawable(result, "component", 11) })
            assert.are.equal(0, drawable(result, "component", 1))
            assert.are.equal(7, result.hair.style)
        end)

        it("refuses a scoped skin of the other sex", function()
            local H = new()
            local _, answer = saveSkin(H, { sex = 1, torso_1 = 30 }, "clothes")
            assert.is_false(answer[1])
            assert.are.equal("appearance_scope_mismatch:sex", answer[2])
            assert.are.equal(5, drawable(stored(H), "component", 11))
        end)

        it("with the barber scope stores hair, the barber overlays and nothing else", function()
            local H = new()
            local _, answer = saveSkin(H, { sex = 0, hair_1 = 12, hair_color_1 = 5, beard_1 = 3, beard_2 = 10, torso_1 = 99 }, "barber")
            assert.is_true(answer[1])
            local result = stored(H)
            assert.are.same({ style = 12, texture = 1, color = 5, highlight = 3 }, {
                style = result.hair.style, texture = result.hair.texture, color = result.hair.color, highlight = result.hair.highlight
            })
            assert.are.equal(12, drawable(result, "component", 2))
            assert.are.equal(3, result.headOverlays.beard.style)
            assert.are.equal(1, result.headOverlays.beard.opacity)
            assert.are.equal(5, drawable(result, "component", 11))
        end)

        it("stores a whole skinchanger skin and keeps the stored tattoos", function()
            local H = new({ tattoos = { "TAT_AR_000" } })
            local _, answer = saveSkin(H, { sex = 0, torso_1 = 8, hair_1 = 2 })
            assert.is_true(answer[1])
            local result = stored(H)
            assert.are.equal(8, drawable(result, "component", 11))
            assert.are.equal(2, result.hair.style)
            assert.are.equal("TAT_AR_000", result.tattoos.ZONE_TORSO[1].name)
        end)

        it("refuses an unknown scope and an unknown player at once", function()
            local H = new()
            local accepted, answer = saveSkin(H, { sex = 0 }, "everything")
            assert.is_false(accepted)
            assert.are.same({ false, "invalid_edit_scope" }, { answer[1], answer[2] })
            local missingAnswer
            assert.is_false(H.run(esxSkin(H, "SaveSkin"), 7, { sex = 0 }, function(...)
                missingAnswer = table.pack(...)
            end))
            assert.are.same({ false, "player_unavailable" }, { missingAnswer[1], missingAnswer[2] })
        end)
    end)
end)

describe("esx_inventory", function()
    local function newWithInventory(config)
        return new({
            config = function(Config)
                Config.Inventory = "auto"
                Config.OutfitBag = { enabled = true, item = "outfit_bag", outfitItem = "packed_outfit" }
                if config then
                    config(Config)
                end
            end,
            before = function(H)
                H.resourceList.ox_inventory = "stopped"
                H.startResource("esx_inventory")
            end,
        })
    end

    local function printed(H, text)
        for _, line in ipairs(H.prints) do
            if line:find(text, 1, true) then
                return true
            end
        end
        return false
    end

    it("is picked by auto and makes the outfit bag usable", function()
        local H = newWithInventory()
        H.esxItems[1] = { outfit_bag = 1 }
        H.run(H.usableItems.outfit_bag, 1, "outfit_bag")
        assert.are.equal(1, #H.clientEventsFor(1, "illenium-appearance:client:openOutfitMenu"))
    end)

    it("disables the features that need item metadata, with a console message", function()
        local H = newWithInventory(function(Config)
            Config.ClothingItems.enabled = true
        end)
        assert.is_true(printed(H, "Config.OutfitBag.outfitItem is disabled: esx_inventory stores no item metadata"))
        assert.is_true(printed(H, "Config.ClothingItems is disabled: esx_inventory stores no item metadata"))
        assert.is_nil(H.usableItems.packed_outfit)
        assert.is_nil(H.netEvents["illenium-appearance:server:packOutfit"])
        assert.is_false(H.globalState["illenium-appearance:inventory"])
    end)

    it("gives, lists and takes plain items through es_extended", function()
        local H = newWithInventory()
        local inventory = H.env.Inventory.Get()
        assert.is_true(H.run(inventory.AddItem, 1, "outfit_bag", 2))
        assert.are.same({ { ref = "outfit_bag", count = 2, metadata = {} } }, H.run(inventory.GetItems, 1, "outfit_bag"))
        assert.is_true(H.run(inventory.RemoveItem, 1, "outfit_bag", 1, "outfit_bag"))
        assert.is_false(H.run(inventory.RemoveItem, 1, "outfit_bag", 5, "outfit_bag"))
        H.esxCarryLimit = 0
        assert.is_false(H.run(inventory.AddItem, 1, "outfit_bag", 1))
        assert.are.same({ { ref = "outfit_bag", count = 1, metadata = {} } }, H.run(inventory.GetItems, 1, "outfit_bag"))
    end)
end)
