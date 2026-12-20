-- Layering of tops and undershirts (Config.Layering; README "Clothing as items", docs/capture-studio.md). Tops (11) and
-- undershirts (8) are separate items; what shows of the undershirt depends on the top:
--   closed top: the undershirt is not rendered (drawable `none`) but stays worn; it shows again when the top comes off;
--   open top: the worn undershirt shows, else Config.Layering.defaultUndershirt (false: none); a top GTA's shop data
--     forces an undershirt for shows that one; an undershirt that clips through the top is swapped for the nearest one of
--     its family that does not (onClip = "swap") or not shown, with a message (onClip = "refuse");
--   a top without data behaves as open.
-- The capture studio's layering step writes the per-top data (server/thumbnails/arms.js classifyLayering):
--   data/layering.json { version = 1, [gender] = {
--     tops = { ["<top drawable>"] = { mode = "closed" | "open", forcedUndershirt = { drawable, texture },
--       clipsWith = { undershirt drawables }, confidence, source = "data" | "auto" | "staff", c, l } },
--     review = { ["<top drawable>"] = same, below Config.Layering.accept },
--     families = { { name, drawables = { undershirt drawables }, confidence } } (same mesh cut, from the captured
--       undershirt images; Config.Layering.families of the gender wins when it lists any),
--     familyReview = { { drawable, family (suggested index), confidence } },
--     probes = { { drawable, texture, colour }, { ... } } (the dark / light pair the layering step used) } }
-- c / l: the top's collection and index in it (addon tops are found by collection, their drawable number moves).
-- Pure: data, rule lookup and resolution.
Layering = {
    VERSION = 1,
    FILE = "data/layering.json",
    data = nil, -- the data last applied
    byCollection = { male = {}, female = {} }, -- [gender][collection][localIndex] = rule
}

local function toIndex(value)
    local integer = type(value) == "number" and math.tointeger(value)
    return integer and integer >= 0 and integer <= 9999 and integer or nil
end

local function piece(value)
    if type(value) == "table" and toIndex(value.drawable) then
        return { drawable = toIndex(value.drawable), texture = toIndex(value.texture) or 0 }
    end
end

function Layering.Empty()
    return { version = Layering.VERSION, male = {}, female = {} }
end

function Layering.Decode(text)
    if type(text) == "string" and text ~= "" then
        local ok, data = pcall(json.decode, text)
        if ok and type(data) == "table" and data.version == Layering.VERSION then
            for _, gender in ipairs({ "male", "female" }) do
                data[gender] = type(data[gender]) == "table" and data[gender] or {}
            end
            return data
        end
    end
    return Layering.Empty()
end

function Layering.Encode(data)
    return json.encode(data)
end

-- A stored rule in the form Resolve takes
local function toRule(entry)
    if type(entry) ~= "table" or (entry.mode ~= "closed" and entry.mode ~= "open") then
        return
    end
    local clips = {}
    for _, drawable in ipairs(type(entry.clipsWith) == "table" and entry.clipsWith or {}) do
        if toIndex(drawable) then
            clips[toIndex(drawable)] = true
        end
    end
    return { mode = entry.mode, forcedUndershirt = piece(entry.forcedUndershirt), clipsWith = clips }
end

---Makes `data` the rules in use (indexes addon tops by collection)
function Layering.Apply(data)
    Layering.data = data
    for _, gender in ipairs({ "male", "female" }) do
        Layering.byCollection[gender] = {}
        for _, entry in pairs(data and data[gender] and data[gender].tops or {}) do
            local localIndex = toIndex(entry.l)
            if type(entry.c) == "string" and entry.c ~= "" and localIndex then
                local byIndex = Layering.byCollection[gender][entry.c] or {}
                Layering.byCollection[gender][entry.c] = byIndex
                byIndex[localIndex] = toRule(entry)
            end
        end
    end
end

---The rule of a top: by collection for addon tops, else by drawable; nil when the data does not know the top
function Layering.Rule(gender, top, collection, localIndex)
    if collection and collection ~= "" then
        local byIndex = Layering.byCollection[gender] and Layering.byCollection[gender][collection]
        return byIndex and byIndex[localIndex] or nil
    end
    local tops = Layering.data and Layering.data[gender] and Layering.data[gender].tops
    local entry = tops and tops[tostring(top)]
    if entry and (entry.c == nil or entry.c == "") then
        return toRule(entry)
    end
end

-- The family (Config.Layering.families) an undershirt drawable belongs to, and its position in it
local function familyOf(families, drawable)
    for _, family in ipairs(type(families) == "table" and families or {}) do
        for position, member in ipairs(type(family.drawables) == "table" and family.drawables or {}) do
            if member == drawable then
                return family, position
            end
        end
    end
end

---What shows of the undershirt. rule: Layering.Rule (nil: the top is unknown, or no top is worn); worn: the undershirt
---the player wears { drawable, texture } (nil or the `none` drawable: none); options: { none = drawable of "no
---undershirt", default = { drawable, texture } | false, families = { { name, drawables } }, onClip = "swap" | "refuse" }.
---Returns { undershirt = { drawable, texture } (what to render), hidden (a worn undershirt is not shown as worn),
---swapped (true: a near undershirt of its family shows instead), refused (true: it clips and is not shown) }.
function Layering.Resolve(rule, worn, options)
    local none = { drawable = options.none, texture = 0 }
    if worn and worn.drawable == options.none then
        worn = nil
    end
    if not rule then
        return { undershirt = worn or none, hidden = false }
    end
    if rule.mode == "closed" then
        return { undershirt = none, hidden = worn ~= nil }
    end
    if rule.forcedUndershirt then
        local forced = rule.forcedUndershirt
        return { undershirt = forced, hidden = worn ~= nil and (worn.drawable ~= forced.drawable or worn.texture ~= forced.texture) }
    end
    if not worn then
        return { undershirt = piece(options.default) or none, hidden = false }
    end
    if not rule.clipsWith[worn.drawable] then
        return { undershirt = worn, hidden = false }
    end
    if options.onClip ~= "refuse" then
        local family, position = familyOf(options.families, worn.drawable)
        if family then
            -- The nearest member of the family (by position, earlier first on a tie) that does not clip
            for distance = 1, #family.drawables do
                for _, candidate in ipairs({ family.drawables[position - distance], family.drawables[position + distance] }) do
                    if candidate and not rule.clipsWith[candidate] then
                        return { undershirt = { drawable = math.tointeger(candidate) or candidate, texture = 0 }, hidden = true, swapped = true }
                    end
                end
            end
        end
    end
    return { undershirt = piece(options.default) or none, hidden = true, refused = true }
end

local function samePiece(a, b)
    return a ~= nil and b ~= nil and a.drawable == b.drawable and a.texture == b.texture
end

---One application of the rules to a ped. state: { worn, visual } from the last step (empty: nothing replaced);
---current: the undershirt the ped renders now. While the ped still renders the replacement, the worn undershirt is the
---remembered one (a closed top hides it, taking the top off brings it back); anything else is a new undershirt.
---Returns the resolution (with `worn`) and the next state.
function Layering.Step(state, current, rule, options)
    local worn = (state.visual and samePiece(current, state.visual)) and state.worn or current
    local result = Layering.Resolve(rule, worn, options)
    result.worn = worn
    if samePiece(result.undershirt, worn) or (worn.drawable == options.none and result.undershirt.drawable == options.none) then
        return result, {}
    end
    return result, { worn = worn, visual = result.undershirt }
end

---The undershirt families of a gender: Config.Layering.families when it lists any, else the studio's
function Layering.Families(settings, gender)
    local configured = settings.families and settings.families[gender]
    if type(configured) == "table" and #configured > 0 then
        return configured
    end
    local generated = Layering.data and Layering.data[gender] and Layering.data[gender].families
    return type(generated) == "table" and generated or {}
end

---Layering options of a gender from Config.Layering (and the studio's families)
function Layering.Options(settings, gender)
    local default = settings.defaultUndershirt and settings.defaultUndershirt[gender]
    return {
        none = settings.none and settings.none[gender] or (gender == "female" and 14 or 15),
        default = type(default) == "table" and default or (type(default) == "number" and { drawable = default, texture = 0 }) or false,
        families = Layering.Families(settings, gender),
        onClip = settings.onClip == "refuse" and "refuse" or "swap",
    }
end

---Stores the studio's undershirt analysis of a gender (server/thumbnails/arms.js groupUndershirts / chooseProbes),
---keeping staff decisions on family members (familyConfirmed: [drawable] = family name or false)
function Layering.RecordFamilies(data, gender, result)
    data[gender] = type(data[gender]) == "table" and data[gender] or {}
    local section = data[gender]
    local confirmed = type(section.familyConfirmed) == "table" and section.familyConfirmed or {}
    local families, review = {}, {}
    for index, family in ipairs(type(result.families) == "table" and result.families or {}) do
        local drawables = {}
        for _, drawable in ipairs(family.drawables or {}) do
            if confirmed[tostring(drawable)] == nil then
                drawables[#drawables + 1] = drawable
            end
        end
        families[index] = { name = family.name or ("Undershirts " .. index), drawables = drawables, confidence = family.confidence }
    end
    for _, entry in ipairs(type(result.review) == "table" and result.review or {}) do
        if confirmed[tostring(entry.drawable)] == nil then
            review[#review + 1] = entry
        end
    end
    for drawableKey, name in pairs(confirmed) do
        if name then
            for _, family in ipairs(families) do
                if family.name == name then
                    family.drawables[#family.drawables + 1] = tonumber(drawableKey)
                    table.sort(family.drawables)
                end
            end
        end
    end
    section.families, section.familyReview, section.familyConfirmed = families, review, confirmed
    if type(result.probes) == "table" and #result.probes >= 2 then
        section.probes = { result.probes[1], result.probes[2] }
    end
end

---Staff decision on an undershirt of the family review: `choice` = a family index (it joins that family) or false (it
---belongs to none). Returns the family name or false; nil when the drawable is not queued.
function Layering.ConfirmFamily(data, gender, drawable, choice)
    local section = data[gender]
    local review = section and section.familyReview or {}
    local position
    for index, entry in ipairs(review) do
        if entry.drawable == drawable then
            position = index
        end
    end
    if not position then
        return
    end
    table.remove(review, position)
    section.familyConfirmed = section.familyConfirmed or {}
    local family = type(choice) == "number" and section.families and section.families[choice]
    if family then
        family.drawables[#family.drawables + 1] = drawable
        table.sort(family.drawables)
        section.familyConfirmed[tostring(drawable)] = family.name
        return family.name
    end
    section.familyConfirmed[tostring(drawable)] = false
    return false
end

---Records a top's layering: saved when `result.confidence` reaches `threshold` (or `source` is "staff" / "data"), else
---queued for review; a staff decision is never replaced automatically. Returns "saved", "review" or "kept".
function Layering.RecordTop(data, gender, top, result, threshold, source)
    data[gender] = type(data[gender]) == "table" and data[gender] or {}
    local section = data[gender]
    section.tops = section.tops or {}
    section.review = section.review or {}
    local key = tostring(top)
    local existing = section.tops[key]
    if source ~= "staff" and existing and existing.source == "staff" then
        return "kept"
    end
    local entry = {
        mode = result.mode, forcedUndershirt = piece(result.forcedUndershirt), clipsWith = result.clipsWith or {},
        confidence = result.confidence, c = result.c, l = result.l, source = source,
    }
    if source == "staff" or source == "data" or (result.confidence or 0) >= threshold then
        section.tops[key] = entry
        section.review[key] = nil
        return "saved"
    end
    section.review[key] = entry
    return "review"
end
