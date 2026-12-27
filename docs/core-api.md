# Core rewrite: design and APIs

The non-visual core of the illenium-appearance rewrite: thumbnails, clothing as items, shops, outfits, crash-safe
editors, migrations and the NUI API the new UI plugs into. Everything here works with the current UI variants; the new
UI only adds the views (see [nui-api.md](nui-api.md) "What the UI pass needs to build").

Principles kept from 6.x: the server decides (prices, ownership, permissions, distances), clients send intents, every
feature is a `Config` switch that is off or harmless by default, frameworks stay behind `Framework.*` and inventories
behind `Inventory.*` adapters.

## Modules

| File | Side | What |
| --- | --- | --- |
| `shared/pricing.lua` | shared, pure | `Pricing.GetPiecePrice(piece, store, overrides)`, `Pricing.Matches(rule, piece)`, `Pricing.Key(piece, texture)` |
| `shared/glovearms.lua` | shared, pure | `GloveArms.Fit(styles, currentArms, bareArms)`, `GloveArms.FindStyle` |
| `shared/drafts.lua` | shared, pure | `Drafts.Encode / Decode / Key / IsEnabledFor` |
| `shared/thumbnails.lua` | shared, pure | manifest `Decode / Index / Find / Texture / Path / CompanionPath` |
| `server/prices.lua` | server | runtime price overrides (resource KVP), exports `setClothingPrice`, `getClothingPrice` |
| `server/clothingitems.lua` | server | 6.x clothing items plus condition, outfit items, stealing, inventory exports, `Lines` (cart) |
| `server/issuedoutfits.lua` | server | issued work outfits: issue, wear, revoke, ox_inventory lock |
| `server/server.lua` | server | per-piece charges, payment accounts, `quotePurchase` |
| `server/migrate.lua` | server | `Importers.*` converters and `/migrateskins <source> [apply]` |
| `server/thumbnails.lua` | server | `/appearancethumbs` command, session token, routing bucket |
| `server/thumbnails/image.js`, `capture.js` | server (JS) | PNG decode / encode (Node zlib), chroma key, trim, resample; writes files and the manifest |
| `server/thumbnails/companion.js` | server (JS) | writes the opt-in `illenium-appearance-thumbnails` resource |
| `client/thumbstudio.lua` | client | capture studio (stand-in ped, per-slot camera, backdrop, screenshot-basic) |
| `client/nuiapi.lua` | client | NUI API 2 callbacks, `getTriedOnClothing` export |
| `client/drafts.lua` | client | autosave / restore of editor drafts (resource KVP) |
| `client/stealing.lua` | client | "take clothing" target option and menu |
| `client/issuedoutfits.lua` | client | revoke check on load |

## 1. Thumbnails

**Goal:** one command photographs every drawable and texture the game streams (base game, DLC and add-on packs) with
the same framing per slot and a transparent background, stored in the resource. No paid host, no external tool.

**Flow:** `/appearancethumbs [missing|all|male|female|component:<id>|prop:<id>|overlay:<id>]` (ace `command.appearancethumbs`,
needs `screenshot-basic`) → the server moves the admin to a private routing bucket, creates a session token and tells
`capture.js` → the client hides the player, spawns a local freemode stand-in in the sky with nothing worn and bald hair,
fixes time and weather, and for every drawable (and texture with `capture.perTexture`):

1. garments (clothing, props): the stand-in has no body meshes (components at `-1`); per slot and arms combination one
   baseline frame without the piece, then the piece is preloaded and put on; the camera of a slot is computed once
   (`CAMERAS`: bone, height, distance, FOV, angle, canvas) so all frames of the slot line up; a backdrop (`DrawPoly`)
   and a fill light are drawn, the clock is nearly stopped;
2. screenshot-basic's `requestScreenshotUpload` grabs the screen (PNG) and posts it over HTTP to the server's upload route
   (`/illenium-appearance/thumbs/upload`, run token in the query; never over the game connection); at most
   `capture.uploadsInFlight` uploads at once, a failed upload is retried once, repeated failures stop the run;
3. `capture.js` checks the session token; baselines are cached; a garment frame is difference-matted against its
   baseline (threshold, opening, feather), centred on the slot's canvas and resampled to `capture.size`²; hair and
   barber overlays are photographed on the head and keyed on the backdrop colour; images go to
   `thumbnails/<gender>/<kind>/<id>/<drawable>_<texture>.png`; `thumbnails/manifest.json` (version 2) records each image
   with `k = "garment" | "ped"` and its collection (written every 25 images and at the end).

Design, the study of fivem-greenscreener, the optional empty-head asset and the in-game comparison: see
[capture-studio.md](capture-studio.md). Clothing items carry their garment image (`metadata.imageurl`, nui:// URL).

X stops a session; `missing` (the default) skips images the manifest already lists, so a stopped run continues.
New files are served after `restart illenium-appearance` (FiveM serves files that existed at start).

**Use:** `Config.Thumbnails = { enabled = true, source = "capture" }`. 6.x UIs get URL templates (right while no add-on
pack shifted drawables); the new UI uses `client.getThumbnailUrl` through `appearance_get_thumbnails` (lazy ranges),
`appearance_get_thumbnail` and `appearance_get_thumbnail_preload`, which resolve add-on pieces by collection.

## 2. Clothing as items

6.x model (unchanged): a piece = model + component/prop + drawable + texture (+ collection); one item
`illenium_clothing` with server-written metadata; worn pieces live on the ped and in `player_worn_clothing`; a piece is
worn or in the inventory, never both; shops sell, wardrobes and outfits take from the inventory, creation and the ped
menu are free.

States the rewrite names:

| State | Where | API |
| --- | --- | --- |
| tried on | changed in an open editor, not saved | client export `getTriedOnClothing()`; NUI cart lines |
| owned | worn (`player_worn_clothing`) or in the inventory | server export `getWornClothing(source)`; `getClothingItems` callback |
| issued | a work outfit item, worn as a uniform (never stored over the look) | `Config.IssuedOutfits`, `illenium_uniform` item |
| free | `Config.ClothingItems.freePieces` | cart status `free` |

New:

- **Condition** (`Config.ClothingItems.wear`): owned worn pieces of the active look lose `perHour` points (of 100) per
  hour played, ticking every `interval` minutes on the server. Stored as `durability` (ox_inventory shows it as a bar),
  labelled "Worn out" at 0; `destroyWornOut` throws them away when they come off. Export
  `repairClothing(source, kind, id, amount?)`.
- **Outfit items** (`Config.ClothingItems.outfitItem`, e.g. `illenium_outfit`): "pack worn clothes" puts every owned
  worn piece into one item (metadata lists the pieces) and dresses the take-off pieces; using it gives the pieces back
  as items and wears them through the wardrobe rules (pieces that no longer fit the inventory wait as pending returns).
- **Stealing** (`Config.ClothingItems.stealing`): ox_target / qb-target option on players. The victim must have a truthy
  state bag from `victimStates` (dead, cuffed, hands up) or pass `canSteal(thief, victim)`, be within `distance` in the
  same bucket, and wear an owned piece of a listed slot. `getStealableClothing` opens a session; each piece needs
  `duration` ms of it (progress bar on the client, enforced on the server). The piece moves to the thief's inventory,
  the victim gets the take-off piece.
- **Put-on / take-off animations** (`Config.ClothingItems.animations`) when items change a slot.
- **Gloves follow the arms** (`Config.GloveArms`): GTA has one arms drawable per glove style and arm shape. With
  `Config.AutoArms`, a new top keeps the worn glove style in the top's arm shape (`GloveArms.Fit`), in every place auto
  arms runs (editor, items, random outfit). The style tables are content (they depend on the game build and add-on
  packs) and ship empty.
- **Inventory exports** for the ox_inventory fork's paper doll (server):
  `getWornClothing(source)` → `{ { kind, id, label, metadata, state = "owned", condition } }`,
  `wearClothingItem(source, inventorySlot)` → boolean, `takeOffClothing(source, kind, id)` → boolean,
  `getWornLayers(source)` → `{ top, worn, visual, hidden, swapped, refused }` (worn vs shown undershirt),
  local event `illenium-appearance:clothingChanged` (source) after every change. Client: `getLayering()` →
  `{ worn, visual, hidden, refused }` for the live ped.
- **Layering** (`Config.Layering`, `shared/layering.lua`): top (11) and undershirt (8) are separate items, arms (3) are
  derived, armour (9) is an item, decals (10) come from jobs. Per top (`data/layering.json`, written by the capture
  studio's layering step): `closed` (the undershirt is rendered as the `none` drawable but stays worn), `open` (the worn
  undershirt shows, else `defaultUndershirt`), `forcedUndershirt` (GTA's shop data), `clipsWith` (undershirts that
  show through the fabric: swapped for the nearest non-clipping one of their family or refused, `onClip`). Unknown tops
  behave as open. `Layering.Step(state, current, rule, options)` keeps the worn undershirt across hide / show:
  while the ped renders the replacement, the worn one is the remembered one; the client reports it from
  `getPedComponents`, so saves, outfits and items keep it. Applied after every appearance apply, top or undershirt
  change in the editor and random outfits; the arms are picked again after the top changes.
- **Arms and gloves data** (`shared/armsdata.lua`): `data/autoarms.json` (fits of tops without GTA's forced arms, by
  collection for addon tops) is merged over `Config.AutoArmsOverrides`, `data/glovearms.json` (glove styles) over
  `Config.GloveArms` (a style of the same name is replaced). Clients get the data from the server at start and on every
  change (`illenium-appearance:client:armsData`).

## 3. Shops

- **Per-piece prices** (`Config.ClothingPrices`): slot prices, item rules (`component` / `prop`, `model` or `gender`,
  `drawables` and `textures` as ids or ranges, `collection` with indices inside it; first match wins), per store
  `prices = { items, slots, multiplier }` (store items / slots absolute, the multiplier scales the global ones), runtime
  overrides through `exports.setClothingPrice(piece, price)` (resource KVP; exact texture, then any texture). With
  clothing items pieces are always priced; without, when `perPiece = true`.
- **Cart:** `quotePurchase(appearance, shopType, storeIndex)` (server callback) runs the purchase resolution without
  charging or storing and returns `{ base, total, account, accounts, lines }`; the purchase charges exactly that.
- **Payment through the framework bridge:** `Config.ShopPayment.accounts` (default `{ "cash" }`); the purchase takes an
  account from that list (`Framework.RemoveMoney` / refunds with `AddMoney`). ox_core `bank` uses the character's
  ox_core account (`removeBalance` / `addBalance`), `cash` the ox_inventory `money` item. Opening a shop checks every
  offered account.
- `shopPurchased` (server) also carries `account` and `pieces` (the cart lines).

## 4. Outfits

- Share codes and nearby hand-off (6.x server logic) are now reachable from the UI (`appearance_outfit_code`,
  `appearance_import_outfit_code`, `appearance_get_nearby_players`, `appearance_share_outfit`), plus rename and delete.
- **Issued work outfits** (`Config.IssuedOutfits`): clothing rooms and the editor's work outfits offer "take as item".
  The item (`illenium_uniform`) names the outfit (boss-managed id or `Config.Outfits` name) and the character it was
  issued to, never the clothes: using it looks the outfit up again (boss edits apply, forged items carry nothing),
  checks membership and grade, and puts it on as a uniform. `locked`: an ox_inventory `swapItems` hook keeps it in its
  holder's inventory. `removeOnLeave`: taken back on login, framework group changes (`QBCore:Server:OnJobUpdate` /
  `OnGangUpdate`, `esx:setJob`, `ox:setGroup`) and use. `max` per character.
- **Outfit and locker rooms** (`client/outfitroom.lua`, `Config.OutfitsInEditor`): `OpenMenu` opens `"outfit"` and
  `"job-outfit"` in the editor (menus `outfits`, `locker`) when the UI supports it, else the ox_lib menu. Wearing closes the
  editor and triggers the menu's own events. `game/figures.lua` puts the neighbours of the chosen outfit on local clones of
  the ped; `game/controller.lua` sends controller buttons to the page as keys.

## 5. Crash-safe editors and migrations

- **Drafts** (`Config.CreatorDrafts`, creation on by default): the editor's look is written to the player's resource KVP
  every `interval` seconds when it changed, keyed by character and editor; saving or closing deletes it, a crash or
  disconnect keeps it (a resource restart too). The next visit puts it on the ped before the UI reads the appearance and
  sends `appearance_display.draft`; `appearance_discard_draft` reverts. Drafts are client-side by design: the server
  validates whatever is finally saved, so a draft cannot bypass anything.
- **Migrations** (`/migrateskins <source> [apply]`, server console or `group.admin`): converters run on the server from
  the documented database formats, so no game client is needed (the 6.x qb-clothing migration loaded every skin on the
  admin's ped). Without `apply` it only reports convertible / failed / unchanged counts; failures are printed.
  - `qb-clothing`: `playerskins` rows with a hashed model (qb-clothing's `{ item, texture }` skin); a character is
    converted whole or not at all; models resolve through the freemode peds and `shared/peds.lua`.
  - `fivem-appearance`: qb-core / Qbox `players.skin` → `playerskins` for characters without one. ESX reads
    fivem-appearance's `users.skin` as it is.
  - `skinchanger`: ESX `users.skin` in skinchanger / esx_skin format.
  - Not covered: rcore_clothing, bl_appearance, Quasar and other paid formats (no public, documented schema; see the
    report for the owner).

## 6. NUI API 2

Editors end with an outcome (`client.EditorOutcome`): `"saved"`, `"cancelled"` (the player left: `appearance_exit`),
`"closed"` (a script closed it) or `"stopped"` (resource stop). The editor's callback gets `(appearance, outcome)` and
`customizationEnded` fires `(saved, outcome)`, so a character selection can tell a cancelled creation from a save.

See [nui-api.md](nui-api.md): versioned `appearance_display` (`api`, `menu`, `draft`, `light`), feature-gated callbacks for the
cart, payment, thumbnails, drafts and outfit management. The 6.x contract is unchanged, so the existing variants keep
working.

## Tests

`tests/spec/*_spec.lua` (busted or `cd tests && bun run test`): `shop_prices_spec` (pricing rules, overrides, quote,
accounts), `clothing_extras_spec` (inventory exports, outfit items, stealing, wear), `issued_outfits_spec`,
`migrate_spec`, `core_shared_spec` (gloves, drafts, thumbnail lookups). `tests/js` (`cd tests && bun test js`): the
image pipeline. In-game checks the specs cannot do are listed in the CHANGELOG entry.
