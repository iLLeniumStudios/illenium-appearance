-- luacheck: ignore
-- Every locale has exactly the key paths of locales/en.lua with the same format specifiers per string
local parity = require("support.locale_parity")

describe("locale parity with en.lua", function()
    for _, path in ipairs(parity.allLocales()) do
        it(path, function()
            assert.are.same({}, parity.check(path))
        end)
    end
end)
