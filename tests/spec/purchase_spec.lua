-- luacheck: ignore
-- server/server.lua save paths end to end (qbx framework layer, playerskins in the fake database): shop purchases with
-- the server-side store check and prices, client corrections when the stored look diverges, required appearances,
-- the /pedmenu edit window and the creation routing bucket
local Cfx = require("support.cfx")

after_each(function()
    assert.are.same({}, Cfx.takeErrors())
end)

local PURCHASE = "illenium-appearance:server:purchaseAppearance"
local SAVE = "illenium-appearance:server:saveAppearance"
local CORRECTION = "illenium-appearance:client:setPlayerAppearance"

local function storeIndex(H, shopType, nth)
    local seen = 0
    for i, store in ipairs(H.env.Config.Stores) do
        if store.type == shopType then
            seen = seen + 1
            if seen == (nth or 1) then
                return i, Cfx.vector3(store.coords.x, store.coords.y, store.coords.z)
            end
        end
    end
end

-- Player 1 (CID1, $1000) in the first clothing store, wearing top 5
local function new(config, spec)
    local H = Cfx.new({ config = config })
    local index, coords = storeIndex(H, "clothing")
    H.clothingStore = index
    spec = spec or {}
    spec.citizenid, spec.cash, spec.coords = "CID1", spec.cash or 1000, spec.coords or coords
    H.addPlayer(1, spec)
    H.setAppearance("CID1", Cfx.appearance({ components = { [11] = 5 } }))
    return H
end

local function newTop(H, drawable)
    return Cfx.with(H.getAppearance("CID1"), "component", 11, drawable)
end

local function storedTop(H)
    return Cfx.slot(H.getAppearance("CID1"), "component", 11).drawable
end

local function shopEvents(H)
    local list = {}
    for _, event in ipairs(H.localEvents) do
        if event.name == "illenium-appearance:server:shopPurchased" then
            list[#list + 1] = event.args
        end
    end
    return list
end

describe("purchaseAppearance", function()
    it("charges the shop price at the store, saves the merged look and announces the purchase", function()
        local H = new()
        local previous = H.getAppearance("CID1")
        assert.is_true(H.callback(PURCHASE, 1, newTop(H, 20), "clothing", H.clothingStore))
        assert.are.equal(900, H.cash(1))
        assert.are.equal(20, storedTop(H))
        assert.are.equal(1, H.notifiedKey(1, "purchase.store.success"))
        assert.are.same({}, H.clientEventsFor(1, CORRECTION))
        local events = shopEvents(H)
        assert.are.equal(1, #events)
        local src, data = events[1][1], events[1][2]
        assert.are.equal(1, src)
        assert.are.equal("clothing", data.shopType)
        assert.are.equal(H.clothingStore, data.storeIndex)
        assert.are.equal(100, data.price)
        assert.are.same(previous, data.previousAppearance)
        assert.are.same({ { kind = "component", id = 11, previous = Cfx.slot(previous, "component", 11), current = Cfx.slot(data.appearance, "component", 11) } }, data.changedPieces)
        assert.is_nil(data.clothingItems)
    end)

    it("charges the store's own cost of the store the player is at, whatever index the client sends", function()
        local H = new()
        H.env.Config.Stores[H.clothingStore].cost = 250
        local far = storeIndex(H, "clothing", 2)
        H.env.Config.Stores[far].cost = 1
        assert.is_true(H.callback(PURCHASE, 1, newTop(H, 20), "clothing", far))
        assert.are.equal(750, H.cash(1))
        assert.are.equal(H.clothingStore, shopEvents(H)[1][2].storeIndex)
        local barber = storeIndex(H, "barber")
        assert.is_true(H.callback(PURCHASE, 1, newTop(H, 21), "clothing", barber))
        assert.are.equal(500, H.cash(1))
    end)

    it("refuses a purchase away from every store of that type without charging", function()
        local H = new(nil, { coords = Cfx.vector3(0, 0, 0) })
        assert.is_false(H.callback(PURCHASE, 1, newTop(H, 20), "clothing", 1))
        assert.are.equal(1000, H.cash(1))
        assert.are.equal(5, storedTop(H))
        assert.are.equal(1, H.notifiedKey(1, "purchase.store.notAtStore"))
        -- a barber store does not sell clothes
        local _, barberCoords = storeIndex(H, "barber")
        H.setCoords(1, barberCoords)
        assert.is_false(H.callback(PURCHASE, 1, newTop(H, 20), "clothing", 1))
    end)

    it("charges the default price away from stores with PurchaseRequiresStore off or without OneSync", function()
        local H = new(function(Config)
            Config.PurchaseRequiresStore = false
        end, { coords = Cfx.vector3(0, 0, 0) })
        assert.is_true(H.callback(PURCHASE, 1, newTop(H, 20), "clothing", 1))
        assert.are.equal(900, H.cash(1))
        assert.is_nil(shopEvents(H)[1][2].storeIndex)

        local noOneSync = new(nil, { onesync = false })
        noOneSync.env.Config.Stores[noOneSync.clothingStore].cost = 250
        assert.is_true(noOneSync.callback(PURCHASE, 1, newTop(noOneSync, 20), "clothing", noOneSync.clothingStore))
        assert.are.equal(900, noOneSync.cash(1))
    end)

    it("saves nothing when the player cannot pay", function()
        local H = new(nil, { cash = 50 })
        assert.is_false(H.callback(PURCHASE, 1, newTop(H, 20), "clothing", H.clothingStore))
        assert.are.equal(50, H.cash(1))
        assert.are.equal(5, storedTop(H))
        assert.are.equal(1, H.notifiedKey(1, "purchase.store.failure"))
        assert.are.same({}, shopEvents(H))
    end)

    it("refuses unknown shop types and malformed appearances without charging", function()
        local H = new()
        assert.is_false(H.callback(PURCHASE, 1, newTop(H, 20), "pawnshop", H.clothingStore))
        assert.is_false(H.callback(PURCHASE, 1, { model = "mp_m_freemode_01" }, "clothing", H.clothingStore))
        assert.are.equal(1000, H.cash(1))
        assert.are.equal(1, H.notifiedKey(1, "saveRejected"))
    end)

    it("drops changes outside the shop's sections without correcting the client (barber + top)", function()
        local H = new()
        local _, barberCoords = storeIndex(H, "barber")
        H.setCoords(1, barberCoords)
        -- the barber does not sell clothes: the top change is dropped but it is outside the barber's sections
        local submitted = newTop(H, 20)
        submitted.hair.style = 12
        assert.is_true(H.callback(PURCHASE, 1, submitted, "barber", (storeIndex(H, "barber"))))
        assert.are.equal(5, storedTop(H))
        assert.are.equal(12, H.getAppearance("CID1").hair.style)
        assert.are.same({}, H.clientEventsFor(1, CORRECTION))
    end)

    it("refuses every own save and purchase while another resource forces a look", function()
        local H = new()
        assert.is_true(H.export("setRequiredAppearance", 1, { props = { { prop_id = 0, drawable = 3, texture = 0 } } }))
        assert.is_false(H.callback(PURCHASE, 1, newTop(H, 20), "clothing", H.clothingStore))
        H.emitNet(SAVE, 1, newTop(H, 21))
        assert.are.equal(5, storedTop(H))
        assert.are.equal(1000, H.cash(1))
        assert.are.equal(2, H.notifiedKey(1, "requiredAppearance"))
        assert.is_true(H.export("setRequiredAppearance", 1, nil))
        assert.is_true(H.callback(PURCHASE, 1, newTop(H, 20), "clothing", H.clothingStore))
    end)
end)

describe("blacklists and job rules on the server", function()
    local function rules(Config)
        Config.Blacklist.male.components.jackets = { { drawables = { 20 }, jobs = { "police" } } }
        Config.Blacklist.male.hair = { { drawables = { 7 } } }
    end

    local function storeOf(H, shopType)
        local index, coords = storeIndex(H, shopType)
        H.setCoords(1, coords)
        return index
    end

    it("keep a hidden top out of purchases, free saves and character creation; its job may wear it", function()
        local H = new(rules)
        assert.is_true(H.callback(PURCHASE, 1, newTop(H, 20), "clothing", H.clothingStore))
        assert.are.equal(5, storedTop(H))
        assert.are.equal(1, #H.clientEventsFor(1, CORRECTION))
        H.emitNet(SAVE, 1, newTop(H, 20))
        assert.are.equal(5, storedTop(H))
        H.emitNet(SAVE, 1, newTop(H, 21))
        assert.are.equal(21, storedTop(H))

        H.addPlayer(2, { citizenid = "CID2" })
        H.emitNet(SAVE, 2, Cfx.appearance({ components = { [11] = 20 } }))
        assert.are.equal(0, Cfx.slot(H.getAppearance("CID2"), "component", 11).drawable)

        local police = new(rules, { job = { name = "police", grade = 0 } })
        assert.is_true(police.callback(PURCHASE, 1, newTop(police, 20), "clothing", police.clothingStore))
        assert.are.equal(20, storedTop(police))
    end)

    it("keep a hidden hair style out of the barber", function()
        local H = new(rules)
        local before = H.getAppearance("CID1").hair.style
        local wanted = Cfx.deepCopy(H.getAppearance("CID1"))
        wanted.hair.style = 7
        assert.is_true(H.callback(PURCHASE, 1, wanted, "barber", storeOf(H, "barber")))
        assert.are.equal(before, H.getAppearance("CID1").hair.style)
        wanted.hair.style = 8
        assert.is_true(H.callback(PURCHASE, 1, wanted, "barber", storeOf(H, "barber")))
        assert.are.equal(8, H.getAppearance("CID1").hair.style)
    end)

    it("leave the ped menu of staff alone", function()
        local H = new(rules)
        H.command("pedmenu", 1)
        H.emitNet(SAVE, 1, newTop(H, 20))
        assert.are.equal(20, storedTop(H))
    end)
end)

describe("saveAppearance (free saves)", function()
    it("keeps clothes only outside an edit window and corrects the client", function()
        local H = new()
        local submitted = newTop(H, 20)
        submitted.eyeColor = 9
        H.emitNet(SAVE, 1, submitted)
        local stored = H.getAppearance("CID1")
        assert.are.equal(20, Cfx.slot(stored, "component", 11).drawable)
        assert.are.equal(0, stored.eyeColor)
        local corrections = H.clientEventsFor(1, CORRECTION)
        assert.are.equal(1, #corrections)
        assert.are.same(stored, corrections[1][1])
        assert.are.equal(1000, H.cash(1))
    end)

    it("puts the stored look back when the save is refused", function()
        local H = new()
        H.emitNet(SAVE, 1, Cfx.appearance({ model = "u_m_m_unlisted" }))
        assert.are.equal("mp_m_freemode_01", H.getAppearance("CID1").model)
        assert.are.equal(5, Cfx.slot(H.clientEventsFor(1, CORRECTION)[1][1], "component", 11).drawable)
    end)

    it("/pedmenu opens one edit-window save for the target", function()
        local H = new()
        H.addPlayer(2, { citizenid = "ADMIN" })
        H.command("pedmenu", 2, { playerID = 1 })
        assert.are.equal(1, #H.clientEventsFor(1, "illenium-appearance:client:openClothingShopMenu"))
        local edited = Cfx.deepCopy(H.getAppearance("CID1"))
        edited.eyeColor = 9
        H.emitNet(SAVE, 1, edited)
        assert.are.equal(9, H.getAppearance("CID1").eyeColor)
        assert.are.same({}, H.clientEventsFor(1, CORRECTION))
        -- the window is used up
        edited.eyeColor = 10
        H.emitNet(SAVE, 1, edited)
        assert.are.equal(9, H.getAppearance("CID1").eyeColor)
    end)

    it("/pedmenu on an unknown player id tells the admin and grants nothing", function()
        local H = new()
        H.addPlayer(2, { citizenid = "ADMIN" })
        H.command("pedmenu", 2, { playerID = 7 })
        assert.are.equal(1, H.notifiedKey(2, "commands.pedmenu.failure"))
        assert.is_false(H.env.Validation.ConsumeEditWindow(2, "ADMIN"))
    end)

    it("ignores saves from a player without a character", function()
        local H = new(nil, { loaded = false })
        local queries = #H.queries
        H.emitNet(SAVE, 1, Cfx.appearance({ components = { [11] = 20 } }))
        assert.are.equal(queries, #H.queries)
        assert.are.equal(5, storedTop(H))
        assert.are.same({}, H.clientEventsFor(1, CORRECTION))
    end)
end)

describe("creation routing bucket", function()
    it("only new characters enter a private bucket, and Reset returns them where they came from", function()
        local H = new()
        H.players[1].bucket = 3
        H.emitNet("illenium-appearance:server:ChangeRoutingBucket", 1)
        assert.are.equal(3, H.players[1].bucket)

        H.addPlayer(2, { citizenid = "NEW", bucket = 4 })
        H.emitNet("illenium-appearance:server:ChangeRoutingBucket", 2)
        assert.are.equal(2, H.players[2].bucket)
        H.emitNet("illenium-appearance:server:ChangeRoutingBucket", 2)
        H.emitNet("illenium-appearance:server:ResetRoutingBucket", 2)
        assert.are.equal(4, H.players[2].bucket)
        -- Reset without Change does nothing
        H.players[2].bucket = 9
        H.emitNet("illenium-appearance:server:ResetRoutingBucket", 2)
        assert.are.equal(9, H.players[2].bucket)
    end)
end)
