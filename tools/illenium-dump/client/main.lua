-- illenium-dump client: enumerates the game data of the running build and streams it to the server (latent event chunks).
-- Runs once automatically after the player has loaded (setr illdump_auto false to disable) and on /illdump.
-- luacheck: read globals DumpPatterns PedCandidates

local CHUNK_SIZE = 16000
local LATENT_BPS = 100000
local ACK_TIMEOUT = 30000
local MAX_ATTEMPTS = 3
local YIELD_EVERY = 250

local CHARACTERS = { { id = 3, gender = "male" }, { id = 4, gender = "female" } } -- eTattooFaction TATTOO_MP_FM / TATTOO_MP_FM_F
local FREEMODE = { male = "mp_m_freemode_01", female = "mp_f_freemode_01" }
local HAIR_COMPONENT = 2

-- Natives with struct out-params are invoked by hash with a string buffer (signatures from natives.json / docs.fivem.net);
-- everything else uses the named wrappers.
local GET_TATTOO_SHOP_DLC_ITEM_DATA = 0xFF56381874F82086 -- (int characterType, int index, sTattooShopItemValues* out)
local GET_SHOP_PED_COMPONENT = 0x74C0E2A57EC66760 -- (Hash componentHash, ShopPedComponent* out)

-- Script struct fields are 8-byte aligned (scrValue): sTattooShopItemValues and root-cause's ShopPedComponent layout
local TATTOO_ITEM_SIZE = 8 * 24
local SHOP_COMPONENT_SIZE = 8 * 24

local function u32(value)
    return value & 0xFFFFFFFF
end

-- Minimal DataView over a Lua string: natives write into the string's memory. Strings longer than LUAI_MAXSHORTLEN (40)
-- are never interned, so every buffer is a private allocation.
local DataView = {}
DataView.__index = DataView

function DataView.ArrayBuffer(size)
    return setmetatable({ blob = string.rep("\0", size) }, DataView)
end

function DataView:Buffer()
    return self.blob
end

function DataView:GetInt32(offset)
    return (string.unpack("<i4", self.blob, offset + 1))
end

function DataView:GetUint32(offset)
    return (string.unpack("<I4", self.blob, offset + 1))
end

function DataView:GetString(offset)
    return (string.unpack("z", self.blob, offset + 1))
end

local ops = 0
local function tick()
    ops = ops + 1
    if ops % YIELD_EVERY == 0 then
        Wait(0)
    end
end

local function labelText(label)
    if not label or label == "" then
        return nil
    end
    local text = GetLabelText(label)
    if text == "NULL" then
        return nil
    end
    return text
end

local function tattooItem(character, index)
    local view = DataView.ArrayBuffer(TATTOO_ITEM_SIZE)
    Citizen.InvokeNative(GET_TATTOO_SHOP_DLC_ITEM_DATA, character, index, view:Buffer())
    local collection = view:GetUint32(16)
    local preset = view:GetUint32(24)
    local label = view:GetString(56)
    return {
        index = index,
        lockHash = view:GetUint32(0),
        id = view:GetInt32(8),
        collection = collection,
        preset = preset,
        cost = view:GetInt32(32),
        facing = view:GetInt32(40),
        updateGroup = view:GetUint32(48),
        label = label,
        labelText = labelText(label),
        zone = GetPedDecorationZoneFromHashes(collection, preset),
        indexCheck = GetTattooShopDlcItemIndex(character, collection, preset),
        locked = IsContentItemLocked(view:GetUint32(0)),
    }
end

local function dumpTattoos()
    local out = {}
    for _, character in ipairs(CHARACTERS) do
        local count = GetNumTattooShopDlcItems(character.id)
        local items = {}
        for i = 0, count - 1 do
            items[#items + 1] = tattooItem(character.id, i)
            tick()
        end
        out[#out + 1] = { character = character.id, gender = character.gender, count = count, items = items }
        print(("[illenium-dump] %s tattoo shop DLC items: %d"):format(character.gender, count))
    end
    return out
end

-- getEntry(componentHash, index) -> nameHash, enumValue, componentType (props: anchorPoint)
local function apparelList(count, getEntry, componentHash)
    local list = {}
    for i = 0, count(componentHash) - 1 do
        local nameHash, enumValue, kind = getEntry(componentHash, i)
        list[#list + 1] = { nameHash = u32(nameHash), enumValue = enumValue, type = kind }
    end
    return list
end

local function shopComponent(componentHash)
    local view = DataView.ArrayBuffer(SHOP_COMPONENT_SIZE)
    Citizen.InvokeNative(GET_SHOP_PED_COMPONENT, componentHash, view:Buffer())
    local label = view:GetString(72)
    return {
        lockHash = view:GetUint32(0),
        nameHash = view:GetUint32(8),
        locate = view:GetInt32(16),
        drawable = view:GetInt32(24),
        texture = view:GetInt32(32),
        cost = view:GetInt32(40),
        componentType = view:GetInt32(48),
        shopEnum = view:GetInt32(56),
        character = view:GetInt32(64),
        label = label,
        labelText = labelText(label),
        forcedComponents = apparelList(GetShopPedApparelForcedComponentCount, GetForcedComponent, componentHash),
        forcedProps = apparelList(GetShopPedApparelForcedPropCount, GetForcedProp, componentHash),
        variantComponents = apparelList(GetShopPedApparelVariantComponentCount, GetVariantComponent, componentHash),
    }
end

local function spawnFreemode(model)
    local hash = GetHashKey(model)
    RequestModel(hash)
    local deadline = GetGameTimer() + 10000
    while not HasModelLoaded(hash) do
        if GetGameTimer() > deadline then
            error(("model %s did not load"):format(model))
        end
        Wait(0)
    end
    local coords = GetEntityCoords(PlayerPedId())
    local ped = CreatePed(4, hash, coords.x, coords.y, coords.z - 50.0, 0.0, false, false)
    SetModelAsNoLongerNeeded(hash)
    FreezeEntityPosition(ped, true)
    SetEntityVisible(ped, false, false)
    SetEntityCollision(ped, false, false)
    SetEntityInvincible(ped, true)
    SetPedDefaultComponentVariation(ped)
    return ped
end

local function dumpFreemode(gender, model)
    local ped = spawnFreemode(model)
    local out = { gender = gender, model = model, components = {}, props = {}, collections = {}, hair = {} }

    for component = 0, 11 do
        out.components[#out.components + 1] = { id = component, drawables = GetNumberOfPedDrawableVariations(ped, component) }
    end
    for anchor = 0, 12 do
        out.props[#out.props + 1] = { id = anchor, drawables = GetNumberOfPedPropDrawableVariations(ped, anchor) }
    end

    for i = 0, GetPedCollectionsCount(ped) - 1 do
        local name = GetPedCollectionName(ped, i)
        local collection = { index = i, name = name, components = {}, props = {} }
        for component = 0, 11 do
            collection.components[#collection.components + 1] = {
                id = component,
                drawables = GetNumberOfPedCollectionDrawableVariations(ped, component, name),
            }
        end
        for anchor = 0, 12 do
            collection.props[#collection.props + 1] = {
                id = anchor,
                drawables = GetNumberOfPedCollectionPropDrawableVariations(ped, anchor, name),
            }
        end
        out.collections[#out.collections + 1] = collection
        tick()
    end

    for drawable = 0, GetNumberOfPedDrawableVariations(ped, HAIR_COMPONENT) - 1 do
        local collection = GetPedCollectionNameFromDrawable(ped, HAIR_COMPONENT, drawable)
        local localIndex = GetPedCollectionLocalIndexFromDrawable(ped, HAIR_COMPONENT, drawable)
        local shopHash = u32(GetHashNameForComponent(ped, HAIR_COMPONENT, drawable, 0))
        out.hair[#out.hair + 1] = {
            drawable = drawable,
            collection = collection,
            localIndex = localIndex,
            textures = GetNumberOfPedTextureVariations(ped, HAIR_COMPONENT, drawable),
            shopHash = shopHash,
            shop = shopHash ~= 0 and shopComponent(shopHash) or nil,
        }
        tick()
    end

    DeletePed(ped)
    print(("[illenium-dump] %s: %d hair drawables, %d collections"):format(gender, #out.hair, #out.collections))
    return out
end

local function pedCandidates()
    local set, list = {}, {}
    local function add(name)
        name = name:lower()
        if not set[name] then
            set[name] = true
            list[#list + 1] = name
        end
    end
    for _, name in ipairs(PedCandidates) do
        add(name)
        local base, number = name:match("^(.-_)(%d+)$")
        if base then
            for n = tonumber(number) + 1, tonumber(number) + 3 do
                add(base .. ("%0" .. #number .. "d"):format(n))
            end
        else
            add(name .. "_02")
        end
        local rest = name:match("^ig_(.+)$")
        if rest then
            add("csb_" .. rest)
        end
        rest = name:match("^csb_(.+)$")
        if rest then
            add("ig_" .. rest)
        end
    end
    return list
end

local function dumpPeds()
    local candidates = pedCandidates()
    local found = {}
    for _, name in ipairs(candidates) do
        local hash = GetHashKey(name)
        if IsModelInCdimage(hash) then
            found[#found + 1] = { name = name, isPed = IsModelAPed(hash) }
        end
        tick()
    end
    print(("[illenium-dump] ped models: %d of %d candidates exist"):format(#found, #candidates))
    return { tested = #candidates, found = found }
end

-- Overlays without a tattoo shop entry (hair fades) are only reachable by name: probe generated names with
-- GET_PED_DECORATION_ZONE_FROM_HASHES and compare against the zone it returns for names that cannot exist.
local function dumpProbes(freemode)
    local names = {}
    for _, ped in ipairs(freemode) do
        for _, collection in ipairs(ped.collections) do
            names[#names + 1] = collection.name
        end
    end
    local tokens = DumpPatterns.tokens(names)
    local fakeCollection = GetHashKey("illdump_missing_overlays")
    local fakeOverlay = GetHashKey("illdump_missing_overlay")
    local calibration = {
        missingOverlay = GetPedDecorationZoneFromHashes(GetHashKey("mp2024_02_overlays"), fakeOverlay),
        missingCollection = GetPedDecorationZoneFromHashes(fakeCollection, fakeOverlay),
        knownHairFade = GetPedDecorationZoneFromHashes(GetHashKey("mp2024_02_overlays"),
            GetHashKey("MP_2024_02_Hair_000_F")),
        knownTattoo = GetPedDecorationZoneFromHashes(GetHashKey("mp2023_02_overlays"),
            GetHashKey("MP_2023_02_Tat_000_M")),
    }
    local out = { tokens = tokens, calibration = calibration, hits = {} }
    local missing = calibration.missingOverlay
    if missing >= 0 and missing <= 5 then
        out.skipped = "the zone native returns a body zone for missing overlays"
        return out
    end
    local tested = 0
    for _, token in ipairs(tokens) do
        local collectionName = DumpPatterns.collection(token)
        local collection = GetHashKey(collectionName)
        DumpPatterns.forEachOverlay(token, function(name, gender)
            local zone = GetPedDecorationZoneFromHashes(collection, GetHashKey(name))
            tested = tested + 1
            if zone ~= missing then
                out.hits[#out.hits + 1] = { collection = collectionName, overlay = name, gender = gender, zone = zone }
            end
            tick()
        end)
    end
    out.tested = tested
    print(("[illenium-dump] overlay probes: %d hits of %d names"):format(#out.hits, tested))
    return out
end

local function progress(message)
    print("[illenium-dump] " .. message)
    TriggerEvent("chat:addMessage", { args = { "illenium-dump", message } })
end

local acks = {} -- ["id:part"] = true once the server stored the chunk

RegisterNetEvent("illenium-dump:ack", function(id, part)
    acks[id .. ":" .. part] = true
end)

-- One chunk in flight at a time: the next is sent once the server acknowledged the previous one
local function send(payload)
    local id = ("%d-%d"):format(GetGameTimer(), math.random(1, 1 << 30))
    local total = math.ceil(#payload / CHUNK_SIZE)
    progress(("sending %d bytes in %d chunks"):format(#payload, total))
    for part = 1, total do
        local chunk = payload:sub((part - 1) * CHUNK_SIZE + 1, part * CHUNK_SIZE)
        local key = id .. ":" .. part
        local attempt = 0
        while not acks[key] do
            attempt = attempt + 1
            if attempt > MAX_ATTEMPTS then
                error(("chunk %d/%d was not acknowledged"):format(part, total))
            end
            TriggerLatentServerEvent("illenium-dump:chunk", LATENT_BPS, id, part, total, chunk)
            local deadline = GetGameTimer() + ACK_TIMEOUT
            while not acks[key] and GetGameTimer() < deadline do
                Wait(0)
            end
        end
        acks[key] = nil
        if part % 25 == 0 or part == total then
            progress(("sent %d/%d chunks"):format(part, total))
        end
    end
end

local running = false

local function run(trigger)
    if running then
        print("[illenium-dump] a dump is already running")
        return
    end
    running = true
    local ok, err = pcall(function()
        progress(("dumping (%s), game build %d"):format(trigger, GetGameBuildNumber()))
        local freemode = {}
        for _, gender in ipairs({ "male", "female" }) do
            freemode[#freemode + 1] = dumpFreemode(gender, FREEMODE[gender])
        end
        local data = {
            meta = {
                gameBuild = GetGameBuildNumber(),
                trigger = trigger,
                cloudTime = GetCloudTimeAsInt(),
                player = GetPlayerName(PlayerId()),
            },
            tattoos = dumpTattoos(),
            freemode = freemode,
            peds = dumpPeds(),
        }
        data.probes = dumpProbes(freemode)

        send(json.encode(data))
    end)
    running = false
    if not ok then
        progress(("dump failed: %s"):format(err))
        TriggerServerEvent("illenium-dump:failed", tostring(err))
    end
end

RegisterCommand("illdump", function()
    CreateThread(function()
        run("command")
    end)
end, false)

RegisterNetEvent("illenium-dump:saved", function(path)
    progress("saved " .. path)
end)

CreateThread(function()
    if GetConvar("illdump_auto", "true") ~= "true" then
        return
    end
    while not NetworkIsPlayerActive(PlayerId()) or not IsScreenFadedIn() or IsPlayerSwitchInProgress() do
        Wait(1000)
    end
    Wait(15000) -- let the framework and the appearance resource finish loading the player
    run("auto")
end)
