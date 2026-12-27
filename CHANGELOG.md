# Changelog

All notable changes to illenium-appearance are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Changed

- Menus, dialogs, notices, key hints and the progress bar are drawn by the resource's own page, in the look of the
  fitting room, instead of ox_lib. `Config.Interface` gives each kind back to ox_lib (`"ox_lib"`).
- With illenium-framework the stores and rooms use the E prompts of `illenium-interact`.
- On that page the outfit menus are grouped: pick an outfit (player, work or managed), then what to do with it. In a store
  and in `/pedmenu`, "Outfits" opens the fitting room when `Config.OutfitsInEditor` is on.
- The clothing store, barber, tattoo parlour, surgeon, wardrobe and character creator are one fitting room: the body on
  the left with what is worn and what each change costs, the character free in the middle, the choice on the right. With
  pictures a wall of them, without a tape measure of numbers under the character; with clothing items the wardrobe hangs
  your own clothes. `Config.Thumbnails.enabled` and `Config.ClothingItems.enabled` work in any combination (README "The
  fitting room"). The bag and the separate section tabs are gone.
- Keys: Q / E change the body part, W / S the camera view (was 1-4: digits now type a piece number), Space wears or
  applies, Enter pays or saves at once. Only character creation still asks before saving; leaving asks when something
  changed.
- With `Config.OutfitsInEditor` outfit rooms and clothing rooms open in the fitting room instead of a menu: outfits on the
  character and on figures beside it, uniforms by grade with the ones above yours named but locked.
- The editor turns the character towards the room when it opens at a wardrobe or a wall, and figures stand only where there
  is room for them.
- No clothing images ship with the resource: `thumbnails/**/*` left `files`, so players no longer download the captured
  set (over 100 MB) on join. `thumbnails/` stays the capture studio's server-side folder. Images reach players from a
  media host (`Config.Thumbnails.publish`) or the new opt-in `illenium-appearance-thumbnails` resource, written by
  `appearancethumbs companion` in the server console (then `refresh` and `ensure` it); the default `url` template points
  there. Images of your own in `thumbnails/` must move to that resource (README "Clothing thumbnails"). A `cfx-nui` template on a resource that is not started shows numbers instead of broken images. Item
  `metadata.imageurl` uses `nui://illenium-appearance-thumbnails/...`.
- Store blips keep their name on servers that make many blips at once.
- Face features and parent mixes move in steps of 0.01 (were 0.1) and are read back to two decimals.
- Captured thumbnails show garments alone: the capture studio uses a stand-in without a body and difference matting
  (one baseline frame per slot, then one frame per piece), centred on a fixed canvas per slot. Hair and barber overlays
  are captured on the head for barber and creator grids. The manifest is version 2: run `/appearancethumbs all` again.
  See [docs/capture-studio.md](docs/capture-studio.md).

### Added

- Staff mode in the clothing stores (`Config.StaffMode`, key K, ace `command.appearancestaff`): choose piece by piece, or
  for everything shown, what this store sells, and set the arms of a top on your own character. Key C gives a piece
  its own name, price and colour (for the colour filter, also without pictures) and keeps it for some jobs and gangs, in every store. Under Outfits staff put the look they wear on
  sale: players try it on and pay for the pieces they do not own. Works with pictures and with numbers, with
  and without clothing items. Saved at once for every player in `data/stock.json`, `data/pieces.json`,
  `data/storeoutfits.json` and `data/autoarms.json`; the server refuses to sell what a store does not have.
- `scale` in the theme (`shared/theme.lua`, 0.6-1.3, default 1): the size of the whole menu. On a server with
  illenium-framework the menu follows the server's and the player's interface size, also while it is open.
- Convar `illenium-appearance:outfitsInEditor` (`setr`, `true`): turns `Config.OutfitsInEditor` on from server.cfg.
- `Config.OutfitFigures`: how many figures show the neighbouring outfits, or none.
- `Config.EditorController`: the whole menu with a controller.
- The page says beforehand when the picked account cannot pay the total, and shows the condition of owned pieces.
- Colour dots and a colour filter for pictures. New captures measure the colours; for images you already have run
  `appearancethumbs colours` in the server console (then `appearancethumbs companion` when you use the companion resource).
- Client export `claimStoreBlips()` and event `illenium-appearance:client:storeBlipsChanged`: a resource with a map of
  its own can draw the stores instead of the blips here.
- Server export `clothingItemsEnabled()`: whether clothing items are on, so inventories can show clothing slots.
- Numbers instead of pictures for clothing and hair: a tape measure to drag, step through or type a number for, with
  price, name, owned and favourite marks and the same filters. It is the default when the server has no images
  (thumbnails off); with images each player can switch and the choice is remembered.
- Game clothing names: base-game and DLC pieces show their shop name ("Black Smooth Fitted") on tiles, in numbers mode
  and in the selected piece, and the search finds them by name; add-on pieces keep their number. Names are read from the
  game's shop data per visible range and cached per model and slot (NUI API 2 `appearance_get_clothing_names`, feature
  `clothingNames`).
- Separate face and skin parents again (as in 6.x), with "Skin follows face" on by default so picking a face parent still
  picks its skin until the player chooses a skin of their own; the third parent has its own skin too.
- "No fade" at the barber: the fade list starts with it and removes the hair fade decoration.
- Eye colours 0-31 (Undead and Zombie were missing) as a named list.
- Head overlay 12 ("More body blemishes") in Skin and eyes, saved and validated with the others.
- Clothing items show their garment image in ox_inventory (`metadata.imageurl`, `Config.ClothingItems.itemImages`);
  pieces without an image keep the item's icon.
- `/appearancethumbs <slot scope> <male|female>` limits a slot scope to one gender.
- Captured thumbnails can be published to a media host (`Config.Thumbnails.publish`, mode `"http"`; presets for Darkroom
  and Fivemanage, or any multipart endpoint): the server uploads each image after capture (key in a server convar),
  records its URL in `data/thumbnails.json` and the menu, studio review and item images load it from there.
  `/appearancethumbs publish` and the studio's Results tab upload existing images; unchanged ones are skipped.
  Server convars (`illenium-appearance:thumbnailsPublish`, `…Preset`, `…Url`) override the config's mode, preset and url.
- Capture studio (`/appearancestudio`, staff): runs with progress, pause and stop through the thumbnails, arm fitting
  (tops without GTA's arms data, `data/autoarms.json`), glove table (`data/glovearms.json`) and layering
  (`data/layering.json`) steps, a review queue for unsure results and results per slot. The data files are merged over
  `Config.AutoArmsOverrides` / `Config.GloveArms`. See [docs/capture-studio.md](docs/capture-studio.md).
- Layering of tops and undershirts (`Config.Layering`): a closed top hides the undershirt (it stays worn and comes back
  when the top comes off), an open top shows it (or `defaultUndershirt`), clipping undershirts are swapped or refused.
  Exports `getLayering()` (client) and `getWornLayers(source)` (server) give paper dolls the worn and the shown
  undershirt.

### Fixed

- `/appearancethumbs` no longer kicks the admin with "latent event packet overflow": frames are posted over HTTP to the
  server (screenshot-basic upload, run token, plan and size checks) instead of latent net events, with at most
  `capture.uploadsInFlight` uploads at once, one retry and a clear stop on repeated failures. The server's HTTP port must
  be reachable from the admin's PC (or set `Config.Thumbnails.capture.uploadUrl`).
- Blacklists, whitelists and their job rules hold on the server for every purchase, free save and new character, not only for
  clothing items.
- Clothing items: swapping inventory slots while a purchase or an outfit item is handled no longer doubles pieces; a
  database error no longer keeps the money or the items.
- The editor closes on death, cuffs and logout, with the health of that moment. Tattoos paid in an unfinished visit are
  refunded on logout and on a resource stop.
- Captured garments show their front (the camera finds the chest from the skeleton); bags and parachutes stay seen from
  behind.
- Head and neck remnants above captured garments: the stand-in holds a frozen pose (`capture.pose`) without IK, idle or
  facial animations, baselines are taken again every `capture.rebaselineEvery` pieces, and the server cleans what the
  head and neck still leave above the neck line.
- Pieces that show nothing (bare torso, drawables that did not stream in) are shot once more after a longer wait and then
  recorded without an image (`x` in the manifest: `empty` or `not_loaded`) instead of a neck stub; the run ends with a
  list of them.
- Long garments are no longer cut off: a piece reaching the frame's border is shot again from farther away
  (`capture.reframe`) and keeps the slot's scale where it fits (`s` in the manifest otherwise); tops are framed for
  knee-length coats.
- Captures of hats, glasses, ears and masks no longer carry the face under or around them (eyes, nose, brim shadows):
  each is shot once more with another skin and eye colour and what changes is cut (`capture.skinKey`); masks no
  longer have holes where their colour matched the face. Re-run those
  slots (`/appearancethumbs prop:0`, `prop:1`, `prop:2`, `component:1`).
- Captures: no floating eyes beside head pieces, tiny pieces (badges, pins) enlarged (`matte.minExtent`), no image for
  the "nothing worn" drawable 0 of masks, bags, chains, armour and decals, decals left out of broad scopes
  (`capture.skip`).
- A capture run never hangs (`capture.pieceTimeout`: a frame not answered in time fails and the run moves on) and never
  moves the staff member's character: a crash mid-run no longer saves it at the studio spot in the sky; characters saved
  there by earlier versions are put back where they stood (or at `Config.Thumbnails.studio.safeSpawn`).
- The shared scripts load before the client and server scripts (fxmanifest order).

## [7.0.0-beta.1]

Pre-release of the rewrite: the new core and the new Illume UI (one UI replacing the variants). Read
[MIGRATION.md](MIGRATION.md) "Upgrading to the rewrite core". Designs
and APIs: [docs/core-api.md](docs/core-api.md), [docs/nui-api.md](docs/nui-api.md).

### Added

- Clothing thumbnails captured in game with `/appearancethumbs` (needs screenshot-basic): every drawable and texture of
  both freemode peds, add-on packs included, same framing per slot, transparent PNGs and a manifest in the resource
  (`Config.Thumbnails.source = "capture"`, `Config.Thumbnails.capture`).
- Per-piece clothing prices: item rules, per-store `prices`, runtime overrides (`setClothingPrice` / `getClothingPrice`
  server exports); optional without clothing items (`Config.ClothingPrices.perPiece`).
- Shop payment accounts (`Config.ShopPayment`: cash and / or bank; ox_core bank through the character's account) and a
  server-side cart quote (`quotePurchase`) that prices a look exactly like the purchase.
- Issued work outfits (`Config.IssuedOutfits`): job / gang outfits handed out as items only their holder can wear while
  in the group at an allowed grade, locked in ox_inventory, taken back on leaving the group.
- Clothing items: condition (wear and tear, `repairClothing`), outfit items (pack worn pieces into one item), stealing
  from helpless players, put-on / take-off animations, inventory exports `getWornClothing` / `wearClothingItem` /
  `takeOffClothing` and the local event `illenium-appearance:clothingChanged`.
- Gloves keep their style when a top changes the arms (`Config.GloveArms`, with `Config.AutoArms`).
- Crash-safe editors: character creation (and optionally the shops) keeps the look being made and puts it back after a
  crash or disconnect (`Config.CreatorDrafts`).
- NUI API 2 for the coming UI: cart, payment, thumbnails with lazy loading and preload, drafts, outfit codes, rename,
  delete, hand-off to nearby players, issued outfits; `appearance_display` carries `api`, `menu` and `draft`.
- Client export `getTriedOnClothing`, `openStealClothingMenu`.
- A new UI on Illume, the illenium design kit: creator, clothing stores with an image grid and a server-priced bag,
  barber, surgeon, tattoo parlour, wardrobe and outfit management, keyboard-first, with the ped kept in view. Themed from
  the `illume` table in `shared/theme.lua`; UI strings in each locale's `UI.ui` table (English where not translated yet).
- NUI API 2: `appearance_display.light` (day / night by the game clock) and per-piece prices in
  `appearance_get_thumbnails` (`prices`, clothing stores priced per piece; server callback `pricePieces`).
- `/migrateskins <source> [apply]`: qb-clothing, fivem-appearance and skinchanger skins converted on the server with a
  preview first.
- ox_core: boss-managed outfits in the boss menu of `Config.OxManagementResource` (default `illenium-jobs`, any
  resource with qbx_management's menu item exports), with a back button to that menu.

### Removed

- The `chase` and `murderface` UI variants (`Config.UI` falls back to `default`). The UI of 6.x stays as
  `Config.UI = "classic"`.

### Changed

- `Config.ClothingItems.prices` moved to `Config.ClothingPrices.slots` (old configs are carried over).
- `Config.Theme.currentTheme` is `"illume"` (the new UI's theme); `appearance_exit` from a UI without an open editor
  only releases NUI focus.
- Editors end with an outcome: the `startPlayerCustomization` callback gets `(appearance, outcome)` and
  `customizationEnded` fires `(saved, outcome)`; `"cancelled"` when the player left (in character creation: the load
  failure state's Leave cancels the creation), `"closed"` when a script closed it, `"stopped"` on a resource stop.
- `/migrateskins` previews unless `apply` is given; the qb-clothing migration no longer loads every skin on the admin's
  ped.
- Opening a shop checks every account of `Config.ShopPayment` instead of cash only.

### Fixed

- ox_core: a character loaded without a saved appearance (its creation was left before the editor saved) now gets the
  creation editor instead of the default ped.

### Needs an in-game check

- Capture studio: camera presets per slot, backdrop keying, throughput; put-on / take-off animation dictionaries;
  stealing target option; ox_core bank payments; draft restore in character creation; glove tables for your build.

## [6.0.1] - 2026-12-19

### Fixed

- Hair fades matched to the game's own barber data: male Short Brushed, Spikey, Caesar and Chopped (base and
  re-released versions), female Top Knot and Wavy Bob (used male fades), Big Bangs, Bandana and Braid, Layered Mod,
  Skinbyrd, and the re-released female Messy Bun, Pin Up Girl, Tight Bun, Twisted Bob and Flapper Bob.

## [6.0.0] - 2026-12-18

6.0.0 is a major release: saves are now validated on the server, shop purchases require a store by default, a server
event was removed and new tables and columns are added. Read [MIGRATION.md](MIGRATION.md) before upgrading from 5.x.

### Added

- Native Qbox layer on `qbx_core` exports (works with `setr qbx:enablebridge false`), current qb-core (1.3), ESX Legacy
  1.16 and ox_core support; the framework is resolved once at startup, `setr illenium:framework` overrides it.
- ESX: `esx_skin` / `skinchanger` replacement events and exports (`GetSkin`, `SaveSkin`, `ValidateSkin`, `SaveOutfit`,
  `BeginSkinEdit`, skinchanger `GetSkin`/`LoadSkin`/`LoadClothes`), skinchanger flat fields in skins, `job2` for job
  lists, `/skin` alias of `/pedmenu` without esx_skin, opt-in `provides`, `sql/esx_users_skin.sql`.
- ox_core: prices in the ox_inventory `money` item, job/gang groups and ranks, `/bossmanagedoutfits`.
- Integration API: client events `customizationStarted`, `customizationEnded`, `appearanceApplied`, `shopPurchased`;
  client exports `isPlayerCustomizing`, `getPedTattoos`, `getGroupOutfits`, `openGroupOutfits`; server exports
  `getPlayerAppearance`, `setPlayerAppearance`, `setRequiredAppearance`, `getRequiredAppearance`,
  `allowAppearanceEdit`; server local event `shopPurchased`.
- Switchable UI variants: `web/dist/index.html` loader, `Config.UI` / `setr illenium-appearance:ui`; ships `default`,
  `chase` (port of chase5m/illenium-appearance, MIT) and `murderface` (port of fruitmob/murderface-appearance, MIT).
- Clothing as inventory items (`Config.ClothingItems`, off by default; item `illenium_clothing`) with adapters for
  ox_inventory, qb-inventory, qs-inventory, core_inventory, codem-inventory and esx_inventory (outfit bag only);
  `/clothing` menu and wardrobe.
- Outfit bag and packed outfit items (`Config.OutfitBag`).
- Outfits: rename, delete confirmation, share with a nearby player (`Config.OutfitSharing`), hair and makeup in outfits
  (`Config.OutfitsIncludeHairAndMakeup`), outfits inside the editor (`Config.OutfitsInEditor`), starter outfits
  (`Config.StarterOutfits`), outfit cap (`Config.MaxOutfits`), menu icons (`Config.OutfitMenuIconColors`).
- Shops: per-store `cost`, per-store and global clothing blacklist/whitelist (`shared/whitelist.lua`), peds in clothing
  shops (`Config.EnablePedsInClothingShops`), tattoo refunds with `Config.ChargePerTattoo` (#333, #411, #450).
- Permission gates: Discord roles (Badger_Discord_API, zdiscord or the Discord API; `Config.Discord`) and minimum grades
  for jobs/gangs; max rank for boss-managed outfits.
- Editor: random outfit (`Config.RandomOutfit`, port of Heritage-RP 621be2f), face code import/export
  (`Config.FaceImportExport`), automatic arms (`Config.AutoArms`), clothing groups (`Config.ClothingGroups`), clothing
  thumbnails (`Config.Thumbnails`, local files or uz_AutoShot), camera key light, poses, ped turn, orbit tilt and eased
  open/close (`Config.CameraLight`, `CameraPoses`, `CameraTurnPed`, `CameraEaseDuration`).
- Clothing collection natives keep saved looks stable when addon packs change.
- Game data up to build 3889: +32 Chop Shop tattoos, +14 hair fades, +64 peds (Bottom Dollar Bounties, Agents of
  Sabotage, Money Fronts, A Safehouse in the Hills, The Kortz Center Heist).
- Locales: Hebrew (#453, TickerDev), Turkish (#474, IRedScarface), Portuguese (#415, cosminwindox), Polish (#416,
  userMacieG), Japanese (#519, Acc-Off); missing locales loaded in fxmanifest (#465, solareon).
- Every string translated in all 19 locales (machine-assisted; native-speaker corrections welcome); a key parity check
  runs in CI.
- `shared/defaults.lua` fills settings missing from older `shared/config.lua` files.
- Missing tables are created and new columns migrated at startup from `sql/`; startup check for missing tables/columns.
- Lua spec suite (`tests/`, busted on Lua 5.4 in CI, or fengari via Bun).

### Changed

- **Breaking:** free saves (outfit changes, `saveAppearance`, `esx_skin:save`, qb-clothing menus) keep only clothing
  unless the server granted an edit window (character creation or `/pedmenu`, `Config.PedMenuEditWindow`); shops merge
  only the sections they sell.
- **Breaking:** `Config.PurchaseRequiresStore` defaults to `true`: purchases must happen at a `Config.Stores` store of
  that type.
- **Breaking:** prices (including tattoos) are computed and charged on the server before saving.
- Skin saves run in one transaction, per character in order; reads use the newest active row (qb, qbx, ox).
- The player model is swapped only when it changes (keeps weapons, armor, ESX revive state).
- Private routing bucket only for characters without a saved appearance.
- Permissions are fetched once per menu open.
- UI rebuilt on React 19 / Vite 8 (illenium-appearance-source 7140b1c..03619ab).
- `oxmysql` and `ox_lib` declared as dependencies (#451, azery12356).
- Locale updates: Czech (#505, zdenda142).
- CI runs on GitHub Actions (lint, Lua tests, releases); Tekton removed.

### Fixed

- Stale tattoo list reverting tattoos after hair changes or saves (#520).
- Camera height flip, camera leaks when closing mid transition or stopping the resource, menu waiting forever on a
  faded-out screen.
- Partial face data no longer aborts applying an appearance; model loads time out after 10 s.
- Female "take off head" removes hats; job outfits apply watches and bracelets; qb grade picker sorted numerically.
- Blacklisted textures no longer applied after a drawable change; locales retried with an English fallback so the menu
  does not open blank (#164, #508, #342, #463, #482, #491, #518).
- Hebrew locale nesting; NUI locale callback error (#514, CoreForge0); zones without `points` (#473, itsfaizy);
  `onSubmit` passed to `CreateFirstCharacter` (#486, BackSH00TER); misspelled `outfitsCommand` event.
- qb/qbx string genders, invalid component/prop ids, empty outfit menus, Qbox starting-apartment race, qb-prison skin
  reload.
- Hair fade sides naming a missing overlay are hidden; Brotherhood female fade hash.
- Many issues fixed in 538452b and b4fef85: #148, #66, #489, #425, #517, #487, #495, #459, #419, #461, #336, #373,
  #364, #334, #74, #308, #512, #355, #23, #470, #464, #406, #456, #460, #488, #493, #504, #483, #484, #507, #502, #468,
  #436, #449, #427, #393, #446, #492, #480, #485, #457.

### Security

- Server authorization hardening (#524): outfit update/delete/share codes filtered by owner in SQL; management outfits
  require `Config.BossManagedOutfits` and a server-side boss check; qb skin migration answers only from the requesting
  admin; routing bucket reset only back to the original bucket.
- Appearance saves validated and size capped on the server (models, tattoos, every section); gated peds checked with
  the menu rules.
- Outfit and sender names stripped of markdown/control characters; share cooldown; outfit pack rate limit; Discord
  lookups cannot stall.

### Removed

- **Breaking:** server event `illenium-appearance:server:chargeCustomer`. Shops charge through the validated purchase;
  use the `illenium-appearance:server:shopPurchased` local event to react to purchases.

### Credits

Translations and fixes by IRedScarface, TickerDev, cosminwindox, userMacieG, Acc-Off, zdenda142, itsfaizy,
BackSH00TER, azery12356, CoreForge0 and solareon. Ideas and ports from Heritage-RP/hrp-illenium-appearance (DrHurel),
ma3iich/pure_appearance, chase5m, fruitmob, B0STRA, WolfForce-azo, nexdonk, MasiahTech, sylvair, uz-scripts,
mri-Qbox-Brasil, lKrypton, Pehesara, Bluecoastroleplay, dexter9006, Fox-lua, Project-Cobalt-FiveM, ktox-dev, s4t4n667,
xxcodplayer3xx-hue and Epixx1337/qbx_appearance. Game data from DurtyFree/gta-v-data-dumps.

## [5.7.0]

See the [v5.7.0 release](https://github.com/iLLeniumStudios/illenium-appearance/releases/tag/v5.7.0).

[Unreleased]: https://github.com/iLLeniumStudios/illenium-appearance/compare/v6.0.1...HEAD
[6.0.1]: https://github.com/iLLeniumStudios/illenium-appearance/compare/v6.0.0...v6.0.1
[6.0.0]: https://github.com/iLLeniumStudios/illenium-appearance/compare/v5.7.0...v6.0.0
[5.7.0]: https://github.com/iLLeniumStudios/illenium-appearance/releases/tag/v5.7.0
