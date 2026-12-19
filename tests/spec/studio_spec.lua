-- luacheck: ignore
-- Capture studio data (shared/armsdata.lua) and its server side (server/thumbnails.lua): arms fits and glove styles
-- merged over the config, saved to data/*.json, the review queue and staff decisions
local Cfx = require("support.cfx")

describe("ArmsData", function()
    local H = Cfx.new()
    local env = H.env
    local ArmsData = env.ArmsData

    it("reads only files of its version", function()
        assert.are.same({ version = 1, male = {}, female = {} }, ArmsData.Decode(nil))
        assert.are.same({ version = 1, male = {}, female = {} }, ArmsData.Decode("{broken"))
        assert.are.same({ version = 1, male = {}, female = {} }, ArmsData.Decode(env.json.encode({ version = 2, male = { tops = {} } })))
    end)

    it("merges fits over the config's overrides, addon fits by collection only, and glove styles by name", function()
        -- Apply keeps the config's own values from its first call (the server loads the files at start)
        local fresh = Cfx.new({
            config = function(Config)
                Config.AutoArmsOverrides = { male = { [400] = 4, [401] = 5 }, female = {} }
                Config.GloveArms = { male = { { name = "Leather", arms = { [0] = 100 } } }, female = {} }
            end,
        }).env
        local target = fresh.Config
        local autoarms = fresh.ArmsData.Decode(fresh.json.encode({ version = 1, male = { tops = {
            ["401"] = { drawable = 8, texture = 1, source = "auto" },
            ["412"] = { drawable = 6, texture = 0, source = "staff", c = "addon_tops", l = 3, ac = "addon_arms", al = 1 },
        } } }))
        local glovearms = fresh.ArmsData.Decode(fresh.json.encode({ version = 1, male = { styles = {
            { name = "Leather", arms = { ["0"] = 110, ["1"] = 111 } },
            { name = "Gloves 2", arms = { ["0"] = 120 } },
        } } }))
        fresh.ArmsData.Apply(target, autoarms, glovearms)
        assert.are.equal(4, target.AutoArmsOverrides.male[400])
        assert.are.same({ drawable = 8, texture = 1 }, target.AutoArmsOverrides.male[401])
        assert.is_nil(target.AutoArmsOverrides.male[412])
        assert.are.same({ drawable = 6, texture = 0, armsCollection = "addon_arms", armsLocal = 1 }, fresh.ArmsData.FindByCollection("male", "addon_tops", 3))
        assert.are.same({ { name = "Leather", arms = { [0] = 110, [1] = 111 } }, { name = "Gloves 2", arms = { [0] = 120 } } }, target.GloveArms.male)

        -- Applying again starts from the config's own values, not the last result
        fresh.ArmsData.Apply(target, fresh.ArmsData.Empty(), fresh.ArmsData.Empty())
        assert.are.equal(5, target.AutoArmsOverrides.male[401])
        assert.are.same({ { name = "Leather", arms = { [0] = 100 } } }, target.GloveArms.male)
    end)

    it("picks the lowest score, sure only when it clearly wins and nothing is wrong with it", function()
        local fit = ArmsData.Pick({ { drawable = 4, score = 0.30, bad = 0.2 }, { drawable = 1, score = 0.05, bad = 0 }, { drawable = 2, score = 0.5 } })
        assert.are.equal(1, fit.drawable)
        assert.are.equal(1, fit.confidence)
        local close = ArmsData.Pick({ { drawable = 1, score = 0.10, bad = 0 }, { drawable = 2, score = 0.11, bad = 0 } })
        assert.is_true(close.confidence < 0.6)
        local clipping = ArmsData.Pick({ { drawable = 1, score = 0.2, bad = 0.2 }, { drawable = 2, score = 2, bad = 2 } })
        assert.is_true(clipping.confidence < 0.6)
        assert.is_nil((ArmsData.Pick({})))
    end)

    it("saves confident fits, queues the others and never replaces a staff fit automatically", function()
        local data = ArmsData.Empty()
        assert.are.equal("saved", ArmsData.RecordTop(data, "male", 400, { drawable = 4, confidence = 0.9 }, 0.6, "auto"))
        assert.are.equal("review", ArmsData.RecordTop(data, "male", 401, { drawable = 5, confidence = 0.3 }, 0.6, "auto"))
        assert.are.equal(5, data.male.review["401"].drawable)
        assert.are.equal("saved", ArmsData.RecordTop(data, "male", 401, { drawable = 6, confidence = 1 }, 1, "staff"))
        assert.is_nil(data.male.review["401"])
        assert.are.equal("kept", ArmsData.RecordTop(data, "male", 401, { drawable = 7, confidence = 1 }, 0.6, "auto"))
        assert.are.equal(6, data.male.tops["401"].drawable)
    end)

    it("keeps staff glove decisions across generations", function()
        local data = ArmsData.Empty()
        ArmsData.RecordGloves(data, "male", {
            shapes = { 0, 1 },
            styles = { { name = "Gloves 1", arms = { ["0"] = 10 }, confidence = 0.9 } },
            review = { { drawable = 11, shape = 1, style = 1, confidence = 0.4, reason = "style" }, { drawable = 30, shape = 0, confidence = 0.2, reason = "shape" } },
        })
        assert.are.equal("Gloves 1", ArmsData.ConfirmGlove(data, "male", 11, 1, 1))
        assert.is_false(ArmsData.ConfirmGlove(data, "male", 30, 0, false))
        assert.is_nil((ArmsData.ConfirmGlove(data, "male", 99, 0, "new")))
        assert.are.same({ ["0"] = 10, ["1"] = 11 }, data.male.styles[1].arms)
        assert.are.same({}, data.male.review)

        -- A new generation suggests 11 elsewhere and queues 30 again: the decisions win
        ArmsData.RecordGloves(data, "male", {
            shapes = { 0, 1 },
            styles = { { name = "Gloves 1", arms = { ["0"] = 10 } }, { name = "Gloves 2", arms = { ["1"] = 11 } } },
            review = { { drawable = 30, shape = 0, confidence = 0.2 } },
        })
        assert.are.same({ ["0"] = 10, ["1"] = 11 }, data.male.styles[1].arms)
        assert.are.same({}, data.male.styles[2].arms)
        assert.are.same({}, data.male.review)
    end)
end)

describe("Capture studio server", function()
    local H, env, sessions
    local STAFF = { ["command.appearancestudio"] = true }

    before_each(function()
        sessions = {}
        H = Cfx.new({
            resources = { "screenshot-basic" },
            before = function(h)
                h.resourceExports["illenium-appearance"] = {
                    createThumbnailSession = function(_, src, settings)
                        sessions[#sessions + 1] = { src = src, settings = settings }
                        return "token" .. #sessions
                    end,
                    analyseGloves = function()
                        return {
                            shapes = { 0, 1 },
                            styles = { { name = "Gloves 1", arms = { ["0"] = 16, ["1"] = 17 }, confidence = 0.9 } },
                            review = { { drawable = 30, shape = 1, style = 1, confidence = 0.3, reason = "style" } },
                            skipped = {},
                        }
                    end,
                    markThumbnail = function() return true end,
                    reprocessThumbnails = function() return 2 end,
                }
            end,
        })
        env = H.env
        H.addPlayer(1, { aces = STAFF })
        H.addPlayer(2)
    end)

    local function saved(path)
        return env.json.decode(H.resourceFiles[path])
    end

    it("starts runs for staff only, with the steps asked", function()
        assert.are.same({ error = "denied" }, H.callback("illenium-appearance:server:studioRun", 2, { scope = "all", steps = { arms = true } }))
        local answer = H.callback("illenium-appearance:server:studioRun", 1, { scope = "missing", gender = "male", steps = { arms = true, gloves = true } })
        assert.are.equal("token1", answer.plan.token)
        assert.are.same({ thumbnails = false, arms = true, gloves = true, layering = false }, answer.plan.steps)
        assert.are.same({ thumbnails = false, arms = true, gloves = true, layering = false }, sessions[1].settings.steps)
        assert.are.equal(9000, H.players[1].bucket)
        assert.are.same({ error = "thumbnails.running" }, H.callback("illenium-appearance:server:studioRun", 1, { scope = "all", steps = {} }))
    end)

    it("saves a confident arms fit to data/autoarms.json, applies it and sends it to every client; queues an unsure one", function()
        H.callback("illenium-appearance:server:studioRun", 1, { scope = "all", steps = { arms = true } })
        assert.is_nil((H.callback("illenium-appearance:server:studioArms", 1, "wrong", "male", 400, { drawable = 4, confidence = 0.9 })))
        assert.are.equal("saved", H.callback("illenium-appearance:server:studioArms", 1, "token1", "male", 400, { drawable = 4, texture = 0, confidence = 0.9 }))
        assert.are.equal("review", H.callback("illenium-appearance:server:studioArms", 1, "token1", "male", 401, { drawable = 5, confidence = 0.2, scores = { { drawable = 5, score = 0.1 } } }))
        local data = saved("data/autoarms.json")
        assert.are.equal(4, data.male.tops["400"].drawable)
        assert.are.equal("auto", data.male.tops["400"].source)
        assert.are.equal(5, data.male.review["401"].drawable)
        assert.are.same({ drawable = 4, texture = 0 }, env.Config.AutoArmsOverrides.male[400])
        local sent = H.clientEvents[#H.clientEvents]
        assert.are.equal("illenium-appearance:client:armsData", sent.name)
        assert.are.equal(-1, sent.target)

        -- Staff accepts the queued fit with other arms
        local items = H.callback("illenium-appearance:server:studioReviewList", 1)
        assert.are.equal("arms", items[1].type)
        assert.are.equal(401, items[1].top)
        assert.is_true(H.callback("illenium-appearance:server:studioReviewResolve", 1, { type = "arms", gender = "male", top = 401, drawable = 7, texture = 0 }))
        data = saved("data/autoarms.json")
        assert.are.equal("staff", data.male.tops["401"].source)
        assert.is_nil(data.male.review["401"])
        assert.is_false(H.callback("illenium-appearance:server:studioReviewResolve", 2, { type = "arms", gender = "male", top = 401, drawable = 1 }))
    end)

    it("stores the glove table and the staff's decision on an unsure drawable", function()
        H.callback("illenium-appearance:server:studioRun", 1, { scope = "all", steps = { gloves = true } })
        assert.are.same({ shapes = 2, styles = 1, review = 1, skipped = 0 }, H.callback("illenium-appearance:server:studioGloves", 1, "token1", "male"))
        assert.are.same({ { name = "Gloves 1", arms = { [0] = 16, [1] = 17 } } }, env.Config.GloveArms.male)
        assert.is_true(H.callback("illenium-appearance:server:studioReviewResolve", 1, { type = "glove", gender = "male", drawable = 30, shape = 1, choice = "new" }))
        local data = saved("data/glovearms.json")
        assert.are.equal(30, data.male.styles[2].arms["1"])
        assert.are.equal(0, #data.male.review)
    end)

    it("gives every staff member their routing bucket back when the resource stops mid-run", function()
        H.callback("illenium-appearance:server:studioRun", 1, { scope = "all", steps = { thumbnails = true } })
        assert.are.equal(9000, H.players[1].bucket)
        assert.are.same({ "component:10" }, sessions[1].settings.skip)
        H.emit("onResourceStop", "", "illenium-appearance")
        assert.are.equal(0, H.players[1].bucket)
    end)

    it("remembers where the staff member stood for the run and forgets it when the run ends", function()
        H.peds[H.players[1].ped].coords = env.vector3(100.0, 200.0, 30.0)
        H.callback("illenium-appearance:server:studioRun", 1, { scope = "all", steps = { thumbnails = true } })
        local origin = env.json.decode(H.kvp["studio:origin:CID1"])
        assert.are.same({ 100.0, 200.0, 30.0, 0 }, { origin.x, origin.y, origin.z, origin.bucket })
        H.emit("illenium-appearance:server:thumbnailStudioEnd", 1, "token1")
        assert.is_nil(H.kvp["studio:origin:CID1"])
    end)

    it("puts a character saved at the studio spot back where it stood, else at the safe spawn", function()
        -- A crash mid-run: the origin stays in the KVP, the character loads at the studio spot
        H.kvp["studio:origin:CID1"] = env.json.encode({ x = 100.0, y = 200.0, z = 30.0, heading = 90.0, bucket = 0 })
        H.peds[H.players[1].ped].coords = env.vector3(-1600.0, -3200.0, 880.0)
        H.players[1].bucket = 9000
        assert.are.same({ x = 100.0, y = 200.0, z = 30.0, heading = 90.0 }, H.callback("illenium-appearance:server:studioRescue", 1))
        assert.are.equal(0, H.players[1].bucket)
        assert.is_nil(H.kvp["studio:origin:CID1"])
        -- Nothing remembered: the safe spawn
        local safe = env.Config.Thumbnails.studio.safeSpawn
        assert.are.same({ x = safe.x, y = safe.y, z = safe.z, heading = safe.heading }, H.callback("illenium-appearance:server:studioRescue", 1))
        -- Not at the studio: nothing to do
        H.peds[H.players[1].ped].coords = env.vector3(10.0, 10.0, 30.0)
        assert.is_nil((H.callback("illenium-appearance:server:studioRescue", 1)))
    end)

    it("ends the session and gives the player their routing bucket back", function()
        H.callback("illenium-appearance:server:studioRun", 1, { scope = "all", steps = { thumbnails = true } })
        H.emit("illenium-appearance:server:thumbnailStudioEnd", 1, "token1")
        assert.are.equal(0, H.players[1].bucket)
        assert.is_not_nil(H.callback("illenium-appearance:server:studioRun", 1, { scope = "all", steps = {} }).plan)
    end)
end)
