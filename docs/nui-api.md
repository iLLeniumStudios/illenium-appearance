# NUI API 2

The callbacks and messages the UI rewrite builds on. They extend the 6.x contract (illenium-appearance-source
`docs/nui-contract.md`: loader, feature negotiation, appearance callbacks, `appearance_display` / `appearance_hide`),
which stays valid. Lua side: `client/nuiapi.lua`; payload additions in `game/customization.lua`.

## Rules

- **Transport** as in 6.x: UI → Lua with `fetch('https://<resource>/<callback>', { method: 'POST', body })`, Lua → UI
  with `{ type, payload }` window messages. Empty Lua tables arrive as `[]`.
- **Every callback answers.** When its feature is off or the request is invalid, the answer is the empty shape shown
  below (`{}`, `{ entries: [] }`, `{ success: false }`), never silence.
- **Lua and the server decide.** Prices, ownership, permissions and distances are computed on the server; the UI only
  shows them and sends intents. A UI must not compute a price, an owned state or who is "nearby" itself.
- **Version.** `appearance_display.api` is `2` for this API. A payload without `api` comes from a 6.x resource: use only
  the 6.x contract.
- **Features.** Report the ones you implement in `appearance_ui_ready` (6.x negotiation); `appearance_display.features`
  says which are on. Hide anything whose feature is `false`.

| Feature | On when | Callbacks / payload |
| --- | --- | --- |
| `cart` | always | `appearance_get_cart` |
| `paymentAccounts` | `Config.ShopPayment.accounts` has more than one account | `appearance_set_payment` |
| `thumbnailApi` | `Config.Thumbnails.enabled`, `source = "capture"` and images to show (published, or the companion resource started) | `appearance_get_thumbnails`, `appearance_get_thumbnail`, `appearance_get_thumbnail_preload` |
| `clothingNames` | always | `appearance_get_clothing_names` |
| `drafts` | `Config.CreatorDrafts.enabled` | `appearance_display.draft`, `appearance_discard_draft` |
| `outfitManagement` | `Config.OutfitsInEditor` | `appearance_outfit_code`, `appearance_import_outfit_code`, `appearance_rename_outfit`, `appearance_delete_outfit` |
| `outfitSharing` | `Config.OutfitsInEditor` and `Config.OutfitSharing.enabled` | `appearance_get_nearby_players`, `appearance_share_outfit` |
| `issuedOutfits` | `Config.OutfitsInEditor`, `Config.IssuedOutfits.enabled`, an inventory with item metadata | `appearance_issue_outfit` |
| `viewShift` | always | `appearance_set_view` |
| `outfitFigures` | `Config.OutfitFigures.enabled` | `appearance_show_figures` |
| `outfitRooms` | `Config.OutfitsInEditor` | menus `outfits` and `locker`, `appearance_wear_outfit` |
| `interface` | always; `Config.Interface` decides per kind | messages `interface_menu`, `interface_input`, `interface_alert`, `interface_notice`, `interface_hint`, `interface_progress`; callbacks `interface_menu_select`, `interface_answer` |
| `staffMode` | `Config.StaffMode.enabled`, a clothing store, a freemode ped and a player with `Config.StaffMode.ace` | `appearance_staff_mode`, `appearance_staff_slot`, `appearance_staff_stock`, `appearance_staff_arms` |

## `appearance_display` additions

```ts
type DisplayPayload = {
  api?: 2;
  menu?: 'creation' | 'clothing' | 'barber' | 'tattoo' | 'surgeon' | 'pedMenu' | 'wardrobe' | 'outfits' | 'locker' | string; // which editor
  draft?: { savedAt: number }; // unix seconds; a draft of this editor was put back on the ped (feature drafts)
  light?: 'day' | 'night';     // game hour at open (07:00-19:59 is day): what an Illume theme with light "auto" uses
  // 6.x: asynchronous, camera, features
};
```

`menu` is absent for editors other resources open with their own config.

## Size of the interface (`appearance_scale`)

`get_theme_configuration` answers `Config.Theme` plus `scale` (0.6-1.3): the size of the interface for this player. It is
the active theme's `illume.scale`; on a server with illenium-framework the player's own setting there, else the server's
`ui.scale`. The message `appearance_scale` (`{ scale: number }`) tells a change, also while a menu is open.

## Leaving (`appearance_exit`)

`appearance_exit` is the player leaving without saving: the exit button, Escape, and the Leave action of the load
failure state (offered in every editor, creation included, so a player is never left holding NUI focus). Lua puts the
look from before the editor back on the ped and ends the editor with the outcome `"cancelled"`: the editor's callback
gets `(nil, "cancelled")` and `customizationEnded` fires `(false, "cancelled")`. In character creation that means
"cancel the creation": the character selection drops the half-made character (README, "Character creation"). Without
an open editor it only releases NUI focus and hides the UI.

## Cart and payment (`cart`, `paymentAccounts`)

```ts
// appearance_get_cart: {} -> Quote | {}  ({} outside a shop or when the server refuses the look)
type Quote = {
  base: number;                 // store price (Config.<Type>Cost or the store's cost)
  total: number;                // what saving charges now: base + every line's price
  account: string;              // the account the save charges ("cash", "bank", ...)
  accounts: string[];           // accounts the server offers (Config.ShopPayment.accounts)
  short?: boolean;              // the account does not hold the total
  lines: CartLine[];            // clothing shops: one per changed slot; other shops: []
};
type CartLine = {
  kind: 'component' | 'prop'; id: number; drawable: number; texture: number;
  label: string;                // localised piece name ("Top #20 (1)")
  price: number;
  status: 'free' | 'owned' | 'buy' | 'missing' | 'blocked';
};
```

- Ask again after each change (debounce ~250 ms). The quote is computed exactly like `appearance_save` will be:
  per-piece prices (`Config.ClothingPrices`, the store's `prices`, runtime overrides), pieces already in the inventory
  (`owned`, free), free pieces, and pieces the player may not buy (`blocked`, they revert on save).
- `missing` only appears in wardrobes (clothing items, not owned: reverts on save).
- Lines are the "tried on" state: everything changed since the editor opened and not saved yet.

```ts
// appearance_set_payment: { account: string } -> boolean   (false: not one of quote.accounts)
```

The choice lasts until the editor closes; `appearance_save` charges it.

## Thumbnails (`thumbnailApi`)

Images taken in game by the capture studio (`/appearancethumbs`, README "Clothing thumbnails"): PNG, square,
transparent background, framed the same way for every drawable of a slot. Addon pieces are found by their clothing
collection, so images stay right when addon packs shift drawable numbers (unlike the 6.x URL templates).

```ts
// Lazy loading: ask for the range the list shows, at most 200 drawables per call
// appearance_get_thumbnails: { kind, id, from?: number, to?: number }
//   -> { entries: { drawable: number, url: string, textures: number[], colours?: Record<string, string> }[], count: number,
//        prices?: { drawable: number, price: number }[] }
// count = drawables of the slot on this ped; drawables without an image are left out of entries
// textures = textures with their own image (others show texture 0's)
// colours = main colour per texture ("#rrggbb"), where the capture measured one
// prices = every drawable of the range priced as a new piece in texture 0, by the server with the quote's rules (store,
//   Config.ClothingPrices, runtime overrides; free pieces 0). Only in clothing stores that price per piece (clothing items
//   or Config.ClothingPrices.perPiece) and with feature `cart`; the call answers prices without `thumbnailApi` too
//   (entries then stay empty). Owned pieces still show their price here: the quote says what a save charges.

// appearance_get_thumbnail: { kind, id, drawable, texture } -> { url?: string }

// Preload: images around the worn drawable of every slot the editor shows; warm them with new Image().src
// appearance_get_thumbnail_preload: { radius?: number (default 4, max 12) } -> { urls: string[] }
```

Call the preload after `appearance_get_data` and after a model change. A failed image load is normal (not every piece
has one): fall back to the number view.

## Clothing names (`clothingNames`)

The game's names of base-game and DLC pieces, from its shop data (shop item -> text label -> `GetLabelText`). Add-on
pieces and the first base pieces have no shop item: show their number. Lua caches each drawable per model and slot and
spreads a large range over frames (100 lookups each), so ask for the visible range and only for the whole slot when the
player searches by name. Hair has no names.

```ts
// appearance_get_clothing_names: { kind: 'component' | 'prop', id, from?: number, to?: number (at most 1000 drawables) }
//   -> { names: { drawable: number, name: string }[] } (names of texture 0, e.g. "Black Smooth Fitted")
```

## Drafts (`drafts`)

Editors listed in `Config.CreatorDrafts.menus` (default: character creation) are crash-safe: the look on the ped is
kept on the player's PC every few seconds and put back when the same character opens the same editor after a crash or
disconnect. When that happened, `appearance_display.draft` is set: tell the player ("Your unsaved changes were
restored") and offer to discard them.

```ts
// appearance_discard_draft: {} -> { appearanceSettings, appearanceData }   (replace both, like appearance_change_model)
```

## Outfit management (`outfitManagement`, `outfitSharing`, `issuedOutfits`)

Ids are the opaque ids `appearance_get_outfits` (6.x) issued in this visit; player outfits are `source: 'player'`,
work outfits `'job'` / `'gang'`.

```ts
// appearance_outfit_code: { id } -> { code?: string }          share code of a player outfit (created on first ask)
// appearance_import_outfit_code: { name, code } -> { success }  adds the outfit behind a code; then refresh the list
// appearance_rename_outfit: { id, name } -> { success, error?: 'exists' }
// appearance_delete_outfit: { id } -> { success }
// appearance_get_nearby_players: {} -> { players: { id: number, name: string, distance: number }[] }   nearest first
// appearance_share_outfit: { id, target: number } -> { success }   the target gets a dialog; the server re-checks distance
// appearance_issue_outfit: { id } -> { success, error?: string }  a job / gang outfit handed out as an item
//   errors: 'invalid', 'notMember', 'notAllowed', 'gone', 'wrongPed', 'limit', 'full', 'cooldown', 'disabled'
```

After rename, delete or import, call `appearance_get_outfits` again. Saving and wearing outfits stay as in 6.x.

## Fitting room (`viewShift`, `outfitFigures`, `outfitRooms`)

```ts
// appearance_set_view: { shift: number } -> 1       the ped's place: a share of the screen width right of the centre
// appearance_show_figures: { figures: { place, id? | look? }[] } -> { figures: { place, x, y }[] }   stand-ins beside the ped
// appearance_wear_outfit: { id } -> boolean         menus 'outfits' and 'locker': close the editor and wear it
// message appearance_key: { key }                   a controller button, as the key that does the same
```

Outfits in menu `locker` carry `group`, `grade`, `gradeLabel` and `locked`; the character's own clothes come first
(`source: 'own'`). Wearing goes through the same client events as the outfit menu, so the server checks it as before.

## Staff mode (`staffMode`)

`appearance_display.staff` is `true` when staff chose it in the store's menu: the editor opens in staff mode.

Staff choose in an open clothing store which pieces it sells and which arms belong to a top. The feature is only on for
players with the ace; the server checks it again on every change.

```ts
// appearance_staff_mode: { enabled } -> { success, stock, appearanceSettings?, appearanceData? }
//   replace settings and data like after appearance_change_model. While it is on the settings also hold the pieces the
//   store does not sell. stock = the editor belongs to a store; without one only the arms can be set
// appearance_staff_slot: { kind, id } -> { hidden: number[], limited: number[], arms?: { source, drawable? } }
//   limited = pieces kept for some jobs or gangs;
//   arms (component 11 only) = what the worn top gets by itself; source: 'forced' (GTA's data) | 'staff' | 'config' |
//   'auto' and 'review' (capture studio) | 'none'. Ask again for every top
// appearance_staff_stock: { kind, id, drawables: number[], sold: boolean } -> { success, hidden: number[] }
//   not for the arms (component 3) and hair (component 2)
// appearance_staff_arms: { reset?: boolean } -> { success, arms?, appearanceSettings?, appearanceData? }
//   the worn arms become the arms of the worn top; reset forgets what staff chose for it
// appearance_staff_piece: { kind, id, drawable }
//   -> { success, name?, price?, usualPrice?, colour?, jobs: string[], gangs: string[], groups: { type, name, label }[] }
//   what staff wrote on a piece, for every store; usualPrice is absent where stores do not charge per piece
// appearance_staff_save_piece: { kind, id, drawable, name?, price?, colour?, jobs, gangs } -> { success, limited? }
//   colour: '#rrggbb' for the colour filter; appearance_get_thumbnails answers it as `marked` (whole slot, over `colours`)
//   replaces it; what is missing goes back to usual. Ask for the names and prices of the piece again after it
// appearance_staff_save_outfit: { name } -> { success, id?, error?: 'invalid' | 'exists' | 'limit' | 'notSold' | 'failed' }
//   the worn clothes become an outfit this store sells; notSold: a piece of it is not sold here
// appearance_staff_delete_outfit: { id } -> { success }
```

`appearance_get_outfits` lists the outfits of the store first, with `source: 'store'`, for every player: without the ones
holding a piece the player cannot buy there. Trying one on puts its pieces into the cart; it has no price of its own.

Offer no purchase while it is on, and put the clothes from before back when it ends.
