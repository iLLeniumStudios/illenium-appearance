-- NUI API 2 (docs/nui-api.md): callbacks the UI rewrite builds on, next to the 6.x contract (game/nui.lua,
-- client/editor.lua). Every callback answers, also when its feature is off (an empty / false answer), so a UI never
-- waits on a missing reply. The server decides prices, ownership and permissions; these only carry intents and data.
local client = client

client.NUI_API_VERSION = 2

local MAX_THUMBNAIL_PAGE = 200
local MAX_PRELOAD_RADIUS = 12
local MAX_NAMES_PAGE = 1000
local OUTFIT_NAME_LENGTH = 50

local function isFeature(name)
    return client.isUIFeatureActive(name)
end

local function getAppearanceUpdate()
    return {
        appearanceSettings = client.getAppearanceSettings(),
        appearanceData = client.getPedAppearance(cache.ped)
    }
end

-- Thumbnails (feature thumbnailApi: Config.Thumbnails.source = "capture")

local function drawableCount(ped, kind, id)
    if kind == "prop" then
        return GetNumberOfPedPropDrawableVariations(ped, id)
    elseif kind == "overlay" then
        return GetPedHeadOverlayNum(id)
    end
    return GetNumberOfPedDrawableVariations(ped, id)
end

-- Clothing slots, hair (component 2) and head overlays (kind "overlay", id = overlay index, drawable = style)
local function isSlot(kind, id)
    return (kind == "component" and (client.componentSlots[id] ~= nil or id == 2)) or (kind == "prop" and client.propSlots[id] ~= nil)
        or (kind == "overlay" and id >= 0 and id <= 12 and math.floor(id) == id)
end

-- Prices of new pieces for a range of drawables (texture 0), priced by the server like the quote; nil outside clothing
-- stores that price per piece
local function getPagePrices(ped, kind, id, from, to)
    local config = client.getConfig()
    if not config or config.shopType ~= "clothing" or not isFeature("cart") or to < from or kind == "overlay" or (kind == "component" and id == 2) then
        return
    end
    local slots = {}
    for drawable = from, to do
        local collection, localIndex, collectionDrawable = client.getCollectionData(ped, id, drawable, kind == "prop")
        slots[#slots + 1] = { drawable = drawable, texture = 0, collection = collection, localIndex = localIndex, collectionDrawable = collectionDrawable }
    end
    local ok, prices = pcall(lib.callback.await, "illenium-appearance:server:pricePieces", false, client.getPedModel(ped), kind, id, slots, config.shopType, config.storeIndex)
    if not ok or type(prices) ~= "table" then
        return
    end
    local list = {}
    for i, slot in ipairs(slots) do
        if type(prices[i]) == "number" then
            list[#list + 1] = { drawable = slot.drawable, price = prices[i] }
        end
    end
    return list
end

-- { kind, id, from?, to? } -> { entries = { { drawable, url, textures, mode, colours? } }, count, prices? = { { drawable, price } }, marked = { { drawable, colour } } }: images
-- of a range of drawables of the current ped (lazy loading: ask for the visible range; drawables without an image are left
-- out, and without feature thumbnailApi there are none) and, in clothing stores priced per piece, every drawable's price.
-- marked: colours staff gave pieces of the whole slot (client/staffmode.lua). mode "garment": the piece alone; "ped": hair and overlays on the head
RegisterNUICallback("appearance_get_thumbnails", function(data, cb)
    local kind, id = type(data) == "table" and data.kind, type(data) == "table" and tonumber(data.id)
    local images = isFeature("thumbnailApi")
    if (not images and not isFeature("cart")) or not id or not isSlot(kind, id) then
        cb({ entries = {}, count = 0 })
        return
    end
    local ped = cache.ped
    local count = drawableCount(ped, kind, id)
    local from = math.max(0, math.floor(tonumber(data.from) or 0))
    local to = math.min(count - 1, math.floor(tonumber(data.to) or (from + MAX_THUMBNAIL_PAGE - 1)), from + MAX_THUMBNAIL_PAGE - 1)
    local entries = {}
    if images then
        for drawable = from, to do
            local url, entry = client.getThumbnailUrl(ped, kind, id, drawable, 0)
            if url then
                entries[#entries + 1] = { drawable = drawable, url = url, textures = entry.textures, mode = entry.mode, colours = entry.colours }
            end
        end
    end
    cb({ entries = entries, count = count, prices = getPagePrices(ped, kind, id, from, to), marked = client.getStaffColours(kind, id) })
end)

-- { kind, id, drawable, texture } -> { url } (nil when there is no image): one piece, e.g. a texture of the selected drawable
RegisterNUICallback("appearance_get_thumbnail", function(data, cb)
    local kind, id = type(data) == "table" and data.kind, type(data) == "table" and tonumber(data.id)
    local drawable = type(data) == "table" and tonumber(data.drawable)
    if not isFeature("thumbnailApi") or not id or not drawable or not isSlot(kind, id) then
        cb({})
        return
    end
    cb({ url = client.getThumbnailUrl(cache.ped, kind, id, drawable, tonumber(data.texture) or 0) })
end)

-- { kind, id, from?, to? } -> { names = { { drawable, name } } } (feature clothingNames): the game's shop names of base-game
-- and DLC pieces of a range (at most MAX_NAMES_PAGE drawables); add-on pieces have none and keep their number
RegisterNUICallback("appearance_get_clothing_names", function(data, cb)
    local kind, id = type(data) == "table" and data.kind, type(data) == "table" and tonumber(data.id)
    if not isFeature("clothingNames") or not id or (kind ~= "component" and kind ~= "prop") or not isSlot(kind, id) then
        cb({ names = {} })
        return
    end
    local ped = cache.ped
    local from = math.max(0, math.floor(tonumber(data.from) or 0))
    local to = math.min(drawableCount(ped, kind, id) - 1, math.floor(tonumber(data.to) or (from + MAX_NAMES_PAGE - 1)), from + MAX_NAMES_PAGE - 1)
    cb({ names = to >= from and client.getClothingNames(ped, kind, id, from, to) or {} })
end)

-- { radius? } -> { urls }: images around the worn drawable of every slot this editor shows, for the UI to warm its cache
-- (new Image().src) when it opens or after a model change
RegisterNUICallback("appearance_get_thumbnail_preload", function(data, cb)
    local config = client.getConfig()
    if not isFeature("thumbnailApi") or not config then
        cb({ urls = {} })
        return
    end
    local radius = math.max(0, math.min(MAX_PRELOAD_RADIUS, math.floor(tonumber(type(data) == "table" and data.radius) or 4)))
    local ped, urls = cache.ped, {}
    local function addSlot(kind, id, current)
        local last = drawableCount(ped, kind, id) - 1
        for drawable = math.max(0, current - radius), math.min(last, current + radius) do
            local url = client.getThumbnailUrl(ped, kind, id, drawable, 0)
            if url then
                urls[#urls + 1] = url
            end
        end
    end
    if config.components then
        for id in pairs(client.componentSlots) do
            addSlot("component", id, GetPedDrawableVariation(ped, id))
        end
    end
    if config.props then
        for id in pairs(client.propSlots) do
            addSlot("prop", id, math.max(0, GetPedPropIndex(ped, id)))
        end
    end
    cb({ urls = urls })
end)

-- Cart and payment (feature cart; paymentAccounts when the server offers more than one account)

local paymentAccount -- picked in this visit (Config.ShopPayment.accounts), nil = the server's default

AddEventHandler("illenium-appearance:client:customizationStarted", function()
    paymentAccount = nil
end)

---The account the player picked for this purchase (nil: the default); purchaseAppearance passes it on
function client.takePaymentAccount()
    local account = paymentAccount
    paymentAccount = nil
    return account
end

-- -> Quote { base, total, account, accounts, short, lines = { { kind, id, drawable, texture, label, price, status } } } for the
-- look on the ped now, priced by the server exactly as saving would; {} outside a shop
RegisterNUICallback("appearance_get_cart", function(_, cb)
    local config = client.getConfig()
    if not config or not config.shopType then
        cb({})
        return
    end
    local ok, quote = pcall(lib.callback.await, "illenium-appearance:server:quotePurchase", false, client.getPedAppearance(cache.ped), config.shopType, config.storeIndex, paymentAccount)
    if not ok or type(quote) ~= "table" then
        cb({})
        return
    end
    cb(quote)
end)

-- { account } -> boolean: the account the save charges (one of the quote's `accounts`)
RegisterNUICallback("appearance_set_payment", function(data, cb)
    local account = type(data) == "table" and data.account
    for _, allowed in ipairs(Config.ShopPayment.accounts or {}) do
        if allowed == account then
            paymentAccount = account
            cb(true)
            return
        end
    end
    cb(false)
end)

-- Drafts (feature drafts): appearance_display.draft = { savedAt } when a draft was put back on the ped

-- -> { appearanceSettings, appearanceData }: drops the restored draft and puts back the look the editor opened with
RegisterNUICallback("appearance_discard_draft", function(_, cb)
    client.discardDraft()
    if client.isPlayerCustomizing() then
        client.setPlayerAppearance(client.getAppearance())
    end
    cb(getAppearanceUpdate())
end)

-- Outfit management (features outfitManagement, outfitSharing, issuedOutfits): ids are those of appearance_get_outfits

local function getPlayerOutfitId(id)
    local offered = client.getOfferedOutfit(id)
    return offered and offered.outfit and tonumber(offered.outfit.id) and offered.outfit.id or nil
end

-- { id } -> { code } (nil when the outfit is not one of the player's)
RegisterNUICallback("appearance_outfit_code", function(data, cb)
    local outfitId = isFeature("outfitManagement") and type(data) == "table" and getPlayerOutfitId(data.id)
    cb({ code = outfitId and lib.callback.await("illenium-appearance:server:generateOutfitCode", false, outfitId) or nil })
end)

-- { name, code } -> { success }: adds the outfit behind a share code to the player's outfits
RegisterNUICallback("appearance_import_outfit_code", function(data, cb)
    local name, code = type(data) == "table" and data.name, type(data) == "table" and data.code
    if not isFeature("outfitManagement") or type(name) ~= "string" or type(code) ~= "string" or #name > OUTFIT_NAME_LENGTH then
        cb({ success = false })
        return
    end
    cb({ success = lib.callback.await("illenium-appearance:server:importOutfitCode", false, name, code) == true })
end)

-- { id, name } -> { success, error? = "exists" }
RegisterNUICallback("appearance_rename_outfit", function(data, cb)
    local outfitId = isFeature("outfitManagement") and type(data) == "table" and getPlayerOutfitId(data.id)
    if not outfitId or type(data.name) ~= "string" then
        cb({ success = false })
        return
    end
    local success, err = lib.callback.await("illenium-appearance:server:renameOutfit", false, outfitId, data.name)
    cb({ success = success == true, error = err })
end)

-- { id } -> { success }
RegisterNUICallback("appearance_delete_outfit", function(data, cb)
    local outfitId = isFeature("outfitManagement") and type(data) == "table" and getPlayerOutfitId(data.id)
    if outfitId then
        TriggerServerEvent("illenium-appearance:server:deleteOutfit", outfitId)
    end
    cb({ success = outfitId ~= nil })
end)

-- -> { players = { { id = server id, name, distance } } }: players close enough to hand an outfit to (the server checks
-- the distance again)
RegisterNUICallback("appearance_get_nearby_players", function(_, cb)
    local players = {}
    if isFeature("outfitSharing") then
        local coords = GetEntityCoords(cache.ped)
        for _, player in ipairs(lib.getNearbyPlayers(coords, Config.OutfitSharing.distance, false) or {}) do
            players[#players + 1] = {
                id = GetPlayerServerId(player.id),
                name = GetPlayerName(player.id),
                distance = math.floor(#(player.coords - coords) * 10 + 0.5) / 10
            }
        end
        table.sort(players, function(a, b) return a.distance < b.distance end)
    end
    cb({ players = players })
end)

-- { id, target } -> { success }: offers a copy of one of the player's outfits to a nearby player (they accept in a dialog)
RegisterNUICallback("appearance_share_outfit", function(data, cb)
    local outfitId = isFeature("outfitSharing") and type(data) == "table" and getPlayerOutfitId(data.id)
    local target = type(data) == "table" and tonumber(data.target)
    if outfitId and target then
        TriggerServerEvent("illenium-appearance:server:shareOutfit", outfitId, target)
    end
    cb({ success = outfitId ~= nil and target ~= nil })
end)

-- { id } of a job / gang outfit -> { success, error? }: hands the outfit out as an issued item (Config.IssuedOutfits)
RegisterNUICallback("appearance_issue_outfit", function(data, cb)
    local offered = isFeature("issuedOutfits") and type(data) == "table" and client.getOfferedOutfit(data.id)
    local work = offered and offered.outfit and offered.outfit.work
    if not work then
        cb({ success = false, error = "invalid" })
        return
    end
    local success, err = lib.callback.await("illenium-appearance:server:issueOutfit", false, {
        group = work.groupName or work.jobName,
        groupType = work.groupType,
        outfitId = work.id,
        outfitName = work.id == nil and work.name or nil
    })
    cb({ success = success == true, error = err })
end)

-- Exports for other resources (inventories, HUDs)

---Clothing pieces the player is trying on in an open editor (changed since it opened and not saved yet):
---{ { kind, id, drawable, texture } }; empty outside an editor
exports("getTriedOnClothing", function()
    if not client.isPlayerCustomizing() then
        return {}
    end
    local before, now = client.getAppearance(), client.getPedAppearance(cache.ped)
    local changed = {}
    local function compare(kind, listKey, idKey)
        local initial = {}
        for _, slot in pairs(before[listKey] or {}) do
            initial[slot[idKey]] = slot
        end
        for _, slot in pairs(now[listKey] or {}) do
            local id = slot[idKey]
            local old = initial[id]
            if (kind == "prop" or (id ~= 0 and id ~= 2)) and (not old or old.drawable ~= slot.drawable or old.texture ~= slot.texture) then
                changed[#changed + 1] = { kind = kind, id = id, drawable = slot.drawable, texture = slot.texture }
            end
        end
    end
    compare("component", "components", "component_id")
    compare("prop", "props", "prop_id")
    return changed
end)
