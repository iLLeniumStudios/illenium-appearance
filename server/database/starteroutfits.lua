Database.StarterOutfits = {}

function Database.StarterOutfits.GetAll()
    return MySQL.query.await("SELECT * FROM starter_outfits ORDER BY id")
end

function Database.StarterOutfits.Add(name, gender, model, components, props)
    return MySQL.insert.await("INSERT INTO starter_outfits (name, gender, model, components, props) VALUES (?, ?, ?, ?, ?)", {
        name,
        gender,
        model,
        components,
        props
    })
end

function Database.StarterOutfits.DeleteByID(id)
    return MySQL.update.await("DELETE FROM starter_outfits WHERE id = ?", {id})
end
