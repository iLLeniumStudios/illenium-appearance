-- Config.Interface (client/interface.lua): menus, dialogs and notices on the page of this resource or in ox_lib
local Cfx = require("tests.support.cfx")

local function load(options)
    options = options or {}
    local sent, focus, libCalls, events, callbacks, handlers = {}, {}, {}, {}, {}, {}
    local client = {
        EditorOutcome = { stopped = "stopped" },
        isUIFeatureActive = function() return not options.oldPage end,
        isPlayerCustomizing = function() return options.customizing == true end,
        isStudioOpen = function() return false end,
    }
    local env
    env = setmetatable({
        client = client,
        Config = { Interface = options.interface or { menus = "illenium", notices = "illenium", hints = "illenium", progress = "illenium" } },
        _L = function(key) return key end,
        lib = setmetatable({}, { __index = function(_, name)
            return function(...) libCalls[#libCalls + 1] = { name = name, ... } return "ox" end
        end }),
        exports = { ["illenium-overlay"] = setmetatable({}, { __index = function(_, name)
            return function(_, ...) libCalls[#libCalls + 1] = { name = "overlay:" .. name, ... } end
        end }), ["illenium-interact"] = {
            registerPrompt = function(_, prompt) options.prompt = prompt end,
            removePrompt = function() options.prompt = nil end,
        } },
        GetResourceState = function(name) return (options.overlay and name == "illenium-overlay" or options.interact and name == "illenium-interact") and "started" or "missing" end,
        GetEntityCoords = function() return { x = 1, y = 2, z = 3 } end,
        cache = { ped = 1 },
        CreateThread = function(fn) fn() end,
        SendNUIMessage = function(message) sent[#sent + 1] = message end,
        SetNuiFocus = function(on) focus[#focus + 1] = on end,
        SetNuiFocusKeepInput = function() end,
        RegisterNUICallback = function(name, fn) callbacks[name] = fn end,
        RegisterNetEvent = function(name, fn) handlers[name] = fn end,
        AddEventHandler = function(name, fn) handlers[name] = fn end,
        TriggerEvent = function(name, args) events[#events + 1] = { name = name, args = args } end,
        promise = { new = function()
            return { resolve = function(self, value) self.value, self.done = value, true end }
        end },
        Citizen = { Await = function(p)
            while not p.done do coroutine.yield() end
            return p.value
        end },
    }, { __index = _G })
    Cfx.loadGameFile("client/interface.lua", env)
    return {
        ui = env.Interface, client = client, sent = sent, focus = focus, lib = libCalls, events = events, handlers = handlers, options = options,
        last = function() return sent[#sent] end,
        post = function(name, data) callbacks[name](data, function() end) end,
    }
end

local function menus(t, picked)
    t.ui.registerContext({ id = "main", title = "Main", options = {
        { title = "Open list", menu = "list" },
        { title = "Event", event = "some:event", args = { 7 } },
        { title = "Off", disabled = true, onSelect = function() picked[#picked + 1] = "off" end },
    } })
    t.ui.registerContext({ id = "list", title = "List", menu = "main", options = {
        { title = "Weekend", description = "mp_m_freemode_01", onSelect = function() picked[#picked + 1] = "weekend" end },
    } })
end

describe("Config.Interface", function()
    it("walks through menus on the page and gives the mouse back at the end", function()
        local t, picked = load(), {}
        menus(t, picked)
        t.ui.showContext("main")
        assert.equals("interface_menu", t.last().type)
        assert.is_nil(t.last().payload.back)
        local first = t.last().payload.token
        t.post("interface_menu_select", { token = first, action = "select", index = 1 })
        assert.equals("List", t.last().payload.title)
        assert.equals("menu.returnTitle", t.last().payload.back)
        assert.is_nil(t.last().payload.options[1].description)
        -- A second click on the menu before it changes nothing
        t.post("interface_menu_select", { token = first, action = "select", index = 2 })
        assert.equals(0, #t.events)
        t.post("interface_menu_select", { token = t.last().payload.token, action = "back" })
        assert.equals("Main", t.last().payload.title)
        t.post("interface_menu_select", { token = t.last().payload.token, action = "select", index = 3 })
        assert.equals("Main", t.last().payload.title)
        t.post("interface_menu_select", { token = t.last().payload.token, action = "select", index = 2 })
        assert.same({ { name = "some:event", args = { 7 } } }, t.events)
        assert.equals("interface_menu_close", t.last().type)
        assert.is_false(t.focus[#t.focus])
        assert.equals(0, #picked)
    end)

    it("answers a question once and refuses a second one meanwhile", function()
        local t, answer = load(), nil
        local thread = coroutine.create(function() answer = t.ui.inputDialog("Name", { { type = "input", label = "Name" } }) end)
        assert(coroutine.resume(thread))
        local token = t.last().payload.token
        assert.is_nil(t.ui.alertDialog({ header = "Other" }))
        t.post("interface_answer", { token = token, answer = { "Weekend" } })
        assert(coroutine.resume(thread))
        assert.same({ "Weekend" }, answer)
        assert.is_false(t.focus[#t.focus])
    end)

    it("a question over the editor leaves the editor its focus, and keeps it when the editor ends", function()
        local t = load({ customizing = true })
        local thread = coroutine.create(function() t.ui.alertDialog({ header = "Offer" }) end)
        assert(coroutine.resume(thread))
        t.options.customizing = false
        t.handlers["illenium-appearance:client:customizationEnded"](true, "saved")
        assert.is_true(t.focus[#t.focus])
        t.options.customizing = true
        t.ui.closeAlertDialog()
        assert.is_true(t.focus[#t.focus])
    end)

    it("ends an open question when the page loads again", function()
        local t, ended = load(), false
        local thread = coroutine.create(function() t.ui.alertDialog({ header = "Offer" }) ended = true end)
        assert(coroutine.resume(thread))
        t.client.interfaceReloaded()
        assert(coroutine.resume(thread))
        assert.is_true(ended)
        assert.is_false(t.focus[#t.focus])
    end)

    for name, options in pairs({
        ["the config says so"] = { interface = { menus = "ox_lib", notices = "ox_lib", hints = "ox_lib", progress = "ox_lib" } },
        ["the page cannot draw it"] = { oldPage = true },
    }) do
        it("everything goes to ox_lib when " .. name, function()
            local t = load(options)
            menus(t, {})
            t.ui.showContext("main")
            t.ui.inputDialog("Name", {})
            t.ui.alertDialog({})
            t.ui.notify({ title = "Done" })
            t.ui.showTextUI("[E] Store")
            t.ui.hideTextUI()
            t.ui.progressBar({ duration = 10 })
            local names = {}
            for i, call in ipairs(t.lib) do names[i] = call.name end
            assert.same({ "registerContext", "registerContext", "showContext", "inputDialog", "alertDialog", "notify", "showTextUI", "hideTextUI", "progressBar" }, names)
            assert.equals(0, #t.sent)
        end)
    end

    it("beside illenium-overlay the notices and hints are the overlay's, the menus stay here", function()
        local t = load({ overlay = true })
        menus(t, {})
        t.ui.notify({ title = "Done" })
        t.ui.showTextUI("[E] Store")
        t.ui.showContext("main")
        assert.equals("overlay:notify", t.lib[3].name)
        assert.equals("overlay:showTextUI", t.lib[4].name)
        assert.equals("interface_menu", t.last().type)
    end)

    it("a place is an E prompt of illenium-interact, which reads the key itself", function()
        local options, used = { interact = true }, 0
        local t = load(options)
        t.ui.enterPlace("Clothing Store", function() used = used + 1 end)
        assert.equals("Clothing Store", options.prompt.label)
        assert.is_false(t.ui.readsKey())
        assert.is_true(options.prompt.canShow())
        options.prompt.onSelect()
        assert.equals(1, used)
        menus(t, {})
        t.ui.showContext("main")
        assert.is_false(options.prompt.canShow())
        t.ui.leavePlace()
        assert.is_nil(options.prompt)
        assert.is_false(t.ui.readsKey())
    end)

    it("without it, or when it stops, a place is the key hint and the key is read here", function()
        local options = { interact = true }
        local t = load(options)
        t.ui.enterPlace("Barber", function() end)
        options.interact = false
        t.handlers.onClientResourceStop("illenium-interact")
        assert.equals("[E] Barber", t.last().payload.text)
        assert.is_true(t.ui.readsKey())
        t = load({ interact = true, interface = { hints = "ox_lib" } })
        t.ui.enterPlace("Barber", function() end)
        assert.equals("showTextUI", t.lib[1].name)
        assert.is_true(t.ui.readsKey())
    end)
end)
