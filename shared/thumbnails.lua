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
-- Published images (Config.Thumbnails.publish mode "http"): data/thumbnails.json, written by server/thumbnails/publish.js:
--   { version = 1, target = upload url, updated, items = { [gender] = { [kind] = { ["<id>"] = { ["<drawable>_<texture>"] =
--     { url, hash } } } } } }
-- Clients get its URLs once (Thumbnails.PackUrls) and load those images from the media host instead of the resource.
Thumbnails = {}

Thumbnails.MANIFEST_FILE = "thumbnails/manifest.json"
-- Images are never shipped with this resource (its thumbnails/ folder is the capture studio's server-side working
-- folder). Players get them from the media host (publish mode "http") or, as an opt-in, from this companion resource:
-- a copy of thumbnails/ written by `appearancethumbs companion` (server console) next to this resource, with only a
-- `files` block. Its layout is thumbnails/ without the folder prefix: manifest.json, <gender>/<kind>/<id>/<d>_<t>.png
Thumbnails.COMPANION = "illenium-appearance-thumbnails"
Thumbnails.COMPANION_MANIFEST = "manifest.json"
Thumbnails.PUBLISHED_FILE = "data/thumbnails.json"
Thumbnails.PUBLISHED_VERSION = 1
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
---colours = { ["<texture>"] = "#rrggbb" } or nil, empty = { [texture] = "empty" | "not_loaded" | "confirmed" (staff checked it shows nothing) }, collection, localIndex }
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
                            local colours
                            for textureKey, colour in pairs(type(data.m) == "table" and data.m or {}) do
                                if type(colour) == "string" and #colour == 6 and not colour:find("%X") then
                                    colours = colours or {}
                                    colours[tostring(textureKey)] = "#" .. colour
                                end
                            end
                            local scale = tonumber(data.s)
                            local entry = {
                                drawable = drawable, textures = textures, hasTexture = hasTexture, mode = data.k == "ped" and "ped" or "garment",
                                scale = scale and scale > 0 and scale or 1, colours = colours, empty = empty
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

---Path inside the companion resource of a captured image
function Thumbnails.CompanionPath(gender, kind, id, drawable, texture, format)
    return ("%s/%s/%d/%d_%d.%s"):format(gender, kind, id, drawable, texture, format or "png")
end

---Path inside this resource (the capture studio's working folder) of a captured image
function Thumbnails.Path(gender, kind, id, drawable, texture, format)
    return "thumbnails/" .. Thumbnails.CompanionPath(gender, kind, id, drawable, texture, format)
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

-- Publishing (Config.Thumbnails.publish): presets of known hosts. Fields left nil in the config come from the preset,
-- then from PUBLISH_DEFAULTS. Templates ({gender} {kind} {id} {drawable} {texture}) are filled per image.
Thumbnails.PUBLISH_PRESETS = {
    -- Darkroom (self-hosted): POST <server.publicUrl>/v1/files with "Authorization: Bearer <key>"; a key with media:write
    -- and a public path prefix (clothing/...). The answer's `url` is the public URL
    darkroom = {
        authPrefix = "Bearer ",
        fields = { path = "clothing/{gender}/{kind}/{id}", filename = "{drawable}_{texture}.png" },
        responseUrl = "url",
    },
    -- Fivemanage / Arkser API v3: "Authorization: <key>"; the answer is { data = { url } }
    fivemanage = {
        url = "https://api.fivemanage.com/api/v3/file",
        authPrefix = "",
        fields = { path = "clothing/{gender}/{kind}/{id}", filename = "{drawable}_{texture}.png" },
        responseUrl = "data.url",
    },
}

Thumbnails.PUBLISH_DEFAULTS = {
    method = "POST",
    authHeader = "Authorization",
    authPrefix = "",
    authConvar = "illenium-appearance:thumbnailsKey",
    fileField = "file",
    fileName = "{drawable}_{texture}.png",
    fields = {},
    responseUrl = "url",
    concurrency = 4,
    retries = 3,
    timeout = 30,
}

-- Server convars laid over Config.Thumbnails.publish when set (server.cfg, `set` only; read at start), so operators
-- switch publishing on without editing the config. The key stays in the convar named by authConvar.
Thumbnails.PUBLISH_CONVARS = {
    mode = "illenium-appearance:thumbnailsPublish",
    preset = "illenium-appearance:thumbnailsPreset",
    url = "illenium-appearance:thumbnailsUrl",
}

---Config.Thumbnails.publish with the convars that are set (getConvar(name, "") ~= "") laid over it, as a copy; and
---the sorted names of the fields a convar set
function Thumbnails.PublishConfig(publish, getConvar)
    local merged, fromConvars = {}, {}
    for key, value in pairs(publish) do
        merged[key] = value
    end
    for field, convar in pairs(Thumbnails.PUBLISH_CONVARS) do
        local value = getConvar(convar, "")
        if value ~= "" then
            merged[field] = value
            fromConvars[#fromConvars + 1] = field
        end
    end
    table.sort(fromConvars)
    return merged, fromConvars
end

local function clampInteger(value, min, max, default)
    local number = math.tointeger(tonumber(value))
    if not number then
        return default
    end
    return math.max(min, math.min(max, number))
end

---The upload target of Config.Thumbnails.publish for server/thumbnails/publish.js: { url, method, authHeader, authPrefix,
---authConvar (false: no key), fileField, fileName, fields, responseUrl, concurrency, retries, timeout }. nil and the
---problem when mode is not "http" or the config is incomplete.
function Thumbnails.PublishTarget(publish)
    if type(publish) ~= "table" or publish.mode ~= "http" then
        return nil, "mode"
    end
    local preset = {}
    if publish.preset then
        preset = Thumbnails.PUBLISH_PRESETS[publish.preset]
        if not preset then
            return nil, ("unknown preset %q"):format(tostring(publish.preset))
        end
    end
    local function pick(name)
        local value = publish[name]
        if value == nil then
            value = preset[name]
        end
        if value == nil then
            value = Thumbnails.PUBLISH_DEFAULTS[name]
        end
        return value
    end
    local target = {
        url = pick("url"),
        method = type(pick("method")) == "string" and pick("method"):upper() or nil,
        authHeader = pick("authHeader"),
        authPrefix = pick("authPrefix"),
        authConvar = pick("authConvar"),
        fileField = pick("fileField"),
        fileName = pick("fileName"),
        fields = pick("fields"),
        responseUrl = pick("responseUrl"),
        concurrency = clampInteger(pick("concurrency"), 1, 8, 4),
        retries = clampInteger(pick("retries"), 0, 10, 3),
        timeout = clampInteger(pick("timeout"), 5, 300, 30),
    }
    if type(target.url) ~= "string" or not target.url:match("^https?://[^%s]+$") then
        return nil, "url"
    end
    if target.method ~= "POST" and target.method ~= "PUT" then
        return nil, "method"
    end
    if target.authConvar ~= false and (type(target.authConvar) ~= "string" or target.authConvar == "") then
        return nil, "authConvar"
    end
    if target.authConvar and (type(target.authHeader) ~= "string" or target.authHeader == "" or type(target.authPrefix) ~= "string") then
        return nil, "authHeader"
    end
    if type(target.fileField) ~= "string" or target.fileField == "" or type(target.fileName) ~= "string" or target.fileName == "" then
        return nil, "fileField"
    end
    if type(target.fields) ~= "table" then
        return nil, "fields"
    end
    for name, value in pairs(target.fields) do
        if type(name) ~= "string" or (type(value) ~= "string" and type(value) ~= "number") then
            return nil, "fields"
        end
    end
    if type(target.responseUrl) ~= "string" or not target.responseUrl:match("^[%w_%-]+[%w_%.%-]*$") then
        return nil, "responseUrl"
    end
    return target
end

---data/thumbnails.json as a table, or nil when the text is not one of this version
function Thumbnails.DecodePublished(text)
    if type(text) ~= "string" or text == "" then
        return
    end
    local ok, published = pcall(json.decode, text)
    if not ok or type(published) ~= "table" or published.version ~= Thumbnails.PUBLISHED_VERSION or type(published.items) ~= "table" then
        return
    end
    return published
end

local function commonAffixes(urls)
    local prefix, suffix = urls[1], urls[1]
    local shortest = #urls[1]
    for i = 2, #urls do
        local url = urls[i]
        shortest = math.min(shortest, #url)
        while url:sub(1, #prefix) ~= prefix do
            prefix = prefix:sub(1, -2)
        end
        while #suffix > 0 and url:sub(-#suffix) ~= suffix do
            suffix = suffix:sub(2)
        end
    end
    -- The part of every URL left between prefix and suffix may be empty but they never overlap
    local overlap = #prefix + #suffix - shortest
    if overlap > 0 then
        suffix = suffix:sub(overlap + 1)
    end
    return prefix, suffix
end

---The published URLs as clients get them, without hashes and with the parts every URL shares factored out:
---{ prefix, suffix, items = { [gender] = { [kind] = { ["<id>"] = { ["<drawable>_<texture>"] = middle } } } } }, or nil
---when nothing is published
function Thumbnails.PackUrls(published)
    local urls = {}
    for _, byKind in pairs(published and published.items or {}) do
        for _, byId in pairs(byKind) do
            for _, slot in pairs(byId) do
                for _, entry in pairs(slot) do
                    if type(entry) == "table" and type(entry.url) == "string" then
                        urls[#urls + 1] = entry.url
                    end
                end
            end
        end
    end
    if #urls == 0 then
        return
    end
    local prefix, suffix = commonAffixes(urls)
    local items = {}
    for gender, byKind in pairs(published.items) do
        for kind, byId in pairs(byKind) do
            for id, slot in pairs(byId) do
                for key, entry in pairs(slot) do
                    if type(entry) == "table" and type(entry.url) == "string" then
                        items[gender] = items[gender] or {}
                        items[gender][kind] = items[gender][kind] or {}
                        items[gender][kind][id] = items[gender][kind][id] or {}
                        items[gender][kind][id][key] = entry.url:sub(#prefix + 1, #entry.url - #suffix)
                    end
                end
            end
        end
    end
    return { prefix = prefix, suffix = suffix, items = items }
end

---The published URL of one image (Thumbnails.PackUrls), or nil
function Thumbnails.PublishedUrl(packed, gender, kind, id, drawable, texture)
    local byKind = packed and packed.items[gender]
    local slot = byKind and byKind[kind] and byKind[kind][tostring(id)]
    local middle = slot and slot[("%d_%d"):format(drawable, texture)]
    return middle and (packed.prefix .. middle .. packed.suffix) or nil
end

---Image URL of the garment of a piece ({ model, kind, id, drawable, texture, collection?, localIndex? }) for inventory
---item metadata (ox_inventory `imageurl`): its published URL (urls: Thumbnails.PackUrls) when there is one, else its
---nui:// URL in the companion resource (`companion`: its name while it is started, else nil). nil when there is no
---image. indexes: { [gender] = Thumbnails.Index }.
function Thumbnails.GarmentUrl(companion, indexes, format, piece, urls)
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
    return Thumbnails.PublishedUrl(urls, gender, piece.kind, piece.id, entry.drawable, texture)
        or (companion and ("nui://%s/%s"):format(companion, Thumbnails.CompanionPath(gender, piece.kind, piece.id, entry.drawable, texture, format)))
        or nil
end
