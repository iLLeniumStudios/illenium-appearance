-- luacheck: ignore
-- server/permissions.lua + server/discord.lua: IsEntryAllowedForPlayer (job / gang grades through each framework
-- layer, aces, citizen ids, Discord roles from every provider) and the permissions sent to the client
local Cfx = require("support.cfx")

local OX_GROUPS = {
    police = { label = "Police", type = "job", grades = { "Cadet", "Officer", "Sergeant" } },
    ballas = { label = "Ballas", type = "gang", grades = { "Member", "Shotcaller" } },
}

-- Player 1: police grade 2 and ballas grade 1 in each framework's own shape
local function new(framework, config, extra)
    local H = Cfx.new({ framework = framework, config = config, resources = extra and extra.resources })
    if framework == "ox" then
        for name, group in pairs(OX_GROUPS) do
            H.oxGroups[name] = group
        end
    end
    local spec = { citizenid = "CID1", job = { name = "police", grade = 2 }, gang = { name = "ballas", grade = 1 }, groups = { police = 2, ballas = 1 } }
    for key, value in pairs(extra and extra.player or {}) do
        spec[key] = value
    end
    H.addPlayer(1, spec)
    return H
end

local function allowed(H, entry)
    return H.run(H.env.IsEntryAllowedForPlayer, 1, entry)
end

-- Headers Discord sends with its answers
local RATE_LIMIT_HEADERS = { ["X-RateLimit-Remaining"] = "4", ["X-RateLimit-Reset-After"] = "1.0" }

local function withBotToken(token)
    return new("qbx", function(Config)
        Config.Discord.guildId = "G1"
        Config.Discord.botToken = token
    end, { player = { discord = "42" } })
end

after_each(function()
    assert.are.same({}, Cfx.takeErrors())
end)

describe("IsEntryAllowedForPlayer", function()
    for _, framework in ipairs({ "qbx", "qb", "esx", "ox" }) do
        describe("on " .. framework, function()
            local H
            before_each(function()
                H = new(framework)
            end)

            it("allows entries without gates", function()
                assert.is_true(allowed(H, { drawables = { 1 } }))
            end)

            it("matches jobs by name (any grade) and by minimum grade", function()
                assert.is_true(allowed(H, { jobs = { "police" } }))
                assert.is_false(allowed(H, { jobs = { "ambulance" } }))
                assert.is_true(allowed(H, { jobs = { police = 2 } }))
                assert.is_false(allowed(H, { jobs = { police = 3 } }))
                assert.is_true(allowed(H, { jobs = { "police", ambulance = 1 } }))
                assert.is_false(allowed(H, { jobs = { "mechanic", police = 3 } }))
            end)

            if framework ~= "esx" then
                it("matches gangs by grade", function()
                    assert.is_true(allowed(H, { gangs = { ballas = 1 } }))
                    assert.is_false(allowed(H, { gangs = { ballas = 2 } }))
                    assert.is_false(allowed(H, { gangs = { "vagos" } }))
                end)
            end

            it("matches aces and citizen ids", function()
                H.players[1].aces["illenium.vip"] = true
                assert.is_true(allowed(H, { aces = { "illenium.vip" } }))
                assert.is_false(allowed(H, { aces = { "illenium.staff" } }))
                local citizenID = H.run(H.env.Framework.GetPlayerID, 1)
                assert.is_true(allowed(H, { citizenids = { citizenID } }))
                assert.is_false(allowed(H, { citizenids = { "OTHER" } }))
            end)
        end)
    end

    it("counts the ESX job2 extension as a job", function()
        local H = new("esx", nil, { player = { job = { name = "unemployed", grade = 0 }, job2 = { name = "mafia", grade = 3 } } })
        assert.is_true(allowed(H, { jobs = { mafia = 2 } }))
        assert.is_false(allowed(H, { jobs = { mafia = 4 } }))
        -- ESX has no gangs: the job doubles as the gang
        assert.is_true(allowed(H, { gangs = { "unemployed" } }))
    end)

    it("refuses gated entries for a player without a character", function()
        local H = new("qbx", nil, { player = { loaded = false } })
        assert.is_false(allowed(H, { jobs = { "police" } }))
        assert.is_false(allowed(H, { citizenids = { "CID1" } }))
    end)

    describe("Discord roles", function()
        local function withBadger(roles)
            local H = new("qbx", nil, { resources = { "Badger_Discord_API" }, player = { discord = "42" } })
            H.badgerCalls = 0
            H.resourceExports.Badger_Discord_API = {
                GetDiscordRoles = function(_, src)
                    H.badgerCalls = H.badgerCalls + 1
                    return roles
                end
            }
            return H
        end

        it("match role ids as strings or numbers (Badger_Discord_API) and are cached", function()
            local H = withBadger({ "111", "222" })
            assert.is_true(allowed(H, { discordRoles = { "222" } }))
            assert.is_true(allowed(H, { discordRoles = { 111 } }))
            assert.is_false(allowed(H, { discordRoles = { "333" } }))
            assert.are.equal(1, H.badgerCalls)
        end)

        it("are refreshed after Config.Discord.refreshMinutes", function()
            local H = withBadger({ "111" })
            allowed(H, { discordRoles = { "111" } })
            H.advance(10 * 60000)
            allowed(H, { discordRoles = { "111" } })
            assert.are.equal(2, H.badgerCalls)
        end)

        it("come from zdiscord when Badger_Discord_API is not running", function()
            local H = new("qbx", nil, { resources = { "zdiscord" }, player = { discord = "42" } })
            H.resourceExports.zdiscord = { getRoles = function() return { "555" } end }
            assert.is_true(allowed(H, { discordRoles = { "555" } }))
        end)

        it("come from the Discord API with the bot token", function()
            local H = withBotToken("TOKEN")
            local requests = {}
            H.http = function(url, method, _, headers)
                requests[#requests + 1] = { url = url, method = method, auth = headers.Authorization }
                return 200, Cfx.json.encode({ roles = { "777" } }), RATE_LIMIT_HEADERS
            end
            assert.is_true(allowed(H, { discordRoles = { "777" } }))
            assert.are.same({ { url = "https://discord.com/api/v10/guilds/G1/members/42", method = "GET", auth = "Bot TOKEN" } }, requests)
        end)

        -- A network failure (status 0) or an error page has no rate-limit headers: that lookup fails, the queue lives on
        it("keep working after an answer without rate-limit headers", function()
            local H = withBotToken("TOKEN")
            local answers = { { 0, "", {} }, { 200, Cfx.json.encode({ roles = { "777" } }), {} } }
            H.http = function()
                return table.unpack(table.remove(answers, 1))
            end
            assert.is_false(allowed(H, { discordRoles = { "777" } }))
            assert.are.same({}, Cfx.takeErrors())
            H.advance(60000)
            assert.is_true(allowed(H, { discordRoles = { "777" } }))
        end)

        it("stop calling the Discord API after it refuses the token", function()
            local H = withBotToken("BAD")
            local calls = 0
            H.http = function()
                calls = calls + 1
                return 401, "", RATE_LIMIT_HEADERS
            end
            assert.is_false(allowed(H, { discordRoles = { "777" } }))
            H.advance(10 * 60000)
            assert.is_false(allowed(H, { discordRoles = { "777" } }))
            assert.are.equal(1, calls)
        end)

        it("are empty without a linked Discord account or with provider none", function()
            local H = withBadger({ "111" })
            H.players[1].discord = nil
            assert.is_false(allowed(H, { discordRoles = { "111" } }))
            assert.are.equal(0, H.badgerCalls)

            local none = new("qbx", function(Config)
                Config.Discord.provider = "none"
            end, { resources = { "Badger_Discord_API" }, player = { discord = "42" } })
            none.resourceExports.Badger_Discord_API = { GetDiscordRoles = function() error("must not be called") end }
            assert.is_false(allowed(none, { discordRoles = { "111" } }))
        end)
    end)

    it("gates Config.Peds peds in saves with the same rules", function()
        local H = new("qbx", function(Config)
            Config.Peds = { pedConfig = { { peds = { "u_m_y_vip" }, discordRoles = { "111" } } } }
        end, { resources = { "Badger_Discord_API" }, player = { discord = "42" } })
        local roles = {}
        H.resourceExports.Badger_Discord_API = { GetDiscordRoles = function() return roles end }
        local save = function()
            return H.run(H.env.Validation.ResolveFreeSave, 1, "CID1", Cfx.appearance({ model = "u_m_y_vip" }), {})
        end
        assert.are.same({ nil, "model_not_allowed" }, { save() })
        roles[1] = "111"
        H.advance(10 * 60000)
        assert.are.equal("u_m_y_vip", save().model)
    end)
end)

describe("GetPlayerPermissions", function()
    it("sends only the aces and Discord roles the configs reference, and the player's own character", function()
        local H = new("qbx", function(Config)
            Config.Aces = { "extra.ace" }
            Config.Peds = { pedConfig = { { peds = { "u_m_y_vip" }, aces = { "illenium.vip" }, discordRoles = { "111" } } } }
        end, { resources = { "Badger_Discord_API" }, player = { discord = "42" } })
        H.resourceExports.Badger_Discord_API = { GetDiscordRoles = function() return { "111", "999" } end }
        H.players[1].aces = { ["illenium.vip"] = true, ["other.ace"] = true }
        assert.are.same({ aces = { "illenium.vip" }, discordRoles = { "111" }, characterId = "CID1", staff = false }, H.callback("illenium-appearance:server:GetPlayerPermissions", 1))
    end)
end)
