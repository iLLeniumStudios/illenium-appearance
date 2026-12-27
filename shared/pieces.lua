-- What staff wrote on single pieces of clothing in staff mode (Config.StaffMode, client/staffmode.lua), for every store:
--   data/pieces.json { version = 1, pieces = { [model] = { ["component:11"] = { [Stock.PieceKey] =
--     { drawable, name?, jobs? = { "police" }, gangs? = { "ballas" }, colour? = "#rrggbb" } } } } }
-- colour: for the colour filter, over the colour measured from the piece's picture.
-- jobs / gangs: only they are offered the piece, on top of Config.Blacklist and Config.Whitelist. The price is kept with
-- the other price overrides (server/prices.lua).
Pieces = {
    VERSION = 1,
    FILE = "data/pieces.json",
    MAX_NAME = 40,
    MAX_GROUPS = 50,
    data = nil, -- the data last applied
}

function Pieces.Empty()
    return { version = Pieces.VERSION, pieces = {} }
end

---The file's table, or an empty one when the text is missing, broken or of another version
function Pieces.Decode(text)
    if type(text) == "string" and text ~= "" then
        local ok, data = pcall(json.decode, text)
        if ok and type(data) == "table" and data.version == Pieces.VERSION and type(data.pieces) == "table" then
            return data
        end
    end
    return Pieces.Empty()
end

---{ [piece key] = entry } of a slot, or nil
function Pieces.OfSlot(model, kind, id)
    local slots = Pieces.data and Pieces.data.pieces[model]
    return slots and slots[("%s:%d"):format(kind, id)] or nil
end

---Whether a value is a colour as the page sends it ("#rrggbb")
function Pieces.IsColour(value)
    return type(value) == "string" and value:match("^#%x%x%x%x%x%x$") ~= nil
end

function Pieces.Find(piece)
    local entries = Pieces.OfSlot(piece.model, piece.kind, piece.id)
    if not entries then
        return
    end
    local entry = entries[Stock.PieceKey(piece)]
    -- Sent without its collection: the number it had when staff wrote on it
    if not entry and not piece.collection then
        for _, other in pairs(entries) do
            if other.drawable == piece.drawable then
                return other
            end
        end
    end
    return entry
end

---Writes on one piece; an entry with nothing on it goes, and so do empty tables
function Pieces.Set(data, piece, name, jobs, gangs, colour)
    local slotKey = ("%s:%d"):format(piece.kind, piece.id)
    local slots = data.pieces[piece.model] or {}
    local entries = slots[slotKey] or {}
    entries[Stock.PieceKey(piece)] = (name or jobs or gangs or colour)
        and { drawable = piece.drawable, name = name, jobs = jobs, gangs = gangs, colour = colour } or nil
    slots[slotKey] = next(entries) and entries or nil
    data.pieces[piece.model] = next(slots) and slots or nil
end
