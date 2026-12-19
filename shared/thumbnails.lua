-- Captured clothing thumbnails (Config.Thumbnails.source = "capture"; README "Clothing thumbnails"). The capture studio
-- (client/thumbstudio.lua, server/thumbnails.lua, server/thumbnails/*.js) writes
--   thumbnails/<gender>/<kind>/<id>/<drawable>_<texture>.png
-- and thumbnails/manifest.json:
--   { version = 1, format = "png", size, updated, items = { [gender] = { [kind] = { ["<id>"] = { ["<drawable>"] =
--     { t = { textures }, c = collection, l = index inside it } } } } } }
-- Drawable numbers are the global indices on the capturing client; c / l (addon and DLC pieces) let other clients find the
-- image of a piece after addon packs shifted the global indices. Pure: decoding, indexing and lookups.
Thumbnails = {}

Thumbnails.MANIFEST_FILE = "thumbnails/manifest.json"
Thumbnails.VERSION = 1
Thumbnails.GENDERS = { mp_m_freemode_01 = "male", mp_f_freemode_01 = "female" }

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
---[localIndex] = entry } } } } } with entry = { drawable, textures = sorted list, hasTexture = set, collection, localIndex }
function Thumbnails.Index(manifest, gender)
    local index = { component = {}, prop = {} }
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
                            local entry = { drawable = drawable, textures = textures, hasTexture = hasTexture }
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
