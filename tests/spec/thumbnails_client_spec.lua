-- luacheck: ignore
-- Client image URLs of captured thumbnails (game/thumbnails.lua client.getThumbnailUrl): the published URL from the
-- media host when the server sent one (Config.Thumbnails.publish mode "http"), else the resource's own copy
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

-- Loads shared/thumbnails.lua and game/thumbnails.lua with stubs for `mode`; returns env, net handlers, server events
local function load(mode)
    local handlers, serverEvents = {}, {}
    local env = setmetatable({
        Config = { Thumbnails = { enabled = true, source = "capture", publish = { mode = mode }, capture = { command = "appearancethumbs" } } },
        client = {
            getCollectionData = function() end,
            isUIFeatureActive = function() return true end,
        },
        json = Cfx.json,
        vector3 = function(x, y, z) return { x = x, y = y, z = z } end,
        GetHashKey = function(name) return name == "mp_m_freemode_01" and MALE or 1 end,
        GetEntityModel = function() return MALE end,
        GetCurrentResourceName = function() return "illenium-appearance" end,
        LoadResourceFile = function(_, path) return path == "thumbnails/manifest.json" and MANIFEST or nil end,
        RegisterNetEvent = function(name, fn) handlers[name] = fn end,
        TriggerServerEvent = function(name, ...) serverEvents[#serverEvents + 1] = { name = name, ... } end,
        print = function() end,
    }, { __index = _G })
    Cfx.loadGameFile("shared/thumbnails.lua", env)
    Cfx.loadGameFile("game/thumbnails.lua", env)
    return env, handlers, serverEvents
end

local PACKED = {
    prefix = "https://cdn.example.com/m/",
    suffix = "/original",
    items = { male = { component = { ["11"] = { ["5_0"] = "aaaa", ["5_1"] = "bbbb" } } } },
}

describe("client thumbnail URLs", function()
    it("ask the server once for the published URLs and use them, the resource for pieces not published", function()
        local env, handlers, serverEvents = load("http")
        assert.are.same({ { name = "illenium-appearance:server:thumbnailUrls" } }, serverEvents)
        -- Before the URLs arrive: the resource's copy
        assert.are.equal("https://cfx-nui-illenium-appearance/thumbnails/male/component/11/5_0.png", (env.client.getThumbnailUrl(1, "component", 11, 5, 0)))

        handlers["illenium-appearance:client:thumbnailUrls"](PACKED)
        assert.are.equal("https://cdn.example.com/m/aaaa/original", (env.client.getThumbnailUrl(1, "component", 11, 5, 0)))
        assert.are.equal("https://cdn.example.com/m/bbbb/original", (env.client.getThumbnailUrl(1, "component", 11, 5, 1)))
        -- A texture without its own image shows texture 0's, published
        assert.are.equal("https://cdn.example.com/m/aaaa/original", (env.client.getThumbnailUrl(1, "component", 11, 5, 3)))
        assert.are.equal("https://cfx-nui-illenium-appearance/thumbnails/male/component/11/6_0.png", (env.client.getThumbnailUrl(1, "component", 11, 6, 0)))
        assert.is_nil((env.client.getThumbnailUrl(1, "component", 11, 7, 0)))
    end)

    it("ask even when the shared config says resource (server convars may switch it) and keep to the resource without an answer", function()
        local env, _, serverEvents = load("resource")
        assert.are.same({ { name = "illenium-appearance:server:thumbnailUrls" } }, serverEvents)
        assert.are.equal("https://cfx-nui-illenium-appearance/thumbnails/male/component/11/5_0.png", (env.client.getThumbnailUrl(1, "component", 11, 5, 0)))
    end)
end)
