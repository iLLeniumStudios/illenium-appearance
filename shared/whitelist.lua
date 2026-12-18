-- Same shape as Config.Blacklist. A slot with at least one entry that applies to the player is restricted to the listed drawables
-- (and, for entries with textures, to those textures of their drawables); slots without applicable entries stay unrestricted.
-- Entries without jobs/gangs/aces/citizenids/discordRoles apply to everyone; gated entries apply only to matching players
-- (gates as documented in shared/blacklist.lua).
-- Example (male upper body: everyone gets 0 and 1, the "prisoner" job only gets 5 with textures 0-2 on top,
-- police from grade 3 and a Discord role also get 7):
--   upperBody = {
--       { drawables = { 0, 1 } },
--       { drawables = { 5 }, textures = { 0, 1, 2 }, jobs = { "prisoner" } },
--       { drawables = { 7 }, jobs = { police = 3 }, discordRoles = { "123456789012345678" } }
--   },
Config.Whitelist = {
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
