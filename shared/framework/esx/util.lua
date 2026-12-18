if not Framework.ESX() then return end

-- skinchanger's flat fields of the clothes: { drawable field, texture field } per component / prop id
Framework.SkinchangerSlots = {
    component = {
        [1] = { "mask_1", "mask_2" },
        [3] = { "arms", "arms_2" },
        [4] = { "pants_1", "pants_2" },
        [5] = { "bags_1", "bags_2" },
        [6] = { "shoes_1", "shoes_2" },
        [7] = { "chain_1", "chain_2" },
        [8] = { "tshirt_1", "tshirt_2" },
        [9] = { "bproof_1", "bproof_2" },
        [10] = { "decals_1", "decals_2" },
        [11] = { "torso_1", "torso_2" }
    },
    prop = {
        [0] = { "helmet_1", "helmet_2" },
        [1] = { "glasses_1", "glasses_2" },
        [2] = { "ears_1", "ears_2" },
        [6] = { "watches_1", "watches_2" },
        [7] = { "bracelets_1", "bracelets_2" }
    }
}

-- skinchanger's head overlays (name_1 style, name_2 opacity 0-10, name_3 color, name_4 second color) edited by barbers
Framework.SkinchangerOverlays = { beard = "beard", eyebrows = "eyebrows", makeup = "makeUp", lipstick = "lipstick" }

---Adds skinchanger's flat fields (sex, clothes, hair, eye colour, the barber's overlays) to an appearance and returns it:
---ESX scripts read them from skinchanger:getSkin, exports.skinchanger:GetSkin and esx_skin's server exports.
function Framework.AddSkinchangerFields(appearance)
    appearance.sex = appearance.model == "mp_m_freemode_01" and 0 or 1
    for kind, slots in pairs(Framework.SkinchangerSlots) do
        local idKey = kind == "prop" and "prop_id" or "component_id"
        for _, slot in pairs(appearance[kind == "prop" and "props" or "components"] or {}) do
            local fields = type(slot) == "table" and slots[slot[idKey]]
            if fields and type(slot.drawable) == "number" then
                appearance[fields[1]] = slot.drawable
                -- skinchanger keeps texture 0 for a prop that is off
                appearance[fields[2]] = slot.drawable >= 0 and tonumber(slot.texture) or 0
            end
        end
    end
    local hair = appearance.hair
    if type(hair) == "table" then
        appearance.hair_1, appearance.hair_2 = hair.style, hair.texture
        appearance.hair_color_1, appearance.hair_color_2 = hair.color, hair.highlight
    end
    appearance.eye_color = appearance.eyeColor
    local overlays = type(appearance.headOverlays) == "table" and appearance.headOverlays or {}
    for name, overlayName in pairs(Framework.SkinchangerOverlays) do
        local overlay = overlays[overlayName]
        if type(overlay) == "table" and tonumber(overlay.opacity) then
            appearance[name .. "_1"] = overlay.style
            appearance[name .. "_2"] = math.floor(tonumber(overlay.opacity) * 10 + 0.5)
            appearance[name .. "_3"] = overlay.color
            appearance[name .. "_4"] = overlay.secondColor
        end
    end
    return appearance
end

function Framework.ConvertComponents(oldSkin, components)
    return {
        {
            component_id = 0,
            drawable = (components and components[1].drawable) or 0,
            texture = (components and components[1].texture) or 0
        },
        {
            component_id = 1,
            drawable = oldSkin.mask_1 or (components and components[2].drawable) or 0,
            texture = oldSkin.mask_2 or (components and components[2].texture) or 0
        },
        {
            component_id = 2,
            drawable = (components and components[3].drawable) or 0,
            texture = (components and components[3].texture) or 0
        },
        {
            component_id = 3,
            drawable = oldSkin.arms or (components and components[4].drawable) or 0,
            texture = oldSkin.arms_2 or (components and components[4].texture) or 0,
        },
        {
            component_id = 4,
            drawable = oldSkin.pants_1 or (components and components[5].drawable) or 0,
            texture = oldSkin.pants_2 or (components and components[5].texture) or 0
        },
        {
            component_id = 5,
            drawable = oldSkin.bags_1 or (components and components[6].drawable) or 0,
            texture = oldSkin.bags_2 or (components and components[6].texture) or 0
        },
        {
            component_id = 6,
            drawable = oldSkin.shoes_1 or (components and components[7].drawable) or 0,
            texture = oldSkin.shoes_2 or (components and components[7].texture) or 0
        },
        {
            component_id = 7,
            drawable = oldSkin.chain_1 or (components and components[8].drawable) or 0,
            texture = oldSkin.chain_2 or (components and components[8].texture) or 0
        },
        {
            component_id = 8,
            drawable = oldSkin.tshirt_1 or (components and components[9].drawable) or 0,
            texture = oldSkin.tshirt_2 or (components and components[9].texture) or 0
        },
        {
            component_id = 9,
            drawable = oldSkin.bproof_1 or (components and components[10].drawable) or 0,
            texture = oldSkin.bproof_2 or (components and components[10].texture) or 0
        },
        {
            component_id = 10,
            drawable = oldSkin.decals_1 or (components and components[11].drawable) or 0,
            texture = oldSkin.decals_2 or (components and components[11].texture) or 0
        },
        {
            component_id = 11,
            drawable = oldSkin.torso_1 or (components and components[12].drawable) or 0,
            texture = oldSkin.torso_2 or (components and components[12].texture) or 0
        }
    }
end

function Framework.ConvertProps(oldSkin, props)
    return {
        {
            texture = oldSkin.helmet_2 or (props and props[1].texture) or -1,
            drawable = oldSkin.helmet_1 or (props and props[1].drawable) or -1,
            prop_id = 0
        },
        {
            texture = oldSkin.glasses_2 or (props and props[2].texture) or -1,
            drawable = oldSkin.glasses_1 or (props and props[2].drawable) or -1,
            prop_id = 1
        },
        {
            texture = oldSkin.ears_2 or (props and props[3].texture) or -1,
            drawable = oldSkin.ears_1 or (props and props[3].drawable) or -1,
            prop_id = 2
        },
        {
            texture = oldSkin.watches_2 or (props and props[4].texture) or -1,
            drawable = oldSkin.watches_1 or (props and props[4].drawable) or -1,
            prop_id = 6
        },
        {
            texture = oldSkin.bracelets_2 or (props and props[5].texture) or -1,
            drawable = oldSkin.bracelets_1 or (props and props[5].drawable) or -1,
            prop_id = 7
        }
    }
end
