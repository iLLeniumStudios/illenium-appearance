-- luacheck: ignore
-- Pure shared modules of the core rewrite: glove auto-fit (shared/glovearms.lua), creator drafts (shared/drafts.lua) and
-- captured thumbnail lookups (shared/thumbnails.lua)
local Cfx = require("support.cfx")

local H = Cfx.new()
local env = H.env

describe("GloveArms.Fit", function()
    local styles = {
        { name = "Leather", arms = { [0] = 100, [1] = 101, [4] = 103 } },
        { name = "Fingerless", arms = { [0] = 200, [1] = 201 } },
    }

    it("keeps the worn glove style in the new top's arm shape", function()
        assert.are.same({ 101, true }, { env.GloveArms.Fit(styles, 100, 1) })
        assert.are.same({ 200, true }, { env.GloveArms.Fit(styles, 201, 0) })
    end)

    it("uses the bare arms without gloves, and drops gloves the style has no variant of", function()
        assert.are.same({ 4, true }, { env.GloveArms.Fit(styles, 15, 4) })
        assert.are.same({ 4, false }, { env.GloveArms.Fit(styles, 200, 4) })
        assert.are.same({ 4, true }, { env.GloveArms.Fit(nil, 100, 4) })
    end)
end)

describe("Drafts", function()
    local appearance = Cfx.appearance({ components = { [11] = 5 } })

    it("round-trip for the same editor within maxAge", function()
        local text = env.Drafts.Encode(appearance, "creation", 1000)
        local decoded, savedAt = env.Drafts.Decode(text, "creation", 1500, 86400)
        assert.are.same(appearance, decoded)
        assert.are.equal(1000, savedAt)
    end)

    it("are refused for another editor, when too old, from the future or broken", function()
        local text = env.Drafts.Encode(appearance, "creation", 1000)
        assert.is_nil((env.Drafts.Decode(text, "clothing", 1500, 86400)))
        assert.is_nil((env.Drafts.Decode(text, "creation", 1000 + 86401, 86400)))
        assert.is_nil((env.Drafts.Decode(text, "creation", 500, 86400)))
        assert.is_nil((env.Drafts.Decode("{", "creation", 1000, 86400)))
        assert.is_nil((env.Drafts.Decode(env.Drafts.Encode({ components = {} }, "creation", 1000), "creation", 1000, 86400)))
    end)

    it("are kept only for the editors Config.CreatorDrafts lists", function()
        assert.is_true(env.Drafts.IsEnabledFor("creation"))
        assert.is_false(env.Drafts.IsEnabledFor("clothing"))
        assert.is_false(env.Drafts.IsEnabledFor(nil))
        assert.are.equal("illenium-appearance:draft:CID1:creation", env.Drafts.Key("CID1", "creation"))
    end)
end)

describe("Thumbnails", function()
    local manifest = env.Thumbnails.Decode(Cfx.json.encode({
        version = 2,
        format = "png",
        items = {
            male = {
                component = {
                    ["11"] = {
                        ["5"] = { t = { 0, 2 }, k = "garment" },
                        ["400"] = { t = { 0 }, k = "garment", c = "addon_tops", l = 3 },
                        ["15"] = { t = {}, k = "garment", x = { ["0"] = "empty", ["1"] = "not_loaded" } },
                        ["204"] = { t = { 0 }, k = "garment", s = 0.74 },
                    },
                    ["2"] = { ["7"] = { t = { 0 }, k = "ped" } },
                },
                overlay = { ["1"] = { ["3"] = { t = { 0 }, k = "ped" } } },
            }
        }
    }))
    local index = env.Thumbnails.Index(manifest, "male")

    it("find base pieces by drawable and addon pieces by collection after their drawable moved", function()
        assert.are.equal(5, env.Thumbnails.Find(index, "component", 11, 5).drawable)
        assert.are.equal(400, env.Thumbnails.Find(index, "component", 11, 410, "addon_tops", 3).drawable)
        assert.is_nil((env.Thumbnails.Find(index, "component", 11, 400, "other_pack", 0)))
        assert.is_nil((env.Thumbnails.Find(index, "component", 4, 5)))
        assert.is_nil((env.Thumbnails.Find(env.Thumbnails.Index(manifest, "female"), "component", 11, 5)))
    end)

    it("fall back to texture 0 and build the file path", function()
        local entry = env.Thumbnails.Find(index, "component", 11, 5)
        assert.are.equal(2, env.Thumbnails.Texture(entry, 2))
        assert.are.equal(0, env.Thumbnails.Texture(entry, 1))
        assert.are.equal("thumbnails/male/component/11/5_2.png", env.Thumbnails.Path("male", "component", 11, 5, 2))
    end)

    it("know pieces captured without an image and the scale of pieces that needed a bigger canvas", function()
        local empty = env.Thumbnails.Find(index, "component", 11, 15)
        assert.is_nil((env.Thumbnails.Texture(empty, 0)))
        assert.are.equal("empty", empty.empty[0])
        assert.are.equal("not_loaded", empty.empty[1])
        assert.are.equal(0.74, env.Thumbnails.Find(index, "component", 11, 204).scale)
        assert.are.equal(1, env.Thumbnails.Find(index, "component", 11, 5).scale)
    end)

    it("ignore manifests of another version", function()
        assert.is_nil((env.Thumbnails.Decode(Cfx.json.encode({ version = 1, items = {} }))))
        assert.is_nil((env.Thumbnails.Decode("nope")))
    end)

    it("build capture upload URLs with sorted, percent-encoded fields and no nil fields", function()
        local url = env.Thumbnails.UploadUrl("http://127.0.0.1:30120/illenium-appearance/thumbs/upload", {
            token = "abc", mode = "garment", baselineKey = "male:component:11:none", gender = "male", kind = "component",
            id = 11, drawable = 5, texture = 0, canvas = 0.8, collection = "my pack&co", localIndex = nil,
        })
        assert.are.equal("http://127.0.0.1:30120/illenium-appearance/thumbs/upload?baselineKey=male%3Acomponent%3A11%3Anone"
            .. "&canvas=0.8&collection=my%20pack%26co&drawable=5&gender=male&id=11&kind=component&mode=garment&texture=0&token=abc", url)
        assert.are.equal("https://x.users.cfx.re/r/thumbs/upload?a=1&b=2", env.Thumbnails.UploadUrl("https://x.users.cfx.re/r/thumbs/upload?a=1", { b = 2 }))
    end)

    it("tell garments from on-head images and index head overlays", function()
        assert.are.equal("garment", env.Thumbnails.Find(index, "component", 11, 5).mode)
        assert.are.equal("ped", env.Thumbnails.Find(index, "component", 2, 7).mode)
        assert.are.equal("ped", env.Thumbnails.Find(index, "overlay", 1, 3).mode)
    end)

    it("give item image URLs only for garments, matching addon pieces by collection", function()
        local indexes = { male = index }
        local function url(piece)
            piece.model = piece.model or "mp_m_freemode_01"
            return env.Thumbnails.GarmentUrl("illenium-appearance", indexes, "png", piece)
        end
        assert.are.equal("nui://illenium-appearance/thumbnails/male/component/11/5_2.png", url({ kind = "component", id = 11, drawable = 5, texture = 2 }))
        assert.are.equal("nui://illenium-appearance/thumbnails/male/component/11/5_0.png", url({ kind = "component", id = 11, drawable = 5, texture = 1 }))
        assert.are.equal("nui://illenium-appearance/thumbnails/male/component/11/400_0.png",
            url({ kind = "component", id = 11, drawable = 420, texture = 0, collection = "addon_tops", localIndex = 3 }))
        assert.is_nil((url({ kind = "component", id = 2, drawable = 7, texture = 0 })))
        assert.is_nil((url({ kind = "component", id = 11, drawable = 6, texture = 0 })))
        assert.is_nil((url({ model = "a_m_y_hipster_01", kind = "component", id = 11, drawable = 5, texture = 0 })))
    end)
end)
