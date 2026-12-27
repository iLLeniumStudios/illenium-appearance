-- The shipped UI (web/dist/default) reads the `illume` table of the active theme; every key is optional and a missing or
-- invalid one keeps the default below. The other keys only style older UIs and custom variants that use them.
Config.Theme = {
    currentTheme = "illume",
    themes = {
        {
            id = "illume",
            illume = {
                accent = "#9d86ff",       -- neon accent, "#rrggbb": the one colour of focus, selection and the window key tab
                light = "auto",           -- "day" (denser plates over bright scenes), "night", or "auto" (by the game clock)
                radius = 4,               -- window corner radius in px, 0-8 (controls use smaller radii)
                scale = 1,                -- size of the whole interface, 0.6-1.3; with illenium-framework its ui.scale counts instead
                fontScale = 1,            -- every font size times this, 0.8-1.5
                density = "comfortable",  -- "compact" | "comfortable" | "spacious"
                panelOpacity = 0.7,       -- window face opacity at night, 0.5-1 (day adds 0.02)
                animations = true         -- false: no movement, 120 ms fades only
            },
            borderRadius = "4px",
            fontColor = "255, 255, 255",
            fontColorHover = "255, 255, 255",
            fontColorSelected = "0, 0, 0",
            fontFamily = "Barlow",
            primaryBackground = "12, 14, 20",
            primaryBackgroundSelected = "157, 134, 255",
            secondaryBackground = "4, 5, 9",
            scaleOnHover = false,
            sectionFontWeight = "normal",
            smoothBackgroundTransition = false
        },
        {
            id = "default",
            borderRadius = "4px",
            fontColor = "255, 255, 255",
            fontColorHover = "255, 255, 255",
            fontColorSelected = "0, 0, 0",
            fontFamily = "Inter",
            primaryBackground = "0, 0, 0",
            primaryBackgroundSelected = "255, 255, 255",
            secondaryBackground = "0, 0, 0",
            scaleOnHover = false,
            sectionFontWeight = "normal",
            smoothBackgroundTransition = false
        },
        {
            id = "qb-core",
            borderRadius = "3vh",
            fontColor = "255, 255, 255",
            fontColorHover = "255, 255, 255",
            fontColorSelected = "255, 255, 255",
            fontFamily = "Poppins",
            primaryBackground = "220, 20, 60",
            primaryBackgroundSelected = "220, 20, 60",
            secondaryBackground = "23, 23, 23",
            scaleOnHover = true,
            sectionFontWeight = "bold",
            smoothBackgroundTransition = true
        },
        {
            id = "project-sloth",
            borderRadius = "6vh",
            fontColor = "255, 255, 255",
            fontColorHover = "255, 255, 255",
            fontColorSelected = "255, 255, 255",
            fontFamily = "Inter",
            primaryBackground = "2, 241, 181",
            primaryBackgroundSelected = "2, 241, 181",
            secondaryBackground = "27, 24, 69",
            scaleOnHover = true,
            sectionFontWeight = "bold",
            smoothBackgroundTransition = false
        },
        {
            id = "not-heavily-inspired",
            borderRadius = "10vh",
            fontColor = "255, 255, 255",
            fontColorHover = "255, 255, 255",
            fontColorSelected = "255, 255, 255",
            fontFamily = "Inter",
            primaryBackground = "149, 239, 119",
            primaryBackgroundSelected = "242, 163, 101",
            secondaryBackground = "25, 46, 70",
            scaleOnHover = true,
            sectionFontWeight = "bold",
            smoothBackgroundTransition = false
        }
    }
}
