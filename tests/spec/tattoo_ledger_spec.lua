-- luacheck: ignore
-- server/server.lua tattoo ledger: payForTattoo charges each tattoo once per shop visit, re-adding a paid or owned tattoo
-- is free, a cancel refunds the whole visit, a save refunds what was not kept, nothing is refunded without a ledger, and
-- parallel requests cannot charge twice or pay into a settled visit
local Cfx = require("support.cfx")

after_each(function()
    assert.are.same({}, Cfx.takeErrors())
end)

local PAY = "illenium-appearance:server:payForTattoo"
local PURCHASE = "illenium-appearance:server:purchaseAppearance"
local CANCEL = "illenium-appearance:server:cancelTattoos"
local SAVE = "illenium-appearance:server:saveAppearance"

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

-- Player 1 (CID1, $1000) standing in the first tattoo shop with a stored freemode look
local function new(config, stored, framework)
    local H = Cfx.new({ config = config, framework = framework })
    local index, coords = storeIndex(H, "tattoo")
    H.tattooStore = index
    H.addPlayer(1, { citizenid = "CID1", cash = 1000, coords = coords })
    if stored ~= false then
        H.setAppearance("CID1", stored or Cfx.appearance())
    end
    return H
end

local function ref(H, name)
    local tattoo = Cfx.tattoo(H, name)
    return { zone = tattoo.zone, name = tattoo.name }
end

local function pay(H, name)
    return H.callback(PAY, 1, ref(H, name), H.tattooStore)
end

local function buy(H, names, appearance)
    appearance = appearance or Cfx.deepCopy(H.getAppearance("CID1"))
    appearance.tattoos = Cfx.tattoos(H, names)
    return H.callback(PURCHASE, 1, appearance, "tattoo", H.tattooStore)
end

local function storedNames(H)
    local names = {}
    for _, list in pairs(H.getAppearance("CID1").tattoos or {}) do
        for _, tattoo in ipairs(list) do
            names[#names + 1] = tattoo.name
        end
    end
    table.sort(names)
    return names
end

describe("tattoo ledger", function()
    it("charges a tattoo once per visit and re-adding it is free", function()
        local H = new()
        assert.is_true(pay(H, "TAT_AR_000"))
        assert.are.equal(900, H.cash(1))
        assert.are.equal(1, H.notifiedKey(1, "purchase.tattoo.success"))
        -- removed and re-added in the same visit
        assert.is_true(pay(H, "TAT_AR_000"))
        assert.are.equal(900, H.cash(1))
        assert.is_true(pay(H, "TAT_AR_001"))
        assert.are.equal(800, H.cash(1))
    end)

    it("prices from the tattoo's cost, else the store's cost, else TattooCost", function()
        local H = new(function(Config)
            Config.Tattoos.ZONE_TORSO[1].cost = 250 -- TAT_AR_000
        end)
        assert.is_true(pay(H, "TAT_AR_000"))
        assert.are.equal(750, H.cash(1))
        H.env.Config.Stores[H.tattooStore].cost = 40
        assert.is_true(pay(H, "TAT_AR_001"))
        assert.are.equal(710, H.cash(1))
    end)

    it("uses the store the player is at, not the index the client sends", function()
        local H = new()
        local other = storeIndex(H, "tattoo", 2)
        H.env.Config.Stores[other].cost = 1
        assert.is_true(H.callback(PAY, 1, ref(H, "TAT_AR_000"), other))
        assert.are.equal(900, H.cash(1))
    end)

    it("is free for tattoos the character already owns", function()
        local H = new(nil, Cfx.appearance({ tattoos = {} }))
        H.setAppearance("CID1", Cfx.appearance({ tattoos = Cfx.tattoos(H, { "TAT_AR_000" }) }))
        assert.is_true(pay(H, "TAT_AR_000"))
        assert.are.equal(1000, H.cash(1))
    end)

    it("refuses unknown tattoos without charging", function()
        local H = new()
        assert.is_false(H.callback(PAY, 1, { zone = "ZONE_TORSO", name = "NOT_A_TATTOO" }, H.tattooStore))
        assert.is_false(H.callback(PAY, 1, { zone = "ZONE_HEAD", name = "TAT_AR_000" }, H.tattooStore))
        assert.is_false(H.callback(PAY, 1, "TAT_AR_000", H.tattooStore))
        assert.are.equal(1000, H.cash(1))
    end)

    it("refuses a tattoo the player cannot afford and lets it be paid later", function()
        local H = new()
        H.players[1].cash = 50
        assert.is_false(pay(H, "TAT_AR_000"))
        assert.are.equal(1, H.notifiedKey(1, "purchase.tattoo.failure"))
        H.players[1].cash = 500
        assert.is_true(pay(H, "TAT_AR_000"))
        assert.are.equal(400, H.cash(1))
    end)

    it("refunds everything paid in the visit on cancel, once", function()
        local H = new()
        pay(H, "TAT_AR_000")
        pay(H, "TAT_AR_001")
        assert.are.equal(800, H.cash(1))
        H.emitNet(CANCEL, 1)
        assert.are.equal(1000, H.cash(1))
        assert.are.equal(1, H.notifiedKey(1, "purchase.tattoo.refund"))
        H.emitNet(CANCEL, 1)
        assert.are.equal(1000, H.cash(1))
    end)

    it("keeps paid tattoos on save and refunds the removed ones", function()
        local H = new()
        pay(H, "TAT_AR_000")
        pay(H, "TAT_AR_001")
        assert.is_true(buy(H, { "TAT_AR_000" }))
        assert.are.equal(900, H.cash(1))
        assert.are.same({ "TAT_AR_000" }, storedNames(H))
        -- the visit is over: a late cancel refunds nothing
        H.emitNet(CANCEL, 1)
        assert.are.equal(900, H.cash(1))
    end)

    it("never refunds without a ledger", function()
        local H = new()
        H.emitNet(CANCEL, 1)
        assert.is_true(buy(H, {}))
        assert.are.equal(1000, H.cash(1))
        assert.are.same({}, H.notified(1, "inform"))
    end)

    it("drops unpaid tattoos on save and re-applies the stored look", function()
        local H = new()
        pay(H, "TAT_AR_000")
        assert.is_true(buy(H, { "TAT_AR_000", "TAT_AR_001" }))
        assert.are.same({ "TAT_AR_000" }, storedNames(H))
        local corrections = H.clientEventsFor(1, "illenium-appearance:client:setPlayerAppearance")
        assert.are.equal(1, #corrections)
        assert.are.equal(1, H.notifiedKey(1, "saveRejected"))
    end)

    it("refunds the visit when the purchase is refused", function()
        local H = new()
        pay(H, "TAT_AR_000")
        local female = Cfx.appearance({ model = "mp_f_freemode_01" })
        assert.is_false(buy(H, { "TAT_AR_000" }, female))
        assert.are.equal(1000, H.cash(1))
        assert.are.same({}, storedNames(H))
    end)

    it("keeps paid tattoos in character creation and refunds the rest", function()
        local H = new(nil, false)
        pay(H, "TAT_AR_000")
        pay(H, "TAT_AR_001")
        H.emitNet(SAVE, 1, Cfx.appearance({ tattoos = Cfx.tattoos(H, { "TAT_AR_000" }) }))
        assert.are.same({ "TAT_AR_000" }, storedNames(H))
        assert.are.equal(900, H.cash(1))
    end)

    it("forgets the visit when the player leaves", function()
        local H = new()
        pay(H, "TAT_AR_000")
        H.dropPlayer(1)
        H.addPlayer(1, { citizenid = "CID1", cash = 900 })
        H.emitNet(CANCEL, 1)
        assert.are.equal(900, H.cash(1))
    end)

    it("gives the money back to the character that paid when it logs out or the resource stops mid-visit", function()
        local H = new()
        pay(H, "TAT_AR_000")
        H.emit("QBCore:Server:OnPlayerUnload", nil, 1)
        assert.are.equal(1000, H.cash(1))
        pay(H, "TAT_AR_000")
        H.emit("onResourceStop", nil, H.env.GetCurrentResourceName())
        assert.are.equal(1000, H.cash(1))
        pay(H, "TAT_AR_000")
        H.dropPlayer(1)
        assert.are.equal(1, #H.notified(1, "inform") - 2)

        for _, case in ipairs({ { "esx", "esx:playerDropped", { 1 } }, { "ox", "ox:playerLogout", { 1, 1, 1 } } }) do
            H = new(nil, false, case[1])
            assert.is_true(pay(H, "TAT_AR_000"))
            H.emit(case[2], nil, table.unpack(case[3]))
            assert.are.equal(1000, H.cash(1), case[1])
        end
    end)

    describe("parallel requests", function()
        it("charge a tattoo once when two requests overlap", function()
            local H = new()
            local gate = H.gate()
            H.hooks.removeMoney = function()
                gate.wait()
            end
            local first = H.callbackAsync(PAY, 1, ref(H, "TAT_AR_000"), H.tattooStore)
            local second = H.callbackAsync(PAY, 1, ref(H, "TAT_AR_000"), H.tattooStore)
            H.settle()
            -- the second request waits for the running payment and answers its result without charging
            assert.is_true(not second.done)
            gate.open()
            assert.is_true(H.result(first))
            assert.is_true(H.result(second))
            assert.are.equal(900, H.cash(1))
        end)

        it("answer a failed overlapping payment with its failure", function()
            local H = new()
            H.players[1].cash = 50
            local gate = H.gate()
            H.hooks.removeMoney = function()
                gate.wait()
            end
            local first = H.callbackAsync(PAY, 1, ref(H, "TAT_AR_000"), H.tattooStore)
            local second = H.callbackAsync(PAY, 1, ref(H, "TAT_AR_000"), H.tattooStore)
            H.settle()
            gate.open()
            assert.is_false(H.result(first))
            assert.is_false(H.result(second))
            assert.are.equal(50, H.cash(1))
        end)

        it("do not pay into a visit cancelled while the ledger loads", function()
            local H = new()
            local gate = H.gate()
            H.hooks.query = function(sql)
                if sql:find("^SELECT skin FROM playerskins") then
                    gate.wait()
                end
            end
            local payment = H.callbackAsync(PAY, 1, ref(H, "TAT_AR_000"), H.tattooStore)
            H.settle()
            H.emitNet(CANCEL, 1)
            H.hooks.query = nil
            gate.open()
            assert.is_false(H.result(payment))
            assert.are.equal(1000, H.cash(1))
        end)

        it("give a charge back that completes after the visit was cancelled", function()
            local H = new()
            local gate = H.gate()
            H.hooks.removeMoney = function()
                gate.wait()
            end
            local payment = H.callbackAsync(PAY, 1, ref(H, "TAT_AR_000"), H.tattooStore)
            H.settle()
            H.emitNet(CANCEL, 1)
            gate.open()
            assert.is_false(H.result(payment))
            assert.are.equal(1000, H.cash(1))
        end)

        it("do not refund twice when a cancel arrives while the save runs", function()
            local H = new()
            pay(H, "TAT_AR_000")
            pay(H, "TAT_AR_001")
            local gate = H.gate()
            H.hooks.query = function(sql)
                if sql:find("^SELECT skin FROM playerskins") then
                    gate.wait()
                end
            end
            local save = H.callbackAsync(PURCHASE, 1, Cfx.appearance({ tattoos = Cfx.tattoos(H, { "TAT_AR_000" }) }), "tattoo", H.tattooStore)
            H.settle()
            H.emitNet(CANCEL, 1)
            H.hooks.query = nil
            gate.open()
            assert.is_true(H.result(save))
            assert.are.equal(900, H.cash(1))
            assert.are.same({ "TAT_AR_000" }, storedNames(H))
        end)
    end)
end)
