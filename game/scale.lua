-- Size of the whole interface: `scale` of the active theme (shared/theme.lua). On a server with illenium-framework its
-- value counts instead: the player's own setting, else the server's `ui.scale`. An open menu follows a change at once.
local client = client

local MIN_SCALE, MAX_SCALE = 0.6, 1.3
-- What illenium-framework shares: the server's settings, and what the player set in illenium-hub (kept on their computer)
local SERVER_STATE = "illenium:config:ui"
local PLAYER_EVENT = "illenium:access"
local PLAYER_RESOURCE, PLAYER_KEY = "illenium-hub", "access"

local server = GlobalState[SERVER_STATE]
local player = json.decode(GetExternalKvpString(PLAYER_RESOURCE, PLAYER_KEY) or "{}")

local function valid(scale)
    return type(scale) == "number" and scale >= MIN_SCALE and scale <= MAX_SCALE and scale or nil
end

local function themeScale()
    for _, theme in ipairs(Config.Theme.themes) do
        if theme.id == Config.Theme.currentTheme then
            return theme.illume and valid(theme.illume.scale)
        end
    end
end

function client.getInterfaceScale()
    -- Without the framework's server settings this is another server: what the player set elsewhere does not count here
    return server and (valid(player.scale) or valid(server.scale)) or themeScale() or 1
end

local shown = client.getInterfaceScale()

local function tellPage()
    local scale = client.getInterfaceScale()
    if scale == shown then return end
    shown = scale
    SendNuiMessage(json.encode({ type = "appearance_scale", payload = { scale = scale } }))
end

AddStateBagChangeHandler(SERVER_STATE, "global", function(_, _, value)
    server = value
    tellPage()
end)

AddEventHandler(PLAYER_EVENT, function(access)
    player = access
    tellPage()
end)
