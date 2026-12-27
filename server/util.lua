math.randomseed(os.time())

local urlAlphabet = "useandom-26T198340PX75pxJACKVERYMINDBUSHWOLF_GQZbfghjklqvwyzrict"

-- Whether a resource with exactly this name runs. GetResourceState (like every native taking a resource name) answers
-- for a started resource that `provide`s the name when none of that name runs, e.g. for this resource once its
-- fxmanifest provides esx_skin; the path tells whether this resource answered.
function IsResourceRunning(name)
    local state = GetResourceState(name)
    return (state == "started" or state == "starting") and GetResourcePath(name) ~= GetResourcePath(GetCurrentResourceName())
end

-- Shows the player a notice (fields of lib.notify); the client draws it as Config.Interface says
function Notify(src, data)
    TriggerClientEvent("illenium-appearance:client:notify", src, data)
end

function GenerateNanoID(size)
    local id = ""
    for _ = 1, size do
        local randomIndex = math.random(64)
        id = id .. urlAlphabet:sub(randomIndex,randomIndex)
    end
    return id
end

-- Text other players see (outfit and player names) is rendered as markdown (ox_lib dialogs and notifications, inventory
-- item descriptions): control characters and the characters that build links, images, HTML and code (`[ ] < > \ ``)
-- are dropped, whitespace runs collapsed and the ends trimmed, then cut to maxLength characters. "" when nothing is left
-- or the value is not valid UTF-8.
function SanitizeDisplayText(value, maxLength)
    if type(value) ~= "string" or not utf8.len(value) then
        return ""
    end
    local text = value:gsub("[%c%[%]<>\\`]", ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    local cut = utf8.offset(text, maxLength + 1)
    if cut then
        text = text:sub(1, cut - 1):gsub(" $", "")
    end
    return text
end
