if not Config.BossManagedOutfits then return end

-- ox_core: the boss menu of Config.OxManagementResource (illenium-jobs by default) gets the outfit management item.
-- Who counts as a boss is decided on the server (Framework.IsBoss: the group's highest grade, or the manageOutfits
-- group permission that illenium-jobs grants its boss grades).
if not Management.IsOx() then return end

local client = client

local function managementStarted()
    return GetResourceState(Management.ResourceName) == "started"
end

local function menuItem(mType, description)
    return {
        title = _L("outfitManagement.title"),
        description = description,
        icon = "fa-solid fa-shirt",
        event = "illenium-appearance:client:OutfitManagementMenu",
        args = { type = mType }
    }
end

function Management.RemoveItems()
    if not managementStarted() then return end

    if Management.ItemIDs.Boss then
        exports[Management.ResourceName]:RemoveBossMenuItem(Management.ItemIDs.Boss)
    end
    if Management.ItemIDs.Gang then
        exports[Management.ResourceName]:RemoveGangMenuItem(Management.ItemIDs.Gang)
    end
    Management.ItemIDs.Boss = nil
    Management.ItemIDs.Gang = nil
end

function Management.AddItems()
    if not managementStarted() then return end

    -- Called on every character load: replace the items instead of adding them twice
    Management.RemoveItems()
    Management.ItemIDs.Boss = exports[Management.ResourceName]:AddBossMenuItem(menuItem("Job", _L("outfitManagement.jobText")))
    Management.ItemIDs.Gang = exports[Management.ResourceName]:AddGangMenuItem(menuItem("Gang", _L("outfitManagement.gangText")))
end

function Management.AddBackMenuItem(managementMenu, args)
    if not managementStarted() then return end

    local groupType = string.lower(args.type)
    managementMenu.options[#managementMenu.options + 1] = {
        title = _L("menu.returnTitle"),
        icon = "fa-solid fa-angle-left",
        action = true,
        onSelect = function()
            exports[Management.ResourceName]:OpenBossMenu(groupType)
        end
    }
end

-- The management resource forgets its menu items when it restarts: add them again for the loaded character
AddEventHandler("onClientResourceStart", function(resource)
    if resource == Management.ResourceName and client.citizenid then
        Management.ItemIDs.Boss = nil
        Management.ItemIDs.Gang = nil
        Management.AddItems()
    end
end)
