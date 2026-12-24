-- luacheck: ignore
-- fxmanifest.lua load order: client and server scripts use globals of the shared scripts (Config, ArmsData, Thumbnails,
-- ox_lib's lib) when they load, so the shared block must be declared first and every listed file must exist
local function readFile(path)
    local file = assert(io.open(path, "rb"))
    local text = file:read("a")
    file:close()
    return text
end

-- The blocks of the manifest in declaration order: { { name, files = { ... } } }
local function manifestBlocks()
    local text = readFile("fxmanifest.lua")
    local blocks = {}
    for name, body in text:gmatch("\n(%w+_scripts)%s*{(.-)}") do
        local files = {}
        for line in body:gmatch("[^\r\n]+") do
            local file = line:match('^%s*"([^"]+)"')
            if file then
                files[#files + 1] = file
            end
        end
        blocks[#blocks + 1] = { name = name, files = files }
    end
    return blocks
end

-- Entries of the `files` block, or nil when the manifest has none
local function filesBlock()
    local body = readFile("fxmanifest.lua"):match("\nfiles%s*{(.-)\n}")
    if not body then
        return
    end
    local files = {}
    for line in body:gmatch("[^\r\n]+") do
        local file = line:match('^%s*"([^"]+)"')
        if file then
            files[#files + 1] = file
        end
    end
    return files
end

describe("fxmanifest.lua", function()
    local blocks = manifestBlocks()

    it("ships no clothing images and lists only files that exist", function()
        local files = assert(filesBlock(), "no files block")
        for _, file in ipairs(files) do
            -- thumbnails/ is the capture studio's server-side folder: images reach players from a media host or the
            -- companion resource, never on join with this one
            assert.is_nil(file:match("^thumbnails"), file .. " would send the captured images to every player")
            -- A plain path that does not exist prints "could not find file" on every start
            if not file:find("[*?]") then
                local handle = io.open(file, "rb")
                assert.is_true(handle ~= nil, file .. " is listed in files but missing")
                handle:close()
            end
        end
    end)

    it("declares the shared scripts before the client and server scripts", function()
        assert.are.equal("shared_scripts", blocks[1].name)
        local names = {}
        for _, block in ipairs(blocks) do
            names[block.name] = true
        end
        assert.is_true(names.client_scripts and names.server_scripts)
    end)

    it("lists only files that exist", function()
        for _, block in ipairs(blocks) do
            for _, file in ipairs(block.files) do
                if file:sub(1, 1) ~= "@" then
                    local handle = io.open(file, "rb")
                    assert.is_true(handle ~= nil, file .. " is listed in " .. block.name .. " but missing")
                    handle:close()
                end
            end
        end
    end)

    it("loads the shared modules the server and client scripts use before they run", function()
        local shared = {}
        for position, file in ipairs(blocks[1].files) do
            shared[file] = position
        end
        for _, file in ipairs({ "shared/config.lua", "shared/defaults.lua", "shared/armsdata.lua", "shared/layering.lua", "shared/thumbnails.lua", "shared/glovearms.lua" }) do
            assert.is_not_nil(shared[file], file .. " must be a shared script")
        end
        assert.is_true(shared["shared/config.lua"] < shared["shared/defaults.lua"])
    end)
end)
