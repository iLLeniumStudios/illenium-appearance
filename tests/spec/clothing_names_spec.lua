-- luacheck: ignore
-- Game clothing names (game/clothingnames.lua): shop item -> text label -> label text, cached per model, slot and drawable
local Cfx = require("support.cfx")

local MODEL = 0x705E61F2

-- Shop items: hash per "prop?:id:drawable", label per hash, text per label
local SHOP = {
    hashes = { ["c:11:30"] = 101, ["c:11:31"] = 102, ["c:11:32"] = 103, ["p:0:20"] = 201 },
    labels = { [101] = "CLO_HILF_U_1_0", [102] = "CLO_MISSING", [103] = "", [201] = "CLO_BBM_H_0_0" },
    texts = { CLO_HILF_U_1_0 = "Black Smooth Fitted", CLO_MISSING = "NULL", CLO_BBM_H_0_0 = "Green Canvas Hat" },
}

local function load()
    local calls, waits = { hash = 0 }, 0
    local function hashName(prefix)
        return function(_, id, drawable)
            calls.hash = calls.hash + 1
            return SHOP.hashes[("%s:%d:%d"):format(prefix, id, drawable)] or 0
        end
    end
    local natives = {
        [0x0368B3A838070348] = hashName("c"),
        [0x5D6160275CAEC8DD] = hashName("p"),
    }
    local env = setmetatable({
        client = { getStaffName = function() end },
        Citizen = {
            ResultAsInteger = function() end,
            InvokeNative = function(native, ...) return assert(natives[native], "unexpected native")(...) end,
        },
        GetEntityModel = function() return MODEL end,
        GetLabelText = function(label) return SHOP.texts[label] or "NULL" end,
        Wait = function() waits = waits + 1 end,
    }, { __index = _G })
    Cfx.loadGameFile("game/clothingnames.lua", env)
    -- The shop item struct is written into a string buffer by the game; the spec answers its label directly
    env.client.getShopItemLabel = function(_, hash) return SHOP.labels[hash] or "" end
    return env, calls, function() return waits end
end

describe("game clothing names", function()
    it("names base-game and DLC pieces and leaves add-on pieces (no shop item, empty or missing label) out", function()
        local env = load()
        assert.are.same({ { drawable = 30, name = "Black Smooth Fitted" } }, env.client.getClothingNames(1, "component", 11, 28, 33))
        assert.are.same({ { drawable = 20, name = "Green Canvas Hat" } }, env.client.getClothingNames(1, "prop", 0, 20, 20))
    end)

    it("looks each drawable up once per model and slot", function()
        local env, calls = load()
        env.client.getClothingNames(1, "component", 11, 0, 49)
        env.client.getClothingNames(1, "component", 11, 0, 49)
        assert.are.equal(50, calls.hash)
        env.client.getClothingNames(1, "component", 8, 0, 9)
        assert.are.equal(60, calls.hash)
    end)

    it("spreads a whole slot over frames", function()
        local env, _, waits = load()
        env.client.getClothingNames(1, "component", 11, 0, 349)
        assert.are.equal(3, waits())
    end)
end)
