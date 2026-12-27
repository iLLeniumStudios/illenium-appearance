-- Outfits a clothing store sells, put together by staff in the store itself (Config.StaffMode, client/staffmode.lua):
--   data/storeoutfits.json { version = 1, nextId, stores = { [Stock.StoreKey] = { { id, name, model, components, props } } } }
-- An outfit has no price of its own: trying it on puts its pieces into the bag, which costs what they cost.
StoreOutfits = {
    VERSION = 1,
    FILE = "data/storeoutfits.json",
    MAX_NAME = 50,
    MAX_PER_STORE = 60, -- both genders together
}

function StoreOutfits.Decode(text)
    if type(text) == "string" and text ~= "" then
        local ok, data = pcall(json.decode, text)
        if ok and type(data) == "table" and data.version == StoreOutfits.VERSION and type(data.stores) == "table" and math.tointeger(data.nextId) then
            data.nextId = math.tointeger(data.nextId)
            return data
        end
    end
    return { version = StoreOutfits.VERSION, nextId = 1, stores = {} }
end

---Calls visit(piece) for every piece of clothing of an outfit until it answers true; returns whether it did
function StoreOutfits.Any(outfit, visit)
    for kind, slots in pairs({ component = outfit.components, prop = outfit.props }) do
        for _, slot in pairs(slots) do
            local id = kind == "prop" and slot.prop_id or slot.component_id
            if slot.drawable >= 0 and Stock.IsSlot(kind, id) and visit({
                model = outfit.model, kind = kind, id = id, drawable = slot.drawable, texture = slot.texture,
                collection = slot.collection, localIndex = slot.localIndex
            }) then
                return true
            end
        end
    end
    return false
end
