-- Defaults for the settings added to shared/config.lua since v5.7.0. A config file from an older version keeps working:
-- every missing setting gets the value shipped in shared/config.lua, and settings the config file has are never changed.
-- Loaded right after shared/config.lua. Do not edit: change shared/config.lua instead.

local defaults = {
    PurchaseRequiresStore = true,
    UI = "default",
    EnableOrbitCamera = true,
    EnableRandomize = true,
    RandomOutfit = { enabled = false, components = { 4, 6, 8, 11 }, props = { 0, 1 }, propChance = 0.35 },
    FaceImportExport = false,
    CameraLight = false,
    CameraPoses = false,
    CameraTurnPed = false,
    CameraEaseDuration = 0,
    Thumbnails = {
        enabled = false,
        source = "url",
        url = "https://cfx-nui-{resource}/thumbnails/{gender}/{type}/{id}/{drawable}_{texture}.webp",
        perTexture = false,
    },
    MaxOutfits = 100,
    OutfitsInEditor = false,
    StarterOutfits = { enabled = false, command = "starteroutfits", adminGroup = "group.admin" },
    OutfitsIncludeHairAndMakeup = false,
    OutfitHeadOverlays = { "beard", "eyebrows", "chestHair", "makeUp", "blush", "lipstick" },
    OutfitSharing = { enabled = true, distance = 8.0, timeout = 60, cooldown = 30 },
    OutfitMenuIconColors = { shop = "#4dabf7", change = "#69db7c", update = "#ffd43b", save = "#69db7c", rename = "#a5d8ff", share = "#da77f2", code = "#74c0fc", import = "#74c0fc", pack = "#ffa94d", delete = "#ff6b6b", work = "#4dabf7", civilian = "#adb5bd" },
    Inventory = "auto",
    OutfitBag = { enabled = false, item = "outfit_bag", outfitItem = false },
    ClothingItems = {
        enabled = false,
        item = "illenium_clothing",
        ownExistingClothes = true,
        grantOnCreation = false,
        command = "clothing",
        prices = {
            components = { [1] = 20, [4] = 40, [5] = 30, [6] = 40, [7] = 25, [8] = 25, [9] = 50, [10] = 15, [11] = 60 },
            props = { [0] = 30, [1] = 30, [2] = 20, [6] = 45, [7] = 35 }
        },
        freePieces = {
            mp_m_freemode_01 = { components = { [1] = { 0 }, [3] = true, [4] = { 0, 61 }, [5] = { 0 }, [6] = { 0, 34 }, [7] = { 0 }, [8] = { 0, 15 }, [9] = { 0 }, [10] = { 0 }, [11] = { 0, 15 } }, props = {} },
            mp_f_freemode_01 = { components = { [1] = { 0 }, [3] = true, [4] = { 0, 15 }, [5] = { 0 }, [6] = { 0, 35 }, [7] = { 0 }, [8] = { 0, 14 }, [9] = { 0 }, [10] = { 0 }, [11] = { 0, 15 } }, props = {} }
        }
    },
    PedMenuEditWindow = 600,
    OxManagementResource = "illenium-jobs",
    EnablePedsInClothingShops = false,
    AutoArms = true,
    AutoArmsOverrides = { male = {}, female = {} },
    ClothingGroups = {},
    Discord = {
        provider = "auto",
        guildId = "",
        botToken = GetConvar("illenium-appearance:discordToken", ""),
        refreshMinutes = 10,
    },
}

-- Settings tables whose own keys are filled one by one (a config that has the table but misses a newer key). Their
-- list and map values (components, prices, freePieces, ...) are never merged: the owner's list replaces the default.
local settingsTables = {
    RandomOutfit = true,
    Thumbnails = true,
    StarterOutfits = true,
    OutfitSharing = true,
    OutfitMenuIconColors = true,
    OutfitBag = true,
    ClothingItems = true,
    AutoArmsOverrides = true,
    Discord = true,
}

for key, value in pairs(defaults) do
    local current = Config[key]
    if current == nil then
        Config[key] = value
    elseif settingsTables[key] and type(current) == "table" then
        for field, fieldValue in pairs(value) do
            if current[field] == nil then
                current[field] = fieldValue
            end
        end
    end
end
