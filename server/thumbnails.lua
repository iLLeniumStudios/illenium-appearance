-- Thumbnail capture studio (Config.Thumbnails.capture; README "Clothing thumbnails", docs/capture-studio.md):
-- /appearancethumbs opens a capture run for one admin. The client photographs every drawable on a stand-in ped and
-- screenshot-basic posts the frames over HTTP to server/thumbnails/capture.js (never over the game connection), which
-- checks the run's token and plan, processes and writes the images. This file owns the command and the routing bucket;
-- capture.js creates the token (export createThumbnailSession).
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
        params = {
            { name = "scope", type = "string", help = _L("thumbnails.command.scope"), optional = true },
            { name = "gender", type = "string", help = _L("thumbnails.command.gender"), optional = true }
        },
        restricted = true
    }, function(source, args)
        if source <= 0 then
            print("^3[illenium-appearance] /" .. capture.command .. " runs in game: it photographs the clothes on your client.^0")
            return
        end
        local scope = parseScope(args.scope)
        local gender = args.gender
        if gender ~= nil and gender ~= "male" and gender ~= "female" then
            scope = nil
        end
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
        local keyColor = capture.keyColor
        local reframe = type(capture.reframe) == "table" and capture.reframe or {}
        reframe = {
            factor = math.max(1.1, math.min(2.0, tonumber(reframe.factor) or 1.35)),
            steps = math.max(0, math.min(5, math.floor(tonumber(reframe.steps) or 3)))
        }
        local token = exports[GetCurrentResourceName()]:createThumbnailSession(source, {
            scope = scope,
            gender = gender,
            overlays = capture.overlays == true,
            size = math.max(64, math.min(1024, math.floor(tonumber(capture.size) or 256))),
            keyColor = { keyColor[1], keyColor[2], keyColor[3] },
            maxPerSession = capture.maxPerSession,
            maxUploadBytes = math.floor((tonumber(capture.maxUploadMB) or 48) * 1024 * 1024),
            threshold = capture.matte.threshold,
            open = capture.matte.open,
            feather = capture.matte.feather,
            minArea = tonumber(capture.matte.minArea) or 0.002,
            minExtent = math.max(0, math.min(1, tonumber(capture.matte.minExtent) or 0.4)),
            reframe = reframe
        })
        local session = { token = token }
        if capture.routingBucket then
            session.bucket = GetPlayerRoutingBucket(source)
            SetPlayerRoutingBucket(source, capture.routingBucket)
        end
        sessions[source] = session
        TriggerClientEvent("illenium-appearance:client:thumbnailStudio", source, {
            token = token,
            scope = scope,
            gender = gender,
            reframe = reframe,
            perTexture = capture.perTexture == true,
            keyColor = { keyColor[1], keyColor[2], keyColor[3] },
            -- nil: the client posts to http://<the server it is connected to>/<resource>/thumbs/upload
            uploadUrl = type(capture.uploadUrl) == "string" and capture.uploadUrl ~= "" and capture.uploadUrl or nil,
            uploadsInFlight = math.max(1, math.min(4, math.floor(tonumber(capture.uploadsInFlight) or 2)))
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
