-- Thumbnail capture studio (Config.Thumbnails.capture; README "Clothing thumbnails"): /appearancethumbs opens a capture
-- session for one admin. The client photographs every drawable on a stand-in ped in front of a key-colour backdrop; the
-- images are processed and written by server/thumbnails/capture.js. This file owns the command, the session token and
-- the private routing bucket.
local capture = Config.Thumbnails.capture

local sessions = {} -- [src] = { token, bucket = routing bucket before the session }

local SCOPES = { all = true, male = true, female = true, missing = true }

-- "all" | "male" | "female" | "missing" | "component:<id>" | "prop:<id>"; nil when not understood
local function parseScope(scope)
    scope = scope or "missing"
    if SCOPES[scope] then
        return scope
    end
    local kind, id = scope:match("^(%a+):(%d+)$")
    if (kind == "component" or kind == "prop" or kind == "overlay") and tonumber(id) then
        return scope
    end
end

local function endSession(src)
    local session = sessions[src]
    if not session then
        return
    end
    sessions[src] = nil
    if session.bucket and DoesPlayerExist(src) then
        SetPlayerRoutingBucket(src, session.bucket)
    end
    TriggerEvent("illenium-appearance:thumbnails:sessionEnd", src)
end

if capture.command then
    lib.addCommand(capture.command, {
        help = _L("thumbnails.command.help"),
        params = { { name = "scope", type = "string", help = _L("thumbnails.command.scope"), optional = true } },
        restricted = true
    }, function(source, args)
        if source <= 0 then
            print("^3[illenium-appearance] /" .. capture.command .. " runs in game: it photographs the clothes on your client.^0")
            return
        end
        local scope = parseScope(args.scope)
        if not scope then
            lib.notify(source, { title = _L("thumbnails.title"), description = _L("thumbnails.badScope"), type = "error", position = Config.NotifyOptions.position })
            return
        end
        if sessions[source] then
            lib.notify(source, { title = _L("thumbnails.title"), description = _L("thumbnails.running"), type = "error", position = Config.NotifyOptions.position })
            return
        end
        if GetResourceState("screenshot-basic") ~= "started" then
            lib.notify(source, { title = _L("thumbnails.title"), description = _L("thumbnails.noScreenshot"), type = "error", position = Config.NotifyOptions.position })
            return
        end
        local token = ("%x%x"):format(math.random(0, 0x7fffffff), GetGameTimer())
        local session = { token = token }
        if capture.routingBucket then
            session.bucket = GetPlayerRoutingBucket(source)
            SetPlayerRoutingBucket(source, capture.routingBucket)
        end
        sessions[source] = session
        local keyColor = capture.keyColor
        TriggerEvent("illenium-appearance:thumbnails:session", source, token, {
            size = math.max(64, math.min(1024, math.floor(tonumber(capture.size) or 256))),
            keyColor = { keyColor[1], keyColor[2], keyColor[3] },
            maxPerSession = capture.maxPerSession,
            threshold = capture.matte.threshold,
            open = capture.matte.open,
            feather = capture.matte.feather
        })
        TriggerClientEvent("illenium-appearance:client:thumbnailStudio", source, {
            token = token,
            scope = scope,
            perTexture = capture.perTexture == true,
            keyColor = { keyColor[1], keyColor[2], keyColor[3] }
        })
    end)
end

-- The client finished or cancelled
RegisterNetEvent("illenium-appearance:server:thumbnailStudioEnd", function(token)
    local session = sessions[source]
    if session and session.token == token then
        endSession(source)
    end
end)

AddEventHandler("playerDropped", function()
    endSession(source)
end)
