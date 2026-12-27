-- luacheck: ignore
-- Staff mode of the clothing stores (shared/stock.lua, server/staffmode.lua): what a store sells holds for the purchase,
-- and only staff change it or the arms of a top
local Cfx = require("support.cfx")

after_each(function()
    assert.are.same({}, Cfx.takeErrors())
end)

local MALE = "mp_m_freemode_01"
local STOCK, ARMS = "illenium-appearance:server:staffStock", "illenium-appearance:server:staffArms"
local PIECE, SAVE = "illenium-appearance:server:staffPiece", "illenium-appearance:server:staffSavePiece"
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

    it("names and prices a piece in every store, and puts the usual ones back", function()
        local H = new()
        local usual = H.callback(PIECE, 1, H.store, MALE, "component", 11, { drawable = 20 }).usualPrice
        assert.is_true(H.callback(SAVE, 1, MALE, "component", 11, { drawable = 20 }, { name = "  Mechanic jacket ", price = 1234, colour = "#4a80c0" }))
        local look = Cfx.with(H.getAppearance("CID2"), "component", 11, 20, 0)
        local line = H.callback(QUOTE, 2, look, "clothing", H.store, "cash").lines[1]
        assert.are.equal(1234, line.price)
        local now = H.callback(PIECE, 1, H.store, MALE, "component", 11, { drawable = 20 })
        assert.are.equal(1234, now.price)
        assert.are.equal(usual, now.usualPrice)
        assert.are.same({ { name = "ballas", label = "Ballas", type = "gang" }, { name = "mechanic", label = "Mechanic", type = "job" }, { name = "police", label = "Police", type = "job" } }, now.groups)
        assert.are.equal("#4a80c0", H.env.Pieces.Find({ model = MALE, kind = "component", id = 11, drawable = 20 }).colour)
        assert.are.equal("Mechanic jacket", H.env.Pieces.Find({ model = MALE, kind = "component", id = 11, drawable = 20 }).name)
        assert.is_true(H.callback(SAVE, 1, MALE, "component", 11, { drawable = 20 }, {}))
        assert.is_nil(H.callback(PIECE, 1, H.store, MALE, "component", 11, { drawable = 20 }).price)
        assert.are.same({}, H.env.Pieces.data.pieces)
    end)

    it("sells a piece only to the jobs it is for", function()
        local H = new()
        assert.is_true(H.callback(SAVE, 1, MALE, "component", 11, addon, { jobs = { "police", "police" } }))
        assert.are.equal("refused", status(H, 410))
        assert.are.equal("refused", status(H, 412, { collection = "pack", localIndex = 3, collectionDrawable = 412 }))
        H.players[2].job = { name = "police", grade = { level = 0 } }
        assert.are.equal("buy", status(H, 410))
        local again = new({ ["data/pieces.json"] = H.resourceFiles["data/pieces.json"] })
        assert.are.equal("refused", status(again, 410))
    end)

    it("refuses bad writing and customers", function()
        local H = new()
        local function save(src, data)
            return H.callback(SAVE, src, MALE, "component", 11, { drawable = 20 }, data)
        end
        assert.is_false(save(2, { price = 0 }))
        assert.is_false(save(1, { price = -1 }))
        assert.is_false(save(1, { price = 0 / 0 }))
        assert.is_false(save(1, { name = ("x"):rep(41) }))
        assert.is_false(save(1, { jobs = { {} } }))
        assert.is_false(save(1, { colour = "blue" }))
        assert.is_false(save(1, "free"))
        assert.is_nil((H.callback(PIECE, 2, H.store, MALE, "component", 11, { drawable = 20 })))
        assert.are.same({}, H.env.Pieces.data.pieces)
        assert.are.same({}, H.env.Prices.GetOverrides())
    end)

    it("sells outfits in one store, to the ped they fit, until they are taken off sale", function()
        local H = new()
        local SAVE_OUTFIT, DELETE, LIST = "illenium-appearance:server:staffSaveOutfit", "illenium-appearance:server:staffDeleteOutfit", "illenium-appearance:server:storeOutfits"
        local look = Cfx.with(H.getAppearance("CID2"), "component", 11, 20, 0)
        local function save(src, name)
            return H.callback(SAVE_OUTFIT, src, H.store, name, MALE, look.components, look.props)
        end
        assert.is_false((save(2, "Sunday")))
        assert.is_false((save(1, "   ")))
        local id = save(1, " Sunday ")
        assert.is_number(id)
        local _, taken = save(1, "SUNDAY")
        assert.are.equal("exists", taken)
        local outfits = H.callback(LIST, 2, H.store, MALE)
        assert.are.equal(1, #outfits)
        assert.are.equal("Sunday", outfits[1].name)
        for _, component in ipairs(outfits[1].components) do
            assert.is_true(component.component_id ~= 0 and component.component_id ~= 2)
        end
        assert.are.same({}, H.callback(LIST, 2, H.store, "mp_f_freemode_01"))
        assert.are.same({}, H.callback(LIST, 2, H.store + 1, MALE))
        local again = new({ ["data/storeoutfits.json"] = H.resourceFiles["data/storeoutfits.json"] })
        assert.are.equal(1, #again.callback(LIST, 2, again.store, MALE))
        -- A piece the store does not sell makes no outfit
        H.callback(STOCK, 1, H.store, MALE, "component", 11, { { drawable = 20 } }, false)
        local _, reason = save(1, "Monday")
        assert.are.equal("notSold", reason)
        assert.is_false(H.callback(DELETE, 2, H.store, id))
        assert.is_true(H.callback(DELETE, 1, H.store, id))
        assert.is_false(H.callback(DELETE, 1, H.store, id))
        assert.are.same({}, H.callback(LIST, 2, H.store, MALE))
    end)
end)
