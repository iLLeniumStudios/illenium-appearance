local function typeof(var)
    local _type = type(var);
    if (_type ~= "table" and _type ~= "userdata") then
        return _type;
    end
    local _meta = getmetatable(var);
    if (_meta ~= nil and _meta._NAME ~= nil) then
        return _meta._NAME;
    else
        return _type;
    end
end

function LoadJobOutfit(oData)
    if client.isAppearanceLocked() then
        return
    end
    local ped = cache.ped

    local data = oData.outfitData

    if typeof(data) ~= "table" then
        data = json.decode(data)
    end

    -- Pants
    if data["pants"] ~= nil then
        SetPedComponentVariation(ped, 4, data["pants"].item, data["pants"].texture, 0)
    end

    -- Arms
    if data["arms"] ~= nil then
        SetPedComponentVariation(ped, 3, data["arms"].item, data["arms"].texture, 0)
    end

    -- T-Shirt
    if data["t-shirt"] ~= nil then
        SetPedComponentVariation(ped, 8, data["t-shirt"].item, data["t-shirt"].texture, 0)
    end

    -- Vest
    if data["vest"] ~= nil then
        SetPedComponentVariation(ped, 9, data["vest"].item, data["vest"].texture, 0)
    end

    -- Torso 2
    if data["torso2"] ~= nil then
        SetPedComponentVariation(ped, 11, data["torso2"].item, data["torso2"].texture, 0)
    end

    -- Shoes
    if data["shoes"] ~= nil then
        SetPedComponentVariation(ped, 6, data["shoes"].item, data["shoes"].texture, 0)
    end

    -- Badge
    if data["decals"] ~= nil then
        SetPedComponentVariation(ped, 10, data["decals"].item, data["decals"].texture, 0)
    end

    -- Accessory
    local tracker = Config.TrackerClothingOptions

    if data["accessory"] ~= nil then
        if Framework.HasTracker() then
            SetPedComponentVariation(ped, 7, tracker.drawable, tracker.texture, 0)
        else
            SetPedComponentVariation(ped, 7, data["accessory"].item, data["accessory"].texture, 0)
        end
    else
        if Framework.HasTracker() then
            SetPedComponentVariation(ped, 7, tracker.drawable, tracker.texture, 0)
        else
            local drawableId = GetPedDrawableVariation(ped, 7)
            
            if drawableId ~= -1 then
                local textureId = GetPedTextureVariation(ped, 7)
                if drawableId == tracker.drawable and textureId == tracker.texture then
                    SetPedComponentVariation(ped, 7, -1, 0, 2)
                end
            end
        end
    end

    -- Mask
    if data["mask"] ~= nil then
        SetPedComponentVariation(ped, 1, data["mask"].item, data["mask"].texture, 0)
    end

    -- Bag
    if data["bag"] ~= nil then
        SetPedComponentVariation(ped, 5, data["bag"].item, data["bag"].texture, 0)
    end

    -- Hat
    if data["hat"] ~= nil then
        if data["hat"].item ~= -1 and data["hat"].item ~= 0 then
            SetPedPropIndex(ped, 0, data["hat"].item, data["hat"].texture, true)
        else
            ClearPedProp(ped, 0)
        end
    end

    -- Glass
    if data["glass"] ~= nil then
        if data["glass"].item ~= -1 and data["glass"].item ~= 0 then
            SetPedPropIndex(ped, 1, data["glass"].item, data["glass"].texture, true)
        else
            ClearPedProp(ped, 1)
        end
    end

    -- Ear
    if data["ear"] ~= nil then
        if data["ear"].item ~= -1 and data["ear"].item ~= 0 then
            SetPedPropIndex(ped, 2, data["ear"].item, data["ear"].texture, true)
        else
            ClearPedProp(ped, 2)
        end
    end

    -- Watch
    if data["watch"] ~= nil then
        if data["watch"].item ~= -1 and data["watch"].item ~= 0 then
            SetPedPropIndex(ped, 6, data["watch"].item, data["watch"].texture, true)
        else
            ClearPedProp(ped, 6)
        end
    end

    -- Bracelet
    if data["bracelet"] ~= nil then
        if data["bracelet"].item ~= -1 and data["bracelet"].item ~= 0 then
            SetPedPropIndex(ped, 7, data["bracelet"].item, data["bracelet"].texture, true)
        else
            ClearPedProp(ped, 7)
        end
    end

    local length = 0
    for _ in pairs(data) do
        length = length + 1
    end

    if Config.PersistUniforms and length > 1 then
        TriggerServerEvent("illenium-appearance:server:syncUniform", {
            jobName = oData.jobName,
            gender = oData.gender,
            label = oData.name
        })
    end
    client.appearanceApplied("jobOutfit")
end

RegisterNetEvent("illenium-appearance:client:loadJobOutfit", LoadJobOutfit)

RegisterNetEvent("illenium-appearance:client:openOutfitMenu", function()
    OpenMenu(nil, "outfit")
end)

RegisterNetEvent("illenium-appearance:client:outfitsCommand", function(isJob)
    local outfits = GetPlayerJobOutfits(isJob)
    TriggerEvent("illenium-appearance:client:openJobOutfitsMenu", outfits)
end)

-- Group outfits (idea from ktox-dev/illenium-appearance, MIT): the work outfits of a job or gang the player belongs to,
-- which need not be the current job / gang (multi-job, ox groups). The server checks the membership.
-- groupType: nil (job first, then gang), "job" or "gang". Returns nil when the player is not a member.
function GetGroupOutfits(groupName, groupType)
    if type(groupName) ~= "string" then
        return
    end
    return lib.callback.await("illenium-appearance:server:getGroupOutfits", false, groupName, groupType, Framework.GetGender())
end

-- Opens the work outfits menu of a job or gang the player belongs to; false when the player is not a member
function OpenGroupOutfits(groupName, groupType)
    local outfits = GetGroupOutfits(groupName, groupType)
    if not outfits then
        Interface.notify({
            title = _L("outfits.group.failure.title"),
            description = string.format(_L("outfits.group.failure.description"), tostring(groupName)),
            type = "error",
            position = Config.NotifyOptions.position
        })
        return false
    end
    OpenMenu(nil, "job-outfit", outfits)
    return true
end

-- Outfit sharing: another player offers a copy of one of their outfits; the request expires on the server after data.timeout seconds
local pendingShareRequestID

RegisterNetEvent("illenium-appearance:client:outfitShareRequest", function(data)
    -- One dialog at a time (Interface.alertDialog refuses a second one): a request arriving while one is open expires on the
    -- server, and the open dialog keeps its id so its timer and answer still apply
    if pendingShareRequestID then
        return
    end
    pendingShareRequestID = data.id
    SetTimeout(data.timeout * 1000, function()
        if pendingShareRequestID == data.id then
            Interface.closeAlertDialog()
        end
    end)
    local result = Interface.alertDialog({
        header = _L("outfits.share.request.title"),
        content = string.format(_L("outfits.share.request.description"), data.sender, data.outfitName),
        centered = true,
        cancel = true,
        labels = {
            confirm = _L("outfits.share.request.accept"),
            cancel = _L("outfits.share.request.decline")
        }
    })
    if pendingShareRequestID ~= data.id then
        return
    end
    pendingShareRequestID = nil
    -- nil: closed because it expired (or another dialog was open); the server lets the request expire
    if result == "confirm" or result == "cancel" then
        TriggerServerEvent("illenium-appearance:server:respondOutfitShare", data.id, result == "confirm")
    end
end)

-- The sender left before the answer
RegisterNetEvent("illenium-appearance:client:outfitShareCancelled", function(requestID)
    if pendingShareRequestID == requestID then
        pendingShareRequestID = nil
        Interface.closeAlertDialog()
    end
end)
