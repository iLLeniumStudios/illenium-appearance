-- Overlay name patterns of the numbered GTA Online DLCs (mp2023_01 onwards: MP_2023_01_Hair_000_M, MP_2023_02_Tat_000_F, ...).
-- Used by the client to probe overlays that have no tattoo shop entry and by the server to resolve hashes.
-- luacheck: globals DumpPatterns
DumpPatterns = {}

local FIRST_YEAR, LAST_YEAR, PACKS_PER_YEAR, MAX_NUMBER = 2023, 2027, 3, 149
local GENDERS = { "M", "F" }

---DLC tokens ("2026_01"): a fixed year range plus every token found in the given names (ped collections, overlay names)
---@param names string[]?
---@return string[]
function DumpPatterns.tokens(names)
    local set = {}
    for year = FIRST_YEAR, LAST_YEAR do
        for pack = 1, PACKS_PER_YEAR do
            set[("%d_%02d"):format(year, pack)] = true
        end
    end
    for _, name in ipairs(names or {}) do
        for token in name:gmatch("%d%d%d%d_%d%d") do
            set[token] = true
        end
    end
    local tokens = {}
    for token in pairs(set) do
        tokens[#tokens + 1] = token
    end
    table.sort(tokens)
    return tokens
end

---@param token string
---@return string
function DumpPatterns.collection(token)
    return ("mp%s_overlays"):format(token)
end

---Calls fn(overlayName, gender) for every generated overlay name of a DLC token
---@param token string
---@param fn fun(name: string, gender: string)
function DumpPatterns.forEachOverlay(token, fn)
    local prefix = "MP_" .. token .. "_"
    for number = 0, MAX_NUMBER do
        local num = ("%03d"):format(number)
        for _, g in ipairs(GENDERS) do
            fn(prefix .. "Tat_" .. num .. "_" .. g, g)
            fn(prefix .. "Tattoo_" .. num .. "_" .. g, g)
            fn(prefix .. "Hair_" .. num .. "_" .. g, g)
            fn(prefix .. "Tee_" .. num .. "_" .. g, g)
            fn(prefix .. "Award_" .. num .. "_" .. g, g)
            fn(prefix .. "Tat_" .. g .. "_" .. num, g)
            fn(prefix .. "Hair_" .. g .. "_" .. num, g)
            fn(prefix .. "Hair_" .. g .. "_" .. num .. "_" .. g, g)
        end
    end
end
