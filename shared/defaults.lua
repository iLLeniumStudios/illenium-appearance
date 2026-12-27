-- Defaults for the settings added to shared/config.lua since v5.7.0. A config file from an older version keeps working:
-- every missing setting gets the value shipped in shared/config.lua, and settings the config file has are never changed.
-- Loaded right after shared/config.lua. Do not edit: change shared/config.lua instead.

local defaults = {
    PurchaseRequiresStore = true,
    UI = "default",
    Interface = { menus = "illenium", notices = "illenium", hints = "illenium", progress = "illenium" },
    EnableOrbitCamera = true,
    EnableRandomize = true,
    RandomOutfit = { enabled = false, components = { 4, 6, 8, 11 }, props = { 0, 1 }, propChance = 0.35 },
    FaceImportExport = false,
    CameraLight = false,
    CameraPoses = false,
    EditorController = true,
    CameraTurnPed = false,
    CameraEaseDuration = 0,
    Thumbnails = {
        enabled = false,
        source = "url",
        url = "https://cfx-nui-illenium-appearance-thumbnails/{gender}/{type}/{id}/{drawable}_{texture}.webp",
        perTexture = false,
        capture = {
            command = "appearancethumbs", size = 256, perTexture = false, keyColor = { 0, 177, 64 }, routingBucket = 9000, maxPerSession = 20000,
            matte = { threshold = 24, open = 1, feather = 1, minArea = 0.002, minExtent = 0.4 }, body = "hidden", skinTone = 0, skinKey = { skin = 15, eyeColor = 21, threshold = 12 }, topArms = "none", headCollection = false, overlays = true,
            reframe = { factor = 1.35, steps = 3 }, pose = { dict = "mp_sleep", anim = "bind_pose_180", time = 0.0 }, rebaselineEvery = 40,
            uploadUrl = false, uploadsInFlight = 2, maxUploadMB = 48, skip = { "component:10" }, pieceTimeout = 15,
        },
        studio = {
            command = "appearancestudio", armsCandidates = false, armsAccept = 0.6, glovesReviewBelow = 0.6, glovesStyleDistance = 0.12,
            safeSpawn = { x = 195.17, y = -933.77, z = 30.69, heading = 144.0 },
        },
    },
    CreatorDrafts = { enabled = true, menus = { creation = true, clothing = false, barber = false, surgeon = false, tattoo = false }, interval = 5, maxAge = 86400 },
    MaxOutfits = 100,
    OutfitsInEditor = false,
    OutfitFigures = { enabled = true, count = 4 },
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
        animations = true,
        itemImages = true,
        outfitItem = false,
        stealing = { enabled = false, distance = 2.0, duration = 5000, components = { 1, 5, 6, 7, 9, 11 }, props = { 0, 1, 2, 6, 7 }, victimStates = { "isDead", "dead", "isHandcuffed", "handcuffed", "isCuffed", "cuffed", "handsUp", "handsup" } },
        wear = { enabled = false, perHour = 2, interval = 10, destroyWornOut = false },
        freePieces = {
            mp_m_freemode_01 = { components = { [1] = { 0 }, [3] = true, [4] = { 0, 61 }, [5] = { 0 }, [6] = { 0, 34 }, [7] = { 0 }, [8] = { 0, 15 }, [9] = { 0 }, [10] = { 0 }, [11] = { 0, 15 } }, props = {} },
            mp_f_freemode_01 = { components = { [1] = { 0 }, [3] = true, [4] = { 0, 15 }, [5] = { 0 }, [6] = { 0, 35 }, [7] = { 0 }, [8] = { 0, 14 }, [9] = { 0 }, [10] = { 0 }, [11] = { 0, 15 } }, props = {} }
        }
    },
    ClothingPrices = {
        perPiece = false,
        slots = {
            components = { [1] = 20, [4] = 40, [5] = 30, [6] = 40, [7] = 25, [8] = 25, [9] = 50, [10] = 15, [11] = 60 },
            props = { [0] = 30, [1] = 30, [2] = 20, [6] = 45, [7] = 35 }
        },
        items = {},
    },
    ShopPayment = { accounts = { "cash" } },
    IssuedOutfits = { enabled = false, item = "illenium_uniform", locked = true, removeOnLeave = true, max = 3 },
    GloveArms = { male = {}, female = {} },
    Layering = {
        enabled = true, none = { male = 15, female = 14 }, defaultUndershirt = { male = false, female = false }, onClip = "swap",
        families = { male = {}, female = {} }, familyIou = 0.85, accept = 0.6, closedBelow = 0.01, clipAbove = 0.005,
        probes = { male = { { drawable = 0, texture = 0 }, { drawable = 0, texture = 1 } }, female = { { drawable = 0, texture = 0 }, { drawable = 0, texture = 1 } } },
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

-- 6.x configs priced pieces in Config.ClothingItems.prices: they become the slot prices of Config.ClothingPrices
if Config.ClothingPrices == nil and type(Config.ClothingItems) == "table" and type(Config.ClothingItems.prices) == "table" then
    defaults.ClothingPrices.slots = Config.ClothingItems.prices
end

-- Settings tables whose own keys are filled one by one (a config that has the table but misses a newer key). Their
-- list and map values (components, prices, freePieces, ...) are never merged: the owner's list replaces the default.
local settingsTables = {
    Interface = true,
    RandomOutfit = true,
    Thumbnails = true,
    Layering = true,
    StarterOutfits = true,
    OutfitSharing = true,
    OutfitMenuIconColors = true,
    OutfitBag = true,
    ClothingItems = true,
    ClothingPrices = true,
    ShopPayment = true,
    IssuedOutfits = true,
    CreatorDrafts = true,
    GloveArms = true,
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

-- Nested settings tables (a 6.0 config has Thumbnails / ClothingItems but not their newer sub-tables' keys)
local nestedTables = { { "Thumbnails", "capture" }, { "Thumbnails", "studio" }, { "ClothingItems", "stealing" }, { "ClothingItems", "wear" }, { "CreatorDrafts", "menus" } }
for _, path in ipairs(nestedTables) do
    local parent, defaultParent = Config[path[1]], defaults[path[1]]
    local current, value = type(parent) == "table" and parent[path[2]], defaultParent[path[2]]
    if type(current) == "table" and current ~= value then
        for field, fieldValue in pairs(value) do
            if current[field] == nil then
                current[field] = fieldValue
            end
        end
    end
end
