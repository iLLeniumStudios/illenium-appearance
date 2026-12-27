-- Staff mode in the clothing stores (Config.StaffMode, client/staffmode.lua): which pieces a store sells
-- (shared/stock.lua), and the name, price and jobs of a piece (shared/pieces.lua). The arms of a top are saved with the capture studio's data (server/thumbnails.lua).
local RESOURCE = GetCurrentResourceName()
local MODELS = { mp_m_freemode_01 = true, mp_f_freemode_01 = true }

function IsShopStaff(src)
    return Config.StaffMode.enabled and IsPlayerAceAllowed(src, Config.StaffMode.ace) and true or false
end

---One line in the server console for every change staff make
function LogShopStaff(src, text)
    print(("[illenium-appearance] %s (id %d, %s) %s"):format(GetPlayerName(src) or "?", src, GetPlayerIdentifierByType(src, "license") or "no license", text))
end

Stock.data = Stock.Decode(LoadResourceFile(RESOURCE, Stock.FILE))

Pieces.data = Pieces.Decode(LoadResourceFile(RESOURCE, Pieces.FILE))

lib.callback.register("illenium-appearance:server:stock", function()
    return Stock.data, Pieces.data
end)

local function save(file, data)
    if not SaveResourceFile(RESOURCE, file, json.encode(data), -1) then
        print(("^1[illenium-appearance] %s could not be written; the change is lost at the next restart.^0"):format(file))
    end
end

-- slots: the pieces as appearance slots ({ drawable, collection, localIndex, collectionDrawable }). Returns true when saved
lib.callback.register("illenium-appearance:server:staffStock", function(source, storeIndex, model, kind, id, slots, sold)
    storeIndex, id = math.tointeger(storeIndex), math.tointeger(id)
    local store = storeIndex and Config.Stores[storeIndex]
    if not IsShopStaff(source) or not store or store.type ~= "clothing" or not MODELS[model] or not id or not Stock.IsSlot(kind, id)
        or type(slots) ~= "table" or type(sold) ~= "boolean" or #slots == 0 or #slots > Stock.MAX_PIECES then
        return false
    end
    local pieces = {}
    for i = 1, #slots do
        local piece = ClothingItems.PieceFromSlot(model, kind, id, slots[i])
        if not piece or piece.drawable < 0 then
            return false
        end
        pieces[i] = piece
    end
    Stock.Set(Stock.data, store, model, kind, id, pieces, sold)
    save(Stock.FILE, Stock.data)
    TriggerLatentClientEvent("illenium-appearance:client:stock", -1, 100000, Stock.data)
    LogShopStaff(source, ("%s %d piece(s) of %s:%d (%s) in store %d"):format(sold and "put on sale" or "took off sale", #pieces, kind, id, model, storeIndex))
    return true
end)

-- The piece of a slot that staff may write on, or nil
local function toStaffPiece(src, model, kind, id, slot)
    id = math.tointeger(id)
    if not IsShopStaff(src) or not MODELS[model] or not id or not Stock.IsSlot(kind, id) then
        return
    end
    local piece = ClothingItems.PieceFromSlot(model, kind, id, slot)
    return piece and piece.drawable >= 0 and piece or nil
end

-- What the editor of a piece starts from: { price?, usualPrice?, groups }; prices only where a store charges per piece.
-- price: what staff chose; usualPrice: what it costs without that, in this store
lib.callback.register("illenium-appearance:server:staffPiece", function(source, storeIndex, model, kind, id, slot)
    local piece = toStaffPiece(source, model, kind, id, slot)
    if not piece then
        return
    end
    piece.texture = 0
    local answer = { groups = Framework.GetGroups() }
    if (ClothingItems.IsActive(model) or Config.ClothingPrices.perPiece == true) and not ClothingItems.IsFreePiece(piece) then
        storeIndex = math.tointeger(storeIndex)
        answer.price = Prices.GetOverrides()[Pricing.Key(piece, "*")]
        answer.usualPrice = Pricing.GetPiecePrice(piece, storeIndex and Config.Stores[storeIndex])
    end
    return answer
end)

-- A list of group names as sent by the page: nil when empty, false when malformed
local function toGroupNames(names)
    if names == nil then
        return
    end
    if type(names) ~= "table" or #names > Pieces.MAX_GROUPS then
        return false
    end
    local list, seen = {}, {}
    for i = 1, #names do
        local name = names[i]
        if type(name) ~= "string" or name == "" or #name > 64 then
            return false
        end
        if not seen[name] then
            seen[name] = true
            list[#list + 1] = name
        end
    end
    return #list > 0 and list or nil
end

local MAX_PRICE = 1000000000

-- data: { name?, price?, jobs?, gangs?, colour? }; what is missing goes back to usual. Returns true when saved
lib.callback.register("illenium-appearance:server:staffSavePiece", function(source, model, kind, id, slot, data)
    local piece = toStaffPiece(source, model, kind, id, slot)
    if not piece or type(data) ~= "table" then
        return false
    end
    local name, price = data.name, data.price
    if name ~= nil then
        if type(name) ~= "string" then
            return false
        end
        name = name:gsub("%c", " "):match("^%s*(.-)%s*$")
        if utf8.len(name) == nil or utf8.len(name) > Pieces.MAX_NAME then
            return false
        end
        name = name ~= "" and name or nil
    end
    if price ~= nil and (type(price) ~= "number" or price ~= price or price < 0 or price > MAX_PRICE) then
        return false
    end
    local jobs, gangs = toGroupNames(data.jobs), toGroupNames(data.gangs)
    if jobs == false or gangs == false or (data.colour ~= nil and not Pieces.IsColour(data.colour)) then
        return false
    end
    piece.texture = 0
    Pieces.Set(Pieces.data, piece, name, jobs, gangs, data.colour)
    save(Pieces.FILE, Pieces.data)
    Prices.Set(piece, "*", price)
    TriggerLatentClientEvent("illenium-appearance:client:pieces", -1, 100000, Pieces.data)
    LogShopStaff(source, ("wrote on %s:%d %s (%s): name %s, price %s, only for %s"):format(kind, piece.id, Stock.PieceKey(piece), model,
        name or "usual", price and tostring(math.floor(price + 0.5)) or "usual",
        (jobs or gangs) and table.concat({ table.concat(jobs or {}, ", "), table.concat(gangs or {}, ", ") }, " ") or "everybody"))
    return true
end)

-- Outfits of a store (shared/storeoutfits.lua)

local storeOutfits = StoreOutfits.Decode(LoadResourceFile(RESOURCE, StoreOutfits.FILE))

local function getClothingStore(storeIndex)
    storeIndex = math.tointeger(storeIndex)
    local store = storeIndex and Config.Stores[storeIndex]
    return store and store.type == "clothing" and store or nil, storeIndex
end

lib.callback.register("illenium-appearance:server:storeOutfits", function(_, storeIndex, model)
    local store = getClothingStore(storeIndex)
    local list = {}
    for _, outfit in ipairs(store and storeOutfits.stores[Stock.StoreKey(store)] or {}) do
        if outfit.model == model then
            list[#list + 1] = outfit
        end
    end
    return list
end)

-- Hair is the barber's and the face nobody's to sell
local function withoutBody(components)
    local list = {}
    for _, component in pairs(components) do
        if component.component_id ~= 0 and component.component_id ~= 2 then
            list[#list + 1] = component
        end
    end
    return list
end

-- Returns the id, or false and "invalid" | "exists" | "limit" | "notSold" (a piece this store does not sell)
lib.callback.register("illenium-appearance:server:staffSaveOutfit", function(source, storeIndex, name, model, components, props)
    local store, index = getClothingStore(storeIndex)
    if not IsShopStaff(source) or not store or not MODELS[model] or type(name) ~= "string" then
        return false, "invalid"
    end
    name = name:gsub("%c", " "):match("^%s*(.-)%s*$")
    local length = utf8.len(name)
    local look = Validation.SanitizeAppearance({ model = model, components = components, props = props }, { partial = true })
    if not length or length < 1 or length > StoreOutfits.MAX_NAME or not look or not look.components or not look.props then
        return false, "invalid"
    end
    local key = Stock.StoreKey(store)
    local list = storeOutfits.stores[key] or {}
    if #list >= StoreOutfits.MAX_PER_STORE then
        return false, "limit"
    end
    for _, outfit in ipairs(list) do
        if outfit.model == model and outfit.name:lower() == name:lower() then
            return false, "exists"
        end
    end
    local outfit = { id = storeOutfits.nextId, name = name, model = model, components = withoutBody(look.components), props = look.props }
    if StoreOutfits.Any(outfit, function(piece) return Stock.IsHidden(store, piece) end) then
        return false, "notSold"
    end
    storeOutfits.nextId = storeOutfits.nextId + 1
    list[#list + 1] = outfit
    storeOutfits.stores[key] = list
    save(StoreOutfits.FILE, storeOutfits)
    LogShopStaff(source, ("put the outfit \"%s\" (%s) on sale in store %d"):format(name, model, index))
    return outfit.id
end)

lib.callback.register("illenium-appearance:server:staffDeleteOutfit", function(source, storeIndex, id)
    local store, index = getClothingStore(storeIndex)
    id = math.tointeger(id)
    if not IsShopStaff(source) or not store or not id then
        return false
    end
    local key = Stock.StoreKey(store)
    local list = storeOutfits.stores[key] or {}
    for i, outfit in ipairs(list) do
        if outfit.id == id then
            table.remove(list, i)
            storeOutfits.stores[key] = #list > 0 and list or nil
            save(StoreOutfits.FILE, storeOutfits)
            LogShopStaff(source, ("took the outfit \"%s\" off sale in store %d"):format(outfit.name, index))
            return true
        end
    end
    return false
end)
