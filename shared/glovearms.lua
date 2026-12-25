-- Gloves and arms (Config.GloveArms; README "Auto arms and gloves"). GTA draws gloves as arms (component 3) drawables: one
-- drawable per glove style and arm shape, where the arm shape follows the top (Config.AutoArms picks the bare arms of a
-- top). Pure: a style is { name, arms = { [bare arms drawable] = gloved arms drawable } }.
GloveArms = {}

---The glove style worn with arms drawable `arms`: its index and the bare arms it stands for; nil for bare arms
function GloveArms.FindStyle(styles, arms)
    for index, style in ipairs(type(styles) == "table" and styles or {}) do
        for bare, gloved in pairs(type(style.arms) == "table" and style.arms or {}) do
            if gloved == arms then
                return index, bare
            end
        end
    end
end

---Arms for a new top whose bare arms are `bareArms` while `currentArms` is worn: the worn glove style in the top's arm
---shape. Returns the arms drawable and whether the gloves stayed on (false: that style has no variant for the shape,
---the bare arms are used; true also when no gloves are worn).
function GloveArms.Fit(styles, currentArms, bareArms)
    local index = GloveArms.FindStyle(styles, currentArms)
    if not index then
        return bareArms, true
    end
    local gloved = styles[index].arms[bareArms]
    if type(gloved) == "number" then
        return gloved, true
    end
    return bareArms, false
end
