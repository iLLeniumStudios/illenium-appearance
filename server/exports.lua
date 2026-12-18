-- Server integration API: exports for other resources (documented in README.md, "Integration API")

-- [src] = { citizenID, appearance }: pieces another resource forces on a character until cleared (setRequiredAppearance).
-- Never saved: the player's own saves are refused meanwhile (server.lua calls IsAppearanceRequired), so clearing it
-- puts back the saved appearance.
local requiredAppearances = {}

-- Server id of a connected player, or nil
local function getPlayerSource(playerId)
    local src = tonumber(playerId)
    if src and DoesPlayerExist(src) then
        return src
    end
end

local function getRequiredAppearance(src)
    local required = requiredAppearances[src]
    if not required then
        return nil
    end
    -- Set for another character of this player (logout to the character selection)
    if Framework.GetPlayerID(src) ~= required.citizenID then
        requiredAppearances[src] = nil
        return nil
    end
    return required.appearance
end

function IsAppearanceRequired(src)
    return getRequiredAppearance(src) ~= nil
end

lib.callback.register("illenium-appearance:server:getRequiredAppearance", function(source)
    return getRequiredAppearance(source)
end)

AddEventHandler("playerDropped", function()
    requiredAppearances[source] = nil
end)

---Saved appearance of a player (server id, number) or of a character (identifier, string: citizenid, ESX identifier,
---ox_core charId). model: the appearance saved for that model (qb, qbx, ox).
exports("getPlayerAppearance", function(target, model)
    if model ~= nil and type(model) ~= "string" then
        return nil
    end
    local citizenID
    if type(target) == "number" then
        citizenID = Framework.GetPlayerID(target)
    elseif type(target) == "string" and target ~= "" then
        citizenID = target
    end
    if not citizenID then
        return nil
    end
    return Framework.GetAppearance(citizenID, model)
end)

---Saves a full appearance for a player's current character and puts the stored (sanitized) look on the player ped.
---With Config.ClothingItems, pieces the player holds as items are taken from the inventory and owned pieces it
---replaces go back to it (README "Clothing items").
---Returns true, or false and a reason ("no_player", "no_character", "invalid_appearance", "too_large", "save_failed").
exports("setPlayerAppearance", function(playerId, appearance)
    local src = getPlayerSource(playerId)
    if not src then
        return false, "no_player"
    end
    local ok, err, stored = Validation.SaveTrusted(src, appearance)
    if not ok then
        return false, err
    end
    TriggerClientEvent("illenium-appearance:client:setPlayerAppearance", src, stored)
    return true
end)

---Forces appearance pieces on a player's current character (e.g. a prison uniform) until cleared with nil, the
---character is unloaded or the player leaves. Any section may be left out, model included.
---Returns true, or false and a reason ("no_character", "invalid_appearance", "too_large").
exports("setRequiredAppearance", function(playerId, appearance)
    local src = getPlayerSource(playerId)
    local citizenID = src and Framework.GetPlayerID(src)
    if not citizenID then
        return false, "no_character"
    end
    if appearance == nil then
        if getRequiredAppearance(src) then
            requiredAppearances[src] = nil
            TriggerClientEvent("illenium-appearance:client:setRequiredAppearance", src, nil)
        end
        return true
    end
    local sanitized, err = Validation.SanitizeAppearance(appearance, { partial = true })
    if not sanitized then
        return false, err
    end
    requiredAppearances[src] = { citizenID = citizenID, appearance = sanitized }
    TriggerClientEvent("illenium-appearance:client:setRequiredAppearance", src, sanitized)
    return true
end)

exports("getRequiredAppearance", function(playerId)
    local src = getPlayerSource(playerId)
    return src and getRequiredAppearance(src)
end)

---Lets the player's next own save within `seconds` change model, face, hair and tattoos (what /pedmenu allows),
---e.g. for a resource that runs its own character creation.
exports("allowAppearanceEdit", function(playerId, seconds)
    local src = getPlayerSource(playerId)
    if not src or type(seconds) ~= "number" or seconds <= 0 then
        return false
    end
    Validation.GrantEditWindow(src, seconds)
    return true
end)
