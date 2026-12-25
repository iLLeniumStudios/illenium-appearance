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
    local function openEditor()
        local cameras, threads, last = {}, {}, 0
        local env
        env = setmetatable({
            client = {
                NUI_API_VERSION = 2, isAppearanceLocked = function() return false end, waitForUIReady = function() end,
                getPedAppearance = function() return {} end, startCameraExtras = function() return {} end,
                getUIFeatures = function() return {} end, restoreDraft = function() end,
            },
            cache = { ped = 1 },
            Config = { CameraEaseDuration = 0 },
            json = Cfx.json,
            lib = { callback = { await = function() return {} end } },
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
        env.client.startPlayerCustomization(function() end, {})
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
    local function open(outfits, config)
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
                cb(nil, outcome)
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
        assert.is_true(client.openOutfitRoom("locker", outfits))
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
