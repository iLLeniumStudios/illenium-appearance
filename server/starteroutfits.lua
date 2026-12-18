-- Starter outfits (Config.StarterOutfits): outfits admins pick from their current look with /<command>, offered during
-- character creation (client/editor.lua, NUI feature starterOutfits). Idea from MasiahTech/Citgo-Appearance-V2 (no license:
-- reimplemented, stored in the starter_outfits table instead of KVP).
if not Config.StarterOutfits.enabled then
    return
end

local MAX_NAME_LENGTH = 50 -- starter_outfits.name is varchar(50)
local MAX_OUTFIT_JSON_LENGTH = 60000 -- components / props columns are text (65535 bytes)
local GENDERS = { mp_m_freemode_01 = "male", mp_f_freemode_01 = "female" }

local cache -- every starter outfit with decoded clothes; nil until read and after every change

local function getStarterOutfits()
    if not cache then
        local outfits = {}
        local rows = Database.StarterOutfits.GetAll() or {}
        for i = 1, #rows do
            local row = rows[i]
            outfits[i] = {
                id = row.id,
                name = row.name,
                model = row.model,
                components = json.decode(row.components),
                props = json.decode(row.props)
            }
        end
        cache = outfits
    end
    return cache
end

-- lib.addCommand grants `command.<name>` to Config.StarterOutfits.adminGroup; the events below require the same ace
local function canManage(src)
    return IsPlayerAceAllowed(src, ("command.%s"):format(Config.StarterOutfits.command))
end

local function notify(src, key, notifyType, ...)
    lib.notify(src, {
        title = _L(("starterOutfits.%s.title"):format(key)),
        description = string.format(_L(("starterOutfits.%s.description"):format(key)), ...),
        type = notifyType,
        position = Config.NotifyOptions.position
    })
end

-- The starter outfits for a ped model; any player may read them (they only become clothes through the creation save)
lib.callback.register("illenium-appearance:server:getStarterOutfits", function(_, model)
    local outfits = {}
    if type(model) ~= "string" then
        return outfits
    end
    local all = getStarterOutfits()
    for i = 1, #all do
        if all[i].model == model then
            outfits[#outfits + 1] = all[i]
        end
    end
    return outfits
end)

lib.addCommand(Config.StarterOutfits.command, {
    help = _L("commands.starteroutfits.title"),
    restricted = Config.StarterOutfits.adminGroup
}, function(source)
    local outfits = {}
    local all = getStarterOutfits()
    for i = 1, #all do
        outfits[i] = { id = all[i].id, name = all[i].name, model = all[i].model }
    end
    TriggerClientEvent("illenium-appearance:client:starterOutfitsMenu", source, outfits)
end)

RegisterNetEvent("illenium-appearance:server:addStarterOutfit", function(name, model, components, props)
    local src = source
    if not canManage(src) then
        return
    end
    local length = type(name) == "string" and utf8.len(name)
    local outfit = Validation.SanitizeAppearance({ model = model, components = components, props = props }, { partial = true })
    if not length or length < 1 or length > MAX_NAME_LENGTH or not outfit or type(outfit.model) ~= "string"
        or not outfit.components or not outfit.props then
        notify(src, "failed", "error")
        return
    end
    local componentsJson, propsJson = json.encode(outfit.components), json.encode(outfit.props)
    if #componentsJson > MAX_OUTFIT_JSON_LENGTH or #propsJson > MAX_OUTFIT_JSON_LENGTH
        or not Database.StarterOutfits.Add(name, GENDERS[outfit.model] or "other", outfit.model, componentsJson, propsJson) then
        notify(src, "failed", "error")
        return
    end
    cache = nil
    notify(src, "added", "success", name)
end)

RegisterNetEvent("illenium-appearance:server:deleteStarterOutfit", function(id)
    local src = source
    id = Validation.ToInteger(id)
    if not id or not canManage(src) then
        return
    end
    local name
    local all = getStarterOutfits()
    for i = 1, #all do
        if all[i].id == id then
            name = all[i].name
            break
        end
    end
    if not name then
        return
    end
    Database.StarterOutfits.DeleteByID(id)
    cache = nil
    notify(src, "deleted", "inform", name)
end)
