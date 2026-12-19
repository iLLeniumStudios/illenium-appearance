-- Issued outfits (Config.IssuedOutfits): on character load the server takes back issued items the character may no
-- longer wear (left the group, lower grade). Handing out and wearing run on the server (server/issuedoutfits.lua).
if not Config.IssuedOutfits.enabled then return end

AddEventHandler("illenium-appearance:client:appearanceApplied", function(_, source)
    if source == "load" and client.hasItemInventory() then
        TriggerServerEvent("illenium-appearance:server:issuedOutfitsLoaded")
    end
end)
