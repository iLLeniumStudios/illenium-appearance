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

-- `appearanceSettings.thumbnails` for the ped, or nil (feature off, or a ped without an image set: only freemode peds)
function client.getThumbnailSettings(ped)
    if not client.isUIFeatureActive("thumbnails") then return end

    local gender = GENDERS[GetEntityModel(ped)]
    if not gender then return end

    local settings = Config.Thumbnails
    local component, prop
    if settings.source == UZ_AUTOSHOT then
        component, prop = uzAutoShotTemplates(gender)
    elseif type(settings.url) == "string" and settings.url ~= "" then
        component, prop = fill(settings.url, gender, "component"), fill(settings.url, gender, "prop")
    end
    if not component then return end

    return {
        component = component,
        prop = prop,
        perTexture = settings.perTexture == true,
    }
end
