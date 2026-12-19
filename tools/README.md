# Maintainer tools

These tools are for maintainers only and are not part of the release zip.

## Refreshing the game data for a new game build

`shared/peds.lua`, `shared/tattoos.lua` and `HAIR_DECORATIONS` in `game/constants.lua` follow the content of the game
build named in the README. After a new GTA Online update, check them against the game itself:

1. Copy `tools/illenium-dump` into a dev server's `resources` folder. Add `ensure illenium-dump` to `server.cfg` after
   `illenium-appearance`, and set `sv_enforceGameBuild` to the new build.
2. Start the server and connect with a game client of that build. About 15 s after you load in, the dump runs by itself
   (`setr illdump_auto false` turns that off); `/illdump` runs it again. It takes a minute or two and reports progress
   in chat and F8. The server writes the result to `resources/illenium-dump/output/<build>-<timestamp>.json`, or to the
   directory set with `set illdump_output "<dir>"`.
3. From the repository root, run:

   ```sh
   bun tools/gamedata/compare.ts <dump.json>
   ```

   It lists new peds, new tattoos, new hairstyles without a fade, and fades that differ from the game's barber data.
   It names hashes from DurtyFree's
   [pedOverlayCollections.json](https://github.com/DurtyFree/gta-v-data-dumps) (fetched from GitHub; pass
   `--overlays <file|url>` to use another copy) and from the names in the repository. Exit code 1 means there is
   something to review.
4. Run it again with `--write` to add the new peds and tattoos to `shared/peds.lua` and `shared/tattoos.lua`. Hair
   fades are only reported: edit `HAIR_DECORATIONS` by hand, or, for an intentional difference, add an entry with the
   reason to `KNOWN` in `compare.ts`.
5. Review the diff (labels come from the game's text, and tattoos whose names could not be resolved are listed, not
   added). Update the build in the README's game data note, run the Lua tests, and commit.

Peds that no enumeration native can find are tested by name: add new candidate names to
`tools/illenium-dump/client/peds_candidates.lua` (e.g. from the DLC's Cfx forum guide) before dumping.
