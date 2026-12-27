local client = client
local reloadSkinTimer = GetGameTimer()

local function LoadPlayerUniform(reset)
    if reset then
        TriggerServerEvent("illenium-appearance:server:syncUniform", nil)
        return
    end
    lib.callback("illenium-appearance:server:getUniform", false, function(uniformData)
        if not uniformData then
            return
        end
        if Config.BossManagedOutfits then
            local result
            if uniformData.group then
                -- A group outfit (exports getGroupOutfits / openGroupOutfits): nil once the player left the group
                result = GetGroupOutfits(uniformData.group, uniformData.type == "Gang" and "gang" or "job")
            else
                -- manage = true: a boss may wear an outfit outside their own rank range (the server checks IsBoss)
                result = lib.callback.await("illenium-appearance:server:getManagementOutfits", false, uniformData.type, Framework.GetGender(), true)
            end
            result = result or {}
            local uniform = nil
            for i = 1, #result, 1 do
                if result[i].name == uniformData.name then
                    uniform = {
                        type = uniformData.type,
                        group = uniformData.group,
                        name = result[i].name,
                        model = result[i].model,
                        components = result[i].components,
                        props = result[i].props,
                        disableSave = true,
                    }
                    break
                end
            end

            if not uniform then
                TriggerServerEvent("illenium-appearance:server:syncUniform", nil) -- Uniform doesn't exist anymore
                return
            end

            TriggerEvent("illenium-appearance:client:changeOutfit", uniform)
        else
            local outfits = Config.Outfits[uniformData.jobName][uniformData.gender]
            local uniform = nil
            for i = 1, #outfits, 1 do
                if outfits[i].name == uniformData.label then
                    uniform = outfits[i]
                    break
                end
            end

            if not uniform then
                TriggerServerEvent("illenium-appearance:server:syncUniform", nil) -- Uniform doesn't exist anymore
                return
            end

            uniform.jobName = uniformData.jobName
            uniform.gender = uniformData.gender

            TriggerEvent("illenium-appearance:client:loadJobOutfit", uniform)
        end
    end)
end

function InitAppearance()
    Framework.UpdatePlayerData()
    lib.callback("illenium-appearance:server:getAppearance", false, function(appearance)
        -- The creation editor may already be open (qbx_properties starts it while the new character loads): leave it alone
        if client.isPlayerCustomizing() then
            return
        end
        if appearance then
            client.applyPlayerAppearance(appearance, "load")
            if Config.PersistUniforms and not client.isAppearanceRequired() then
                LoadPlayerUniform()
            end
        end
        -- Restore only after the (possible) model swap above has completed
        RestorePlayerStats()
    end)
    ResetBlips()
    if Config.BossManagedOutfits then
        Management.AddItems()
    end
end

AddEventHandler("onResourceStart", function(resource)
    if resource == GetCurrentResourceName() then
        InitAppearance()
    end
end)

local function getNewCharacterConfig()
    local config = GetDefaultConfig()
    config.enableExit   = false

    config.ped          = Config.NewCharacterSections.Ped
    config.headBlend    = Config.NewCharacterSections.HeadBlend
    config.faceFeatures = Config.NewCharacterSections.FaceFeatures
    config.headOverlays = Config.NewCharacterSections.HeadOverlays
    config.components   = Config.NewCharacterSections.Components
    config.props        = Config.NewCharacterSections.Props
    config.tattoos      = not Config.RCoreTattoosCompatibility and Config.NewCharacterSections.Tattoos
    config.starterOutfits = Config.StarterOutfits.enabled and config.components
    config.clothingItemsMode = "free" -- Config.ClothingItems: creation never needs owned pieces
    config.menu = "creation"

    return config
end

function SetInitialClothes(initial)
    client.setPlayerModel(initial.Model)
    -- Fix for tattoo's appearing when creating a new character
    local ped = cache.ped
    client.setPedTattoos(ped, {})
    client.setPedComponents(ped, initial.Components)
    client.setPedProps(ped, initial.Props)
    client.setPedHair(ped, initial.Hair, {})
    ClearPedDecorations(ped)
end

function InitializeCharacter(gender, onSubmit, onCancel)
    SetInitialClothes(Config.InitialPlayerClothes[gender])
    local config = getNewCharacterConfig()
    TriggerServerEvent("illenium-appearance:server:ChangeRoutingBucket")
    client.startPlayerCustomization(function(appearance, outcome)
        if (appearance) then
            TriggerServerEvent("illenium-appearance:server:saveAppearance", appearance)
            if onSubmit then
                onSubmit()
            end
        elseif onCancel then
            -- outcome "cancelled": the player left the creation (Leave when the editor failed to load)
            onCancel(outcome)
        end
        Framework.CachePed()
        TriggerServerEvent("illenium-appearance:server:ResetRoutingBucket")
    end, config)
end

local FREEMODE_ONLY_SHOPS = { barber = true, tattoo = true, surgeon = true }

-- storeIndex: index into Config.Stores when opened at a store (zones, targets, radial); nil uses the default prices
function OpenShop(config, isPedMenu, shopType, storeIndex)
    -- Head blend, overlays and tattoos only exist on the freemode peds; addon/story peds would get an empty menu. The
    -- clothing shop and the full menu (ped selection, e.g. qb-clothing:client:openMenu) work on any ped
    if not isPedMenu and FREEMODE_ONLY_SHOPS[shopType] and not client.isPedFreemodeModel(cache.ped) then
        Interface.notify({
            title = _L("purchase.notFreemode.title"),
            description = _L("purchase.notFreemode.description"),
            type = "error",
            position = Config.NotifyOptions.position
        })
        return
    end
    local store = not isPedMenu and type(storeIndex) == "number" and Config.Stores[storeIndex]
    storeIndex = store and store.type == shopType and storeIndex or nil
    config.storeIndex = storeIndex
    -- Config.ClothingItems: the clothing shop sells pieces; the ped menu is free
    config.clothingItemsMode = isPedMenu and "free" or "shop"
    -- Which editor this is (NUI appearance_display.menu, Config.CreatorDrafts, cart quotes)
    config.menu = isPedMenu and "pedMenu" or shopType
    config.shopType = not isPedMenu and shopType or nil

    lib.callback("illenium-appearance:server:hasMoney", false, function(hasMoney, money, reason)
        -- Config.PurchaseRequiresStore: refuse up front instead of after the player edited everything
        if not hasMoney and not isPedMenu and reason == "notAtStore" then
            Interface.notify({
                title = _L("purchase.store.notAtStore.title"),
                description = _L("purchase.store.notAtStore.description"),
                type = "error",
                position = Config.NotifyOptions.position
            })
            return
        end
        -- Staff change the store, they do not shop; a purchase after that is refused by the server
        if not hasMoney and not isPedMenu and not config.staffMode then
            Interface.notify({
                title = "Cannot Enter Shop",
                description = "Not enough cash. Need $" .. money,
                type = "error",
                position = Config.NotifyOptions.position
            })
            return
        end

        -- Look on entering the shop (may be an unsaved uniform); restored if the purchase fails
        local appearanceBeforeShop = client.getPedAppearance(cache.ped)

        client.startPlayerCustomization(function(appearance)
            if appearance then
                if isPedMenu then
                    TriggerServerEvent("illenium-appearance:server:saveAppearance", appearance)
                elseif lib.callback.await("illenium-appearance:server:purchaseAppearance", false, appearance, shopType, storeIndex, client.takePaymentAccount()) then
                    TriggerEvent("illenium-appearance:client:shopPurchased", {
                        shopType = shopType,
                        storeIndex = storeIndex,
                        previousAppearance = appearanceBeforeShop,
                        appearance = appearance
                    })
                else
                    BackupPlayerStats()
                    client.setPlayerAppearance(appearanceBeforeShop)
                    RestorePlayerStats()
                end
            else
                Interface.notify({
                    title = _L("cancelled.title"),
                    description = _L("cancelled.description"),
                    type = "inform",
                    position = Config.NotifyOptions.position
                })
            end
            Framework.CachePed()
        end, config)
    end, shopType, storeIndex)
end

-- staff: the editor opens in staff mode
local function OpenClothingShop(isPedMenu, storeIndex, staff)
    local config = GetDefaultConfig()
    config.staffMode = staff == true or nil
    config.components = true
    config.props = true

    if isPedMenu then
        config.ped = true
        config.headBlend = true
        config.faceFeatures = true
        config.headOverlays = true
        config.tattoos = not Config.RCoreTattoosCompatibility and true
    elseif Config.EnablePedsInClothingShops then
        config.ped = true
    end
    OpenShop(config, isPedMenu, "clothing", storeIndex)
end

RegisterNetEvent("illenium-appearance:client:openClothingShop", OpenClothingShop)

local function ImportOutfitCode()
    local response = Interface.inputDialog(_L("outfits.import.title"), {
        {
            type = "input",
            label = _L("outfits.import.name.label"),
            placeholder = _L("outfits.import.name.placeholder"),
            default = _L("outfits.import.name.default"),
            required = true
        },
        {
            type = "input",
            label = _L("outfits.import.code.label"),
            placeholder = "XXXXXXXXXXXX",
            required = true
        }
    })

    if not response then
        return
    end

    local outfitName = response[1]
    local outfitCode = response[2]
    if outfitCode ~= nil then
        Wait(500)
        local success = lib.callback.await("illenium-appearance:server:importOutfitCode", false, outfitName, outfitCode)
        local key = success and "success" or "failure"
        Interface.notify({
            title = _L(("outfits.import.%s.title"):format(key)),
            description = _L(("outfits.import.%s.description"):format(key)),
            type = success and "success" or "error",
            position = Config.NotifyOptions.position
        })
    end
end

RegisterNetEvent("illenium-appearance:client:importOutfitCode", ImportOutfitCode)

local function ShowOutfitCode(id)
    local code = lib.callback.await("illenium-appearance:server:generateOutfitCode", false, id)
    if not code then
        Interface.notify({
            title = _L("outfits.generate.failure.title"),
            description = _L("outfits.generate.failure.description"),
            type = "error",
            position = Config.NotifyOptions.position
        })
        return
    end
    lib.setClipboard(code)
    Interface.inputDialog(_L("outfits.generate.success.title"), {
        {
            type = "input",
            label = _L("outfits.generate.success.description"),
            default = code,
            disabled = true
        }
    })
end

RegisterNetEvent("illenium-appearance:client:generateOutfitCode", ShowOutfitCode)

-- The name for a new outfit, nil when the player changed their mind
local function AskOutfitName()
    local response = Interface.inputDialog(_L("outfits.save.title"), {
        {
            type = "input",
            label = _L("outfits.save.name.label"),
            placeholder = _L("outfits.save.name.placeholder"),
            required = true
        }
    })
    return response and response[1]
end

RegisterNetEvent("illenium-appearance:client:saveOutfit", function()
    local outfitName = AskOutfitName()
    if outfitName then
        Wait(500)
        lib.callback("illenium-appearance:server:getOutfits", false, function(outfits)
            outfits = outfits or {}
            local outfitExists = false
            for i = 1, #outfits, 1 do
                if outfits[i].name:lower() == outfitName:lower() then
                    outfitExists = true
                    break
                end
            end

            if outfitExists then
                Interface.notify({
                    title = _L("outfits.save.failure.title"),
                    description = _L("outfits.save.failure.description"),
                    type = "error",
                    position = Config.NotifyOptions.position
                })
                return
            end

            local pedModel = client.getPedModel(cache.ped)
            local pedComponents = client.getPedComponents(cache.ped)
            local pedProps = client.getPedProps(cache.ped)

            -- Hair and makeup (Config.OutfitsIncludeHairAndMakeup) come from the saved appearance on the server
            TriggerServerEvent("illenium-appearance:server:saveOutfit", outfitName, pedModel, pedComponents, pedProps)
        end)
    end
end)

RegisterNetEvent('illenium-appearance:client:updateOutfit', function(outfitID)
    if not outfitID then return end

    lib.callback("illenium-appearance:server:getOutfits", false, function(outfits)
        outfits = outfits or {}
        local outfitExists = false
        for i = 1, #outfits, 1 do
            if outfits[i].id == outfitID then
                outfitExists = true
                break
            end
        end

        if not outfitExists then
            Interface.notify({
                title = _L("outfits.update.failure.title"),
                description = _L("outfits.update.failure.description"),
                type = "error",
                position = Config.NotifyOptions.position
            })
            return
        end

        local pedModel = client.getPedModel(cache.ped)
        local pedComponents = client.getPedComponents(cache.ped)
        local pedProps = client.getPedProps(cache.ped)

        TriggerServerEvent("illenium-appearance:server:updateOutfit", outfitID, pedModel, pedComponents, pedProps)
    end)
end)

-- An empty ox_lib context menu shows nothing at all, so say why
local function AddNoOutfitsOption(menu)
    if #menu.options == 0 then
        menu.options[1] = {
            title = _L("outfits.none"),
            disabled = true
        }
    end
end

local OUTFIT_MENU_ICONS = {
    shop = "fa-solid fa-bag-shopping",
    change = "fa-solid fa-shirt",
    update = "fa-solid fa-pen-to-square",
    save = "fa-solid fa-floppy-disk",
    rename = "fa-solid fa-i-cursor",
    share = "fa-solid fa-share-nodes",
    code = "fa-solid fa-qrcode",
    import = "fa-solid fa-file-import",
    pack = "fa-solid fa-suitcase",
    delete = "fa-solid fa-trash-can",
    work = "fa-solid fa-briefcase",
    civilian = "fa-solid fa-user",
    staff = "fa-solid fa-sliders"
}

-- Sets the icon and its colour (Config.OutfitMenuIconColors) of an outfit menu action on a context menu option
local function WithOutfitIcon(option, action)
    option.icon = OUTFIT_MENU_ICONS[action]
    option.iconColor = Config.OutfitMenuIconColors and Config.OutfitMenuIconColors[action] or nil
    return option
end

-- One entry per saved outfit, sorted by name; selecting one calls onSelect(outfit)
local function RegisterOutfitListMenu(id, parent, title, outfits, action, onSelect)
    local menu = {
        id = id,
        title = title,
        menu = parent,
        options = {}
    }
    for i = 1, #outfits, 1 do
        local outfit = outfits[i]
        menu.options[i] = WithOutfitIcon({
            title = outfit.name,
            description = outfit.model,
            onSelect = function()
                onSelect(outfit)
            end
        }, action)
    end

    table.sort(menu.options, function(a, b)
        return a.title < b.title
    end)

    AddNoOutfitsOption(menu)
    Interface.registerContext(menu)
end

-- True when the outfit got its new name
local function RenameOutfit(outfit)
    local response = Interface.inputDialog(string.format(_L("outfits.rename.dialogTitle"), outfit.name), {
        {
            type = "input",
            label = _L("outfits.save.name.label"),
            default = outfit.name,
            required = true,
            max = 50
        }
    })
    if not response or not response[1] then
        return
    end
    local success, reason = lib.callback.await("illenium-appearance:server:renameOutfit", false, outfit.id, response[1])
    if success then
        Interface.notify({
            title = _L("outfits.rename.success.title"),
            description = string.format(_L("outfits.rename.success.description"), response[1]),
            type = "success",
            position = Config.NotifyOptions.position
        })
        return true
    end
    local key = reason == "exists" and "exists" or "failure"
    Interface.notify({
        title = _L(("outfits.rename.%s.title"):format(key)),
        description = _L(("outfits.rename.%s.description"):format(key)),
        type = "error",
        position = Config.NotifyOptions.position
    })
end

-- Offers a copy of the outfit to a nearby player; the server checks the distance again and asks the player to accept
local function ShareOutfit(outfit)
    local nearbyPlayers = lib.getNearbyPlayers(GetEntityCoords(cache.ped), Config.OutfitSharing.distance, false)
    if #nearbyPlayers == 0 then
        Interface.notify({
            title = _L("outfits.share.noPlayers.title"),
            description = _L("outfits.share.noPlayers.description"),
            type = "error",
            position = Config.NotifyOptions.position
        })
        return
    end
    local options = {}
    for i = 1, #nearbyPlayers do
        local serverID = GetPlayerServerId(nearbyPlayers[i].id)
        options[i] = {
            value = tostring(serverID),
            label = ("%s (%d)"):format(GetPlayerName(nearbyPlayers[i].id), serverID)
        }
    end
    local response = Interface.inputDialog(string.format(_L("outfits.share.dialogTitle"), outfit.name), {
        {
            type = "select",
            label = _L("outfits.share.playerLabel"),
            options = options,
            default = options[1].value,
            required = true
        }
    })
    if not response or not response[1] then
        return
    end
    TriggerServerEvent("illenium-appearance:server:shareOutfit", outfit.id, tonumber(response[1]))
end

-- What illenium-appearance:client:changeOutfit takes; mType: a work outfit, worn without saving it
local function OutfitWearArgs(outfit, mType)
    return {
        type = mType,
        name = outfit.name,
        model = outfit.model,
        components = outfit.components,
        props = outfit.props,
        hair = outfit.hair,
        headOverlays = outfit.headOverlays,
        disableSave = mType and true or false
    }
end

local function RegisterChangeOutfitMenu(id, parent, outfits, mType)
    local changeOutfitMenu = {
        id = id,
        title = _L("outfits.change.title"),
        menu = parent,
        options = {}
    }
    for i = 1, #outfits, 1 do
        changeOutfitMenu.options[#changeOutfitMenu.options + 1] = WithOutfitIcon({
            title = outfits[i].name,
            description = outfits[i].model,
            event = "illenium-appearance:client:changeOutfit",
            args = OutfitWearArgs(outfits[i], mType)
        }, "change")
    end

    table.sort(changeOutfitMenu.options, function(a, b)
        return a.title < b.title
    end)

    AddNoOutfitsOption(changeOutfitMenu)
    Interface.registerContext(changeOutfitMenu)
end

-- Asks before deleting: deleteEvent receives the outfit id. True when it was deleted
local function ConfirmDeleteOutfit(outfit, deleteEvent)
    local result = Interface.alertDialog({
        header = _L("outfits.delete.confirm.title"),
        content = string.format(_L("outfits.delete.confirm.description"), outfit.name),
        centered = true,
        cancel = true,
        labels = {
            confirm = _L("outfits.delete.confirm.confirm"),
            cancel = _L("outfits.delete.confirm.cancel")
        }
    })
    if result == "confirm" then
        TriggerEvent(deleteEvent, outfit.id)
        return true
    end
    return false
end

local function RegisterDeleteOutfitMenu(id, parent, outfits, deleteEvent)
    local deleteOutfitMenu = {
        id = id,
        title = _L("outfits.delete.title"),
        menu = parent,
        options = {}
    }

    table.sort(outfits, function(a, b)
        return a.name < b.name
    end)

    for i = 1, #outfits, 1 do
        local outfit = outfits[i]
        deleteOutfitMenu.options[#deleteOutfitMenu.options + 1] = WithOutfitIcon({
            title = string.format(_L("outfits.delete.item.title"), outfit.name),
            description = string.format(_L("outfits.delete.item.description"), outfit.model, (outfit.gender and (" - Gender: " .. outfit.gender) or "")),
            onSelect = function()
                ConfirmDeleteOutfit(outfit, deleteEvent)
            end
        }, "delete")
    end

    AddNoOutfitsOption(deleteOutfitMenu)
    Interface.registerContext(deleteOutfitMenu)
end

RegisterNetEvent("illenium-appearance:client:OutfitManagementMenu", function(args)
    -- Bosses manage every outfit of their group, including ones outside their own grade range
    local outfits = lib.callback.await("illenium-appearance:server:getManagementOutfits", false, args.type, Framework.GetGender(), true) or {}
    if Interface.drawsMenus() then
        OutfitMenu.openManagement(args, outfits)
        return
    end
    local managementMenuID = "illenium_appearance_outfit_management_menu"
    local changeManagementOutfitMenuID = "illenium_appearance_change_management_outfit_menu"
    local deleteManagementOutfitMenuID = "illenium_appearance_delete_management_outfit_menu"

    RegisterChangeOutfitMenu(changeManagementOutfitMenuID, managementMenuID, outfits, args.type)
    RegisterDeleteOutfitMenu(deleteManagementOutfitMenuID, managementMenuID, outfits, "illenium-appearance:client:DeleteManagementOutfit")
    local managementMenu = {
        id = managementMenuID,
        title = string.format(_L("outfits.manage.title"), args.type),
        options = {
            WithOutfitIcon({
                title = _L("outfits.change.title"),
                description = string.format(_L("outfits.change.description"), args.type),
                menu = changeManagementOutfitMenuID,
            }, "change"),
            WithOutfitIcon({
                title = _L("outfits.save.menuTitle"),
                description = string.format(_L("outfits.save.menuDescription"), args.type),
                event = "illenium-appearance:client:SaveManagementOutfit",
                args = args.type
            }, "save"),
            WithOutfitIcon({
                title = _L("outfits.delete.title"),
                description = string.format(_L("outfits.delete.description"), args.type),
                menu = deleteManagementOutfitMenuID,
            }, "delete")
        }
    }

    Management.AddBackMenuItem(managementMenu, args)

    Interface.registerContext(managementMenu)
    Interface.showContext(managementMenuID)
end)

RegisterNetEvent("illenium-appearance:client:SaveManagementOutfit", function(mType)
    local outfitData = {
        Type = mType,
        Model = client.getPedModel(cache.ped),
        Components = client.getPedComponents(cache.ped),
        Props = client.getPedProps(cache.ped)
    }

    local rankValues

    if mType == "Job" then
        outfitData.JobName = client.job.name
        rankValues = Framework.GetRankInputValues("job")

    else
        outfitData.JobName = client.gang.name
        rankValues = Framework.GetRankInputValues("gang")
    end

    local dialogResponse = Interface.inputDialog(_L("outfits.save.managementTitle"), {
            {
                label = _L("outfits.save.name.label"),
                type = "input",
                required = true
            },
            {
                label = _L("outfits.save.gender.label"),
                type = "select",
                options = {
                    {
                        label = _L("outfits.save.gender.male"), value = "male"
                    },
                    {
                        label = _L("outfits.save.gender.female"), value = "female"
                    }
                },
                default = "male",
            },
            {
                label = _L("outfits.save.rank.label"),
                type = "select",
                options = rankValues,
                default = "0"
            },
            {
                label = _L("outfits.save.rank.maxLabel"),
                description = _L("outfits.save.rank.maxDescription"),
                type = "select",
                options = rankValues,
                clearable = true
            }
        })

    if not dialogResponse then
        return
    end


    outfitData.Name = dialogResponse[1]
    outfitData.Gender = dialogResponse[2]
    outfitData.MinRank = tonumber(dialogResponse[3])
    outfitData.MaxRank = tonumber(dialogResponse[4])

    if outfitData.MaxRank and outfitData.MinRank and outfitData.MaxRank < outfitData.MinRank then
        Interface.notify({
            title = _L("outfits.save.rank.invalid.title"),
            description = _L("outfits.save.rank.invalid.description"),
            type = "error",
            position = Config.NotifyOptions.position
        })
        return
    end

    TriggerServerEvent("illenium-appearance:server:saveManagementOutfit", outfitData)

end)

local function RegisterWorkOutfitsListMenu(id, parent, menuData)
    local menu = {
        id = id,
        menu = parent,
        title = _L("jobOutfits.title"),
        options = {}
    }
    local event = "illenium-appearance:client:loadJobOutfit"
    if Config.BossManagedOutfits then
        event = "illenium-appearance:client:changeOutfit"
    end
    local canIssue = Config.IssuedOutfits.enabled and client.hasItemInventory()
    if menuData then
        for _, v in pairs(menuData) do
            menu.options[#menu.options + 1] = WithOutfitIcon({
                title = v.name,
                event = event,
                args = v
            }, "work")
            -- Config.IssuedOutfits: the same outfit as an item the player can put on later (the server checks everything)
            if canIssue then
                menu.options[#menu.options + 1] = WithOutfitIcon({
                    title = string.format(_L("issuedOutfits.take"), v.name),
                    onSelect = function()
                        client.issueOutfit(v)
                    end
                }, "pack")
            end
        end
    end
    Interface.registerContext(menu)
end

-- Asks the server to hand out a work outfit (an entry of GetPlayerJobOutfits) as an issued item; true when it did
function client.issueOutfit(outfit)
    return lib.callback.await("illenium-appearance:server:issueOutfit", false, {
        group = outfit.groupName or outfit.jobName,
        groupType = outfit.groupType,
        outfitId = outfit.id,
        outfitName = outfit.id == nil and outfit.name or nil
    }) == true
end

-- The server only packs outfits with a supported inventory (Config.Inventory)
local function CanPackOutfits()
    return Config.OutfitBag.enabled and Config.OutfitBag.outfitItem and client.hasItemInventory()
end

-- What client/outfitmenu.lua, the same menus on the own page, shares with these
OutfitMenu.withIcon = WithOutfitIcon
OutfitMenu.wearArgs = OutfitWearArgs
OutfitMenu.rename = RenameOutfit
OutfitMenu.share = ShareOutfit
OutfitMenu.showCode = ShowOutfitCode
OutfitMenu.import = ImportOutfitCode
OutfitMenu.askName = AskOutfitName
OutfitMenu.confirmDelete = ConfirmDeleteOutfit
OutfitMenu.canPack = CanPackOutfits
OutfitMenu.openShop = OpenClothingShop

-- storeIndex: the clothing store (Config.Stores index) the "default" menu was opened at, if any
function OpenMenu(isPedMenu, menuType, menuData, storeIndex)
    -- Config.OutfitsInEditor: work outfits on live figures (client/outfitroom.lua)
    if menuType == "job-outfit" and client.openOutfitRoom("locker", menuData) then
        return
    end

    if Interface.drawsMenus() then
        if menuType == "job-outfit" then
            OutfitMenu.openWork(menuData)
        elseif menuType == "outfit" then
            OutfitMenu.openOutfits()
        else
            OutfitMenu.openStore(isPedMenu, storeIndex)
        end
        return
    end

    local mainMenuID = "illenium_appearance_main_menu"
    local mainMenu = {
        id = mainMenuID
    }
    local menuItems = {}

    local outfits = lib.callback.await("illenium-appearance:server:getOutfits", false) or {}
    local canPack = CanPackOutfits()
    -- The editor shows the outfits of the ped the player is; packing one and outfits of other peds stay in the menu
    local inEditor = menuType == "outfit" and OutfitMenu.allFitPed(outfits)
    if inEditor and not canPack and client.openOutfitRoom("outfits") then
        return
    end
    local changeOutfitMenuID = "illenium_appearance_change_outfit_menu"
    local updateOutfitMenuID = "illenium_appearance_update_outfit_menu"
    local renameOutfitMenuID = "illenium_appearance_rename_outfit_menu"
    local shareOutfitMenuID = "illenium_appearance_share_outfit_menu"
    local packOutfitMenuID = "illenium_appearance_pack_outfit_menu"
    local deleteOutfitMenuID = "illenium_appearance_delete_outfit_menu"
    local generateOutfitCodeMenuID = "illenium_appearance_generate_outfit_code_menu"

    RegisterChangeOutfitMenu(changeOutfitMenuID, mainMenuID, outfits)
    RegisterOutfitListMenu(updateOutfitMenuID, mainMenuID, _L("outfits.update.title"), outfits, "update", function(outfit)
        TriggerEvent("illenium-appearance:client:updateOutfit", outfit.id)
    end)
    RegisterOutfitListMenu(renameOutfitMenuID, mainMenuID, _L("outfits.rename.title"), outfits, "rename", RenameOutfit)
    RegisterDeleteOutfitMenu(deleteOutfitMenuID, mainMenuID, outfits, "illenium-appearance:client:deleteOutfit")
    RegisterOutfitListMenu(generateOutfitCodeMenuID, mainMenuID, _L("outfits.generate.title"), outfits, "code", function(outfit)
        TriggerEvent("illenium-appearance:client:generateOutfitCode", outfit.id)
    end)
    local outfitMenuItems = {
        WithOutfitIcon({
            title = _L("outfits.change.title"),
            description = _L("outfits.change.pDescription"),
            onSelect = function()
                if not inEditor or not client.openOutfitRoom("outfits") then
                    Interface.showContext(changeOutfitMenuID)
                end
            end
        }, "change"),
        WithOutfitIcon({
            title = _L("outfits.update.title"),
            description = _L("outfits.update.description"),
            menu = updateOutfitMenuID
        }, "update"),
        WithOutfitIcon({
            title = _L("outfits.save.menuTitle"),
            description = _L("outfits.save.description"),
            event = "illenium-appearance:client:saveOutfit"
        }, "save"),
        WithOutfitIcon({
            title = _L("outfits.rename.title"),
            description = _L("outfits.rename.description"),
            menu = renameOutfitMenuID
        }, "rename")
    }
    if Config.OutfitSharing.enabled then
        RegisterOutfitListMenu(shareOutfitMenuID, mainMenuID, _L("outfits.share.title"), outfits, "share", ShareOutfit)
        outfitMenuItems[#outfitMenuItems + 1] = WithOutfitIcon({
            title = _L("outfits.share.title"),
            description = _L("outfits.share.description"),
            menu = shareOutfitMenuID
        }, "share")
    end
    if Config.ClothingItems.enabled and client.hasItemInventory() then
        -- client/clothingitems.lua: the editor with the pieces the character owns
        outfitMenuItems[#outfitMenuItems + 1] = WithOutfitIcon({
            title = _L("clothingItems.menu.wardrobe"),
            description = _L("clothingItems.menu.wardrobeDescription"),
            event = "illenium-appearance:client:openWardrobe"
        }, "change")
    end
    outfitMenuItems[#outfitMenuItems + 1] = WithOutfitIcon({
        title = _L("outfits.generate.title"),
        description = _L("outfits.generate.description"),
        menu = generateOutfitCodeMenuID
    }, "code")
    outfitMenuItems[#outfitMenuItems + 1] = WithOutfitIcon({
        title = _L("outfits.import.menuTitle"),
        description = _L("outfits.import.description"),
        event = "illenium-appearance:client:importOutfitCode"
    }, "import")
    -- The server only packs outfits with a supported inventory (Config.Inventory)
    if canPack then
        RegisterOutfitListMenu(packOutfitMenuID, mainMenuID, _L("outfits.pack.title"), outfits, "pack", function(outfit)
            TriggerServerEvent("illenium-appearance:server:packOutfit", outfit.id)
        end)
        outfitMenuItems[#outfitMenuItems + 1] = WithOutfitIcon({
            title = _L("outfits.pack.title"),
            description = _L("outfits.pack.description"),
            menu = packOutfitMenuID
        }, "pack")
    end
    outfitMenuItems[#outfitMenuItems + 1] = WithOutfitIcon({
        title = _L("outfits.delete.title"),
        description = _L("outfits.delete.mDescription"),
        menu = deleteOutfitMenuID
    }, "delete")
    if menuType == "default" then
        local header = string.format(_L("clothing.title"), GetShopCost("clothing", storeIndex))
        if isPedMenu then
            header = _L("clothing.titleNoPrice")
        end
        mainMenu.title = _L("clothing.options.title")
        menuItems[#menuItems + 1] = WithOutfitIcon({
            title = header,
            description = _L("clothing.options.description"),
            onSelect = function()
                OpenClothingShop(isPedMenu, storeIndex)
            end
        }, "shop")
        for i = 0, #outfitMenuItems, 1 do
            menuItems[#menuItems + 1] = outfitMenuItems[i]
        end
    elseif menuType == "outfit" then
        mainMenu.title = _L("clothing.outfits.title")
        for i = 0, #outfitMenuItems, 1 do
            menuItems[#menuItems + 1] = outfitMenuItems[i]
        end
    elseif menuType == "job-outfit" then
        mainMenu.title = _L("clothing.outfits.title")
        menuItems[#menuItems + 1] = WithOutfitIcon({
            title = _L("clothing.outfits.civilian.title"),
            description = _L("clothing.outfits.civilian.description"),
            event = "illenium-appearance:client:reloadSkin",
            args = true
        }, "civilian")

        local workOutfitsMenuID = "illenium_appearance_work_outfits_menu"
        RegisterWorkOutfitsListMenu(workOutfitsMenuID, mainMenuID, menuData)

        menuItems[#menuItems + 1] = WithOutfitIcon({
            title = _L("jobOutfits.title"),
            description = _L("jobOutfits.description"),
            menu = workOutfitsMenuID
        }, "work")
    end
    mainMenu.options = menuItems

    Interface.registerContext(mainMenu)
    Interface.showContext(mainMenuID)
end

RegisterNetEvent("illenium-appearance:client:openClothingShopMenu", function(isPedMenu)
    if type(isPedMenu) == "table" then
        isPedMenu = false
    end
    OpenMenu(isPedMenu, "default")
end)

RegisterNetEvent("illenium-appearance:client:OpenBarberShop", OpenBarberShop)

RegisterNetEvent("illenium-appearance:client:OpenTattooShop", OpenTattooShop)

RegisterNetEvent("illenium-appearance:client:OpenSurgeonShop", OpenSurgeonShop)

RegisterNetEvent("illenium-appearance:client:changeOutfit", function(data)
    if client.isAppearanceLocked() then
        return
    end
    local pedModel = client.getPedModel(cache.ped)
    local appearanceDB
    if pedModel ~= data.model then
        local p = promise.new()
        lib.callback("illenium-appearance:server:getAppearance", false, function(appearance)
            if appearance then
                BackupPlayerStats()
                client.setPlayerAppearance(appearance)
                RestorePlayerStats()
            else
                Interface.notify({
                    title = _L("outfits.change.failure.title"),
                    description = _L("outfits.change.failure.description"),
                    type = "error",
                    position = Config.NotifyOptions.position
                })
            end
            p:resolve(appearance)
        end, data.model)
        appearanceDB = Citizen.Await(p)
    else
        appearanceDB = client.getPedAppearance(cache.ped)
    end
    if appearanceDB then
        client.setPedComponents(cache.ped, data.components)
        client.setPedProps(cache.ped, data.props)
        -- Outfits saved without hair / makeup (or with the option off) keep the current ones
        local includeHairAndMakeup = Config.OutfitsIncludeHairAndMakeup
        client.setPedHair(cache.ped, includeHairAndMakeup and data.hair or appearanceDB.hair, appearanceDB.tattoos)
        if includeHairAndMakeup and data.headOverlays and client.isPedFreemodeModel(cache.ped) then
            -- Overlays that are not stored with the outfit keep their current values
            local headOverlays = pedModel == data.model and appearanceDB.headOverlays or client.getPedAppearance(cache.ped).headOverlays
            for name, overlay in pairs(data.headOverlays) do
                if headOverlays[name] then
                    headOverlays[name] = overlay
                end
            end
            client.setPedHeadOverlays(cache.ped, headOverlays)
        end

        local appearance = client.getPedAppearance(cache.ped)
        if data.disableSave then
            TriggerServerEvent("illenium-appearance:server:syncUniform", {
                type = data.type,
                name = data.name,
                group = data.group -- group outfits (exports getGroupOutfits / openGroupOutfits)
            }) -- Is a uniform
        else
            TriggerServerEvent("illenium-appearance:server:saveAppearance", appearance)
        end
        Framework.CachePed()
        client.appearanceApplied(data.disableSave and "uniform" or "outfit", appearance)
    end
end)

RegisterNetEvent("illenium-appearance:client:DeleteManagementOutfit", function(id)
    TriggerServerEvent("illenium-appearance:server:deleteManagementOutfit", id)
    Interface.notify({
        title = _L("outfits.delete.management.success.title"),
        description = _L("outfits.delete.management.success.description"),
        type = "success",
        position = Config.NotifyOptions.position
    })
end)

RegisterNetEvent("illenium-appearance:client:deleteOutfit", function(id)
    TriggerServerEvent("illenium-appearance:server:deleteOutfit", id)
    Interface.notify({
        title = _L("outfits.delete.success.title"),
        description = _L("outfits.delete.success.description"),
        type = "success",
        position = Config.NotifyOptions.position
    })
end)

RegisterNetEvent("illenium-appearance:client:openJobOutfitsMenu", function(outfitsToShow)
    OpenMenu(nil, "job-outfit", outfitsToShow)
end)

local function InCooldown()
    return (GetGameTimer() - reloadSkinTimer) < Config.ReloadSkinCooldown
end

RegisterNetEvent("illenium-appearance:client:reloadSkin", function(bypassChecks)
    if not bypassChecks and InCooldown() or Framework.CheckPlayerMeta() or cache.vehicle or IsPedFalling(cache.ped) then
        Interface.notify({
            title = _L("commands.reloadskin.failure.title"),
            description = _L("commands.reloadskin.failure.description"),
            type = "error",
            position = Config.NotifyOptions.position
        })
        return
    end

    reloadSkinTimer = GetGameTimer()

    lib.callback("illenium-appearance:server:getAppearance", false, function(appearance)
        if not appearance then
            return
        end
        BackupPlayerStats()
        client.applyPlayerAppearance(appearance, "reloadSkin")
        if Config.PersistUniforms and not client.isAppearanceRequired() then
            LoadPlayerUniform(bypassChecks)
        end
        RestorePlayerStats()
    end)
end)

RegisterNetEvent("illenium-appearance:client:ClearStuckProps", function()
    if InCooldown() or Framework.CheckPlayerMeta() then
        Interface.notify({
            title = _L("commands.clearstuckprops.failure.title"),
            description = _L("commands.clearstuckprops.failure.description"),
            type = "error",
            position = Config.NotifyOptions.position
        })
        return
    end

    reloadSkinTimer = GetGameTimer()

    for _, v in pairs(GetGamePool("CObject")) do
      if IsEntityAttachedToEntity(cache.ped, v) then
        SetEntityAsMissionEntity(v, true, true)
        DeleteObject(v)
        DeleteEntity(v)
      end
    end
end)
