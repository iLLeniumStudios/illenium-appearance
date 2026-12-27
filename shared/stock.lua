-- What each clothing store does not sell, chosen by staff in the store itself (Config.StaffMode, client/staffmode.lua):
--   data/stock.json { version = 1, stores = { [Stock.StoreKey] = { [model] = { ["component:11"] = { [piece key] = drawable } } } } }
-- A piece is kept by its clothing collection ("pack:3"), which stays right when addon packs shift the drawable numbers;
-- pieces without one by their number. It works on top of Config.Blacklist / Config.Whitelist and the store's own lists.
Stock = {
    VERSION = 1,
    FILE = "data/stock.json",
    MAX_PIECES = 2000, -- in one change
    data = nil, -- the data last applied
}

function Stock.Empty()
    return { version = Stock.VERSION, stores = {} }
end

---The file's table, or an empty one when the text is missing, broken or of another version
function Stock.Decode(text)
    if type(text) == "string" and text ~= "" then
        local ok, data = pcall(json.decode, text)
        if ok and type(data) == "table" and data.version == Stock.VERSION and type(data.stores) == "table" then
            return data
        end
    end
    return Stock.Empty()
end

---A store by its type and place: its number in Config.Stores moves when stores are added
function Stock.StoreKey(store)
    local coords = store.coords
    return ("%s:%d:%d:%d"):format(store.type, math.floor(coords.x + 0.5), math.floor(coords.y + 0.5), math.floor(coords.z + 0.5))
end

function Stock.PieceKey(piece)
    if piece.collection and piece.collection ~= "" and piece.localIndex then
        return ("%s:%d"):format(piece.collection, piece.localIndex)
    end
    return tostring(piece.drawable)
end

---Whether stock can be chosen for a slot: clothes and props; the arms follow the top, the hair belongs to the barber
function Stock.IsSlot(kind, id)
    if kind == "component" then
        return id == 1 or (id >= 4 and id <= 11)
    end
    return kind == "prop" and (id == 0 or id == 1 or id == 2 or id == 6 or id == 7)
end

---{ [piece key] = drawable } of a slot the store does not sell, or nil
function Stock.Hidden(store, model, kind, id)
    local stores = Stock.data and Stock.data.stores
    local models = stores and stores[Stock.StoreKey(store)]
    local slots = models and models[model]
    return slots and slots[("%s:%d"):format(kind, id)] or nil
end

function Stock.IsHidden(store, piece)
    local hidden = Stock.Hidden(store, piece.model, piece.kind, piece.id)
    if not hidden then
        return false
    end
    if hidden[Stock.PieceKey(piece)] then
        return true
    end
    -- Sent without its collection (an older or a changed client): the number it had when it was chosen
    if not piece.collection then
        for _, drawable in pairs(hidden) do
            if drawable == piece.drawable then
                return true
            end
        end
    end
    return false
end

---Puts pieces of one slot on sale or takes them off; empty tables go
function Stock.Set(data, store, model, kind, id, pieces, sold)
    local storeKey, slotKey = Stock.StoreKey(store), ("%s:%d"):format(kind, id)
    local models = data.stores[storeKey] or {}
    local slots = models[model] or {}
    local hidden = slots[slotKey] or {}
    for _, piece in ipairs(pieces) do
        if sold then
            hidden[Stock.PieceKey(piece)] = nil
        else
            hidden[Stock.PieceKey(piece)] = piece.drawable
        end
    end
    slots[slotKey] = next(hidden) and hidden or nil
    models[model] = next(slots) and slots or nil
    data.stores[storeKey] = next(models) and models or nil
end
