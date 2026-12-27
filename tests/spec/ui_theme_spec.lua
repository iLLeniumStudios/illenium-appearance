-- get_theme_configuration (game/nui.lua): which theme a UI variant gets
local Cfx = require("tests.support.cfx")

local function themeFor(variant, current, themes)
    local answer
    Cfx.loadGameFile("game/nui.lua", setmetatable({
        client = { getUIVariant = function() return variant end, getInterfaceScale = function() return 1 end },
        Config = { Theme = { currentTheme = current, themes = themes or { { id = "illume", illume = {} }, { id = "default" }, { id = "qb-core" } } } },
        RegisterNUICallback = function(name, fn)
            if name == "get_theme_configuration" then
                fn({}, function(data) answer = data end)
            end
        end,
    }, { __index = _G }))
    return answer.currentTheme
end

describe("Theme of a UI variant", function()
    it("the classic UI wears its own colours while the theme is the new UI's", function()
        assert.equals("illume", themeFor("default", "illume"))
        assert.equals("default", themeFor("classic", "illume"))
    end)

    it("a theme the owner chose stays", function()
        assert.equals("qb-core", themeFor("classic", "qb-core"))
        assert.equals("illume", themeFor("classic", "illume", { { id = "illume", illume = {} } }))
    end)
end)
