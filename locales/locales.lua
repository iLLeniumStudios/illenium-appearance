Locales = {}

local function lookup(locale, key)
    local value = locale
    for k in key:gmatch("[^.]+") do
        if type(value) ~= "table" then
            return nil
        end
        value = value[k]
    end
    return value
end

function _L(key)
    local lang = GetConvar("illenium-appearance:locale", "en")
    local value = lookup(Locales[lang], key)
    if value == nil and lang ~= "en" then
        value = lookup(Locales["en"], key)
    end
    if value == nil then
        print("Missing locale for: " .. key)
        return key
    end
    return value
end
