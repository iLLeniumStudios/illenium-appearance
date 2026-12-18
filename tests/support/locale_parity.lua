-- luacheck: ignore
-- Locale key parity against locales/en.lua: missing / extra key paths, type mismatches and format-specifier
-- mismatches (%s, %d, %%, %.2f ... compared as a multiset per string). From the repository root:
--   lua tests/support/locale_parity.lua                       (every locale)
--   lua tests/support/locale_parity.lua locales/ja.lua [...]  (given files)
-- Exit code 1 when any problem is found. Also usable as a module: require("support.locale_parity").check(path)

local M = {}

-- loadfile (not io.open) so the same code runs under fengari, which has no io library
local function loadLocale(path)
    local env = { Locales = {} }
    local chunk, loadErr = loadfile(path, "t", env)
    if not chunk then
        return nil, loadErr
    end
    local ok, runErr = pcall(chunk)
    if not ok then
        return nil, runErr
    end
    local name, data = next(env.Locales)
    if not name or next(env.Locales, name) then
        return nil, "expected exactly one Locales[...] entry"
    end
    return data, name
end

local function flatten(tbl, prefix, out)
    for key, value in pairs(tbl) do
        local path = prefix and (prefix .. "." .. tostring(key)) or tostring(key)
        if type(value) == "table" then
            out[path] = "table"
            flatten(value, path, out)
        else
            out[path] = value
        end
    end
    return out
end

local function specifiers(str)
    local list = {}
    for spec in str:gmatch("%%[-+ #0]*%d*%.?%d*[%a%%]") do
        list[#list + 1] = spec
    end
    table.sort(list)
    return table.concat(list, " ")
end

local function sortedKeys(tbl)
    local keys = {}
    for key in pairs(tbl) do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    return keys
end

local reference

-- Returns a list of problem strings for one locale file (empty when it matches en.lua)
function M.check(path, enPath)
    enPath = enPath or "locales/en.lua"
    if not reference then
        local en, err = loadLocale(enPath)
        if not en then
            error("cannot load " .. enPath .. ": " .. tostring(err))
        end
        reference = flatten(en, nil, {})
    end
    local data, err = loadLocale(path)
    if not data then
        return { "load error: " .. tostring(err) }
    end
    local flat = flatten(data, nil, {})
    local problems = {}
    for _, key in ipairs(sortedKeys(reference)) do
        local want, got = reference[key], flat[key]
        if got == nil then
            problems[#problems + 1] = "missing " .. key
        elseif (want == "table") ~= (got == "table") or type(want) ~= type(got) then
            problems[#problems + 1] = "type mismatch " .. key
        elseif type(want) == "string" and specifiers(want) ~= specifiers(got) then
            problems[#problems + 1] = ("format mismatch %s: en [%s] vs [%s]"):format(key, specifiers(want), specifiers(got))
        end
    end
    for _, key in ipairs(sortedKeys(flat)) do
        if reference[key] == nil then
            problems[#problems + 1] = "extra " .. key
        end
    end
    return problems
end

function M.allLocales()
    -- Plain Lua cannot list a directory portably: probe the known locale codes
    local list = {}
    for _, code in ipairs({ "ar", "bg", "cs", "de", "es-ES", "fr", "he", "hu", "id", "it", "ja", "nl", "pl", "pt-BR", "pt",
        "ro-RO", "tr", "zh-CN", "zh-TW" }) do
        local path = "locales/" .. code .. ".lua"
        if loadfile(path, "t", {}) then
            list[#list + 1] = path
        end
    end
    return list
end

-- require() passes the module name as the first vararg; a script run passes the command-line files
if (...) ~= "support.locale_parity" then
    local files = { ... }
    if #files == 0 then
        files = M.allLocales()
    end
    local total = 0
    for _, path in ipairs(files) do
        local problems = M.check(path)
        total = total + #problems
        print(("%s: %d problem(s)"):format(path, #problems))
        for _, problem in ipairs(problems) do
            print("  " .. problem)
        end
    end
    os.exit(total == 0 and 0 or 1)
end

return M
