-- Issued outfits (Config.IssuedOutfits; README "Issued outfits"): a job or gang work outfit handed out as an item. The item
-- names the outfit (boss-managed outfit id or Config.Outfits name), never its clothes: using it looks the outfit up again,
-- so edits by the boss reach issued items and a forged item cannot carry clothes. Only the character it was issued to,
-- still in the group at a grade the outfit allows, can put it on; it is worn like a uniform (never saved over the look).
IssuedOutfits = {}

local settings = Config.IssuedOutfits
local inventory = settings.enabled and Inventory.GetWithMetadata("Config.IssuedOutfits")

local GENDERS = { [joaat("mp_m_freemode_01") & 0xFFFFFFFF] = "Male", [joaat("mp_f_freemode_01") & 0xFFFFFFFF] = "Female" }
local MAX_NAME_LENGTH = 50

local function notify(src, key, notifyType, ...)
    lib.notify(src, {
        title = _L(("issuedOutfits.%s.title"):format(key)),
        description = string.format(_L(("issuedOutfits.%s.description"):format(key)), ...),
        type = notifyType,
        position = Config.NotifyOptions.position
    })
end

-- "Male" / "Female" from the player's server-side ped (OneSync), nil for other peds
local function getPlayerGender(src)
    local ped = GetPlayerPed(src)
    return ped ~= 0 and GENDERS[GetEntityModel(ped) & 0xFFFFFFFF] or nil
end

local function listHas(list, value)
    for _, entry in pairs(type(list) == "table" and list or {}) do
        if tonumber(entry) == value then
            return true
        end
    end
    return false
end

-- The outfit an item or a request names, if the player may wear it now: { name, label, kind = "management" | "config",
-- data } plus the group. nil and a reason ("notMember", "notAllowed", "gone", "wrongPed": not a freemode ped of the outfit's gender) otherwise.
local function resolveOutfit(src, ref)
    if type(ref) ~= "table" or type(ref.group) ~= "string" or #ref.group > MAX_NAME_LENGTH
        or (ref.groupType ~= "job" and ref.groupType ~= "gang") then
        return nil, "gone"
    end
    local group, mType = Framework.GetGroupMembership(src, ref.group, ref.groupType)
    if not group then
        return nil, "notMember"
    end
    local grade = tonumber(group.grade and group.grade.level) or 0
    local gender = getPlayerGender(src)
    if not gender then
        return nil, "wrongPed"
    end
    local outfitId = Validation.ToInteger(ref.outfitId)
    if outfitId then
        local row = Database.ManagementOutfits.GetByID(outfitId)
        if not row or row.type ~= mType or row.job_name ~= group.name then
            return nil, "gone"
        end
        if type(row.gender) == "string" and row.gender:lower() ~= gender:lower() then
            return nil, "wrongPed"
        end
        if grade < (tonumber(row.minrank) or 0) or (row.maxrank ~= nil and grade > tonumber(row.maxrank)) then
            return nil, "notAllowed"
        end
        return {
            kind = "management",
            name = row.name,
            id = row.id,
            model = row.model,
            components = json.decode(row.components),
            props = json.decode(row.props)
        }, group, mType
    end
    if type(ref.outfitName) ~= "string" then
        return nil, "gone"
    end
    local outfits = Config.Outfits[group.name] and Config.Outfits[group.name][gender]
    for _, outfit in ipairs(type(outfits) == "table" and outfits or {}) do
        if outfit.name == ref.outfitName then
            if not listHas(outfit.grades, grade) then
                return nil, "notAllowed"
            end
            return { kind = "config", name = outfit.name, outfitData = outfit.outfitData, gender = gender }, group, mType
        end
    end
    return nil, "gone"
end

local function getIssuedStacks(src)
    local stacks = {}
    for _, stack in ipairs(inventory and inventory.GetItems(src, settings.item) or {}) do
        if (Validation.ToInteger(stack.count) or 0) > 0 and type(stack.metadata) == "table" and stack.metadata.issuedTo then
            stacks[#stacks + 1] = stack
        end
    end
    return stacks
end

---Hands out a work outfit as an item. ref = { group, groupType = "job" | "gang", outfitId (boss-managed) | outfitName
---(Config.Outfits) }. Returns true, or false and a reason ("disabled", "notMember", "notAllowed", "gone", "wrongPed", "limit", "full").
function IssuedOutfits.Issue(src, ref)
    local citizenID = Framework.GetPlayerID(src)
    if not inventory or not citizenID then
        return false, "disabled"
    end
    local outfit, group, mType = resolveOutfit(src, ref)
    if not outfit then
        return false, group
    end
    local held = 0
    for _, stack in ipairs(getIssuedStacks(src)) do
        if stack.metadata.issuedTo == citizenID then
            held = held + stack.count
        end
    end
    if held >= settings.max then
        return false, "limit"
    end
    local groupLabel = SanitizeDisplayText(type(group.label) == "string" and group.label or group.name, MAX_NAME_LENGTH)
    local outfitName = SanitizeDisplayText(outfit.name, MAX_NAME_LENGTH)
    local metadata = {
        label = ("%s · %s"):format(groupLabel, outfitName),
        description = string.format(_L("issuedOutfits.itemDescription"), groupLabel),
        issuedTo = citizenID,
        group = group.name,
        groupType = mType == "Gang" and "gang" or "job",
        outfitId = outfit.id,
        outfitName = outfit.id == nil and outfit.name or nil
    }
    if not inventory.AddItem(src, settings.item, 1, metadata) then
        return false, "full"
    end
    return true
end

-- Takes away issued items of this character it may no longer wear (Config.IssuedOutfits.removeOnLeave)
function IssuedOutfits.Reconcile(src)
    local citizenID = Framework.GetPlayerID(src)
    if not inventory or not settings.removeOnLeave or not citizenID then
        return 0
    end
    local removed = 0
    for _, stack in ipairs(getIssuedStacks(src)) do
        if stack.metadata.issuedTo == citizenID then
            local outfit, reason = resolveOutfit(src, stack.metadata)
            if not outfit and reason ~= "wrongPed" then
                if inventory.RemoveItem(src, settings.item, stack.count, stack.ref) then
                    removed = removed + stack.count
                end
            end
        end
    end
    if removed > 0 then
        notify(src, "revoked", "inform", removed)
    end
    return removed
end

if not inventory then return end

local issueCooldowns = {} -- [src] = GetGameTimer() of the last issue
local ISSUE_INTERVAL_MS = 1000

AddEventHandler("playerDropped", function()
    issueCooldowns[source] = nil
end)

-- Clothing rooms: "take as item" for a work outfit the room lists
lib.callback.register("illenium-appearance:server:issueOutfit", function(source, ref)
    local now = GetGameTimer()
    if issueCooldowns[source] and now - issueCooldowns[source] < ISSUE_INTERVAL_MS then
        return false, "cooldown"
    end
    issueCooldowns[source] = now
    local ok, reason = IssuedOutfits.Issue(source, ref)
    if ok then
        notify(source, "issued", "success")
    else
        notify(source, reason, "error")
    end
    return ok, reason
end)

inventory.RegisterUsableItem(settings.item, function(src, item)
    local metadata = item.metadata
    local citizenID = Framework.GetPlayerID(src)
    if not citizenID or type(metadata) ~= "table" then
        return
    end
    if metadata.issuedTo ~= citizenID then
        notify(src, "notYours", "error")
        return
    end
    local outfit, group, mType = resolveOutfit(src, metadata)
    if not outfit then
        local reason = group
        if settings.removeOnLeave and reason ~= "wrongPed" then
            inventory.RemoveItem(src, settings.item, 1, item.slot)
            notify(src, "revoked", "inform", 1)
        else
            notify(src, reason, "error")
        end
        return
    end
    if outfit.kind == "management" then
        TriggerClientEvent("illenium-appearance:client:changeOutfit", src, {
            type = mType,
            name = outfit.name,
            model = outfit.model,
            components = outfit.components,
            props = outfit.props,
            group = group.name,
            disableSave = true
        })
    else
        TriggerClientEvent("illenium-appearance:client:loadJobOutfit", src, {
            name = outfit.name,
            outfitData = outfit.outfitData,
            jobName = group.name,
            gender = outfit.gender
        })
    end
end)

-- Lock: the item stays in its holder's inventory (ox_inventory only: other inventories have no move hooks)
if settings.locked and GetResourceState("ox_inventory") == "started" then
    exports.ox_inventory:registerHook("swapItems", function(payload)
        return payload.fromInventory == payload.toInventory
    end, { itemFilter = { [settings.item] = true } })
end

-- Group changes of the frameworks: drop issued items the player no longer qualifies for
local function onGroupChanged(src)
    src = tonumber(src)
    if src and src > 0 then
        IssuedOutfits.Reconcile(src)
    end
end

AddEventHandler("QBCore:Server:OnJobUpdate", onGroupChanged)
AddEventHandler("QBCore:Server:OnGangUpdate", onGroupChanged)
AddEventHandler("esx:setJob", onGroupChanged)
AddEventHandler("ox:setGroup", onGroupChanged)

RegisterNetEvent("illenium-appearance:server:issuedOutfitsLoaded", function()
    IssuedOutfits.Reconcile(source)
end)
