-- Entries hide their drawables (or, with textures = { ... }, only those textures of their drawables) from every player
-- except the ones matching any of the entry's gates:
--   jobs = { "police", "ambulance" }    any grade of these jobs (ESX job2 counts as a job)
--   jobs = { police = 2, ambulance = 0 } minimum grade per job (ox_core grades start at 1); both forms can be mixed
--   gangs = { "ballas" } / gangs = { ballas = 1 } same for gangs (ESX: the job)
--   aces = { "illenium.vip" }            ace permissions (IsPlayerAceAllowed)
--   citizenids = { "ABC12345" }          character ids (ESX identifier, ox_core charId as a string)
--   discordRoles = { "123456789012345678" } Discord role ids (see Config.Discord); keep ids as strings
-- Example (male masks 10-12 only for police from grade 2 or a Discord VIP role):
--   masks = { { drawables = { 10, 11, 12 }, jobs = { police = 2 }, discordRoles = { "123456789012345678" } } },
-- The same gates work on Config.Peds pedConfig entries and on per-store blacklist/whitelist entries (Config.Stores).
Config.Blacklist = {
    male = {
        hair = {},
        components = {
            masks = {},
            upperBody = {},
            lowerBody = {},
            bags = {},
            shoes = {},
            scarfAndChains = {},
            shirts = {},
            bodyArmor = {},
            decals = {},
            jackets = {}
        },
        props = {
            hats = {},
            glasses = {},
            ear = {},
            watches = {},
            bracelets = {}
        }
    },
    female = {
        hair = {},
        components = {
            masks = {},
            upperBody = {},
            lowerBody = {},
            bags = {},
            shoes = {},
            scarfAndChains = {},
            shirts = {},
            bodyArmor = {},
            decals = {},
            jackets = {}
        },
        props = {
            hats = {},
            glasses = {},
            ear = {},
            watches = {},
            bracelets = {}
        }
    }
}
