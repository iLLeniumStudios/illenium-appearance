-- Captured clothing thumbnails (Config.Thumbnails.source = "capture"; README "Clothing thumbnails"). The capture studio
-- (client/thumbstudio.lua, server/thumbnails.lua, server/thumbnails/*.js) writes
--   thumbnails/<gender>/<kind>/<id>/<drawable>_<texture>.png
-- and thumbnails/manifest.json:
--   { version = 2, format = "png", size, updated, items = { [gender] = { [kind] = { ["<id>"] = { ["<drawable>"] =
--     { t = { textures }, k = "garment" | "ped", c = collection, l = index inside it, s = scale, x = { ["<texture>"] =
--       "empty" | "not_loaded" } } } } } } }
-- kind: "component" / "prop" (hair is component 2) or "overlay" (head overlay index, drawable = style). k "garment": the
-- piece alone (item icons, shop tiles); "ped": shown on the head (hair, overlays; barber and creator grids).
-- Drawable numbers are the global indices on the capturing client; c / l (addon and DLC pieces) let other clients find the
-- image of a piece after addon packs shifted the global indices. s: the image's scale against its slot's standard: below 1
-- when the piece needed a bigger canvas, above 1 when a tiny piece was enlarged (absent = 1). x: textures captured
-- without an image (the drawable shows nothing, or it
-- never streamed in): the UI shows the number. Pure: decoding, indexing and lookups
-- (server/thumbnails/manifest.js writes the same format).
Thumbnails = {}

Thumbnails.MANIFEST_FILE = "thumbnails/manifest.json"
Thumbnails.VERSION = 2
Thumbnails.GENDERS = { mp_m_freemode_01 = "male", mp_f_freemode_01 = "female" }
-- Where the capture studio films its stand-in: open sky over the sea. Earlier versions moved the staff member's ped
-- there; a character saved near it (a crash mid-run) is moved back (server/thumbnails.lua studioRescue).
Thumbnails.STUDIO = vector3(-1600.0, -3200.0, 900.0)

---Whether coordinates are at the capture studio (within 300 m across, above 500 m)
function Thumbnails.IsStudioSpot(coords)
    if not coords then
        return false
    end
    local dx, dy = coords.x - Thumbnails.STUDIO.x, coords.y - Thumbnails.STUDIO.y
    return dx * dx + dy * dy < 300 * 300 and coords.z > 500
end

---The manifest table, or nil when the text is not a manifest of this version
function Thumbnails.Decode(text)
    if type(text) ~= "string" or text == "" then
        return
    end
    local ok, manifest = pcall(json.decode, text)
    if not ok or type(manifest) ~= "table" or manifest.version ~= Thumbnails.VERSION or type(manifest.items) ~= "table" then
        return
    end
    return manifest
end

local function toNumberSet(list)
    local set, sorted = {}, {}
    for _, value in pairs(type(list) == "table" and list or {}) do
        local number = tonumber(value)
        if number and not set[number] then
            set[number] = true
            sorted[#sorted + 1] = number
        end
    end
    table.sort(sorted)
    return set, sorted
end

---Lookup tables of one gender: { [kind] = { [id] = { drawables = { [drawable] = entry }, collections = { [name] = {
---[localIndex] = entry } } } } } with entry = { drawable, textures = sorted list, hasTexture = set, mode, scale,
---empty = { [texture] = "empty" | "not_loaded" | "confirmed" (staff checked it shows nothing) }, collection, localIndex }
function Thumbnails.Index(manifest, gender)
    local index = { component = {}, prop = {}, overlay = {} }
    local byKind = type(manifest) == "table" and type(manifest.items) == "table" and manifest.items[gender]
    for kind, slots in pairs(type(byKind) == "table" and byKind or {}) do
        if index[kind] and type(slots) == "table" then
            for idKey, drawables in pairs(slots) do
                local id = tonumber(idKey)
                if id and type(drawables) == "table" then
                    local slot = { drawables = {}, collections = {} }
                    for drawableKey, data in pairs(drawables) do
                        local drawable = tonumber(drawableKey)
                        if drawable and type(data) == "table" then
                            local hasTexture, textures = toNumberSet(data.t)
                            local empty = {}
                            for textureKey, reason in pairs(type(data.x) == "table" and data.x or {}) do
                                local texture = tonumber(textureKey)
                                if texture and (reason == "empty" or reason == "not_loaded" or reason == "confirmed") then
                                    empty[texture] = reason
                                end
                            end
                            local scale = tonumber(data.s)
                            local entry = {
                                drawable = drawable, textures = textures, hasTexture = hasTexture, mode = data.k == "ped" and "ped" or "garment",
                                scale = scale and scale > 0 and scale or 1, empty = empty
                            }
                            if type(data.c) == "string" and tonumber(data.l) then
                                entry.collection, entry.localIndex = data.c, tonumber(data.l)
                                slot.collections[data.c] = slot.collections[data.c] or {}
                                slot.collections[data.c][entry.localIndex] = entry
                            end
                            slot.drawables[drawable] = entry
                        end
                    end
                    index[kind][id] = slot
                end
            end
        end
    end
    return index
end

---The captured entry showing this piece: by collection when the client knows it, else by drawable when the image at that
---drawable was not captured from another collection. nil when there is no image.
function Thumbnails.Find(index, kind, id, drawable, collection, localIndex)
    local slot = index and index[kind] and index[kind][id]
    if not slot then
        return
    end
    if collection and localIndex then
        local byIndex = slot.collections[collection]
        local entry = byIndex and byIndex[localIndex]
        if entry then
            return entry
        end
    end
    local entry = slot.drawables[drawable]
    if entry and entry.collection and collection and entry.collection ~= collection then
        return
    end
    return entry
end

---The texture an entry has an image for: the asked one, else texture 0's; nil when neither was captured
function Thumbnails.Texture(entry, texture)
    if entry.hasTexture[texture] then
        return texture
    end
    if entry.hasTexture[0] then
        return 0
    end
end

---Path inside the resource of a captured image
function Thumbnails.Path(gender, kind, id, drawable, texture, format)
    return ("thumbnails/%s/%s/%d/%d_%d.%s"):format(gender, kind, id, drawable, texture, format or "png")
end

local function encodeQueryValue(value)
    return (tostring(value):gsub("[^%w%-%._~]", function(char)
        return ("%%%02X"):format(char:byte())
    end))
end

---The capture studio's upload URL for one frame: `base` plus the frame's fields as a query string (keys sorted, values
---percent-encoded, nil fields left out). server/thumbnails/upload.js reads them back.
function Thumbnails.UploadUrl(base, fields)
    local keys = {}
    for key, value in pairs(fields) do
        if value ~= nil then
            keys[#keys + 1] = key
        end
    end
    table.sort(keys)
    local parts = {}
    for i = 1, #keys do
        parts[i] = encodeQueryValue(keys[i]) .. "=" .. encodeQueryValue(fields[keys[i]])
    end
    return base .. (base:find("?", 1, true) and "&" or "?") .. table.concat(parts, "&")
end

---nui:// URL of the garment image of a piece ({ model, kind, id, drawable, texture, collection?, localIndex? }) for
---inventory item metadata (ox_inventory `imageurl`), or nil when there is none. indexes: { [gender] = Thumbnails.Index }.
function Thumbnails.GarmentUrl(resource, indexes, format, piece)
    local gender = Thumbnails.GENDERS[piece.model]
    local index = gender and indexes and indexes[gender]
    local entry = index and Thumbnails.Find(index, piece.kind, piece.id, piece.drawable, piece.collection, piece.localIndex)
    if not entry or entry.mode ~= "garment" then
        return
    end
    local texture = Thumbnails.Texture(entry, piece.texture or 0)
    if not texture then
        return
    end
    return ("nui://%s/%s"):format(resource, Thumbnails.Path(gender, piece.kind, piece.id, entry.drawable, texture, format))
end
