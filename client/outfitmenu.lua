-- The menus around outfits as this resource's own page shows them (Config.Interface.menus): pick an outfit, then what to
-- do with it. ox_lib's menus keep their list of actions (client/client.lua, OpenMenu).
-- With Config.OutfitsInEditor the fitting room is where outfits are managed; the list is for what it cannot do: packing
-- an outfit into an item, and outfits of other peds.
local client = client

local MAIN = "illenium_appearance_clothing"
local LIST = "illenium_appearance_outfits"
local ONE = "illenium_appearance_outfit"

OutfitMenu = {}

local function show(id, title, options, parent)
    Interface.registerContext({ id = id, title = title, menu = parent, options = options })
    Interface.showContext(id)
end

local function byName(outfits)
    table.sort(outfits, function(a, b)
        return tostring(a.name) < tostring(b.name)
    end)
    return outfits
end

local function none()
    return { title = _L("outfits.none"), disabled = true }
end

-- Player outfits

local showOutfits

-- Saves the worn clothes, as a new outfit ({ name }) or over one ({ id }); returns the player's outfits when it did
local function saveWorn(target)
    local ped = cache.ped
    local saved, err, outfits = lib.callback.await("illenium-appearance:server:saveEditorOutfit", false, target,
        client.getPedModel(ped), client.getPedComponents(ped), client.getPedProps(ped))
    if saved then
        return outfits
    end
    -- "limit" was already told by the server
    if err ~= "limit" then
        local key = target.id and "outfits.update.failure" or err == "exists" and "outfits.save.failure" or "outfits.save.invalid"
        Interface.notify({ title = _L(key .. ".title"), description = _L(key .. ".description"), type = "error", position = Config.NotifyOptions.position })
    end
end

local function showOutfit(outfit, parent)
    local icon = OutfitMenu.withIcon
    local function again()
        showOutfit(outfit, parent)
    end
    local options = {
        icon({ title = _L("UI.outfits.apply"), onSelect = function()
            TriggerEvent("illenium-appearance:client:changeOutfit", OutfitMenu.wearArgs(outfit))
        end }, "change"),
        icon({ title = _L("UI.ui.outfits.overwrite"), onSelect = function()
            local answer = Interface.alertDialog({
                header = string.format(_L("UI.ui.outfits.overwriteTitle"), outfit.name),
                content = _L("UI.ui.outfits.overwriteBody"),
                centered = true,
                cancel = true
            })
            local outfits = answer == "confirm" and saveWorn({ id = outfit.id })
            if outfits then
                showOutfits(parent, outfits)
            else
                again()
            end
        end }, "update"),
        icon({ title = _L("outfits.rename.title"), onSelect = function()
            if OutfitMenu.rename(outfit) then
                showOutfits(parent)
            else
                again()
            end
        end }, "rename"),
    }
    if Config.OutfitSharing.enabled then
        options[#options + 1] = icon({ title = _L("outfits.share.title"), description = _L("outfits.share.description"), onSelect = function()
            OutfitMenu.share(outfit)
        end }, "share")
    end
    options[#options + 1] = icon({ title = _L("outfits.generate.title"), description = _L("outfits.generate.description"), onSelect = function()
        OutfitMenu.showCode(outfit.id)
        again()
    end }, "code")
    if OutfitMenu.canPack() then
        options[#options + 1] = icon({ title = _L("outfits.pack.title"), description = _L("outfits.pack.description"), onSelect = function()
            TriggerServerEvent("illenium-appearance:server:packOutfit", outfit.id)
        end }, "pack")
    end
    options[#options + 1] = icon({ title = _L("outfits.delete.title"), onSelect = function()
        if not OutfitMenu.confirmDelete(outfit, "illenium-appearance:client:deleteOutfit") then
            again()
            return
        end
        local left = {}
        for _, other in ipairs(OutfitMenu.shown or {}) do
            if other.id ~= outfit.id then
                left[#left + 1] = other
            end
        end
        showOutfits(parent, left)
    end }, "delete")
    show(ONE, outfit.name, options, LIST)
end

-- outfits: nil asks the server
showOutfits = function(parent, outfits)
    outfits = byName(outfits or lib.callback.await("illenium-appearance:server:getOutfits", false) or {})
    OutfitMenu.shown = outfits
    local icon = OutfitMenu.withIcon
    local options = {
        icon({ title = _L("outfits.save.menuTitle"), action = true, onSelect = function()
            local name = OutfitMenu.askName()
            showOutfits(parent, name and saveWorn({ name = name }) or nil)
        end }, "save"),
        icon({ title = _L("outfits.import.menuTitle"), action = true, onSelect = function()
            OutfitMenu.import()
            showOutfits(parent)
        end }, "import"),
    }
    for i = 1, #outfits do
        local outfit = outfits[i]
        options[#options + 1] = icon({ title = outfit.name, description = outfit.model, arrow = true, onSelect = function()
            showOutfit(outfit, parent)
        end }, "change")
    end
    if #outfits == 0 then
        options[#options + 1] = none()
    end
    show(LIST, _L("UI.outfits.title"), options, parent)
end

function OutfitMenu.allFitPed(outfits)
    local model = client.getPedModel(cache.ped)
    for i = 1, #outfits do
        if outfits[i].model ~= model then
            return false
        end
    end
    return true
end

function OutfitMenu.openOutfits(parent)
    local outfits = lib.callback.await("illenium-appearance:server:getOutfits", false) or {}
    if not OutfitMenu.canPack() and OutfitMenu.allFitPed(outfits) and client.openOutfitRoom("outfits") then
        return
    end
    showOutfits(parent, outfits)
end

function OutfitMenu.openStore(isPedMenu, storeIndex)
    local icon = OutfitMenu.withIcon
    local options = {
        icon({
            title = isPedMenu and _L("clothing.titleNoPrice") or string.format(_L("clothing.title"), GetShopCost("clothing", storeIndex)),
            description = _L("clothing.options.description"),
            onSelect = function()
                OutfitMenu.openShop(isPedMenu, storeIndex)
            end
        }, "shop"),
        icon({ title = _L("UI.outfits.title"), arrow = true, onSelect = function()
            OutfitMenu.openOutfits(MAIN)
        end }, "change"),
    }
    if Config.ClothingItems.enabled and client.hasItemInventory() then
        options[#options + 1] = icon({
            title = _L("clothingItems.menu.wardrobe"),
            description = _L("clothingItems.menu.wardrobeDescription"),
            event = "illenium-appearance:client:openWardrobe"
        }, "change")
    end
    -- The stock, arms, names and prices of this store (client/staffmode.lua)
    if storeIndex and client.isShopStaff() then
        options[#options + 1] = icon({ title = _L("UI.ui.staff.title"), action = true, onSelect = function()
            OutfitMenu.openShop(false, storeIndex, true)
        end }, "staff")
    end
    show(MAIN, _L("clothing.options.title"), options)
end

-- Work outfits: the own clothes first, then the outfits; an outfit has a page only when it can also be taken as an item

function OutfitMenu.openWork(outfits)
    local icon = OutfitMenu.withIcon
    local wear = Config.BossManagedOutfits and "illenium-appearance:client:changeOutfit" or "illenium-appearance:client:loadJobOutfit"
    local canIssue = Config.IssuedOutfits.enabled and client.hasItemInventory()
    local options = {
        icon({
            title = _L("clothing.outfits.civilian.title"),
            description = _L("clothing.outfits.civilian.description"),
            event = "illenium-appearance:client:reloadSkin",
            args = true
        }, "civilian")
    }
    for _, outfit in pairs(outfits or {}) do
        local option = { title = outfit.name, event = wear, args = outfit }
        if canIssue then
            option = { title = outfit.name, arrow = true, onSelect = function()
                show(ONE, outfit.name, {
                    icon({ title = _L("UI.outfits.apply"), event = wear, args = outfit }, "work"),
                    icon({ title = string.format(_L("issuedOutfits.take"), outfit.name), onSelect = function()
                        client.issueOutfit(outfit)
                    end }, "pack")
                }, LIST)
            end }
        end
        options[#options + 1] = icon(option, "work")
    end
    show(LIST, _L("jobOutfits.title"), options)
end

-- Outfits a boss manages: args.type is "Job" or "Gang"

function OutfitMenu.openManagement(args, outfits)
    local icon = OutfitMenu.withIcon
    local options = {
        icon({
            title = _L("outfits.save.menuTitle"),
            description = string.format(_L("outfits.save.menuDescription"), args.type),
            action = true,
            event = "illenium-appearance:client:SaveManagementOutfit",
            args = args.type
        }, "save")
    }
    for _, outfit in ipairs(byName(outfits)) do
        options[#options + 1] = icon({ title = outfit.name, description = outfit.model, arrow = true, onSelect = function()
            show(ONE, outfit.name, {
                icon({ title = _L("UI.outfits.apply"), event = "illenium-appearance:client:changeOutfit", args = OutfitMenu.wearArgs(outfit, args.type) }, "change"),
                icon({ title = _L("outfits.delete.title"), onSelect = function()
                    if not OutfitMenu.confirmDelete(outfit, "illenium-appearance:client:DeleteManagementOutfit") then
                        Interface.showContext(ONE)
                    end
                end }, "delete")
            }, LIST)
        end }, "change")
    end
    if #outfits == 0 then
        options[#options + 1] = none()
    end
    local menu = { id = LIST, title = string.format(_L("outfits.manage.title"), args.type), options = options }
    Management.AddBackMenuItem(menu, args)
    Interface.registerContext(menu)
    Interface.showContext(LIST)
end
