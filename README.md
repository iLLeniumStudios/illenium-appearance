# illenium-appearance

A replacement for clothing resources for various frameworks

<div align='center'><h1><a href='https://docs.illenium.dev/free-resources/illenium-appearance/installation/'>Documentation</a></h3></div>
<br>

<img src="https://i.imgur.com/ltLSMmh.png" alt="illenium-appearance with Tattoos" />

Discord: https://discord.illenium.dev

**Note:** Do **NOT** use the `main` branch as it will most likely be broken for you. NO SUPPORT WILL BE PROVIDED IF YOU USE IT. Only use the [latest release](https://github.com/iLLeniumStudios/illenium-appearance/releases/latest)

## Supported Frameworks

- [Qbox](https://github.com/Qbox-project/qbx_core) (qbx_core): native support, works with `setr qbx:enablebridge false`
- [qb-core](https://github.com/qbcore-fivem/qb-core): legacy; QBCore is no longer developed for FiveM upstream
- [ESX Legacy](https://github.com/esx-framework/esx_core) (es_extended 1.16+)
- [ox_core](https://github.com/overextended/ox_core)

The framework is detected once at startup, in this order: `qbx_core`, `ox_core`, `es_extended`, `qb-core` (only started resources count). To force one, set a replicated convar before starting the resource, e.g. `setr illenium:framework qbx` (`qbx`, `qb`, `esx` or `ox`).

## Dependencies

- [oxmysql](https://github.com/overextended/oxmysql) (import the `sql/*.sql` files once; columns added by later versions are created automatically at startup)
- [ox_lib](https://github.com/overextended/ox_lib)
- One of the frameworks above
- [ox_target](https://github.com/overextended/ox_target) or [qb-target](https://github.com/qbcore-fivem/qb-target) (Optional)

## Framework notes

### Qbox

- Uses `qbx_core` exports directly; the qb bridge is not required.
- Boss-managed outfits use the `isboss` flag of the job / gang grade and integrate with `qbx_management`.

### qb-core

- `qb-apartments` depends on `qb-clothing` and will not start without it. Uncomment `provide "qb-clothing"` at the end of `fxmanifest.lua` (do not run a real `qb-clothing` alongside).
- `qb-multicharacter` previews: the stock resource spawns a random freemode model when the saved model is a name, so previews only get dressed when the model matches. To fix it, change `tonumber(model) or false` in `qb-multicharacter/client.lua` (`cDataPed`) to `tonumber(model) or (model and joaat(model)) or false`.

### ESX

- If you do not use `esx_skin`, import `sql/esx_users_skin.sql` to add the `users.skin` column (MariaDB).
- Job `onDuty` is respected for on-duty-only clothing rooms. Boss = grade named `boss`, or the highest grade of the job.
- `/skin` opens the ped menu (same as `/pedmenu`, same `Config.PedMenuGroup`) when `esx_skin` is not running.
- Second job (`job2` extensions, `esx:setJob2`): when the player has a `job2`, it counts as an extra job for `jobs` lists in `Config.Peds`, `Config.Blacklist`, `Config.Whitelist` and per-store lists. Job outfits and clothing rooms still use the main job only.

#### esx_multicharacter

`esx_multicharacter` depends on `esx_skin`, so it will not start once `esx_skin` is removed. illenium-appearance handles the `esx_skin` / `skinchanger` events and exports, so uncomment this line at the end of `fxmanifest.lua` to make it provide them:

```lua
provides { "esx_skin", "skinchanger" }
```

Provided: events `esx_skin:openMenu`, `openRestrictedMenu`, `openSaveableMenu`, `openSaveableRestrictedMenu`, `getLastSkin`, `setLastSkin`, `playerRegistered`, `resetFirstSpawn`, `skinchanger:loadSkin`, `loadClothes`, `getSkin` (returns the current look), `loadDefaultModel`, and the `skinchanger` exports `GetSkin`, `LoadSkin`, `LoadClothes`.
Not provided: the `skinchanger` `GetData` / `GetMaxVals` / `Change` exports, the `esx_skin:save` event and the `esx_skin` server exports.

### ox_core

- Group types `job` and `gang` map to jobs and gangs; "on duty" means the job is the player's active group.
- Boss = highest grade of the group, or any grade granted the `manageOutfits` group permission (`exports.ox_core:SetGroupPermission(group, grade, "manageOutfits", "allow")`). Bosses manage job outfits with `/bossmanagedoutfits` (as on ESX).
- Shop prices are charged in the ox_inventory `money` item.
- Character IDs in allow-lists and blacklists (`citizenid` fields) are compared as strings.

## Features

- Everything from standalone fivem-appearance
- UI from OX Lib
- Player outfits, optionally saved with hair and makeup (`Config.OutfitsIncludeHairAndMakeup`; the overlays are listed in `Config.OutfitHeadOverlays`, share codes copy them, boss-managed outfits never change hair or makeup)
- Rank based Clothing Rooms for Jobs / Gangs
- Boss-managed Job / Gang outfits (`Config.BossManagedOutfits`) with a minimum and optional maximum rank
- Job / Gang locked Stores
- Per-store prices (`cost` on `Config.Stores` entries)
- Tattoo's Support (with `Config.ChargePerTattoo`, tattoos removed before saving or when closing the menu are refunded)
- Optional ped selection in clothing shops (`Config.EnablePedsInClothingShops`)
- Hair Textures
- Polyzone Support
- Ped Menu command (/pedmenu, also /skin on ESX without esx_skin) (Configurable)
- Reload Skin command (/reloadskin)
- Improved code quality
- Plastic Surgeons
- qb-target Support
- Skin migration support (qb-clothing / old fivem-appearance / esx_skin)
- Player specific outfit locations (Restricted via CitizenID)
- Makeup Secondary Color
- Blacklist / Limit Components & Props to certain Jobs / Gangs / CitizenIDs / ACEs (Allows you to have VIP clothing on your Server)
- Blacklist / Limit Peds to certain Jobs / Gangs / CitizenIDs / ACEs
- Whitelist Components & Props globally (`shared/whitelist.lua`) or per store (`blacklist` / `whitelist` on `Config.Stores` entries)
- Persist Job / Gang Clothes on reconnects / logout
- Themes Support (Default & QBCore provided out of the box)
- Disable Components / Props Entirely (Clothing as items support)
- Automatic arms for the picked jacket / top, preventing the "torso bug" (`Config.AutoArms`, addon tops via `Config.AutoArmsOverrides`)
- Clothing groups: extra menu sections that step only through configured drawables of a component / prop (`Config.ClothingGroups`)
- Saved appearances and outfits remember the clothing collection of each drawable (on FiveM clients with ped collection natives), so they stay correct when addon clothing packs are added or removed

## Shop purchase events

After a successful purchase in a clothing, barber, tattoo or surgeon shop (not the ped menu), two local events fire, e.g. for clothes-as-items scripts:

```lua
-- client
AddEventHandler("illenium-appearance:client:shopPurchased", function(data)
    -- data.shopType: "clothing" | "barber" | "tattoo" | "surgeon"
    -- data.storeIndex: index into Config.Stores, or nil when the shop was opened by another resource
    -- data.previousAppearance: look when the shop was opened; data.appearance: the purchased look
end)

-- server (src = the buyer)
AddEventHandler("illenium-appearance:server:shopPurchased", function(src, data)
    -- data.price: the amount charged; data.storeIndex: the store resolved on the server (nil = default prices)
    -- data.previousAppearance: the saved look before the purchase, read from the database
    -- data.appearance: the purchased look, as sent by the client and saved
end)
```

Both are plain local events: register them with `AddEventHandler`, not `RegisterNetEvent`, otherwise clients could fake the server one. On the server, `price`, `storeIndex` and `previousAppearance` come from the server itself; `appearance` is what the client sent.

## New Preview (with Tattoos)

https://streamable.com/qev2h7

## Documentation

Read the docs here: https://docs.illenium.dev

## Credits
- Original Script: https://github.com/pedr0fontoura/fivem-appearance
- Tattoo's Support: https://github.com/franfdezmorales/fivem-appearance
- Last Maintained Fork for QB: https://github.com/mirrox1337/aj-fivem-appearance
