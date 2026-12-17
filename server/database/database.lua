Database = {}

-- Tables and columns from sql/*.sql. `CREATE TABLE IF NOT EXISTS` keeps older tables (e.g. qb-clothing's player_outfits) unchanged, so check them at start
local function getRequiredSchema()
    local schema = {
        { table = "player_outfits", file = "player_outfits.sql", columns = { "id", "citizenid", "outfitname", "model", "props", "components" } },
        { table = "player_outfit_codes", file = "player_outfit_codes.sql", columns = { "id", "outfitid", "code" } },
    }
    if not Framework.ESX() then
        schema[#schema + 1] = { table = "playerskins", file = "playerskins.sql", columns = { "id", "citizenid", "model", "skin", "active" } }
    end
    if Config.BossManagedOutfits then
        schema[#schema + 1] = { table = "management_outfits", file = "management_outfits.sql", columns = { "id", "job_name", "type", "minrank", "name", "gender", "model", "props", "components" } }
    end
    return schema
end

MySQL.ready(function()
    local schema = getRequiredSchema()
    local tableNames = {}
    for i = 1, #schema do
        tableNames[i] = schema[i].table
    end

    local existingColumns = {}
    local query = ("SELECT TABLE_NAME AS tableName, COLUMN_NAME AS columnName FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN (%s)"):format(("?"):rep(#tableNames, ", "))
    local result = MySQL.query.await(query, tableNames) or {}
    for i = 1, #result do
        local tableName = result[i].tableName:lower()
        existingColumns[tableName] = existingColumns[tableName] or {}
        existingColumns[tableName][result[i].columnName:lower()] = true
    end

    for i = 1, #schema do
        local requirement = schema[i]
        local columns = existingColumns[requirement.table]
        if not columns then
            print(("^1[illenium-appearance] Table `%s` does not exist. Import sql/%s into your database.^0"):format(requirement.table, requirement.file))
        else
            local missingColumns = {}
            for j = 1, #requirement.columns do
                if not columns[requirement.columns[j]] then
                    missingColumns[#missingColumns + 1] = requirement.columns[j]
                end
            end
            if #missingColumns > 0 then
                print(("^1[illenium-appearance] Table `%s` uses an outdated schema (missing column(s): %s). Back up and drop or rename the old `%s` table, then import sql/%s.^0"):format(requirement.table, table.concat(missingColumns, ", "), requirement.table, requirement.file))
            end
        end
    end
end)
