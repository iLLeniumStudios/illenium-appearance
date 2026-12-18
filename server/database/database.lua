Database = {}

-- Tables and columns from sql/*.sql. `CREATE TABLE IF NOT EXISTS` keeps older tables (e.g. qb-clothing's player_outfits) unchanged, so check them at start.
-- `columns` must already exist; `addColumns` were added in later versions and are created automatically on existing installs.
-- `widenColumns` are converted to `text` when an existing install still has them as varchar.
local function getRequiredSchema()
    local schema = {
        {
            table = "player_outfits", file = "player_outfits.sql", columns = { "id", "citizenid", "outfitname", "model", "props", "components" },
            addColumns = {
                { name = "hair", definition = "varchar(255) DEFAULT NULL" },
                { name = "headoverlays", definition = "varchar(1000) DEFAULT NULL" },
            },
            widenColumns = { "props", "components" }
        },
        { table = "player_outfit_codes", file = "player_outfit_codes.sql", columns = { "id", "outfitid", "code" } },
    }
    if not Framework.ESX() then
        schema[#schema + 1] = { table = "playerskins", file = "playerskins.sql", columns = { "id", "citizenid", "model", "skin", "active" } }
    end
    if Config.StarterOutfits.enabled then
        schema[#schema + 1] = { table = "starter_outfits", file = "starter_outfits.sql", columns = { "id", "name", "gender", "model", "props", "components" } }
    end
    if Config.ClothingItems.enabled then
        schema[#schema + 1] = { table = "player_worn_clothing", file = "player_worn_clothing.sql", columns = { "citizenid", "model", "pieces", "pending" } }
    end
    if Config.BossManagedOutfits then
        schema[#schema + 1] = {
            table = "management_outfits", file = "management_outfits.sql", columns = { "id", "job_name", "type", "minrank", "name", "gender", "model", "props", "components" },
            addColumns = {
                { name = "maxrank", definition = "int(11) DEFAULT NULL" },
            },
            widenColumns = { "props", "components" }
        }
    end
    return schema
end

-- Creates a missing table from the CREATE TABLE statement in its sql/ file; existing tables are never touched here
local function createTable(requirement)
    local file = LoadResourceFile(GetCurrentResourceName(), "sql/" .. requirement.file)
    local statement = file and file:match("(CREATE TABLE IF NOT EXISTS `" .. requirement.table .. "`.-;)")
    if not statement then
        return false
    end
    return (pcall(MySQL.query.await, statement))
end

MySQL.ready(function()
    local schema = getRequiredSchema()
    local tableNames = {}
    for i = 1, #schema do
        tableNames[i] = schema[i].table
    end

    local existingColumns = {}
    local query = ("SELECT TABLE_NAME AS tableName, COLUMN_NAME AS columnName, DATA_TYPE AS dataType FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN (%s)"):format(("?"):rep(#tableNames, ", "))
    local result = MySQL.query.await(query, tableNames) or {}
    for i = 1, #result do
        local tableName = result[i].tableName:lower()
        existingColumns[tableName] = existingColumns[tableName] or {}
        existingColumns[tableName][result[i].columnName:lower()] = tostring(result[i].dataType):lower()
    end

    for i = 1, #schema do
        local requirement = schema[i]
        local columns = existingColumns[requirement.table]
        if not columns then
            if createTable(requirement) then
                print(("^2[illenium-appearance] Created table `%s` from sql/%s.^0"):format(requirement.table, requirement.file))
            else
                print(("^1[illenium-appearance] Table `%s` does not exist and could not be created. Import sql/%s into your database.^0"):format(requirement.table, requirement.file))
            end
        else
            local missingColumns = {}
            for j = 1, #requirement.columns do
                if not columns[requirement.columns[j]] then
                    missingColumns[#missingColumns + 1] = requirement.columns[j]
                end
            end
            if #missingColumns > 0 then
                print(("^1[illenium-appearance] Table `%s` uses an outdated schema (missing column(s): %s). Back up and drop or rename the old `%s` table, then import sql/%s.^0"):format(requirement.table, table.concat(missingColumns, ", "), requirement.table, requirement.file))
            else
                -- Collection data makes outfit JSON longer than the old varchar(1000/1500) columns allow
                for j = 1, #(requirement.widenColumns or {}) do
                    local name = requirement.widenColumns[j]
                    if columns[name] == "varchar" then
                        local alter = ("ALTER TABLE `%s` MODIFY COLUMN `%s` text DEFAULT NULL"):format(requirement.table, name)
                        if pcall(MySQL.query.await, alter) then
                            print(("^2[illenium-appearance] Changed column `%s` of table `%s` to text.^0"):format(name, requirement.table))
                        else
                            print(("^1[illenium-appearance] Could not change column `%s` of table `%s` to text. Run manually: %s;^0"):format(name, requirement.table, alter))
                        end
                    end
                end
                for j = 1, #(requirement.addColumns or {}) do
                    local column = requirement.addColumns[j]
                    if not columns[column.name] then
                        local alter = ("ALTER TABLE `%s` ADD COLUMN `%s` %s"):format(requirement.table, column.name, column.definition)
                        if pcall(MySQL.query.await, alter) then
                            print(("^2[illenium-appearance] Added column `%s` to table `%s`.^0"):format(column.name, requirement.table))
                        else
                            print(("^1[illenium-appearance] Could not add column `%s` to table `%s`. Run manually: %s;^0"):format(column.name, requirement.table, alter))
                        end
                    end
                end
            end
        end
    end
end)
