// Compares an illenium-dump game data dump (tools/illenium-dump) with shared/peds.lua, shared/tattoos.lua and the
// HAIR_DECORATIONS of game/constants.lua, and with --write adds the new peds and tattoos to the shared/ files.
// Hair fades are report-only. Run from the repository root:
//   bun tools/gamedata/compare.ts <dump.json> [--overlays <pedOverlayCollections.json|url>] [--write]
// Exit code 1: differences that need review (new peds/tattoos without --write, unknown fade differences, new hair
// drawables, new tattoos whose names could not be resolved). Exit code 2: usage or input errors.
import { readFileSync, writeFileSync } from "node:fs";

const DEFAULT_OVERLAYS =
    "https://raw.githubusercontent.com/DurtyFree/gta-v-data-dumps/master/pedOverlayCollections.json";
const PEDS_FILE = "shared/peds.lua";
const TATTOOS_FILE = "shared/tattoos.lua";
const CONSTANTS_FILE = "game/constants.lua";

// ePedDecorationZone of GET_PED_DECORATION_ZONE_FROM_HASHES -> Config.Tattoos zone
const ZONES = ["ZONE_TORSO", "ZONE_HEAD", "ZONE_LEFT_ARM", "ZONE_RIGHT_ARM", "ZONE_LEFT_LEG", "ZONE_RIGHT_LEG"];
// Tattoo shop update groups that are not tattoos: T-shirt prints/decals, rank badges, hair fades (ZONE_HAIR is
// derived from HAIR_DECORATIONS and the barber, not from the tattoo shop)
const SKIPPED_UPDATE_GROUPS = ["torsoDecal", "rank", "hairOverlay"];
// Crew emblem tattoos draw the player's crew emblem, which a FiveM server has no use for
const SKIPPED_OVERLAY = /_Crew_Tat_/i;

type Gender = "male" | "female";

// HAIR_DECORATIONS entries that intentionally differ from the fade the game's barber item forces (type 10 forced
// component): `ours` is our overlay, `game` the overlay the game names (name, or hash when no name is known). A
// difference only counts as known while both still match.
const PER_COLOUR = "the game names the old per-colour FM_* overlay; we use the tintable NG* fade";
const MISSING = "the game names an overlay missing from the game's overlay files; we use the closest existing fade";
const KNOWN: Record<string, { ours: string; game: string | number; reason: string }> = {
    "male:18": { ours: "NGBus_M_Hair_000", game: "FM_Bus_M_Hair_000_a", reason: PER_COLOUR },
    "male:19": { ours: "NGBus_M_Hair_001", game: "FM_Bus_M_Hair_001_a", reason: PER_COLOUR },
    "male:20": { ours: "NGHip_M_Hair_000", game: "FM_Hip_M_Hair_000_a", reason: PER_COLOUR },
    "male:21": { ours: "NGHip_M_Hair_001", game: "FM_Hip_M_Hair_001_a", reason: PER_COLOUR },
    "male:54": { ours: "NGBus_M_Hair_000", game: "FM_Bus_M_Hair_000_a", reason: PER_COLOUR },
    "male:55": { ours: "NGBus_M_Hair_001", game: "FM_Bus_M_Hair_001_a", reason: PER_COLOUR },
    "male:56": { ours: "NGHip_M_Hair_000", game: "FM_Hip_M_Hair_000_a", reason: PER_COLOUR },
    "male:57": { ours: "NGHip_M_Hair_001", game: "FM_Hip_M_Hair_001_a", reason: PER_COLOUR },
    "female:17": { ours: "NGBea_F_Hair_001", game: "FM_F_Hair_017_a", reason: PER_COLOUR },
    "female:19": { ours: "NGBus_F_Hair_000", game: "FM_Bus_F_Hair_b", reason: PER_COLOUR },
    "female:20": { ours: "NGBus_F_Hair_001", game: "FM_F_Hair_020_a", reason: PER_COLOUR },
    "female:22": { ours: "NGHip_F_Hair_000", game: "FM_Hip_F_Hair_000_a", reason: PER_COLOUR },
    "female:54": { ours: "NGBea_F_Hair_001", game: "FM_F_Hair_017_a", reason: PER_COLOUR },
    "female:56": { ours: "NGBus_F_Hair_000", game: "FM_Bus_F_Hair_b", reason: PER_COLOUR },
    "female:57": { ours: "NGBus_F_Hair_001", game: "FM_F_Hair_020_a", reason: PER_COLOUR },
    "female:60": { ours: "NGHip_F_Hair_000", game: "FM_Hip_F_Hair_000_a", reason: PER_COLOUR },
    "female:21": { ours: "NGHip_F_Hair_001", game: 1849449579, reason: MISSING },
    "female:59": { ours: "NGHip_F_Hair_001", game: 1849449579, reason: MISSING },
    "female:79": { ours: "MP_Tuner_Hair_000_F", game: "MP_Tuner_Hair_001_F", reason: MISSING },
    "female:80": { ours: "MP_Security_Hair_000_F", game: "MP_Security_Hair_001_F", reason: MISSING },
};

// --- dump format (tools/illenium-dump) ---
interface TattooItem {
    collection: number;
    preset: number;
    updateGroup: number;
    zone: number;
    label: string;
    labelText?: string;
    collectionName?: string;
    presetName?: string;
    updateGroupName?: string;
}
interface Forced {
    type: number;
    nameHash: number;
    name?: string;
}
interface HairDrawable {
    drawable: number;
    collection: string;
    shop?: { labelText?: string; label?: string; forcedComponents: Forced[] };
}
interface Dump {
    meta: { gameBuild: number };
    tattoos: { gender: Gender; items: TattooItem[] }[];
    freemode: { gender: Gender; hair: HairDrawable[] }[];
    peds: { tested: number; found: { name: string }[] };
}

/** GET_HASH_KEY: Jenkins one-at-a-time over the lower-cased string */
function joaat(text: string): number {
    let hash = 0;
    for (const byte of new TextEncoder().encode(text.toLowerCase())) {
        hash = (hash + byte) >>> 0;
        hash = (hash + (hash << 10)) >>> 0;
        hash = (hash ^ (hash >>> 6)) >>> 0;
    }
    hash = (hash + (hash << 3)) >>> 0;
    hash = (hash ^ (hash >>> 11)) >>> 0;
    return (hash + (hash << 15)) >>> 0;
}

function usage(message: string): never {
    console.error(`${message}\nusage: bun tools/gamedata/compare.ts <dump.json> [--overlays <file|url>] [--write]`);
    process.exit(2);
}

function parseArgs() {
    const args = process.argv.slice(2);
    let dump: string | undefined;
    let overlays = DEFAULT_OVERLAYS;
    let write = false;
    for (let i = 0; i < args.length; i++) {
        if (args[i] === "--write") write = true;
        else if (args[i] === "--overlays") overlays = args[++i] ?? usage("--overlays needs a file or url");
        else if (args[i].startsWith("--")) usage(`unknown option ${args[i]}`);
        else if (dump) usage(`unexpected argument ${args[i]}`);
        else dump = args[i];
    }
    return { dump: dump ?? usage("missing dump file"), overlays, write };
}

async function loadOverlays(source: string): Promise<any[]> {
    if (/^https?:\/\//.test(source)) {
        const response = await fetch(source);
        if (!response.ok) usage(`fetching ${source}: HTTP ${response.status}`);
        return response.json();
    }
    return JSON.parse(readFileSync(source, "utf8"));
}

// --- repository files ---
interface TattooEntry {
    name: string;
    hashMale: string;
    hashFemale: string;
    zone: string;
    collection: string;
}

function parseTattoos(source: string): TattooEntry[] {
    const entry =
        /\{\s*name = "((?:[^"\\]|\\.)*)",\s*label = "(?:[^"\\]|\\.)*",\s*hashMale = "([^"]*)",\s*hashFemale = "([^"]*)",\s*zone = "([^"]*)",\s*collection = "([^"]*)"\s*\}/g;
    return [...source.matchAll(entry)].map((m) => ({
        name: m[1],
        hashMale: m[2],
        hashFemale: m[3],
        zone: m[4],
        collection: m[5],
    }));
}

function parseHairDecorations(source: string): Record<Gender, Map<number, [string, string]>> {
    const block = source.match(/constants\.HAIR_DECORATIONS = \{([\s\S]*?)\n\}/);
    if (!block) usage(`${CONSTANTS_FILE}: HAIR_DECORATIONS not found`);
    const result = { male: new Map(), female: new Map() } as Record<Gender, Map<number, [string, string]>>;
    for (const gender of ["male", "female"] as Gender[]) {
        const genderBlock = block[1].match(new RegExp(`${gender} = \\{([\\s\\S]*?)\\n    \\}`));
        if (!genderBlock) usage(`${CONSTANTS_FILE}: HAIR_DECORATIONS.${gender} not found`);
        for (const m of genderBlock[1].matchAll(/\[(\d+)\] = \{ `([^`]+)`, `([^`]+)` \}/g)) {
            result[gender].set(Number(m[1]), [m[2], m[3]]);
        }
    }
    return result;
}

function parsePeds(source: string): string[] {
    return [...source.matchAll(/^\s+"([a-z0-9_]+)",?$/gm)].map((m) => m[1]);
}

const luaString = (text: string) => JSON.stringify(text).replace(/\\u([0-9a-f]{4})/g, (_, hex) =>
    String.fromCodePoint(parseInt(hex, 16)));

// --- main ---
const { dump: dumpPath, overlays: overlaysSource, write } = parseArgs();
const dump: Dump = JSON.parse(readFileSync(dumpPath, "utf8"));
// Checkouts may use CRLF (core.autocrlf): work on LF text and write files back with their own line endings
const readLua = (file: string) => readFileSync(file, "utf8").replace(/\r\n/g, "\n");
function writeLua(file: string, text: string) {
    const eol = readFileSync(file, "utf8").includes("\r\n") ? "\r\n" : "\n";
    writeFileSync(file, text.replace(/\n/g, eol));
}
const pedsSource = readLua(PEDS_FILE);
const tattoosSource = readLua(TATTOOS_FILE);
const constantsSource = readLua(CONSTANTS_FILE);
const tattoos = parseTattoos(tattoosSource);
const fades = parseHairDecorations(constantsSource);
const peds = parsePeds(pedsSource);

// hash -> name: the names in the repository (first, so new entries keep the spelling already used, e.g.
// mpairraces_overlays), DurtyFree's overlay dump and the names the dump resolved
const names = new Map<number, string>();
const addName = (name: string | undefined) => {
    if (name && !names.has(joaat(name))) names.set(joaat(name), name);
};
for (const tattoo of tattoos) [tattoo.collection, tattoo.hashMale, tattoo.hashFemale].forEach(addName);
for (const gender of ["male", "female"] as Gender[]) for (const [collection, overlay] of fades[gender].values()) {
    addName(collection);
    addName(overlay);
}
for (const collection of await loadOverlays(overlaysSource)) {
    addName(collection.CollectionName);
    for (const overlay of collection.Overlays) {
        addName(overlay.OverlayName);
        addName(overlay.UpdateGroup);
    }
}
for (const character of dump.tattoos) for (const item of character.items) {
    [item.collectionName, item.presetName, item.updateGroupName].forEach(addName);
}
for (const ped of dump.freemode) for (const hair of ped.hair) for (const forced of hair.shop?.forcedComponents ?? []) {
    addName(forced.name);
}
for (const known of Object.values(KNOWN)) if (typeof known.game === "string") addName(known.game);

let review = 0; // differences that make the exit code 1
const lines: string[] = [];
const section = (title: string, items: string[]) => {
    lines.push(`\n${title}: ${items.length}`);
    for (const item of items) lines.push(`  ${item}`);
};

// Peds
const pedSet = new Set(peds);
const foundPeds = dump.peds.found.map((ped) => ped.name.toLowerCase());
const foundSet = new Set(foundPeds);
const newPeds = foundPeds.filter((name) => !pedSet.has(name) && !name.startsWith("slod_")).sort();
const missingPeds = peds.filter((name) => !foundSet.has(name));

// Tattoos: shop items (both genders) without a Config.Tattoos entry
const listed = new Set<string>();
for (const tattoo of tattoos) for (const hash of [tattoo.hashMale, tattoo.hashFemale]) {
    if (hash) listed.add(`${joaat(tattoo.collection)}:${joaat(hash)}`);
}
const skippedGroups = new Set(SKIPPED_UPDATE_GROUPS.map(joaat));
interface NewTattoo {
    name: string;
    label: string;
    hashMale: string;
    hashFemale: string;
    zone: string;
    collection: string;
}
const newTattoos = new Map<string, NewTattoo>();
const unresolvedTattoos: string[] = [];
const outsideZones: string[] = [];
for (const character of dump.tattoos) {
    for (const item of character.items) {
        if (item.preset === 0 || skippedGroups.has(item.updateGroup)) continue;
        if (listed.has(`${item.collection}:${item.preset}`)) continue;
        const collection = names.get(item.collection);
        const overlay = names.get(item.preset);
        if (overlay && SKIPPED_OVERLAY.test(overlay)) continue;
        const where = `${character.gender} ${item.label || "(no label)"} ${collection ?? item.collection}/${overlay ?? item.preset}`;
        if (!collection || !overlay) {
            unresolvedTattoos.push(where);
            continue;
        }
        const zone = ZONES[item.zone];
        if (!zone) {
            outsideZones.push(`${where} (zone ${item.zone})`);
            continue;
        }
        const key = `${item.collection}:${item.label || item.preset}:${zone}`;
        const entry = newTattoos.get(key) ?? {
            name: item.label || overlay,
            label: item.labelText ?? item.label ?? overlay,
            hashMale: "",
            hashFemale: "",
            zone,
            collection,
        };
        if (character.gender === "male") entry.hashMale = overlay;
        else entry.hashFemale = overlay;
        newTattoos.set(key, entry);
    }
}

// Hair fades: HAIR_DECORATIONS against the barber item's forced fade overlay (forced component type 10)
const unknownFades: string[] = [];
const newHair: string[] = [];
const staleKnown: string[] = [];
let knownFades = 0;
let unchecked = 0;
let matching = 0;
for (const ped of dump.freemode) {
    const table = fades[ped.gender];
    const lastMapped = Math.max(...table.keys());
    for (const hair of ped.hair) {
        const key = `${ped.gender}:${hair.drawable}`;
        const fade = hair.shop?.forcedComponents.find((forced) => forced.type === 10);
        const entry = table.get(hair.drawable);
        const label = hair.shop?.labelText ?? hair.collection;
        if (!entry) {
            if (hair.drawable > lastMapped || fade) {
                newHair.push(`${key} ${label} (${hair.collection}), game fade: ${fade ? (names.get(fade.nameHash) ?? fade.nameHash) : "none"}`);
            }
            continue;
        }
        if (!fade) {
            unchecked++;
            continue;
        }
        if (joaat(entry[1]) === fade.nameHash) {
            matching++;
            if (KNOWN[key]) staleKnown.push(`${key} now matches the game (${entry[1]})`);
            continue;
        }
        const known = KNOWN[key];
        const game = known && (typeof known.game === "number" ? known.game : joaat(known.game));
        if (game === fade.nameHash && joaat(known.ours) === joaat(entry[1])) {
            knownFades++;
            continue;
        }
        unknownFades.push(`${key} ${label}: ours ${entry[0]}/${entry[1]}, game ${names.get(fade.nameHash) ?? fade.nameHash}${
            known ? " (its KNOWN entry no longer matches)" : ""}`);
    }
}

// --write: peds into the first (ungated) peds list in sorted position, tattoos at the end of their zone
function insertPeds(source: string, add: string[]): string {
    const start = source.indexOf("peds = {");
    const end = source.indexOf("\n            }", start);
    const block = source.slice(start, end);
    const existing = parsePeds(block);
    let result = block;
    for (const name of add) {
        const before = existing.filter((other) => other > name).sort()[0];
        const line = `                "${name}",\n`;
        result = before
            ? result.replace(`                "${before}",`, `${line}                "${before}",`)
            : `${result}\n${line.trimEnd()}`;
        existing.push(name);
    }
    return source.slice(0, start) + result + source.slice(end);
}

function insertTattoos(source: string, add: NewTattoo[]): string {
    for (const zone of ZONES) {
        const entries = add.filter((entry) => entry.zone === zone);
        if (entries.length === 0) continue;
        const start = source.indexOf(`\n    ${zone} = {`);
        if (start < 0) usage(`${TATTOOS_FILE}: ${zone} not found`);
        const end = source.indexOf("\n    }", start);
        const text = entries
            .map((entry) =>
                [
                    "        {",
                    `            name = ${luaString(entry.name)},`,
                    `            label = ${luaString(entry.label)},`,
                    `            hashMale = ${luaString(entry.hashMale)},`,
                    `            hashFemale = ${luaString(entry.hashFemale)},`,
                    `            zone = ${luaString(entry.zone)},`,
                    `            collection = ${luaString(entry.collection)}`,
                    "        }",
                ].join("\n"))
            .join(",\n");
        source = `${source.slice(0, end)},\n${text}${source.slice(end)}`;
    }
    return source;
}

const tattooList = [...newTattoos.values()];
lines.push(`illenium-dump of game build ${dump.meta.gameBuild} (${dumpPath})`);
section("New peds", newPeds);
section("New tattoos", tattooList.map((t) =>
    `${t.zone} ${t.name} "${t.label}" ${t.collection} male ${t.hashMale || "-"} female ${t.hashFemale || "-"}`));
section("New tattoos with unresolved names (not added)", unresolvedTattoos);
section("Shop tattoos outside the body zones (not added)", outsideZones);
section("New hair drawables without a HAIR_DECORATIONS entry", newHair);
section("Unknown hair fade differences", unknownFades);
lines.push(`\nHair fades: ${matching} match the game, ${knownFades} known differences (KNOWN), ${unchecked} without a barber fade to compare`);
if (staleKnown.length) section("KNOWN entries that no longer differ (remove them)", staleKnown);
if (missingPeds.length) section("Listed peds missing on this build (older builds or typos)", missingPeds);

review += unresolvedTattoos.length + newHair.length + unknownFades.length;
if (write) {
    if (newPeds.length) writeLua(PEDS_FILE, insertPeds(pedsSource, newPeds));
    if (tattooList.length) writeLua(TATTOOS_FILE, insertTattoos(tattoosSource, tattooList));
    lines.push(`\nWrote ${newPeds.length} peds to ${PEDS_FILE} and ${tattooList.length} tattoos to ${TATTOOS_FILE}`);
} else {
    review += newPeds.length + tattooList.length;
}
console.log(lines.join("\n").trimStart());
process.exit(review > 0 ? 1 : 0);
