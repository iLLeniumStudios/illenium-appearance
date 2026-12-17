if not Config.BossManagedOutfits then return end

if not Management.IsQBX() then return end

function Management.AddItems()
    local menuItem = {
        title = _L("outfitManagement.title"),
        icon = "fa-solid fa-shirt",
        event = "illenium-appearance:client:OutfitManagementMenu",
        args = {}
    }
    menuItem.description = _L("outfitManagement.jobText")
    menuItem.args.type = "Job"
    Management.ItemIDs.Boss = exports[Management.ResourceName]:AddBossMenuItem(menuItem)

    menuItem.description = _L("outfitManagement.gangText")
    menuItem.args.type = "Gang"
    Management.ItemIDs.Gang = exports[Management.ResourceName]:AddGangMenuItem(menuItem)
end

-- qbx_management only registers the qb-bossmenu/qb-gangmenu events while the qb bridge is enabled; its OpenBossMenu export always exists
function Management.AddBackMenuItem(managementMenu, args)
    local groupType = string.lower(args.type)

    managementMenu.options[#managementMenu.options+1] = {
        title = _L("menu.returnTitle"),
        icon = "fa-solid fa-angle-left",
        onSelect = function()
            exports[Management.ResourceName]:OpenBossMenu(groupType)
        end
    }
end
