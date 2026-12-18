fx_version "cerulean"
game "gta5"

author "snakewiz & iLLeniumStudios"
description "A flexible player customization script for FiveM servers."
repository "https://github.com/iLLeniumStudios/illenium-appearance"
version "main"

lua54 "yes"

client_scripts {
  "game/constants.lua",
  "game/util.lua",
  "game/customization.lua",
  "game/camera.lua",
  "game/thumbnails.lua",
  "game/nui.lua",
  "game/ui.lua",
  "client/outfits.lua",
  "client/common.lua",
  "client/editor.lua",
  "client/zones.lua",
  "client/framework/framework.lua",
  "client/framework/qb/compatibility.lua",
  "client/framework/qb/main.lua",
  "client/framework/qb/migrate.lua",
  "client/framework/qbx/main.lua",
  "client/framework/esx/compatibility.lua",
  "client/framework/esx/main.lua",
  "client/framework/ox/main.lua",
  "client/target/target.lua",
  "client/target/qb.lua",
  "client/target/ox.lua",
  "client/management/management.lua",
  "client/management/common.lua",
  "client/management/qb.lua",
  "client/management/qbx.lua",
  "client/management/esx.lua",
  "client/radial/radial.lua",
  "client/radial/qb.lua",
  "client/radial/ox.lua",
  "client/stats.lua",
  "client/defaults.lua",
  "client/blips.lua",
  "client/props.lua",
  "client/client.lua",
  "client/outfitbag.lua",
  "client/clothingitems.lua",
  "client/exports.lua",
}

server_scripts {
  "@oxmysql/lib/MySQL.lua",
  "server/database/database.lua",
  "server/database/jobgrades.lua",
  "server/database/managementoutfits.lua",
  "server/database/playeroutfitcodes.lua",
  "server/database/playeroutfits.lua",
  "server/database/players.lua",
  "server/database/playerskins.lua",
  "server/database/starteroutfits.lua",
  "server/database/users.lua",
  "server/database/wornclothing.lua",
  "server/framework/qb/main.lua",
  "server/framework/qb/migrate.lua",
  "server/framework/qbx/main.lua",
  "server/framework/esx/main.lua",
  "server/framework/esx/migrate.lua",
  "server/framework/esx/callbacks.lua",
  "server/framework/esx/management.lua",
  "server/framework/ox/main.lua",
  "server/util.lua",
  "server/validation.lua",
  "server/server.lua",
  "server/inventory/inventory.lua",
  "server/inventory/ox.lua",
  "server/inventory/framework.lua",
  "server/clothingitems.lua",
  "server/outfitbag.lua",
  "server/starteroutfits.lua",
  "server/discord.lua",
  "server/permissions.lua",
  "server/exports.lua"
}

shared_scripts {
  "shared/config.lua",
  "shared/blacklist.lua",
  "shared/whitelist.lua",
  "shared/peds.lua",
  "shared/tattoos.lua",
  "shared/theme.lua",
  "shared/framework/framework.lua",
  "shared/framework/esx/util.lua",
  "locales/locales.lua",
  "locales/ar.lua",
  "locales/bg.lua",
  "locales/cs.lua",
  "locales/de.lua",
  "locales/en.lua",
  "locales/es-ES.lua",
  "locales/fr.lua",
  "locales/hu.lua",
  "locales/it.lua",
  "locales/ja.lua",
  "locales/nl.lua",
  "locales/pt.lua",
  "locales/pt-BR.lua",
  "locales/ro-RO.lua",
  "locales/id.lua",
  "locales/zh-CN.lua",
  "locales/zh-TW.lua",
  "locales/pl.lua",
  "locales/he.lua",
  "locales/tr.lua",
  "@ox_lib/init.lua"
}

files {
  -- UI loader; it opens the configured variant from web/dist/<variant>/ (Config.UI)
  "web/dist/index.html",
  -- Every UI variant's pages, scripts, styles, data, images and fonts
  "web/dist/**/*.html",
  "web/dist/**/*.js",
  "web/dist/**/*.css",
  "web/dist/**/*.json",
  "web/dist/**/*.png",
  "web/dist/**/*.jpg",
  "web/dist/**/*.jpeg",
  "web/dist/**/*.webp",
  "web/dist/**/*.gif",
  "web/dist/**/*.svg",
  "web/dist/**/*.ico",
  "web/dist/**/*.woff",
  "web/dist/**/*.woff2",
  "web/dist/**/*.ttf",
  "web/dist/**/*.otf",
  -- Clothing thumbnails (Config.Thumbnails); new images need a resource restart before the UI can load them
  "thumbnails/**/*.webp",
  "thumbnails/**/*.png",
  "thumbnails/**/*.jpg",
}

dependencies {
    'oxmysql',
    'ox_lib'
}

ui_page "web/dist/index.html"

-- ESX: uncomment if you use esx_multicharacter (or other resources that depend on esx_skin / skinchanger)
-- provides { "esx_skin", "skinchanger" }

-- qb-core: uncomment if you use qb-apartments (it depends on qb-clothing). Do not use together with a real qb-clothing.
-- provide "qb-clothing"
