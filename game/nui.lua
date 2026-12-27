local client = client

-- Returns a new table with `override` deep-merged over `base`; neither input is mutated
local function mergeLocale(base, override)
    local merged = {}
    for key, value in pairs(base) do
        merged[key] = value
    end
    for key, value in pairs(override) do
        if type(value) == "table" and type(merged[key]) == "table" then
            merged[key] = mergeLocale(merged[key], value)
        else
            merged[key] = value
        end
    end
    return merged
end

RegisterNUICallback("appearance_get_locales", function(_, cb)
    local lang = GetConvar("illenium-appearance:locale", "en")
    local selected = Locales[lang] and Locales[lang].UI
    -- Keys missing from a partial translation fall back to English
    cb((lang ~= "en" and selected) and mergeLocale(Locales.en.UI, selected) or Locales.en.UI)
end)

RegisterNUICallback("appearance_get_settings", function(_, cb)
    cb({ appearanceSettings = client.getAppearanceSettings() })
end)

RegisterNUICallback("appearance_get_data", function(_, cb)
    Wait(250)
    local appearanceData = client.getAppearance()
    if appearanceData.tattoos then
        client.setPedTattoos(cache.ped, appearanceData.tattoos)
    end
    cb({ config = client.getConfig(), appearanceData = appearanceData })
end)

RegisterNUICallback("appearance_set_camera", function(camera, cb)
    cb(1)
    client.setCamera(camera)
end)

RegisterNUICallback("appearance_turn_around", function(_, cb)
    cb(1)
    client.pedTurn(cache.ped, 180.0)
end)

RegisterNUICallback("appearance_rotate_camera", function(direction, cb)
    cb(1)
    client.rotateCamera(direction)
end)

RegisterNUICallback("appearance_orbit_camera", function(data, cb)
    cb(1)
    local pedYaw = tonumber(data.pedYaw)
    if pedYaw and pedYaw ~= 0 and client.isUIFeatureActive("cameraTurnPed") then
        client.turnPed(pedYaw)
    end
    client.orbitCamera(tonumber(data.yaw) or 0.0, tonumber(data.height) or 0.0, tonumber(data.zoom) or 0.0, tonumber(data.pitch) or 0.0)
end)

RegisterNUICallback("appearance_set_view", function(data, cb)
    cb(1)
    client.setViewShift(type(data) == "table" and tonumber(data.shift) or 0.0)
end)

RegisterNUICallback("appearance_change_model", function(model, cb)
    client.forgetRemovedClothes()
    client.clearFigures()
    local playerPed = client.setPlayerModel(model)

    SetEntityHeading(cache.ped, client.getHeading())
    SetEntityInvincible(playerPed, true)
    TaskStandStill(playerPed, -1)

    cb({
        appearanceSettings = client.getAppearanceSettings(),
        appearanceData = client.getPedAppearance(playerPed)
    })
    -- The new ped stands still; keep the selected pose
    client.reapplyCameraPose()
end)

RegisterNUICallback("appearance_change_component", function(component, cb)
    -- The NUI drawable is authoritative; collection data echoed back with it may belong to the previous drawable
    component.collection, component.localIndex, component.collectionDrawable = nil, nil, nil
    local previousDrawable = GetPedDrawableVariation(cache.ped, component.component_id)
    client.setPedComponent(cache.ped, component)
    client.forgetRemovedSlot(false, component.component_id)

    -- Only UIs reporting autoArms show the linked arms change; others would save stale arms
    local linkedComponent = component.component_id == 11 and client.isUIFeatureActive("autoArms")
        and GetPedDrawableVariation(cache.ped, 11) ~= previousDrawable and client.applyAutoArms(cache.ped)
    if component.component_id == 11 or component.component_id == 8 then
        -- What the top lets show of the undershirt (Config.Layering); the NUI keeps the worn one
        client.applyLayering(cache.ped)
    end
    local settings = client.getComponentSettings(cache.ped, component.component_id)
    if linkedComponent then
        settings.linkedComponents = { linkedComponent }
        client.forgetRemovedSlot(false, linkedComponent.component.component_id)
    end
    cb(settings)
end)

RegisterNUICallback("appearance_change_prop", function(prop, cb)
    prop.collection, prop.localIndex, prop.collectionDrawable = nil, nil, nil
    client.setPedProp(cache.ped, prop)
    client.forgetRemovedSlot(true, prop.prop_id)
    cb(client.getPropSettings(cache.ped, prop.prop_id))
end)

RegisterNUICallback("appearance_change_head_blend", function(headBlend, cb)
    cb(1)
    client.setPedHeadBlend(cache.ped, headBlend)
end)

RegisterNUICallback("appearance_change_face_feature", function(faceFeatures, cb)
    cb(1)
    client.setPedFaceFeatures(cache.ped, faceFeatures)
end)

RegisterNUICallback("appearance_change_head_overlay", function(headOverlays, cb)
    cb(1)
    client.setPedHeadOverlays(cache.ped, headOverlays)
end)

RegisterNUICallback("appearance_change_hair", function(hair, cb)
    hair.collection, hair.localIndex, hair.collectionDrawable = nil, nil, nil
    client.setPedHair(cache.ped, hair)
    cb(client.getHairSettings(cache.ped))
end)

RegisterNUICallback("appearance_change_eye_color", function(eyeColor, cb)
    cb(1)
    client.setPedEyeColor(cache.ped, eyeColor)
end)

RegisterNUICallback("appearance_apply_tattoo", function(data, cb)
    -- The server charges each tattoo once per visit (removing and re-adding it is free) and refunds unkept ones when the visit ends
    local config = client.getConfig()
    local paid = not data.tattoo or not Config.ChargePerTattoo
        or lib.callback.await("illenium-appearance:server:payForTattoo", false, data.tattoo, config and config.storeIndex)
    if paid then
        client.addPedTattoo(cache.ped, data.updatedTattoos or data)
    end
    cb(paid)
end)

RegisterNUICallback("appearance_preview_tattoo", function(previewTattoo, cb)
    cb(1)
    client.setPreviewTattoo(cache.ped, previewTattoo.data, previewTattoo.tattoo)
end)

RegisterNUICallback("appearance_delete_tattoo", function(data, cb)
    cb(1)
    client.removePedTattoo(cache.ped, data)
end)

RegisterNUICallback("appearance_wear_clothes", function(dataWearClothes, cb)
    cb(1)
    client.wearClothes(dataWearClothes.data, dataWearClothes.key)
end)

RegisterNUICallback("appearance_remove_clothes", function(clothes, cb)
    cb(1)
    client.removeClothes(clothes)
end)

RegisterNUICallback("appearance_save", function(appearance, cb)
    cb(1)
    -- Closed meanwhile (death, logout, the server changed the look): there is nothing left to save
    if not client.isPlayerCustomizing() then
        return
    end
    local config = client.getConfig()
    client.refreshCollectionData(cache.ped, appearance)
    client.wearClothes(appearance, "head")
    client.wearClothes(appearance, "body")
    client.wearClothes(appearance, "bottom")
    if client.isPlayerCustomizing() and client.getConfig() == config then
        client.exitPlayerCustomization(appearance)
    end
end)

RegisterNUICallback("appearance_exit", function(_, cb)
    cb(1)
    -- A UI left open without a session (it failed to load, the session ended meanwhile) must never keep NUI focus
    if not client.isPlayerCustomizing() then
        SetNuiFocus(false, false)
        SendNuiMessage(json.encode({ type = "appearance_hide", payload = {} }))
        return
    end
    -- The player left: puts the look from before the editor opened back on the ped (the last saved appearance), also
    -- when the UI never loaded the editor's data. In character creation this cancels the creation (outcome "cancelled")
    client.exitPlayerCustomization(nil, client.EditorOutcome.cancelled)
    -- Closed without saving: the tattoos are reverted, so refund every tattoo paid during this visit
    if Config.ChargePerTattoo then
        TriggerServerEvent("illenium-appearance:server:cancelTattoos")
    end
end)

RegisterNUICallback("rotate_left", function(_, cb)
    cb(1)
    client.pedTurn(cache.ped, 10.0)
end)

RegisterNUICallback("rotate_right", function(_, cb)
    cb(1)
    client.pedTurn(cache.ped, -10.0)
end)

-- A theme made for the default UI (it has an `illume` table) gives another UI variant only its flat colours: those keep
-- the black and white of the "default" theme, their own look
local function currentTheme()
    local current = Config.Theme.currentTheme
    if client.getUIVariant() ~= "default" then
        local hasDefault, forIllume = false, false
        for _, theme in ipairs(Config.Theme.themes) do
            hasDefault = hasDefault or theme.id == "default"
            forIllume = forIllume or theme.id == current and theme.illume ~= nil
        end
        return hasDefault and forIllume and "default" or current
    end
    return current
end

RegisterNUICallback("get_theme_configuration", function(_, cb)
    cb({ currentTheme = currentTheme(), themes = Config.Theme.themes, scale = client.getInterfaceScale() })
end)
