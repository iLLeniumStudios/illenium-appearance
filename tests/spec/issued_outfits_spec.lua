-- luacheck: ignore
-- server/issuedoutfits.lua (Config.IssuedOutfits): work outfits handed out as items, worn only by their holder while in
-- the group at an allowed grade, taken away on leaving, locked in the holder's ox_inventory
local Cfx = require("support.cfx")

after_each(function()
    assert.are.same({}, Cfx.takeErrors())
end)

local ITEM = "illenium_uniform"
local ISSUE = "illenium-appearance:server:issueOutfit"
local LOADED = "illenium-appearance:server:issuedOutfitsLoaded"

-- Player 1 (CID1): police grade 2, male freemode ped
local function new(config, spec)
    local H = Cfx.new({
        config = function(Config, H)
            Config.IssuedOutfits.enabled = true
            if config then
                config(Config, H)
            end
        end
    })
    spec = spec or {}
    spec.citizenid = "CID1"
    spec.job = spec.job or { name = "police", grade = 2 }
    H.addPlayer(1, spec)
    H.setAppearance("CID1", Cfx.appearance({}))
    return H
end

local POLICE = { group = "police", groupType = "job", outfitName = "Short Sleeve" }

describe("issued outfits", function()
    it("hand out a Config.Outfits work outfit as a named item that names the outfit, not its clothes", function()
        local H = new()
        assert.is_true(H.callback(ISSUE, 1, POLICE))
        local items = H.items(1, ITEM)
        assert.are.equal(1, #items)
        local metadata = items[1].metadata
        assert.are.equal("police · Short Sleeve", metadata.label)
        assert.are.equal("CID1", metadata.issuedTo)
        assert.are.equal("Short Sleeve", metadata.outfitName)
        assert.is_nil(metadata.outfitData)
    end)

    it("refuse outfits of groups the player is not in, grades the outfit does not allow, and past the limit", function()
        local H = new()
        local ok, reason = H.callback(ISSUE, 1, { group = "ambulance", groupType = "job", outfitName = "Short Sleeve" })
        assert.is_false(ok)
        assert.are.equal("notMember", reason)
        H.advance(1000)
        ok, reason = H.callback(ISSUE, 1, { group = "police", groupType = "job", outfitName = "Nope" })
        assert.are.equal("gone", reason)
        local low = new(nil, { job = { name = "police", grade = 9 } })
        ok, reason = low.callback(ISSUE, 1, POLICE)
        assert.are.equal("notAllowed", reason)
        for _ = 1, 3 do
            H.advance(1000)
            assert.is_true(H.callback(ISSUE, 1, POLICE))
        end
        H.advance(1000)
        ok, reason = H.callback(ISSUE, 1, POLICE)
        assert.are.equal("limit", reason)
        assert.are.equal(3, H.items(1, ITEM)[1].count)
    end)

    it("put the outfit on as a uniform when the holder uses it", function()
        local H = new()
        H.callback(ISSUE, 1, POLICE)
        H.useItem(1, H.items(1, ITEM)[1].slot)
        local events = H.clientEventsFor(1, "illenium-appearance:client:loadJobOutfit")
        assert.are.equal(1, #events)
        assert.are.equal("Short Sleeve", events[1][1].name)
        assert.are.equal(24, events[1][1].outfitData.pants.item)
        assert.are.equal(1, #H.items(1, ITEM))
    end)

    it("refuse another character's item and revoke items of a group the holder left", function()
        local H = new()
        H.giveItem(1, ITEM, 1, { issuedTo = "CID9", group = "police", groupType = "job", outfitName = "Short Sleeve" })
        H.useItem(1, H.items(1, ITEM)[1].slot)
        assert.are.same({}, H.clientEventsFor(1, "illenium-appearance:client:loadJobOutfit"))
        assert.are.equal(1, H.notifiedKey(1, "issuedOutfits.notYours"))

        local left = new()
        left.callback(ISSUE, 1, POLICE)
        left.players[1].job = { name = "unemployed", grade = 0 }
        left.emitNet(LOADED, 1)
        assert.are.same({}, left.items(1, ITEM))
    end)

    it("keep items while the player wears another ped", function()
        local H = new()
        H.callback(ISSUE, 1, POLICE)
        H.setPedModel(1, "a_m_y_hipster_01")
        H.emitNet(LOADED, 1)
        assert.are.equal(1, #H.items(1, ITEM))
    end)

    it("lock the item in its holder's ox_inventory", function()
        local H = new()
        local hook = H.oxHooks[1]
        assert.are.equal("swapItems", hook.event)
        assert.is_true(hook.options.itemFilter[ITEM])
        assert.is_true(hook.fn({ fromInventory = 1, toInventory = 1 }))
        assert.is_false(hook.fn({ fromInventory = 1, toInventory = 2 }))
        assert.is_false(hook.fn({ fromInventory = 1, toInventory = "newdrop" }))
    end)

    it("are off by default", function()
        local H = Cfx.new()
        H.addPlayer(1, { citizenid = "CID1", job = { name = "police", grade = 2 } })
        assert.has_error(function()
            H.callback(ISSUE, 1, POLICE)
        end)
        assert.are.same({}, H.oxHooks)
    end)
end)
