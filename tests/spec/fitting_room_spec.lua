-- luacheck: ignore
-- The fitting room's client side: the view shift of the editor camera (game/customization.lua), outfit and locker rooms
-- in the editor (client/outfitroom.lua) and what the server tells about uniforms above the player's grade
local Cfx = require("support.cfx")

after_each(function()
    assert.are.same({}, Cfx.takeErrors())
end)

local MALE = "mp_m_freemode_01"

describe("view shift", function()
    -- The editor camera with a scheduler that runs threads frame by frame; the ped stands at the origin, facing +y
    local function openEditor(whileOpening, onEnd)
        local cameras, threads, last = {}, {}, 0
        local env
        env = setmetatable({
            client = {
                NUI_API_VERSION = 2, isAppearanceLocked = function() return false end, waitForUIReady = function() end,
                getPedAppearance = function() return {} end, startCameraExtras = function() return {} end,
                getUIFeatures = function() return {} end, restoreDraft = function() end, setStaffPermission = function() end, rememberRestraints = function() end,
                faceRoom = function() end,
            },
            cache = { ped = 1 },
            Config = { CameraEaseDuration = 0 },
            json = Cfx.json,
            lib = { callback = { await = function()
                if whileOpening then
                    whileOpening(env.client)
                end
                return {}
            end } },
            vector3 = Cfx.vector3, vec3 = Cfx.vector3, vec2 = Cfx.vector3,
            exports = setmetatable({}, { __call = function() end }),
            AddEventHandler = function() end, TriggerEvent = function() end, SendNuiMessage = function() end,
            CreateThread = function(fn) threads[#threads + 1] = coroutine.create(fn) end,
            Wait = function() if coroutine.isyieldable() then coroutine.yield() end end,
            GetOffsetFromEntityInWorldCoords = function(_, x, y, z) return Cfx.vector3(x, y, z) end,
            CreateCameraWithParams = function(_, x, y, z)
                last = last + 1
                cameras[last] = { x = x, y = y, z = z }
                return last
            end,
            SetCamCoord = function(camera, x, y, z) cameras[camera].x, cameras[camera].y, cameras[camera].z = x, y, z end,
            PointCamAtCoord = function(camera, x, y, z) cameras[camera].at = { x = x, y = y, z = z } end,
            GetAspectRatio = function() return 16 / 9 end, GetFrameTime = function() return 1 / 60 end, GetGameTimer = function() return 0 end,
            IsScreenFadedIn = function() return true end, IsPlayerTeleportActive = function() return false end, IsPlayerSwitchInProgress = function() return false end,
            IsCamInterpolating = function() return false end, IsCamActive = function() return true end, DoesCamExist = function() return true end,
            GetEntityHeading = function() return 0.0 end, GetClockHours = function() return 12 end,
            BackupPlayerStats = function() end,
        }, { __index = function(_, key)
            -- Natives that only draw or set state
            return _G[key] or key:find("^Set") and function() end or key:find("^Render") and function() end or key:find("^Task") and function() end
                or key:find("^Destroy") and function() end or nil
        end })
        Cfx.loadGameFile("game/constants.lua", env)
        Cfx.loadGameFile("game/customization.lua", env)
        env.client.startPlayerCustomization(onEnd or function() end, {})
        local function run()
            for _ = 1, 200 do
                for i = #threads, 1, -1 do
                    assert(coroutine.resume(threads[i]))
                    if coroutine.status(threads[i]) == "dead" then
                        table.remove(threads, i)
                    end
                end
            end
        end
        -- Where the ped is on the screen, as a share of its width from the centre (positive: right)
        local function pedOnScreen()
            local camera = cameras[last]
            local fx, fy, fz = camera.at.x - camera.x, camera.at.y - camera.y, camera.at.z - camera.z
            local length = math.sqrt(fx * fx + fy * fy + fz * fz)
            local flat = math.sqrt(fx * fx + fy * fy)
            local px, py = -camera.x, -camera.y
            local pz = camera.at.z - camera.z
            local depth = (px * fx + py * fy + pz * fz) / length
            local right = (px * fy - py * fx) / flat
            return right / (2 * depth * math.tan(math.rad(24.5)) * 16 / 9)
        end
        return env.client, run, pedOnScreen
    end

    local function near(expected, actual)
        assert.is_true(math.abs(expected - actual) < 0.002, ("expected %.3f, got %.3f"):format(expected, actual))
    end

    it("never opens for a character that logged out while the editor waited to open", function()
        local outcome
        local client = openEditor(function(client) client.cancelOpening() end, function(appearance, how) outcome = { appearance == nil, how } end)
        assert.is_false(client.isPlayerCustomizing())
        assert.are.same({ true, "closed" }, outcome)
    end)

    it("puts the ped where the page asks, for every preset, side view and orbit", function()
        local client, run, pedOnScreen = openEditor()
        near(0, pedOnScreen())
        client.setViewShift(-0.15)
        run()
        near(-0.15, pedOnScreen())
        for _, preset in ipairs({ "head", "body", "bottom", "default" }) do
            client.setCamera(preset)
            run()
            near(-0.15, pedOnScreen())
        end
        client.rotateCamera("left")
        run()
        near(-0.15, pedOnScreen())
        client.orbitCamera(120, 0, 2, 0)
        run()
        near(-0.15, pedOnScreen())
        client.setViewShift(0.2)
        run()
        near(0.2, pedOnScreen())
    end)
end)

describe("locker room", function()
    local COMPONENTS, PROPS = { { component_id = 11, drawable = 55, texture = 0 } }, {}

    -- Opens the room with the outfits GetPlayerJobOutfits lists; returns the NUI callbacks and the events it triggers
    local function open(outfits, config, twice)
        local nui, events, session = {}, {}, nil
        local client = {
            job = { name = "police", label = "Police", grade = { level = 1 } },
            gang = { name = "none" },
            EditorOutcome = { closed = "closed" },
            isUIFeatureActive = function() return true end,
            isPlayerCustomizing = function() return session ~= nil end,
            isAppearanceLocked = function() return false end,
            getPedModel = function() return MALE end,
            getConfig = function() return session and session.config end,
            startPlayerCustomization = function(cb, conf) session = { cb = cb, config = conf } end,
            exitPlayerCustomization = function(_, outcome)
                local cb = session.cb
                session = nil
                if cb then
                    cb(nil, outcome)
                end
            end,
        }
        local env = setmetatable({
            client = client,
            cache = { ped = 1 },
            Config = config or { BossManagedOutfits = true },
            Framework = {
                CheckPlayerMeta = function() return false end,
                GetGender = function() return "Male" end,
                GetJobGrade = function() return 1 end,
                GetRankInputValues = function() return { { label = "Recruit", value = "0" }, { label = "Officer", value = "1" }, { label = "Chief", value = "4" } } end,
            },
            IsPedFalling = function() return false end,
            GetDefaultConfig = function() return {} end,
            RegisterNetEvent = function() end,
            RegisterNUICallback = function(name, fn) nui[name] = fn end,
            TriggerEvent = function(name, data) events[#events + 1] = { name, data } end,
            lib = { callback = { await = function(name)
                if name == "illenium-appearance:server:getAppearance" then
                    return { model = MALE, components = {}, props = {} }
                end
                return { { name = "Dress uniform", grade = 4 } }
            end } },
        }, { __index = _G })
        Cfx.loadGameFile("client/editor.lua", env)
        Cfx.loadGameFile("client/outfitroom.lua", env)
        if twice then
            -- A second key press while the first room still opens: the editor refuses it
            local start = client.startPlayerCustomization
            local first
            client.startPlayerCustomization = function(cb, conf) first = first or { cb, conf } end
            client.openOutfitRoom("locker", outfits)
            client.openOutfitRoom("locker", outfits)
            start(first[1], first[2])
        else
            assert.is_true(client.openOutfitRoom("locker", outfits))
        end
        local function call(name, data)
            local answer
            nui[name](data, function(value) answer = value end)
            return answer
        end
        return call, events
    end

    local PATROL = { type = "Job", id = 7, groupName = "police", groupType = "job", grade = 1, name = "Patrol", model = MALE, components = COMPONENTS, props = PROPS, disableSave = true }

    it("lists own clothes, then the uniforms by grade; those above the player's grade cannot be put on", function()
        local call, events = open({ PATROL })
        local list = call("appearance_get_outfits").outfits
        assert.are.same({ "own", "job", "job" }, { list[1].source, list[2].source, list[3].source })
        assert.are.same({ "Patrol", "Police", "Officer" }, { list[2].name, list[2].group, list[2].gradeLabel })
        assert.are.same({ "Dress uniform", "Chief", true }, { list[3].name, list[3].gradeLabel, list[3].locked })
        assert.is_false(call("appearance_apply_outfit", { id = list[3].id }))
        assert.is_false(call("appearance_wear_outfit", { id = list[3].id }))
        assert.are.same({}, events)
    end)

    it("stays a locker room when it was opened twice at once", function()
        local call = open({ PATROL }, nil, true)
        assert.are.equal("own", call("appearance_get_outfits").outfits[1].source)
    end)

    it("wears through the events of the outfit menu, once the editor closed", function()
        local call, events = open({ PATROL })
        call("appearance_get_outfits")
        assert.is_true(call("appearance_wear_outfit", { id = "work:1" }))
        assert.are.same({ { "illenium-appearance:client:changeOutfit", PATROL } }, events)
        -- The visit is over: its ids no longer count
        assert.is_false(call("appearance_wear_outfit", { id = "own" }))
    end)

    it("restores the saved clothes, and loads Config.Outfits uniforms the way they are written", function()
        local call, events = open({ PATROL })
        call("appearance_get_outfits")
        assert.is_true(call("appearance_wear_outfit", { id = "own" }))
        assert.are.same({ { "illenium-appearance:client:reloadSkin", true } }, events)

        local uniform = { name = "Short Sleeve", jobName = "police", groupType = "job", grades = { 0, 1 }, outfitData = { torso2 = { item = 55, texture = 0 } } }
        call, events = open({ uniform }, { Outfits = { police = { Male = { uniform, { name = "Chief", grades = { 4 } } } } } })
        local list = call("appearance_get_outfits").outfits
        assert.are.same({ "Short Sleeve", 0 }, { list[2].name, list[2].grade })
        assert.are.same({ "Chief", true }, { list[3].name, list[3].locked })
        assert.is_true(call("appearance_wear_outfit", { id = "work:1" }))
        assert.are.equal("illenium-appearance:client:loadJobOutfit", events[1][1])
    end)
end)

describe("controller", function()
    it("presses once after the editor closed and opened again within the idle wait", function()
        local handlers, threads, pressed, open, keyboard = {}, {}, 0, true, true
        local env = setmetatable({
            client = { isPlayerCustomizing = function() return open end, orbitCamera = function() end },
            Config = { EditorController = true },
            json = Cfx.json,
            AddEventHandler = function(name, fn) handlers[name] = fn end,
            CreateThread = function(fn) threads[#threads + 1] = coroutine.create(fn) end,
            Wait = function() coroutine.yield() end,
            IsUsingKeyboard = function() return keyboard end,
            DisableAllControlActions = function() end,
            GetGameTimer = function() return 0 end,
            IsDisabledControlJustPressed = function(_, control) return control == 199 end,
            SendNuiMessage = function() pressed = pressed + 1 end,
        }, { __index = _G })
        Cfx.loadGameFile("game/controller.lua", env)
        local function frame()
            for _, thread in ipairs(threads) do
                if coroutine.status(thread) ~= "dead" then
                    assert(coroutine.resume(thread))
                end
            end
        end
        handlers["illenium-appearance:client:customizationStarted"]()
        frame()
        handlers["illenium-appearance:client:customizationStarted"]()
        keyboard = false
        frame()
        assert.are.equal(1, pressed)
    end)
end)

describe("an editor nobody can use any more", function()
    -- client/exports.lua with an editor open; frame() is one look of the watch
    local function open(editor)
        local handlers, thread, calls = {}, nil, {}
        local state = { dead = false, meta = false, customizing = false }
        local env
        env = setmetatable({
            client = {
                isPlayerCustomizing = function() return state.customizing end,
                exitPlayerCustomization = function()
                    state.customizing = false
                    calls[#calls + 1] = "exit"
                    handlers["illenium-appearance:client:customizationEnded"](false, "closed")
                end,
                setPedTattoos = function() end, cancelOpening = function() end,
            },
            cache = { ped = 1 },
            Config = { ChargePerTattoo = true },
            Framework = {
                QBLike = function() return true end,
                CheckPlayerMeta = function() return state.meta end,
            },
            exports = setmetatable({}, { __call = function() end }),
            GetResourceState = function() return "missing" end,
            IsEntityDead = function() return state.dead end,
            BackupPlayerStats = function() calls[#calls + 1] = "health" end,
            TriggerServerEvent = function(name) calls[#calls + 1] = name end,
            AddEventHandler = function(name, fn) handlers[name] = fn end,
            RegisterNetEvent = function(name, fn) handlers[name] = fn end,
            CreateThread = function(fn) thread = coroutine.create(fn) end,
            Wait = function() coroutine.yield() end,
        }, { __index = _G })
        Cfx.loadGameFile("client/exports.lua", env)
        state.start = function()
            env.client.rememberRestraints()
            state.customizing = true
            handlers["illenium-appearance:client:customizationStarted"](editor)
        end
        return state, calls, handlers, function()
            if thread and coroutine.status(thread) ~= "dead" then
                assert(coroutine.resume(thread))
            end
        end
    end

    it("closes on death and on cuffs, keeps the present health and refunds the visit's tattoos", function()
        for _, cause in ipairs({ "dead", "meta" }) do
            local state, calls, _, frame = open({ enableExit = true })
            state.start()
            frame()
            frame()
            assert.is_true(state.customizing)
            state[cause] = true
            frame()
            assert.are.same({ "health", "exit", "illenium-appearance:server:cancelTattoos" }, calls)
        end
    end)

    it("stays open in character creation and for a player it was opened for in that state", function()
        local state, _, _, frame = open({ enableExit = false })
        state.start()
        state.dead = true
        frame()
        frame()
        assert.is_true(state.customizing)

        state, _, _, frame = open({ enableExit = true })
        state.meta = true
        state.start()
        frame()
        frame()
        assert.is_true(state.customizing)
    end)

    it("closes when the character logs out, also in character creation", function()
        local state, _, handlers = open({ enableExit = false })
        state.start()
        handlers["QBCore:Client:OnPlayerUnload"]()
        assert.is_false(state.customizing)
    end)
end)

describe("uniforms above the grade", function()
    it("are named by the server without their clothes, and only of the player's own group", function()
        local H = Cfx.new({ config = function(Config) Config.BossManagedOutfits = true end })
        H.addPlayer(1, { citizenid = "CID1", job = { name = "police", grade = 1 } })
        local rows = H.dbTable("management_outfits")
        for i, row in ipairs({ { "police", "Patrol", 1 }, { "police", "Dress uniform", 4 }, { "ambulance", "Doctor", 3 } }) do
            rows[#rows + 1] = { id = i, type = "Job", job_name = row[1], name = row[2], minrank = row[3], gender = "male", model = MALE, components = "[]", props = "[]" }
        end
        assert.are.same({ { name = "Dress uniform", grade = 4 } }, H.callback("illenium-appearance:server:getLockedOutfits", 1, "Job", "Male"))
        local mine = H.callback("illenium-appearance:server:getManagementOutfits", 1, "Job", "Male")
        assert.are.same({ 1, "Patrol", 1 }, { #mine, mine[1].name, mine[1].grade })
    end)
end)
