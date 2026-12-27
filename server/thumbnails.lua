-- Capture studio, server side (Config.Thumbnails.capture / .studio; README "Capture studio", docs/capture-studio.md).
-- /appearancestudio opens the staff panel; a run there goes through the steps the staff member picks, in this order:
--   thumbnails: every drawable photographed on a stand-in ped and matted (server/thumbnails/capture.js, image.js);
--   arms: tops without GTA's forced-component data (addon packs) scored against candidate arms drawables
--     (server/thumbnails/arms.js scoreArms); confident fits are saved to data/autoarms.json, others queued for review;
--   gloves: every arms drawable classified into bare arm shapes and glove styles (groupGloves); data/glovearms.json.
-- /appearancethumbs <scope> [gender] starts the same run with the thumbnails step only (console / scripted use).
-- screenshot-basic posts every frame over HTTP to capture.js (never over the game connection), which checks the run's
-- token and plan. This file owns the commands, the routing bucket, the data files (shared/armsdata.lua) and the panel's
-- server callbacks (results, review queue, review decisions).
-- Config.Thumbnails.publish mode "http": capture.js uploads every image it writes to the media host (publish.js) and
-- `/appearancethumbs publish` or the panel's Results action uploads the images already captured; clients get the
-- published URLs once (latent event) and again after every finished batch.
local capture = Config.Thumbnails.capture
local studio = Config.Thumbnails.studio
local RESOURCE = GetCurrentResourceName()
local URLS_BYTES_PER_SECOND = 100000

-- Config.Thumbnails.publish with the server convars over it (Thumbnails.PublishConfig), and the upload target
-- (Thumbnails.PublishTarget): nil in mode "resource" or when incomplete. Read once at start.
local publishConfig, publishConvars = Thumbnails.PublishConfig(Config.Thumbnails.publish, GetConvar)
local publishTarget, publishProblem = Thumbnails.PublishTarget(publishConfig)

-- The effective mode and host, once (never the key); silent in the default mode without convars
do
    local origin = #publishConvars > 0 and (" (convars: %s)"):format(table.concat(publishConvars, ", ")) or ""
    if publishTarget then
        print(("[illenium-appearance] Thumbnails are published to %s (mode http, preset %s)%s"):format(publishTarget.url:match("^https?://[^/]+"), tostring(publishConfig.preset), origin))
        if publishTarget.authConvar and GetConvar(publishTarget.authConvar, "") == "" then
            print(("^3[illenium-appearance] Thumbnail publishing: set the media host key in server.cfg with `set %s \"<key>\"`; nothing is published until then.^0"):format(publishTarget.authConvar))
        end
    elseif publishConfig.mode == "http" then
        print(("^3[illenium-appearance] Thumbnail publishing is incomplete (%s)%s: images are only shown through %s.^0"):format(publishProblem, origin, Thumbnails.COMPANION))
    elseif publishConfig.mode ~= "resource" then
        print(("^3[illenium-appearance] Unknown thumbnail publish mode %q%s (resource or http): images are only shown through %s.^0"):format(tostring(publishConfig.mode), origin, Thumbnails.COMPANION))
    elseif origin ~= "" then
        print(("[illenium-appearance] Thumbnails are not published (mode resource)%s: players see them through %s when it is started"):format(origin, Thumbnails.COMPANION))
    end
end

local function publishSettings()
    return publishTarget and { target = publishTarget, keepLocal = publishConfig.keepLocal ~= false } or nil
end

local packedUrls -- Thumbnails.PackUrls of data/thumbnails.json; nil = not read yet, false = nothing published
local urlsSent = {} -- [src] = true once the player was sent the published URLs

local function getPackedUrls()
    if packedUrls == nil then
        packedUrls = Thumbnails.PackUrls(Thumbnails.DecodePublished(LoadResourceFile(RESOURCE, Thumbnails.PUBLISHED_FILE))) or false
    end
    return packedUrls or nil
end

local sessions = {} -- [src] = { token, steps, bucket = routing bucket before the session }

-- The studio's data files over the config (clients get them with the callback below and on every change)
ArmsData.Load(Config, function(path) return LoadResourceFile(RESOURCE, path) end)
Layering.Apply(Layering.Decode(LoadResourceFile(RESOURCE, Layering.FILE)))
lib.callback.register("illenium-appearance:server:armsData", function()
    return ArmsData.autoarms, ArmsData.glovearms, Layering.data
end)

local SCOPES = { all = true, male = true, female = true, missing = true }
local STEPS = { "thumbnails", "arms", "gloves", "layering" }
local MAX_REVIEW_ITEMS = 500 -- per kind of item in one review list
local MAX_PIECES = 2000 -- pieces of one "capture these again" run

-- "all" | "male" | "female" | "missing" | "component:<id>" | "prop:<id>" | "overlay:<id>"; nil when not understood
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

local function isStaff(src)
    return (studio.command and IsPlayerAceAllowed(src, "command." .. studio.command))
        or (capture.command and IsPlayerAceAllowed(src, "command." .. capture.command)) or false
end

local function notify(src, key, kind)
    lib.notify(src, { title = _L("thumbnails.title"), description = _L(key), type = kind or "error", position = Config.NotifyOptions.position })
end

-- Who started a publish, for the console log
local function describe(src)
    if src <= 0 then
        return "the server console"
    end
    return ("%s (id %d, %s)"):format(GetPlayerName(src) or "?", src, GetPlayerIdentifierByType(src, "license") or "no license")
end

---Uploads the images already captured (server/thumbnails/capture.js publishThumbnails; unchanged ones are skipped).
---`src` is staff (command ace or studio panel) or the console (0); logged. Returns { images } or { error = locale key }.
local function startPublish(src)
    if not publishTarget then
        return { error = "thumbnails.publish.off" }
    end
    local result = exports[RESOURCE]:publishThumbnails(src, publishSettings())
    if result.error then
        return { error = result.error == "running" and "thumbnails.publish.running" or "thumbnails.publish.noKey" }
    end
    print(("[illenium-appearance] Thumbnail publish of %d images to %s started by %s"):format(result.images, publishTarget.url:match("^https?://[^/]+"), describe(src)))
    return { images = result.images }
end

-- Where a staff member stood when a run started, kept in the resource KVP until the run ends, so a character the
-- server saved at the studio spot (a crash or shutdown mid-run with an older client that moved the ped there) is put
-- back (studioRescue). Keyed by character (or license without one).
local function originKey(src)
    local id = Framework.GetPlayerID(src) or GetPlayerIdentifierByType(src, "license")
    return id and ("studio:origin:" .. tostring(id)) or nil
end

local function rememberOrigin(src)
    local key = originKey(src)
    local ped = GetPlayerPed(src)
    if not key or not ped or ped == 0 then
        return
    end
    local coords = GetEntityCoords(ped)
    if Thumbnails.IsStudioSpot(coords) then
        return
    end
    SetResourceKvp(key, json.encode({ x = coords.x, y = coords.y, z = coords.z, heading = GetEntityHeading(ped), bucket = GetPlayerRoutingBucket(src) }))
end

local function endSession(src)
    local session = sessions[src]
    if not session then
        return
    end
    sessions[src] = nil
    local key = session.originKey
    if key then
        DeleteResourceKvp(key)
    end
    if session.bucket and DoesPlayerExist(src) then
        SetPlayerRoutingBucket(src, session.bucket)
    end
    TriggerEvent("illenium-appearance:thumbnails:sessionEnd", src)
end

local function reframeSettings()
    local reframe = type(capture.reframe) == "table" and capture.reframe or {}
    return {
        factor = math.max(1.1, math.min(2.0, tonumber(reframe.factor) or 1.35)),
        steps = math.max(0, math.min(5, math.floor(tonumber(reframe.steps) or 3)))
    }
end

-- Pieces of a "capture these again" run: { { gender, kind, id, drawable, texture } }, or nil when any is malformed
local function parsePieces(pieces)
    if type(pieces) ~= "table" or #pieces == 0 or #pieces > MAX_PIECES then
        return
    end
    local valid = {}
    for index, piece in ipairs(pieces) do
        local kind = type(piece) == "table" and piece.kind
        local id, drawable, texture = math.tointeger(piece.id), math.tointeger(piece.drawable), math.tointeger(piece.texture or 0)
        if (piece.gender ~= "male" and piece.gender ~= "female") or (kind ~= "component" and kind ~= "prop" and kind ~= "overlay")
            or not id or not drawable or not texture or drawable < 0 or texture < 0 then
            return
        end
        valid[index] = { gender = piece.gender, kind = kind, id = id, drawable = drawable, texture = texture }
    end
    return valid
end

---Opens a run for `src`. request = { scope, gender, steps = { thumbnails, arms, gloves }, pieces }; steps all false:
---a review session (routing bucket only, no uploads). Returns the client's plan, or nil and a locale key.
local function openRun(src, request)
    if sessions[src] then
        return nil, "thumbnails.running"
    end
    local scope = parseScope(request.scope)
    local gender = request.gender
    if gender ~= nil and gender ~= "male" and gender ~= "female" then
        scope = nil
    end
    local pieces
    if request.pieces ~= nil then
        pieces = parsePieces(request.pieces)
        scope = pieces and "all" or nil
    end
    if not scope then
        return nil, "thumbnails.badScope"
    end
    local steps, uploads = {}, false
    for _, step in ipairs(STEPS) do
        steps[step] = type(request.steps) == "table" and request.steps[step] == true or false
        uploads = uploads or steps[step]
    end
    if uploads and GetResourceState("screenshot-basic") ~= "started" then
        return nil, "thumbnails.noScreenshot"
    end
    local keyColor, reframe = capture.keyColor, reframeSettings()
    local token = exports[RESOURCE]:createThumbnailSession(src, {
        scope = scope,
        gender = gender,
        steps = steps,
        overlays = capture.overlays == true,
        size = math.max(64, math.min(1024, math.floor(tonumber(capture.size) or 256))),
        keyColor = { keyColor[1], keyColor[2], keyColor[3] },
        maxPerSession = capture.maxPerSession,
        maxUploadBytes = math.floor((tonumber(capture.maxUploadMB) or 48) * 1024 * 1024),
        closedBelow = tonumber(Config.Layering.closedBelow) or 0.01,
        threshold = capture.matte.threshold,
        open = capture.matte.open,
        feather = capture.matte.feather,
        minArea = tonumber(capture.matte.minArea) or 0.002,
        minExtent = math.max(0, math.min(1, tonumber(capture.matte.minExtent) or 0.4)),
        skinKeyThreshold = type(capture.skinKey) == "table" and tonumber(capture.skinKey.threshold) or nil,
        reframe = reframe,
        skip = type(capture.skip) == "table" and capture.skip or {},
        publish = publishSettings()
    })
    rememberOrigin(src)
    local session = { token = token, steps = steps, originKey = originKey(src) }
    if capture.routingBucket then
        session.bucket = GetPlayerRoutingBucket(src)
        SetPlayerRoutingBucket(src, capture.routingBucket)
    end
    sessions[src] = session
    return {
        token = token,
        scope = scope,
        gender = gender,
        steps = steps,
        pieces = pieces,
        reframe = reframe,
        perTexture = capture.perTexture == true,
        keyColor = { keyColor[1], keyColor[2], keyColor[3] },
        -- nil: the client posts to http://<the server it is connected to>/<resource>/thumbs/upload
        uploadUrl = type(capture.uploadUrl) == "string" and capture.uploadUrl ~= "" and capture.uploadUrl or nil,
        uploadsInFlight = math.max(1, math.min(4, math.floor(tonumber(capture.uploadsInFlight) or 2))),
        armsCandidates = type(studio.armsCandidates) == "table" and studio.armsCandidates or nil
    }
end

-- The session of `src` when `token` is its token and it runs `step` (nil: any)
local function sessionOf(src, token, step)
    local session = sessions[src]
    if session and session.token == token and (step == nil or session.steps[step]) then
        return session
    end
end

-- Data files (shared/armsdata.lua, shared/layering.lua): saved, applied to Config and sent to every client
local function broadcastData()
    TriggerLatentClientEvent("illenium-appearance:client:armsData", -1, 100000, ArmsData.autoarms, ArmsData.glovearms, Layering.data)
end

local function saveArmsData()
    SaveResourceFile(RESOURCE, ArmsData.AUTOARMS_FILE, ArmsData.Encode(ArmsData.autoarms), -1)
    SaveResourceFile(RESOURCE, ArmsData.GLOVEARMS_FILE, ArmsData.Encode(ArmsData.glovearms), -1)
    ArmsData.Apply(Config, ArmsData.autoarms, ArmsData.glovearms)
    broadcastData()
end

local function saveLayering()
    SaveResourceFile(RESOURCE, Layering.FILE, Layering.Encode(Layering.data), -1)
    Layering.Apply(Layering.data)
    broadcastData()
end

-- A layering result from the client: { mode, confidence, clipsWith, forcedUndershirt, c, l }, or nil
local function parseLayer(result)
    if type(result) ~= "table" or (result.mode ~= "closed" and result.mode ~= "open") then
        return
    end
    local clips = {}
    for index, drawable in ipairs(type(result.clipsWith) == "table" and result.clipsWith or {}) do
        if index > 64 then break end
        local integer = math.tointeger(drawable)
        if integer and integer >= 0 and integer <= 9999 then
            clips[#clips + 1] = integer
        end
    end
    local forced = type(result.forcedUndershirt) == "table" and math.tointeger(result.forcedUndershirt.drawable)
    return {
        mode = result.mode, clipsWith = clips,
        confidence = type(result.confidence) == "number" and math.max(0, math.min(1, result.confidence)) or 0,
        forcedUndershirt = forced and { drawable = forced, texture = math.tointeger(result.forcedUndershirt.texture) or 0 } or nil,
        c = type(result.c) == "string" and #result.c <= 64 and result.c or nil, l = math.tointeger(result.l),
    }
end

local function isIndex(value)
    local integer = math.tointeger(value)
    return integer ~= nil and integer >= 0 and integer <= 9999
end

-- An arms fit from the client: { drawable, texture, confidence, scores, c, l, ac, al }, or nil
local function parseFit(fit)
    if type(fit) ~= "table" or not isIndex(fit.drawable) or not isIndex(fit.texture or 0) then
        return
    end
    local scores = {}
    for index, entry in ipairs(type(fit.scores) == "table" and fit.scores or {}) do
        if index > 32 then
            break
        end
        if type(entry) == "table" and isIndex(entry.drawable) and type(entry.score) == "number" then
            scores[#scores + 1] = { drawable = math.tointeger(entry.drawable), texture = math.tointeger(entry.texture or 0) or 0, score = entry.score }
        end
    end
    local text = function(value) return type(value) == "string" and #value <= 64 and value or nil end
    local index = function(value) return isIndex(value) and math.tointeger(value) or nil end
    return {
        drawable = math.tointeger(fit.drawable), texture = math.tointeger(fit.texture or 0),
        confidence = type(fit.confidence) == "number" and math.max(0, math.min(1, fit.confidence)) or 0,
        scores = scores, c = text(fit.c), l = index(fit.l), ac = text(fit.ac), al = index(fit.al),
    }
end

local function gloveOptions()
    return {
        reviewBelow = tonumber(studio.glovesReviewBelow) or 0.6,
        styleDistance = tonumber(studio.glovesStyleDistance) or 0.12,
    }
end

local function startCommand(source, args)
    if args.scope == "publish" then
        local result = startPublish(source)
        local message = result.error and _L(result.error) or _L("thumbnails.publish.started"):format(result.images)
        if source <= 0 then
            print("[illenium-appearance] " .. message)
        else
            lib.notify(source, { title = _L("thumbnails.title"), description = message, type = result.error and "error" or "inform", position = Config.NotifyOptions.position })
        end
        return
    end
    -- Server console only (it writes a resource folder; in game it is an unknown scope): the opt-in companion resource
    if args.scope == "companion" and source <= 0 then
        local result = exports[RESOURCE]:writeThumbnailsCompanion(Thumbnails.COMPANION)
        if result.error == "not_ours" then
            print(("^3[illenium-appearance] %s was not written by this command: nothing was changed. Move it away first.^0"):format(result.path))
        elseif result.error then
            print("^3[illenium-appearance] There are no captured images in thumbnails/ to copy: capture them first.^0")
        else
            print(("[illenium-appearance] Wrote %d images to %s%s. Now run: refresh; ensure %s (and add the ensure to server.cfg)"):format(
                result.images, result.path, result.missing > 0 and (" (%d are no longer on disk)"):format(result.missing) or "", Thumbnails.COMPANION))
        end
        return
    end
    -- Server console only: main colours of images captured before they were measured
    if args.scope == "colours" and source <= 0 then
        local result = exports[RESOURCE]:measureThumbnailColours()
        print(("[illenium-appearance] %s"):format(result.error and "The colours are being measured already." or ("Measuring the main colour of %d images…"):format(result.images)))
        return
    end
    if source <= 0 then
        print("^3[illenium-appearance] The capture studio runs in game: it photographs the clothes on your client.^0")
        return
    end
    local plan, problem = openRun(source, { scope = args.scope, gender = args.gender, steps = { thumbnails = true } })
    if not plan then
        notify(source, problem)
        return
    end
    TriggerClientEvent("illenium-appearance:client:thumbnailStudio", source, plan)
end

if capture.command then
    lib.addCommand(capture.command, {
        help = _L("thumbnails.command.help"),
        params = {
            { name = "scope", type = "string", help = _L("thumbnails.command.scope"), optional = true },
            { name = "gender", type = "string", help = _L("thumbnails.command.gender"), optional = true }
        },
        restricted = true
    }, startCommand)
end

if studio.command then
    lib.addCommand(studio.command, { help = _L("thumbnails.command.studio"), restricted = true }, function(source)
        if source <= 0 then
            print("^3[illenium-appearance] /" .. studio.command .. " opens the capture studio panel in game.^0")
            return
        end
        TriggerClientEvent("illenium-appearance:client:studioOpen", source, {
            armsAccept = tonumber(studio.armsAccept) or 0.6,
            screenshot = GetResourceState("screenshot-basic") == "started",
        })
    end)
end

-- Panel: start a run (or a review session with every step off)
lib.callback.register("illenium-appearance:server:studioRun", function(source, request)
    if not isStaff(source) then
        return { error = "denied" }
    end
    local plan, problem = openRun(source, type(request) == "table" and request or {})
    if not plan then
        return { error = problem }
    end
    return { plan = plan }
end)

-- Arms step: the client's fit of one top; saved when confident, else queued for review
lib.callback.register("illenium-appearance:server:studioArms", function(source, token, gender, top, fit)
    fit = parseFit(fit)
    if not sessionOf(source, token, "arms") or (gender ~= "male" and gender ~= "female") or not isIndex(top) or not fit then
        return
    end
    local outcome = ArmsData.RecordTop(ArmsData.autoarms, gender, math.tointeger(top), fit, tonumber(studio.armsAccept) or 0.6, "auto")
    if outcome ~= "kept" then
        saveArmsData()
    end
    return outcome
end)

-- Staff mode in a clothing store (client/staffmode.lua): the arms staff chose for a top, or `reset` to forget them.
-- Returns the arms data when saved
lib.callback.register("illenium-appearance:server:staffArms", function(source, gender, top, data)
    local fit = parseFit(data)
    if not IsShopStaff(source) or (gender ~= "male" and gender ~= "female") or not isIndex(top) or not fit then
        return
    end
    top = math.tointeger(top)
    if data.reset == true then
        if not ArmsData.ForgetTop(ArmsData.autoarms, gender, top, fit.c, fit.l) then
            return
        end
    else
        -- One choice per top, also when addon packs moved its number since
        ArmsData.ForgetTop(ArmsData.autoarms, gender, top, fit.c, fit.l)
        fit.confidence = 1
        ArmsData.RecordTop(ArmsData.autoarms, gender, top, fit, 1, "staff")
    end
    saveArmsData()
    LogShopStaff(source, data.reset == true and ("reset the arms of top %d (%s)"):format(top, gender)
        or ("set the arms of top %d (%s) to %d"):format(top, gender, fit.drawable))
    return ArmsData.autoarms
end)

-- Layering step, first per gender: undershirt families and the two probe undershirts from the captured undershirt
-- images (server/thumbnails/arms.js groupUndershirts / chooseProbes), stored in data/layering.json. Returns
-- { probes, families } for the step (probes nil: the client falls back to Config.Layering.probes)
lib.callback.register("illenium-appearance:server:studioLayeringPrep", function(source, token, gender)
    if not sessionOf(source, token, "layering") or (gender ~= "male" and gender ~= "female") then
        return
    end
    local options = Layering.Options(Config.Layering, gender)
    local result = exports[RESOURCE]:analyseUndershirts(gender, { none = options.none, iou = tonumber(Config.Layering.familyIou) or 0.85 })
    if type(result) == "table" and not result.error then
        Layering.RecordFamilies(Layering.data, gender, result)
        saveLayering()
    end
    local section = Layering.data[gender] or {}
    return { probes = section.probes, families = Layering.Families(Config.Layering, gender) }
end)

-- Layering step: the client's result for one top (from GTA's shop data: source "data"; else from frames); saved when
-- confident, else queued for review
lib.callback.register("illenium-appearance:server:studioLayering", function(source, token, gender, top, result, fromData)
    local layer = parseLayer(result)
    if not sessionOf(source, token, "layering") or (gender ~= "male" and gender ~= "female") or not isIndex(top) or not layer then
        return
    end
    local outcome = Layering.RecordTop(Layering.data, gender, math.tointeger(top), layer, tonumber(Config.Layering.accept) or 0.6, fromData == true and "data" or "auto")
    if outcome ~= "kept" then
        saveLayering()
    end
    return outcome
end)

---Server export getWornLayers(source): the stored top and undershirt with what shows of the undershirt (Config.Layering),
---for inventories' paper dolls: { top = { drawable, texture }, worn = undershirt worn, visual = undershirt shown, hidden,
---swapped, refused }; nil without a character or for a model other than the freemode ones
exports("getWornLayers", function(src)
    local citizenID = Framework.GetPlayerID(src)
    local stored = citizenID and Framework.GetAppearance(citizenID)
    local gender = stored and Thumbnails.GENDERS[stored.model]
    if not gender or type(stored.components) ~= "table" then
        return
    end
    local slots = {}
    for _, component in pairs(stored.components) do
        if type(component) == "table" and component.component_id then
            slots[component.component_id] = component
        end
    end
    local top, undershirt = slots[11], slots[8]
    if not top or not undershirt then
        return
    end
    local rule = Layering.Rule(gender, top.drawable, top.collection, top.localIndex)
    local worn = { drawable = undershirt.drawable, texture = undershirt.texture or 0 }
    local result = Layering.Resolve(rule, worn, Layering.Options(Config.Layering, gender))
    return {
        top = { drawable = top.drawable, texture = top.texture or 0 },
        worn = worn, visual = result.undershirt, hidden = result.hidden, swapped = result.swapped == true, refused = result.refused == true,
    }
end)

-- Gloves step: the client sent every arms drawable of `gender`; group them and store the glove table
lib.callback.register("illenium-appearance:server:studioGloves", function(source, token, gender)
    if not sessionOf(source, token, "gloves") or (gender ~= "male" and gender ~= "female") then
        return
    end
    local result = exports[RESOURCE]:analyseGloves(source, gender, gloveOptions())
    if type(result) ~= "table" or result.error then
        return { error = result and result.error or "analysis" }
    end
    ArmsData.RecordGloves(ArmsData.glovearms, gender, result)
    saveArmsData()
    local section = ArmsData.glovearms[gender]
    print(("[illenium-appearance] Glove table (%s): %d bare shapes, %d styles, %d drawables for review, %d skipped."):format(
        gender, #section.shapes, #section.styles, #section.review, #(result.skipped or {})))
    return { shapes = #section.shapes, styles = #section.styles, review = #section.review, skipped = #(result.skipped or {}) }
end)

local function readManifest()
    return Thumbnails.Decode(LoadResourceFile(RESOURCE, Thumbnails.MANIFEST_FILE))
end

-- The captured drawables of one slot (its part of thumbnails/manifest.json), for a run that captures only what is
-- missing: clients cannot read thumbnails/
lib.callback.register("illenium-appearance:server:capturedSlot", function(source, gender, kind, id)
    if not isStaff(source) then
        return
    end
    local manifest = readManifest()
    local byKind = manifest and manifest.items[gender]
    return byKind and byKind[kind] and byKind[kind][tostring(id)] or {}
end)

-- Results: per gender and slot the images, empty and not-loaded pieces; arms and gloves data counts
lib.callback.register("illenium-appearance:server:studioResults", function(source)
    if not isStaff(source) then
        return
    end
    local slots = {}
    local manifest = readManifest()
    for _, gender in ipairs(ArmsData.GENDERS) do
        local index = Thumbnails.Index(manifest, gender)
        for kind, byId in pairs(index) do
            for id, slot in pairs(byId) do
                local row = { gender = gender, kind = kind, id = id, images = 0, empty = 0, notLoaded = 0, enlarged = 0, reduced = 0 }
                for _, entry in pairs(slot.drawables) do
                    row.images = row.images + #entry.textures
                    row.enlarged = row.enlarged + (entry.scale > 1 and 1 or 0)
                    row.reduced = row.reduced + (entry.scale < 1 and 1 or 0)
                    for _, reason in pairs(entry.empty) do
                        if reason == "not_loaded" then
                            row.notLoaded = row.notLoaded + 1
                        else
                            row.empty = row.empty + 1
                        end
                    end
                end
                slots[#slots + 1] = row
            end
        end
    end
    table.sort(slots, function(a, b)
        if a.gender ~= b.gender then return a.gender < b.gender end
        if a.kind ~= b.kind then return a.kind < b.kind end
        return a.id < b.id
    end)
    local arms, gloves, layering = {}, {}, {}
    for _, gender in ipairs(ArmsData.GENDERS) do
        local autoarms, glovearms = ArmsData.autoarms[gender] or {}, ArmsData.glovearms[gender] or {}
        local layers = { closed = 0, open = 0, clipping = 0, review = 0 }
        for _, entry in pairs((Layering.data[gender] or {}).tops or {}) do
            layers[entry.mode == "closed" and "closed" or "open"] = layers[entry.mode == "closed" and "closed" or "open"] + 1
            layers.clipping = layers.clipping + ((entry.clipsWith and #entry.clipsWith > 0) and 1 or 0)
        end
        for _ in pairs((Layering.data[gender] or {}).review or {}) do
            layers.review = layers.review + 1
        end
        layering[gender] = layers
        local counts = { auto = 0, staff = 0, review = 0 }
        for _, entry in pairs(autoarms.tops or {}) do
            counts[entry.source == "staff" and "staff" or "auto"] = counts[entry.source == "staff" and "staff" or "auto"] + 1
        end
        for _ in pairs(autoarms.review or {}) do
            counts.review = counts.review + 1
        end
        arms[gender] = counts
        gloves[gender] = { shapes = #(glovearms.shapes or {}), styles = #(glovearms.styles or {}), review = #(glovearms.review or {}) }
    end
    local publish = { mode = publishTarget and "http" or "resource" }
    if publishTarget then
        local published = Thumbnails.DecodePublished(LoadResourceFile(RESOURCE, Thumbnails.PUBLISHED_FILE))
        publish.published = 0
        for _, byKind in pairs(published and published.items or {}) do
            for _, byId in pairs(byKind) do
                for _, slot in pairs(byId) do
                    for _ in pairs(slot) do
                        publish.published = publish.published + 1
                    end
                end
            end
        end
        publish.running = exports[RESOURCE]:isPublishingThumbnails()
    end
    return { slots = slots, arms = arms, gloves = gloves, layering = layering, updated = manifest and manifest.updated, publish = publish }
end)

-- Results: upload the captured images to the media host (Config.Thumbnails.publish mode "http")
lib.callback.register("illenium-appearance:server:studioPublish", function(source)
    if not isStaff(source) then
        return { error = "denied" }
    end
    return startPublish(source)
end)

-- Review queue: low-confidence arm fits, uncertain glove drawables, pieces without an image
lib.callback.register("illenium-appearance:server:studioReviewList", function(source)
    if not isStaff(source) then
        return
    end
    local manifest = readManifest()
    local urls = publishTarget and getPackedUrls()
    local companion = GetResourceState(Thumbnails.COMPANION) == "started"
    local items = {}
    for _, gender in ipairs(ArmsData.GENDERS) do
        local index = Thumbnails.Index(manifest, gender)
        -- The item with the captured image of a piece (texture 0): `image` its path inside the companion resource
        -- while that is started, `imageUrl` its published URL when there is one
        local function withImage(item, kind, id, drawable)
            local slot = index[kind] and index[kind][id]
            local entry = slot and slot.drawables[drawable]
            local shown = entry and Thumbnails.Texture(entry, 0)
            if shown then
                item.image = companion and Thumbnails.CompanionPath(gender, kind, id, drawable, shown) or nil
                item.imageUrl = Thumbnails.PublishedUrl(urls, gender, kind, id, drawable, shown)
            end
            return item
        end
        local count = 0
        for key, entry in pairs((ArmsData.autoarms[gender] or {}).review or {}) do
            count = count + 1
            if count > MAX_REVIEW_ITEMS then break end
            local top = tonumber(key)
            items[#items + 1] = withImage({
                type = "arms", gender = gender, top = top, drawable = entry.drawable, texture = entry.texture or 0,
                confidence = entry.confidence, scores = entry.scores, c = entry.c, l = entry.l,
            }, "component", 11, top)
        end
        local glovearms = ArmsData.glovearms[gender] or {}
        local styles = {}
        for position, style in ipairs(glovearms.styles or {}) do
            styles[position] = style.name
        end
        for position, entry in ipairs(glovearms.review or {}) do
            if position > MAX_REVIEW_ITEMS then break end
            items[#items + 1] = withImage({
                type = "glove", gender = gender, drawable = entry.drawable, shape = entry.shape, style = entry.style,
                confidence = entry.confidence, reason = entry.reason, styles = styles,
            }, "component", 3, entry.drawable)
        end
        local layering = Layering.data[gender] or {}
        local familyNames = {}
        for position, family in ipairs(layering.families or {}) do
            familyNames[position] = family.name
        end
        for position, entry in ipairs(layering.familyReview or {}) do
            if position > MAX_REVIEW_ITEMS then break end
            items[#items + 1] = withImage({
                type = "family", gender = gender, drawable = entry.drawable, family = entry.family, confidence = entry.confidence,
                families = familyNames,
            }, "component", 8, entry.drawable)
        end
        count = 0
        for key, entry in pairs((Layering.data[gender] or {}).review or {}) do
            count = count + 1
            if count > MAX_REVIEW_ITEMS then break end
            local top = tonumber(key)
            items[#items + 1] = withImage({
                type = "layering", gender = gender, top = top, mode = entry.mode, confidence = entry.confidence,
                clipsWith = entry.clipsWith, c = entry.c, l = entry.l,
            }, "component", 11, top)
        end
        count = 0
        for kind, byId in pairs(index) do
            for id, slot in pairs(byId) do
                for drawable, entry in pairs(slot.drawables) do
                    for texture, reason in pairs(entry.empty) do
                        if reason ~= "confirmed" and count < MAX_REVIEW_ITEMS then
                            count = count + 1
                            items[#items + 1] = { type = "piece", gender = gender, kind = kind, id = id, drawable = drawable, texture = texture, reason = reason }
                        end
                    end
                end
            end
        end
    end
    return items
end)

-- A staff decision on a review item: arms { gender, top, drawable, texture, c, l, ac, al }, glove { gender, drawable,
-- shape, choice = style index | "new" | false }, piece { gender, kind, id, drawable, texture } (confirmed empty)
lib.callback.register("illenium-appearance:server:studioReviewResolve", function(source, item)
    if not isStaff(source) or type(item) ~= "table" or (item.gender ~= "male" and item.gender ~= "female") then
        return false
    end
    if item.type == "arms" then
        local fit = parseFit(item)
        if not fit or not isIndex(item.top) then
            return false
        end
        fit.confidence = 1
        ArmsData.RecordTop(ArmsData.autoarms, item.gender, math.tointeger(item.top), fit, 1, "staff")
        saveArmsData()
        return true
    elseif item.type == "glove" then
        local choice = item.choice
        if choice ~= "new" and choice ~= false then
            choice = math.tointeger(choice)
        end
        if choice == nil or not isIndex(item.drawable) then
            return false
        end
        local result = ArmsData.ConfirmGlove(ArmsData.glovearms, item.gender, math.tointeger(item.drawable), math.tointeger(item.shape), choice)
        if result == nil then
            return false
        end
        saveArmsData()
        return true
    elseif item.type == "family" then
        local choice = item.choice ~= false and math.tointeger(item.choice) or false
        if not isIndex(item.drawable) or Layering.ConfirmFamily(Layering.data, item.gender, math.tointeger(item.drawable), choice) == nil then
            return false
        end
        saveLayering()
        return true
    elseif item.type == "layering" then
        local layer = parseLayer(item)
        if not layer or not isIndex(item.top) then
            return false
        end
        layer.confidence = 1
        Layering.RecordTop(Layering.data, item.gender, math.tointeger(item.top), layer, 1, "staff")
        saveLayering()
        return true
    elseif item.type == "piece" then
        return exports[RESOURCE]:markThumbnail(item.gender, item.kind, math.tointeger(item.id), math.tointeger(item.drawable), math.tointeger(item.texture or 0), "confirmed") == true
    end
    return false
end)

-- Post-processing of the images already written (server/thumbnails/capture.js reprocess)
lib.callback.register("illenium-appearance:server:studioReprocess", function(source)
    if not isStaff(source) then
        return
    end
    return exports[RESOURCE]:reprocessThumbnails()
end)

-- A character at the studio spot (client/studio.lua checks on load): where to put it, { x, y, z, heading } — the
-- remembered spot of its last run, else Config.Thumbnails.studio.safeSpawn. nil when the player is not at the studio
-- (the server checks the ped's position) or is in a run.
lib.callback.register("illenium-appearance:server:studioRescue", function(source)
    local ped = GetPlayerPed(source)
    if sessions[source] or not ped or ped == 0 or not Thumbnails.IsStudioSpot(GetEntityCoords(ped)) then
        return
    end
    local key = originKey(source)
    local text = key and GetResourceKvpString(key)
    local ok, origin = pcall(json.decode, text or "")
    if key then
        DeleteResourceKvp(key)
    end
    if capture.routingBucket and GetPlayerRoutingBucket(source) == capture.routingBucket then
        SetPlayerRoutingBucket(source, ok and type(origin) == "table" and tonumber(origin.bucket) or 0)
    end
    if ok and type(origin) == "table" and tonumber(origin.x) and tonumber(origin.y) and tonumber(origin.z) then
        return { x = origin.x, y = origin.y, z = origin.z, heading = tonumber(origin.heading) or 0.0 }
    end
    local safe = studio.safeSpawn
    return { x = safe.x, y = safe.y, z = safe.z, heading = safe.heading or 0.0 }
end)

-- The client finished or cancelled
RegisterNetEvent("illenium-appearance:server:thumbnailStudioEnd", function(token)
    local session = sessions[source]
    if session and session.token == token then
        endSession(source)
    end
end)

AddEventHandler("playerDropped", function()
    endSession(source)
    urlsSent[source] = nil
end)

-- Published URLs (Config.Thumbnails.publish mode "http"): every player asks once (game/thumbnails.lua); sent latent
-- with the capture manifest (this resource does not ship thumbnails/, so clients cannot read it themselves)
RegisterNetEvent("illenium-appearance:server:thumbnailUrls", function()
    local src = source
    if not publishTarget or urlsSent[src] then
        return
    end
    urlsSent[src] = true
    local urls = getPackedUrls()
    TriggerLatentClientEvent("illenium-appearance:client:thumbnailUrls", src, URLS_BYTES_PER_SECOND, urls, urls and LoadResourceFile(RESOURCE, Thumbnails.MANIFEST_FILE) or nil)
end)

local function sendUrlsToAll()
    local urls = getPackedUrls()
    TriggerLatentClientEvent("illenium-appearance:client:thumbnailUrls", -1, URLS_BYTES_PER_SECOND, urls, urls and LoadResourceFile(RESOURCE, Thumbnails.MANIFEST_FILE) or nil)
end

-- `appearancethumbs colours` finished (server/thumbnails/capture.js)
AddEventHandler("illenium-appearance:thumbnails:measured", function(measured, missing)
    print(("[illenium-appearance] Measured %d images%s.%s"):format(measured, missing > 0 and (" (%d are not on disk)"):format(missing) or "",
        publishTarget and "" or (" Run \"%s companion\" to pass the colours on to players."):format(tostring(capture.command))))
    if publishTarget and measured > 0 then
        sendUrlsToAll()
    end
end)

-- A publish batch finished (server/thumbnails/capture.js): the new URLs go to every player once, the staff member who
-- started it is told the outcome
AddEventHandler("illenium-appearance:thumbnails:published", function(src, summary)
    packedUrls = nil
    if publishTarget and summary.published > 0 then
        sendUrlsToAll()
    end
    if src > 0 and GetPlayerName(src) then
        lib.notify(src, {
            title = _L("thumbnails.title"),
            description = _L("thumbnails.publish.done"):format(summary.published, summary.unchanged, summary.failed),
            type = summary.failed > 0 and "warning" or "success",
            position = Config.NotifyOptions.position,
        })
    end
end)

-- A restart or stop of the resource during a run: every staff member gets their routing bucket back (the client
-- restores its camera, ped and HUD in client/thumbstudio.lua)
AddEventHandler("onResourceStop", function(resource)
    if resource ~= RESOURCE then
        return
    end
    for src in pairs(sessions) do
        endSession(src)
    end
end)
