-- Per-piece clothing prices (Config.ClothingPrices; README "Clothing prices"). Pure: the server charges with it, the
-- client only shows prices. A piece is { model, kind = "component" | "prop", id, drawable, texture, collection?,
-- localIndex? }; addon pieces carry their collection and the drawable's index inside it.
--
-- Resolution order (first hit wins):
--   1. a runtime override for the exact piece, then for the drawable in any texture (exports setClothingPrice)
--   2. the store's own `prices.items` rules, then its `prices.slots`        (Config.Stores[i].prices; absolute)
--   3. Config.ClothingPrices.items rules, then Config.ClothingPrices.slots  (times the store's `prices.multiplier`)
--   4. 0
Pricing = {}

local LIST_KEYS = { component = "components", prop = "props" }
local GENDERS = { mp_m_freemode_01 = "male", mp_f_freemode_01 = "female" }

-- Entries are numbers or inclusive { first, last } ranges
local function inList(list, value)
    if type(value) ~= "number" then
        return false
    end
    for i = 1, #list do
        local entry = list[i]
        if type(entry) == "table" then
            if type(entry[1]) == "number" and type(entry[2]) == "number" and value >= entry[1] and value <= entry[2] then
                return true
            end
        elseif entry == value then
            return true
        end
    end
    return false
end

---Whether an item rule ({ component = id | prop = id, model?, gender?, collection?, drawables?, textures?, price })
---covers the piece. With `collection`, `drawables` are indices inside that collection.
function Pricing.Matches(rule, piece)
    if type(rule) ~= "table" or type(piece) ~= "table" then
        return false
    end
    if (piece.kind == "component" and rule.component ~= piece.id) or (piece.kind == "prop" and rule.prop ~= piece.id) then
        return false
    end
    if (rule.model and rule.model ~= piece.model) or (rule.gender and rule.gender ~= GENDERS[piece.model]) then
        return false
    end
    local number = piece.drawable
    if rule.collection then
        if piece.collection ~= rule.collection then
            return false
        end
        number = piece.localIndex
    end
    if type(rule.drawables) == "table" and not inList(rule.drawables, number) then
        return false
    end
    if type(rule.textures) == "table" and not inList(rule.textures, piece.texture) then
        return false
    end
    return true
end

local function findRule(rules, piece)
    if type(rules) ~= "table" then
        return
    end
    for i = 1, #rules do
        local rule = rules[i]
        if type(rule.price) == "number" and Pricing.Matches(rule, piece) then
            return rule.price
        end
    end
end

local function slotPrice(slots, piece)
    local list = type(slots) == "table" and slots[LIST_KEYS[piece.kind]]
    local price = type(list) == "table" and list[piece.id]
    return type(price) == "number" and price or nil
end

---Override key of a piece; texture "*" addresses every texture of the drawable
function Pricing.Key(piece, texture)
    local number = piece.collection and ("%s:%d"):format(piece.collection, piece.localIndex or -1) or tostring(piece.drawable)
    return ("%s:%s:%d:%s:%s"):format(piece.model, piece.kind, piece.id, number, tostring(texture or piece.texture))
end

---Price of one new piece. store: a Config.Stores entry or nil; overrides: { [Pricing.Key] = price } or nil.
---Never negative; rounded to whole money units.
function Pricing.GetPiecePrice(piece, store, overrides)
    local settings = Config.ClothingPrices
    local price = overrides and (overrides[Pricing.Key(piece)] or overrides[Pricing.Key(piece, "*")])
    if type(price) ~= "number" then
        local storePrices = type(store) == "table" and type(store.prices) == "table" and store.prices or nil
        price = storePrices and (findRule(storePrices.items, piece) or slotPrice(storePrices.slots, piece))
        if not price then
            price = findRule(settings.items, piece) or slotPrice(settings.slots, piece) or 0
            local multiplier = storePrices and tonumber(storePrices.multiplier)
            if multiplier and multiplier >= 0 then
                price = price * multiplier
            end
        end
    end
    return math.max(0, math.floor(price + 0.5))
end
