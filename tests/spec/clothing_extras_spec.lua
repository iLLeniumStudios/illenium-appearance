-- luacheck: ignore
-- server/clothingitems.lua additions: inventory exports (paper doll), outfit items (packed worn pieces), stealing and
-- wear and tear, through the real ox_inventory adapter
local Cfx = require("support.cfx")

after_each(function()
    assert.are.same({}, Cfx.takeErrors())
end)

local MALE = "mp_m_freemode_01"
local ITEM = "illenium_clothing"
local BUNDLE = "illenium_outfit"
local LOADED = "illenium-appearance:server:clothingItemsLoaded"
local PACK = "illenium-appearance:server:clothingItemsPack"
local STEALABLE = "illenium-appearance:server:getStealableClothing"
local STEAL = "illenium-appearance:server:stealClothing"

-- Player 1 (CID1) wearing owned pants 10, top 5 and hat 3 (ownExistingClothes)
local function new(config)
    local H = Cfx.new({
        config = function(Config, H)
            Config.ClothingItems.enabled = true
            if config then
                config(Config, H)
            end
        end
    })
    H.addPlayer(1, { citizenid = "CID1", coords = Cfx.vector3(100, 100, 30) })
    H.setAppearance("CID1", Cfx.appearance({ components = { [4] = 10, [11] = 5 }, props = { [0] = 3 } }))
    return H
end

local function stored(H, kind, id, citizenID)
    return Cfx.slot(H.getAppearance(citizenID or "CID1"), kind, id).drawable
end

local function items(H, src, name)
    local list = {}
    for _, item in ipairs(H.items(src, name or ITEM)) do
        for _ = 1, item.count do
            list[#list + 1] = ("%s:%d:%d"):format(item.metadata.kind, item.metadata.slotId, item.metadata.drawable)
        end
    end
    table.sort(list)
    return list
end

local function changedEvents(H, src)
    local count = 0
    for _, event in ipairs(H.localEvents) do
        if event.name == "illenium-appearance:clothingChanged" and event.args[1] == src then
            count = count + 1
        end
    end
    return count
end

describe("inventory exports", function()
    it("list the owned worn pieces with their item metadata", function()
        local H = new()
        local worn = H.export("getWornClothing", 1)
        assert.are.equal(3, #worn)
        assert.are.equal("component", worn[1].kind)
        assert.are.equal(4, worn[1].id)
        assert.are.equal("Pants #10", worn[1].label)
        assert.are.equal(10, worn[1].metadata.drawable)
        assert.are.equal("owned", worn[1].state)
        assert.are.equal(100, worn[1].condition)
        assert.are.equal("prop", worn[3].kind)
    end)

    it("answer empty / false without a character or with clothing items off", function()
        local H = new()
        assert.are.same({}, H.export("getWornClothing", 99))
        local off = Cfx.new()
        off.addPlayer(1, { citizenid = "CID1" })
        assert.are.same({}, off.export("getWornClothing", 1))
        assert.is_false(off.export("takeOffClothing", 1, "component", 11))
    end)

    it("take a piece off and wear an inventory slot, announcing each change", function()
        local H = new()
        assert.is_true(H.export("takeOffClothing", 1, "component", 11))
        assert.are.equal(15, stored(H, "component", 11))
        assert.are.same({ "component:11:5" }, items(H, 1))
        assert.are.equal(1, changedEvents(H, 1))
        local slot = H.items(1, ITEM)[1].slot
        assert.is_true(H.export("wearClothingItem", 1, slot))
        assert.are.equal(5, stored(H, "component", 11))
        assert.are.same({}, items(H, 1))
        assert.is_false(H.export("wearClothingItem", 1, slot))
        assert.is_false(H.export("takeOffClothing", 1, "component", 6))
    end)
end)

describe("item images", function()
    it("point clothing items at the captured garment image, and leave pieces without one on the item's icon", function()
        local H = Cfx.new({
            config = function(Config)
                Config.ClothingItems.enabled = true
            end,
            before = function(H)
                H.resourceList["illenium-appearance-thumbnails"] = "started"
                H.resourceFiles["thumbnails/manifest.json"] = Cfx.json.encode({
                    version = 2,
                    format = "png",
                    items = { male = { component = { ["11"] = { ["5"] = { t = { 0 }, k = "garment" } } } } }
                })
            end
        })
        H.addPlayer(1, { citizenid = "CID1" })
        H.setAppearance("CID1", Cfx.appearance({ components = { [4] = 10, [11] = 5 } }))
        assert.is_true(H.export("takeOffClothing", 1, "component", 11))
        assert.is_true(H.export("takeOffClothing", 1, "component", 4))
        local images = {}
        for _, item in ipairs(H.items(1, ITEM)) do
            images[item.metadata.slotId] = item.metadata.imageurl or false
        end
        assert.are.same({ [11] = "nui://illenium-appearance-thumbnails/male/component/11/5_0.png", [4] = false }, images)
    end)
end)

describe("outfit items", function()
    local function bundleConfig(Config)
        Config.ClothingItems.outfitItem = BUNDLE
    end

    it("pack every owned worn piece into one item and put them back on when used", function()
        local H = new(bundleConfig)
        H.emitNet(PACK, 1, "Weekend")
        assert.are.equal(61, stored(H, "component", 4))
        assert.are.equal(15, stored(H, "component", 11))
        assert.are.equal(-1, stored(H, "prop", 0))
        assert.are.same({}, items(H, 1))
        local bundles = H.items(1, BUNDLE)
        assert.are.equal(1, #bundles)
        assert.are.equal("Weekend", bundles[1].metadata.label)
        assert.are.equal(3, #bundles[1].metadata.pieces)
        assert.are.same({}, H.export("getWornClothing", 1))

        H.useItem(1, bundles[1].slot)
        assert.are.same({}, H.items(1, BUNDLE))
        assert.are.equal(10, stored(H, "component", 4))
        assert.are.equal(5, stored(H, "component", 11))
        assert.are.equal(3, stored(H, "prop", 0))
        assert.are.same({}, items(H, 1))
        assert.are.equal(3, #H.export("getWornClothing", 1))
    end)

    it("unpack the item that was used, not what lies in its slot by then", function()
        local H = new(bundleConfig)
        H.emitNet(PACK, 1, "Weekend")
        local used = H.items(1, BUNDLE)[1]
        -- Swapped for a smaller outfit between the use and the unpacking
        H.removeSlot(1, used.slot)
        local small = Cfx.deepCopy(used.metadata)
        small.pieces, small.bundleId = { small.pieces[1] }, "other"
        H.giveItem(1, BUNDLE, 1, small)
        H.emit("ox_inventory:usedItem", nil, 1, BUNDLE, used.slot, used.metadata)
        assert.are.equal("other", H.items(1, BUNDLE)[1].metadata.bundleId)
        assert.are.same({}, H.export("getWornClothing", 1))
        assert.are.same({}, items(H, 1))
    end)

    it("stay in the inventory when the worn records cannot be read", function()
        local H = new(bundleConfig)
        H.emitNet(PACK, 1, "Weekend")
        local used = H.items(1, BUNDLE)[1]
        H.dropPlayer(1)
        H.addPlayer(1, { citizenid = "CID1", coords = Cfx.vector3(100, 100, 30) })
        H.hooks.query = function(sql)
            if sql:lower():find("player_worn_clothing") then
                H.hooks.query = nil
                error("connection lost")
            end
        end
        pcall(H.useItem, 1, used.slot)
        assert.is_nil(H.hooks.query)
        Cfx.takeErrors()
        assert.are.equal(1, #H.items(1, BUNDLE))
    end)

    it("stay packed when the look cannot be stored and the item is already gone", function()
        local H = new(bundleConfig)
        H.hooks.query = function(sql)
            if sql:lower():find("playerskins") and not sql:lower():find("^select") then
                H.hooks.query = nil
                H.removeSlot(1, H.items(1, BUNDLE)[1].slot)
                error("connection lost")
            end
        end
        H.emitNet(PACK, 1, "Weekend")
        assert.is_nil(H.hooks.query)
        H.log("")
        assert.are.same({}, H.export("getWornClothing", 1))
        assert.are.same({}, items(H, 1))
    end)

    it("pack nothing when no owned piece is worn", function()
        local H = new(bundleConfig)
        H.setAppearance("CID1", Cfx.appearance({}))
        H.emitNet(PACK, 1, "Empty")
        assert.are.same({}, H.items(1, BUNDLE))
        assert.are.equal(1, H.notifiedKey(1, "clothingItems.bundle.empty"))
    end)
end)

describe("stealing", function()
    local function stealConfig(Config)
        Config.ClothingItems.stealing.enabled = true
    end

    local function withThief(H, coords)
        H.addPlayer(2, { citizenid = "CID2", coords = coords or Cfx.vector3(101, 100, 30) })
        return H
    end

    it("moves an owned worn piece to the thief after the duration, while the victim has hands up", function()
        local H = withThief(new(stealConfig))
        H.env.Player(1).state.handsUp = true
        local list = H.callback(STEALABLE, 2, 1)
        assert.are.same({ { kind = "component", id = 11, label = "Top #5" }, { kind = "prop", id = 0, label = "Hat #3" } }, list)
        assert.is_false(H.callback(STEAL, 2, 1, "component", 11))
        H.advance(5000)
        assert.is_true(H.callback(STEAL, 2, 1, "component", 11))
        assert.are.equal(15, stored(H, "component", 11))
        assert.are.same({ "component:11:5" }, items(H, 2))
        assert.are.equal(1, #H.clientEventsFor(1, "illenium-appearance:client:clothingItemsApply"))
        -- every piece takes the full duration again
        assert.is_false(H.callback(STEAL, 2, 1, "prop", 0))
    end)

    it("refuses victims that are not helpless, players too far away and slots that are not stealable", function()
        local H = withThief(new(stealConfig))
        assert.is_false(H.callback(STEALABLE, 2, 1))
        H.env.Player(1).state.isDead = true
        local far = withThief(new(stealConfig), Cfx.vector3(110, 100, 30))
        far.env.Player(1).state.isDead = true
        assert.is_false(far.callback(STEALABLE, 2, 1))
        assert.is_truthy(H.callback(STEALABLE, 2, 1))
        H.advance(5000)
        assert.is_false(H.callback(STEAL, 2, 1, "component", 4))
        H.env.Player(1).state.isDead = false
        assert.is_false(H.callback(STEAL, 2, 1, "component", 11))
        assert.are.equal(5, stored(H, "component", 11))
        assert.are.same({}, items(H, 2))
    end)

    it("is off by default", function()
        local H = withThief(new())
        assert.has_error(function()
            H.callback(STEALABLE, 2, 1)
        end)
    end)
end)

describe("wear and tear", function()
    local function wearConfig(destroy)
        return function(Config)
            Config.ClothingItems.wear = { enabled = true, perHour = 60, interval = 10, destroyWornOut = destroy == true }
        end
    end

    it("ages the worn owned pieces of the active look and shows the condition on the item", function()
        local H = new(wearConfig())
        H.emitNet(LOADED, 1)
        H.advance(600000)
        H.advance(600000)
        local worn = H.export("getWornClothing", 1)
        assert.are.equal(80, worn[1].condition)
        assert.are.equal(80, worn[1].metadata.durability)
        assert.is_true(H.export("takeOffClothing", 1, "component", 11))
        assert.are.equal(80, H.items(1, ITEM)[1].metadata.durability)
        assert.is_true(H.export("repairClothing", 1, "component", 4, 5))
        assert.are.equal(85, H.export("getWornClothing", 1)[1].condition)
    end)

    it("throws worn-out pieces away when they come off, if the server says so", function()
        local H = new(wearConfig(true))
        H.emitNet(LOADED, 1)
        for _ = 1, 10 do
            H.advance(600000)
        end
        local worn = H.export("getWornClothing", 1)
        assert.are.equal(0, worn[1].condition)
        assert.are.equal("Worn out: Pants #10", worn[1].label)
        assert.is_true(H.export("takeOffClothing", 1, "component", 4))
        assert.are.same({}, items(H, 1))
        assert.are.equal(61, stored(H, "component", 4))
    end)
end)
