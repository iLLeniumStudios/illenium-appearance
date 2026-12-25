-- luacheck: ignore
-- server/clothingitems.lua (Config.ClothingItems) through the real ox_inventory adapter: buying pieces in shops,
-- wearing / swapping items, taking pieces off, pending returns when the inventory is full, outfits with missing pieces,
-- free creation and ped menu saves
local Cfx = require("support.cfx")

after_each(function()
    assert.are.same({}, Cfx.takeErrors())
end)

local MALE = "mp_m_freemode_01"
local ITEM = "illenium_clothing" -- Config.ClothingItems.item default
local PURCHASE = "illenium-appearance:server:purchaseAppearance"
local SAVE = "illenium-appearance:server:saveAppearance"
local TAKE_OFF = "illenium-appearance:server:clothingItemsTakeOff"
local LOADED = "illenium-appearance:server:clothingItemsLoaded"
local CORRECTION = "illenium-appearance:client:setPlayerAppearance"

local function clothingStore(H)
    for i, store in ipairs(H.env.Config.Stores) do
        if store.type == "clothing" then
            return i, Cfx.vector3(store.coords.x, store.coords.y, store.coords.z)
        end
    end
end

-- Item metadata of a piece as the server writes it
local function piece(kind, slotId, drawable, texture, model)
    return { model = model or MALE, kind = kind, slotId = slotId, drawable = drawable, texture = texture or 0 }
end

-- Player 1 (CID1, $1000) in a clothing store. Stored look: pants 10, top 5 and hat 3, which the character owns the first
-- time clothing items see it (ownExistingClothes); everything else is a free piece.
local function new(config, stored)
    local H = Cfx.new({
        config = function(Config, H)
            Config.ClothingItems.enabled = true
            if config then
                config(Config, H)
            end
        end
    })
    local index, coords = clothingStore(H)
    H.store = index
    H.addPlayer(1, { citizenid = "CID1", cash = 1000, coords = coords })
    if stored ~= false then
        H.setAppearance("CID1", stored or Cfx.appearance({ components = { [4] = 10, [11] = 5 }, props = { [0] = 3 } }))
    end
    return H
end

local function stored(H, kind, id)
    return Cfx.slot(H.getAppearance("CID1"), kind, id).drawable
end

-- Pieces of the player's clothing items: { "component:11:5", ... } (sorted)
local function items(H)
    local list = {}
    for _, item in ipairs(H.items(1, ITEM)) do
        for _ = 1, item.count do
            list[#list + 1] = ("%s:%d:%d"):format(item.metadata.kind, item.metadata.slotId, item.metadata.drawable)
        end
    end
    table.sort(list)
    return list
end

local function wornRow(H)
    for _, row in ipairs(H.dbTable("player_worn_clothing")) do
        if row.citizenid == "CID1" and row.model == MALE then
            return Cfx.json.decode(row.pieces), row.pending and Cfx.json.decode(row.pending)
        end
    end
end

local function wornDrawable(H, key)
    local worn = wornRow(H)
    return worn and worn[key] and worn[key].drawable
end

local function shopEvent(H)
    for _, event in ipairs(H.localEvents) do
        if event.name == "illenium-appearance:server:shopPurchased" then
            return event.args[2]
        end
    end
end

local function look(H, changes)
    local appearance = H.getAppearance("CID1")
    for _, change in ipairs(changes) do
        appearance = Cfx.with(appearance, change[1], change[2], change[3])
    end
    return appearance
end

describe("clothing items", function()
    describe("shops", function()
        it("charge the store price plus each new piece, record it as worn and return the replaced owned piece", function()
            local H = new()
            assert.is_true(H.callback(PURCHASE, 1, look(H, { { "component", 11, 20 } }), "clothing", H.store))
            assert.are.equal(1000 - 100 - 60, H.cash(1))
            assert.are.equal(20, stored(H, "component", 11))
            assert.are.equal(20, wornDrawable(H, "component:11"))
            assert.are.same({ "component:11:5" }, items(H))
            local returned = H.items(1, ITEM)[1].metadata
            assert.are.equal("Top #5", returned.label)
            assert.are.equal("Fits male characters", returned.description)
            local summary = shopEvent(H).clothingItems
            assert.are.equal(60, summary.price)
            assert.are.equal(20, summary.bought[1].drawable)
            assert.are.equal(5, summary.returned[1].drawable)
            assert.are.same({}, summary.taken)
            assert.are.same({}, H.clientEventsFor(1, CORRECTION))
        end)

        it("take pieces already in the inventory instead of selling them", function()
            local H = new()
            H.giveItem(1, ITEM, 1, piece("component", 11, 20))
            assert.is_true(H.callback(PURCHASE, 1, look(H, { { "component", 11, 20 } }), "clothing", H.store))
            assert.are.equal(900, H.cash(1))
            assert.are.same({ "component:11:5" }, items(H))
            assert.are.equal(20, shopEvent(H).clothingItems.taken[1].drawable)
        end)

        it("sell free pieces for nothing and charge nothing more when the player cannot pay for the pieces", function()
            local H = new()
            assert.is_true(H.callback(PURCHASE, 1, look(H, { { "component", 11, 15 } }), "clothing", H.store))
            assert.are.equal(900, H.cash(1))
            assert.is_nil(wornDrawable(H, "component:11"))

            local poor = new()
            poor.players[1].cash = 120
            assert.is_false(poor.callback(PURCHASE, 1, look(poor, { { "component", 11, 20 } }), "clothing", poor.store))
            assert.are.equal(120, poor.cash(1))
            assert.are.equal(5, stored(poor, "component", 11))
            assert.are.same({}, items(poor))
        end)
    end)

    describe("using an item", function()
        it("wears it, takes it out of the inventory and returns the replaced piece (swap)", function()
            local H = new()
            local slot = H.giveItem(1, ITEM, 1, piece("component", 11, 30))
            H.useItem(1, slot)
            assert.are.equal(30, stored(H, "component", 11))
            assert.are.same({ "component:11:5" }, items(H))
            assert.are.equal(1, H.notifiedKey(1, "clothingItems.worn"))
            local applied = H.clientEventsFor(1, "illenium-appearance:client:clothingItemsApply")
            assert.are.equal(1, #applied)
            assert.are.equal("component", applied[1][1])
            assert.are.equal(30, applied[1][2].drawable)
            -- and back again
            H.useItem(1, H.items(1, ITEM)[1].slot)
            assert.are.equal(5, stored(H, "component", 11))
            assert.are.same({ "component:11:30" }, items(H))
        end)

        it("refuses a piece made for another model or already worn, keeping the item", function()
            local H = new()
            H.useItem(1, H.giveItem(1, ITEM, 1, piece("component", 11, 30, 0, "mp_f_freemode_01")))
            assert.are.equal(1, H.notifiedKey(1, "clothingItems.wrongModel"))
            H.useItem(1, H.giveItem(1, ITEM, 1, piece("component", 11, 5)))
            assert.are.equal(1, H.notifiedKey(1, "clothingItems.alreadyWorn"))
            assert.are.equal(5, stored(H, "component", 11))
            assert.are.equal(2, #items(H))
        end)

        it("ignores items with forged metadata (freemode hair is not clothing)", function()
            local H = new()
            H.useItem(1, H.giveItem(1, ITEM, 1, piece("component", 2, 40)))
            H.useItem(1, H.giveItem(1, ITEM, 1, piece("component", 11, -1)))
            assert.are.equal(0, stored(H, "component", 2))
            assert.are.equal(5, stored(H, "component", 11))
            assert.are.same({}, H.notifications)
        end)

        it("reverts the slot when the item disappears before it is taken", function()
            local H = new()
            local slot = H.giveItem(1, ITEM, 1, piece("component", 4, 20))
            H.hooks.removeItem = function()
                H.removeSlot(1, slot)
            end
            H.emitNet(SAVE, 1, look(H, { { "component", 4, 20 } }))
            assert.are.equal(10, stored(H, "component", 4))
            assert.are.equal(1, H.notifiedKey(1, "clothingItems.missing"))
            assert.are.equal(10, Cfx.slot(H.clientEventsFor(1, CORRECTION)[1][1], "component", 4).drawable)
        end)
    end)

    it("takes the chosen piece even when the player swaps its slot while the shop charges (nothing doubled)", function()
        local H = new()
        local slot = H.giveItem(1, ITEM, 1, piece("component", 11, 20))
        H.hooks.removeMoney = function()
            H.hooks.removeMoney = nil
            H.removeSlot(1, slot)
            H.giveItem(1, ITEM, 1, piece("component", 6, 30))
            H.giveItem(1, ITEM, 1, piece("component", 11, 20))
        end
        assert.is_true(H.callback(PURCHASE, 1, look(H, { { "component", 11, 20 } }), "clothing", H.store))
        assert.are.equal(20, wornDrawable(H, "component:11"))
        assert.are.same({ "component:11:5", "component:6:30" }, items(H))
    end)

    it("gives money and items back when the worn records cannot be stored", function()
        local H = new()
        H.giveItem(1, ITEM, 1, piece("component", 4, 20))
        H.callback("illenium-appearance:server:getClothingItems", 1, MALE)
        H.hooks.query = function(sql)
            if sql:lower():find("player_worn_clothing") and not sql:lower():find("^select") then
                H.hooks.query = nil
                error("connection lost")
            end
        end
        local bought = H.callbackAsync(PURCHASE, 1, look(H, { { "component", 4, 20 }, { "component", 11, 20 } }), "clothing", H.store)
        assert.is_false(H.result(bought))
        assert.are.equal(1000, H.cash(1))
        assert.are.same({ "component:4:20" }, items(H))
        assert.are.equal(5, stored(H, "component", 11))
        assert.are.equal(5, wornDrawable(H, "component:11"))
    end)

    it("does not carry out a queued change on another character of the same player", function()
        local H = new()
        local gate, held = H.gate(), false
        H.hooks.query = function()
            if not held then
                held = true
                gate.wait()
            end
        end
        H.emitNetAsync(TAKE_OFF, 1, "component", 4)
        H.emitNetAsync(TAKE_OFF, 1, "component", 11)
        H.emitNetAsync(SAVE, 1, look(H, { { "component", 11, 15 } }))
        local bought = H.callbackAsync(PURCHASE, 1, look(H, { { "component", 11, 15 } }), "clothing", H.store)
        H.players[1].citizenid = "CID2"
        gate.open()
        assert.is_false(H.result(bought))
        assert.are.equal(5, stored(H, "component", 11))
        assert.are.equal(1000, H.cash(1))
    end)

    describe("taking a piece off", function()
        it("puts the last free drawable on and the piece back in the inventory", function()
            local H = new()
            H.emitNet(TAKE_OFF, 1, "component", 11)
            assert.are.equal(15, stored(H, "component", 11))
            assert.are.same({ "component:11:5" }, items(H))
            assert.are.equal(1, H.notifiedKey(1, "clothingItems.takenOff"))
            H.emitNet(TAKE_OFF, 1, "prop", 0)
            assert.are.equal(-1, stored(H, "prop", 0))
            assert.are.same({ "component:11:5", "prop:0:3" }, items(H))
        end)

        it("does nothing for slots without an owned piece and refuses slots without a free piece", function()
            local H = new(function(Config)
                Config.ClothingItems.freePieces[MALE].components[4] = nil
            end)
            H.emitNet(TAKE_OFF, 1, "component", 6)
            H.emitNet(TAKE_OFF, 1, "component", 2)
            assert.are.same({}, H.notifications)
            H.emitNet(TAKE_OFF, 1, "component", 4)
            assert.are.equal(1, H.notifiedKey(1, "clothingItems.cannotTakeOff"))
            assert.are.equal(10, stored(H, "component", 4))
            assert.are.same({}, items(H))
        end)

        it("keeps the piece pending while the inventory is full and hands it back on the next load", function()
            local H = new()
            H.setInventorySize(1, 0)
            H.emitNet(TAKE_OFF, 1, "component", 11)
            assert.are.equal(15, stored(H, "component", 11))
            assert.are.same({}, items(H))
            assert.are.equal(1, H.notifiedKey(1, "clothingItems.inventoryFull"))
            local _, pending = wornRow(H)
            assert.are.equal(5, pending[1].drawable)

            H.setInventorySize(1, 10)
            H.emitNet(LOADED, 1)
            assert.are.same({ "component:11:5" }, items(H))
            local _, after = wornRow(H)
            assert.is_nil(after)
        end)
    end)

    describe("free saves", function()
        it("wear owned and free pieces of an outfit and leave the missing ones off", function()
            local H = new()
            H.giveItem(1, ITEM, 1, piece("component", 4, 20))
            H.emitNet(SAVE, 1, look(H, { { "component", 4, 20 }, { "component", 11, 40 }, { "component", 6, 34 } }))
            assert.are.equal(20, stored(H, "component", 4))
            assert.are.equal(5, stored(H, "component", 11))
            assert.are.equal(34, stored(H, "component", 6))
            assert.are.same({ "component:4:10" }, items(H))
            assert.are.equal(1, H.notifiedKey(1, "clothingItems.missing"))
            -- told once: the missing list, not the generic "not saved"
            assert.are.equal(0, H.notifiedKey(1, "saveRejected"))
            assert.are.equal(5, Cfx.slot(H.clientEventsFor(1, CORRECTION)[1][1], "component", 11).drawable)
        end)

        it("stay free in the ped menu: unowned pieces are worn, the replaced owned piece comes back", function()
            local H = new()
            H.addPlayer(2, { citizenid = "ADMIN" })
            H.command("pedmenu", 2, { playerID = 1 })
            H.emitNet(SAVE, 1, look(H, { { "component", 11, 40 } }))
            assert.are.equal(40, stored(H, "component", 11))
            assert.are.equal(1000, H.cash(1))
            assert.are.same({ "component:11:5" }, items(H))
            assert.is_nil(wornDrawable(H, "component:11"))
            -- the ped menu piece was never owned: replacing it gives nothing back
            H.emitNet(SAVE, 1, look(H, { { "component", 11, 0 } }))
            assert.are.equal(0, stored(H, "component", 11))
            assert.are.same({ "component:11:5" }, items(H))
        end)

        it("stay free in character creation; grantOnCreation makes the pieces owned", function()
            local H = new(nil, false)
            H.emitNet(SAVE, 1, Cfx.appearance({ components = { [11] = 40 } }))
            assert.are.equal(40, stored(H, "component", 11))
            assert.is_nil(wornDrawable(H, "component:11"))

            local G = new(function(Config)
                Config.ClothingItems.grantOnCreation = true
            end, false)
            G.emitNet(SAVE, 1, Cfx.appearance({ components = { [11] = 40 } }))
            assert.are.equal(40, wornDrawable(G, "component:11"))
        end)

        it("do not hand out pieces recorded for a deleted character whose identifier is reused", function()
            local H = new(nil, false)
            local rows = H.dbTable("player_worn_clothing")
            rows[#rows + 1] = {
                citizenid = "CID1",
                model = MALE,
                pieces = Cfx.json.encode({ ["component:11"] = piece("component", 11, 99) }),
                pending = Cfx.json.encode({ piece("component", 4, 98) }),
            }
            H.emitNet(SAVE, 1, Cfx.appearance({ components = { [11] = 40 } }))
            H.emitNet(LOADED, 1)
            assert.are.same({}, items(H))
            assert.is_nil(wornDrawable(H, "component:11"))
        end)

        it("leave peds without free pieces out of clothing items", function()
            local H = new(nil, Cfx.appearance({ model = "a_c_chop", components = { [0] = 1 } }))
            H.emitNet(SAVE, 1, Cfx.appearance({ model = "a_c_chop", components = { [0] = 2 } }))
            assert.are.equal(2, stored(H, "component", 0))
            assert.are.same({}, H.dbTable("player_worn_clothing"))
        end)
    end)

    it("reconciles worn records with a look another resource stored and returns the replaced piece", function()
        local H = new()
        H.emitNet(LOADED, 1)
        assert.are.equal(5, wornDrawable(H, "component:11"))
        H.export("setPlayerAppearance", 1, look(H, { { "component", 11, 7 } }))
        H.emitNet(LOADED, 1)
        assert.is_nil(wornDrawable(H, "component:11"))
        assert.are.same({ "component:11:5" }, items(H))
    end)

    it("lists worn and inventory pieces of the model for the menus", function()
        local H = new()
        H.giveItem(1, ITEM, 2, piece("component", 4, 20))
        H.giveItem(1, ITEM, 1, piece("component", 11, 7, 0, "mp_f_freemode_01"))
        local owned = H.callback("illenium-appearance:server:getClothingItems", 1, MALE)
        local summary = {}
        for _, entry in ipairs(owned) do
            summary[#summary + 1] = ("%s:%d:%d:%s:%d"):format(entry.kind, entry.slot.component_id or entry.slot.prop_id, entry.slot.drawable, tostring(entry.worn), entry.count)
        end
        table.sort(summary)
        assert.are.same({ "component:11:5:true:0", "component:4:10:true:0", "component:4:20:false:2", "prop:0:3:true:0" }, summary)
        assert.is_nil((H.callback("illenium-appearance:server:getClothingItems", 1, "a_c_chop")))
    end)
end)
