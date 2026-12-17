-- ESX and ox_core have no management resource integration: bosses open the menu with this command
if not (Framework.ESX() or Framework.Ox()) then return end

if Config.BossManagedOutfits then
    lib.addCommand("bossmanagedoutfits", { help = _L("commands.bossmanagedoutfits.title"), }, function(source)
        if not Framework.IsBoss(source, "Job") then
            return
        end

        TriggerClientEvent("illenium-appearance:client:OutfitManagementMenu", source, {
            type = "Job"
        })
    end)
end
