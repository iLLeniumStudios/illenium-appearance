-- luacheck: ignore
-- Layering of tops and undershirts (shared/layering.lua) and its server side (server/thumbnails.lua): what shows of the
-- undershirt under closed and open tops, take-off and restore, clipping pairs, the studio's results and getWornLayers
local Cfx = require("support.cfx")

describe("Layering rules", function()
    local H = Cfx.new()
    local env = H.env
    local Layering = env.Layering
    local options = { none = 15, default = false, onClip = "swap", families = { { name = "T-shirts", drawables = { 20, 21, 22, 23 } } } }
    local closed = { mode = "closed", clipsWith = {} }
    local open = { mode = "open", clipsWith = { [21] = true, [22] = true } }
    local TEE = { drawable = 20, texture = 3 }
    local NONE = { drawable = 15, texture = 0 }

    it("hides the undershirt under a closed top but keeps it worn, and brings it back when the top comes off", function()
        -- Closed top over a tee: the ped renders none, the tee stays worn
        local result, state = Layering.Step({}, TEE, closed, options)
        assert.are.same(NONE, result.undershirt)
        assert.is_true(result.hidden)
        assert.are.same({ worn = TEE, visual = NONE }, state)
        -- Applied again while the ped still shows none: still the tee worn
        result, state = Layering.Step(state, NONE, closed, options)
        assert.are.same(TEE, result.worn)
        -- The top comes off (no rule): the tee shows again
        result, state = Layering.Step(state, NONE, nil, options)
        assert.are.same(TEE, result.undershirt)
        assert.is_false(result.hidden)
        assert.are.same({}, state)
    end)

    it("takes a new undershirt the player puts on under a closed top as the worn one", function()
        local _, state = Layering.Step({}, TEE, closed, options)
        local result = Layering.Step(state, { drawable = 23, texture = 0 }, closed, options)
        assert.are.same({ drawable = 23, texture = 0 }, result.worn)
        assert.are.same(NONE, result.undershirt)
    end)

    it("shows the worn undershirt under an open top, the default without one, and the top's forced one", function()
        assert.are.same(TEE, Layering.Resolve(open, TEE, options).undershirt)
        assert.are.same(NONE, Layering.Resolve(open, nil, options).undershirt)
        local withDefault = { none = 15, default = { drawable = 0, texture = 1 }, families = {} }
        assert.are.same({ drawable = 0, texture = 1 }, Layering.Resolve(open, NONE, withDefault).undershirt)
        local forced = Layering.Resolve({ mode = "open", clipsWith = {}, forcedUndershirt = { drawable = 30, texture = 0 } }, TEE, options)
        assert.are.same({ drawable = 30, texture = 0 }, forced.undershirt)
        assert.is_true(forced.hidden)
    end)

    it("swaps a clipping undershirt for the nearest of its family that fits, or refuses it", function()
        local swapped = Layering.Resolve(open, { drawable = 22, texture = 0 }, options)
        assert.are.same({ drawable = 23, texture = 0 }, swapped.undershirt)
        assert.is_true(swapped.swapped)
        local refused = Layering.Resolve(open, { drawable = 22, texture = 0 }, { none = 15, default = false, onClip = "refuse", families = options.families })
        assert.are.same(NONE, refused.undershirt)
        assert.is_true(refused.refused)
        -- Outside every family: nothing to swap to
        assert.is_true(Layering.Resolve({ mode = "open", clipsWith = { [40] = true } }, { drawable = 40, texture = 0 }, options).refused)
    end)

    it("finds addon tops by collection only", function()
        Layering.Apply(Layering.Decode(env.json.encode({ version = 1, male = { tops = {
            ["11"] = { mode = "closed" },
            ["400"] = { mode = "open", c = "addon_tops", l = 2, clipsWith = { 21 } },
        } } })))
        assert.are.equal("closed", Layering.Rule("male", 11).mode)
        assert.is_nil((Layering.Rule("male", 400)))
        assert.is_true(Layering.Rule("male", 412, "addon_tops", 2).clipsWith[21])
        Layering.Apply(Layering.Empty())
    end)
end)

describe("Layering server", function()
    local H, env
    before_each(function()
        H = Cfx.new({
            resources = { "screenshot-basic" },
            before = function(h)
                h.resourceExports["illenium-appearance"] = { createThumbnailSession = function() return "token1" end }
            end,
        })
        env = H.env
        H.addPlayer(1, { aces = { ["command.appearancestudio"] = true } })
    end)

    it("saves confident results and the shop data's, queues unsure ones, and keeps staff decisions", function()
        H.callback("illenium-appearance:server:studioRun", 1, { scope = "all", steps = { layering = true } })
        assert.are.equal("saved", H.callback("illenium-appearance:server:studioLayering", 1, "token1", "male", 11, { mode = "closed", confidence = 0.95 }))
        assert.are.equal("saved", H.callback("illenium-appearance:server:studioLayering", 1, "token1", "male", 12, { mode = "open", confidence = 1, forcedUndershirt = { drawable = 30, texture = 0 } }, true))
        assert.are.equal("review", H.callback("illenium-appearance:server:studioLayering", 1, "token1", "male", 13, { mode = "open", confidence = 0.2, clipsWith = { 21 } }))
        local data = env.json.decode(H.resourceFiles["data/layering.json"])
        assert.are.equal("closed", data.male.tops["11"].mode)
        assert.are.equal("data", data.male.tops["12"].source)
        assert.are.equal(30, data.male.tops["12"].forcedUndershirt.drawable)
        assert.are.equal(13, H.callback("illenium-appearance:server:studioReviewList", 1)[1].top)
        assert.is_true(H.callback("illenium-appearance:server:studioReviewResolve", 1, { type = "layering", gender = "male", top = 13, mode = "closed" }))
        assert.are.equal("kept", H.callback("illenium-appearance:server:studioLayering", 1, "token1", "male", 13, { mode = "open", confidence = 1 }))
        assert.are.equal("closed", env.Layering.Rule("male", 13).mode)
    end)

    it("tells inventories the worn undershirt and the one that shows (getWornLayers)", function()
        H.callback("illenium-appearance:server:studioRun", 1, { scope = "all", steps = { layering = true } })
        H.callback("illenium-appearance:server:studioLayering", 1, "token1", "male", 11, { mode = "closed", confidence = 1 })
        H.setAppearance("CID1", Cfx.appearance({ components = { [11] = 11, [8] = 20 } }))
        local layers = H.export("getWornLayers", 1)
        assert.are.same({ drawable = 20, texture = 0 }, layers.worn)
        assert.are.same({ drawable = 15, texture = 0 }, layers.visual)
        assert.is_true(layers.hidden)
    end)
end)
