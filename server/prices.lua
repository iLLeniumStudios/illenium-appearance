-- Runtime clothing price overrides (README "Clothing prices"): set by other resources or admin tools through
-- exports.setClothingPrice, kept in the server's resource KVP so they survive restarts, applied before every config price
-- (shared/pricing.lua).
Prices = {}

local KVP_KEY = "illenium-appearance:clothingPrices"
local KIND_IDS = { component = "component_id", prop = "prop_id" }
local overrides

---{ [Pricing.Key] = price }
function Prices.GetOverrides()
    if not overrides then
        local ok, decoded = pcall(json.decode, GetResourceKvpString(KVP_KEY) or "")
        overrides = ok and type(decoded) == "table" and decoded or {}
    end
    return overrides
end

-- { model, kind, id, drawable, texture?, collection?, localIndex? } from another resource; nil when malformed
local function toPiece(data)
    if type(data) ~= "table" or type(data.model) ~= "string" or not KIND_IDS[data.kind] then
        return
    end
    local id, drawable = Validation.ToInteger(data.id), Validation.ToIndex(data.drawable)
    if not id or not drawable then
        return
    end
    local piece = { model = data.model, kind = data.kind, id = id, drawable = drawable, texture = Validation.ToIndex(data.texture) or 0 }
    if type(data.collection) == "string" and Validation.ToIndex(data.localIndex) then
        piece.collection, piece.localIndex = data.collection, Validation.ToIndex(data.localIndex)
    end
    return piece
end

---Sets or (price nil) removes an override; texture "*" for every texture
function Prices.Set(piece, texture, price)
    Prices.GetOverrides()[Pricing.Key(piece, texture)] = price and math.floor(price + 0.5) or nil
    SetResourceKvp(KVP_KEY, json.encode(overrides))
end

---exports.setClothingPrice(piece, price): price of one drawable (every texture when piece.texture is nil) in every
---clothing store; price nil removes the override. Returns true when stored.
exports("setClothingPrice", function(data, price)
    local piece = toPiece(data)
    if not piece or (price ~= nil and (type(price) ~= "number" or price < 0 or price ~= price)) then
        return false
    end
    Prices.Set(piece, data.texture == nil and "*" or piece.texture, price)
    return true
end)

---exports.getClothingPrice(piece, storeIndex?): what a clothing store charges for the piece
exports("getClothingPrice", function(data, storeIndex)
    local piece = toPiece(data)
    if not piece then
        return
    end
    local store = Validation.ToInteger(storeIndex) and Config.Stores[Validation.ToInteger(storeIndex)]
    return Pricing.GetPiecePrice(piece, store, Prices.GetOverrides())
end)
