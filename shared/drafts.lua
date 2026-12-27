-- Crash-safe editors (Config.CreatorDrafts): the look being edited, kept on the player's PC as resource KVP. Pure: encoding,
-- keys and the checks a stored draft must pass before it is put back on the ped.
Drafts = {}

Drafts.VERSION = 1

local MAX_LENGTH = 60000 -- a full appearance is a few KB; anything far larger was not written by us

---KVP key of a character's draft for one editor
function Drafts.Key(characterId, menu)
    return ("illenium-appearance:draft:%s:%s"):format(tostring(characterId), tostring(menu))
end

---Whether drafts are kept for this editor (Config.CreatorDrafts.menus)
function Drafts.IsEnabledFor(menu)
    local settings = Config.CreatorDrafts
    return settings.enabled == true and type(menu) == "string" and type(settings.menus) == "table" and settings.menus[menu] == true
end

function Drafts.Encode(appearance, menu, now)
    return json.encode({ version = Drafts.VERSION, menu = menu, savedAt = now, appearance = appearance })
end

---The draft's appearance and save time, or nil when the text is not a usable draft for this editor: another version or
---editor, older than maxAge seconds (or from the future), or without an appearance with a model
function Drafts.Decode(text, menu, now, maxAge)
    if type(text) ~= "string" or text == "" or #text > MAX_LENGTH then
        return
    end
    local ok, draft = pcall(json.decode, text)
    if not ok or type(draft) ~= "table" or draft.version ~= Drafts.VERSION or draft.menu ~= menu then
        return
    end
    local savedAt = tonumber(draft.savedAt)
    if not savedAt or savedAt > now + 60 or now - savedAt > maxAge then
        return
    end
    local appearance = draft.appearance
    if type(appearance) ~= "table" or type(appearance.model) ~= "string" or appearance.model == "" then
        return
    end
    return appearance, savedAt
end
