-- Staff mode in the clothing stores (Config.StaffMode, client/staffmode.lua): which pieces a store sells
-- (shared/stock.lua). The arms of a top are saved with the capture studio's data (server/thumbnails.lua).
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

lib.callback.register("illenium-appearance:server:stock", function()
    return Stock.data
end)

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
    if not SaveResourceFile(RESOURCE, Stock.FILE, json.encode(Stock.data), -1) then
        print(("^1[illenium-appearance] %s could not be written; the change is lost at the next restart.^0"):format(Stock.FILE))
    end
    TriggerLatentClientEvent("illenium-appearance:client:stock", -1, 100000, Stock.data)
    LogShopStaff(source, ("%s %d piece(s) of %s:%d (%s) in store %d"):format(sold and "put on sale" or "took off sale", #pieces, kind, id, model, storeIndex))
    return true
end)
