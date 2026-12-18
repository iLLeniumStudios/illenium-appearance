-- Every ace referenced by Config.Aces, Config.Peds, Config.Blacklist, Config.Whitelist and the per-store blacklist/whitelist
local function collectAces()
    local aces, seen = {}, {}

    local function addAces(list)
        if type(list) ~= "table" then
            return
        end
        for i = 1, #list do
            local ace = list[i]
            if type(ace) == "string" and not seen[ace] then
                seen[ace] = true
                aces[#aces + 1] = ace
            end
        end
    end

    local function addEntryAces(entries)
        if type(entries) ~= "table" then
            return
        end
        for i = 1, #entries do
            addAces(entries[i].aces)
        end
    end

    local function addGroupAces(group)
        if type(group) ~= "table" then
            return
        end
        for _, entries in pairs(group) do
            addEntryAces(entries)
        end
    end

    -- { male = { hair = {...}, components = { slot = {...} }, props = { slot = {...} } }, female = ... }
    local function addListAces(lists)
        if type(lists) ~= "table" then
            return
        end
        for _, genderSettings in pairs(lists) do
            addEntryAces(genderSettings.hair)
            addGroupAces(genderSettings.components)
            addGroupAces(genderSettings.props)
        end
    end

    addAces(Config.Aces)
    addEntryAces(Config.Peds and Config.Peds.pedConfig)
    addListAces(Config.Blacklist)
    addListAces(Config.Whitelist)
    for i = 1, #Config.Stores do
        addListAces(Config.Stores[i].blacklist)
        addListAces(Config.Stores[i].whitelist)
    end

    return aces
end

local referencedAces = collectAces()

lib.callback.register("illenium-appearance:server:GetPlayerAces", function(source)
    local allowedAces = {}
    for i = 1, #referencedAces do
        local ace = referencedAces[i]
        if IsPlayerAceAllowed(source, ace) then
            allowedAces[#allowedAces + 1] = ace
        end
    end
    return allowedAces
end)
