-- Menus, dialogs, notices, key hints and progress bars (Config.Interface). Each kind is drawn by the page of this
-- resource, or by ox_lib when the config says so or the running UI variant cannot draw it (feature "interface").
-- The functions take what their ox_lib namesakes take, limited to the fields this resource uses.

Interface = {}

local OVERLAY = "illenium-overlay" -- illenium framework: draws the notices, hints and progress bars of every resource

local contexts = {}
local openMenu -- { id, token }
local openDialog -- { answer = promise, close = message type }
local shownHint -- who draws the hint: "page", "overlay" or "ox_lib"
local lastToken = 0

local function send(kind, payload)
    SendNUIMessage({ type = kind, payload = payload or {} })
end

-- Who draws this kind: "page", "overlay" or "ox_lib"
local function drawnBy(kind)
    if Config.Interface[kind] == "ox_lib" then
        return "ox_lib"
    end
    if kind ~= "menus" and GetResourceState(OVERLAY) == "started" then
        return "overlay"
    end
    return client.isUIFeatureActive("interface") and "page" or "ox_lib"
end

local function nextToken()
    lastToken = lastToken + 1
    return lastToken
end

local function answerLabels(labels)
    labels = labels or {}
    return {
        confirm = labels.confirm or _L("UI.editor.confirm"),
        cancel = labels.cancel or _L("outfits.delete.confirm.cancel"),
    }
end

-- The titles made for ox_lib start with an emoji and a bar
local function withoutEmoji(title)
    return (title:gsub("^%S+ | ", ""))
end

-- A freemode model's name tells a player nothing; ox_lib's menus show it as they always did
local function withoutModelNames(text)
    return not (text and text:find("mp_[mf]_freemode_01")) and text or nil
end

local function takeFocus()
    SetNuiFocus(true, true)
    SetNuiFocusKeepInput(false)
end

-- The editor and the studio share the page's focus: it stays while one of them, a menu or a dialog is open
local function releaseFocus()
    if not openMenu and not openDialog and not client.isPlayerCustomizing() and not client.isStudioOpen() then
        SetNuiFocus(false, false)
    end
end

-- Menus

function Interface.drawsMenus()
    return drawnBy("menus") == "page"
end

function Interface.registerContext(menu)
    contexts[menu.id] = menu
    lib.registerContext(menu)
end

local function closeMenu()
    if openMenu then
        openMenu = nil
        send("interface_menu_close")
        releaseFocus()
    end
end

function Interface.showContext(id)
    local menu = contexts[id]
    if not menu or drawnBy("menus") ~= "page" then
        lib.showContext(id)
        return
    end
    local options = {}
    for i = 1, #menu.options do
        local option = menu.options[i]
        options[i] = {
            title = option.title,
            description = withoutModelNames(option.description),
            icon = option.icon,
            iconColor = option.iconColor,
            disabled = option.disabled or nil,
            action = option.action or nil, -- Shown as a button under the list: not one of the things to choose from
            opens = option.menu ~= nil or option.arrow or nil,
        }
    end
    openMenu = { id = id, token = nextToken() }
    send("interface_menu", { token = openMenu.token, title = withoutEmoji(menu.title), back = menu.menu and _L("menu.returnTitle") or nil, options = options })
    takeFocus()
end

RegisterNUICallback("interface_menu_select", function(data, cb)
    cb(1)
    if not openMenu or data.token ~= openMenu.token then
        return
    end
    local menu = contexts[openMenu.id]
    if data.action == "back" and menu.menu then
        Interface.showContext(menu.menu)
        return
    end
    local option = data.action == "select" and menu.options[data.index]
    if option and option.disabled then
        return
    end
    if option and option.menu then
        Interface.showContext(option.menu)
        return
    end
    closeMenu()
    if not option then
        return
    end
    if option.onSelect then
        option.onSelect(option.args)
    end
    if option.event then
        TriggerEvent(option.event, option.args)
    end
end)

-- Dialogs: one at a time, a second one is refused (nil) as ox_lib does

local function ask(kind, payload)
    if openDialog then
        return nil
    end
    local dialog = { answer = promise.new(), token = nextToken() }
    openDialog = dialog
    payload.token = dialog.token
    send(kind, payload)
    takeFocus()
    return Citizen.Await(dialog.answer)
end

local function answerDialog(answer)
    local dialog = openDialog
    if dialog then
        openDialog = nil
        send("interface_dialog_close")
        releaseFocus()
        dialog.answer:resolve(answer)
    end
end

-- rows: "input" and "select". Returns the values in the order of the rows, nil when cancelled
function Interface.inputDialog(title, rows)
    if drawnBy("menus") ~= "page" then
        return lib.inputDialog(title, rows)
    end
    return ask("interface_input", { title = title, rows = rows, labels = answerLabels() })
end

-- "confirm", "cancel", or nil when closed by closeAlertDialog
function Interface.alertDialog(data)
    if drawnBy("menus") ~= "page" then
        return lib.alertDialog(data)
    end
    return ask("interface_alert", { title = data.header, message = data.content, labels = answerLabels(data.labels) })
end

function Interface.closeAlertDialog()
    if openDialog then
        answerDialog(nil)
    else
        lib.closeAlertDialog()
    end
end

RegisterNUICallback("interface_answer", function(data, cb)
    cb(1)
    if openDialog and data.token == openDialog.token then
        answerDialog(data.answer)
    end
end)

-- An editor that opens replaces the menu; one that ends drops the focus an open dialog still needs
AddEventHandler("illenium-appearance:client:customizationStarted", closeMenu)
AddEventHandler("illenium-appearance:client:customizationEnded", function(_, outcome)
    if openDialog and outcome ~= client.EditorOutcome.stopped then
        takeFocus()
    end
end)

-- The page loads again (game/ui.lua): what was open on it is gone
function client.interfaceReloaded()
    openMenu = nil
    shownHint = nil
    if openDialog then
        answerDialog(nil)
    else
        releaseFocus()
    end
end

-- Notices

function Interface.notify(data)
    local by = drawnBy("notices")
    if by == "page" then
        send("interface_notice", {
            title = data.title,
            message = data.description,
            kind = data.type,
            duration = data.duration,
            position = data.position,
        })
    elseif by == "overlay" then
        exports[OVERLAY]:notify(data)
    else
        lib.notify(data)
    end
end

RegisterNetEvent("illenium-appearance:client:notify", function(data)
    Interface.notify(data)
end)

-- Key hints

function Interface.hideTextUI()
    if shownHint == "page" then
        send("interface_hint")
    elseif shownHint == "overlay" then
        exports[OVERLAY]:hideTextUI()
    elseif shownHint then
        lib.hideTextUI()
    end
    shownHint = nil
end

function Interface.showTextUI(text, options)
    local by = drawnBy("hints")
    if shownHint and shownHint ~= by then
        Interface.hideTextUI()
    end
    shownHint = by
    if by == "page" then
        send("interface_hint", { text = text, position = options and options.position })
    elseif by == "overlay" then
        exports[OVERLAY]:showTextUI(text, options)
    else
        lib.showTextUI(text, options)
    end
end

-- Places: what E does in the zone the player stands in

local INTERACT = "illenium-interact" -- illenium framework: the E prompts of every resource, with the player's own key
local PROMPT = "place"

local place -- { text, onUse, prompted }

local function promptShows()
    return not openMenu and not openDialog and not client.isPlayerCustomizing()
end

local function showPlace()
    place.prompted = Config.Interface.hints ~= "ox_lib" and not Config.UseRadialMenu and GetResourceState(INTERACT) == "started"
    if not place.prompted then
        Interface.showTextUI((Config.UseRadialMenu and "" or "[E] ") .. place.text, Config.TextUIOptions)
        return
    end
    -- The zone decides when it is there: the prompt itself reaches further than any zone and floats at the player
    local coords = GetEntityCoords(cache.ped)
    exports[INTERACT]:registerPrompt({
        id = PROMPT,
        coords = { x = coords.x, y = coords.y, z = coords.z },
        radius = 100.0,
        height = 100.0,
        area = true,
        when = "foot",
        label = place.text,
        action = _L("textUI.open"),
        canShow = promptShows,
        onSelect = function()
            Interface.usePlace()
        end
    })
end

function Interface.enterPlace(text, onUse)
    place = { text = text, onUse = onUse }
    showPlace()
end

function Interface.leavePlace()
    if place and place.prompted and GetResourceState(INTERACT) == "started" then
        exports[INTERACT]:removePrompt(PROMPT)
    end
    place = nil
    Interface.hideTextUI()
end

-- In its own thread: a menu awaits server callbacks, which must not hold up the caller
function Interface.usePlace()
    if place then
        CreateThread(place.onUse)
    end
end

-- Whether this resource has to look for the key itself
function Interface.readsKey()
    return place ~= nil and not place.prompted
end

local function interactChanged(resource)
    if resource == INTERACT and place then
        Interface.hideTextUI()
        showPlace()
    end
end
AddEventHandler("onClientResourceStart", interactChanged)
AddEventHandler("onClientResourceStop", interactChanged)

-- Progress

local CANCEL_CONTROL = 73 -- X
local BLOCKED_CONTROLS = {
    move = { 21, 30, 31, 36, 22 },
    car = { 63, 64, 71, 72, 75, 23 },
    combat = { 24, 25, 37, 140, 141, 142, 257, 263 },
}

-- true when the time ran out, false when it was cancelled
function Interface.progressBar(data)
    local by = drawnBy("progress")
    if by == "overlay" then
        return exports[OVERLAY]:progressBar(data)
    elseif by == "ox_lib" then
        return lib.progressBar(data)
    end

    local anim = data.anim
    if anim then
        lib.requestAnimDict(anim.dict)
        TaskPlayAnim(cache.ped, anim.dict, anim.clip, 3.0, 1.0, -1, 49, 0.0, false, false, false)
        RemoveAnimDict(anim.dict)
    end
    send("interface_progress", { label = data.label, duration = data.duration, cancel = data.canCancel and answerLabels().cancel or nil })

    local finish, done = GetGameTimer() + data.duration, true
    while GetGameTimer() < finish do
        for name in pairs(data.disable or {}) do
            local controls = BLOCKED_CONTROLS[name]
            for i = 1, #controls do
                DisableControlAction(0, controls[i], true)
            end
        end
        DisableControlAction(0, CANCEL_CONTROL, true)
        if data.canCancel and IsDisabledControlJustPressed(0, CANCEL_CONTROL) or not data.useWhileDead and IsEntityDead(cache.ped) then
            done = false
            break
        end
        Wait(0)
    end

    send("interface_progress")
    if anim then
        StopAnimTask(cache.ped, anim.dict, anim.clip, 1.0)
    end
    return done
end
