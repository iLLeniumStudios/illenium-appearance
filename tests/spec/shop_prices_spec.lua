-- luacheck: ignore
-- Per-piece clothing prices (shared/pricing.lua, server/prices.lua), the cart quote (quotePurchase) and payment accounts
-- (Config.ShopPayment) through the real purchase path
local Cfx = require("support.cfx")

after_each(function()
    assert.are.same({}, Cfx.takeErrors())
end)

local MALE = "mp_m_freemode_01"
local PURCHASE = "illenium-appearance:server:purchaseAppearance"
local QUOTE = "illenium-appearance:server:quotePurchase"

local function clothingStore(H)
    for i, store in ipairs(H.env.Config.Stores) do
        if store.type == "clothing" then
            return i, Cfx.vector3(store.coords.x, store.coords.y, store.coords.z)
        end
    end
end

-- Player 1 (CID1, $1000 cash, $500 bank) in a clothing store wearing top 5, pants 10
local function new(config)
    local H = Cfx.new({ config = config })
    local index, coords = clothingStore(H)
    H.store = index
    H.addPlayer(1, { citizenid = "CID1", cash = 1000, bank = 500, coords = coords })
    H.setAppearance("CID1", Cfx.appearance({ components = { [4] = 10, [11] = 5 } }))
    return H
end

local function look(H, changes)
    local appearance = H.getAppearance("CID1")
    for _, change in ipairs(changes) do
        appearance = Cfx.with(appearance, change[1], change[2], change[3], change[4])
    end
    return appearance
end

local function piece(kind, id, drawable, texture, extra)
    local p = { model = MALE, kind = kind, id = id, drawable = drawable, texture = texture or 0 }
    for key, value in pairs(extra or {}) do
        p[key] = value
    end
    return p
end

local function shopEvent(H)
    for _, event in ipairs(H.localEvents) do
        if event.name == "illenium-appearance:server:shopPurchased" then
            return event.args[2]
        end
    end
end

describe("Pricing.GetPiecePrice", function()
    local H = new()
    local Pricing, Config = H.env.Pricing, H.env.Config

    it("uses the slot price, the first matching item rule (ranges, gender, textures) and 0 for unpriced slots", function()
        Config.ClothingPrices.items = {
            { component = 11, gender = "female", drawables = { 20 }, price = 999 },
            { component = 11, drawables = { 20, { 30, 40 } }, textures = { 1 }, price = 300 },
            { component = 11, drawables = { { 30, 40 } }, price = 200 },
        }
        assert.are.equal(60, Pricing.GetPiecePrice(piece("component", 11, 5)))
        assert.are.equal(300, Pricing.GetPiecePrice(piece("component", 11, 20, 1)))
        assert.are.equal(60, Pricing.GetPiecePrice(piece("component", 11, 20, 0)))
        assert.are.equal(200, Pricing.GetPiecePrice(piece("component", 11, 35, 0)))
        assert.are.equal(0, Pricing.GetPiecePrice(piece("component", 3, 4)))
        Config.ClothingPrices.items = {}
    end)

    it("matches collection rules by the index inside the collection", function()
        Config.ClothingPrices.items = { { prop = 0, collection = "hats_pack", drawables = { { 0, 4 } }, price = 120 } }
        assert.are.equal(120, Pricing.GetPiecePrice(piece("prop", 0, 210, 0, { collection = "hats_pack", localIndex = 3 })))
        assert.are.equal(30, Pricing.GetPiecePrice(piece("prop", 0, 210, 0, { collection = "hats_pack", localIndex = 9 })))
        assert.are.equal(30, Pricing.GetPiecePrice(piece("prop", 0, 3)))
        Config.ClothingPrices.items = {}
    end)

    it("prefers the store's own prices, applies its multiplier to the global ones and rounds", function()
        local store = { prices = { multiplier = 1.25, items = { { component = 6, drawables = { 7 }, price = 15 } }, slots = { components = { [4] = 5 } } } }
        assert.are.equal(15, Pricing.GetPiecePrice(piece("component", 6, 7), store))
        assert.are.equal(5, Pricing.GetPiecePrice(piece("component", 4, 1), store))
        assert.are.equal(75, Pricing.GetPiecePrice(piece("component", 11, 1), store))
        assert.are.equal(50, Pricing.GetPiecePrice(piece("component", 6, 1), store))
    end)

    it("lets runtime overrides win, exact texture before every texture", function()
        local overrides = {
            [Pricing.Key(piece("component", 11, 5), "*")] = 10,
            [Pricing.Key(piece("component", 11, 5, 2))] = 7,
        }
        assert.are.equal(10, Pricing.GetPiecePrice(piece("component", 11, 5, 0), { prices = { multiplier = 3 } }, overrides))
        assert.are.equal(7, Pricing.GetPiecePrice(piece("component", 11, 5, 2), nil, overrides))
    end)
end)

describe("per-piece prices without clothing items", function()
    it("are off by default: only the store price is charged", function()
        local H = new()
        assert.is_true(H.callback(PURCHASE, 1, look(H, { { "component", 11, 20 } }), "clothing", H.store))
        assert.are.equal(900, H.cash(1))
    end)

    it("charge the store price plus every changed piece; removed props cost nothing", function()
        local H = new(function(Config)
            Config.ClothingPrices.perPiece = true
        end)
        H.setAppearance("CID1", Cfx.appearance({ components = { [4] = 10, [11] = 5 }, props = { [0] = 3 } }))
        local appearance = look(H, { { "component", 11, 20 }, { "component", 4, 12 }, { "prop", 0, -1 } })
        local quote = H.callback(QUOTE, 1, appearance, "clothing", H.store)
        assert.are.equal(100, quote.base)
        assert.are.equal(200, quote.total)
        assert.is_true(H.callback(PURCHASE, 1, appearance, "clothing", H.store))
        assert.are.equal(1000 - 200, H.cash(1))
        local statuses = {}
        for _, line in ipairs(shopEvent(H).pieces) do
            statuses[("%s:%d"):format(line.kind, line.id)] = { line.status, line.price }
        end
        assert.are.same({ ["component:4"] = { "buy", 40 }, ["component:11"] = { "buy", 60 }, ["prop:0"] = { "free", 0 } }, statuses)
    end)

    it("use runtime overrides set through the export, kept in the resource KVP", function()
        local H = new(function(Config)
            Config.ClothingPrices.perPiece = true
        end)
        assert.is_true(H.export("setClothingPrice", { model = MALE, kind = "component", id = 11, drawable = 20 }, 500))
        assert.is_truthy(H.kvp["illenium-appearance:clothingPrices"])
        assert.are.equal(500, H.export("getClothingPrice", { model = MALE, kind = "component", id = 11, drawable = 20, texture = 3 }))
        assert.is_false(H.export("setClothingPrice", { model = MALE, kind = "component", id = 11, drawable = 20 }, -1))
        assert.is_true(H.callback(PURCHASE, 1, look(H, { { "component", 11, 20 } }), "clothing", H.store))
        assert.are.equal(1000 - 600, H.cash(1))
    end)
end)

describe("quotePurchase", function()
    it("prices the cart like the purchase with clothing items without charging, taking or storing anything", function()
        local H = new(function(Config)
            Config.ClothingItems.enabled = true
        end)
        H.giveItem(1, "illenium_clothing", 1, { model = MALE, kind = "component", slotId = 6, drawable = 9, texture = 0 })
        local appearance = look(H, { { "component", 11, 20 }, { "component", 6, 9 }, { "component", 4, 0 } })
        local quote = H.callback(QUOTE, 1, appearance, "clothing", H.store)
        local statuses = {}
        for _, line in ipairs(quote.lines) do
            statuses[("%s:%d"):format(line.kind, line.id)] = line.status
        end
        assert.are.same({ ["component:11"] = "buy", ["component:6"] = "owned", ["component:4"] = "free" }, statuses)
        assert.are.equal(100 + 60, quote.total)
        assert.are.same({ "cash" }, quote.accounts)
        assert.are.equal(1000, H.cash(1))
        assert.are.equal(5, Cfx.slot(H.getAppearance("CID1"), "component", 11).drawable)
        assert.are.equal(1, #H.items(1, "illenium_clothing"))
        assert.is_true(H.callback(PURCHASE, 1, appearance, "clothing", H.store))
        assert.are.equal(1000 - quote.total, H.cash(1))
    end)

    it("says when the picked account cannot pay, as the purchase would find", function()
        local H = new(function(Config)
            Config.ShopPayment.accounts = { "cash", "bank" }
            Config.ClothingPrices.perPiece = true
            Config.ClothingPrices.slots.components[11] = 600
        end)
        local appearance = look(H, { { "component", 11, 20 } })
        local cash = H.callback(QUOTE, 1, appearance, "clothing", H.store)
        assert.are.same({ "cash", 700, false }, { cash.account, cash.total, cash.short })
        local bank = H.callback(QUOTE, 1, appearance, "clothing", H.store, "bank") -- holds 500
        assert.are.same({ "bank", 700, true }, { bank.account, bank.total, bank.short })
        assert.is_nil((H.callback(QUOTE, 1, appearance, "clothing", H.store, "savings")))
    end)

    it("answers only the base for other shops and nothing for unknown shops", function()
        local H = new()
        local quote = H.callback(QUOTE, 1, H.getAppearance("CID1"), "barber", nil)
        assert.are.equal(100, quote.total)
        assert.are.same({}, quote.lines)
        assert.is_nil((H.callback(QUOTE, 1, H.getAppearance("CID1"), "casino", nil)))
    end)
end)

describe("pricePieces (grid prices)", function()
    local PRICES = "illenium-appearance:server:pricePieces"
    local pants = { { drawable = 0, texture = 0 }, { drawable = 3, texture = 0 }, { drawable = 10, texture = 0 } }

    it("prices each drawable like the quote: free pieces 0, item rules before slot prices", function()
        local H = new(function(Config)
            Config.ClothingItems.enabled = true
            Config.ClothingPrices.items = { { component = 4, drawables = { { 3, 3 } }, price = 250 } }
        end)
        assert.are.same({ 0, 250, 40 }, H.callback(PRICES, 1, MALE, "component", 4, pants, "clothing", H.store))
        -- The quote charges what the grid showed for the same piece
        local quote = H.callback(QUOTE, 1, look(H, { { "component", 4, 3 } }), "clothing", H.store)
        assert.are.equal(100 + 250, quote.total)
    end)

    it("prices without clothing items only when the store prices per piece", function()
        local perPiece = new(function(Config)
            Config.ClothingPrices.perPiece = true
        end)
        -- Free pieces (Config.ClothingItems.freePieces) cost nothing here too, as in priceChangedPieces
        assert.are.same({ 0, 40, 40 }, perPiece.callback(PRICES, 1, MALE, "component", 4, pants, "clothing", perPiece.store))
        local H = new()
        assert.is_nil((H.callback(PRICES, 1, MALE, "component", 4, pants, "clothing", H.store)))
        assert.is_nil((perPiece.callback(PRICES, 1, MALE, "component", 4, pants, "barber", nil)))
    end)
end)

describe("payment accounts", function()
    it("charge the account the player picked when the server offers it", function()
        local H = new(function(Config)
            Config.ShopPayment.accounts = { "cash", "bank" }
        end)
        assert.is_true(H.callback(PURCHASE, 1, look(H, { { "component", 11, 20 } }), "clothing", H.store, "bank"))
        assert.are.equal(1000, H.cash(1))
        assert.are.equal(400, H.players[1].bank)
        assert.are.equal("bank", shopEvent(H).account)
    end)

    it("refuse an account the server does not offer, charging nothing", function()
        local H = new()
        assert.is_false(H.callback(PURCHASE, 1, look(H, { { "component", 11, 20 } }), "clothing", H.store, "bank"))
        assert.are.equal(1000, H.cash(1))
        assert.are.equal(500, H.players[1].bank)
        assert.are.equal(5, Cfx.slot(H.getAppearance("CID1"), "component", 11).drawable)
    end)
end)
