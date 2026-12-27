-- Arms and gloves data the capture studio generates (README "Capture studio", docs/capture-studio.md), merged over the
-- hand-written config at start and whenever the studio saves:
--   data/autoarms.json  { version = 1, [gender] = {
--       tops = { ["<top drawable>"] = { drawable, texture, source = "auto" | "staff", confidence, c, l, ac, al } },
--       review = { ["<top drawable>"] = { drawable, texture, confidence, scores = { { drawable, score } }, c, l } } } }
--     Arms for tops GTA has no forced-component data for (addon packs). Entries win over Config.AutoArmsOverrides; c / l
--     (the top's collection and index in it) and ac / al (the arms') find the pieces again after packs shifted the
--     global drawable numbers: a fit with c / l applies by collection only, one without by drawable (base game and DLC
--     tops). review: fits below the auto-accept confidence, waiting for staff.
--   data/glovearms.json { version = 1, [gender] = {
--       shapes = { bare arms drawables }, styles = { { name, arms = { ["<bare>"] = gloved }, confidence } },
--       review = { { drawable, shape, style, confidence, reason } }, confirmed = { ["<drawable>"] = { style, shape } } } }
--     Config.GloveArms-style glove styles; a generated style replaces a config style of the same name. review: gloved
--     drawables the generator was unsure of (style: the suggested style index, nil for a new one); confirmed: staff
--     decisions a later generation keeps (style: a style name, or false for "not a glove").
-- Pure apart from ArmsData.Load (LoadResourceFile through the given reader).
ArmsData = {
    VERSION = 1,
    AUTOARMS_FILE = "data/autoarms.json",
    GLOVEARMS_FILE = "data/glovearms.json",
    GENDERS = { "male", "female" },
    -- [gender][collection][localIndex] = { drawable, texture, armsCollection, armsLocal } (rebuilt by Apply)
    byCollection = { male = {}, female = {} },
    -- The data last applied (data/autoarms.json, data/glovearms.json)
    autoarms = nil,
    glovearms = nil,
}

local base -- the config's own AutoArmsOverrides / GloveArms, kept on the first Apply

local function deepCopy(value)
    if type(value) ~= "table" then
        return value
    end
    local copy = {}
    for key, inner in pairs(value) do
        copy[key] = deepCopy(inner)
    end
    return copy
end

-- A drawable / texture / local index as an integer (JSON numbers decode as floats), or nil
local function toIndex(value)
    local integer = type(value) == "number" and math.tointeger(value)
    return integer and integer >= 0 and integer <= 9999 and integer or nil
end

---An empty data file
function ArmsData.Empty()
    return { version = ArmsData.VERSION, male = {}, female = {} }
end

---The data file's table, or a new empty one when the text is missing, broken or of another version
function ArmsData.Decode(text)
    if type(text) == "string" and text ~= "" then
        local ok, data = pcall(json.decode, text)
        if ok and type(data) == "table" and data.version == ArmsData.VERSION then
            for _, gender in ipairs(ArmsData.GENDERS) do
                data[gender] = type(data[gender]) == "table" and data[gender] or {}
            end
            return data
        end
    end
    return ArmsData.Empty()
end

function ArmsData.Encode(data)
    return json.encode(data)
end

---Rebuilds config.AutoArmsOverrides and config.GloveArms from the config's own values and the data files
function ArmsData.Apply(config, autoarms, glovearms)
    base = base or { overrides = deepCopy(config.AutoArmsOverrides or {}), gloves = deepCopy(config.GloveArms or {}) }
    ArmsData.autoarms, ArmsData.glovearms = autoarms, glovearms
    local overrides, gloves = deepCopy(base.overrides), deepCopy(base.gloves)
    for _, gender in ipairs(ArmsData.GENDERS) do
        overrides[gender] = overrides[gender] or {}
        ArmsData.byCollection[gender] = {}
        local tops = autoarms and autoarms[gender] and autoarms[gender].tops
        for key, entry in pairs(type(tops) == "table" and tops or {}) do
            local top = tonumber(key)
            if top and type(entry) == "table" and toIndex(entry.drawable) then
                local arms = { drawable = toIndex(entry.drawable), texture = toIndex(entry.texture) or 0 }
                local localIndex, armsLocal = toIndex(entry.l), toIndex(entry.al)
                -- Addon tops are found by collection only: their drawable number moves when packs change
                if type(entry.c) ~= "string" or entry.c == "" or not localIndex then
                    overrides[gender][math.tointeger(top) or top] = arms
                else
                    local byIndex = ArmsData.byCollection[gender][entry.c] or {}
                    ArmsData.byCollection[gender][entry.c] = byIndex
                    byIndex[localIndex] = {
                        drawable = arms.drawable, texture = arms.texture,
                        armsCollection = type(entry.ac) == "string" and armsLocal and entry.ac or nil,
                        armsLocal = type(entry.ac) == "string" and armsLocal or nil,
                    }
                end
            end
        end
        gloves[gender] = gloves[gender] or {}
        local styles = glovearms and glovearms[gender] and glovearms[gender].styles
        for _, style in ipairs(type(styles) == "table" and styles or {}) do
            if type(style) == "table" and type(style.arms) == "table" then
                local arms = {}
                for bare, gloved in pairs(style.arms) do
                    if toIndex(tonumber(bare)) and toIndex(gloved) then
                        arms[toIndex(tonumber(bare))] = toIndex(gloved)
                    end
                end
                local replaced = false
                for index, existing in ipairs(gloves[gender]) do
                    if style.name and existing.name == style.name then
                        gloves[gender][index] = { name = style.name, arms = arms }
                        replaced = true
                        break
                    end
                end
                if not replaced then
                    gloves[gender][#gloves[gender] + 1] = { name = style.name, arms = arms }
                end
            end
        end
    end
    config.AutoArmsOverrides, config.GloveArms = overrides, gloves
end

---Reads both data files (`read(path)` -> text or nil) and applies them to `config`
function ArmsData.Load(config, read)
    ArmsData.Apply(config, ArmsData.Decode(read(ArmsData.AUTOARMS_FILE)), ArmsData.Decode(read(ArmsData.GLOVEARMS_FILE)))
end

---Fitted arms of a top by its collection, or nil
function ArmsData.FindByCollection(gender, collection, localIndex)
    local byIndex = collection and ArmsData.byCollection[gender] and ArmsData.byCollection[gender][collection]
    return byIndex and localIndex and byIndex[localIndex] or nil
end

---The bare arms shapes the glove generator found for a gender (sorted), or nil
function ArmsData.Shapes(gender)
    local section = ArmsData.glovearms and ArmsData.glovearms[gender]
    local shapes = section and section.shapes
    return type(shapes) == "table" and #shapes > 0 and shapes or nil
end

---The arms fit of a top from candidate scores { { drawable, texture, score, bad } } (lower is better; bad: the part of
---the score that is wrong for every top, server/thumbnails/arms.js scoreArms): the best candidate and a confidence 0-1
---from how clearly it beats the runner-up and how low its `bad` (else score) is. `quality`: the bad score at which the
---confidence halves (a fit with skin through the top or floating arms is never sure).
function ArmsData.Pick(scores, quality)
    local sorted = {}
    for _, entry in ipairs(type(scores) == "table" and scores or {}) do
        if type(entry) == "table" and toIndex(entry.drawable) and type(entry.score) == "number" then
            sorted[#sorted + 1] = entry
        end
    end
    if #sorted == 0 then
        return
    end
    table.sort(sorted, function(a, b)
        if a.score ~= b.score then
            return a.score < b.score
        end
        return a.drawable < b.drawable
    end)
    local best, second = sorted[1], sorted[2]
    local margin = 1
    if second then
        margin = second.score > 0 and math.min(1, (second.score - best.score) / second.score * 2) or 0
    end
    quality = quality or 0.02
    local confidence = margin * (quality / (quality + math.max(0, type(best.bad) == "number" and best.bad or best.score)))
    return {
        drawable = toIndex(best.drawable),
        texture = toIndex(best.texture) or 0,
        score = best.score,
        confidence = math.floor(confidence * 1000 + 0.5) / 1000,
        scores = sorted,
    }
end

local function section(data, gender)
    data[gender] = type(data[gender]) == "table" and data[gender] or {}
    return data[gender]
end

---Records a top's arms fit: saved as an override when `fit.confidence` reaches `threshold` (or `source` is "staff"),
---else queued for review. A staff fit is never replaced by an automatic one. Returns "saved", "review" or "kept".
function ArmsData.RecordTop(data, gender, top, fit, threshold, source)
    local genderData = section(data, gender)
    genderData.tops = genderData.tops or {}
    genderData.review = genderData.review or {}
    local key = tostring(top)
    local existing = genderData.tops[key]
    if source ~= "staff" and existing and existing.source == "staff" then
        return "kept"
    end
    local entry = {
        drawable = fit.drawable, texture = fit.texture or 0, confidence = fit.confidence,
        c = fit.c, l = fit.l, ac = fit.ac, al = fit.al,
    }
    if source == "staff" or (fit.confidence or 0) >= threshold then
        entry.source = source == "staff" and "staff" or "auto"
        genderData.tops[key] = entry
        genderData.review[key] = nil
        return "saved"
    end
    entry.scores = fit.scores
    genderData.review[key] = entry
    return "review"
end

---Forgets what staff chose for a top (by its collection when it has one); returns whether there was something
function ArmsData.ForgetTop(data, gender, top, c, l)
    local tops, found = section(data, gender).tops or {}, false
    for key, entry in pairs(tops) do
        local same = key == tostring(top)
        if entry.c and entry.c ~= "" and entry.l then
            same = entry.c == c and entry.l == l
        end
        if same and entry.source == "staff" then
            tops[key], found = nil, true
        end
    end
    return found
end

---Stores a glove generation (server/thumbnails/arms.js groupGloves) for a gender, keeping staff decisions: a confirmed
---drawable goes to its confirmed style (or nowhere) and leaves the review
function ArmsData.RecordGloves(data, gender, result)
    local genderData = section(data, gender)
    local confirmed = type(genderData.confirmed) == "table" and genderData.confirmed or {}
    local styles, review = {}, {}
    for index, style in ipairs(type(result.styles) == "table" and result.styles or {}) do
        local arms = {}
        for bare, gloved in pairs(type(style.arms) == "table" and style.arms or {}) do
            if not confirmed[tostring(gloved)] then
                arms[tostring(bare)] = gloved
            end
        end
        styles[index] = { name = style.name or ("Gloves " .. index), arms = arms, confidence = style.confidence }
    end
    for _, entry in ipairs(type(result.review) == "table" and result.review or {}) do
        if not confirmed[tostring(entry.drawable)] then
            review[#review + 1] = entry
        end
    end
    for drawableKey, decision in pairs(confirmed) do
        if decision.style then
            local target
            for _, style in ipairs(styles) do
                if style.name == decision.style then
                    target = style
                end
            end
            if not target then
                target = { name = decision.style, arms = {}, confidence = 1 }
                styles[#styles + 1] = target
            end
            target.arms[tostring(decision.shape)] = tonumber(drawableKey)
        end
    end
    genderData.shapes, genderData.styles, genderData.review, genderData.confirmed = result.shapes or {}, styles, review, confirmed
end

---Staff decision on a gloved drawable of the review: `choice` = a style index (the drawable joins it at `shape`), "new"
---(a style of its own) or false (not a glove). Returns the style name or false; nil when the drawable is not queued.
function ArmsData.ConfirmGlove(data, gender, drawable, shape, choice)
    local genderData = section(data, gender)
    genderData.styles = genderData.styles or {}
    genderData.confirmed = genderData.confirmed or {}
    local review = genderData.review or {}
    local position
    for index, entry in ipairs(review) do
        if entry.drawable == drawable then
            position = index
        end
    end
    if not position or not toIndex(shape) then
        return
    end
    table.remove(review, position)
    local name = false
    if choice == "new" then
        name = ("Gloves %d"):format(#genderData.styles + 1)
        genderData.styles[#genderData.styles + 1] = { name = name, arms = { [tostring(shape)] = drawable }, confidence = 1 }
    elseif type(choice) == "number" and genderData.styles[choice] then
        local style = genderData.styles[choice]
        name = style.name
        style.arms = style.arms or {}
        style.arms[tostring(shape)] = drawable
    end
    genderData.confirmed[tostring(drawable)] = { style = name, shape = shape }
    return name
end
