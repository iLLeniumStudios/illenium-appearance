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

-- hair / headOverlays are JSON strings or nil; the columns are only written when an outfit carries hair and makeup
function Database.PlayerOutfits.Add(citizenID, outfitName, model, components, props, hair, headOverlays)
    if hair == nil and headOverlays == nil then
        return MySQL.insert.await("INSERT INTO player_outfits (citizenid, outfitname, model, components, props) VALUES (?, ?, ?, ?, ?)", {
            citizenID,
            outfitName,
            model,
            components,
            props
        })
    end
    return MySQL.insert.await("INSERT INTO player_outfits (citizenid, outfitname, model, components, props, hair, headoverlays) VALUES (?, ?, ?, ?, ?, ?, ?)", {
        citizenID,
        outfitName,
        model,
        components,
        props,
        hair,
        headOverlays
    })
end

-- hairAndMakeup: nil keeps the stored hair and makeup, otherwise { hair = json|nil, headOverlays = json|nil } replaces them
function Database.PlayerOutfits.Update(outfitID, citizenid, model, components, props, hairAndMakeup)
    if not hairAndMakeup then
        return MySQL.update.await("UPDATE player_outfits SET model = ?, components = ?, props = ? WHERE id = ? AND citizenid = ?", {
            model,
            components,
            props,
            outfitID,
            citizenid
        })
    end
    return MySQL.update.await("UPDATE player_outfits SET model = ?, components = ?, props = ?, hair = ?, headoverlays = ? WHERE id = ? AND citizenid = ?", {
        model,
        components,
        props,
        hairAndMakeup.hair,
        hairAndMakeup.headOverlays,
        outfitID,
        citizenid
    })
end

function Database.PlayerOutfits.Rename(id, citizenid, name)
    return MySQL.update.await("UPDATE player_outfits SET outfitname = ? WHERE id = ? AND citizenid = ?", {name, id, citizenid})
end

function Database.PlayerOutfits.DeleteByID(id, citizenid)
    return MySQL.update.await("DELETE FROM player_outfits WHERE id = ? AND citizenid = ?", {id, citizenid})
end

-- Character deletion: share codes have no foreign key, so remove them first
function Database.PlayerOutfits.DeleteByCitizenID(citizenid)
    MySQL.update.await("DELETE player_outfit_codes FROM player_outfit_codes JOIN player_outfits ON player_outfits.id = player_outfit_codes.outfitid WHERE player_outfits.citizenid = ?", {citizenid})
    return MySQL.update.await("DELETE FROM player_outfits WHERE citizenid = ?", {citizenid})
end
