-- luacheck: ignore
-- game/constants.lua HAIR_DECORATIONS (the fade drawn under each hairstyle) against facts from the game's barber data
-- (build 3889 dump, tools/gamedata): re-released hairstyles share their original's fade, base hairs use the numbered
-- NG_*_Hair fades, and no gender wears the other gender's fade.
local Cfx = require("support.cfx")

local env, names = Cfx.loadGameFile("game/constants.lua", { vec2 = Cfx.vector3, vec3 = Cfx.vector3 })
local FADES = env.constants.HAIR_DECORATIONS

-- Re-released hairstyles (same barber label, later drawable) as { original, copy }; the female copies are reordered
local TWINS = {
    male = {
        { 16, 52 }, { 17, 53 }, { 18, 54 }, { 19, 55 }, { 20, 56 }, { 21, 57 }, { 22, 58 }, { 24, 59 }, { 25, 60 },
        { 26, 61 }, { 27, 62 }, { 28, 63 }, { 29, 64 }, { 30, 65 }, { 31, 66 }, { 32, 67 }, { 33, 68 }, { 34, 69 },
        { 35, 70 }, { 36, 71 },
    },
    female = {
        { 17, 54 }, { 16, 55 }, { 19, 56 }, { 20, 57 }, { 18, 58 }, { 21, 59 }, { 22, 60 }, { 23, 61 }, { 25, 62 },
        { 26, 63 }, { 27, 64 }, { 28, 65 }, { 29, 66 }, { 30, 67 }, { 31, 68 }, { 32, 69 }, { 33, 70 }, { 34, 71 },
        { 35, 72 }, { 36, 73 }, { 38, 74 }, { 37, 75 },
    },
}

-- Base hairs 1-15 and their named copies (male 37-51, female 39-53) use NG_M_Hair_001-015 / NG_F_Hair_001-015
local BASE_COPY_OFFSET = { male = 36, female = 38 }
local LETTER = { male = "M", female = "F" }

local function describe_fade(entry)
    return entry and ("%s/%s"):format(names[entry[1]] or entry[1], names[entry[2]] or entry[2]) or "none"
end

describe("hair fades", function()
    for _, gender in ipairs({ "male", "female" }) do
        it(gender .. " re-released hairstyles use their original's fade", function()
            for _, pair in ipairs(TWINS[gender]) do
                local original, copy = FADES[gender][pair[1]], FADES[gender][pair[2]]
                assert(original and copy and original[1] == copy[1] and original[2] == copy[2],
                    ("%s %d: %s, its copy %d: %s"):format(gender, pair[1], describe_fade(original), pair[2],
                        describe_fade(copy)))
            end
        end)

        it(gender .. " base hairs and their copies use the numbered NG fades", function()
            for style = 1, 15 do
                local expected = ("NG_%s_Hair_%03d"):format(LETTER[gender], style)
                for _, drawable in ipairs({ style, style + BASE_COPY_OFFSET[gender] }) do
                    local entry = FADES[gender][drawable]
                    assert(entry and names[entry[1]] == "multiplayer_overlays" and names[entry[2]] == expected,
                        ("%s %d: %s, expected multiplayer_overlays/%s"):format(gender, drawable, describe_fade(entry),
                            expected))
                end
            end
        end)

        it(gender .. " hairstyles never use the other gender's fade", function()
            local other = gender == "male" and "F" or "M"
            for drawable, entry in pairs(FADES[gender]) do
                local overlay = names[entry[2]]
                assert(overlay, ("%s %d: overlay is not a `name` hash"):format(gender, drawable))
                assert(not (overlay:find("_" .. other .. "_", 1, true) or overlay:sub(-2) == "_" .. other),
                    ("%s %d uses %s"):format(gender, drawable, overlay))
            end
        end)
    end
end)
