-- luacheck: ignore
-- Staff mode of the clothing stores (shared/stock.lua, server/staffmode.lua): what a store sells holds for the purchase,
-- and only staff change it or the arms of a top
local Cfx = require("support.cfx")

after_each(function()
    assert.are.same({}, Cfx.takeErrors())
end)

local MALE = "mp_m_freemode_01"
local STOCK, ARMS = "illenium-appearance:server:staffStock", "illenium-appearance:server:staffArms"
local QUOTE, PERMISSIONS = "illenium-appearance:server:quotePurchase", "illenium-appearance:server:GetPlayerPermissions"

-- Player 1 is staff, player 2 a customer in the same store, wearing top 5
local function new(files)
    local H = Cfx.new({ config = function(Config) Config.ClothingPrices.perPiece = true end, before = function(H)
        for path, text in pairs(files or {}) do H.resourceFiles[path] = text end
    end })
    for i, store in ipairs(H.env.Config.Stores) do
        if store.type == "clothing" then
            H.store = i
            local coords = Cfx.vector3(store.coords.x, store.coords.y, store.coords.z)
            H.addPlayer(1, { citizenid = "STAFF", cash = 1000, coords = coords, aces = { ["command.appearancestaff"] = true } })
            H.addPlayer(2, { citizenid = "CID2", cash = 1000, coords = coords })
            break
        end
    end
    H.setAppearance("CID2", Cfx.appearance({ components = { [11] = 5 } }))
    return H
end

local function status(H, drawable, extra)
    local look = Cfx.with(H.getAppearance("CID2"), "component", 11, drawable, 0)
    for key, value in pairs(extra or {}) do
        Cfx.slot(look, "component", 11)[key] = value
    end
    local quote = H.callback(QUOTE, 2, look, "clothing", H.store, "cash")
    return #quote.lines > 0 and quote.lines[1].status or "refused"
end

local addon = { drawable = 410, texture = 0, collection = "pack", localIndex = 3, collectionDrawable = 410 }

describe("staff mode", function()
    it("tells only staff that they are", function()
        local H = new()
        assert.is_true(H.callback(PERMISSIONS, 1).staff)
        assert.is_false(H.callback(PERMISSIONS, 2).staff)
        H.env.Config.StaffMode.enabled = false
        assert.is_false(H.callback(PERMISSIONS, 1).staff)
    end)

    it("takes a piece off sale and puts it back, for the purchase too", function()
        local H = new()
        assert.are.equal("buy", status(H, 20))
        assert.is_true(H.callback(STOCK, 1, H.store, MALE, "component", 11, { { drawable = 20 } }, false))
        assert.are.equal("refused", status(H, 20))
        assert.are.equal("buy", status(H, 21))
        assert.is_true(H.callback(STOCK, 1, H.store, MALE, "component", 11, { { drawable = 20 } }, true))
        assert.are.equal("buy", status(H, 20))
        assert.are.same({}, H.env.Stock.data.stores)
    end)

    it("knows an add-on piece by its pack after the numbers moved, and one sent without its pack by its number", function()
        local H = new()
        assert.is_true(H.callback(STOCK, 1, H.store, MALE, "component", 11, { addon }, false))
        assert.are.equal("refused", status(H, 412, { collection = "pack", localIndex = 3, collectionDrawable = 412 }))
        assert.are.equal("buy", status(H, 410, { collection = "pack", localIndex = 1, collectionDrawable = 410 }))
        assert.are.equal("refused", status(H, 410))
    end)

    it("belongs to one store and survives a restart", function()
        local H = new()
        H.callback(STOCK, 1, H.store, MALE, "component", 11, { { drawable = 20 } }, false)
        local again = new({ ["data/stock.json"] = H.resourceFiles["data/stock.json"] })
        assert.are.equal("refused", status(again, 20))
        for i, store in ipairs(again.env.Config.Stores) do
            local hidden = again.env.Stock.IsHidden(store, { model = MALE, kind = "component", id = 11, drawable = 20, texture = 0 })
            assert.are.equal(i == again.store, hidden)
        end
    end)

    it("refuses customers and slots without stock", function()
        local H = new()
        assert.is_false(H.callback(STOCK, 2, H.store, MALE, "component", 11, { { drawable = 20 } }, false))
        assert.is_false(H.callback(STOCK, 1, H.store, MALE, "component", 3, { { drawable = 20 } }, false))
        assert.is_false(H.callback(STOCK, 1, H.store, MALE, "component", 11, {}, false))
        assert.is_false(H.callback(STOCK, 1, 9999, MALE, "component", 11, { { drawable = 20 } }, false))
        assert.are.equal("buy", status(H, 20))
        assert.is_nil((H.callback(ARMS, 2, "male", 20, { drawable = 4 })))
        assert.is_nil(H.env.Config.AutoArmsOverrides.male[20])
    end)

    it("saves the arms of a top for everybody and forgets them again", function()
        local H = new()
        local before = H.env.Config.AutoArmsOverrides.male[20]
        assert.is_table(H.callback(ARMS, 1, "male", 20, { drawable = 4, texture = 0 }))
        assert.are.equal(4, H.env.Config.AutoArmsOverrides.male[20].drawable)
        -- The same add-on top under another number replaces its earlier choice
        H.callback(ARMS, 1, "male", 410, { drawable = 6, c = "pack", l = 3 })
        H.callback(ARMS, 1, "male", 412, { drawable = 7, c = "pack", l = 3 })
        assert.are.equal(7, H.env.ArmsData.FindByCollection("male", "pack", 3).drawable)
        assert.is_table(H.callback(ARMS, 1, "male", 412, { drawable = 7, c = "pack", l = 3, reset = true }))
        assert.is_nil(H.env.ArmsData.FindByCollection("male", "pack", 3))
        assert.is_table(H.callback(ARMS, 1, "male", 20, { drawable = 4, reset = true }))
        assert.are.equal(before, H.env.Config.AutoArmsOverrides.male[20])
        assert.is_nil((H.callback(ARMS, 1, "male", 20, { drawable = 4, reset = true })))
    end)
end)
