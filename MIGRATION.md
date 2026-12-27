# Upgrading to the rewrite core (unreleased)

Nothing changes until you turn the new options on, except:

- **Prices:** `Config.ClothingItems.prices` is now `Config.ClothingPrices.slots`. A config that still has the old key and
  no `Config.ClothingPrices` keeps its prices; move them when you next edit the config.
- **`/migrateskins`:** takes the source (`qb-clothing`, `fivem-appearance`, `skinchanger`) on every framework and only
  previews; add `apply` to write. Back up first.
- **The UI is new.** `Config.UI = "classic"` (or `setr illenium-appearance:ui classic`) keeps the one of 6.x, without
  staff mode and the other new screens. The `chase` and `murderface` variants are gone.
- **Shops** open when any account in `Config.ShopPayment.accounts` (default `{ "cash" }`) can pay the store price.
- **Character creation drafts** are on (`Config.CreatorDrafts`): a creation interrupted by a crash resumes where it
  stopped. Set `enabled = false` to turn it off.
- **New items** (only when their option is on): `illenium_uniform` (`Config.IssuedOutfits`), an outfit item
  (`Config.ClothingItems.outfitItem`). Definitions: README "Issued outfits", "Clothing items".
- **Thumbnails captured in game** need `screenshot-basic` and `add_ace group.admin command.appearancethumbs allow`.

# Upgrading from 5.x to 6.0

6.0.0 changes how saves and purchases are checked, adds database tables and columns and removes one server event.
Follow the steps in order. See [CHANGELOG.md](CHANGELOG.md) for the full list of changes.

## 1. Back up

- Back up the database (at least `playerskins` / `users.skin`, `player_outfits`, `player_outfit_codes`,
  `management_outfits`). Startup migrations alter these tables and cannot be undone.
- Keep a copy of your old `illenium-appearance` folder, especially `shared/config.lua`, `shared/blacklist.lua`,
  `shared/peds.lua`, `shared/tattoos.lua` and any locale edits.

## 2. Replace the resource

- Download `illenium-appearance.zip` from the release page (not the `main` branch) and replace the whole folder. The
  UI is prebuilt in `web/dist` and contains every variant; do not keep files from the old `web/` folder.
- Dependencies: `oxmysql` and `ox_lib` are now declared in `fxmanifest.lua` and must start before illenium-appearance.

## 3. Config

- You may keep your old `shared/config.lua`: `shared/defaults.lua` gives every setting added since 5.7.0 its shipped
  value, and fills missing keys of settings tables. Values you set are never changed. Do not edit `shared/defaults.lua`.
- Re-apply your edits to `shared/blacklist.lua`, `shared/peds.lua` and `shared/tattoos.lua` on top of the new files
  (they gained new entries and the new `whitelist.lua` sits next to them).
- Defaults that change behaviour:
  - `Config.PurchaseRequiresStore = true` (see below).
  - `Config.MaxOutfits = 100` outfits per character.
  - `Config.OutfitSharing.enabled = true` (hand an outfit to a nearby player).
  - `Config.AutoArms = true` (arms follow the picked top).
  - `Config.PedMenuEditWindow = 600` seconds.
- Notable new options (all off unless noted): `Config.UI`, `Config.ClothingItems`, `Config.OutfitBag`,
  `Config.Inventory` (`"auto"`), `Config.OutfitsInEditor`, `Config.StarterOutfits`, `Config.OutfitsIncludeHairAndMakeup`,
  `Config.RandomOutfit`, `Config.FaceImportExport`, `Config.Thumbnails`, `Config.CameraLight` / `CameraPoses` /
  `CameraTurnPed` / `CameraEaseDuration`, `Config.ClothingGroups`, `Config.EnablePedsInClothingShops`,
  `Config.Discord`, per-store `cost` / `blacklist` / `whitelist`.
- Discord bot token: only in `server.cfg` with `set illenium-appearance:discordToken "..."` (never `setr`, never in
  `shared/config.lua`).

## 4. Database

- Automatic at startup: missing tables are created from `sql/*.sql`, new columns are added and text outfit columns are
  migrated. The console reports any table or column it could not create.
- Optional: `sql/starter_outfits.sql` and `sql/player_worn_clothing.sql` are created automatically too; import them by
  hand if the database user lacks `CREATE` rights.
- ESX without `esx_skin`: import `sql/esx_users_skin.sql` (adds `users.skin`).
- qb-core / qb-clothing `player_outfits`: `qbcore.sql` and qb-clothing create a `player_outfits` table with a different
  schema. illenium-appearance reports it at startup and does not change it. Rename or drop it, then import
  `sql/player_outfits.sql`.
- Qbox character deletion: keep `{'playerskins', 'citizenid'}` and `{'player_outfits', 'citizenid'}` in
  `characterDataTables`; for share codes, add the foreign key shown in the README (Framework notes → Qbox).

## 5. Behaviour changes

### Purchases require a store

Purchases are refused (nothing charged) when the player is not at a `Config.Stores` store of that shop type. If other
resources open the shops at their own locations (housing wardrobes, job menus, scripted shops), set:

```lua
Config.PurchaseRequiresStore = false
```

Prices, including tattoos, are always computed on the server.

### Free saves keep only clothing

Outfit changes, `saveAppearance`, qb-clothing menus of other resources and `esx_skin:save` now store only components
(except head and hair) and props on top of the saved look. Model, face, hair, overlays and tattoos change only during
character creation, the ped menu (`/pedmenu`, `/skin` on ESX) within `Config.PedMenuEditWindow`, or a shop of that
type. There is no switch back to the 5.x behaviour (it let any client save any look). To let a resource save a full
look:

- Server side: call `exports["illenium-appearance"]:setPlayerAppearance(source, appearance)`.
- Or grant one full save: `exports["illenium-appearance"]:allowAppearanceEdit(source, seconds)`, then let the client
  save as before.
- `Config.OutfitsIncludeHairAndMakeup = true` lets outfits carry hair and makeup.

### esx_skin:save and hair

Resources that saved hair or face changes through `esx_skin:save` (e.g. `esx_barbershop`) are now limited to clothes.
Use illenium-appearance's barber shop, `allowAppearanceEdit` before the save, or the `SaveSkin` server export.

### chargeCustomer removed

`illenium-appearance:server:chargeCustomer` no longer exists; the server charges inside the validated purchase.
Resources that triggered it should open the shop through illenium-appearance (the charge follows the store and
`Config.PurchaseRequiresStore`). Resources that listened for charges should use the server local event
`illenium-appearance:server:shopPurchased` (`AddEventHandler`, see README → Shop purchase events).

## 6. Framework notes

- **Qbox:** native layer on `qbx_core` exports; `setr qbx:enablebridge false` works. Starting apartments open creation
  after the apartment is picked. Boss outfits use `isboss` and `qbx_management`.
- **qb-core 1.3:** jobs/gangs via `GetShared`. `qb-apartments` / `qb-houses` need `qb-clothing`: uncomment
  `provide "qb-clothing"` at the end of `fxmanifest.lua`. Apply the README's `qb-multicharacter` preview fix.
- **ESX 1.16:** `onDuty`, `job2`, boss = `boss` grade or the highest one. illenium-appearance replaces `esx_skin` and
  `skinchanger` (stop them); uncomment `provides { "esx_skin", "skinchanger" }` for resources that depend on them.
  `esx_inventory` supports the outfit bag only (no item metadata: no packed outfits, no clothing items).
- **ox_core:** prices are charged in the ox_inventory `money` item; groups of type `job` / `gang`; `/bossmanagedoutfits`.
- Force a framework with `setr illenium:framework qbx|qb|esx|ox` if detection picks the wrong one.

## 7. Inventory items (only when enabled)

- `Config.ClothingItems`: define `illenium_clothing` (not `clothing`; ox_inventory handles that name itself) and import
  or auto-create `player_worn_clothing`. ox_inventory needs `consume = 0`; qb/qs/codem/core need `unique = true`.
- `Config.OutfitBag`: define `outfit_bag` and optionally `packed_outfit`.
- Item definitions for each inventory are in the README (Outfit bag, Clothing items).

## 8. UI variants

`default` is used unless you choose another: `Config.UI = "chase"` or, taking priority, `setr illenium-appearance:ui
murderface` in `server.cfg`. Unknown names fall back to `default`. Custom UIs go in `web/dist/<name>/` and must follow
the NUI contract in illenium-appearance-source (`docs/nui-contract.md`); 5.x custom builds of `web/dist` are not
compatible with the loader.

## 9. For script authors

- Removed: `illenium-appearance:server:chargeCustomer`.
- Saves from clients are validated (section 5); use the server exports `setPlayerAppearance`, `setRequiredAppearance`
  (uniforms, prison clothes) and `allowAppearanceEdit` instead of client-side saves for full looks.
- New: client events `customizationStarted`, `customizationEnded`, `appearanceApplied`, `shopPurchased`; client exports
  `isPlayerCustomizing`, `getPedTattoos`, `getGroupOutfits`, `openGroupOutfits`; server exports `getPlayerAppearance`,
  `getRequiredAppearance`; server local event `shopPurchased`. See README → Integration API.
- `startPlayerCustomization` does not open while a required appearance is set (unless `enableExit = false`).
