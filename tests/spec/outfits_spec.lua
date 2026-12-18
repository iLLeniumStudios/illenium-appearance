-- luacheck: ignore
-- server/server.lua player outfits: save (names, limit, hair and makeup from the stored look), rename rules, share codes
-- and sharing with a nearby player
local Cfx = require("support.cfx")

after_each(function()
    assert.are.same({}, Cfx.takeErrors())
end)

local MALE = "mp_m_freemode_01"
local RENAME = "illenium-appearance:server:renameOutfit"
local GET = "illenium-appearance:server:getOutfits"
local SAVE_OUTFIT = "illenium-appearance:server:saveOutfit"
local GENERATE = "illenium-appearance:server:generateOutfitCode"
local IMPORT = "illenium-appearance:server:importOutfitCode"
local SHARE = "illenium-appearance:server:shareOutfit"
local RESPOND = "illenium-appearance:server:respondOutfitShare"
local REQUEST = "illenium-appearance:client:outfitShareRequest"

local CLOTHES = Cfx.appearance({ components = { [11] = 5 } })

-- Players 1 (CID1) and 2 (CID2) standing next to each other, both male freemode
local function new(config)
    local H = Cfx.new({ config = config })
    H.addPlayer(1, { citizenid = "CID1", coords = Cfx.vector3(100, 100, 30) })
    H.addPlayer(2, { citizenid = "CID2", coords = Cfx.vector3(102, 100, 30) })
    H.setAppearance("CID1", Cfx.appearance({ hair = { style = 7, texture = 1, color = 2, highlight = 3 } }))
    return H
end

local function saveOutfit(H, src, name)
    H.emitNet(SAVE_OUTFIT, src, name, MALE, CLOTHES.components, CLOTHES.props)
end

local function outfitNames(H, src)
    local names = {}
    for _, outfit in ipairs(H.callback(GET, src)) do
        names[#names + 1] = outfit.name
    end
    return names
end

local function outfitId(H, src, name)
    for _, outfit in ipairs(H.callback(GET, src)) do
        if outfit.name == name then
            return outfit.id
        end
    end
end

local function shareRequest(H, target)
    local requests = H.clientEventsFor(target, REQUEST)
    return requests[#requests] and requests[#requests][1]
end

describe("player outfits", function()
    describe("saving", function()
        it("refuses a name the character already uses, in any case", function()
            local H = new()
            saveOutfit(H, 1, "Work")
            saveOutfit(H, 1, "WORK")
            assert.are.same({ "Work" }, outfitNames(H, 1))
        end)

        it("stops at Config.MaxOutfits", function()
            local H = new(function(Config)
                Config.MaxOutfits = 2
            end)
            saveOutfit(H, 1, "One")
            saveOutfit(H, 1, "Two")
            saveOutfit(H, 1, "Three")
            assert.are.same({ "One", "Two" }, outfitNames(H, 1))
            assert.are.equal(1, H.notifiedKey(1, "outfits.save.limit"))
        end)

        it("refuses malformed outfit data", function()
            local H = new()
            H.emitNet(SAVE_OUTFIT, 1, "Bad", MALE, "components", {})
            H.emitNet(SAVE_OUTFIT, 1, "", MALE, {}, {})
            H.emitNet(SAVE_OUTFIT, 1, string.rep("x", 51), MALE, {}, {})
            assert.are.same({}, outfitNames(H, 1))
        end)

        it("stores hair from the character's stored look, never from the client (OutfitsIncludeHairAndMakeup)", function()
            local H = new(function(Config)
                Config.OutfitsIncludeHairAndMakeup = true
            end)
            saveOutfit(H, 1, "Hair")
            local row = H.dbTable("player_outfits")[1]
            assert.are.same({ style = 7, texture = 1, color = 2, highlight = 3 }, Cfx.json.decode(row.hair))
        end)
    end)

    describe("renaming", function()
        local H
        before_each(function()
            H = new()
            saveOutfit(H, 1, "Work")
            saveOutfit(H, 1, "Party")
            saveOutfit(H, 2, "Theirs")
        end)

        it("renames the character's own outfit and its cached list", function()
            assert.is_true(H.callback(RENAME, 1, outfitId(H, 1, "Work"), "Office"))
            assert.are.same({ "Office", "Party" }, outfitNames(H, 1))
        end)

        it("refuses a name another outfit of the character has, in any case", function()
            assert.are.same({ false, "exists" }, { H.callback(RENAME, 1, outfitId(H, 1, "Work"), "party") })
            assert.are.same({ "Work", "Party" }, outfitNames(H, 1))
        end)

        it("accepts the same name and a change of case on the same outfit", function()
            local id = outfitId(H, 1, "Work")
            local queries = #H.queries
            assert.is_true(H.callback(RENAME, 1, id, "Work"))
            for i = queries + 1, #H.queries do
                assert.is_nil(H.queries[i].sql:find("^UPDATE"))
            end
            assert.is_true(H.callback(RENAME, 1, id, "WORK"))
            assert.are.same({ "WORK", "Party" }, outfitNames(H, 1))
        end)

        it("cannot rename another character's outfit", function()
            assert.is_false(H.callback(RENAME, 1, outfitId(H, 2, "Theirs"), "Mine"))
            assert.are.same({ "Theirs" }, outfitNames(H, 2))
        end)

        it("validates names by characters: empty, too long and non-strings are refused, 50 accented letters fit", function()
            local id = outfitId(H, 1, "Work")
            assert.is_false(H.callback(RENAME, 1, id, ""))
            assert.is_false(H.callback(RENAME, 1, id, string.rep("x", 51)))
            assert.is_false(H.callback(RENAME, 1, id, { "x" }))
            assert.is_false(H.callback(RENAME, 1, "x", "Name"))
            local accented = string.rep("é", 50)
            assert.is_true(H.callback(RENAME, 1, id, accented))
        end)
    end)

    describe("share codes", function()
        it("are generated once per own outfit and imported by other characters", function()
            local H = new()
            saveOutfit(H, 1, "Work")
            local id = outfitId(H, 1, "Work")
            local code = H.callback(GENERATE, 1, id)
            assert.are.equal(H.env.Config.OutfitCodeLength, #code)
            assert.are.equal(code, H.callback(GENERATE, 1, id))
            assert.is_nil((H.callback(GENERATE, 2, id)))

            assert.is_nil((H.callback(IMPORT, 1, "Copy", code))) -- own outfit
            assert.is_nil((H.callback(IMPORT, 2, "Copy", "NOPE")))
            assert.is_true(H.callback(IMPORT, 2, "Copy", code))
            assert.are.same({ "Copy" }, outfitNames(H, 2))
            assert.is_nil((H.callback(IMPORT, 2, "copy", code))) -- name taken
            assert.are.same({ "Copy" }, outfitNames(H, 2))
        end)
    end)

    describe("sharing", function()
        local H, id
        before_each(function()
            H = new()
            saveOutfit(H, 1, "Work")
            id = outfitId(H, 1, "Work")
        end)

        it("gives the target a copy when accepted, renamed when the name is taken", function()
            saveOutfit(H, 2, "work")
            H.emitNet(SHARE, 1, id, 2)
            assert.are.equal(1, H.notifiedKey(1, "outfits.share.sent"))
            local request = shareRequest(H, 2)
            assert.are.equal("Work", request.outfitName)
            H.emitNet(RESPOND, 2, request.id, true)
            assert.are.same({ "work", "Work (2)" }, outfitNames(H, 2))
            assert.are.equal(1, H.notifiedKey(1, "outfits.share.accepted"))
            -- one answer per request
            H.emitNet(RESPOND, 2, request.id, true)
            assert.are.equal(2, #outfitNames(H, 2))
        end)

        it("keeps renamed copies within 50 characters", function()
            local long = string.rep("n", 50)
            assert.is_true(H.callback(RENAME, 1, id, long))
            saveOutfit(H, 2, long)
            H.emitNet(SHARE, 1, id, 2)
            H.emitNet(RESPOND, 2, shareRequest(H, 2).id, true)
            local names = outfitNames(H, 2)
            assert.are.equal(string.rep("n", 46) .. " (2)", names[2])
        end)

        it("tells the sender when the target declines", function()
            H.emitNet(SHARE, 1, id, 2)
            H.emitNet(RESPOND, 2, shareRequest(H, 2).id, false)
            assert.are.equal(1, H.notifiedKey(1, "outfits.share.declined"))
            assert.are.same({}, outfitNames(H, 2))
        end)

        it("needs both players close and in the same routing bucket", function()
            H.setCoords(2, Cfx.vector3(120, 100, 30))
            H.emitNet(SHARE, 1, id, 2)
            H.setCoords(2, Cfx.vector3(102, 100, 30))
            H.players[2].bucket = 7
            H.emitNet(SHARE, 1, id, 2)
            assert.are.equal(2, H.notifiedKey(1, "outfits.share.notNearby"))
            assert.are.same({}, H.clientEventsFor(2, REQUEST))
        end)

        it("needs the target to wear the outfit's model", function()
            H.setPedModel(2, "mp_f_freemode_01")
            H.emitNet(SHARE, 1, id, 2)
            assert.are.equal(1, H.notifiedKey(1, "outfits.share.modelMismatch"))
        end)

        it("allows one open request per target and lets it expire", function()
            H.addPlayer(3, { citizenid = "CID3", coords = Cfx.vector3(101, 100, 30) })
            saveOutfit(H, 3, "Other")
            H.emitNet(SHARE, 1, id, 2)
            H.emitNet(SHARE, 3, outfitId(H, 3, "Other"), 2)
            assert.are.equal(1, H.notifiedKey(3, "outfits.share.busy"))
            local request = shareRequest(H, 2)
            H.advance(H.env.Config.OutfitSharing.timeout * 1000 + 1)
            assert.are.equal(1, H.notifiedKey(1, "outfits.share.expired"))
            H.emitNet(RESPOND, 2, request.id, true)
            assert.are.same({}, outfitNames(H, 2))
        end)

        it("only shares the sender's own outfits, and not after they deleted it", function()
            saveOutfit(H, 2, "Theirs")
            H.emitNet(SHARE, 1, outfitId(H, 2, "Theirs"), 2)
            assert.are.same({}, H.clientEventsFor(2, REQUEST))

            H.emitNet(SHARE, 1, id, 2)
            H.emitNet("illenium-appearance:server:deleteOutfit", 1, id)
            H.emitNet(RESPOND, 2, shareRequest(H, 2).id, true)
            assert.are.equal(1, H.notifiedKey(2, "outfits.share.unavailable"))
            assert.are.same({ "Theirs" }, outfitNames(H, 2))
        end)

        it("cancels the target's request when the sender leaves", function()
            H.emitNet(SHARE, 1, id, 2)
            local request = shareRequest(H, 2)
            H.dropPlayer(1)
            local cancelled = H.clientEventsFor(2, "illenium-appearance:client:outfitShareCancelled")
            assert.are.equal(request.id, cancelled[1][1])
            H.emitNet(RESPOND, 2, request.id, true)
            assert.are.same({}, outfitNames(H, 2))
        end)
    end)
end)
