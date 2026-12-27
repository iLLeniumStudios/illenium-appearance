-- Names of base-game and DLC clothing from the game's shop data: drawable -> shop item hash (GET_HASH_NAME_FOR_COMPONENT /
-- _PROP) -> shop item (GET_SHOP_PED_COMPONENT / _PROP, its text label) -> GetLabelText. Add-on pieces and the first
-- base pieces have no shop item and keep their number. Resolved lazily for the ranges the UI shows and cached per model,
-- slot and drawable (a lookup is two natives; the cache makes scrolling back free).
local client = client

local GET_HASH_NAME_FOR_COMPONENT = 0x0368B3A838070348
local GET_HASH_NAME_FOR_PROP = 0x5D6160275CAEC8DD
local GET_SHOP_PED_COMPONENT = 0x74C0E2A57EC66760
local GET_SHOP_PED_PROP = 0x5D5CAFF661DDF6FC
-- scrShopPedComponent / scrShopPedProp: nine 8-byte fields, then the text label (char[64])
local SHOP_ITEM_SIZE = 136
local LABEL_OFFSET = 73

-- Lookups per frame: a whole slot (a name search) spreads over a few frames instead of hitching one
local LOOKUPS_PER_FRAME = 100

local cache = {}

-- Text label of a shop item (the native writes the struct into the string buffer); "" when it has none
function client.getShopItemLabel(isProp, hash)
    local buffer = string.rep("\0", SHOP_ITEM_SIZE)
    Citizen.InvokeNative(isProp and GET_SHOP_PED_PROP or GET_SHOP_PED_COMPONENT, hash, buffer)
    return buffer:sub(LABEL_OFFSET):match("^[^%z]*")
end

-- The piece's name, or false when it has no shop item / its label has no text
local function resolve(ped, isProp, id, drawable)
    local hash = Citizen.InvokeNative(isProp and GET_HASH_NAME_FOR_PROP or GET_HASH_NAME_FOR_COMPONENT, ped, id, drawable, 0, Citizen.ResultAsInteger())
    if not hash or hash == 0 then
        return false
    end
    local label = client.getShopItemLabel(isProp, hash)
    if label == "" then
        return false
    end
    local text = GetLabelText(label)
    if not text or text == "" or text == "NULL" then
        return false
    end
    return text
end

---Names of drawables `from`..`to` of a clothing slot (kind "component" | "prop") on this ped, as
---{ { drawable, name } } (drawables without a name are left out). Yields between batches: call from a thread.
function client.getClothingNames(ped, kind, id, from, to)
    local isProp = kind == "prop"
    local key = ("%d:%s:%d"):format(GetEntityModel(ped), kind, id)
    local slot = cache[key]
    if not slot then
        slot = {}
        cache[key] = slot
    end
    local names, lookups = {}, 0
    for drawable = from, to do
        local name = slot[drawable]
        if name == nil then
            if lookups == LOOKUPS_PER_FRAME then
                lookups = 0
                Wait(0)
            end
            lookups = lookups + 1
            name = resolve(ped, isProp, id, drawable)
            slot[drawable] = name
        end
        name = client.getStaffName(kind, id, drawable) or name
        if name then
            names[#names + 1] = { drawable = drawable, name = name }
        end
    end
    return names
end
