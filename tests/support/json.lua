-- luacheck: ignore
-- Minimal JSON for the test environment (stands in for CfxLua's built-in `json`): objects get sorted keys so encoded
-- output is deterministic, integers stay integers, null decodes to nil.
local json = {}

local ESCAPES = { ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

local function arrayLength(value)
    local count = 0
    for key in pairs(value) do
        if math.type(key) ~= "integer" or key < 1 then
            return nil
        end
        count = count + 1
    end
    for i = 1, count do
        if value[i] == nil then
            return nil
        end
    end
    return count
end

local encodeValue

local function encodeString(value)
    return '"' .. value:gsub('[%c"\\]', function(char)
        return ESCAPES[char] or ("\\u%04x"):format(char:byte())
    end) .. '"'
end

function encodeValue(value, out)
    local kind = type(value)
    if kind == "nil" then
        out[#out + 1] = "null"
    elseif kind == "boolean" then
        out[#out + 1] = tostring(value)
    elseif kind == "number" then
        if value ~= value or value == math.huge or value == -math.huge then
            error("json.encode: cannot encode " .. tostring(value))
        end
        out[#out + 1] = math.type(value) == "integer" and ("%d"):format(value) or ("%.14g"):format(value)
    elseif kind == "string" then
        out[#out + 1] = encodeString(value)
    elseif kind == "table" then
        local length = arrayLength(value)
        if length then
            out[#out + 1] = "["
            for i = 1, length do
                if i > 1 then
                    out[#out + 1] = ","
                end
                encodeValue(value[i], out)
            end
            out[#out + 1] = "]"
        else
            local keys = {}
            for key in pairs(value) do
                keys[#keys + 1] = key
            end
            table.sort(keys, function(a, b)
                return tostring(a) < tostring(b)
            end)
            out[#out + 1] = "{"
            for i = 1, #keys do
                if i > 1 then
                    out[#out + 1] = ","
                end
                out[#out + 1] = encodeString(tostring(keys[i]))
                out[#out + 1] = ":"
                encodeValue(value[keys[i]], out)
            end
            out[#out + 1] = "}"
        end
    else
        error("json.encode: cannot encode a " .. kind)
    end
end

function json.encode(value)
    local out = {}
    encodeValue(value, out)
    return table.concat(out)
end

local decodeValue

local function skipSpace(text, pos)
    return text:find("[^ \t\r\n]", pos) or #text + 1
end

local function decodeError(text, pos, message)
    error(("json.decode: %s at position %d in %q"):format(message, pos, text:sub(1, 80)), 0)
end

local function decodeString(text, pos)
    local parts = {}
    local i = pos + 1
    while true do
        local char = text:sub(i, i)
        if char == "" then
            decodeError(text, pos, "unterminated string")
        elseif char == '"' then
            return table.concat(parts), i + 1
        elseif char == "\\" then
            local escape = text:sub(i + 1, i + 1)
            local simple = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }
            if simple[escape] then
                parts[#parts + 1] = simple[escape]
                i = i + 2
            elseif escape == "u" then
                local code = tonumber(text:sub(i + 2, i + 5), 16)
                if not code then
                    decodeError(text, i, "invalid unicode escape")
                end
                parts[#parts + 1] = utf8.char(code)
                i = i + 6
            else
                decodeError(text, i, "invalid escape")
            end
        else
            parts[#parts + 1] = char
            i = i + 1
        end
    end
end

function decodeValue(text, pos)
    pos = skipSpace(text, pos)
    local char = text:sub(pos, pos)
    if char == "{" then
        local result = {}
        pos = skipSpace(text, pos + 1)
        if text:sub(pos, pos) == "}" then
            return result, pos + 1
        end
        while true do
            pos = skipSpace(text, pos)
            if text:sub(pos, pos) ~= '"' then
                decodeError(text, pos, "expected a key")
            end
            local key
            key, pos = decodeString(text, pos)
            pos = skipSpace(text, pos)
            if text:sub(pos, pos) ~= ":" then
                decodeError(text, pos, "expected ':'")
            end
            local value
            value, pos = decodeValue(text, pos + 1)
            result[key] = value
            pos = skipSpace(text, pos)
            local separator = text:sub(pos, pos)
            if separator == "}" then
                return result, pos + 1
            elseif separator ~= "," then
                decodeError(text, pos, "expected ',' or '}'")
            end
            pos = pos + 1
        end
    elseif char == "[" then
        local result, length = {}, 0
        pos = skipSpace(text, pos + 1)
        if text:sub(pos, pos) == "]" then
            return result, pos + 1
        end
        while true do
            local value
            value, pos = decodeValue(text, pos)
            length = length + 1
            result[length] = value
            pos = skipSpace(text, pos)
            local separator = text:sub(pos, pos)
            if separator == "]" then
                return result, pos + 1
            elseif separator ~= "," then
                decodeError(text, pos, "expected ',' or ']'")
            end
            pos = pos + 1
        end
    elseif char == '"' then
        return decodeString(text, pos)
    elseif text:sub(pos, pos + 3) == "true" then
        return true, pos + 4
    elseif text:sub(pos, pos + 4) == "false" then
        return false, pos + 5
    elseif text:sub(pos, pos + 3) == "null" then
        return nil, pos + 4
    end
    local token = text:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
    if not token or token == "" then
        decodeError(text, pos, "unexpected character")
    end
    local number = tonumber(token)
    if not number then
        decodeError(text, pos, "invalid number")
    end
    if not token:find("[.eE]") then
        number = math.tointeger(number) or number
    end
    return number, pos + #token
end

function json.decode(text)
    if type(text) ~= "string" then
        error("json.decode: expected a string, got " .. type(text), 2)
    end
    local value, pos = decodeValue(text, 1)
    pos = skipSpace(text, pos)
    if pos <= #text then
        decodeError(text, pos, "trailing characters")
    end
    return value
end

return json
