-- luacheck: ignore
-- The subset of busted / luassert the specs use, for running them where busted is not installed (fengari under bun,
-- or a plain Lua 5.3+ interpreter): describe / it / pending, setup / teardown, before_each / after_each and assert with
-- luassert's chained names (assert.are.same, assert.is_true, assert.is_not_nil, assert.has_error, ...).
-- CI runs the same specs with real busted (.busted, .github/workflows/lua-tests.yml).
local M = {}

local function newBlock(name, parent)
    return { name = name, parent = parent, children = {}, setup = {}, teardown = {}, before = {}, after = {} }
end

local root = newBlock(nil, nil)
local current = root

function describe(name, fn)
    local block = newBlock(name, current)
    current.children[#current.children + 1] = block
    local previous = current
    current = block
    local ok, err = pcall(fn)
    current = previous
    if not ok then
        block.loadError = err
    end
end
context = describe

function it(name, fn)
    current.children[#current.children + 1] = { test = true, name = name, fn = fn, parent = current }
end

function pending(name)
    current.children[#current.children + 1] = { test = true, name = name, pending = true, parent = current }
end

local function hook(kind)
    return function(fn)
        local list = current[kind]
        list[#list + 1] = fn
    end
end
setup = hook("setup")
lazy_setup = setup
strict_setup = setup
teardown = hook("teardown")
lazy_teardown = teardown
strict_teardown = teardown
before_each = hook("before")
after_each = hook("after")

-- Assertions

local function dump(value, depth, seen)
    depth = depth or 0
    if type(value) == "string" then
        return ("%q"):format(value)
    elseif type(value) ~= "table" then
        return tostring(value)
    end
    seen = seen or {}
    if seen[value] then
        return "<cycle>"
    end
    if depth > 6 then
        return "{...}"
    end
    seen[value] = true
    local keys = {}
    for key in pairs(value) do
        keys[#keys + 1] = key
    end
    table.sort(keys, function(a, b)
        if type(a) == type(b) and (type(a) == "number" or type(a) == "string") then
            return a < b
        end
        return type(a) < type(b)
    end)
    local parts = {}
    for i = 1, #keys do
        local key = keys[i]
        local label = type(key) == "string" and key:match("^[%a_][%w_]*$") and key or ("[" .. dump(key) .. "]")
        parts[#parts + 1] = label .. " = " .. dump(value[key], depth + 1, seen)
    end
    seen[value] = nil
    return "{ " .. table.concat(parts, ", ") .. " }"
end
M.dump = dump

local function deepEqual(a, b)
    if a == b then
        return true
    end
    if type(a) ~= "table" or type(b) ~= "table" then
        return false
    end
    for key, value in pairs(a) do
        if not deepEqual(value, b[key]) then
            return false
        end
    end
    for key in pairs(b) do
        if a[key] == nil then
            return false
        end
    end
    return true
end

-- name = function(...) -> passed, message
local ASSERTIONS = {
    same = function(expected, actual)
        return deepEqual(expected, actual), ("Expected objects to be the same.\nExpected: %s\nActual: %s"):format(dump(expected), dump(actual))
    end,
    equal = function(expected, actual)
        return expected == actual, ("Expected objects to be equal.\nExpected: %s\nActual: %s"):format(dump(expected), dump(actual))
    end,
    ["true"] = function(value)
        return value == true, ("Expected true, got %s"):format(dump(value))
    end,
    ["false"] = function(value)
        return value == false, ("Expected false, got %s"):format(dump(value))
    end,
    ["nil"] = function(value)
        return value == nil, ("Expected nil, got %s"):format(dump(value))
    end,
    truthy = function(value)
        return value ~= nil and value ~= false, ("Expected a truthy value, got %s"):format(dump(value))
    end,
    falsy = function(value)
        return value == nil or value == false, ("Expected a falsy value, got %s"):format(dump(value))
    end,
    error = function(fn, expected)
        local ok, err = pcall(fn)
        if ok then
            return false, "Expected an error"
        end
        if expected ~= nil and err ~= expected then
            return false, ("Expected error %s, got %s"):format(dump(expected), dump(err))
        end
        return true, ("Expected no error, got %s"):format(dump(err))
    end,
    matches = function(pattern, actual)
        return type(actual) == "string" and actual:find(pattern) ~= nil, ("Expected %s to match %s"):format(dump(actual), dump(pattern))
    end,
    near = function(expected, actual, tolerance)
        return type(actual) == "number" and math.abs(expected - actual) <= tolerance, ("Expected %s to be within %s of %s"):format(dump(actual), tostring(tolerance), dump(expected))
    end,
}
for _, typeName in ipairs({ "boolean", "number", "string", "table", "function", "userdata", "thread" }) do
    ASSERTIONS[typeName] = function(value)
        return type(value) == typeName, ("Expected a %s, got %s"):format(typeName, dump(value))
    end
end
ASSERTIONS.equals = ASSERTIONS.equal
ASSERTIONS.errors = ASSERTIONS.error
ASSERTIONS.match = ASSERTIONS.matches

-- luassert refuses calls with fewer arguments (e.g. assert.is_nil(f()) when f returns no value): do the same here
local ARITY = { same = 2, equal = 2, equals = 2, matches = 2, match = 2, near = 3 }

local MODIFIERS = { is = true, are = true, has = true, have = true, was = true, does = true, ["do"] = true, been = true, a = true, an = true }

local function chain(negated, key)
    local name
    for token in key:gmatch("[^_]+") do
        if token == "not" or token == "no" then
            negated = not negated
        elseif ASSERTIONS[token] or ASSERTIONS[token:lower()] then
            name = ASSERTIONS[token] and token or token:lower()
        elseif not MODIFIERS[token] then
            error(("mini_busted: unknown assertion word %q in assert.%s"):format(token, key), 3)
        end
    end
    if name then
        return function(...)
            if select("#", ...) < (ARITY[name] or 1) then
                error(("mini_busted: assert %s needs %d argument(s), got %d (luassert fails too)"):format(name, ARITY[name] or 1, select("#", ...)), 2)
            end
            local passed, message = ASSERTIONS[name](...)
            if negated then
                passed = not passed
                message = "Negated assertion failed: " .. message
            end
            if not passed then
                error(message, 2)
            end
        end
    end
    return setmetatable({}, {
        __index = function(_, nextKey)
            return chain(negated, nextKey)
        end
    })
end

assert = setmetatable({}, {
    __call = function(_, value, message, ...)
        if not value then
            error(message or "assertion failed!", 2)
        end
        return value, message, ...
    end,
    __index = function(_, key)
        return chain(false, key)
    end
})

-- Runner

local function collectHooks(block, kind, list)
    if block.parent then
        collectHooks(block.parent, kind, list)
    end
    for i = 1, #block[kind] do
        list[#list + 1] = block[kind][i]
    end
    return list
end

local function fullName(node)
    local parts = {}
    while node do
        if node.name then
            table.insert(parts, 1, node.name)
        end
        node = node.parent
    end
    return table.concat(parts, " ")
end

local function traceback(err)
    return debug.traceback(tostring(err), 2)
end

local stats = { passed = 0, failed = 0, pending = 0, failures = {} }

local function runTest(test)
    if test.pending or not test.fn then
        stats.pending = stats.pending + 1
        print("  PENDING " .. fullName(test))
        return
    end
    local befores = collectHooks(test.parent, "before", {})
    local ok, err = true, nil
    for i = 1, #befores do
        ok, err = xpcall(befores[i], traceback)
        if not ok then
            break
        end
    end
    if ok then
        ok, err = xpcall(test.fn, traceback)
    end
    -- after_each runs innermost first
    local block = test.parent
    while block do
        for i = 1, #block.after do
            local afterOk, afterErr = xpcall(block.after[i], traceback)
            if ok and not afterOk then
                ok, err = false, afterErr
            end
        end
        block = block.parent
    end
    if ok then
        stats.passed = stats.passed + 1
    else
        stats.failed = stats.failed + 1
        stats.failures[#stats.failures + 1] = { name = fullName(test), err = err }
        print("  FAIL " .. fullName(test))
    end
end

local function runBlock(block)
    if block.loadError then
        stats.failed = stats.failed + 1
        stats.failures[#stats.failures + 1] = { name = fullName(block) .. " (describe body)", err = block.loadError }
        return
    end
    for i = 1, #block.setup do
        local ok, err = xpcall(block.setup[i], traceback)
        if not ok then
            stats.failed = stats.failed + 1
            stats.failures[#stats.failures + 1] = { name = fullName(block) .. " (setup)", err = err }
            return
        end
    end
    for i = 1, #block.children do
        local child = block.children[i]
        if child.test then
            runTest(child)
        else
            runBlock(child)
        end
    end
    for i = 1, #block.teardown do
        xpcall(block.teardown[i], traceback)
    end
end

---Loads and runs spec files; returns the number of failures
function M.run(files)
    for i = 1, #files do
        local file = files[i]
        root = newBlock(nil, nil)
        current = root
        print(file)
        local chunk, loadErr = loadfile(file)
        if not chunk then
            stats.failed = stats.failed + 1
            stats.failures[#stats.failures + 1] = { name = file, err = loadErr }
        else
            local ok, err = xpcall(chunk, traceback)
            if not ok then
                stats.failed = stats.failed + 1
                stats.failures[#stats.failures + 1] = { name = file, err = err }
            else
                runBlock(root)
            end
        end
    end
    for i = 1, #stats.failures do
        local failure = stats.failures[i]
        print(("\nFAILED: %s\n%s"):format(failure.name, tostring(failure.err)))
    end
    print(("\n%d successes / %d failures / %d pending"):format(stats.passed, stats.failed, stats.pending))
    return stats.failed
end

return M
