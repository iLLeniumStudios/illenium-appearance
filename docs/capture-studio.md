# Capture studio

The capture studio photographs clothing on a frozen stand-in and derives data from the frames:

- **thumbnails** that show the garment alone (inventory item icons, shop tiles), and hair and barber overlays on the head
  (barber and creator grids);
- **arm fits** for tops without GTA's forced-component data (addon packs);
- the **glove table** (`Config.GloveArms`: one arms drawable per glove style and arm shape);
- **layering**: whether a top hides the undershirt, and which undershirts clip through it.

Code: `client/thumbstudio.lua` (studio, uploads, thumbnails step), `client/studio.lua` (panel, arms / gloves / layering
steps, review), `server/thumbnails.lua` (commands, sessions, data files, panel callbacks),
`server/thumbnails/{image,manifest,upload,publish,companion,arms,capture}.js`, `shared/{thumbnails,armsdata,layering}.lua`. Settings:
`Config.Thumbnails.capture`, `Config.Thumbnails.studio`, `Config.Thumbnails.publish`, `Config.Layering`.

## Running it

`/appearancestudio` (ace `command.<Config.Thumbnails.studio.command>`) opens the staff panel:

- **Run**: scope (`all`, `missing`, a slot such as `component:11`, `male` / `female`, with an optional gender), steps
  (thumbnails, arms, gloves, layering; all by default), progress per slot, pause, resume, stop.
- **Review**: one queue of everything a step was unsure of: arm fits below `studio.armsAccept` (the suggestion is
  pre-selected on a live close-up of the shoulders; arrow keys step the arms drawable / texture, Enter accepts), glove
  drawables below `studio.glovesReviewBelow` (join the suggested style, another one, a new one, or "not a glove"), tops
  whose layering is unsure, and pieces recorded without an image (confirm "it shows nothing", or capture them again).
  Thumbnails show beside the items.
- **Results**: images, empty and not-loaded pieces per slot, enlarged and reduced images, arms / gloves / layering
  counts, the last run's summary; capture the failures again; reprocess the existing images (no new frames). With
  `Config.Thumbnails.publish.mode = "http"`: how many images are published, and **Publish images** (uploads the images
  on disk, like `/appearancethumbs publish`).

`/appearancethumbs <scope> [gender]` starts the thumbnails step alone (console or scripted use). A run's steps go in
the order thumbnails → arms → gloves → layering. The data steps' results are written to `data/autoarms.json`,
`data/glovearms.json` and `data/layering.json` (formats in `shared/armsdata.lua` and `shared/layering.lua`), merged over
the config at start and sent to every client whenever they change. Staff decisions are never replaced by a later
automatic run.

### Arms step

For every top GTA has no forced arms for (and no staff fit or config override; scope `missing`: no fit at all), three
kinds of frames at a front close-up of the shoulders (body hidden, head kept): the stand-in without top and arms, the top
without arms, and the top with every candidate arms drawable (`studio.armsCandidates`, else the bare shapes the glove
step found, else 0-15). `server/thumbnails/arms.js scoreArms` compares them (as shares of the top's area): `clip`
(pixels of the top the arms changed: skin through the fabric), `floating` (arm parts joined neither to the top nor the
head), `gaps` (backdrop inside the top's outline per row: an open top without the torso behind it) and `seam` (arm
pixels at the top's edge). score = 3 clip + 2 floating + gaps + 0.5 seam; the lowest wins. `ArmsData.Pick` gives the
confidence: how clearly the best beats the runner-up, halved at a `clip + floating` score of 0.02. Fits of addon tops
are stored with the collection of the top and of the arms and found by collection, so they survive packs shifting
drawable numbers. Auto arms (`Config.AutoArms`) uses them first.

### Gloves step

Every arms drawable is photographed alone (texture 0) against the stand-in without arms. `groupGloves`: a drawable whose
pixels are all of the skin's hue (measured on the head) is a **bare shape**; any other is a glove on the bare shape it
overlaps most (IoU ≥ 0.75). The glove is what differs from that shape; drawables are grouped into styles by the glove's
mean colour, coverage and height, at most one drawable per shape and style. Confidence: the shape's margin over the
runner-up and the distance to the style; below `glovesReviewBelow` a drawable goes to review. Generated styles are named
"Gloves N" (rename them in `data/glovearms.json`); the thumbnails of gloves are matted against their bare shape once the
table exists.

### Layering step

First, per gender, the undershirt families and the probes come from the captured undershirt images (component 8,
texture 0, so the thumbnails step must have run for undershirts): `groupUndershirts` compares the binarised mattes (all
on the slot's canvas at one scale, compared at 64 px, best over ±1 px) and puts undershirts whose silhouettes overlap
by at least `Config.Layering.familyIou` (0.85) into one family (one mesh cut, other prints); members just over the limit
go to review, one-offs belong to no family. `chooseProbes` takes the family with the fullest images (a full-coverage
tee), its plainest-coloured members, and the pair with the largest mean-colour distance: a dark and a light undershirt
(a near-white probe would vanish against light tops). Families, probes and staff decisions on family members are kept
in `data/layering.json`; `Config.Layering.families` of a gender wins when it lists any, `Config.Layering.probes` is
used only without captured undershirts.

Then per top, seeded from GTA's shop data: a top that forces an undershirt is `closed` when it forces the `none`
undershirt, else `open` with that undershirt. Every other top is photographed without undershirt and over the two
probes: where the probes differ, the undershirt shows. Below `closedBelow` of the top's area the top is `closed`; above
it `open`, and the top is tried with every undershirt of the families: one whose pixels change the top outside its
opening (the probe area grown by 2 px) by more than `clipAbove` is recorded in `clipsWith`. Results below
`Config.Layering.accept` go to review. What the wear rules do with the data: README "Clothing items".

### Safety

- The staff member's ped is never moved: it stays hidden, frozen and invincible where it stood (a vehicle it sits in is
  frozen too) and only the game's streaming focus goes to the studio (`SetFocusPosAndVel`). Frameworks save the ped's
  position, so a crash or shutdown mid-run cannot persist the studio spot. The server also keeps the spot (KVP
  `studio:origin:<character>`) while a run lasts; a character that loads at the studio spot (saved by an earlier
  version) is put back there, else at `studio.safeSpawn`, and leaves the capture bucket.
- A frame not answered within `capture.pieceTimeout` (15 s) fails as `timeout` and the run moves on; five failures in a
  row stop it. X (or the panel's stop) works during every wait.
- A resource stop mid-run gives every staff member their routing bucket back; the client restores camera, focus, ped
  and HUD.

### Post-processing

- **Head pieces** (masks, hats, glasses, ears): small regions the baseline explains (eyes and face beside a headset,
  blinks) are dropped (`removeIslands`); parts of the piece (earrings, lenses) are not skin and stay.
- **Skin key** (the same head pieces): each one is shot a second time with only the stand-in's skin and eye colour
  changed (`capture.skinKey`: skin 15, eye colour 21). Every pixel that differs between the two frames by more than
  `skinKey.threshold` (12) is face: skin around or inside the piece, eyes, mouth, the shadow of a brim. It is cut
  (`removeSkin`), so a hat no longer carries the face under it, and a "piece" that only moves the face is recorded
  without an image. The other way round, a hole in a mask where its colour matched the face (the plain difference
  misses it) stayed the same through the skin change: it is the mask and is filled. Holes that show skin (lenses) or
  the backdrop (an earring's ring) stay. It costs one extra frame per head piece. `skinKey = false` turns it off.
  Check that skin 15 looks far from `skinTone` on the server's game build.
- **Tiny pieces** (badges, pins) spanning less than `matte.minExtent` (0.4) of the canvas are enlarged to it; the
  manifest notes the scale (`s` above 1).
- **"Nothing worn"** (drawable 0 of masks, bags, chains, armour, decals) is never photographed; images earlier versions
  made of it are removed and recorded empty after every run and by the panel's reprocess (export `reprocessThumbnails`).
- **Decals** (component 10) are left out of broad scopes (`capture.skip`): jobs apply them, they are no items.
- Enlarging, the eye clean-up and the reframing need new frames: capture the slot again (`/appearancethumbs
  component:7` for chains, `component:1` for masks, ...); a scope other than `missing` overwrites.

## Prior art: fivem-greenscreener (studied, nothing copied)

[Bentix-cs/fivem-greenscreener](https://github.com/Bentix-cs/fivem-greenscreener) is GPL-3.0 and its images are
licence-restricted: ideas only, no code and no streamed assets. What it does (read from `client.js`, `config.json`,
`fxmanifest.lua`, `stream/`):

- **Body:** the player's own ped becomes `mp_m/f_freemode_01`; `SetPedDefaultComponentVariation`, then drawable `-1`
  for hair (2), arms/torso (3), legs (4), shoes (6), undershirt (8) and top (11), and the "nothing" drawable `0` for mask
  (1), bag (5), accessories (7) and armour (9); props cleared. A component at `-1` renders no mesh, so the body skin
  disappears; only the head stays.
- **Head:** it streams replacement models `mp_m_freemode_01^head_000_r.ydd` / `mp_f_freemode_01^head_000_r.ydd` and
  sets component 0 to drawable 0 texture 1. Replacing `head_000` changes that head for every player on the server, which
  is why the resource is "for development only".
- **Backdrop:** a streamed green-screen model (`jim_g_green_screen_v1.ydr/.ytyp/.ymap`) placed at the airport, plus
  edited airport ymaps (`hei_ap1_*`) that clear the area; the resource is a map (`this_is_a_map`).
- **Framing:** one camera per slot: 1.2 m in front of the ped along its forward vector at `z + zPos`, looking at the same
  height, with a per-slot FOV, and the ped rotated per slot (e.g. 155° for tops, 120° for masks, 237.5° for ears).
- **Light:** `EXTRASUNNY`, clock fixed at 18:00 and slowed (`NetworkOverrideClockMillisecondsPerGameMinute`), weather
  sync resources must be stopped; `ClearPedTasksImmediately` every frame to stop idle motion.
- **Keying:** the server takes the shot (`requestClientScreenshot`), makes pixels with `g > r + b` transparent and crops
  to the visible box (no canvas, no scale consistency).

## Our design

### (a) Difference matting (implemented)

Per slot (and per arms drawable, see below) the client sends a **baseline** frame: same stand-in, pose, camera, light,
without the piece. Then one frame per piece. The server keeps the pixels whose largest channel difference to the
baseline exceeds `matte.threshold`, removes specks and halos narrower than `matte.open` px (opening), feathers the edge
by `matte.feather` px inward, and places the piece centred on the slot's canvas (`canvas`: share of the frame's shorter
side; the same for every piece of a slot, so small and large pieces keep their real scale; a piece larger than the
canvas grows it). Baselines are cached per session (as PNG, the last four decoded), so a slot costs one extra screenshot.
The camera of a slot is computed once and reused, so baseline and pieces are pixel-aligned, and the clock is nearly
stopped so the light does not drift.

**Front views.** The first capture showed the back of every garment: the camera stood on the side of the entity's
forward vector, which is not where the stand-in's chest faced. The camera now takes the front from the skeleton (the
clavicles, left to right, turned a quarter), so it faces the chest whatever the entity heading or the pose animation's
root does; each slot's `angle` turns it from there. Front for masks, arms and gloves, legs, shoes (slightly turned),
chains, undershirts, armour, decals, tops, glasses; bags and parachutes (5) from behind, where the bag is; hair and
hats slightly turned; ears and wrists from the side.

**A still stand-in.** Head and neck remnants came from frames that differed outside the garment. The stand-in now holds a
pose frozen at one moment (`capture.pose`, default the game's `mp_sleep` / `bind_pose_180` arms-out pose at time 0 with
animation speed 0) instead of having its tasks cleared every frame, with head, arm, leg and torso IK, ambient, gesture
and viseme animations off, a neutral facial idle and no reactions. If something stops the pose, the draw thread starts
it again at the same moment and every baseline is taken again. A slot's baseline is also taken again every
`capture.rebaselineEvery` pieces (40) to absorb any drift left.

**Remnant clean-up** (pieces worn below the head: components 3-11). Garment models carry some neck skin of their own and
cast shadows on the head, so a little of the neck stays in the matte even with a still ped. Every such frame carries
the neck's height on screen (`neck`, from the neck bone); above that line the server drops matte pixels the baseline
explains: the colour of a baseline pixel up to 3 px away (within 40), or the skin's hue (measured on the baseline's head)
at 0.35-1.6 times its brightness. Then every matte region lying entirely above the line, not joined to the piece below,
is dropped (eyes, ears, specks). Hoods and high collars stay: they are joined to the piece. A skin-coloured collar above
the neck line can lose pixels; the optional empty-head asset below avoids the clean-up's guesswork altogether.

**Empty pieces.** A piece whose matte covers at most `matte.minArea` (0.2 %) of its slot's canvas shows nothing: the
server answers `retry: "empty"`, the client shoots it once more after waiting up to 10 s for it to stream in and 1 s
to settle, and if it is still empty the server records it without an image: `x["<texture>"] = "empty"` when the
client saw it streamed in and valid (`HasPedPreloadVariationDataFinished`, `IsPedComponentVariationValid`, the drawable
worn), `"not_loaded"` otherwise. An image of it from an earlier run is deleted. The UI shows the number for these;
`missing` runs skip `empty` pieces and try `not_loaded` ones again. Both the client (F8) and the server console print the
list at the end of the run for review (male top 15 is the bare torso: `empty` is right for it).

**Pieces that leave the frame.** A piece whose matte reaches within 2 px of the frame's border (long coats at the
bottom) is answered `retry: "edge"`: the client shoots it again with the camera `reframe.factor` (1.35) times farther
away, with its own baseline (key suffix `:z<step>`), up to `reframe.steps` (3) times; at the last step it is kept as it
is. The canvas shrinks by the same factor, so a piece that fits keeps the slot's standard scale; one bigger than the
canvas grows it and the manifest notes its scale (`s`, below 1). Tops are framed for knee-length coats with a hood by
default (`CAMERAS[11]`: 0.22 m below the chest, 1.95 m away, canvas 0.85), so only longer pieces need a second shot.

What matting alone cannot do: where the garment is open (jacket fronts, sleeve ends, the inside of a hat) the body
behind it is the same in both frames and is cut away, leaving holes; garments the colour of the skin lose those parts.

### (b) Minimal ped (implemented without assets; head asset optional)

`capture.body = "hidden"` (default) dresses the stand-in like greenscreener does, with our own natives only: components
3, 4, 6, 8, 11 and hair at `-1`, mask, bag, chain, armour and decal at their empty drawable 0, props cleared. Only the
head remains. The backdrop is drawn with `DrawPoly` every frame (no streamed map, no prop): an unlit quad 2.5 m behind
the slot's target, always facing the camera, plus a fill light; the studio floats over the sea at 900 m in a private
routing bucket. A spawned prop is not needed and would be lit and shadowed by the game, which is worse for matting.

`capture.body = "skin"` keeps a light-skinned body (`capture.skinTone`, head blend skin of the stand-in) instead; use it
if a pack's garments need the body to deform correctly.

Arms: tops get no arms by default (`topArms = "none"`, the sleeve insides show); `"forced"` puts the game's arms for the
top in both frames. Gloves (component 3 drawables) are matted against the bare arms of their style from
`Config.GloveArms`, so only the glove remains; without a style entry the whole arm is kept.

### (c) Combination (what runs by default)

Minimal ped + difference matting: the body is gone, so the garment's inside shows instead of skin (no holes), and the
matte removes what the minimal ped leaves (the head, backdrop seams, shadows on the head). With the optional empty-head
asset below, nothing of the ped is left and hats and masks keep their inside behind the head too.

### Hair and overlays (implemented)

Hair styles (component 2) and the barber overlays (beard, eyebrows, makeup, blush, lipstick, chest hair) only make sense
on a head: they are photographed on the light-skinned stand-in, head- or chest-framed, keyed on the backdrop colour and
trimmed. The manifest marks them `k = "ped"`; garments are `k = "garment"`. Only garments become item images.

## Uploads (HTTP, not the game connection)

Full-screen PNG frames (5-15 MB at 3840x1600) are far too large for latent net events: sending them that way overflowed
the client's latent event buffer and kicked the admin. Frames therefore go over HTTP:

- `/appearancethumbs` makes `server/thumbnails/capture.js` open a **run**: a random 128-bit token bound to the admin's
  server id, the run's **plan** (genders and slots of the scope, the same plan the client follows) and limits. The run
  expires 15 minutes after its last upload or 12 hours after it started, and ends when the client finishes, cancels or
  leaves; a new run of the same admin replaces the old one.
- The client calls screenshot-basic's `requestScreenshotUpload(url, "file", { encoding = "png" }, cb)`. The URL is
  `Config.Thumbnails.capture.uploadUrl` or `http://<GetCurrentServerEndpoint()>/illenium-appearance/thumbs/upload`
  (screenshot-basic's own server uploads use the same endpoint), with the token and the frame's fields in the query:
  `token, mode (baseline | garment | ped), baselineKey, gender, kind, id, drawable, texture, canvas, collection, localIndex`
  (`Thumbnails.UploadUrl` in `shared/thumbnails.lua`).
- The handler (`SetHttpHandler`, checks in `server/thumbnails/upload.js`) answers `403` without a valid token or for a
  frame outside the plan, `400` for malformed fields, `413` above `capture.maxUploadMB` (declared length and body),
  `415` unless the body (multipart field `file` or raw) starts with PNG / JPEG / WebP magic bytes (only PNG is
  processed), `409` for a piece already written in the run or a garment without its baseline, `429` past
  `maxPerSession`. Answers are JSON `{ ok, error? }` with CORS headers for the NUI page.
- Back-pressure: at most `capture.uploadsInFlight` (default 2) uploads at once; the client waits a few frames after each
  request so screenshot-basic has grabbed the frame before the scene changes. A baseline is awaited before its pieces
  (one retry, then the run stops); a failed piece is retried once at the end of its slot; five failures in a row stop the
  run with a message naming the error (an upload that never answers times out after 60 s: screenshot-basic does not call
  back when the request itself fails). Nothing is ever kicked.
- Reachability: the admin's PC must reach the server's HTTP port (the game port). On a LAN or localhost dev server that
  is given. Behind a proxy (or when the NUI page refuses plain `http://` as mixed content), set `uploadUrl` to an HTTPS
  address that reaches the same handler, e.g. the server's cfx.re URL `https://<web_baseUrl>/illenium-appearance/thumbs/upload`.

## Manifest (version 2)

`thumbnails/manifest.json`: `items[gender][kind][id][drawable] = { t = textures, k = "garment" | "ped", c, l, s, m, x }`,
kinds `component`, `prop`, `overlay` (id = overlay index, drawable = style). `s`: the image's scale against its slot's
standard (absent = 1; below 1: a bigger canvas, long coats; above 1: enlarged, tiny pieces); `m`: the main colour of each garment
image, `{ "<texture>": "rrggbb" }` (the menu's colour dots and filter; `appearancethumbs colours` measures images captured
before); `x`: textures without an
image, `{ "<texture>": "empty" | "not_loaded" | "confirmed" }` (confirmed: staff checked it shows nothing). Version 1
manifests (on-ped chroma shots) are ignored: run `/appearancethumbs all` once.

Re-running a scope overwrites its images: every scope but `missing` captures every piece again (an optional second
argument limits a slot scope to one gender), e.g. `/appearancethumbs component:11 male` for the male tops.

## Serving the images

`thumbnails/` is the studio's server-side working folder: illenium-appearance's `fxmanifest.lua` has no `files` entry
for it, so players never download it on join. Clients get images in two opt-in ways (both may be on; a published URL wins):

- **Media host** (`Config.Thumbnails.publish` mode `http`, below): the server sends each player the published URLs and
  the capture manifest (`thumbnails/manifest.json` as text) in one latent event.
- **Companion resource** `illenium-appearance-thumbnails` (`Thumbnails.COMPANION`): `appearancethumbs companion` in the
  server console (`server/thumbnails/companion.js`) writes that folder next to this resource: every image the manifest
  lists that is on disk, a `manifest.json` of those, and an `fxmanifest.lua` with only
  `files { "manifest.json", "<gender>/**/*" }` (only genders that have images, so no pattern is empty). It replaces an
  earlier export, refuses a folder it did not write, and only reads `thumbnails/`. Then `refresh` and `ensure` /
  `restart` it. While it is started clients read its `manifest.json` and load
  `https://cfx-nui-illenium-appearance-thumbnails/<gender>/<kind>/<id>/<drawable>_<texture>.png`; the studio's review
  list loads its images from it too.

Neither: feature `thumbnailApi` is off, the client prints one hint and the UI starts in numbers mode. A `missing` run
asks the server which pieces of each slot are captured (`illenium-appearance:server:capturedSlot`).

## Item images (implemented)

With `Config.ClothingItems.itemImages` (default on) every clothing item the server creates (bought, taken off, stolen,
returned, unpacked) carries `metadata.imageurl`: the published URL, else
`"nui://illenium-appearance-thumbnails/<gender>/<kind>/<id>/<drawable>_<texture>.png"` while the companion resource is
started, when a garment image of that piece was in the manifest at resource start (texture 0's image when the texture has none; addon pieces
matched by collection). Outfit items show their top. Without an image the field is absent and the inventory shows the
item's own icon.

ox_inventory (checked against communityox/ox_inventory):

- The UI shows `metadata.imageurl` as is, before `metadata.image` (which is a file name inside ox_inventory's image path).
  We use `imageurl`.
- When the convar `inventory:webhook` is set, ox_inventory validates `imageurl` on item creation and update
  (`Utils.IsValidImageUrl`): `nui://<resource>/...` is accepted when the resource is started and the extension is
  png / apng / webp; `https://` URLs only for hosts in its `validhosts`. Our `nui://illenium-appearance-thumbnails/...png` URLs pass
  without configuration. Without the webhook convar nothing is validated.
- Items that existed before (no `imageurl`) do not stack with new identical pieces (metadata differs).
- Our fork (iLLeniumRP/ox_inventory): keep `imageurl` rendering and the `nui://` branch of the validation as upstream.
  If the fork's UI restricts image sources (CSP or an allowlist), it must allow `nui://illenium-appearance-thumbnails/`.

## Publishing to a media host

`Config.Thumbnails.publish` (`server/thumbnails/publish.js`, `shared/thumbnails.lua` `PublishTarget` / `PackUrls`).
`mode = "resource"` (default): nothing is uploaded; images reach players only through the companion resource. `mode = "http"`:

- **Target**: `preset` (`darkroom`, `fivemanage`, or false) fills every field the config leaves nil, then the defaults:
  `url`, `method` (`POST`), `authHeader` (`Authorization`), `authPrefix` (`Bearer ` for Darkroom, empty for Fivemanage),
  `authConvar` (`illenium-appearance:thumbnailsKey`; false: no key), `fileField` (`file`), `fileName`
  (`{drawable}_{texture}.png`), `fields` (both presets: `path = "clothing/{gender}/{kind}/{id}"`,
  `filename = "{drawable}_{texture}.png"`), `responseUrl` (`url` for Darkroom, `data.url` for Fivemanage). An incomplete
  target is reported at start and nothing is published.
- **Convars**: `illenium-appearance:thumbnailsPublish` (mode), `illenium-appearance:thumbnailsPreset` and
  `illenium-appearance:thumbnailsUrl`, when set (non-empty, server.cfg `set`), override the config's `mode`, `preset`
  and `url` (`Thumbnails.PublishConfig`), read once at resource start. The server logs the effective mode, host and
  preset once, naming the fields convars set; the default mode without convars logs nothing. Clients always ask for
  the URLs (they cannot see server convars) and get an answer only in mode `http`.
- **Key**: read by the server from the convar when a batch starts; it is sent only in the auth header to `url` and never
  logged, sent to clients or written to a file. Set it with `set` in server.cfg (`setr` / `sets` would replicate it).
- **When**: every image a capture run writes is queued for upload as soon as it is processed (the run does not wait for
  it); `/appearancethumbs publish` (console, or players with the command ace) and the studio's Results action (staff)
  queue every image of `thumbnails/manifest.json` found on disk. One such batch at a time.
- **Uploads**: `concurrency` (4, 1-8) at once, each with a `timeout` (30 s). A 5xx, 408, 429, timeout or network error
  is retried `retries` (3) times after 1 s, 2 s, 4 s, … (30 s at most); other statuses, an answer that is not JSON or has
  no http(s) URL at `responseUrl` fail at once. A failed image falls back to the companion resource or its number.
- **`data/thumbnails.json`** (version 1): `{ target = upload url, updated, items[gender][kind][id]["<drawable>_<texture>"]
  = { url, hash } }`, hash = SHA-256 of the PNG. An image whose hash is recorded is not uploaded again; another `url`
  (moving hosts) drops every hash, so the next batch uploads everything again (the old URLs serve until replaced). A
  piece captured again while its upload runs records only its newest image. A piece recorded empty (and the "nothing
  worn" images reprocessing removes) loses its entry; the host keeps the file.
- **`keepLocal = false`**: an image is deleted from `thumbnails/` once its upload is confirmed (or found unchanged).
  Undershirt images (component 8, texture 0) stay: the layering step analyses them from disk. UIs without the thumbnail
  API (URL template only), a switch back to `mode = "resource"` and `appearancethumbs companion` need the local copies.
- **Clients**: each player asks once (`illenium-appearance:server:thumbnailUrls`) and gets the URLs as one latent event,
  packed (`Thumbnails.PackUrls`: the prefix and suffix every URL shares are sent once) with the manifest text; after
  every batch that published something all players get the new set. `client.getThumbnailUrl` (grid pages, single pieces, the preload list) returns
  the published URL of the image it picked, else the companion's `https://cfx-nui-illenium-appearance-thumbnails/...`
  URL while it is started, else nothing (the number). The studio's review list carries `imageUrl` beside `image`.
- **Item images**: `metadata.imageurl` is the published URL when there is one (read again after every batch), else the
  companion's `nui://` URL while it is started. ox_inventory with `inventory:webhook` validates `https://` URLs against its `validhosts`.
- **Log**: the server console names who started a batch (name, server id, license; or the console), the host, and when
  it ends how many images were uploaded, unchanged, failed and missing on disk, plus one line per failed image. The
  staff member who started it is notified.

## Assets we would make (not needed for the defaults)

1. **Empty head drawable as an add-on collection** (hides the head without replacing anyone's real head):
   - A clothing add-on resource, e.g. `illenium_capture_assets`, streaming for each freemode model a collection
     `illenium_capture` that adds one component-0 (head) drawable:
     `mp_m_freemode_01_illenium_capture^head_000_u.ydd` (+ `.ytd` with a 4x4 transparent texture) and
     `mp_m_freemode_01_illenium_capture.ymt` (ped variation metadata declaring 1 head drawable, 1 texture), the same for
     `mp_f_freemode_01`, plus the `creaturemetadata` / `shop_ped_apparel` meta files the packaging tool writes.
   - The drawable: in CodeWalker (or Blender with Sollumz), open `mp_m_freemode_01^head_000_r.ydd` from the game files,
     delete every geometry of the model except one triangle, shrink that triangle to 0.001 m at the neck bone, keep the
     skeleton binding, save as `head_000_u.ydd`; build the collection with a clothing pack tool (e.g. Durty Cloth Tool:
     new add-on project, freemode male / female, add as head, export as FiveM resource). Do not ship any game file.
   - Set `Config.Thumbnails.capture.headCollection = "illenium_capture"`; the studio switches the head to that collection's
     drawable 0 (`GetPedDrawableGlobalIndexFromCollection`) when it is streamed and leaves the normal head otherwise.
   - Only the admin who captures needs it: stream it from a resource started on the dev server only.
2. **Nothing else:** the backdrop is drawn (`DrawPoly`), the body hidden with `-1` drawables.

## Needs an in-game comparison

Capture the same slots three ways and compare the item icons: `body = "hidden"` (default), `body = "skin"` +
`topArms = "forced"`, and with the head asset. Check in particular:

- whether `-1` hides every body part on the current game build (greenscreener relies on it) and how tops, legs and shoes
  look without the body (open jackets, short sleeves, shoes from the side);
- matte settings (`threshold`, `open`, `feather`) at the garment edges and on dark garments;
- that the camera now shows the front (clavicle-based facing) and that the frozen `capture.pose` holds the ped still
  (`mp_sleep` / `bind_pose_180`: whether its arms-out pose suits tops; another pose can be set in the config);
- the remnant clean-up on skin-coloured collars and the neck line (`neck`, from bone 39317) for tops, bags, legs;
- that male tops 445-449, 452, 453 come out as images (they were stubs: probably not streamed in) or are listed as
  `empty` / `not_loaded` in the run summary; that long coats (204, 187, 303, 212, 189, 185, 461) are re-shot whole;
- the per-slot cameras and canvases (`CAMERAS` in `client/thumbstudio.lua`) for every slot, hair and overlays;
- gloves with and without `Config.GloveArms` entries; watches and bracelets without arms;
- speed: one baseline per slot, then one screenshot per piece (screenshot-basic and the upload dominate).
- uploads: that the NUI page posts to the server's `http://` endpoint (no CORS or mixed-content block) and that
  `CAPTURE_FRAMES` (3 frames) is enough for screenshot-basic to grab the frame before the next piece is put on.
- that the stand-in renders and streams its clothes with only the streaming focus at the studio (the player ped stays
  far away), and that a character saved at the studio spot is put back on load;
- arms step: the shoulder close-up (`ARMS_VIEW` in `client/studio.lua`), the candidate list (0-15 may not be the bare
  arms of every build), and whether the chosen fits match what players expect on addon tops;
- gloves step: whether the bare-shape test (skin hue) holds for every bare arms drawable and how many drawables land
  in review;
- layering: the generated families (`familyIou`: one cut per family, prints together) and probes (logged in
  `data/layering.json` with their colours), `closedBelow` / `clipAbove`; in play, that a closed top hides the
  undershirt, taking the top off brings it back, and saves keep it;
- head pieces after a slot re-run: no floating eyes beside headsets, earrings kept; chains' badges and pins enlarged.
