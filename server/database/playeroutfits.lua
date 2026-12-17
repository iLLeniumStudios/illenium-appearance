Database.PlayerOutfits = {}

function Database.PlayerOutfits.GetAllByCitizenID(citizenid)
    return MySQL.query.await("SELECT * FROM player_outfits WHERE citizenid = ?", {citizenid})
end

function Database.PlayerOutfits.GetByID(id)
    return MySQL.single.await("SELECT * FROM player_outfits WHERE id = ?", {id})
end

function Database.PlayerOutfits.GetByIDAndCitizenID(id, citizenid)
    return MySQL.single.await("SELECT * FROM player_outfits WHERE id = ? AND citizenid = ?", {id, citizenid})
end

function Database.PlayerOutfits.GetByOutfit(name, citizenid) -- for validate duplicate name before insert
    return MySQL.single.await("SELECT * FROM player_outfits WHERE outfitname = ? AND citizenid = ?", {name, citizenid})
end

function Database.PlayerOutfits.Add(citizenID, outfitName, model, components, props)
   return MySQL.insert.await("INSERT INTO player_outfits (citizenid, outfitname, model, components, props) VALUES (?, ?, ?, ?, ?)", {
        citizenID,
        outfitName,
        model,
        components,
        props
    })
end

function Database.PlayerOutfits.Update(outfitID, citizenid, model, components, props)
    return MySQL.update.await("UPDATE player_outfits SET model = ?, components = ?, props = ? WHERE id = ? AND citizenid = ?", {
        model,
        components,
        props,
        outfitID,
        citizenid
    })
end

function Database.PlayerOutfits.DeleteByID(id, citizenid)
    return MySQL.update.await("DELETE FROM player_outfits WHERE id = ? AND citizenid = ?", {id, citizenid})
end

-- Character deletion: share codes have no foreign key, so remove them first
function Database.PlayerOutfits.DeleteByCitizenID(citizenid)
    MySQL.update.await("DELETE player_outfit_codes FROM player_outfit_codes JOIN player_outfits ON player_outfits.id = player_outfit_codes.outfitid WHERE player_outfits.citizenid = ?", {citizenid})
    return MySQL.update.await("DELETE FROM player_outfits WHERE citizenid = ?", {citizenid})
end
