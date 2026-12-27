-- The outfit menus of the own page (client/outfitmenu.lua): an outfit first, then what to do with it
local Cfx = require("tests.support.cfx")

local function load(options)
    options = options or {}
    local menus, shown, calls, events = {}, nil, {}, {}
    local outfits = options.outfits or { { id = 2, name = "Work", model = "m" }, { id = 1, name = "Casual", model = "m" } }
    local env = setmetatable({
        client = {
            getPedModel = function() return "m" end, getPedComponents = function() return {} end, getPedProps = function() return {} end,
            hasItemInventory = function() return true end,
            isShopStaff = function() return options.staff == true end,
            openOutfitRoom = function() calls[#calls + 1] = "room" return options.room == true end,
        },
        cache = { ped = 1 },
        Config = { OutfitSharing = { enabled = true }, ClothingItems = { enabled = false }, IssuedOutfits = { enabled = options.issue == true }, NotifyOptions = {} },
        _L = function(key) return key end,
        GetShopCost = function() return 100 end,
        TriggerEvent = function(name, args) events[#events + 1] = { name = name, args = args } end,
        TriggerServerEvent = function(name) events[#events + 1] = { name = name } end,
        lib = { callback = { await = function(name, _, target)
            if name:find("getOutfits") then return outfits end
            calls[#calls + 1] = target
            if options.refuse then return false, options.refuse end
            return true, nil, { { id = 3, name = "New", model = "m" } }
        end } },
        Interface = {
            registerContext = function(menu) menus[menu.id] = menu end,
            showContext = function(id) shown = menus[id] end,
            alertDialog = function() return options.answer or "confirm" end,
            notify = function(data) calls[#calls + 1] = data.title end,
        },
        Management = { AddBackMenuItem = function() end },
    }, { __index = _G })
    Cfx.loadGameFile("client/outfitmenu.lua", env)
    local menu = env.OutfitMenu
    menu.withIcon = function(option) return option end
    menu.wearArgs = function(outfit) return outfit.id end
    menu.canPack = function() return options.pack == true end
    menu.askName = function() return "New" end
    menu.confirmDelete = function() return options.answer ~= "cancel" end
    local t = { menu = menu, calls = calls, events = events, env = env }
    function t.titles()
        local list = {}
        for i, option in ipairs(shown.options) do list[i] = option.title end
        return list
    end
    function t.pick(title)
        for _, option in ipairs(shown.options) do
            if option.title == title then return option.onSelect() end
        end
        error("no option " .. title .. " in " .. shown.title)
    end
    return t
end

local LIST = { "outfits.save.menuTitle", "outfits.import.menuTitle" }

describe("Outfit menu", function()
    it("a store offers clothes and outfits, and an outfit has all its actions on one page", function()
        local t = load({ pack = true })
        t.menu.openStore(false, 1)
        assert.same({ "clothing.title", "UI.outfits.title" }, t.titles())
        t.pick("UI.outfits.title")
        assert.same({ LIST[1], LIST[2], "Casual", "Work" }, t.titles())
        t.pick("Casual")
        assert.same({ "UI.outfits.apply", "UI.ui.outfits.overwrite", "outfits.rename.title", "outfits.share.title",
            "outfits.generate.title", "outfits.pack.title", "outfits.delete.title" }, t.titles())
        t.pick("UI.outfits.apply")
        assert.same({ name = "illenium-appearance:client:changeOutfit", args = 1 }, t.events[1])
    end)

    it("staff open a store in staff mode from its menu, not from the ped menu", function()
        local t, opened = load({ staff = true }), nil
        t.menu.openShop = function(...) opened = { ... } end
        t.menu.openStore(true)
        assert.equals(2, #t.titles())
        t.menu.openStore(false, 7)
        t.pick("UI.ui.staff.title")
        assert.same({ false, 7, true }, opened)
    end)

    it("the fitting room takes over where it can: not to pack, and not for outfits of another ped", function()
        local t = load({ room = true })
        t.menu.openOutfits()
        assert.same({ "room" }, t.calls)
        for _, options in ipairs({ { room = true, pack = true }, { room = true, outfits = { { id = 1, name = "Dog", model = "dog" } } } }) do
            t = load(options)
            t.menu.openOutfits()
            assert.same({}, t.calls)
        end
    end)

    it("comes back to a list that is right after saving, overwriting and deleting", function()
        local t = load()
        t.menu.openOutfits()
        t.pick(LIST[1])
        assert.same({ LIST[1], LIST[2], "New" }, t.titles())
        t = load()
        t.menu.openOutfits()
        t.pick("Work")
        t.pick("outfits.delete.title")
        assert.same({ LIST[1], LIST[2], "Casual" }, t.titles())
        t.pick("Casual")
        t.pick("outfits.delete.title")
        assert.same({ LIST[1], LIST[2], "outfits.none" }, t.titles())
    end)

    it("a refused or cancelled action changes nothing", function()
        local t = load({ refuse = "exists" })
        t.menu.openOutfits()
        t.pick(LIST[1])
        assert.equals("outfits.save.failure.title", t.calls[#t.calls])
        assert.same({ LIST[1], LIST[2], "Casual", "Work" }, t.titles())
        t = load({ answer = "cancel" })
        t.menu.openOutfits()
        t.pick("Work")
        t.pick("UI.ui.outfits.overwrite")
        t.pick("outfits.delete.title")
        assert.equals("UI.outfits.apply", t.titles()[1])
        assert.same({ "room" }, t.calls)
    end)

    it("a boss picks an outfit and wears or deletes it", function()
        local t = load()
        t.menu.openManagement({ type = "Job" }, { { id = 4, name = "Patrol", model = "m" } })
        assert.same({ "outfits.save.menuTitle", "Patrol" }, t.titles())
        t.pick("Patrol")
        assert.same({ "UI.outfits.apply", "outfits.delete.title" }, t.titles())
    end)

    it("work outfits are put on directly, or have a page when they can be taken along", function()
        local t = load()
        t.menu.openWork({ { name = "Patrol" } })
        assert.same({ "clothing.outfits.civilian.title", "Patrol" }, t.titles())
        t = load({ issue = true })
        t.menu.openWork({ { name = "Patrol" } })
        t.pick("Patrol")
        assert.same({ "UI.outfits.apply", "issuedOutfits.take" }, t.titles())
    end)
end)
