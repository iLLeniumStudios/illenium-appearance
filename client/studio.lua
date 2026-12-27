-- Capture studio, client side of the staff panel and of the steps after the thumbnails (README "Capture studio",
-- docs/capture-studio.md). client/thumbstudio.lua owns the studio itself (stand-in, pose, camera, uploads, thumbnails
-- step) and exposes it as CaptureStudio; this file adds:
--   the arms step: tops without GTA's forced-component data photographed without arms and with every candidate arms
--     drawable; the server scores each frame (server/thumbnails/arms.js scoreArms) and this client picks the best fit
--     (ArmsData.Pick), which the server saves or queues for review (data/autoarms.json);
--   the gloves step: every arms drawable photographed; the server groups them into bare shapes and glove styles
--     (groupGloves) and saves data/glovearms.json;
--   the panel (/appearancestudio, NUI messages studio_*): runs with progress, pause and stop, results, and the review
--     queue with the live stand-in (arm fits adjusted with the arrows, glove matches, pieces without an image);
--   the studio's arms and gloves data from the server, applied over the config (shared/armsdata.lua).
local client = client
local S = CaptureStudio

-- Cameras of the steps and the review (presets like CAMERAS in client/thumbstudio.lua)
local ARMS_VIEW = { bone = "spine", up = 0.08, distance = 1.25, fov = 38.0, angle = 0.0 } -- shoulders and upper arms
local GLOVES_VIEW = { bone = "spine", up = -0.22, distance = 1.95, fov = 38.0, angle = 0.0 } -- both arms and hands
local DEFAULT_CANDIDATES = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 }

-- The studio's arms, gloves and layering data, from the server at start and on every change
local function applyData(autoarms, glovearms, layering)
    if type(autoarms) == "table" and type(glovearms) == "table" then
        ArmsData.Apply(Config, autoarms, glovearms)
    end
    if type(layering) == "table" then
        Layering.Apply(layering)
    end
end

CreateThread(function()
    local ok, autoarms, glovearms, layering = pcall(lib.callback.await, "illenium-appearance:server:armsData", false)
    if ok then
        applyData(autoarms, glovearms, layering)
    end
end)

RegisterNetEvent("illenium-appearance:client:armsData", applyData)

-- A character found at the studio spot (saved there by a crash mid-run with an earlier version, which moved the ped):
-- the server says where it belongs (its spot before the run, else a safe default); unfrozen, visible, camera back
local function rescueFromStudio()
    local ped = cache.ped
    if S.isRunning() or not Thumbnails.IsStudioSpot(GetEntityCoords(ped)) then
        return
    end
    local ok, spot = pcall(lib.callback.await, "illenium-appearance:server:studioRescue", false)
    if not ok or type(spot) ~= "table" then
        return
    end
    RenderScriptCams(false, false, 0, true, true)
    ClearFocus()
    FreezeEntityPosition(ped, false)
    SetEntityCoords(ped, spot.x + 0.0, spot.y + 0.0, spot.z + 0.0, false, false, false, false)
    SetEntityHeading(ped, spot.heading + 0.0)
    SetEntityVisible(ped, true, false)
    SetEntityInvincible(ped, false)
    print(("[illenium-appearance] Moved the character from the capture studio spot back to %.1f, %.1f, %.1f."):format(spot.x, spot.y, spot.z))
end

AddEventHandler("illenium-appearance:client:appearanceApplied", function(_, source)
    if source == "load" then
        rescueFromStudio()
    end
end)

CreateThread(function()
    while not NetworkIsPlayerActive(PlayerId()) do
        Wait(1000)
    end
    Wait(5000)
    rescueFromStudio()
end)

-- Which steps a scope covers: arms with the tops (component 11), gloves with the arms (component 3)
local function coversSlot(plan, id)
    if plan.pieces then
        return false
    end
    local kind, slot = plan.scope:match("^(%a+):(%d+)$")
    return not kind or (kind == "component" and tonumber(slot) == id)
end

-- Collection and index of a drawable for the data file (addon packs), or nil
local function collectionOf(ped, id, drawable)
    local collection, localIndex = client.getCollectionData(ped, id, drawable, false)
    if collection and collection ~= "" then
        return collection, localIndex
    end
end

-- What a top's arms come from: "forced" (GTA's data), "staff", "config" (Config.AutoArmsOverrides by hand), "auto"
-- (an earlier fit), "review" (queued) or nil
local function armsSource(ped, gender, top)
    local section = ArmsData.autoarms and ArmsData.autoarms[gender] or {}
    local entry = section.tops and section.tops[tostring(top)]
    local collection, localIndex = collectionOf(ped, 11, top)
    if collection then
        for _, saved in pairs(section.tops or {}) do
            if saved.c == collection and saved.l == localIndex then
                entry = saved
            end
        end
    end
    if entry then
        return entry.source == "staff" and "staff" or "auto"
    end
    if client.getForcedArms(ped, top, 0) then
        return "forced"
    end
    if section.review and section.review[tostring(top)] then
        return "review"
    end
    if Config.AutoArmsOverrides[gender] and Config.AutoArmsOverrides[gender][top] ~= nil then
        return "config"
    end
end

client.getArmsSource = armsSource

local function candidatesFor(plan, gender, ped)
    local listed = plan.armsCandidates and plan.armsCandidates[gender] or ArmsData.Shapes(gender) or DEFAULT_CANDIDATES
    local count = GetNumberOfPedDrawableVariations(ped, 3)
    local candidates = {}
    for _, drawable in ipairs(listed) do
        drawable = math.tointeger(drawable)
        if drawable and drawable >= 0 and drawable < count then
            candidates[#candidates + 1] = drawable
        end
    end
    return candidates
end

-- Arms step (see the file header). Scope "missing" fits only tops without any arms data; other scopes also fit again
-- the tops an earlier run fitted automatically (staff fits, config overrides and GTA's data stay).
S.steps.arms = function(run, cam)
    local plan = run.plan
    if not coversSlot(plan, 11) then
        return
    end
    local results = { saved = 0, review = 0, kept = 0, failed = 0 }
    run.results.arms = results
    for _, gender in ipairs(S.plannedGenders(plan.scope, plan.gender)) do
        if S.isStopped(run) then break end
        local ped = S.spawnStandIn(gender)
        S.dress(ped, gender, "hidden", nil)
        Wait(150)
        local view = S.viewFor(ped, ARMS_VIEW)
        S.applyCamera(cam, view)
        Wait(0)
        local tops = {}
        for top = 0, GetNumberOfPedDrawableVariations(ped, 11) - 1 do
            local source = armsSource(ped, gender, top)
            if source == nil or (plan.scope ~= "missing" and source == "auto") then
                tops[#tops + 1] = top
            end
        end
        local candidates = candidatesFor(plan, gender, ped)
        if #tops > 0 and #candidates > 0 and S.sendBaseline(run, { token = plan.token, mode = "armsbase", gender = gender }) then
            for position, top in ipairs(tops) do
                if not S.checkpoint(run) then break end
                S.report(run, {
                    step = "arms", gender = gender, kind = "component", id = 11, drawable = top, done = position - 1, total = #tops,
                    text = string.format(_L("thumbnails.armsProgress"), gender, top, position, #tops),
                })
                S.dress(ped, gender, "hidden", nil)
                S.waitForStreaming(ped, "component", 11, top, 0)
                if S.sendBaseline(run, { token = plan.token, mode = "armstop", gender = gender, top = top }) then
                    local scores = {}
                    for _, drawable in ipairs(candidates) do
                        if S.isStopped(run) then break end
                        S.waitForStreaming(ped, "component", 3, drawable, 0)
                        S.waitForSlot(run, run.limit)
                        local upload = S.startUpload(run, { token = plan.token, mode = "armscand", gender = gender, top = top, arms = drawable, texture = 0 })
                        upload.onDone = function(done)
                            if done.ok and type(done.score) == "table" then
                                scores[#scores + 1] = { drawable = drawable, texture = 0, score = done.score.score, bad = done.score.bad }
                            end
                        end
                        run.inFlight[#run.inFlight + 1] = upload
                    end
                    S.waitForSlot(run, 1)
                    local fit = not S.isStopped(run) and ArmsData.Pick(scores)
                    if fit then
                        fit.c, fit.l = collectionOf(ped, 11, top)
                        fit.ac, fit.al = collectionOf(ped, 3, fit.drawable)
                        local ok, outcome = pcall(lib.callback.await, "illenium-appearance:server:studioArms", false, plan.token, gender, top, fit)
                        outcome = ok and outcome or "failed"
                        results[outcome] = (results[outcome] or 0) + 1
                    elseif not S.isStopped(run) then
                        results.failed = results.failed + 1
                    end
                else
                    results.failed = results.failed + 1
                end
            end
        end
        S.removeStandIn(ped)
    end
end

-- Gloves step (see the file header): every arms drawable of each planned gender, then the server's grouping
S.steps.gloves = function(run, cam)
    local plan = run.plan
    if not coversSlot(plan, 3) then
        return
    end
    local results = {}
    run.results.gloves = results
    for _, gender in ipairs(S.plannedGenders(plan.scope, plan.gender)) do
        if S.isStopped(run) then break end
        local ped = S.spawnStandIn(gender)
        S.dress(ped, gender, "hidden", nil)
        Wait(150)
        S.applyCamera(cam, S.viewFor(ped, GLOVES_VIEW))
        Wait(0)
        if S.sendBaseline(run, { token = plan.token, mode = "glovebase", gender = gender }) then
            local count = GetNumberOfPedDrawableVariations(ped, 3)
            for drawable = 0, count - 1 do
                if not S.checkpoint(run) then break end
                S.report(run, {
                    step = "gloves", gender = gender, kind = "component", id = 3, drawable = drawable, done = drawable, total = count,
                    text = string.format(_L("thumbnails.glovesProgress"), gender, drawable, count - 1),
                })
                S.waitForStreaming(ped, "component", 3, drawable, 0)
                S.waitForSlot(run, run.limit)
                local upload = S.startUpload(run, { token = plan.token, mode = "glove", gender = gender, arms = drawable, texture = 0 })
                upload.onDone = function() end
                run.inFlight[#run.inFlight + 1] = upload
            end
            S.waitForSlot(run, 1)
            if not S.isStopped(run) then
                local ok, summary = pcall(lib.callback.await, "illenium-appearance:server:studioGloves", false, plan.token, gender)
                results[gender] = ok and summary or { error = "callback" }
            end
        end
        S.removeStandIn(ped)
    end
end

-- Layering step (shared/layering.lua): per top whether it hides the undershirt. GTA's shop data decides first (a top
-- forcing an undershirt); else the top is photographed without undershirt and over the two probe undershirts
-- (Config.Layering.probes) and the server compares them (classifyLayering); an open top is then tried with every
-- undershirt of the configured families (layeringClip). Scope "missing" skips tops with a result; staff results stay.
S.steps.layering = function(run, cam)
    local plan = run.plan
    if not coversSlot(plan, 11) then
        return
    end
    local settings = Config.Layering
    local results = { saved = 0, review = 0, kept = 0, failed = 0, data = 0 }
    run.results.layering = results
    for _, gender in ipairs(S.plannedGenders(plan.scope, plan.gender)) do
        if S.isStopped(run) then break end
        -- Families and probes from the captured undershirt images (server), else the config's
        local ok, prep = pcall(lib.callback.await, "illenium-appearance:server:studioLayeringPrep", false, plan.token, gender)
        prep = ok and type(prep) == "table" and prep or {}
        local options = Layering.Options(settings, gender)
        if type(prep.families) == "table" and #prep.families > 0 then
            options.families = prep.families
        end
        local probes = type(prep.probes) == "table" and #prep.probes >= 2 and prep.probes or (settings.probes and settings.probes[gender]) or {}
        local section = Layering.data and Layering.data[gender] or {}
        local ped = S.spawnStandIn(gender)
        S.dress(ped, gender, "hidden", nil)
        SetPedComponentVariation(ped, 8, options.none, 0, 0)
        Wait(150)
        S.applyCamera(cam, S.cameraFor(ped, "component", 11))
        Wait(0)
        -- The family undershirts an open top is tried with
        local familyUndershirts = {}
        for _, family in ipairs(options.families) do
            for _, drawable in ipairs(family.drawables or {}) do
                familyUndershirts[#familyUndershirts + 1] = math.tointeger(drawable)
            end
        end
        local count = GetNumberOfPedDrawableVariations(ped, 11)
        if #probes >= 2 and S.sendBaseline(run, { token = plan.token, mode = "layerbase", gender = gender }) then
            for top = 0, count - 1 do
                if not S.checkpoint(run) then break end
                local key = tostring(top)
                local existing = (section.tops or {})[key]
                local skip = (existing and existing.source == "staff") or (plan.scope == "missing" and (existing or (section.review or {})[key]))
                if not skip then
                    S.report(run, {
                        step = "layering", gender = gender, kind = "component", id = 11, drawable = top, done = top, total = count,
                        text = string.format(_L("thumbnails.layeringProgress"), gender, top, top + 1, count),
                    })
                    local collection, localIndex = collectionOf(ped, 11, top)
                    local forced = client.getForcedComponent(ped, top, 0, 8)
                    local result, fromData
                    if forced then
                        -- GTA's shop data: the top comes with its undershirt ("none": a closed top)
                        fromData = true
                        result = forced.drawable == options.none and { mode = "closed", confidence = 1 } or { mode = "open", confidence = 1, forcedUndershirt = forced }
                    else
                        S.dress(ped, gender, "hidden", nil)
                        S.waitForStreaming(ped, "component", 11, top, 0)
                        SetPedComponentVariation(ped, 8, options.none, 0, 0)
                        Wait(0)
                        local layer
                        if S.sendBaseline(run, { token = plan.token, mode = "layernone", gender = gender, top = top }) then
                            S.waitForStreaming(ped, "component", 8, math.tointeger(probes[1].drawable), math.tointeger(probes[1].texture or 0))
                            if S.sendBaseline(run, { token = plan.token, mode = "layerprobe", gender = gender, top = top, probe = 1 }) then
                                S.waitForStreaming(ped, "component", 8, math.tointeger(probes[2].drawable), math.tointeger(probes[2].texture or 0))
                                local sent, upload = S.sendBaseline(run, { token = plan.token, mode = "layerprobe", gender = gender, top = top, probe = 2 })
                                layer = sent and upload.layer or nil
                            end
                        end
                        if type(layer) == "table" then
                            result = { mode = layer.mode, confidence = layer.confidence, clipsWith = {} }
                            if layer.mode == "open" then
                                local clipAbove = tonumber(settings.clipAbove) or 0.005
                                for _, drawable in ipairs(familyUndershirts) do
                                    if S.isStopped(run) then break end
                                    S.waitForStreaming(ped, "component", 8, drawable, 0)
                                    S.waitForSlot(run, run.limit)
                                    local upload = S.startUpload(run, { token = plan.token, mode = "layerpair", gender = gender, top = top, under = drawable })
                                    upload.onDone = function(done)
                                        if done.ok and type(done.clip) == "number" and done.clip > clipAbove then
                                            result.clipsWith[#result.clipsWith + 1] = drawable
                                        end
                                    end
                                    run.inFlight[#run.inFlight + 1] = upload
                                end
                                S.waitForSlot(run, 1)
                                table.sort(result.clipsWith)
                            end
                        end
                    end
                    if result and not S.isStopped(run) then
                        result.c, result.l = collection, localIndex
                        local called, outcome = pcall(lib.callback.await, "illenium-appearance:server:studioLayering", false, plan.token, gender, top, result, fromData == true)
                        outcome = called and outcome or "failed"
                        results[outcome] = (results[outcome] or 0) + 1
                        if fromData then
                            results.data = results.data + 1
                        end
                    elseif not S.isStopped(run) then
                        results.failed = results.failed + 1
                    end
                end
            end
        end
        S.removeStandIn(ped)
    end
end

-- Panel -------------------------------------------------------------------------------------------------------------

local panelOpen = false
local lastProgress
local review -- { plan, cam, ped, gender, item } while the review's live view is open

local function sendPanel(kind, payload)
    if panelOpen then
        SendNUIMessage({ type = kind, payload = payload })
    end
end

function client.isStudioOpen()
    return panelOpen
end

local function setPanel(open, payload)
    panelOpen = open
    SetNuiFocus(open, open)
    SetNuiFocusKeepInput(false)
    SendNUIMessage({ type = open and "studio_open" or "studio_hide", payload = payload })
end

RegisterNetEvent("illenium-appearance:client:studioOpen", function(info)
    if client.isPlayerCustomizing() then
        return
    end
    -- Only a UI that has the panel (feature "studio") gets the focus; others would trap the cursor on nothing
    if not client.isUIFeatureActive("studio") then
        Interface.notify({ title = _L("thumbnails.title"), description = _L("thumbnails.noPanel"), type = "error", position = Config.NotifyOptions.position })
        return
    end
    info = type(info) == "table" and info or {}
    info.running = S.isRunning() and S.current ~= nil
    info.progress = lastProgress
    -- The review list loads its images (`image`: a path in the companion resource) from there
    info.resource = Thumbnails.COMPANION
    setPanel(true, info)
end)

local function callback(name, ...)
    local ok, result = pcall(lib.callback.await, name, false, ...)
    return ok and result or nil
end

local closeReview

RegisterNUICallback("studio_close", function(_, cb)
    closeReview()
    setPanel(false)
    cb({})
end)

-- { scope, gender, steps = { thumbnails, arms, gloves }, pieces } -> { ok } or { error }
RegisterNUICallback("studio_run", function(request, cb)
    if S.isRunning() then
        cb({ error = "thumbnails.running" })
        return
    end
    local answer = callback("illenium-appearance:server:studioRun", request)
    if type(answer) ~= "table" or not answer.plan then
        cb({ error = answer and answer.error or "callback" })
        return
    end
    cb({ ok = true })
    lastProgress = nil
    CreateThread(function()
        S.startRun(answer.plan, {
            onProgress = function(progress)
                progress.text = nil
                lastProgress = progress
                sendPanel("studio_progress", progress)
            end,
            onEnd = function(summary)
                lastProgress = nil
                sendPanel("studio_run_end", summary)
            end,
        })
    end)
end)

RegisterNUICallback("studio_pause", function(data, cb)
    if S.current then
        S.current.paused = data and data.paused == true
    end
    cb({ paused = S.current and S.current.paused or false })
end)

RegisterNUICallback("studio_stop", function(_, cb)
    if S.current then
        S.current.cancelled = true
    end
    cb({})
end)

RegisterNUICallback("studio_results", function(_, cb)
    cb(callback("illenium-appearance:server:studioResults") or {})
end)

RegisterNUICallback("studio_review_list", function(_, cb)
    cb(callback("illenium-appearance:server:studioReviewList") or {})
end)

RegisterNUICallback("studio_reprocess", function(_, cb)
    cb({ changed = callback("illenium-appearance:server:studioReprocess") or 0 })
end)

-- Results: upload the captured images to the media host (Config.Thumbnails.publish) -> { images } or { error }
RegisterNUICallback("studio_publish", function(_, cb)
    cb(callback("illenium-appearance:server:studioPublish") or { error = "callback" })
end)

-- Review: the live stand-in -----------------------------------------------------------------------------------------

function closeReview()
    if not review then
        return
    end
    local current = review
    review = nil
    if current.ped then
        S.removeStandIn(current.ped)
    end
    S.closeReview()
    TriggerServerEvent("illenium-appearance:server:thumbnailStudioEnd", current.plan.token)
end

RegisterNUICallback("studio_review_open", function(_, cb)
    if review then
        cb({ ok = true })
        return
    end
    if S.isRunning() then
        cb({ error = "thumbnails.running" })
        return
    end
    local answer = callback("illenium-appearance:server:studioRun", { scope = "all", steps = {} })
    if type(answer) ~= "table" or not answer.plan then
        cb({ error = answer and answer.error or "callback" })
        return
    end
    local cam = S.openReview(answer.plan)
    review = { plan = answer.plan, cam = cam }
    cb({ ok = true })
end)

RegisterNUICallback("studio_review_close", function(_, cb)
    closeReview()
    cb({})
end)

local function standIn(gender)
    if review.ped and review.gender == gender then
        return review.ped
    end
    if review.ped then
        S.removeStandIn(review.ped)
    end
    review.ped, review.gender = S.spawnStandIn(gender), gender
    return review.ped
end

-- Puts a review item on the stand-in: arms { gender, top, drawable, texture }, glove { gender, drawable }, layering
-- { gender, top }, piece { gender, kind, id, drawable, texture }. Answers the arms drawable range for stepping.
RegisterNUICallback("studio_review_show", function(item, cb)
    if not review or type(item) ~= "table" or (item.gender ~= "male" and item.gender ~= "female") then
        cb({ error = "review" })
        return
    end
    local ped = standIn(item.gender)
    S.dress(ped, item.gender, "hidden", nil)
    local preset
    if item.type == "arms" then
        S.waitForStreaming(ped, "component", 11, math.tointeger(item.top) or 0, 0)
        S.waitForStreaming(ped, "component", 3, math.tointeger(item.drawable) or 0, math.tointeger(item.texture) or 0)
        preset = ARMS_VIEW
    elseif item.type == "glove" then
        S.waitForStreaming(ped, "component", 3, math.tointeger(item.drawable) or 0, 0)
        preset = GLOVES_VIEW
    elseif item.type == "family" then
        -- The undershirt on the stand-in, framed like its thumbnail
        S.waitForStreaming(ped, "component", 8, math.tointeger(item.drawable) or 0, 0)
        item.kind, item.id = "component", 8
    elseif item.type == "layering" then
        -- The top over the first probe undershirt: whatever of it shows is what an open top shows
        local probe = Config.Layering.probes and Config.Layering.probes[item.gender] and Config.Layering.probes[item.gender][1]
        S.waitForStreaming(ped, "component", 11, math.tointeger(item.top) or 0, 0)
        if probe then
            S.waitForStreaming(ped, "component", 8, probe.drawable, probe.texture or 0)
        end
        item.kind, item.id = "component", 11
    elseif item.type == "piece" and (item.kind == "component" or item.kind == "prop") then
        S.waitForStreaming(ped, item.kind, math.tointeger(item.id) or 0, math.tointeger(item.drawable) or 0, math.tointeger(item.texture) or 0)
    end
    local view = preset and S.viewFor(ped, preset) or (item.kind and S.cameraFor(ped, item.kind, math.tointeger(item.id)))
    if view then
        S.applyCamera(review.cam, view)
    end
    review.item = item
    cb({ arms = GetNumberOfPedDrawableVariations(ped, 3) })
end)

-- Arms of the shown top, live: { drawable, texture } -> the texture count of that drawable
RegisterNUICallback("studio_review_arms", function(data, cb)
    local drawable, texture = math.tointeger(data and data.drawable), math.tointeger(data and data.texture or 0)
    if not review or not review.ped or not drawable or not texture then
        cb({ error = "review" })
        return
    end
    SetPedComponentVariation(review.ped, 3, drawable, texture, 0)
    cb({ textures = GetNumberOfPedTextureVariations(review.ped, 3, drawable) })
end)

-- A decision on the shown item (server/thumbnails.lua studioReviewResolve); arms fits carry the collections
RegisterNUICallback("studio_review_resolve", function(item, cb)
    if type(item) ~= "table" then
        cb({ ok = false })
        return
    end
    if item.type == "arms" and review and review.ped then
        item.c, item.l = collectionOf(review.ped, 11, math.tointeger(item.top) or 0)
        item.ac, item.al = collectionOf(review.ped, 3, math.tointeger(item.drawable) or 0)
    end
    cb({ ok = callback("illenium-appearance:server:studioReviewResolve", item) == true })
end)

AddEventHandler("onResourceStop", function(resource)
    if resource == GetCurrentResourceName() and panelOpen then
        SetNuiFocus(false, false)
    end
end)
