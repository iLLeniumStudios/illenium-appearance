-- Controller in the editor (Config.EditorController): the page has the focus and only knows keys, so the buttons are read
-- here and sent as the key that does the same (NUI message appearance_key). Nothing runs while the editor is closed.
if not Config.EditorController then return end

local client = client

local FRONTEND = 2 -- control group of the menu buttons
local BUTTONS = {
    { control = 188, key = "ArrowUp", held = true }, -- D-pad
    { control = 187, key = "ArrowDown", held = true },
    { control = 189, key = "ArrowLeft", held = true },
    { control = 190, key = "ArrowRight", held = true },
    { control = 205, key = "q" }, -- LB / RB: body part
    { control = 206, key = "e" },
    { control = 207, key = "z" }, -- LT / RT: colour
    { control = 208, key = "x" },
    { control = 201, key = " " }, -- A
    { control = 202, key = "Escape" }, -- B
    { control = 203, key = "f" }, -- X: favourite
    { control = 204, key = "t" }, -- Y: turn around
    { control = 199, key = "Enter" }, -- Start: pay / save
}
local STICK_X, STICK_Y = 220, 221
local STICK_DEAD_ZONE = 0.2
local STICK_DEGREES = 130.0 -- per second
local HOLD_MS, REPEAT_MS = 350, 60
local IDLE_MS = 250 -- how often to look whether a controller took over from the mouse

local function press(key)
    SendNuiMessage(json.encode({ type = "appearance_key", payload = { key = key } }))
end

local function stick(control)
    local value = GetDisabledControlNormal(FRONTEND, control)
    return math.abs(value) > STICK_DEAD_ZONE and value or 0.0
end

local function readButtons(repeatAt)
    local now = GetGameTimer()
    for i = 1, #BUTTONS do
        local button = BUTTONS[i]
        if IsDisabledControlJustPressed(FRONTEND, button.control) then
            press(button.key)
            repeatAt[button] = button.held and now + HOLD_MS or nil
        elseif repeatAt[button] then
            if not IsDisabledControlPressed(FRONTEND, button.control) then
                repeatAt[button] = nil
            elseif now >= repeatAt[button] then
                press(button.key)
                repeatAt[button] = now + REPEAT_MS
            end
        end
    end
end

local visit -- the open editor's own table: a thread of an earlier one, still waiting, ends

AddEventHandler("illenium-appearance:client:customizationStarted", function()
    local current = {}
    visit = current
    CreateThread(function()
        local repeatAt = {}
        while visit == current and client.isPlayerCustomizing() do
            if IsUsingKeyboard(0) then
                Wait(IDLE_MS)
            else
                -- The buttons belong to the page: no walking, shooting or pause menu
                DisableAllControlActions(0)
                DisableAllControlActions(FRONTEND)
                readButtons(repeatAt)
                if Config.EnableOrbitCamera then
                    local degrees = STICK_DEGREES * GetFrameTime()
                    client.orbitCamera(-stick(STICK_X) * degrees, 0.0, 0.0, stick(STICK_Y) * degrees)
                end
                Wait(0)
            end
        end
    end)
end)
