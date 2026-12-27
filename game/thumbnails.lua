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

-- Captured images (source "capture"). This resource ships no images (its thumbnails/ folder stays on the server): they
-- come from the media host (publish mode "http": the server sends the published URLs with the capture manifest) or from
-- the companion resource (Thumbnails.COMPANION, with its own manifest.json) while it is started. A published image wins.
-- Neither: no images, the UI shows numbers.
local CAPTURE = "capture"
local published -- { urls = Thumbnails.PackUrls, indexes = { [gender] = Thumbnails.Index } } from the server
local companion -- { indexes, format } | false without a readable manifest; nil = not read yet
local warnedNoImages = false

local function indexManifest(manifest)
    return { male = Thumbnails.Index(manifest, "male"), female = Thumbnails.Index(manifest, "female") }
end

local function getCompanion()
    if GetResourceState(Thumbnails.COMPANION) ~= "started" then
        companion = nil -- Read again when it is started (again), maybe with new images
        return
    end
    if companion == nil then
        local manifest = Thumbnails.Decode(LoadResourceFile(Thumbnails.COMPANION, Thumbnails.COMPANION_MANIFEST))
        companion = manifest and { indexes = indexManifest(manifest), format = manifest.format } or false
    end
    return companion or nil
end

local function companionBaseUrl()
    return ("https://cfx-nui-%s/"):format(Thumbnails.COMPANION)
end

---Whether captured images can be shown (feature thumbnailApi, game/ui.lua): without any the UI starts in numbers mode
function client.hasCapturedThumbnails()
    if published or getCompanion() then
        return true
    end
    if not warnedNoImages then
        warnedNoImages = true
        print(("^3[illenium-appearance] Config.Thumbnails.source is \"capture\" but there are no images to show: publish them to a media host (Config.Thumbnails.publish) or run \"%s companion\" in the server console and start %s.^0"):format(tostring(Config.Thumbnails.capture.command), Thumbnails.COMPANION))
    end
    return false
end

-- Published images: asked for once; the server answers only when it publishes, and again after every publish batch
if Config.Thumbnails.enabled and Config.Thumbnails.source == CAPTURE then
    RegisterNetEvent("illenium-appearance:client:thumbnailUrls", function(urls, manifestText)
        local manifest = urls and Thumbnails.Decode(manifestText)
        published = manifest and { urls = urls, indexes = indexManifest(manifest) } or nil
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
    local served = getCompanion()
    if not gender or not (published or served) then
        return
    end
    local collection, localIndex
    if kind ~= "overlay" then
        collection, localIndex = client.getCollectionData(ped, id, drawable, kind == "prop")
    end
    local function find(indexes)
        local entry = Thumbnails.Find(indexes[gender], kind, id, drawable, collection, localIndex)
        return entry, entry and Thumbnails.Texture(entry, texture or 0)
    end
    if published then
        local entry, shown = find(published.indexes)
        local url = shown and Thumbnails.PublishedUrl(published.urls, gender, kind, id, entry.drawable, shown)
        if url then
            return url, entry
        end
    end
    if served then
        local entry, shown = find(served.indexes)
        if shown then
            return companionBaseUrl() .. Thumbnails.CompanionPath(gender, kind, id, entry.drawable, shown, served.format), entry
        end
    end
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
        -- Template for UIs without the thumbnail API: right while no addon pack shifted drawables since the capture.
        -- Published images have none (UIs with the API ask for each URL)
        local served = getCompanion()
        if served then
            local template = companionBaseUrl() .. gender .. "/%s/{id}/{drawable}_{texture}." .. (served.format or "png")
            component, prop = template:format("component"), template:format("prop")
        end
    elseif type(settings.url) == "string" and settings.url ~= "" then
        -- A template on a resource that is not started (the companion by default) would only show broken images
        local template = fill(settings.url, gender, "component")
        local host = template:match("^https?://cfx%-nui%-([^/]+)/")
        if not host or GetResourceState(host) == "started" then
            component, prop = template, fill(settings.url, gender, "prop")
        end
    end
    if not component then return end

    return {
        component = component,
        prop = prop,
        perTexture = settings.source == CAPTURE and Config.Thumbnails.capture.perTexture == true or settings.perTexture == true,
    }
end
