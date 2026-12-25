-- luacheck: ignore
-- Client image URLs of captured thumbnails (game/thumbnails.lua client.getThumbnailUrl): the published URL from the
-- media host when the server sent one (Config.Thumbnails.publish mode "http"), else the companion resource
-- (illenium-appearance-thumbnails) while it is started, else none (numbers). This resource ships no images.
local Cfx = require("support.cfx")

local MALE = 0x705E61F2

local MANIFEST = Cfx.json.encode({
    version = 2,
    format = "png",
    items = { male = { component = { ["11"] = {
        ["5"] = { t = { 0, 1 }, k = "garment" },
        ["6"] = { t = { 0 }, k = "garment" },
    } } } },
})

-- Loads shared/thumbnails.lua and game/thumbnails.lua with stubs; opts.companion: the companion resource is started,
-- opts.url: Config.Thumbnails.url with source "url". Returns env, net handlers, server events, printed lines
local function load(opts)
    opts = opts or {}
    local handlers, serverEvents, printed = {}, {}, {}
    local states = { ["illenium-appearance-thumbnails"] = opts.companion and "started" or nil }
    local env = setmetatable({
        Config = { Thumbnails = { enabled = true, source = opts.url and "url" or "capture", url = opts.url, publish = { mode = "resource" }, capture = { command = "appearancethumbs" } } },
        client = {
            getCollectionData = function() end,
            isUIFeatureActive = function() return true end,
        },
        json = Cfx.json,
        vector3 = function(x, y, z) return { x = x, y = y, z = z } end,
        GetHashKey = function(name) return name == "mp_m_freemode_01" and MALE or 1 end,
        GetEntityModel = function() return MALE end,
        GetCurrentResourceName = function() return "illenium-appearance" end,
        GetResourceState = function(name) return states[name] or "missing" end,
        -- Only the companion has a manifest clients can read
        LoadResourceFile = function(resource, path)
            return resource == "illenium-appearance-thumbnails" and states[resource] and path == "manifest.json" and MANIFEST or nil
        end,
        RegisterNetEvent = function(name, fn) handlers[name] = fn end,
        TriggerServerEvent = function(name, ...) serverEvents[#serverEvents + 1] = { name = name, ... } end,
        print = function(line) printed[#printed + 1] = line end,
    }, { __index = _G })
    Cfx.loadGameFile("shared/thumbnails.lua", env)
    Cfx.loadGameFile("game/thumbnails.lua", env)
    return env, handlers, serverEvents, printed
end

local PACKED = {
    prefix = "https://cdn.example.com/m/",
    suffix = "/original",
    items = { male = { component = { ["11"] = { ["5_0"] = "aaaa", ["5_1"] = "bbbb" } } } },
}

describe("client thumbnail URLs", function()
    it("ask the server once and use the published URLs with the manifest it sends; nothing for pieces not published", function()
        local env, handlers, serverEvents = load()
        assert.are.same({ { name = "illenium-appearance:server:thumbnailUrls" } }, serverEvents)
        -- Before the answer: no images
        assert.is_nil((env.client.getThumbnailUrl(1, "component", 11, 5, 0)))

        handlers["illenium-appearance:client:thumbnailUrls"](PACKED, MANIFEST)
        assert.are.equal("https://cdn.example.com/m/aaaa/original", (env.client.getThumbnailUrl(1, "component", 11, 5, 0)))
        assert.are.equal("https://cdn.example.com/m/bbbb/original", (env.client.getThumbnailUrl(1, "component", 11, 5, 1)))
        -- A texture without its own image shows texture 0's, published
        assert.are.equal("https://cdn.example.com/m/aaaa/original", (env.client.getThumbnailUrl(1, "component", 11, 5, 3)))
        assert.is_nil((env.client.getThumbnailUrl(1, "component", 11, 6, 0)))
        assert.is_nil((env.client.getThumbnailUrl(1, "component", 11, 7, 0)))
        assert.is_true(env.client.hasCapturedThumbnails())
        -- No URL template describes published images
        assert.is_nil((env.client.getThumbnailSettings(1)))
    end)

    it("load pieces not published from the companion resource while it is started", function()
        local env, handlers = load({ companion = true })
        assert.are.equal("https://cfx-nui-illenium-appearance-thumbnails/male/component/11/6_0.png", (env.client.getThumbnailUrl(1, "component", 11, 6, 0)))
        handlers["illenium-appearance:client:thumbnailUrls"](PACKED, MANIFEST)
        assert.are.equal("https://cdn.example.com/m/aaaa/original", (env.client.getThumbnailUrl(1, "component", 11, 5, 0)))
        assert.are.equal("https://cfx-nui-illenium-appearance-thumbnails/male/component/11/6_0.png", (env.client.getThumbnailUrl(1, "component", 11, 6, 0)))
        assert.are.equal("https://cfx-nui-illenium-appearance-thumbnails/male/component/{id}/{drawable}_{texture}.png", env.client.getThumbnailSettings(1).component)
    end)

    it("show no images (numbers) without a host or the companion and say how to enable them, once", function()
        local env, _, _, printed = load()
        assert.is_false(env.client.hasCapturedThumbnails())
        assert.is_false(env.client.hasCapturedThumbnails())
        assert.is_nil((env.client.getThumbnailUrl(1, "component", 11, 5, 0)))
        assert.is_nil((env.client.getThumbnailUrl(1, "component", 11, 6, 0)))
        assert.is_nil((env.client.getThumbnailSettings(1)))
        assert.are.equal(1, #printed)
        assert.truthy(printed[1]:find("appearancethumbs companion", 1, true))
    end)

    it("give no URL template on a cfx-nui resource that is not started", function()
        local template = "https://cfx-nui-illenium-appearance-thumbnails/{gender}/{type}/{id}/{drawable}_{texture}.webp"
        assert.is_nil((load({ url = template }).client.getThumbnailSettings(1)))
        assert.are.equal("https://cfx-nui-illenium-appearance-thumbnails/male/component/{id}/{drawable}_{texture}.webp",
            load({ url = template, companion = true }).client.getThumbnailSettings(1).component)
        assert.are.equal("https://cdn.example.com/male/{id}.png", load({ url = "https://cdn.example.com/{gender}/{id}.png" }).client.getThumbnailSettings(1).component)
    end)
end)
