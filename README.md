# illenium-appearance

A replacement for clothing resources for various frameworks

<div align='center'><h1><a href='https://docs.illenium.dev/free-resources/illenium-appearance/installation/'>Documentation</a></h3></div>
<br>

<img src="docs/images/shop-classic-dark.webp" alt="illenium-appearance: the clothing store, with a price on every piece" />

Discord: https://discord.illenium.dev

**Note:** Do **NOT** use the `main` branch as it will most likely be broken for you. NO SUPPORT WILL BE PROVIDED IF YOU USE IT. Only use the [latest release](https://github.com/iLLeniumStudios/illenium-appearance/releases/latest)

## Screenshots

Clothing store with pictures and [clothing items](#clothing-items): the body on the left with what you wear and what each change costs, your character in the middle, the clothes on the right. Pieces you own carry a hanger.

<img src="docs/images/shop-items-bright.webp" alt="Clothing store with clothing items, by day" width="49%" /> <img src="docs/images/shop-items-dark.webp" alt="Clothing store with clothing items, at night" width="49%" />

The same store without pictures: your character is the preview, a tape measure runs through every number.

<img src="docs/images/shop-numbers-bright.webp" alt="Clothing store without pictures, by day" width="49%" /> <img src="docs/images/shop-numbers-dark.webp" alt="Clothing store without pictures, at night" width="49%" />

Wardrobe with owned clothes, barber, outfits on live figures and the locker room of a job:

<img src="docs/images/wardrobe-dark.webp" alt="Wardrobe" width="49%" /> <img src="docs/images/barber-bright.webp" alt="Barber" width="49%" />
<img src="docs/images/outfits-dark.webp" alt="Outfits on live figures" width="49%" /> <img src="docs/images/locker-dark.webp" alt="Locker room" width="49%" />

Menus and dialogs ([or ox_lib's](#menus-dialogs-and-notices)):

<img src="docs/images/menu-dark.webp" alt="Outfit menu" width="49%" /> <img src="docs/images/dialog-dark.webp" alt="Dialog" width="49%" />

Character creator and tattoo parlour:

<img src="docs/images/creator-bright.webp" alt="Character creator" width="49%" /> <img src="docs/images/tattoos-dark.webp" alt="Tattoo parlour" width="49%" />

[Staff mode](#staff-mode): what a store sells, the arms of a top, the name, price, colour and jobs of a piece, and outfits for sale:

<img src="docs/images/staff-dark.webp" alt="Staff mode with pictures" width="49%" /> <img src="docs/images/staff-numbers-dark.webp" alt="Staff mode with numbers" width="49%" />
<img src="docs/images/staff-piece-dark.webp" alt="Name, price, colour and jobs of a piece" width="49%" /> <img src="docs/images/store-outfits-dark.webp" alt="Outfits a store sells" width="49%" />

The screens come from the UI's mock (illenium-appearance-source); in game the panels sit over your character.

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

The ped models, tattoos and hair fades in `shared/peds.lua`, `shared/tattoos.lua` and `game/constants.lua` include DLC content up to game build 3889 (The Kortz Center Heist), checked against the game's own data on that build. Clients only have the content of the build the server enforces, so set `sv_enforceGameBuild` to at least the build that added an entry (e.g. 3095 for The Chop Shop tattoos, 3407 for Agents of Sabotage peds, 3889 for The Kortz Center Heist peds). On lower builds these entries still show in the menus, but picking such a ped keeps the current model and such tattoos and fades are not drawn.

## Updating

Upgrading from 5.x: follow [MIGRATION.md](MIGRATION.md). Changes per version: [CHANGELOG.md](CHANGELOG.md).

`shared/defaults.lua` gives every setting added to `shared/config.lua` since v5.7.0 its shipped value when your config file does not have it, so a `shared/config.lua` kept from an older version still starts and behaves like the defaults (for example `Config.PurchaseRequiresStore = true`). Values your config sets are never changed; for settings tables (`Config.ClothingItems`, `Config.Thumbnails`, ...) only missing keys are added. Compare your file with the new `shared/config.lua` to see and change the new settings.

## Framework notes

### Qbox

- Uses `qbx_core` exports directly; the qb bridge is not required.
- Boss-managed outfits use the `isboss` flag of the job / gang grade and integrate with `qbx_management`.
- Starting apartments (`qbx_properties` with `characters.startingApartment = true` in `qbx_core/config/client.lua`): character creation opens after the apartment is picked (`qbx_properties` triggers `qb-clothes:client:CreateFirstCharacter`). Without `qbx_spawn`, or with starting apartments off, `qbx_core` triggers the same event.
- Character deletion: `qbx_core` deletes the rows listed in `characterDataTables` (`qbx_core/config/server.lua`). Keep `{'playerskins', 'citizenid'}` and `{'player_outfits', 'citizenid'}` in that list (both are there by default). `player_outfit_codes` has no `citizenid` column, so it cannot be listed there. To remove a deleted character's share codes with its outfits, add a foreign key once:

  ```sql
  DELETE FROM player_outfit_codes WHERE outfitid NOT IN (SELECT id FROM player_outfits);
  ALTER TABLE player_outfit_codes ADD CONSTRAINT fk_player_outfit_codes_outfit
      FOREIGN KEY (outfitid) REFERENCES player_outfits (id) ON DELETE CASCADE;
  ```

### qb-core

- `qb-apartments` and `qb-houses` depend on `qb-clothing` and will not start without it. Uncomment `provide "qb-clothing"` at the end of `fxmanifest.lua`, or remove `'qb-clothing'` from their `fxmanifest.lua` dependencies (do not run a real `qb-clothing` alongside).
- `qb-multicharacter` previews: the stock resource spawns a random freemode model when the saved model is a name, so previews only get dressed when the model matches. To fix it, change `model = model ~= nil and tonumber(model) or false` in `qb-multicharacter/client.lua` (`cDataPed`) to `model = model ~= nil and (tonumber(model) or joaat(model)) or false`.
- `qbcore.sql` (and qb-clothing) create a `player_outfits` table with a different schema. Drop or rename it before importing `sql/player_outfits.sql`; illenium-appearance reports the outdated table at startup instead of changing it.
- qb-prison's release (`qb-clothes:loadPlayerSkin`) reloads the saved skin.

### ESX

- If you do not use `esx_skin`, import `sql/esx_users_skin.sql` to add the `users.skin` column (MariaDB).
- Job `onDuty` is respected for on-duty-only clothing rooms. Boss = grade named `boss`, or the highest grade of the job.
- `/skin` opens the ped menu (same as `/pedmenu`, same `Config.PedMenuGroup`) when `esx_skin` is not running.
- Second job (`job2` extensions, `esx:setJob2`): when the player has a `job2`, it counts as an extra job for `jobs` lists in `Config.Peds`, `Config.Blacklist`, `Config.Whitelist` and per-store lists. Job outfits and clothing rooms still use the main job only.

#### esx_skin / skinchanger

illenium-appearance replaces `esx_skin` and `skinchanger`: it handles their events and exports while `esx_skin` is not running, without any setting. Skins stay in illenium-appearance's format; the skins it hands out also carry skinchanger's flat fields (`sex`, `tshirt_1`, `helmet_1`, `hair_1`, ...), and skins in skinchanger's format are converted.

- Events: `esx_skin:openMenu`, `openRestrictedMenu`, `openSaveableMenu`, `openSaveableRestrictedMenu`, `getLastSkin`, `setLastSkin`, `playerRegistered`, `resetFirstSpawn`, `esx_skin:save`, `skinchanger:loadSkin`, `loadClothes`, `getSkin` (returns the current look), `loadDefaultModel`, and the `esx_skin:getPlayerSkin` server callback.
- `skinchanger` client exports: `GetSkin`, `LoadSkin`, `LoadClothes`.
- `esx_skin` server exports, with esx_skin's arguments and callbacks: `GetSkin`, `ValidateSkin`, `SaveSkin` (whole, or only the `clothes`, `outfit` or `barber` fields, saved like the `setPlayerAppearance` export), `SaveOutfit` (esx_property's wardrobe; an outfit change, so the free save rules below apply) and `BeginSkinEdit` (opens an edit window of `Config.PedMenuEditWindow` seconds). Saves are refused while a required appearance is set.
- Not provided: the `skinchanger` `GetData` / `GetMaxVals` / `Change` exports (esx_skin's own menu uses them) and esx_skin's backpack weight (`SetBackpackCapacity`).

The `esx_skin:save` event follows the free save rules below (clothes only outside character creation and the ped menu): any client can send it.

Resources that list `esx_skin` or `skinchanger` in their `dependencies` (`esx_barbershop`, `esx_clotheshop`, older `esx_multicharacter`) do not start without them. For those, uncomment this line at the end of `fxmanifest.lua`; it also makes `GetResourceState("esx_skin")` and `GetResourceState("skinchanger")` report illenium-appearance's state:

```lua
provides { "esx_skin", "skinchanger" }
```

### ox_core

- Group types `job` and `gang` map to jobs and gangs; "on duty" means the job is the player's active group.
- Boss = highest grade of the group, or any grade granted the `manageOutfits` group permission (`exports.ox_core:SetGroupPermission(group, grade, "manageOutfits", "allow")`; illenium-jobs grants it to the grades it marks as boss). Bosses manage job outfits with `/bossmanagedoutfits` (as on ESX).
- Boss menu: with `Config.BossManagedOutfits`, the job and gang outfit management items are added to the boss menu of `Config.OxManagementResource` (default `illenium-jobs`), and the outfit menu's back button returns to it. Any resource with qbx_management's client exports works: `AddBossMenuItem(item)` / `AddGangMenuItem(item)` (ox_lib context options; return an id), `RemoveBossMenuItem(id)` / `RemoveGangMenuItem(id)` and `OpenBossMenu("job" | "gang")`. The items are added again when that resource restarts.
- Shop prices are charged in the ox_inventory `money` item.
- Character IDs in allow-lists and blacklists (`citizenid` fields) are compared as strings.

## Features

- Everything from standalone fivem-appearance
- UI from OX Lib
- Player outfits, optionally saved with hair and makeup (`Config.OutfitsIncludeHairAndMakeup`; the overlays are listed in `Config.OutfitHeadOverlays`, share codes copy them, boss-managed outfits never change hair or makeup)
- Rename, delete (with confirmation) and share player outfits: share codes, or hand a copy to a player within 8 m who accepts it (`Config.OutfitSharing`)
- Optional outfit bag items (`Config.OutfitBag`, see [Outfit bag](#outfit-bag))
- Optional clothing as inventory items (`Config.ClothingItems`, see [Clothing items](#clothing-items)): shops sell each piece, items are worn by using them, outfits and wardrobes only use owned pieces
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
- Skin migration from qb-clothing, fivem-appearance and esx_skin / skinchanger, converted on the server with a preview first (see [Migrating skins](#migrating-skins))
- Player specific outfit locations (Restricted via CitizenID)
- Makeup Secondary Color
- Blacklist / Limit Components & Props to certain Jobs / Gangs (optionally from a minimum grade) / CitizenIDs / ACEs / Discord roles (Allows you to have VIP clothing on your Server)
- Blacklist / Limit Peds to certain Jobs / Gangs (optionally from a minimum grade) / CitizenIDs / ACEs / Discord roles
- Whitelist Components & Props globally (`shared/whitelist.lua`) or per store (`blacklist` / `whitelist` on `Config.Stores` entries)
- Persist Job / Gang Clothes on reconnects / logout
- Themes Support (Illume by default; set the accent, light, radius and more in `shared/theme.lua`)
- Disable Components / Props Entirely (Clothing as items support)
- Automatic arms for the picked jacket / top, preventing the "torso bug" (`Config.AutoArms`, addon tops via `Config.AutoArmsOverrides`)
- Clothing groups: extra menu sections that step only through configured drawables of a component / prop (`Config.ClothingGroups`)
- Saved appearances and outfits remember the clothing collection of each drawable (on FiveM clients with ped collection natives), so they stay correct when addon clothing packs are added or removed
- Editor camera extras (all opt-in): a soft key light on the ped (`Config.CameraLight`), poses (idle, arms out, hands up; `Config.CameraPoses`), right-drag to turn the ped (`Config.CameraTurnPed`) and an eased camera when the menu opens and closes (`Config.CameraEaseDuration`). Dragging tilts the orbit camera up and down; Shift + drag moves the view up and down
- Optional clothing thumbnails in the menu (`Config.Thumbnails`, see [Clothing thumbnails](#clothing-thumbnails)), captured in game for every drawable, add-on packs included, with one command
- Per-piece clothing prices with item rules, per-store prices and runtime overrides; the UI can show the cart and total before paying; cash or bank (`Config.ClothingPrices`, `Config.ShopPayment`, see [Clothing prices](#clothing-prices))
- Work outfits handed out as locked items (`Config.IssuedOutfits`, see [Issued outfits](#issued-outfits))
- Crash-safe character creation: the look being made is kept and put back after a crash or disconnect (`Config.CreatorDrafts`)
- Gloves stay on when a top changes the arms (`Config.GloveArms`)
- Editor extras (all opt-in, when the UI variant supports them):
  - Outfits inside the clothing editor (`Config.OutfitsInEditor`): wear a saved or job / gang outfit, save the current look as a new outfit or overwrite one (same checks and `Config.MaxOutfits` as the outfit menu). Outfit rooms and clothing rooms then open in the editor as well: every outfit is on the character as you move through them, the neighbouring ones on figures beside it (`Config.OutfitFigures`), uniforms sorted by grade. Outfit rooms keep the menu while you have outfits of another ped, or can pack outfits (`Config.OutfitBag`)
  - Starter outfits offered during character creation (`Config.StarterOutfits`): members of `adminGroup` add their current look or delete entries with `/starteroutfits`; import `sql/starter_outfits.sql`
  - "Random outfit" button: random legs, shoes, undershirt and top, a hat and glasses by chance, only in sections the menu edits, respecting blacklists, whitelists and the tracker (`Config.RandomOutfit`)
  - Face codes (`Config.FaceImportExport`): copy the face (heritage, features, overlays, hair, eyes) as text and paste it back, in character creation, the surgeon and the ped menu

## The fitting room

Clothing stores, barbers, tattoo parlours, surgeons, wardrobes and character creation are one room. Two switches in `shared/config.lua` decide what it looks like, in any combination:

| | `Config.ClothingItems.enabled = false` | `Config.ClothingItems.enabled = true` |
| --- | --- | --- |
| **`Config.Thumbnails.enabled = false`** | Your character is the preview; a tape measure runs through the numbers | The same, with a wardrobe of numbered tags |
| **`Config.Thumbnails.enabled = true`** | A wall of pictures with prices | Pictures, owned pieces marked, a wardrobe with your clothes on hangers |

Both are off by default. Pictures need a set of images first (see [Clothing thumbnails](#clothing-thumbnails)), clothing items an item in your inventory (see [Clothing items](#clothing-items)). With pictures on, each player can still switch to numbers; the choice is remembered.

Keys (shown on the page): Q / E body part, arrows piece (Shift: ten at once), Z / X colour, digits a number, / search, F favourite, V only favourites, Backspace put back or take off, Shift + Backspace put everything back, Space wear or apply, Enter pay or save, Esc leave. Camera: W / S closer look, A / D turn, T turn around, [ / ] side view, P pose, L light, or drag and scroll the empty screen. With `Config.EditorController` a controller does the same: d-pad, LB / RB body part, LT / RT colour, A wear, X favourite, Y turn around, Start pay, B leave, right stick camera.

## Staff mode

In a clothing store, players with the ace `command.appearancestaff` (`Config.StaffMode.ace`; `add_ace group.admin command allow` covers it) press **K**, or choose "Staff mode" in the store's menu:

- **Stock**: Space puts the chosen piece on sale in this store or takes it off; two buttons do it for everything the search and filters show, N shows only what is not sold. The arms and hair have no stock.
- **Arms of a top**: with a top chosen, `,` and `.` step through the arms on your own character and Enter saves them. They then come with that top for everybody, before GTA's own data. "Back to the usual arms" forgets the choice.

- **Name, price, colour and jobs of a piece**: C opens them for the chosen piece, for every store. An empty field keeps the usual. The colour is for the colour filter: captured pictures bring theirs (add-on packs too), this one is for pieces without a picture or with a wrong one, and works with numbers. "Only for" offers the piece to the chosen jobs and gangs only (any grade; grades stay in `Config.Blacklist`), in every clothing menu. The price is the same override as `exports.setClothingPrice` and shows where stores charge per piece.
- **Outfits for sale**: under Outfits, N puts the look you wear on sale in this store, Del takes one off. Players see them above their own outfits, try them on and pay for the pieces they do not own; an outfit has no price of its own. One with a piece the store stopped selling, or that is only for other jobs, is not shown. Needs `Config.OutfitsInEditor` (or `setr illenium-appearance:outfitsInEditor true` in server.cfg, before the resource starts).

Every change saves at once for all players, in `data/stock.json`, `data/pieces.json`, `data/storeoutfits.json` and `data/autoarms.json` (prices in the resource's KVP): keep the `data` folder when you update. Add-on pieces are remembered by their clothing pack, so they stay right when packs are added or removed. The stock works on top of `Config.Blacklist`, `Config.Whitelist` and the lists of the store, which staff mode cannot lift. Players keep and wear what they already own. A store is known by its type and place: moving it in `Config.Stores` starts its stock over. Nothing can be bought while staff mode is on.

## Menus, dialogs and notices

The menus and dialogs around the editor (outfits, `/pedmenu`, the boss menu's outfits, starter outfits, stealing), the notices, the key hints and the progress bar come from this resource's own page, in the colours of `shared/theme.lua`. `Config.Interface` gives each kind back to ox_lib:

```lua
Config.Interface = { menus = "ox_lib", notices = "ox_lib", hints = "ox_lib", progress = "ox_lib" }
```

- **Outfits** are managed from one list: pick an outfit, then wear, overwrite, rename, share, copy its code, pack or delete it. With `Config.OutfitsInEditor` the fitting room does this instead, on live figures. ox_lib's menus keep a list of actions.
- Menus work with the mouse, or with the arrows and Enter; Backspace goes back and Esc closes. Long ones have a search field.
- ox_lib is still needed. It also draws everything while a UI variant runs that cannot (feature `interface`).
- With illenium-framework the stores, clothing rooms and outfit rooms are E prompts of its `illenium-interact`, with the player's own key and controller button.
- With illenium-framework the notices, key hints and progress bar go through its `illenium-overlay`, unless set to `"ox_lib"`.

## UI variants

The menu UI is chosen per server. `web/dist/index.html` is a loader that opens the variant in `web/dist/<variant>/`:

- `Config.UI = "default"` in `shared/config.lua`, or the replicated convar `setr illenium-appearance:ui <variant>` in `server.cfg` (it takes priority over `Config.UI`). An unknown variant falls back to `default`.
- `default`, the illenium-appearance UI on Illume, the illenium design kit (MIT; fonts Barlow and JetBrains Mono under the SIL Open Font License 1.1, see `web/dist/default/licenses/`).
- `classic`: the UI of 6.x. It has clothes, outfits, thumbnails (from a URL), clothing items and the camera extras, and not what came later: staff mode, outfits on live figures, the running price, clothing names, creation drafts and the capture studio's panel. Its menus are ox_lib's. Pieces staff took off sale stay hidden. While `Config.Theme.currentTheme` is `"illume"` it wears the `default` theme.
- Its look follows the `illume` table of the active `Config.Theme` entry in `shared/theme.lua` (accent, light, radius, scale, font scale, density, panel opacity, animations; see the comments there). With `light = "auto"` the panels follow the game clock: denser plates by day (07:00-19:59), lighter at night.
- `scale` (0.6-1.3, default 1) is the size of the whole menu, on top of the size of the screen. On a server with illenium-framework the menu follows its interface size instead: the player's own setting, else the server's `ui.scale`, also while it is open.
- Optional features (orbit camera, random outfit, thumbnails, clothing items, ...) are used only when the config enables them and the running variant reports support for them; a variant that lacks one simply does not show it.
- The UI sources and the NUI contract for custom variants are in [illenium-appearance-source](https://github.com/iLLeniumStudios/illenium-appearance-source) (`docs/nui-contract.md`). A custom variant goes in its own `web/dist/<name>/` folder.

## Permission gates (peds, blacklist, whitelist)

Entries in `Config.Peds.pedConfig`, `Config.Blacklist`, `Config.Whitelist` and the per-store `blacklist` / `whitelist` lists can be limited to players matching any of these keys (see the comments in `shared/blacklist.lua`):

```lua
{
    drawables = { 10, 11 },
    jobs = { "mechanic", police = 2 },   -- any mechanic grade, police from grade 2 (minimum grade; ox_core grades start at 1)
    gangs = { ballas = 1 },              -- same forms as jobs (on ESX the job doubles as the gang)
    aces = { "illenium.vip" },
    citizenids = { "ABC12345" },
    discordRoles = { "123456789012345678" }, -- Discord role ids, as strings
}
```

The plain list form (`jobs = { "police" }`, any grade) keeps working. Grade rules use the framework's grade level (`job.grade.level`; ESX `job.grade`, including `job2` when a job2 extension is installed).

### Discord roles

Roles are resolved on the server, cached per player (fetched on join, refreshed in the background after `Config.Discord.refreshMinutes`) and only the role ids your configs reference are sent to the client when a menu opens. Nothing is looked up when no entry uses `discordRoles`. Providers (`Config.Discord.provider`, `"auto"` tries them in this order):

1. [Badger_Discord_API](https://github.com/JaredScar/Badger_Discord_API) (`GetDiscordRoles`), when started
2. [zdiscord](https://github.com/zfbx/zdiscord) (`getRoles`), when started
3. `"http"`: a bot token against the Discord API (`GET /guilds/{guildId}/members/{userId}`). Set `Config.Discord.guildId`, invite the bot to that server and put the token in `server.cfg` (never with `setr`, never in `shared/config.lua`, which is sent to clients):

   ```
   set illenium-appearance:discordToken "your-bot-token"
   ```

   Requests run one at a time and honour Discord's rate limit headers; a rejected token (HTTP 401/403) stops further lookups until the resource restarts.

Players without a Discord account linked to FiveM have no roles.

## Appearance save rules

The server never stores the client's appearance as is. Every save keeps only the known sections and at most 60000 bytes of JSON, and saves of one character run one after the other. Only a wrong top-level shape (no model, components or props that are not lists, a section of the wrong type) rejects a save; unusable entries inside a section are dropped and invalid optional fields fall back to defaults, so data from older versions, ESX skinchanger conversions and qb-clothing migrations still saves. Tattoo entries are identified by zone and name only.

| Save path | What is stored |
| --- | --- |
| Character creation (`saveAppearance` while the character has no saved appearance with a model) | The submitted look. Model: freemode, or a `Config.Peds` ped the player may use when `Config.NewCharacterSections.Ped` is on. Tattoos: see below. |
| Ped menu (`saveAppearance` within `Config.PedMenuEditWindow` seconds of `/pedmenu` or `/skin` for that player and character; one save) | The submitted look. Model: freemode, the saved model, or a `Config.Peds` ped the player may use. Tattoos: see below. |
| Any other free save (`saveAppearance`: outfit changes, `qb-clothing:client:openMenu`, `esx_skin:openSaveableMenu` / `openSaveableRestrictedMenu` for existing characters; `esx_skin:save`) | The saved appearance with the submitted components (except components 0 and 2, head and hair, on freemode peds) and props. The model must be the saved one, or one the character has its own saved look for (qb-core, Qbox and ox_core keep one per model: outfits of another model). With `Config.OutfitsIncludeHairAndMakeup`, hair and the `Config.OutfitHeadOverlays` overlays may also take the values of one of the character's saved outfits. |
| Clothing shop (`purchaseAppearance`) | Saved appearance + components (except freemode head / hair) and props. Another model only with `Config.EnablePedsInClothingShops` and a ped the player may use (then all components). |
| Barber | Saved appearance + hair (and component 2), every head overlay, eye colour. |
| Plastic surgeon | Saved appearance + head blend (heritage) and face features. |
| Tattoo shop | Saved appearance + tattoos: kept if already owned or paid in this visit (`Config.ChargePerTattoo`), any `Config.Tattoos` entry when the shop charges a flat price. |

- Tattoos in creation and the ped menu: owned, paid in this visit, or any `Config.Tattoos` entry when `Config.ChargePerTattoo` is off (in creation also only with `Config.NewCharacterSections.Tattoos`). Unknown tattoos are dropped; hashes, collections and labels always come from `Config.Tattoos` (or the saved copy of an owned tattoo). With `Config.RCoreTattoosCompatibility` saves keep the saved `tattoos` field untouched.
- Purchases are refused (nothing charged) when the player is not at a `Config.Stores` store of that type, the shop type is unknown, or the barber / surgeon / tattoo model differs from the saved freemode model. Without OneSync the server cannot see the player's position: the location check is skipped and the default price is charged. Set `Config.PurchaseRequiresStore = false` when other resources open the shops at their own locations.
- A character without a saved appearance that buys in a shop is saved with the creation rules.
- With `Config.ClothingItems`, a changed clothing piece also needs an item outside creation and the ped menu: free saves keep it only when it is free or in the inventory, clothing shops charge it per piece (see [Clothing items](#clothing-items)).
- `Config.Blacklist` and `Config.Whitelist` hold on the server for purchases (with the store's own lists), free saves and character creation: a changed piece or hair the player may not pick goes back to what was worn, also when it comes from a saved outfit. The ped menu is exempt.
- While another resource forces a look (`setRequiredAppearance`), the player's own saves and purchases are refused.
- The ped menu grant is used by the target's next save, whichever it is: an outfit change from the ped menu's own context menu uses it up (run `/pedmenu` again).
- Peds gated by jobs, gangs, aces, citizen ids or Discord roles are checked on the server with the same rules as the menus.
- When the server stores something other than what the player submitted (changes outside the sections this path may change, unpaid or unknown tattoos, a refused model), the player is told once and the stored look is re-applied on the client (`illenium-appearance:client:setPlayerAppearance`). A refused paid purchase puts back the look from before the shop. Nothing is re-applied when nothing was dropped.

## Integration API

### Client events

All are local events: listen with `AddEventHandler`.

```lua
-- The appearance editor opened. config: the sections it shows (ped, components, tattoos, ...), storeIndex, enableExit
AddEventHandler("illenium-appearance:client:customizationStarted", function(config) end)

-- The editor closed. saved: false when the player left without saving. A shop purchase may still be refused
-- after saved = true (not enough money); use shopPurchased for completed purchases.
-- outcome: "saved"; "cancelled" when the player chose to leave (exit button, Escape, or Leave when the editor failed
-- to load: in character creation this cancels the creation); "closed" when a script closed it (e.g. the server changed
-- the look); "stopped" on a resource stop.
-- Fires before the editor's own callback, so a callback that opens the editor again fires customizationStarted after it.
AddEventHandler("illenium-appearance:client:customizationEnded", function(saved, outcome) end)

-- An appearance was put on the player ped (not by the editor). appearance: the full appearance the ped now has.
-- source: "load" (character loaded), "reloadSkin", "outfit", "uniform" (boss-managed outfit), "jobOutfit",
-- "export" (client export setPlayerAppearance), "server" (server export setPlayerAppearance, or the server putting back
-- the stored look after it changed or refused a save),
-- "required" / "requiredCleared" (server export setRequiredAppearance), "clothingItem" (a clothing item put on or taken off)
AddEventHandler("illenium-appearance:client:appearanceApplied", function(appearance, source) end)
```

### Client exports

```lua
local appearanceResource = exports["illenium-appearance"]

appearanceResource:isPlayerCustomizing() -- true while the editor is open
appearanceResource:getPedTattoos() -- tattoos on the player ped: { [zone] = { tattoo, ... } }
appearanceResource:setPlayerAppearance(appearance) -- puts an appearance on the player ped (not saved); fires appearanceApplied
appearanceResource:getPedAppearance(ped) -- also getPedModel, getPedComponents, getPedProps, getPedHeadBlend, getPedFaceFeatures, getPedHeadOverlays, getPedHair
appearanceResource:startPlayerCustomization(function(appearance, outcome)
    -- appearance: the saved look, nil when the editor closed without saving. Save it yourself.
    -- outcome: "saved", "cancelled" (the player left), "closed" (a script closed it); see customizationEnded.
    -- Does not open (and never calls back) while a required appearance is set, unless enableExit = false.
end, { components = true, props = true, enableExit = true })
appearanceResource:getGroupOutfits(groupName, groupType) -- outfits of a job / gang ("job" or "gang") the player belongs to, nil otherwise
appearanceResource:openGroupOutfits(groupName, groupType) -- opens the work outfit menu of that group; returns whether it opened
appearanceResource:getTriedOnClothing() -- pieces changed in the open editor and not saved yet: { { kind, id, drawable, texture } }
appearanceResource:claimStoreBlips() -- for a resource that draws its own map: removes the store blips until it stops and returns { { type, name, coords } }; the event illenium-appearance:client:storeBlipsChanged has the new list when it changes. nil with Config.ShowNearestShopOnly
appearanceResource:openStealClothingMenu(serverId) -- Config.ClothingItems.stealing: the "take clothing" menu for that player
appearanceResource:getLayering() -- Config.Layering: { worn = undershirt worn, visual = undershirt shown, hidden, refused }
```

### Server exports

```lua
local appearanceResource = exports["illenium-appearance"]

-- Saved appearance. A number is a player's server id; a string is a character identifier
-- (citizenid, the ESX identifier, the ox_core charId as a string). model (optional, not on ESX): the appearance saved for that model.
local appearance = appearanceResource:getPlayerAppearance(source)
local stored = appearanceResource:getPlayerAppearance("ABC12345")

-- Validates and saves a full appearance for the player's current character, then puts it on the ped.
-- An optional editor the player has open is closed without saving first; during character creation the ped is left alone
-- (the player's creation save follows).
-- With Config.ClothingItems the look is stored whole: pieces the player holds as items are taken out of the inventory,
-- owned pieces it replaces go back to the inventory, any other piece is worn without being owned (lost once replaced).
-- For temporary looks (uniforms, prison clothes) prefer setRequiredAppearance, which never touches the saved look.
-- Returns true, or false and a reason: "no_player", "no_character", "invalid_appearance", "too_large", "save_failed".
local ok, reason = appearanceResource:setPlayerAppearance(source, appearance)

-- Forces pieces on the player's current character until cleared, e.g. a prison uniform. Any section may be left out
-- (model included); the given ones go on top of the saved appearance:
appearanceResource:setRequiredAppearance(source, {
    components = {
        { component_id = 4, drawable = 3, texture = 7 },
        { component_id = 11, drawable = 5, texture = 0 },
    },
})
appearanceResource:setRequiredAppearance(source, nil) -- clears it and puts the saved appearance back
appearanceResource:getRequiredAppearance(source) -- the forced pieces, or nil

-- The player's next own save within `seconds` may change model, face, hair and tattoos (as the ped menu allows),
-- e.g. for a resource that runs its own character creation.
appearanceResource:allowAppearanceEdit(source, 60)

-- Clothing prices (see "Clothing prices"): override one drawable (every texture unless `texture` is given; nil price
-- removes the override), read what a store charges
appearanceResource:setClothingPrice({ model = "mp_m_freemode_01", kind = "component", id = 11, drawable = 20 }, 250)
appearanceResource:getClothingPrice({ model = "mp_m_freemode_01", kind = "component", id = 11, drawable = 20, texture = 0 }, storeIndex)

-- Clothing items (see "Clothing items"): worn owned pieces, wear an inventory slot, take a piece off, repair condition
appearanceResource:getWornClothing(source) -- { { kind, id, label, metadata, state = "owned", condition }, ... }
appearanceResource:wearClothingItem(source, inventorySlot) -- true when worn
appearanceResource:takeOffClothing(source, "component", 11) -- true when it went back to the inventory
appearanceResource:repairClothing(source, "component", 11, 25) -- true when the condition changed (no amount: like new)
-- Layering (see "Clothing items"): the stored top and undershirt, and which undershirt shows
appearanceResource:getWornLayers(source) -- { top, worn, visual, hidden, swapped, refused } (pieces: { drawable, texture })
-- AddEventHandler("illenium-appearance:clothingChanged", function(source) end) -- server-local, after every change
```

While a required appearance is set:

- It is never saved. The player's own saves are refused (outfit changes, editor saves; shops do not charge), so clearing it brings back the saved appearance.
- Shops, the ped menu, outfits and job outfits do not open or apply ("Appearance locked"). Character creation still opens.
- `/reloadskin`, character load and `setPlayerAppearance` put the saved appearance back with the required pieces on top. Persisted uniforms are not reapplied.
- It ends when cleared with `nil`, when the player switches to another character or leaves, or when `illenium-appearance` restarts. After a restart, set it again from your resource.

### Character creation (character selection resources)

On ox_core, the creation editor (mandatory, no exit) opens by itself when a character loads (`ox:playerLoaded`) without a saved appearance: a new character, and also one whose creation was left before the editor saved (the player quit or crashed during a character selection's creation step). Other characters load their saved look.

A character selection resource needs no call of its own: put the player ped where the editor should show it, then wait for the editor to close and continue (starter pack, spawn choice):

```lua
AddEventHandler("illenium-appearance:client:customizationEnded", function(saved, outcome)
    -- saved = true once the creation editor saved; the look reaches the server just after this event.
    -- outcome = "cancelled": the player left the creation (the creation editor has no exit, but its Leave action shows
    -- when the editor failed to load). The ped is back on its look from before the editor and nothing was saved:
    -- send the player back to the character selection, dropping the half-made character.
end)
```

### Shop purchase events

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
    -- data.appearance: the saved look (the shop's sections merged into previousAppearance, see "Appearance save rules")
    -- data.changedPieces: { { kind = "component" | "prop", id, previous, current }, ... } clothes that differ between the two
    -- data.clothingItems (Config.ClothingItems only): { bought, taken, returned = { item metadata, ... }, price }:
    -- pieces bought (now worn), taken out of the inventory (now worn) and given back to the inventory; price: the pieces' part of data.price
end)
```

Both are plain local events: register them with `AddEventHandler`, not `RegisterNetEvent`, otherwise clients could fake the server one. Every field of the server event comes from the server itself; the client event's appearances are the client's view.

### qs-inventory

When `qs-inventory` is started, the editor calls its `setInClothing(true)` export when it opens and `setInClothing(false)` when it closes (also when `illenium-appearance` stops). That way, trying clothes on does not create clothing items.

## Outfit bag

With `Config.OutfitBag.enabled = true`, using the `item` (default `outfit_bag`) opens the player outfit menu anywhere. Set `outfitItem` (e.g. `"packed_outfit"`) to add "Pack Outfit" to the outfit menu: it gives an item holding a copy of a saved outfit's clothes, and using that item puts them on (hair and makeup stay as they are). Packing needs the `item` in the inventory when one is set. The inventory is detected automatically (the first one started); set `Config.Inventory` when more than one is installed.

ox_inventory (`ox_inventory/data/items.lua`; `consume = 0` is required, it makes ox_inventory report the use to illenium-appearance without removing the item):

```lua
['outfit_bag'] = {
    label = 'Outfit Bag',
    weight = 1000,
    stack = false,
    consume = 0,
    description = 'Change into one of your saved outfits',
},
['packed_outfit'] = {
    label = 'Packed Outfit',
    weight = 500,
    stack = false,
    consume = 0,
},
```

qb-inventory, codem-inventory and core_inventory on qb-core (`qb-core/shared/items.lua`); qs-inventory uses the same fields in `qs-inventory/shared/items.lua`. `unique = true` keeps each packed outfit in its own slot with its own metadata:

```lua
outfit_bag = { name = 'outfit_bag', label = 'Outfit Bag', weight = 1000, type = 'item', image = 'outfit_bag.png', unique = true, useable = true, shouldClose = true, description = 'Change into one of your saved outfits' },
packed_outfit = { name = 'packed_outfit', label = 'Packed Outfit', weight = 500, type = 'item', image = 'packed_outfit.png', unique = true, useable = true, shouldClose = true, description = 'A packed outfit' },
```

ESX (qs-inventory, codem-inventory or core_inventory, registered as usable items through ESX):

```sql
INSERT INTO `items` (`name`, `label`, `weight`) VALUES ('outfit_bag', 'Outfit Bag', 1), ('packed_outfit', 'Packed Outfit', 1);
```

### esx_inventory

ESX's default inventory (`esx_inventory`, es_extended's own player inventory) keeps one count per item name and no item metadata. With it, only the outfit bag `item` works (add it to the `items` table as above); `outfitItem` (packed outfits) and [clothing items](#clothing-items) need metadata, so they stay disabled and the server console says so. "auto" picks `esx_inventory` last, after every inventory with metadata.

## Clothing items

With `Config.ClothingItems.enabled = true` every piece of clothing (one drawable + texture of a component or prop) is an item. Import `sql/player_worn_clothing.sql` and define the item below; the inventory is detected like for the [outfit bag](#outfit-bag). Leave `enabled = false` and nothing changes.

- **One item for every piece.** `Config.ClothingItems.item` (default `illenium_clothing`) is the only item; its metadata, always written by the server, says which piece it is: `{ model, kind = "component" | "prop", slotId, drawable, texture, collection, localIndex, label, description }`. One generic item needs one definition per inventory instead of seventeen, and the label ("Top #20 (1)") and description ("Fits male characters") show in the inventory. Addon pieces keep their collection, so they survive addon packs being added or removed.
- **Worn pieces are on the ped, not in the inventory.** The server records per character and ped model which worn pieces are owned items. Whatever replaces an owned piece (a purchase, another item, an outfit, the ped menu, another resource's save), the replaced piece goes back to the inventory; when the inventory is full it is kept and handed back on the next save or login.
- **Clothing shops** charge the store price (`Config.ClothingCost` / the store's `cost`) once plus the [clothing price](#clothing-prices) of every changed piece. Pieces already in the inventory are taken from it instead of being bought; free pieces cost nothing.
- **Condition** (`wear`, off by default): owned pieces wear out while worn (`perHour` points of 100), shown as the item's durability; worn-out pieces are marked, and thrown away when taken off with `destroyWornOut`. Other resources repair them with the server export `repairClothing(source, kind, id, amount?)`.
- **Outfit items** (`outfitItem`, e.g. `"illenium_outfit"`, off by default): `/clothing` → "Pack worn clothes" puts every owned piece you wear into one item; using it unpacks the pieces and puts them on. Define the item like `illenium_clothing` (ox_inventory: `consume = 0`, `stack = false`).
- **Stealing** (`stealing`, off by default): an ox_target / qb-target option on players lists the owned pieces they wear in `components` / `props`; each takes `duration` ms. Only from players with a truthy state bag in `victimStates` (dead, cuffed, hands up; adapt the list to your resources) or, with `canSteal = function(thief, victim) ... end`, whom it allows.
- **Animations** (`animations`): short put-on / take-off animations when an item changes a slot.
- **Inventories with a paper doll** (server exports): `getWornClothing(source)` lists the owned worn pieces with their item metadata, `wearClothingItem(source, inventorySlot)` and `takeOffClothing(source, kind, id)` do what using an item and the take-off menu do; the local event `illenium-appearance:clothingChanged` (`source`) follows every change.
- **Free pieces** (`Config.ClothingItems.freePieces`, per model): never need an item, e.g. the starter clothes (drawable 0) and "nothing worn" pieces; the arms (component 3) are free as a whole because they follow the top. The last listed drawable of a slot is what taking a piece off puts on; props come off to "none". Models without an entry (peds) have no clothing items.
- **Using an item** puts it on (only for the model it was made for); the piece worn before goes back to the inventory. `/clothing` (`Config.ClothingItems.command`) lists the worn pieces to take off and opens the **wardrobe**: the clothing editor limited to owned and free pieces (also in the outfit menus).
- **Outfits and every other free save** (outfit menu, outfit bag, `qb-clothing` / `esx_skin` menus of other resources) keep a changed piece only when it is free or in the inventory (it is then taken out); the rest stays as it was and the player is told which pieces are missing. Job and gang uniforms are never saved, so they need no items.
- **Character creation and the ped menu** stay free. With `grantOnCreation` the pieces picked in creation are owned; otherwise they are worn but disappear once replaced. With `ownExistingClothes` (default) a character seen for the first time owns what it wears, so enabling the feature on a live server takes nothing away.
- **Dropping or trading** only concerns items in the inventory, never worn pieces: take a piece off first. Saves by other resources or admins through the `setPlayerAppearance` server export take matching items out of the inventory and give replaced owned pieces back; other writes that replace an owned worn piece are reconciled at the next save or login: the piece goes back to the inventory.
- **Blacklists and whitelists** (global and per store) also apply on the server: a clothing shop does not sell pieces its editor would hide from the player. Owned items and free pieces can always be worn.
- **Tops and undershirts are separate pieces; the arms are derived** (`Config.Layering`, `Config.AutoArms`). What shows of the undershirt follows the top: a **closed** top renders no undershirt, but the undershirt stays worn (saves, items and outfits keep it) and shows again when the top comes off; an **open** top shows the worn undershirt, or `defaultUndershirt` (per gender, `false` for none) without one; a top GTA's shop data forces an undershirt for shows that one; an undershirt that clips through an open top is swapped for the nearest one of its family that does not (`onClip = "swap"`; the studio groups undershirts into families by their cut, `Config.Layering.families` overrides) or not shown, with a message (`"refuse"`). Tops the studio has not classified behave as before (open). The arms are picked again after every change. Paper dolls get both views: the client export `getLayering()` and the server export `getWornLayers(source)` return the worn and the shown undershirt and whether the worn one is hidden (e.g. a dimmed "under the top" badge). The per-top data comes from the [capture studio](#clothing-thumbnails)'s layering step (`data/layering.json`).

ox_inventory (`ox_inventory/data/items.lua`; `consume = 0` is required: illenium-appearance takes the item out itself, only when the piece was put on). Identical pieces stack. Don't reuse the name `clothing`: ox_inventory handles an item called `clothing` itself (expecting its own metadata) and never passes it on, and several recipes already define one.

```lua
['illenium_clothing'] = {
    label = 'Clothing',
    weight = 200,
    stack = true,
    consume = 0,
    description = 'A piece of clothing',
},
```

qb-inventory, codem-inventory and core_inventory on qb-core (`qb-core/shared/items.lua`); qs-inventory uses the same fields in `qs-inventory/shared/items.lua`. `unique = true` is required: these inventories stack items of one name without comparing metadata.

```lua
illenium_clothing = { name = 'illenium_clothing', label = 'Clothing', weight = 200, type = 'item', image = 'clothing.png', unique = true, useable = true, shouldClose = true, description = 'A piece of clothing' },
```

ESX (qs-inventory, codem-inventory or core_inventory, registered as a usable item through ESX; not [esx_inventory](#esx_inventory), which stores no item metadata):

```sql
INSERT INTO `items` (`name`, `label`, `weight`) VALUES ('illenium_clothing', 'Clothing', 1);
```

qs-inventory and core_inventory ship their own clothing-as-items systems: keep those off for the pieces illenium-appearance manages.

## Clothing thumbnails

With `Config.Thumbnails.enabled = true`, the menu shows images of the drawables of every component and prop: a strip around the current drawable and a grid of all of them. Only the freemode peds (`mp_m_freemode_01`, `mp_f_freemode_01`) have thumbnails. A missing image falls back to the drawable number, so a partial image set works.

**No images ship with this resource.** Thumbnails are off by default and the menu then shows numbers (a grid / numbers switch is always there). illenium-appearance never lists images in its own `files`: a player who joins downloads none of them. Images reach players in one of two opt-in ways:

- **A media host** (recommended for captured images; "Publishing to a media host" below): images load over HTTPS from a CDN when they are shown, never on join, and new captures need no restart.
- **The companion resource `illenium-appearance-thumbnails`**: a separate resource folder with only a `files` block. Players download it on join only when you `ensure` it, so the size cost is explicit and the main resource stays small; stop it and the images (and their download) are gone. This was picked over a convar or a `files` switch in this resource because FiveM reads `files` only from a resource's own manifest, and a second resource is the only way to make shipping images optional without editing illenium-appearance. Captured images: run `appearancethumbs companion` in the server console, which writes `illenium-appearance-thumbnails/` next to this resource (replacing an earlier export, never a folder it did not write itself) (`fxmanifest.lua`, `manifest.json`, `<gender>/<kind>/<id>/<drawable>_<texture>.png`), then `refresh` and `ensure illenium-appearance-thumbnails` (add it to server.cfg; `restart` it after later exports). Your own images (`source = "url"`; also images you kept in this resource's `thumbnails/` before): create that folder yourself with `<gender>/<type>/<id>/<drawable>_<texture>.webp` (e.g. `male/component/11/5_0.webp` for male top 5, `female/prop/0/12_0.webp` for female hat 12) and an `fxmanifest.lua` with `fx_version "cerulean"`, `game "gta5"` and `files { "male/**/*", "female/**/*" }`; the default `url` points there. `.png` or `.jpg` work too (change the extension in `url`). With `perTexture = false` (default) only `<drawable>_0` images are needed.

A `url` template on a `cfx-nui-<resource>` that is not started shows no images (numbers) instead of broken ones.

**Another location**: any URL template works, e.g. another resource's `https://cfx-nui-my_images/clothes/{gender}/{id}/{drawable}.png`. Tokens: `{resource}`, `{gender}` (`male`/`female`), `{type}` (`component`/`prop`), `{id}`, `{drawable}`, `{texture}`, `{textureSuffix}` (`""` for texture 0, else `_<texture>`). Only point it at images you are allowed to use.

**[uz_AutoShot](https://github.com/uz-scripts/uz_AutoShot)** (Apache-2.0) captures the images in game:

1. Install uz_AutoShot (folder name exactly `uz_AutoShot`) and `ensure screenshot-basic` then `ensure uz_AutoShot` in server.cfg.
2. Run `/shotmaker` in game, pick the clothing and prop categories, capture both genders. Set `Customize.CaptureAllTextures = true` in its `Customize.lua` first if you want an image per texture.
3. Restart uz_AutoShot so FiveM serves the new files (`restart uz_AutoShot`).
4. Set `Config.Thumbnails = { enabled = true, source = "uz_AutoShot", perTexture = false }` (`perTexture = true` when you captured all textures).

illenium-appearance reads the folder and format through uz_AutoShot's `getShotsBaseURL` / `getPhotoFormat` exports and its file layout (`shots/<gender>/<component id>/<drawable>.png`, `shots/<gender>/prop_<prop id>/<drawable>.png`); uz_AutoShot must be started.

**Captured in game** (`source = "capture"`, no other resource than [screenshot-basic](https://github.com/citizenfx/screenshot-basic)). The **capture studio** (`/appearancestudio`, staff: `add_ace group.admin command.appearancestudio allow`) runs it from a panel: a run goes through the steps picked (thumbnails, arm fitting for tops without GTA's arms data, the glove table, top / undershirt layering) with progress, pause and stop; results per slot; and one review queue for what it was unsure of (arm fits adjusted with the arrow keys on a live close-up, glove matches, layering, pieces without an image). Its data (`data/autoarms.json`, `data/glovearms.json`, `data/layering.json`) is merged over `Config.AutoArmsOverrides` / `Config.GloveArms` and sent to every client when it changes. Details: [docs/capture-studio.md](docs/capture-studio.md).

1. `ensure screenshot-basic` before illenium-appearance and give admins the commands: `add_ace group.admin command.appearancestudio allow` and `add_ace group.admin command.appearancethumbs allow` (the console / scripted way to start a thumbnails-only run). The frames are posted over HTTP to the server (`http://<server address>:<port>/illenium-appearance/thumbs/upload`, the same address and port players connect to), not over the game connection, so the server's HTTP port must be reachable from the admin's PC. Behind a proxy set `Config.Thumbnails.capture.uploadUrl` to the full URL (for example `https://<your web_baseUrl>/illenium-appearance/thumbs/upload`).
2. In game run `/appearancethumbs` (all missing images of both genders), or `/appearancethumbs component:11`, `prop:0`, `overlay:1`, `male`, `female`, `all` (again, overwriting); a slot scope takes an optional gender: `/appearancethumbs component:11 male`. You are moved to a private routing bucket and a stand-in ped without a body is photographed piece by piece with the same framing per slot, once without the piece and once with it; the server keeps what changed, so clothing and props are shown **alone** (no ped), centred on the same canvas per slot. Hair styles and barber overlays are photographed on the head instead. It writes transparent PNGs (`Config.Thumbnails.capture.size`) to `thumbnails/<gender>/<type>/<id>/<drawable>_<texture>.png` plus `thumbnails/manifest.json`. Add-on packs are included; decals (`capture.skip`) are left out of broad scopes. Pieces that show nothing are recorded without an image (the UI shows their number) and listed at the end of the run (F8 and server console); pieces that leave the frame are shot again from farther away, tiny ones (badges, pins) are enlarged. Your own character is never moved: it stays hidden where it stood (a crash mid-run cannot save it in the sky), and an upload that hangs fails after `capture.pieceTimeout` seconds instead of stopping the run. X stops; running it again continues where it stopped. Details and tuning: [docs/capture-studio.md](docs/capture-studio.md).
3. Set `Config.Thumbnails = { enabled = true, source = "capture" }` and make the images reachable: publish them to a media host (below), or run `appearancethumbs companion` in the server console, then `refresh` and `ensure illenium-appearance-thumbnails`. `thumbnails/` itself stays on the server (the studio's working folder); with neither, the menu shows numbers.

The manifest records each add-on piece's clothing collection, so the new UI API finds the right image after add-on packs shift drawable numbers; `capture.perTexture = true` photographs every texture too (much longer). With [clothing items](#clothing-items), items get the garment image as their inventory icon (`Config.ClothingItems.itemImages`, ox_inventory `metadata.imageurl`); pieces without an image keep the item's icon.

**Publishing to a media host** (optional, `Config.Thumbnails.publish`). By default (`mode = "resource"`) the captured images are only shown through the companion resource. With `mode = "http"` the server also uploads every image it captures to a media host and records its public URL in `data/thumbnails.json`; the menu, the studio's review and item images (`metadata.imageurl`) load it from there (cached by the host's CDN, no resource restart needed for new images), pieces without a URL load from the companion resource when it is started, else show their number. Uploads are made by the server only, never by players, so the key stays on the server: put it in a server convar with `set` in server.cfg (never `setr` or `sets`, never in a config file). Images captured before are uploaded with `/appearancethumbs publish` (console or staff) or the studio's Results tab; images whose content did not change since their last upload are skipped. With `keepLocal = false` an image is removed from `thumbnails/` once its upload is confirmed (undershirts stay: the layering step reads them; UIs without the thumbnail API need the local copies). Any host that takes a multipart upload and answers JSON works; `preset` fills the rest:

- [Darkroom](https://github.com/iLLeniumStudios/darkroom) (self-hosted): a key with `media:write` and a public path for `clothing`:

  ```lua
  publish = { mode = "http", preset = "darkroom", url = "https://media.example.com/v1/files", authConvar = "illenium-appearance:thumbnailsKey", keepLocal = true, concurrency = 4, retries = 3, timeout = 30 },
  ```

  ```
  set illenium-appearance:thumbnailsKey "<darkroom key>"
  ```

- Fivemanage (API v3): `preset = "fivemanage"` (no `url` needed; the key goes in the convar as is).
- Without editing the config: server convars override `mode`, `preset` and `url` when set (server.cfg, `set` only, read at resource start); `shared/config.lua` stays the default. The console prints the effective mode and host once (never the key):

  ```
  set illenium-appearance:thumbnailsPublish http
  set illenium-appearance:thumbnailsPreset darkroom
  set illenium-appearance:thumbnailsUrl "https://media.example.com/v1/files"
  set illenium-appearance:thumbnailsKey "<darkroom key>"
  ```
- Any other endpoint: `preset = false` plus `url`, `method` (`POST` / `PUT`), `authHeader`, `authPrefix` (e.g. `"Bearer "`), `fileField`, `fileName`, `fields` (extra form fields; templates `{gender}` `{kind}` `{id}` `{drawable}` `{texture}`) and `responseUrl`, the dotted path of the public URL in the JSON answer (`url`, `data.url`, `files.0.url`). `authConvar = false` for a host without a key.

Failed uploads (5xx, 408, 429, timeouts, network errors) are tried again `retries` times, 1 s, 2 s, 4 s, … apart; other answers fail at once and the piece falls back to the companion resource or its number. Every publish is logged in the server console (who started it, the host, how many images were uploaded, unchanged and failed). With ox_inventory's `inventory:webhook` convar set, item image URLs are validated: add the media host to its `validhosts`. Details: [docs/capture-studio.md](docs/capture-studio.md#publishing-to-a-media-host).

## Clothing prices

Clothing shops can charge each changed piece on top of the store price (always with [clothing items](#clothing-items), otherwise with `Config.ClothingPrices.perPiece = true`). The price of a piece is, first match wins:

1. a runtime override: `exports["illenium-appearance"]:setClothingPrice({ model = "mp_m_freemode_01", kind = "component", id = 11, drawable = 20 }, 250)` (every texture; add `texture` for one, `nil` as price removes it); kept across restarts. `getClothingPrice(piece, storeIndex)` reads the price a store charges.
2. the store's own `prices = { items = { ... }, slots = { ... } }` in `Config.Stores`;
3. `Config.ClothingPrices.items`: `{ component = 11, gender = "male", drawables = { 20, { 30, 40 } }, textures = { 0 }, price = 250 }` (`prop = id` for props, `model` instead of `gender`, `collection = "name"` to count drawables inside an add-on collection), times the store's `prices.multiplier`;
4. `Config.ClothingPrices.slots`, times the store's `prices.multiplier`.

`Config.ShopPayment.accounts` lists what shops may charge (`"cash"`, `"bank"`); the first is the default and a UI with the cart lets the player pick. On ox_core `bank` is the character's ox_core account.

## Issued outfits

With `Config.IssuedOutfits.enabled`, job and gang clothing rooms (and the outfits panel of UIs that support it) offer "Take as item" next to each work outfit: the outfit becomes an `illenium_uniform` item labelled "Group · Outfit". Only the character it was issued to can use it, only while still in the group at a grade the outfit allows, and it is worn like a uniform (not saved over the character's look). With `removeOnLeave` the items are taken back when the character leaves the group or loses the grade (checked at login, on framework job / gang changes and on use); `locked` keeps them in the holder's ox_inventory (no giving, dropping or stashing); `max` limits how many one character holds. Item definition (ox_inventory):

```lua
['illenium_uniform'] = { label = 'Uniform', weight = 500, stack = false, consume = 0, description = 'A work outfit' },
```

## Migrating skins

`/migrateskins <source>` (server console or `group.admin`) converts skins of another appearance resource on the server and reports how many it can convert; add `apply` to write them: `/migrateskins qb-clothing apply`. Back up the database first.

- `qb-clothing`: `playerskins` rows saved by qb-clothing (hashed model). A character is converted whole or not at all; rows of peds that `shared/peds.lua` does not list are reported and left alone.
- `fivem-appearance`: qb-core / Qbox `players.skin` into `playerskins` for characters that have no `playerskins` row yet. On ESX nothing is needed: `users.skin` is read as it is.
- `skinchanger`: ESX `users.skin` saved by skinchanger / esx_skin.

## Tests

`tests/spec` holds unit specs for the server logic: save validation and save rules, shop purchases with the store check, the tattoo ledger, clothing items, outfits (save, rename, codes, sharing) and permission gates. `tests/support/cfx.lua` loads the resource's real shared and server files into a fake FiveM server with stubbed natives, ox_lib, an in-memory oxmysql, ox_inventory and the framework cores. No game or database is needed.

- With [busted](https://lunarmodules.github.io/busted/) on Lua 5.4 (what CI runs, `.github/workflows/lua-tests.yml`): run `busted` from the repository root.
- Without Lua, with [Bun](https://bun.sh): `cd tests && bun install && bun run test` runs the same specs on fengari, a Lua VM in JavaScript. Pass part of a file name to run only some specs, e.g. `bun run test clothing`.
- With only a Lua 5.3 / 5.4 interpreter: `lua tests/support/run_specs.lua tests/spec/validation_spec.lua` (list the spec files).

`tests/package.json` sits in `tests/` on purpose: FiveM's yarn builder runs `yarn install` for any resource that has a `package.json` at its root.

## Documentation

Read the docs here: https://docs.illenium.dev

For script and UI authors: [docs/core-api.md](docs/core-api.md) (design and APIs of the core: thumbnails, clothing items, shops, outfits, drafts, migrations) and [docs/nui-api.md](docs/nui-api.md) (NUI API 2).

## Credits
- Original Script: https://github.com/pedr0fontoura/fivem-appearance
- Tattoo's Support: https://github.com/franfdezmorales/fivem-appearance
- Last Maintained Fork for QB: https://github.com/mirrox1337/aj-fivem-appearance
- Shop-scoped appearance saves: https://github.com/ma3iich/pure_appearance (MIT); save validation ideas and the Lua test environment approach: https://github.com/Heritage-RP/hrp-illenium-appearance (MIT, DrHurel)
- Camera ideas (key light, tilt, ped turn, poses): https://github.com/B0STRA/bostra_appearance and https://github.com/WolfForce-azo/wf_appearance (MIT); camera ease: https://github.com/nexdonk/illenium-appearance (MIT)
- Thumbnail capture: https://github.com/uz-scripts/uz_AutoShot (Apache-2.0, used as an optional separate resource); the built-in capture studio follows its approach (stand-in ped, key-colour backdrop, screenshot-basic, keying on the server), written anew
- Random outfit: ported from https://github.com/Heritage-RP/hrp-illenium-appearance (621be2f, DrHurel, MIT); starter outfits idea: https://github.com/MasiahTech/Citgo-Appearance-V2; face code idea: https://github.com/sylvair/illenium-appearance-x-FiveMFaces (both reimplemented)
- UI variants: `chase` ported from https://github.com/chase5m/illenium-appearance (MIT, see `web/dist/chase/LICENSE` and `NOTICE`); `murderface` ported from https://github.com/fruitmob/murderface-appearance (MIT, see `web/dist/murderface/LICENSE` and `NOTICE`)
