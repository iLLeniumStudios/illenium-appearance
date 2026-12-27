-- Taking clothes off other players (Config.ClothingItems.stealing; README "Clothing items"). The server decides who may be
-- robbed (victim state, distance, owned pieces) and enforces the duration; this only offers the interaction.
local settings = Config.ClothingItems
local stealing = settings.stealing

if not settings.enabled or not stealing.enabled then return end

local function notify(key, notifyType)
    Interface.notify({ title = _L("clothingItems.steal.title"), description = _L(key), type = notifyType, position = Config.NotifyOptions.position })
end

local function takePiece(victim, piece)
    local done = Interface.progressBar({
        duration = stealing.duration,
        label = string.format(_L("clothingItems.steal.progress"), piece.label),
        canCancel = true,
        useWhileDead = false,
        disable = { move = true, car = true, combat = true },
        anim = { dict = "anim@gangops@facility@servers@bodysearch@", clip = "player_search" },
    })
    if done then
        lib.callback.await("illenium-appearance:server:stealClothing", false, victim, piece.kind, piece.id)
    end
end

-- Opens the list of pieces the player may take from `victim` (a server id); exported for radial menus and other resources
local function openStealMenu(victim)
    if not client.hasItemInventory() or cache.vehicle then
        return
    end
    local pieces = lib.callback.await("illenium-appearance:server:getStealableClothing", false, victim)
    if not pieces then
        notify("clothingItems.steal.refused", "error")
        return
    end
    if #pieces == 0 then
        notify("clothingItems.steal.nothing", "inform")
        return
    end
    local options = {}
    for _, piece in ipairs(pieces) do
        options[#options + 1] = {
            title = piece.label,
            icon = "hand",
            onSelect = function()
                takePiece(victim, piece)
            end
        }
    end
    Interface.registerContext({ id = "illenium_appearance_steal_menu", title = _L("clothingItems.steal.title"), options = options })
    Interface.showContext("illenium_appearance_steal_menu")
end

exports("openStealClothingMenu", openStealMenu)

local function serverIdOf(entity)
    local player = NetworkGetPlayerIndexFromPed(entity)
    return player ~= -1 and GetPlayerServerId(player) or nil
end

CreateThread(function()
    if GetResourceState("ox_target") == "started" then
        exports.ox_target:addGlobalPlayer({
            {
                name = "illenium_appearance_steal_clothing",
                icon = "fas fa-shirt",
                label = _L("clothingItems.steal.target"),
                distance = stealing.distance,
                onSelect = function(data)
                    local victim = serverIdOf(data.entity)
                    if victim then
                        openStealMenu(victim)
                    end
                end
            }
        })
    elseif GetResourceState("qb-target") == "started" then
        exports["qb-target"]:AddGlobalPlayer({
            options = {
                {
                    icon = "fas fa-shirt",
                    label = _L("clothingItems.steal.target"),
                    action = function(entity)
                        local victim = serverIdOf(entity)
                        if victim then
                            openStealMenu(victim)
                        end
                    end
                }
            },
            distance = stealing.distance
        })
    end
end)
