Config = {}

Config.Debug = false

Config.ClothingCost = 100
Config.BarberCost = 100
Config.TattooCost = 100
Config.SurgeonCost = 100
-- A store can override its type's price with `cost = <amount>` in Config.Stores below
Config.PurchaseRequiresStore = true -- Refuse shop purchases unless the player is at a Config.Stores store of that type (OneSync only); disable if other resources open the shops elsewhere

Config.ChargePerTattoo = true -- Charge players per tattoo. Config.TattooCost will become the cost of 1 tattoo. The cost can be overridden by adding `cost` key in shared/tattoos.lua for specific tattoos

-- Only set this to true if you're using rcore_tattoos
Config.RCoreTattoosCompatibility = false

Config.AsynchronousLoading = false -- Change this to false if you want the NUI data to load before displaying the appearance UI

Config.UI = "default" -- UI variant for the whole server (a folder in web/dist): "default", or "classic" for the look of 6.x; the replicated convar `setr illenium-appearance:ui <variant>` overrides it
Config.EnableOrbitCamera = true -- Drag / scroll the empty screen area to orbit and zoom the camera (when the UI variant supports it)
Config.EnableRandomize = true -- "Randomize appearance" button for new characters and the ped menu (when the UI variant supports it)
Config.RandomOutfit = { enabled = false, components = { 4, 6, 8, 11 }, props = { 0, 1 }, propChance = 0.35 } -- "Random outfit" button: random legs, shoes, undershirt and top, and each prop with `propChance`; only sections open in the menu (when the UI variant supports it)
Config.FaceImportExport = false -- Face code export / import (copy a face as text, paste it back) wherever the face is editable: creation, surgeon, ped menu (when the UI variant supports it)
Config.CameraLight = false -- Soft key light on the ped while the menu is open (helps in dark shops and at night); the UI may offer a toggle
Config.CameraPoses = false -- Pose selector in the menu: idle, arms out, hands up (when the UI variant supports it)
Config.EditorController = true -- The menu works with a controller: d-pad and shoulder buttons choose, A wears, Start pays, B leaves, the right stick turns the camera
Config.CameraTurnPed = false -- Dragging with the right mouse button turns the ped instead of orbiting the camera (needs EnableOrbitCamera and UI support)
Config.CameraEaseDuration = 0 -- ms; eases from the gameplay camera into the menu camera and back (e.g. 600), 0 = cut
Config.Thumbnails = { -- Clothing images in the menu (when the UI variant supports it); see the README "Clothing thumbnails"
    enabled = false,
    source = "url", -- "url": the url template below; "capture": images taken in game with /appearancethumbs (capture below); "uz_AutoShot": images captured by the uz_AutoShot resource
    -- {resource} = this resource, {gender} = male/female, {type} = component/prop, {id} = slot id, {drawable}, {texture},
    -- {textureSuffix} = "" for texture 0 else "_<texture>". Default: images in the illenium-appearance-thumbnails resource
    -- (README "Clothing thumbnails"; a cfx-nui template whose resource is not started shows no images)
    url = "https://cfx-nui-illenium-appearance-thumbnails/{gender}/{type}/{id}/{drawable}_{texture}.webp",
    perTexture = false, -- Images exist for every texture; false = every texture shows the texture 0 image
    capture = { -- In-game capture studio (README "Clothing thumbnails", docs/capture-studio.md): needs screenshot-basic and the ace command.<command>
        command = "appearancethumbs",
        size = 256, -- Output: size x size PNG with a transparent background, in thumbnails/ plus thumbnails/manifest.json (server only, never sent to players)
        perTexture = false, -- Capture every texture of every drawable, not only texture 0
        keyColor = { 0, 177, 64 }, -- Backdrop colour drawn behind the ped (removed from hair / overlay shots)
        routingBucket = 9000, -- Private routing bucket during the session (no other players or traffic); false keeps the player's
        maxPerSession = 20000, -- Shots one session may write
        -- Garments are cut out by difference matting: a frame without the piece against a frame with it. threshold: channel
        -- difference that counts as the garment; open: px of specks and halos removed; feather: px of soft edge; minArea: a
        -- piece covering at most this share of its slot's canvas counts as empty (shot again once after a longer wait, then
        -- recorded without an image: the UI shows its number); minExtent: a piece spanning less than this share of its slot's
        -- canvas (badges, pins) is enlarged to it (the manifest notes the scale)
        matte = { threshold = 24, open = 1, feather = 1, minArea = 0.002, minExtent = 0.4 },
        -- A piece reaching the frame's border (long coats) is shot again with the camera `factor` times farther away, up to
        -- `steps` times; its image keeps the slot's scale where it fits (the manifest notes a smaller scale)
        reframe = { factor = 1.35, steps = 3 },
        -- Pose of the stand-in, frozen at `time` (0-1) so every frame of a slot is identical outside the piece
        pose = { dict = "mp_sleep", anim = "bind_pose_180", time = 0.0 },
        rebaselineEvery = 40, -- Pieces after which the slot's frame without a piece is taken again (absorbs any drift)
        body = "hidden", -- Stand-in for garments: "hidden" (no body meshes, the inside of a garment shows) or "skin" (light-skinned body)
        skinTone = 0, -- Head blend skin of the stand-in where skin shows (hair / overlay shots, body = "skin"): pick a light one
        -- Pieces worn on the head (hats, glasses, ears, masks) are shot once more with only the stand-in's skin (head blend
        -- skin) and eye colour changed: what differs between the two frames by more than `threshold` is face, eyes or the
        -- shadow of the piece on the face, and is cut from the image. Pick a skin far from skinTone. false: off
        skinKey = { skin = 15, eyeColor = 21, threshold = 12 },
        topArms = "none", -- Tops: "none" (no arms; sleeves show their inside) or "forced" (with the game's arms for the top)
        headCollection = false, -- Addon collection whose head drawable 0 is empty (docs/capture-studio.md): hides the head too
        overlays = true, -- Also photograph hair styles and barber overlays on the head (for barber / creator grids)
        -- Frames are posted over HTTP (screenshot-basic), never over the game connection. false: the client posts to
        -- http://<the server it is connected to>/<resource>/thumbs/upload, which needs the server's HTTP port (the game
        -- port) reachable from the admin's PC. Behind a proxy set the full URL, e.g. "https://<web_baseUrl>/illenium-appearance/thumbs/upload"
        uploadUrl = false,
        -- Slots left out of broad scopes (all, missing, male, female); `/appearancethumbs component:10` still captures one.
        -- Decals are applied by jobs, not worn as items
        skip = { "component:10" },
        pieceTimeout = 15, -- Seconds a frame may take to upload before it counts as failed ("timeout") and the run moves on
        uploadsInFlight = 2, -- Frames uploading at once (1-4)
        maxUploadMB = 48, -- Largest frame accepted (a 3840x1600 PNG is about 5-15 MB)
    },
    studio = { -- Capture studio panel (docs/capture-studio.md): /command opens it for staff (ace command.<command>)
        command = "appearancestudio",
        -- Arms step: tops without GTA's forced-component data are tried with these arms drawables per gender (false: the bare
        -- shapes the glove step found, else 0-15); fits whose confidence reaches armsAccept are saved, others go to review
        armsCandidates = false,
        armsAccept = 0.6,
        -- Gloves step: drawables whose grouping confidence is below glovesReviewBelow go to review; glovesStyleDistance: how
        -- different two gloves of one style may look (colour, coverage, height)
        glovesReviewBelow = 0.6,
        glovesStyleDistance = 0.12,
        -- Where a character found at the studio spot after a crash goes when its last position before the run is unknown
        safeSpawn = { x = 195.17, y = -933.77, z = 30.69, heading = 144.0 },
    },
    -- Where captured images are served from (README "Clothing thumbnails", docs/capture-studio.md); this resource never
    -- ships them. "resource": only through the opt-in illenium-appearance-thumbnails resource (`appearancethumbs
    -- companion` in the server console writes it, then ensure it). "http": the server also uploads every captured image to a media host (never
    -- the clients: the key stays on the server), records its URL in data/thumbnails.json and the menu, the studio and item
    -- images load it from there; images captured before are uploaded with `/appearancethumbs publish` or the studio's Results.
    -- Server convars override mode, preset and url when set (server.cfg, `set` only, read at start), e.g.
    --   set illenium-appearance:thumbnailsPublish http
    --   set illenium-appearance:thumbnailsPreset darkroom
    --   set illenium-appearance:thumbnailsUrl "https://media.example.com/v1/files"
    publish = {
        mode = "resource",
        preset = "darkroom", -- Fills the fields below left nil: "darkroom", "fivemanage" or false (set them all)
        -- Upload endpoint (Darkroom: "<server.publicUrl>/v1/files"); the fivemanage preset has its own
        -- url = "https://media.example.com/v1/files",
        -- Server convar holding the key, set in server.cfg with `set` (never `setr` / `sets`, never in a config file):
        --   set illenium-appearance:thumbnailsKey "<key>"
        -- false: the host needs no key
        authConvar = "illenium-appearance:thumbnailsKey",
        keepLocal = true, -- false: a published image is removed from thumbnails/ (undershirts stay: the layering step reads them)
        -- From the preset unless set here: method ("POST"), authHeader ("Authorization"), authPrefix ("Bearer " for
        -- darkroom), fileField ("file"), fileName ("{drawable}_{texture}.png"), fields (extra form fields, e.g.
        -- { path = "clothing/{gender}/{kind}/{id}" }), responseUrl (dotted path of the public URL in the JSON answer:
        -- "url" for darkroom, "data.url" for fivemanage). Templates: {gender} {kind} {id} {drawable} {texture}
        concurrency = 4, -- Uploads at once (1-8)
        retries = 3, -- Further attempts after a 5xx, 408, 429, timeout or network error (1 s, 2 s, 4 s, ... apart)
        timeout = 30, -- Seconds per upload
    },
}
-- Crash-safe editors: the look being edited is kept on the player's PC (resource KVP) every `interval` seconds and offered
-- back when the same character opens that editor again after a crash or disconnect (drafts older than maxAge are dropped)
Config.CreatorDrafts = { enabled = true, menus = { creation = true, clothing = false, barber = false, surgeon = false, tattoo = false }, interval = 5, maxAge = 86400 }

-- Staff mode in the clothing stores: whoever has the ace chooses there which pieces the store sells (data/stock.json) and
-- which arms belong to a top (data/autoarms.json). `add_ace group.admin command allow` already covers the default ace
Config.StaffMode = { enabled = true, ace = "command.appearancestaff" }

Config.UseTarget = false

-- Who draws the menus and dialogs, notices, key hints and progress bars of this resource: "illenium" (its own page, in
-- the look of shared/theme.lua; hints, notices and progress: that of illenium-framework where it runs, with its E prompts
-- at the stores and rooms) or "ox_lib"
Config.Interface = { menus = "illenium", notices = "illenium", hints = "illenium", progress = "illenium" }

Config.TextUIOptions = {
    position = "left-center"
}

Config.NotifyOptions = {
    position = "top-right"
}

Config.OutfitCodeLength = 10
Config.MaxOutfits = 100 -- Maximum number of saved outfits per character
Config.OutfitsInEditor = GetConvar("illenium-appearance:outfitsInEditor", "false") == "true" -- true, or `setr illenium-appearance:outfitsInEditor true` in server.cfg. Saved and job / gang outfits listed inside the clothing editor: wear one, save or overwrite one with the current look (when the UI variant supports it). Outfit and clothing rooms then open in the editor too instead of a menu
Config.OutfitFigures = { enabled = true, count = 4 } -- Inside the editor's outfits, up to `count` (6 at most) figures beside the character wear the outfits next to the chosen one; only the player sees them. Lower it if small interiors get crowded
Config.StarterOutfits = { enabled = false, command = "starteroutfits", adminGroup = "group.admin" } -- Outfits offered during character creation; members of `adminGroup` (ace principal) curate them in-game with /`command` from their current look. Needs sql/starter_outfits.sql
Config.OutfitsIncludeHairAndMakeup = false -- Saved player outfits also store hair and the head overlays below (freemode peds only); outfits saved without them keep the current hair / makeup
Config.OutfitHeadOverlays = { "beard", "eyebrows", "chestHair", "makeUp", "blush", "lipstick" } -- Head overlays saved with outfits when OutfitsIncludeHairAndMakeup is on (skin traits like ageing or blemishes are left out)
Config.OutfitSharing = { enabled = true, distance = 8.0, timeout = 60, cooldown = 30 } -- Share a saved outfit with a player within `distance` metres, who has `timeout` seconds to accept; after a decline or expiry the same sender waits `cooldown` seconds before offering that player another outfit
Config.OutfitMenuIconColors = { shop = "#4dabf7", change = "#69db7c", update = "#ffd43b", save = "#69db7c", rename = "#a5d8ff", share = "#da77f2", code = "#74c0fc", import = "#74c0fc", pack = "#ffa94d", delete = "#ff6b6b", work = "#4dabf7", civilian = "#adb5bd" } -- Icon colours of the outfit menus (any CSS colour); false uses the menu's default colour

Config.Inventory = "auto" -- Inventory used for items: "auto" (first one running), "ox_inventory", "qb-inventory", "qs-inventory", "core_inventory", "codem-inventory" or "esx_inventory" (outfit bag only: no item metadata)
Config.OutfitBag = { enabled = false, item = "outfit_bag", outfitItem = false } -- Using `item` opens the outfit menu; `outfitItem` (e.g. "packed_outfit", false = off) holds one saved outfit in its metadata and puts it on when used. Item definitions: README "Outfit bag"
-- Clothing as inventory items (README "Clothing items"; needs sql/player_worn_clothing.sql): shops sell each piece as an item, using an item wears it, outfits and saves outside creation / the ped menu only keep owned or free pieces
Config.ClothingItems = {
    enabled = false,
    item = "illenium_clothing", -- The one item every piece uses; its metadata (written by the server) says which piece it is. Not "clothing": ox_inventory and some recipes ship their own "clothing" item
    ownExistingClothes = true, -- A character seen for the first time with this on owns what it wears (enabling it takes nothing away)
    grantOnCreation = false, -- Pieces picked in character creation are owned items; false: they are worn but lost once replaced (free pieces excepted)
    command = "clothing", -- Command opening the menu to take off worn pieces and open the wardrobe; false = none
    animations = true, -- Short put-on / take-off animations when a piece is worn from or taken off into the inventory
    itemImages = true, -- Items show the captured garment image (metadata.imageurl, Config.Thumbnails capture); pieces without one keep the item's icon
    outfitItem = false, -- e.g. "illenium_outfit": "pack worn clothes" in the clothing menu bundles every owned worn piece into one item; using it unpacks and wears them. false = off
    -- Taking owned worn pieces off another player who is dead, cuffed or has hands up (README "Clothing items"). victimStates: player state
    -- bag keys of the victim, any truthy one allows it; canSteal(thief, victim) (server, optional) replaces that check
    stealing = { enabled = false, distance = 2.0, duration = 5000, components = { 1, 5, 6, 7, 9, 11 }, props = { 0, 1, 2, 6, 7 }, victimStates = { "isDead", "dead", "isHandcuffed", "handcuffed", "isCuffed", "cuffed", "handsUp", "handsup" } },
    -- Wear and tear: owned pieces lose condition while worn (`perHour` points of 100 per hour played); at 0 they are worn out
    -- (label marked) and with destroyWornOut they are thrown away instead of going back to the inventory when taken off
    wear = { enabled = false, perHour = 2, interval = 10, destroyWornOut = false },
    freePieces = { -- Per model, pieces that never need an item: [id] = true (whole slot) or drawables (any texture); the last one is what taking a piece off puts on. Props: -1 (none) is always free. Models not listed have no clothing items
        mp_m_freemode_01 = { components = { [1] = { 0 }, [3] = true, [4] = { 0, 61 }, [5] = { 0 }, [6] = { 0, 34 }, [7] = { 0 }, [8] = { 0, 15 }, [9] = { 0 }, [10] = { 0 }, [11] = { 0, 15 } }, props = {} },
        mp_f_freemode_01 = { components = { [1] = { 0 }, [3] = true, [4] = { 0, 15 }, [5] = { 0 }, [6] = { 0, 35 }, [7] = { 0 }, [8] = { 0, 14 }, [9] = { 0 }, [10] = { 0 }, [11] = { 0, 15 } }, props = {} }
    }
}

-- Price of each new clothing piece in clothing shops, charged on top of the store price (README "Clothing prices"). With
-- Config.ClothingItems pieces are always priced (pieces taken from the inventory and free pieces cost nothing); without it
-- only when `perPiece` is on. A store can change them: `prices = { multiplier = 1.5, items = { ... }, slots = { ... } }` in
-- Config.Stores (its own items / slots are absolute, the multiplier applies to these). exports setClothingPrice overrides both.
Config.ClothingPrices = {
    perPiece = false,
    slots = { -- per component / prop id; missing ids cost 0
        components = { [1] = 20, [4] = 40, [5] = 30, [6] = 40, [7] = 25, [8] = 25, [9] = 50, [10] = 15, [11] = 60 },
        props = { [0] = 30, [1] = 30, [2] = 20, [6] = 45, [7] = 35 }
    },
    items = { -- First matching rule wins. drawables / textures: ids or { first, last }; with collection = "name" drawables are indices inside that collection
        -- { component = 11, gender = "male", drawables = { { 300, 350 } }, price = 250 },
        -- { prop = 0, collection = "my_hats", drawables = { 0, 4 }, price = 120 },
    },
}
Config.ShopPayment = { accounts = { "cash" } } -- Accounts the shops may charge ("cash", "bank"); the first is the default, the UI may offer the others

-- Job / gang outfits handed out as items (README "Issued outfits"; needs an inventory with item metadata). Clothing rooms
-- offer "take as item"; only the character it was issued to, while still in the group at an allowed grade, can put it on.
Config.IssuedOutfits = {
    enabled = false,
    item = "illenium_uniform",
    locked = true, -- ox_inventory: the item cannot leave its holder's inventory (give, drop, stashes, trunks)
    removeOnLeave = true, -- Taken away when the holder leaves the group or falls below the outfit's grades (checked on login, job change and use)
    max = 3, -- Issued items one character may hold
}

-- Gloves follow the arms (README "Auto arms and gloves"): GTA has one arms drawable per glove style and arm shape. With
-- Config.AutoArms, a new top switches to the same glove style for the top's arm shape. Per gender, a list of glove styles,
-- each mapping the bare arms drawable (what AutoArms picks for a top) to the gloved one.
Config.GloveArms = {
    male = {
        -- Shape only, the numbers are placeholders: find your build's / packs' drawables with the capture studio images of component 3
        -- { name = "Leather gloves", arms = { [0] = 100, [1] = 101, [2] = 102, [4] = 103 } },
    },
    female = {},
}

-- Tops and undershirts as separate pieces (README "Clothing as items"): what shows of the undershirt follows the top. The
-- capture studio's layering step finds out per top (data/layering.json): a closed top hides the undershirt (it stays worn
-- and shows again when the top comes off), an open top shows it; tops it does not know behave as open.
Config.Layering = {
    enabled = true,
    none = { male = 15, female = 14 }, -- The undershirt drawable that shows nothing
    -- Under an open top without an undershirt: { drawable, texture } per gender, or false for none
    defaultUndershirt = { male = false, female = false },
    -- An undershirt that clips through an open top: "swap" for the nearest one of its family that does not, else not shown;
    -- "refuse": not shown, with a message
    onClip = "swap",
    -- Undershirt families for the clipping test and the swap: the capture studio groups the captured undershirts by cut
    -- (data/layering.json, familyIou: how much two silhouettes must overlap); a gender listed here uses this list instead,
    -- e.g. { { name = "T-shirts", drawables = { 0, 1, 2 } } }
    families = { male = {}, female = {} },
    familyIou = 0.85,
    -- Capture studio layering step: two undershirts of contrasting colour put under every top (nothing of them shows under a
    -- closed top). The studio picks a dark and a light one of the fullest family from the captured undershirt images; these
    -- are used only without them. closedBelow: the share of the top's area that may still change for a closed top;
    -- clipAbove: the share of undershirt pixels through the fabric that makes a pair clip; accept: the confidence a result
    -- needs to be saved without review
    probes = { male = { { drawable = 0, texture = 0 }, { drawable = 0, texture = 1 } }, female = { { drawable = 0, texture = 0 }, { drawable = 0, texture = 1 } } },
    closedBelow = 0.01,
    clipAbove = 0.005,
    accept = 0.6,
}

Config.UseRadialMenu = false
Config.UseOxRadial = false -- Set to true to use ox_lib radial menu, both this and UseRadialMenu must be true 

Config.EnablePedsForShops = true
Config.EnablePedsForClothingRooms = true
Config.EnablePedsForPlayerOutfitRooms = true

Config.EnablePedMenu = true
Config.PedMenuGroup = "group.admin" -- On ESX the ped menu is also available as /skin unless esx_skin is running
Config.PedMenuEditWindow = 600 -- Seconds after /pedmenu (or /skin) in which the target's next save may change more than clothes (model, face, hair, tattoos)

Config.EnablePedsInClothingShops = false -- Lets players pick a ped model in clothing shops (the ped list still follows the peds config / permissions)

Config.EnableJobOutfitsCommand = false -- Enables /joboutfits and /gangoutfits commands

Config.ShowNearestShopOnly = false
Config.HideRadar = false -- Hides the minimap while the appearance menu is open
Config.NearestShopBlipUpdateDelay = 10000

Config.InvincibleDuringCustomization = true

Config.PreventTrackerRemoval = true -- Disables "Scarf and Chains" section if the player has tracker
Config.TrackerClothingOptions = {
    drawable = 13,
    texture = 0
}

Config.NewCharacterSections = {
    Ped = true,
    HeadBlend = true,
    FaceFeatures = true,
    HeadOverlays = true,
    Components = true,
    Props = true,
    Tattoos = true
}

Config.GenderBasedOnPed = true

Config.AlwaysKeepProps = false

Config.PersistUniforms = false -- Keeps Job / Gang Outfits on player reconnects / logout
Config.OnDutyOnlyClothingRooms = false -- Set to `true` to make the clothing rooms accessible only to players who are On Duty

Config.BossManagedOutfits = false -- Allows Job / Gang bosses to manage their own job / gang outfits
-- ox_core: the resource whose boss menu gets the outfit management item (exports AddBossMenuItem, AddGangMenuItem,
-- RemoveBossMenuItem, RemoveGangMenuItem, OpenBossMenu, as in qbx_management). Without it, bosses use /bossmanagedoutfits
Config.OxManagementResource = "illenium-jobs"

Config.ReloadSkinCooldown = 5000

Config.AutomaticFade = false -- Enables automatic fading and hides the Fade section from Hair

Config.DisableComponents = {
    Masks = false,
    UpperBody = false,
    LowerBody = false,
    Bags = false,
    Shoes = false,
    ScarfAndChains = false,
    BodyArmor = false,
    Shirts = false,
    Decals = false,
    Jackets = false
}

Config.DisableProps = {
    Hats = false,
    Glasses = false,
    Ear = false,
    Watches = false,
    Bracelets = false
}

Config.AutoArms = true -- Picking a jacket / top in the menu also switches the arms (Upper Body) to the ones GTA uses for it, preventing the "torso bug". Uses the game's own data for base game / DLC tops; addon tops need Config.AutoArmsOverrides

Config.AutoArmsOverrides = { -- [jacket drawable] = arms drawable, or { drawable = arms drawable, texture = arms texture }; takes priority over the game's data
    male = {
        -- [400] = 4,
    },
    female = {
        -- [420] = { drawable = 3, texture = 0 },
    }
}

-- Extra menu sections that step only through a set of drawables of one component or prop (freemode peds only, blacklists / whitelists still apply)
-- component = 1, 3-11 or prop = 0, 1, 2, 6, 7. drawables apply to both genders; male / female replace them for that gender
-- Entries are drawable ids or { first, last } ranges. With collection = "name" they are indices inside that clothing collection, which stay valid when addon packs shift drawable ids (needs a FiveM client with ped collection natives)
Config.ClothingGroups = {
    -- { label = "Police Jackets", component = 11, male = { 55, { 200, 210 } }, female = { 48 } },
    -- { label = "Caps", prop = 0, drawables = { { 2, 10 } } },
}

---@type string[]
Config.Aces = {} -- extra ace permissions to check; aces used in Config.Peds, Config.Blacklist, Config.Whitelist and store lists are collected automatically

-- Discord roles for `discordRoles = { "roleId", ... }` entries in Config.Peds, Config.Blacklist, Config.Whitelist and store lists (looked up on the server only when used)
Config.Discord = {
    provider = "auto", -- "auto" (Badger_Discord_API, then zdiscord when started, then the bot token below), "Badger_Discord_API", "zdiscord", "http" (bot token) or "none"
    guildId = "", -- Discord server id for the bot token lookup; the bot must be a member of it
    botToken = GetConvar("illenium-appearance:discordToken", ""), -- set it in server.cfg with `set` (never `setr`, never write it here: shared files are sent to clients)
    refreshMinutes = 10, -- cached roles older than this are refreshed in the background (also on every join)
}

Config.Blips = {
    ["clothing"] = {
        Show = true,
        Sprite = 366,
        Color = 47,
        Scale = 0.7,
        Name = "Clothing Store",
    },
    ["barber"] = {
        Show = true,
        Sprite = 71,
        Color = 0,
        Scale = 0.7,
        Name = "Barber",
    },
    ["tattoo"] = {
        Show = true,
        Sprite = 75,
        Color = 4,
        Scale = 0.7,
        Name = "Tattoo Shop",
    },
    ["surgeon"] = {
        Show = true,
        Sprite = 102,
        Color = 4,
        Scale = 0.7,
        Name = "Plastic Surgeon",
    }
}

Config.TargetConfig = {
    ["clothing"] = {
        model = "s_f_m_shop_high",
        scenario = "WORLD_HUMAN_STAND_MOBILE",
        icon = "fas fa-tshirt",
        label = "Open Clothing Store",
        distance = 3
    },
    ["barber"] = {
        model = "s_m_m_hairdress_01",
        scenario = "WORLD_HUMAN_STAND_MOBILE",
        icon = "fas fa-scissors",
        label = "Open Barber Shop",
        distance = 3
    },
    ["tattoo"] = {
        model = "u_m_y_tattoo_01",
        scenario = "WORLD_HUMAN_STAND_MOBILE",
        icon = "fas fa-pen",
        label = "Open Tattoo Shop",
        distance = 3
    },
    ["surgeon"] = {
        model = "s_m_m_doctor_01",
        scenario = "WORLD_HUMAN_STAND_MOBILE",
        icon = "fas fa-scalpel",
        label = "Open Surgeon",
        distance = 3
    },
    ["clothingroom"] = {
        model = "mp_g_m_pros_01",
        scenario = "WORLD_HUMAN_STAND_MOBILE",
        icon = "fas fa-sign-in-alt",
        label = "Open Job / Gang Clothes Menu",
        distance = 3
    },
    ["playeroutfitroom"] = {
        model = "mp_g_m_pros_01",
        scenario = "WORLD_HUMAN_STAND_MOBILE",
        icon = "fas fa-sign-in-alt",
        label = "Open Outfits Menu",
        distance = 3
    },
}

Config.Stores = {
    {
        type = "clothing",
        coords = vector4(1693.2, 4828.11, 42.07, 188.66),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false, -- false => uses the size + rotation to create the zone | true => uses points to create the zone
        showBlip = true, -- overrides the blip visibilty configured above for the group
        --cost = 250, -- overrides the price of this store's type (Config.ClothingCost etc.; with ChargePerTattoo the default price per tattoo)
        --prices = { multiplier = 1.25 }, -- clothing stores: per-piece prices of this store (Config.ClothingPrices)
        --targetModel = "s_m_m_doctor_01", -- overrides the target ped configured for the group
        --targetScenario = "" -- overrides the target scenario configure for the group
        --blacklist = { male = { components = { jackets = { { drawables = { 5 } } } } } }, -- extra Config.Blacklist entries for this store only (same shape and gates, every level optional)
        --whitelist = { male = { components = { jackets = { { drawables = { 0, 1 } } } } } }, -- Config.Whitelist entries for this store only; applies on top of the global lists
        points = {
            vector3(1686.9018554688, 4829.8330078125, 42.07),
            vector3(1698.8566894531, 4831.4604492188, 42.07),
            vector3(1700.2448730469, 4817.7734375, 42.07),
            vector3(1688.3682861328, 4816.2954101562, 42.07)
        }
    },
    {
        type = "clothing",
        coords = vector4(-705.5, -149.22, 37.42, 122),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(-719.86212158203, -147.83151245117, 37.42),
            vector3(-709.10491943359, -141.53076171875, 37.42),
            vector3(-699.94342041016, -157.44494628906, 37.42),
            vector3(-710.68774414062, -163.64665222168, 37.42)
        }
    },
    {
        type = "clothing",
        coords = vector4(-1192.61, -768.4, 17.32, 216.6),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(-1206.9552001953, -775.06304931641, 17.32),
            vector3(-1190.6080322266, -764.03198242188, 17.32),
            vector3(-1184.5672607422, -772.16949462891, 17.32),
            vector3(-1199.24609375, -783.07928466797, 17.32)
        }
    },
    {
        type = "clothing",
        coords = vector4(425.91, -801.03, 29.49, 177.79),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(419.55020141602, -798.36547851562, 29.49),
            vector3(431.61773681641, -798.31909179688, 29.49),
            vector3(431.19784545898, -812.07122802734, 29.49),
            vector3(419.140625, -812.03594970703, 29.49)
        }
    },
    {
        type = "clothing",
        coords = vector4(-168.73, -301.41, 39.73, 238.67),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(-160.82145690918, -313.85919189453, 39.73),
            vector3(-172.56513977051, -309.82858276367, 39.73),
            vector3(-166.5775604248, -292.48077392578, 39.73),
            vector3(-154.84906005859, -296.51647949219, 39.73)
        }
    },
    {
        type = "clothing",
        coords = vector4(75.39, -1398.28, 29.38, 6.73),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(81.406135559082, -1400.7791748047, 29.38),
            vector3(69.335029602051, -1400.8251953125, 29.38),
            vector3(69.754981994629, -1387.078125, 29.38),
            vector3(81.500122070312, -1387.3002929688, 29.38)
        }
    },
    {
        type = "clothing",
        coords = vector4(-827.39, -1075.93, 11.33, 294.31),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(-826.26251220703, -1082.6293945312, 11.33),
            vector3(-832.27856445312, -1072.2819824219, 11.33),
            vector3(-820.16442871094, -1065.7727050781, 11.33),
            vector3(-814.08953857422, -1076.1878662109, 11.33)
        }
    },
    {
        type = "clothing",
        coords = vector4(-1445.86, -240.78, 49.82, 36.17),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(-1448.4829101562, -226.39401245117, 49.82),
            vector3(-1439.2475585938, -234.70428466797, 49.82),
            vector3(-1451.5389404297, -248.33193969727, 49.82),
            vector3(-1460.7554931641, -240.02815246582, 49.82)
        }
    },
    {
        type = "clothing",
        coords = vector4(9.22, 6515.74, 31.88, 131.27),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(6.4955291748047, 6522.205078125, 31.88),
            vector3(14.737417221069, 6513.3872070312, 31.88),
            vector3(4.3691010475159, 6504.3452148438, 31.88),
            vector3(-3.5187695026398, 6513.1538085938, 31.88)
        }
    },
    {
        type = "clothing",
        coords = vector4(615.35, 2762.72, 42.09, 170.51),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(612.58312988281, 2747.2814941406, 42.09),
            vector3(612.26214599609, 2767.0520019531, 42.09),
            vector3(622.37548828125, 2767.7614746094, 42.09),
            vector3(623.66833496094, 2749.5180664062, 42.09)
        }
    },
    {
        type = "clothing",
        coords = vector4(1191.61, 2710.91, 38.22, 269.96),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(1188.7923583984, 2704.2021484375, 38.22),
            vector3(1188.7498779297, 2716.2661132812, 38.22),
            vector3(1202.4979248047, 2715.8479003906, 38.22),
            vector3(1202.3558349609, 2703.9294433594, 38.22)
        }
    },
    {
        type = "clothing",
        coords = vector4(-3171.32, 1043.56, 20.86, 334.3),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(-3162.0075683594, 1056.7303466797, 20.86),
            vector3(-3170.8247070312, 1039.0412597656, 20.86),
            vector3(-3180.0979003906, 1043.1201171875, 20.86),
            vector3(-3172.7292480469, 1059.8623046875, 20.86)
        }
    },
    {
        type = "clothing",
        coords = vector4(-1105.52, 2707.79, 19.11, 317.19),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(-1103.3004150391, 2700.8195800781, 19.11),
            vector3(-1111.3771972656, 2709.884765625, 19.11),
            vector3(-1100.8548583984, 2718.638671875, 19.11),
            vector3(-1093.1976318359, 2709.7365722656, 19.11)
        }
    },
    {
        type = "clothing",
        coords = vector4(-1119.24, -1440.6, 5.23, 300.5),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(-1124.5535888672, -1444.5367431641, 5.23),
            vector3(-1118.7023925781, -1441.0450439453, 5.23),
            vector3(-1121.2891845703, -1434.8474121094, 5.23),
            vector3(-1128.4727783203, -1439.8254394531, 5.23)
        }
    },
    {
        type = "clothing",
        coords = vector4(124.82, -224.36, 54.56, 335.41),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(133.60948181152, -210.31390380859, 54.56),
            vector3(125.8349609375, -228.48097229004, 54.56),
            vector3(116.3140335083, -225.02020263672, 54.56),
            vector3(122.56930541992, -207.83396911621, 54.56)
        }
    },
    {
        type = "barber",
        coords = vector4(-814.22, -183.7, 37.57, 116.91),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(-825.06127929688, -182.67497253418, 37.57),
            vector3(-808.82415771484, -179.19134521484, 37.57),
            vector3(-808.55261230469, -184.9720916748, 37.57),
            vector3(-819.77899169922, -191.81831359863, 37.57)
        }
    },
    {
        type = "barber",
        coords = vector4(136.78, -1708.4, 29.29, 144.19),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(132.57008361816, -1710.5053710938, 29.29),
            vector3(138.77899169922, -1702.6778564453, 29.29),
            vector3(142.73052978516, -1705.6853027344, 29.29),
            vector3(135.49719238281, -1712.9750976562, 29.29)
        }
    },
    {
        type = "barber",
        coords = vector4(-1282.57, -1116.84, 6.99, 89.25),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(-1287.4735107422, -1115.4364013672, 6.99),
            vector3(-1277.5638427734, -1115.1229248047, 6.99),
            vector3(-1277.2469482422, -1120.1147460938, 6.99),
            vector3(-1287.4561767578, -1119.2506103516, 6.99)
        }
    },
    {
        type = "barber",
        coords = vector4(1931.41, 3729.73, 32.84, 212.08),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(1932.4931640625, 3725.3374023438, 32.84),
            vector3(1927.2720947266, 3733.7663574219, 32.84),
            vector3(1931.4379882812, 3736.5327148438, 32.84),
            vector3(1936.0697021484, 3727.2839355469, 32.84)
        }
    },
    {
        type = "barber",
        coords = vector4(1212.8, -472.9, 65.2, 60.94),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(1208.3327636719, -469.84338378906, 65.2),
            vector3(1217.9066162109, -472.40216064453, 65.2),
            vector3(1216.9870605469, -477.00939941406, 65.2),
            vector3(1206.1077880859, -473.83499145508, 65.2)
        }
    },
    {
        type = "barber",
        coords = vector4(-32.9, -152.3, 56.1, 335.22),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(-29.730783462524, -148.67495727539, 56.1),
            vector3(-32.919719696045, -158.04254150391, 56.1),
            vector3(-37.612594604492, -156.62759399414, 56.1),
            vector3(-33.30192565918, -147.31649780273, 56.1)
        }
    },
    {
        type = "barber",
        coords = vector4(-278.1, 6228.5, 30.7, 49.32),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(-280.29818725586, 6232.7265625, 30.7),
            vector3(-273.06427001953, 6225.9692382812, 30.7),
            vector3(-276.25280761719, 6222.4013671875, 30.7),
            vector3(-282.98211669922, 6230.015625, 30.7)
        }
    },
    {
        type = "tattoo",
        coords = vector4(1322.6, -1651.9, 51.2, 42.47),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(1323.9360351562, -1649.2370605469, 51.2),
            vector3(1328.0186767578, -1654.3087158203, 51.2),
            vector3(1322.5780029297, -1657.7045898438, 51.2),
            vector3(1319.2043457031, -1653.0885009766, 51.2)
        }
    },
    {
        type = "tattoo",
        coords = vector4(-1154.01, -1425.31, 4.95, 23.21),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(-1152.7110595703, -1422.8382568359, 4.95),
            vector3(-1149.0043945312, -1428.1975097656, 4.95),
            vector3(-1154.6730957031, -1431.1898193359, 4.95),
            vector3(-1157.7064208984, -1426.3433837891, 4.95)
        }
    },
    {
        type = "tattoo",
        coords = vector4(322.62, 180.34, 103.59, 156.2),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(319.28741455078, 179.9383392334, 103.59),
            vector3(321.537109375, 186.04516601562, 103.59),
            vector3(327.24526977539, 183.12303161621, 103.59),
            vector3(325.01351928711, 177.8542175293, 103.59)
        }
    },
    {
        type = "tattoo",
        coords = vector4(-3169.52, 1074.86, 20.83, 253.29),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(-3169.5861816406, 1072.3740234375, 20.83),
            vector3(-3175.4802246094, 1075.0703125, 20.83),
            vector3(-3172.2041015625, 1080.5860595703, 20.83),
            vector3(-3167.076171875, 1078.0391845703, 20.83)
        }
    },
    {
        type = "tattoo",
        coords = vector4(1864.1, 3747.91, 33.03, 17.23),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(1860.2752685547, 3750.1608886719, 33.03),
            vector3(1866.390625, 3752.8081054688, 33.03),
            vector3(1868.6164550781, 3747.3562011719, 33.03),
            vector3(1863.65234375, 3744.5034179688, 33.03)
        }
    },
    {
        type = "tattoo",
        coords = vector4(-294.24, 6200.12, 31.49, 195.72),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(-289.42239379883, 6198.68359375, 31.49),
            vector3(-294.69515991211, 6194.5366210938, 31.49),
            vector3(-298.23013305664, 6199.2451171875, 31.49),
            vector3(-294.1501159668, 6203.2700195312, 31.49)
        }
    },
    {
        type = "surgeon",
        coords = vector4(298.78, -572.81, 43.26, 114.27),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(298.84417724609, -572.92205810547, 43.26),
            vector3(296.39556884766, -575.65942382812, 43.26),
            vector3(293.56317138672, -572.60675048828, 43.26),
            vector3(296.28656005859, -570.330078125, 43.26)
        }
    }
}


Config.ClothingRooms = {
    {
        job = "police",
        coords = vector4(454.91, -990.89, 30.69, 193.4),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(460.41918945312, -993.11444091797, 30.69),
            vector3(449.39508056641, -993.60614013672, 30.69),
            vector3(449.88696289062, -990.23779296875, 30.69),
            vector3(450.97882080078, -989.71411132812, 30.69),
            vector3(451.0325012207, -987.89904785156, 30.69),
            vector3(453.47863769531, -987.76928710938, 30.69),
            vector3(454.35513305664, -988.46459960938, 30.69),
            vector3(460.4231262207, -987.94573974609, 30.69)
        }
    }
}


Config.PlayerOutfitRooms = {
    -- Sample outfit room config
--[[    {
        job = "police",
        coords = vector4(287.28, -573.41, 43.16, 79.61),
        size = vector3(4, 4, 4),
        rotation = 45,
        usePoly = false,
        points = {
            vector3(284.83, -574.01, 43.16),
            vector3(286.33, -570.03, 43.16),
            vector3(290.33, -571.74, 43.16),
            vector3(289.0, -574.75, 43.16)
        },
        citizenIDs = {
            "BHH65156"
        }
    }]]--
}

Config.Outfits = {
    ["police"] = {
        ["Male"] = {
            {
                name = "Short Sleeve",
                outfitData = {
                    ["pants"] = {item = 24, texture = 0}, -- Pants
                    ["arms"] = {item = 19, texture = 0}, -- Arms
                    ["t-shirt"] = {item = 58, texture = 0}, -- T Shirt
                    ["vest"] = {item = 0, texture = 0}, -- Body Vest
                    ["torso2"] = {item = 55, texture = 0}, -- Jacket
                    ["shoes"] = {item = 51, texture = 0}, -- Shoes
                    ["accessory"] = {item = 0, texture = 0}, -- Neck Accessory
                    ["bag"] = {item = 0, texture = 0}, -- Bag
                    ["hat"] = {item = -1, texture = -1}, -- Hat
                    ["glass"] = {item = 0, texture = 0}, -- Glasses
                    ["mask"] = {item = 0, texture = 0} -- Mask
                },
                grades = {0, 1, 2, 3, 4},
            },
            {
                name = "Trooper Tan",
                outfitData = {
                    ["pants"] = {item = 24, texture = 0}, -- Pants
                    ["arms"] = {item = 20, texture = 0}, -- Arms
                    ["t-shirt"] = {item = 58, texture = 0}, -- T Shirt
                    ["vest"] = {item = 0, texture = 0}, -- Body Vest
                    ["torso2"] = {item = 317, texture = 3}, -- Jacket
                    ["shoes"] = {item = 51, texture = 0}, -- Shoes
                    ["accessory"] = {item = 0, texture = 0}, -- Neck Accessory
                    ["bag"] = {item = 0, texture = 0}, -- Bag
                    ["hat"] = {item = 58, texture = 0}, -- Hat
                    ["glass"] = {item = 0, texture = 0}, -- Glasses
                    ["mask"] = {item = 0, texture = 0} -- Mask
                },
                grades = {0, 1, 2, 3, 4},
            },
            {
                name = "Long Sleeve",
                outfitData = {
                    ["pants"] = {item = 24, texture = 0}, -- Pants
                    ["arms"] = {item = 20, texture = 0}, -- Arms
                    ["t-shirt"] = {item = 58, texture = 0}, -- T Shirt
                    ["vest"] = {item = 0, texture = 0}, -- Body Vest
                    ["torso2"] = {item = 317, texture = 0}, -- Jacket
                    ["shoes"] = {item = 51, texture = 0}, -- Shoes
                    ["accessory"] = {item = 0, texture = 0}, -- Neck Accessory
                    ["bag"] = {item = 0, texture = 0}, -- Bag
                    ["hat"] = {item = -1, texture = -1}, -- Hat
                    ["glass"] = {item = 0, texture = 0}, -- Glasses
                    ["mask"] = {item = 0, texture = 0} -- Mask
                },
                grades = {1, 2, 3, 4},
            },
            {
                name = "Trooper Black",
                outfitData = {
                    ["pants"] = {item = 24, texture = 0}, -- Pants
                    ["arms"] = {item = 20, texture = 0}, -- Arms
                    ["t-shirt"] = {item = 58, texture = 0}, -- T Shirt
                    ["vest"] = {item = 0, texture = 0}, -- Body Vest
                    ["torso2"] = {item = 317, texture = 8}, -- Jacket
                    ["shoes"] = {item = 51, texture = 0}, -- Shoes
                    ["accessory"] = {item = 0, texture = 0}, -- Neck Accessory
                    ["bag"] = {item = 0, texture = 0}, -- Bag
                    ["hat"] = {item = 58, texture = 3}, -- Hat
                    ["glass"] = {item = 0, texture = 0}, -- Glasses
                    ["mask"] = {item = 0, texture = 0} -- Mask
                },
                grades = {2, 3, 4},
            },
            {
                name = "SWAT",
                outfitData = {
                    ["pants"] = {item = 130, texture = 1}, -- Pants
                    ["arms"] = {item = 172, texture = 0}, -- Arms
                    ["t-shirt"] = {item = 15, texture = 0}, -- T Shirt
                    ["vest"] = {item = 15, texture = 2}, -- Body Vest
                    ["torso2"] = {item = 336, texture = 3}, -- Jacket
                    ["shoes"] = {item = 24, texture = 0}, -- Shoes
                    ["accessory"] = {item = 133, texture = 0}, -- Neck Accessory
                    ["hat"] = {item = 150, texture = 0}, -- Hat
                    ["glass"] = {item = 0, texture = 0}, -- Glasses
                    ["mask"] = {item = 52, texture = 0} -- Mask
                },
                grades = {3, 4},
            }
        },
        ["Female"] = {
            {
                name = "Short Sleeve",
                outfitData = {
                    ["pants"] = {item = 133, texture = 0}, -- Pants
                    ["arms"] = {item = 31, texture = 0}, -- Arms
                    ["t-shirt"] = {item = 35, texture = 0}, -- T Shirt
                    ["vest"] = {item = 34, texture = 0}, -- Body Vest
                    ["torso2"] = {item = 48, texture = 0}, -- Jacket
                    ["shoes"] = {item = 52, texture = 0}, -- Shoes
                    ["accessory"] = {item = 0, texture = 0}, -- Neck Accessory
                    ["bag"] = {item = 0, texture = 0}, -- Bag
                    ["hat"] = {item = 0, texture = 0}, -- Hat
                    ["glass"] = {item = 0, texture = 0}, -- Glasses
                    ["mask"] = {item = 0, texture = 0} -- Mask
                },
                grades = {0, 1, 2, 3, 4},
            },
            {
                name = "Trooper Tan",
                outfitData = {
                    ["pants"] = {item = 133, texture = 0}, -- Pants
                    ["arms"] = {item = 31, texture = 0}, -- Arms
                    ["t-shirt"] = {item = 35, texture = 0}, -- T Shirt
                    ["vest"] = {item = 34, texture = 0}, -- Body Vest
                    ["torso2"] = {item = 327, texture = 3}, -- Jacket
                    ["shoes"] = {item = 52, texture = 0}, -- Shoes
                    ["accessory"] = {item = 0, texture = 0}, -- Neck Accessory
                    ["bag"] = {item = 0, texture = 0}, -- Bag
                    ["hat"] = {item = 0, texture = 0}, -- Hat
                    ["glass"] = {item = 0, texture = 0}, -- Glasses
                    ["mask"] = {item = 0, texture = 0} -- Mask
                },
                grades = {0, 1, 2, 3, 4},
            },
            {
                name = "Long Sleeve",
                outfitData = {
                    ["pants"] = {item = 133, texture = 0}, -- Pants
                    ["arms"] = {item = 31, texture = 0}, -- Arms
                    ["t-shirt"] = {item = 35, texture = 0}, -- T Shirt
                    ["vest"] = {item = 34, texture = 0}, -- Body Vest
                    ["torso2"] = {item = 327, texture = 0}, -- Jacket
                    ["shoes"] = {item = 52, texture = 0}, -- Shoes
                    ["accessory"] = {item = 0, texture = 0}, -- Neck Accessory
                    ["bag"] = {item = 0, texture = 0}, -- Bag
                    ["hat"] = {item = 0, texture = 0}, -- Hat
                    ["glass"] = {item = 0, texture = 0}, -- Glasses
                    ["mask"] = {item = 0, texture = 0} -- Mask
                },
                grades = {1, 2, 3, 4},
            },
            {
                name = "Trooper Black",
                outfitData = {
                    ["pants"] = {item = 133, texture = 0}, -- Pants
                    ["arms"] = {item = 31, texture = 0}, -- Arms
                    ["t-shirt"] = {item = 35, texture = 0}, -- T Shirt
                    ["vest"] = {item = 34, texture = 0}, -- Body Vest
                    ["torso2"] = {item = 327, texture = 8}, -- Jacket
                    ["shoes"] = {item = 52, texture = 0}, -- Shoes
                    ["accessory"] = {item = 0, texture = 0}, -- Neck Accessory
                    ["bag"] = {item = 0, texture = 0}, -- Bag
                    ["hat"] = {item = 0, texture = 0}, -- Hat
                    ["glass"] = {item = 0, texture = 0}, -- Glasses
                    ["mask"] = {item = 0, texture = 0} -- Mask
                },
                grades = {2, 3, 4},
            },
            {
                name = "SWAT",
                outfitData = {
                    ["pants"] = {item = 135, texture = 1}, -- Pants
                    ["arms"] = {item = 213, texture = 0}, -- Arms
                    ["t-shirt"] = {item = 0, texture = 0}, -- T Shirt
                    ["vest"] = {item = 17, texture = 2}, -- Body Vest
                    ["torso2"] = {item = 327, texture = 8}, -- Jacket
                    ["shoes"] = {item = 52, texture = 0}, -- Shoes
                    ["accessory"] = {item = 102, texture = 0}, -- Neck Accessory
                    ["bag"] = {item = 0, texture = 0}, -- Bag
                    ["hat"] = {item = 149, texture = 0}, -- Hat
                    ["glass"] = {item = 0, texture = 0}, -- Glasses
                    ["mask"] = {item = 35, texture = 0} -- Mask
                },
                grades = {3, 4},
            }
        }
    },
    ["realestate"] = {
        ["Male"] = {
            {
                -- Outfits
                name = "Worker",
                outfitData = {
                    ["pants"]       = { item = 28, texture = 0},  -- Pants
                    ["arms"]        = { item = 1, texture = 0},  -- Arms
                    ["t-shirt"]     = { item = 31, texture = 0},  -- T Shirt
                    ["vest"]        = { item = 0, texture = 0},  -- Body Vest
                    ["torso2"]      = { item = 294, texture = 0},  -- Jacket
                    ["shoes"]       = { item = 10, texture = 0},  -- Shoes
                    ["accessory"]   = { item = 0, texture = 0},  -- Neck Accessory
                    ["bag"]         = { item = 0, texture = 0},  -- Bag
                    ["hat"]         = { item = 12, texture = -1},  -- Hat
                    ["glass"]       = { item = 0, texture = 0},  -- Glasses
                    ["mask"]        = { item = 0, texture = 0},  -- Mask
                },
                grades = {0, 1, 2, 3, 4},
            }
        },
        ["Female"] = {
            {
                name = "Worker",
                outfitData = {
                    ["pants"]       = { item = 57, texture = 2},  -- Pants
                    ["arms"]        = { item = 0, texture = 0},  -- Arms
                    ["t-shirt"]     = { item = 34, texture = 0},  -- T Shirt
                    ["vest"]        = { item = 0, texture = 0},  -- Body Vest
                    ["torso2"]      = { item = 105, texture = 7},  -- Jacket
                    ["shoes"]       = { item = 8, texture = 5},  -- Shoes
                    ["accessory"]   = { item = 11, texture = 3},  -- Neck Accessory
                    ["bag"]         = { item = 0, texture = 0},  -- Bag
                    ["hat"]         = { item = -1, texture = -1},  -- Hat
                    ["glass"]       = { item = 0, texture = 0},  -- Glasses
                    ["mask"]        = { item = 0, texture = 0},  -- Mask
                },
                grades = {0, 1, 2, 3, 4},
            }
        }
    },
    ["ambulance"] = {
        ["Male"] = {
            {
                name = "T-Shirt",
                outfitData = {
                    ["arms"] = {item = 85, texture = 0}, -- Arms
                    ["t-shirt"] = {item = 129, texture = 0}, -- T-Shirt
                    ["torso2"] = {item = 250, texture = 0}, -- Jackets
                    ["vest"] = {item = 0, texture = 0}, -- Vest
                    ["decals"] = {item = 58, texture = 0}, -- Decals
                    ["accessory"] = {item = 127, texture = 0}, -- Neck
                    ["bag"] = {item = 0, texture = 0}, -- Bag
                    ["pants"] = {item = 96, texture = 0}, -- Pants
                    ["shoes"] = {item = 54, texture = 0}, -- Shoes
                    ["mask"] = {item = 121, texture = 0}, -- Mask
                    ["hat"] = {item = 122, texture = 0}, -- Hat
                    ["glass"] = {item = 0, texture = 0}, -- Glasses
                    ["ear"] = {item = 0, texture = 0} -- Ear accessories
                },
                grades = {0, 1, 2, 3, 4},
            },
            {
                name = "Polo",
                outfitData = {
                    ["arms"] = {item = 90, texture = 0}, -- Arms
                    ["t-shirt"] = {item = 15, texture = 0}, -- T-Shirt
                    ["torso2"] = {item = 249, texture = 0}, -- Jackets
                    ["vest"] = {item = 0, texture = 0}, -- Vest
                    ["decals"] = {item = 57, texture = 0}, -- Decals
                    ["accessory"] = {item = 126, texture = 0}, -- Neck
                    ["bag"] = {item = 0, texture = 0}, -- Bag
                    ["pants"] = {item = 96, texture = 0}, -- Pants
                    ["shoes"] = {item = 54, texture = 0}, -- Shoes
                    ["mask"] = {item = 121, texture = 0}, -- Mask
                    ["hat"] = {item = 122, texture = 0}, -- Hat
                    ["glass"] = {item = 0, texture = 0}, -- Glasses
                    ["ear"] = {item = 0, texture = 0} -- Ear accessories
                },
                grades = {2, 3, 4},
            },
            {
                name = "Doctor",
                outfitData = {
                    ["arms"] = {item = 93, texture = 0}, -- Arms
                    ["t-shirt"] = {item = 32, texture = 3}, -- T-Shirt
                    ["torso2"] = {item = 31, texture = 7}, -- Jackets
                    ["vest"] = {item = 0, texture = 0}, -- Vest
                    ["decals"] = {item = 0, texture = 0}, -- Decals
                    ["accessory"] = {item = 126, texture = 0}, -- Neck
                    ["bag"] = {item = 0, texture = 0}, -- Bag
                    ["pants"] = {item = 28, texture = 0}, -- Pants
                    ["shoes"] = {item = 10, texture = 0}, -- Shoes
                    ["mask"] = {item = 0, texture = 0}, -- Mask
                    ["hat"] = {item = -1, texture = 0}, -- Hat
                    ["glass"] = {item = 0, texture = 0}, -- Glasses
                    ["ear"] = {item = 0, texture = 0} -- Ear accessories
                },
                grades = {3, 4},
            }
        },
        ["Female"] = {
            {
                name = "T-Shirt",
                outfitData = {
                    ["arms"] = {item = 109, texture = 0}, -- Arms
                    ["t-shirt"] = {item = 159, texture = 0}, -- T-Shirt
                    ["torso2"] = {item = 258, texture = 0}, -- Jackets
                    ["vest"] = {item = 0, texture = 0}, -- Vest
                    ["decals"] = {item = 66, texture = 0}, -- Decals
                    ["accessory"] = {item = 97, texture = 0}, -- Neck
                    ["bag"] = {item = 0, texture = 0}, -- Bag
                    ["pants"] = {item = 99, texture = 0}, -- Pants
                    ["shoes"] = {item = 55, texture = 0}, -- Shoes
                    ["mask"] = {item = 121, texture = 0}, -- Mask
                    ["hat"] = {item = 121, texture = 0}, -- Hat
                    ["glass"] = {item = 0, texture = 0}, -- Glasses
                    ["ear"] = {item = 0, texture = 0} -- Ear accessories
                },
                grades = {0, 1, 2, 3, 4},
            },
            {
                name = "Polo",
                outfitData = {
                    ["arms"] = {item = 105, texture = 0}, -- Arms
                    ["t-shirt"] = {item = 13, texture = 0}, -- T-Shirt
                    ["torso2"] = {item = 257, texture = 0}, -- Jackets
                    ["vest"] = {item = 0, texture = 0}, -- Vest
                    ["decals"] = {item = 65, texture = 0}, -- Decals
                    ["accessory"] = {item = 96, texture = 0}, -- Neck
                    ["bag"] = {item = 0, texture = 0}, -- Bag
                    ["pants"] = {item = 99, texture = 0}, -- Pants
                    ["shoes"] = {item = 55, texture = 0}, -- Shoes
                    ["mask"] = {item = 121, texture = 0}, -- Mask
                    ["hat"] = {item = 121, texture = 0}, -- Hat
                    ["glass"] = {item = 0, texture = 0}, -- Glasses
                    ["ear"] = {item = 0, texture = 0} -- Ear accessories
                },
                grades = {2, 3, 4},
            },
            {
                name = "Doctor",
                outfitData = {
                    ["arms"] = {item = 105, texture = 0}, -- Arms
                    ["t-shirt"] = {item = 39, texture = 3}, -- T-Shirt
                    ["torso2"] = {item = 7, texture = 1}, -- Jackets
                    ["vest"] = {item = 0, texture = 0}, -- Vest
                    ["decals"] = {item = 0, texture = 0}, -- Decals
                    ["accessory"] = {item = 96, texture = 0}, -- Neck
                    ["bag"] = {item = 0, texture = 0}, -- Bag
                    ["pants"] = {item = 34, texture = 0}, -- Pants
                    ["shoes"] = {item = 29, texture = 0}, -- Shoes
                    ["mask"] = {item = 0, texture = 0}, -- Mask
                    ["hat"] = {item = -1, texture = 0}, -- Hat
                    ["glass"] = {item = 0, texture = 0}, -- Glasses
                    ["ear"] = {item = 0, texture = 0} -- Ear accessories
                },
                grades = {3, 4},
            }
        }
    }
}

Config.InitialPlayerClothes = {
    Male = {
        Model = "mp_m_freemode_01",
        Components = {
            {
                component_id = 0, -- Face
                drawable = 0,
                texture = 0
            },
            {
                component_id = 1, -- Mask
                drawable = 0,
                texture = 0
            },
            {
                component_id = 2, -- Hair
                drawable = 0,
                texture = 0
            },
            {
                component_id = 3, -- Upper Body
                drawable = 0,
                texture = 0
            },
            {
                component_id = 4, -- Lower Body
                drawable = 0,
                texture = 0
            },
            {
                component_id = 5, -- Bag
                drawable = 0,
                texture = 0
            },
            {
                component_id = 6, -- Shoes
                drawable = 0,
                texture = 0
            },
            {
                component_id = 7, -- Scarf & Chains
                drawable = 0,
                texture = 0
            },
            {
                component_id = 8, -- Shirt
                drawable = 0,
                texture = 0
            },
            {
                component_id = 9, -- Body Armor
                drawable = 0,
                texture = 0
            },
            {
                component_id = 10, -- Decals
                drawable = 0,
                texture = 0
            },
            {
                component_id = 11, -- Jacket
                drawable = 0,
                texture = 0
            }
        },
        Props = {
            {
                prop_id = 0, -- Hat
                drawable = -1,
                texture = -1
            },
            {
                prop_id = 1, -- Glasses
                drawable = -1,
                texture = -1
            },
            {
                prop_id = 2, -- Ear
                drawable = -1,
                texture = -1
            },
            {
                prop_id = 6, -- Watch
                drawable = -1,
                texture = -1
            },
            {
                prop_id = 7, -- Bracelet
                drawable = -1,
                texture = -1
            }
        },
        Hair = {
            color = 0,
            highlight = 0,
            style = 0,
            texture = 0
        }
    },
    Female = {
        Model = "mp_f_freemode_01",
        Components = {
            {
                component_id = 0, -- Face
                drawable = 0,
                texture = 0
            },
            {
                component_id = 1, -- Mask
                drawable = 0,
                texture = 0
            },
            {
                component_id = 2, -- Hair
                drawable = 0,
                texture = 0
            },
            {
                component_id = 3, -- Upper Body
                drawable = 0,
                texture = 0
            },
            {
                component_id = 4, -- Lower Body
                drawable = 0,
                texture = 0
            },
            {
                component_id = 5, -- Bag
                drawable = 0,
                texture = 0
            },
            {
                component_id = 6, -- Shoes
                drawable = 0,
                texture = 0
            },
            {
                component_id = 7, -- Scarf & Chains
                drawable = 0,
                texture = 0
            },
            {
                component_id = 8, -- Shirt
                drawable = 0,
                texture = 0
            },
            {
                component_id = 9, -- Body Armor
                drawable = 0,
                texture = 0
            },
            {
                component_id = 10, -- Decals
                drawable = 0,
                texture = 0
            },
            {
                component_id = 11, -- Jacket
                drawable = 0,
                texture = 0
            }
        },
        Props = {
            {
                prop_id = 0, -- Hat
                drawable = -1,
                texture = -1
            },
            {
                prop_id = 1, -- Glasses
                drawable = -1,
                texture = -1
            },
            {
                prop_id = 2, -- Ear
                drawable = -1,
                texture = -1
            },
            {
                prop_id = 6, -- Watch
                drawable = -1,
                texture = -1
            },
            {
                prop_id = 7, -- Bracelet
                drawable = -1,
                texture = -1
            }
        },
        Hair = {
            color = 0,
            highlight = 0,
            style = 0,
            texture = 0
        }
    }
}
