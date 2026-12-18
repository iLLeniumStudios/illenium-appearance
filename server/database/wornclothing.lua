-- player_worn_clothing (Config.ClothingItems): JSON columns written by server/clothingitems.lua
Database.WornClothing = {}

function Database.WornClothing.Get(citizenID, model)
    return MySQL.single.await("SELECT pieces, pending FROM player_worn_clothing WHERE citizenid = ? AND model = ?", { citizenID, model })
end

function Database.WornClothing.GetAllPending(citizenID)
    return MySQL.query.await("SELECT model, pending FROM player_worn_clothing WHERE citizenid = ? AND pending IS NOT NULL", { citizenID }) or {}
end

function Database.WornClothing.Set(citizenID, model, pieces, pending)
    MySQL.query.await(
        "INSERT INTO player_worn_clothing (citizenid, model, pieces, pending) VALUES (?, ?, ?, ?) ON DUPLICATE KEY UPDATE pieces = VALUES(pieces), pending = VALUES(pending)",
        { citizenID, model, pieces, pending }
    )
end

function Database.WornClothing.DeleteByCitizenID(citizenID)
    MySQL.query.await("DELETE FROM player_worn_clothing WHERE citizenid = ?", { citizenID })
end
