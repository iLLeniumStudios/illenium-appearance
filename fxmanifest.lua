fx_version "cerulean"
game "gta5"

author "snakewiz & iLLeniumStudios"
description "A flexible player customization script for FiveM servers."
repository "https://github.com/iLLeniumStudios/illenium-appearance"
version "6.0.1"

lua54 "yes"

-- Shared first: client and server scripts use Config, ArmsData, Layering, ox_lib (lib) at load time
shared_scripts {
  "shared/config.lua",
  "shared/defaults.lua",
  "shared/pricing.lua",
  "shared/glovearms.lua",
  "shared/armsdata.lua",
  "shared/layering.lua",
  "shared/drafts.lua",
  "shared/stock.lua",
  "shared/pieces.lua",
  "shared/storeoutfits.lua",
  "shared/thumbnails.lua",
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

client_scripts {
  "game/constants.lua",
  "game/util.lua",
  "game/customization.lua",
  "game/room.lua",
  "game/camera.lua",
  "game/controller.lua",
  "game/figures.lua",
  "game/thumbnails.lua",
  "game/clothingnames.lua",
  "game/scale.lua",
  "game/nui.lua",
  "game/ui.lua",
  "client/interface.lua",
  "client/outfits.lua",
  "client/common.lua",
  "client/editor.lua",
  "client/outfitroom.lua",
  "client/zones.lua",
  "client/framework/framework.lua",
  "client/framework/qb/compatibility.lua",
  "client/framework/qb/main.lua",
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
  "client/management/ox.lua",
  "client/radial/radial.lua",
  "client/radial/qb.lua",
  "client/radial/ox.lua",
  "client/stats.lua",
  "client/defaults.lua",
  "client/blips.lua",
  "client/props.lua",
  "client/outfitmenu.lua",
  "client/client.lua",
  "client/outfitbag.lua",
  "client/clothingitems.lua",
  "client/stealing.lua",
  "client/issuedoutfits.lua",
  "client/drafts.lua",
  "client/nuiapi.lua",
  "client/thumbstudio.lua",
  "client/studio.lua",
  "client/staffmode.lua",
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
  "server/prices.lua",
  "server/clothingitems.lua",
  "server/issuedoutfits.lua",
  "server/outfitbag.lua",
  "server/starteroutfits.lua",
  "server/migrate.lua",
  "server/staffmode.lua",
  "server/thumbnails.lua",
  "server/thumbnails/image.js",
  "server/thumbnails/manifest.js",
  "server/thumbnails/upload.js",
  "server/thumbnails/publish.js",
  "server/thumbnails/companion.js",
  "server/thumbnails/arms.js",
  "server/thumbnails/capture.js",
  "server/discord.lua",
  "server/permissions.lua",
  "server/exports.lua",
  "server/framework/esx/compatibility.lua"
}
files {
  -- The UI loader (web/dist/index.html) and every UI variant in web/dist/<variant>/ (Config.UI); one broad pattern, as a
  -- pattern matching no file prints a "could not find file" warning on every start
  "web/dist/**/*",
  -- No clothing images: thumbnails/ is the capture studio's server-side working folder. Players get images from a media
  -- host or the opt-in illenium-appearance-thumbnails resource (README "Clothing thumbnails")
}

dependencies {
    'oxmysql',
    'ox_lib'
}

ui_page "web/dist/index.html"

-- Only needed to satisfy other resources' `dependencies` (exports and events work without it). `provide` also makes
-- GetResourceState / ensure / start of the provided name act on illenium-appearance, so keep these off unless needed.
-- ESX: uncomment if a resource you run lists esx_skin / skinchanger as a dependency (e.g. esx_clotheshop, esx_barbershop,
-- esx_multicharacter before 1.16), or remove that dependency line from it instead. Never run the real ones alongside.
-- provides { "esx_skin", "skinchanger" }

-- qb-core: uncomment if you use qb-apartments or qb-houses (they depend on qb-clothing), or remove that dependency
-- line from them instead. Do not use together with a real qb-clothing.
-- provide "qb-clothing"
