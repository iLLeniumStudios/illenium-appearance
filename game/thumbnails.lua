-- Clothing thumbnails (NUI contract feature `thumbnails`): URL templates for the UI, from Config.Thumbnails.
-- Lua substitutes {resource}, {gender} and {type}; the UI substitutes {id}, {drawable}, {texture} and {textureSuffix}.
local client = client

local UZ_AUTOSHOT = "uz_AutoShot"
-- uz_AutoShot's layout (shots/<gender>/<component id>/ and shots/<gender>/prop_<prop id>/, "<drawable>[_<texture>].<ext>")
local UZ_DEFAULT_BASE_URL = "https://cfx-nui-uz_AutoShot/shots"
local UZ_DEFAULT_FORMAT = "png"

local GENDERS = {
    [GetHashKey("mp_m_freemode_01")] = "male",
    [GetHashKey("mp_f_freemode_01")] = "female",
}

local warnedMissing = false

local function fill(template, gender, kind)
    return (template:gsub("{resource}", GetCurrentResourceName()):gsub("{gender}", gender):gsub("{type}", kind))
end

local function callExport(name, fallback)
    local ok, value = pcall(function() return exports[UZ_AUTOSHOT][name](exports[UZ_AUTOSHOT]) end)
    return ok and type(value) == "string" and value ~= "" and value or fallback
end

local function uzAutoShotTemplates(gender)
    if GetResourceState(UZ_AUTOSHOT) ~= "started" then
        if not warnedMissing then
            warnedMissing = true
            print("^3[illenium-appearance] Config.Thumbnails.source is \"uz_AutoShot\" but uz_AutoShot is not started; no thumbnails.^0")
        end
        return
    end

    local base = callExport("getShotsBaseURL", UZ_DEFAULT_BASE_URL)
    local format = callExport("getPhotoFormat", UZ_DEFAULT_FORMAT)
    return ("%s/%s/{id}/{drawable}{textureSuffix}.%s"):format(base, gender, format),
        ("%s/%s/prop_{id}/{drawable}{textureSuffix}.%s"):format(base, gender, format)
end

-- Captured images (source "capture"): thumbnails/manifest.json as served at resource start, indexed per gender
local CAPTURE = "capture"
local captureIndex -- { [gender] = Thumbnails.Index } | false when there is no manifest
local captureFormat = "png"

local function getCaptureIndex(gender)
    if captureIndex == nil then
        local manifest = Thumbnails.Decode(LoadResourceFile(GetCurrentResourceName(), Thumbnails.MANIFEST_FILE))
        if manifest then
            captureIndex = { male = Thumbnails.Index(manifest, "male"), female = Thumbnails.Index(manifest, "female") }
            captureFormat = type(manifest.format) == "string" and manifest.format or "png"
        else
            captureIndex = false
            print("^3[illenium-appearance] Config.Thumbnails.source is \"capture\" but thumbnails/manifest.json is missing: run /" .. tostring(Config.Thumbnails.capture.command) .. " and restart the resource.^0")
        end
    end
    return captureIndex and captureIndex[gender] or nil
end

local function captureBaseUrl()
    return ("https://cfx-nui-%s/"):format(GetCurrentResourceName())
end

-- Published images (publish mode "http", which server convars may set): their URLs on the media host
-- (Thumbnails.PackUrls), asked for once; the server answers only when it publishes and sends them again after every
-- publish. Until they arrive, and for pieces not published, the resource's own copy is used.
local publishedUrls
if Config.Thumbnails.enabled and Config.Thumbnails.source == CAPTURE then
    RegisterNetEvent("illenium-appearance:client:thumbnailUrls", function(packed)
        publishedUrls = packed
    end)
    TriggerServerEvent("illenium-appearance:server:thumbnailUrls")
end

---URL of the captured image of a piece the ped can wear, or nil (no image, other source, not a freemode ped). Addon
---pieces are matched by their collection, so images survive addon packs shifting drawable numbers.
function client.getThumbnailUrl(ped, kind, id, drawable, texture)
    if Config.Thumbnails.source ~= CAPTURE or drawable < 0 then
        return
    end
    local gender = GENDERS[GetEntityModel(ped)]
    local index = gender and getCaptureIndex(gender)
    if not index then
        return
    end
    local collection, localIndex
    if kind ~= "overlay" then
        collection, localIndex = client.getCollectionData(ped, id, drawable, kind == "prop")
    end
    local entry = Thumbnails.Find(index, kind, id, drawable, collection, localIndex)
    local imageTexture = entry and Thumbnails.Texture(entry, texture or 0)
    if not imageTexture then
        return
    end
    local url = Thumbnails.PublishedUrl(publishedUrls, gender, kind, id, entry.drawable, imageTexture)
        or captureBaseUrl() .. Thumbnails.Path(gender, kind, id, entry.drawable, imageTexture, captureFormat)
    return url, entry
end

-- `appearanceSettings.thumbnails` for the ped, or nil (feature off, or a ped without an image set: only freemode peds)
function client.getThumbnailSettings(ped)
    if not client.isUIFeatureActive("thumbnails") then return end

    local gender = GENDERS[GetEntityModel(ped)]
    if not gender then return end

    local settings = Config.Thumbnails
    local component, prop
    if settings.source == UZ_AUTOSHOT then
        component, prop = uzAutoShotTemplates(gender)
    elseif settings.source == CAPTURE then
        -- Template for UIs without the thumbnail API: right while no addon pack shifted drawables since the capture
        if getCaptureIndex(gender) then
            local template = captureBaseUrl() .. "thumbnails/" .. gender .. "/%s/{id}/{drawable}_{texture}." .. captureFormat
            component, prop = template:format("component"), template:format("prop")
        end
    elseif type(settings.url) == "string" and settings.url ~= "" then
        component, prop = fill(settings.url, gender, "component"), fill(settings.url, gender, "prop")
    end
    if not component then return end

    return {
        component = component,
        prop = prop,
        perTexture = settings.source == CAPTURE and Config.Thumbnails.capture.perTexture == true or settings.perTexture == true,
    }
end
