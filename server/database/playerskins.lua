Database.PlayerSkins = {}

function Database.PlayerSkins.Add(citizenID, model, appearance, active)
    MySQL.insert.await("INSERT INTO playerskins (citizenid, model, skin, active) VALUES (?, ?, ?, ?)", {citizenID, model, appearance, active})
end

-- Replaces the character's skin for this model and makes it the only active one, atomically
function Database.PlayerSkins.SaveActive(citizenID, model, appearance)
    return MySQL.transaction.await({
        { query = "UPDATE playerskins SET active = 0 WHERE citizenid = ?", values = { citizenID } },
        { query = "DELETE FROM playerskins WHERE citizenid = ? AND model = ?", values = { citizenID, model } },
        { query = "INSERT INTO playerskins (citizenid, model, skin, active) VALUES (?, ?, ?, 1)", values = { citizenID, model, appearance } }
    })
end

function Database.PlayerSkins.GetByCitizenID(citizenID, model)
    local query = "SELECT skin FROM playerskins WHERE citizenid = ?"
    local queryArgs = {citizenID}
    if model ~= nil then
        query = query .. " AND model = ?"
        queryArgs[#queryArgs + 1] = model
    else
        query = query .. " AND active = ?"
        queryArgs[#queryArgs + 1] = 1
    end
    -- Legacy duplicates may exist: use the newest row
    query = query .. " ORDER BY id DESC LIMIT 1"
    return MySQL.scalar.await(query, queryArgs)
end

function Database.PlayerSkins.DeleteByCitizenID(citizenID)
    MySQL.query.await("DELETE FROM playerskins WHERE citizenid = ?", { citizenID })
end

function Database.PlayerSkins.GetAll()
    return MySQL.query.await("SELECT * FROM playerskins")
end
