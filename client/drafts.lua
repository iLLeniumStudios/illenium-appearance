-- Crash-safe editors (Config.CreatorDrafts; README "Crash-safe editors"): while an editor listed in `menus` is open, the
-- look on the ped is written to resource KVP every `interval` seconds when it changed. Saving or closing the editor
-- deletes it; a crash, disconnect or resource restart leaves it, and the next visit of the same character to the same
-- editor puts it back on the ped before the UI reads the appearance (appearance_display.draft tells the UI).
local client = client
local settings = Config.CreatorDrafts

local session -- { key, menu, last = JSON of the last written look }

---Called by startPlayerCustomization before appearance_display. Returns { savedAt } when a draft was put on the ped.
function client.restoreDraft(conf, characterId)
    session = nil
    local menu = type(conf) == "table" and conf.menu or nil
    if not characterId or not Drafts.IsEnabledFor(menu) then
        return
    end
    local key = Drafts.Key(characterId, menu)
    session = { key = key, menu = menu }
    local appearance, savedAt = Drafts.Decode(GetResourceKvpString(key), menu, GetCloudTimeAsInt(), settings.maxAge)
    -- Another ped only where this editor lets the player pick one
    if not appearance or (appearance.model ~= client.getPedModel(cache.ped) and not conf.ped) then
        DeleteResourceKvp(key)
        return
    end
    client.setPlayerAppearance(appearance)
    session.last = json.encode(appearance)
    return { savedAt = savedAt }
end

---Drops the session's draft (NUI appearance_draft_discard)
function client.discardDraft()
    if session then
        DeleteResourceKvp(session.key)
        session.last = nil
    end
end

AddEventHandler("illenium-appearance:client:customizationStarted", function()
    local current = session
    if not current then
        return
    end
    CreateThread(function()
        local interval = math.max(1, tonumber(settings.interval) or 5) * 1000
        while true do
            Wait(interval)
            if session ~= current or not client.isPlayerCustomizing() then
                return
            end
            local appearance = client.getPedAppearance(cache.ped)
            local look = json.encode(appearance)
            if look ~= current.last then
                current.last = look
                SetResourceKvp(current.key, Drafts.Encode(appearance, current.menu, GetCloudTimeAsInt()))
            end
        end
    end)
end)

AddEventHandler("illenium-appearance:client:customizationEnded", function()
    -- A resource stop also ends the editor: keep the draft for the next visit then
    if session and GetResourceState(GetCurrentResourceName()) ~= "stopping" then
        DeleteResourceKvp(session.key)
    end
    session = nil
end)
