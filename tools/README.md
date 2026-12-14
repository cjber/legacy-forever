# Legacy data generator

Run from the repository root:

```sh
python3 tools/gen_legacy.py --refresh
python3 tools/gen_legacy.py --offline
python3 tools/gen_explore.py --offline
luajit tests/data_spec.lua
```

Python's standard library is sufficient. The generator pins `BUILD` and
`SOURCE_DATE`, downloads CSVs from
`https://wago.tools/db2/<Table>/csv?build=<BUILD>` into ignored `tools/.cache/`,
and atomically writes `Data/Legacy.lua`. The default reuses cached downloads;
`--refresh` replaces them and `--offline` requires them. Coverage goes to stderr;
malformed schemas, unknown relevant criteria types, graph cycles, and stale
curated IDs fail without replacing the generated output. `latest_build.py` only
reports the newest Forever build.

Sources: `TraitCurrencySource`, `Achievement`, `Criteria`, `CriteriaTree`, `ModifierTree`,
`WorldMapOverlay`, `WorldMapOverlayTile`, `AreaTable`, `UiMap`, `UiMapAssignment`, `UiMapXMapArt`,
`UiMapArt`, `UiMapArtStyleLayer`, `Map`, `DungeonEncounter`, `QuestV2`, `TaxiNodes`, and `Faction`. Currency 4225
selects both reward variants. Type-8 criteria recursively populate `feeds`;
objectives retain the owning achievement and actual Criteria.ID, never a tree
node ID or a copied parent achievement ID.

## Coordinates and verification

Exploration uses Criteria.Asset → WorldMapOverlay.ID. All nonzero overlay AreaIDs
are followed through AreaTable.ParentAreaID to UiMapAssignment.AreaID. Multiple
candidate zones remain unresolved. An exact, unphased UiMapXMapArt match takes
precedence: its map owns the overlay's coordinate space. In particular, overlay
202 / Criteria 911 outlines Thunder Bluff **on Mulgore**, not on the city map.

If the criterion's overlay has no UiMapXMapArt row, an exact match of its nonzero
AreaID set must identify exactly one overlay on current art; failing that, the one
current overlay on the zone whose subzones the old set contains. The replacement's
art/UiMap must agree with the area-derived zone. Its hit rectangle supplies the
pin; achievement and Criteria.ID remain unchanged. Missing, ambiguous, or
zone-conflicting matches stay unpinned and are counted.

UiMapArt.UiMapArtStyleID joins the base (`LayerIndex = 0`) UiMapArtStyleLayer.
Hit rectangles already use full-layer pixels; texture offsets are not added:

```text
x = (HitRectLeft + HitRectRight) / (2 * LayerWidth)
y = (HitRectTop + HitRectBottom) / (2 * LayerHeight)
```

Two sanity checks, also asserted by the Lua spec, use the 1002 × 668 layer:

| Area / ID-backed chain | Rectangle (left, right, top, bottom) | Pin |
| --- | --- | --- |
| Bloodhoof Village: Criteria 914 → overlay 186 → Area 222 → parent 215 → UiMap 1412; art 1200 | 434, 507, 388, 445 | 0.470, 0.624 |
| Lakeshire: Criteria 1185 → overlay 364 → Area 69 → parent 44 → UiMap 1433; art 2121 | 94, 334, 263, 342 | 0.214, 0.453 |

Both lie within their independently joined zone bounds, in southern Mulgore and
western Redridge respectively. A remap assertion covers Dun Morogh Criteria 502:
old overlay 117 and current overlay 5129 share AreaID 800; current art 2151 gives
0.349, 0.681 on UiMap 1426. Only the current overlay supplies pixel coordinates.
Empty hit rectangles receive no pin. Output coordinates have three decimals.

Instances use the owning Achievement.Instance_ID, a type-165
Criteria.Asset → DungeonEncounter.ID → MapID, or a type-0 Criteria.Asset →
the exact boss ID in `locations.json.dungeonWings` → its verified `instance`
(Map.ID). Wing facts with only exterior geography cannot establish an instance
ID and do not create Legacy entries. Reviewed quest associations use Type-27
Criteria.Asset → `locations.json.questInstances` (keyed by QuestV2.ID) →
DungeonEncounter.ID → MapID. Type-78 compound objectives use validated
ModifierTree alternatives and reviewed `locations.json.compoundInstances`
associations, described below.

Reuse the curated entrance zone for the same Map.ID, rejecting conflicts
between facts. Otherwise require exactly one entrance projection, or existing
criterion curation. Map.CorpseMapID selects the world map; Corpse_0/1 supply
world X/Y. For a matching UiMapAssignment, UI X reverses world Y over
Region_1..Region_4, and UI Y reverses world X over Region_0..Region_3; each is
scaled into UiMin..UiMax. WMO-local assignments are excluded. Overlapping zone
rectangles require a verified zone selection, not a nearest-centre guess.
Onyxia's Map 249 projects through assignment 46755 into Dustwallow (1445) at
0.529, 0.777. These are client corpse entrance markers, not boss-room positions.
The entry remains `{achievement, criteria, kind = "instance", instance, x, y}`, plus `raid = true` when
Map.InstanceType is 2 (the map draws the raid portal there);
omit both coordinates when a reviewed zone is known but Map has no corpse
marker (City of Dalaran, Ruins of Lordaeron, Excavation Site: Wetlands).

The journal route cannot be used here: `JournalEncounterCreature`,
`JournalEncounter`, and `JournalInstance` return HTTP 404 for this build.
`Creature`/`CreatureDifficulty` expose no creature-to-map link, and every
`LFGDungeons` row has MapID and FinalEncounterID zero. They are not generator
dependencies.

**Valthalak uses reviewed quest curation.** Each variant has a one-of quest
tree with 18 unnamed alternatives. The achievement description labels the
questline. Both trees still reference quest 84195 through Type 27 criteria
120109 and 120140. `questInstances[84195]`
associates that quest with DungeonEncounter 3070 → Map 229 (Blackrock Spire).
This association is explicitly reviewed curation, not a quest-table foreign key
or a generated name match. QuestV2 confirms the quest exists; the generator
validates the encounter's exact name and MapID, the Map's instance type, exterior
area ancestry, entrance projection, and reachability from a Legacy criterion.
Both variants use Burning Steppes (1428), **0.330, 0.252**, reusing the Spire wing
entrance facts. The located criteria use the current build’s progress identifiers.

**Ragefire Chasm or Hall of Thanes is one compound objective.** Spelunker
refs `{62031, 19213}` and `{64016, 117733}` retain their original Type-78
criterion. Both point to ModifierTree 455791: an OR root (Operator 8, Amount 1)
whose only children are creature leaves 455792 → 11519 and 455793 → 261319
(Type 4, Operator 2, Amount 1). `compoundInstances[455791]` records the reviewed
Bazzalan 11519 → Ragefire Chasm Map 389 association. The generator checks the
exact root/leaf fields, child set, criterion type/asset/modifier, owning refs,
objective text/amount, instance name/type, exterior ancestry, and entrance.
Missing, changed, additional, or unreachable facts fail before output is written.

Map 389's CorpseMapID 1 and corpse point **(1816.755859375, -4423.3715820312)**
project through UiMapAssignment **46764** to Orgrimmar **1454**, at
**0.530, 0.489** (unrounded 0.5295651853, 0.4886820751). Both variant entries
have `kind = "instance"`, `instance = 389`, and the same pin; runtime treats
them as one shared objective. They leave "No fixed location" but do not create
Orgrimmar completion or a dungeon wing. Hall of Thanes remains an unresolved
alternative: Map **3065**, interior Area **16919**, encounters **3493-3496**,
has CorpseMapID **-1** and no verified exterior entrance. Do not pin that option.

## Verified locations

Add an entry under `locations.json` → `criteria`, keyed by decimal Criteria.ID,
with `uiMap`, `kind`, the owning `achievement`, expected criterion `type` and
`asset`, and a build-stamped `evidence` string naming verified row IDs or an
unambiguous geography fact. `kind = "instance"` also requires `instance = Map.ID`
and the expected `instanceType` (1 for dungeons, 2 for raids);
other kinds omit it. Quest curation has `uiMap`, `name` (the expected encounter
name), `instance`, `encounter`, `evidence`, and optional exterior `area`.
Evidence must cite the criterion/tree, encounter and Map rows, and the entrance
corpse point or reviewed exterior zone. Never add coordinates, generated name
joins, or Wowhead data.
The generator validates IDs, reachability, types, and conflicts with client data,
and derives any instance pin itself. The two criterion facts select Dustwallow for
Onyxia's two variants; the existing wing facts also locate matching boss criteria.
Raid criterion facts additionally require the owning achievement's Instance_ID
to retain the curated Map.ID; changed assets, owners, or instance links fail.
Evidence records the build on which a fact was reviewed; it need not equal the
current `BUILD`. The refresh workflow changes BUILD/SOURCE_DATE without rewriting
curation. Names, referenced IDs, instance types, ancestry, conflicts, and
reachability are still checked against the newly fetched tables, so a build bump
with identical rows passes and changed referenced facts fail.

A curated `name` records what the reviewer saw a client ID mean; the ID is the fact
and every emitted name comes from the client. The name must match the client's exactly,
so a renamed or respelled entry stops the generator, naming both, for a fresh review.

## Refresh

`.github/workflows/refresh-data.yml` runs daily. It sets `BUILD` to the newest
Forever build `latest_build.py` reads from wago.tools and `SOURCE_DATE` to the day,
regenerates `Data/Legacy.lua`, runs `check_generated.py --offline` (CI's `generated` job also runs
`check_explore.py`), luacheck, the specs and StyLua, opens a data PR and approves its held CI runs. A failed run on
the default branch
is re-run once ten minutes later by `retry-refresh.yml`; if that fails too it
opens an issue titled "Data refresh failed" linking the run, or comments on the open
one. The build is the only pin that changes what the generator reads. `REVISION` in `fetch_tracker_ui.py`
(native tracker source for the integration spec, with per-file checksums) and
`revision` in `typecheck.sh` (WoW API annotations) are test and checker inputs, not
shipped data, and are bumped by hand with the code they check.

Before the pins move, the workflow copies the committed `Data/Legacy.lua` aside; after the generator runs,
`python3 tools/check_refresh.py --old <snapshot> --new Data/Legacy.lua` diffs the two (dumping the guarded rows
with `tools/legacy_dump.lua`, one line per reward, feed link, objective and completion entry) and fails on a
regression: an objective that lost every zone it had while its achievement is still a reward or feed, a pin or
drawn explore key, a feed link, a drawn completion area's tiles, or a wing, raid boss or Legacy entry reference.
Gains, moves and drops are only reported, and every regression prints what forever-db -- the Polestar quest
database pinned in `tools/fdb_pin.py`, moved by `tools/refresh_fdb.py` -- can say about the entry's ids: its
zone's ui_map record and its instance's spawn coverage. That second source is thin by design: its spawn table
stops at the Classic continents' maps, so an instance pin has no spawn evidence; the guard reads its ui_map and spawn tables only.
It can still name a zone's map, and the guard prints how much of the data's id space it covers on every run.

The generator prints its coverage to stderr on every run: rewards, supporting achievements, zones, pinned and
unpinned entries by kind, remaps, completion counts, unresolved reward criteria by kind and each unplaced
Spelunker wing. Those printed numbers are the current ones. The review of one build, with its counts, the
unlocated objectives and why each stays so, and the reputation curation, is in
[docs/data-audit-2026-09-21.md](../docs/data-audit-2026-09-21.md).

## Exploration outlines

`python3 tools/gen_explore.py` writes `Data/Explore.lua`: per zone uiMapID, its map rectangle in yards and, per
completion area key, the rings around the area's real ground as flat `u, v` pairs. It is committed, and it is not
part of the daily data refresh.

- **Its own pin.** `TERRAIN_BUILD` in `tools/gen_explore.py` names the client build the ADT/WDT downloads and the
  DB2 rows behind its area join are read at. It is separate from `gen_legacy.py`'s `BUILD` because wago.tools
  exposes no per-file content hash: following every daily build would download all ~1,300 tiles again and add
  about an hour to the refresh. The generated header names `TERRAIN_BUILD`.
- **When to move it.** Run `python3 tools/check_explore.py`: it reads both committed files and names every zone or
  area key in `Data/Explore.lua` that `Data/Legacy.lua`'s completion data no longer has. When it fails, bump
  `TERRAIN_BUILD`, run `python3 tools/gen_explore.py`, check the terrain fill still lines up, and commit both the script and
  the data. Areas whose key is missing at runtime keep the map-art shading.
- **Masks follow it.** After any change to `Data/Explore.lua`, run `python3 tools/generate_masks_all.py` (needs numpy
  and Pillow), then `python3 tools/screenshots.py` and `python3 tools/check_screenshots.py --record` (`--force` when the images
  come out the same). Masks are numbered in zone order, so a new zone renames later ones.

- The areas are the zone's exploration criteria joined exactly as the completion areas are: `zone_areas` reuses
  `gen_legacy.overlay_areas` and `Geography.by_art`. A terrain chunk counts when its `AreaTable` area is one of
  those IDs or a child of one (`ParentAreaID`), so a subzone's chunks credit the area.
- The map's WDT (`Map.WdtFileDataID`) is the only source of tile names: `MAIN` marks the tiles present and `MAID`
  names each tile's root ADT FileDataID, so no file-list request is needed. Tiles are fetched from
  `https://wago.tools/api/casc/<FileDataID>?version=<TERRAIN_BUILD>` (a browser User-Agent; Python's default gets
  a 403) for the tiles each zone's world rectangle touches, about 1,300 for Kalimdor and the Eastern Kingdoms.
  Every file is cached at `tools/.cache/adt/<TERRAIN_BUILD>/<FileDataID>.adt` and never fetched again, so only a
  new `TERRAIN_BUILD` downloads tiles.
- A root ADT's `MCNK` header gives the chunk's `AreaTable` area at 0x34 and its world corner at 0x68. A chunk is
  533.3333/16 yards square. Marching squares over the chunk grid traces the exact boundary, two Chaikin passes
  round the chunk steps, and Douglas-Peucker at 0.002 map units simplifies the ring, so a typical area keeps about
  40 points. Disjoint rings and holes are kept.
- `u = (Region_4 - y) / (Region_4 - Region_1)` and `v = (Region_3 - x) / (Region_3 - Region_0)` from the zone's
  UiMapAssignment; a point outside the map rectangle is clipped to its edge. Coordinates are rounded to four
  decimals, and zones, keys and rings are emitted in a fixed order, so the file is byte-stable.
- Areas with no terrain outline keep the map-art shading (see `UI/MapContents.lua`), and the generator prints how
  many there are. Timbermaw Hold is the current one: its chunks lie outside Felwood's map rectangle.

Verify with two consecutive `python3 tools/gen_explore.py --offline` runs (identical bytes), then
`luajit tests/legacy_map_spec.lua`, `luajit tests/map_contents_spec.lua`, `luacheck .`, `stylua --check .` and
`tools/typecheck.sh`. `--offline` refuses a missing tile instead of writing a partial file.

## Zone completion

`completion[uiMapID]` combines map content with located Legacy objectives. Each populated zone
always has `areas`, `taxis`, `dungeons`, `raids`, `legacy`, and `reputations` arrays, including empty arrays for
categories with no items, and `tileWidth`/`tileHeight` from
UiMapXMapArt (PhaseID 0) → UiMapArt.UiMapArtStyleID → UiMapArtStyleLayer (LayerIndex 0).
Names come from the pinned
English client export. Only static content and faction restrictions are emitted;
runtime supplies progress and applies eligibility filters.

- **Areas:** start from the zone's exploration criteria (Achievement → CriteriaTree → Type 43
  Criteria), grouping an achievement's criteria under the one zone with current phase-0 map art.
  Each criterion becomes an area, named from its overlay's AreaID_0, and joins the current-art
  overlay on that zone whose AreaIDs match it (exact, contained or containing) for drawing.
  A criterion with no such overlay stays countable and carries `achievement`/`criteria` but no
  `key`, `hit` or `tiles`, so runtime can read its live progress without drawing it. Current-art
  overlays without an exploration criterion are still listed and drawn, so every area the game
  reveals there remains. Battleground maps 1459-1461 are excluded. Duplicate keys within a zone or
  duplicate phase-0 art fail generation.
  A drawn area's key is exactly
  `OffsetX:OffsetY:TextureWidth:TextureHeight`, formatted as four decimal integers.
  Empty hit rectangles still count; zero-size textures do not, since they never draw on the map.
  Areas with tile rows have `tiles = {FileDataID, ...}` from WorldMapOverlayTile, layer 0;
  Require exactly
  `ceil(TextureWidth / TileWidth) * ceil(TextureHeight / TileHeight)` cells.
  An overlay with **zero source tile rows** stays countable and omits `tiles`;
  print its ID, zone and key. A Legacy criterion on such an area keeps
  its key and pin; runtime skips shading when `tiles` is absent.
  Areas with a nonempty WorldMapOverlay hit rectangle carry `hit = {left, top, right, bottom}`
  (Blizzard's own hover target); runtime falls back to the texture rect.
  Reject partial, duplicate, out-of-grid, nonpositive, or mis-sized layer-0 grids
  before replacing output, including overlays with only nonzero-layer rows.
  DB2 RowIndex/ColIndex start at zero; the emitted dense Lua array is
  row-major, indexed `(row - 1) * numWide + col` with one-based runtime indices.
  Runtime must apply Blizzard's edge-tile power-of-two padding/texture cropping;
  the key's offsets and dimensions remain full-layer pixels.
  Legacy `kind = "explore"` entries carry the same `key` when their current-art
  overlay occurs in their zone's completion areas.
  Criterion-only entries remain in `zones` without a key and are counted through their area.
- **Taxis:** take TaxiNodes with `Flags & 3` and a nonzero `CharacterBitNumber`
  (zero marks special services such as the Nighthaven druid flights and Eastern
  Plaguelands tower hops, which no character learns), excluding names beginning `zz`
  (case insensitive) and battleground destinations. Bits 1/2/3 become
  `Alliance`/`Horde`/`Neutral`. Match the exact suffix after the last `", "` to
  UiMap.Name_lang. `locations.json.taxiNodes`, keyed by TaxiNodes.ID, supplies
  only missing, abbreviated, or incorrect suffixes. Each fact has `uiMap`, the
  exact node `name`, and `evidence`. Crossroads and Kargath already have correct
  suffixes; no overrides are needed. City-named nodes retain the suffix's zone
  (for example Ironforge belongs to Dun Morogh). The emitted name drops the
  `", Zone"` suffix, since it is always listed under a zone. Runtime filters own faction
  plus Neutral; these strings are not the differently numbered live taxi enum.
- **Dungeons:** walk all six Spelunker achievements (62031-62033, 64016-64018),
  retaining single-boss Type-0 kill steps. Group by Criteria.Asset (boss ID),
  keep the wing's CriteriaTree description, and collect every sorted
  `{achievement, criteria}` reference across variants and tiers. Separate wings
  remain separate even when they share an instance. The validated Type-78
  compound step 19213/117733, "Ragefire Chasm or Hall of Thanes", gets a Legacy
  entrance pin but is not a single-boss wing; raids never enter this graph.
  `locations.json.dungeonWings`, keyed by boss ID,
  supplies `uiMap`, the wing `name`, and `evidence`. Optional `area` and
  `instance` IDs validate the exterior AreaTable ancestry and Map entrance.
  Facts with a verified `instance` also locate Legacy objectives for the exact
  boss ID, using the instance entrance rules above; names are validation only.
- **Raids:** group located raid-instance objectives by Map.ID, requiring
  InstanceType 2 and a verified entrance projection into the selected zone.
  Read the nonempty raid name from Map.MapName_lang. Emit
  `{ name, bosses = { { name, refs = { {achievement, criteria}, ... } }, ... } }`,
  sorting raids and bosses by name, and refs numerically. Boss variants use the
  same client equivalence rule as Legacy below. Runtime counts the raid once, requiring every boss, with
  any variant ref sufficient for each boss. The instance ID remains on `zones`
  entries; it is not part of the completion raid entry.
- **Legacy:** start with the objectives already in `zones[uiMapID]`, including
  zone-only objectives without pins, on existing completion maps only. Legacy
  pins alone do not create completion maps. Exclude `kind = "explore"` and each
  exact `(achievement, criteria)` pair in that zone's dungeon or raid boss refs.
  Group the remainder by **Criteria.Type + Criteria.Asset + CriteriaTree.Amount**,
  so variants describe the same client objective and required quantity. Names
  never establish equivalence. A reference located in multiple zones counts in
  every such zone; exclusions and grouping are local to each zone.
  Emit the dungeon shape `{ name, refs = { {achievement, criteria}, ... } }`,
  sorted by name with sorted, unique refs. Read the description from the owning
  achievement's CriteriaTree, not an unrelated tree reusing the criterion.
  If it is empty and the achievement has exactly one criterion, use
  Achievement.Description_lang, then Title_lang, matching Live.WholeAchievement's
  fallback. Empty names, invalid amounts, conflicting tree facts or variant
  names, and duplicate references fail generation.
  Runtime completes an entry when **any** ref is done; the refs are alternatives.
- **Reputations:** `locations.json.reputations`, keyed by Faction.ID, curates one
  home zone per faction. Each fact requires `uiMap`, the exact client `name`, an
  exterior `area`, and build-stamped `evidence`; optional `side` is `Alliance` or
  `Horde`. Emit `{ faction = Faction.ID, name = Faction.Name_lang }` plus `side`
  only for restricted factions, sorted by name. Neutral entries omit `side`.
  Require a reputation-bearing Faction row, nonempty description, exact name,
  and AreaTable ancestry identifying only the curated zone. Client reputation
  caps and unrestricted class slots must support Friendly for all original
  playable races of each listed side; masks must agree with the side curation.
  Curation separately reviews an ordinary local quest, kill, or turn-in route:
  a client cap alone does not prove that route exists. Include local instance
  play, but exclude opposed included factions, battleground reputations,
  multiple home zones, and uncertain class eligibility. Geography associations
  are reviewed facts, not inferred Faction-to-Area foreign keys or name joins.
  Runtime uses a constant **Friendly** target for every entry and filters `side`
  like taxis; no target or progress is stored here. This category does not
  locate the separate Legacy reputation achievement criteria.

Completion curation must cite its verification build and client row facts. Unknown,
unreachable, renamed, or redundant taxi overrides and stale wing curation fail
before output is replaced. Unassigned taxis, duplicate wing names/references,
unexpected Spelunker step types, and stale reputation names, ancestry, or side
eligibility also fail. A wing without verified entrance
geography is omitted and printed by name and boss ID; it is not assigned by
nearest map rectangle. Instance entrances can overlap multiple zone rectangles,
so curation selects the documented exterior approach (Blackrock Depths uses
Searing Gorge; both Spire wings use Burning Steppes).

Verify with two consecutive `python3 tools/gen_legacy.py --offline` runs and
compare `Data/Legacy.lua` byte-for-byte, then run `luajit tests/data_spec.lua`,
`luajit tests/model_spec.lua`, `luacheck .`, `stylua --check .`, and `tools/typecheck.sh`.
The generator renders Lua in the repository's StyLua style without depending on
a formatter or excluding the generated file from CI.

## Screenshots

`python3 tools/screenshots.py` redraws `docs/screenshots/{map,menu,tracker,continent,unvisited}.png`
and `demo.gif` from the game's own art and `Data/Legacy.lua`; it never touches the client. It
needs a checkout of the `cjber/skills` repository for the `wowmock` library,
found in `../forever-core/tools/wowmock/` by default; set the
`FOREVER_CORE` environment variable to the directory holding `wowmock.py` to use
another checkout. Art is fetched from wago.tools once and cached, and reruns
are byte-identical.

## Shared tooling

`tools/forever_tools/` is the shared, offline Python (changelog and release checks, TOC traversal, the Lua
taint and multi-value lints, strict DB2 CSV parsing, atomic writes, the generated-data gate). It is vendored
byte for byte from `cjber/forever-core` (`.agents/skills/wow-forever-addon/tooling`) and pinned by `forever_tools/MANIFEST.json`:
never edit it here. `python3 tools/forever_tools/sync.py check` verifies it offline (it runs in
`typecheck.sh`); `python3 tools/forever_tools/sync.py update --source <skills checkout>` refreshes it from a
clean checkout of the producer. The other `tools/*.py` entry points stay thin and carry only this repo's policy.

`python3 tools/data_report.py [--base REV]` prints what the generated data adds, removes and changes since a
revision (default `HEAD`), by record key; `tools/check_generated.py` prints the same when output is stale.

## Type checking

Run `tools/typecheck.sh` from any directory with LuaLS 3.19.1, Python 3.12+ and Git installed.
`LUA_LANGUAGE_SERVER` can point to another installation of that same version. CI downloads
3.19.1 and checks its SHA-256 before running this exact script.

The script fetches [Ketho's WoW API annotations](https://github.com/Ketho/vscode-wow-api/tree/d0b5b51fac4c52c493371b9b18e66ce604ea4326)
and their pinned FrameXML submodule into `.types/vscode-wow-api`, verifies the cached checkout,
runs the tooling self-tests and multi-value lint, and rejects every LuaLS diagnostic at
Information or higher. Hint diagnostics are promoted to Information so they also fail.
Runtime files listed in the TOC, including `Data/Legacy.lua`, stay in scope; tests, tools,
downloaded libraries and build/audit output are excluded from runtime diagnostics.
`types/*.lua` contains checker-only contracts and missing Forever APIs and is not shipped.

`python3 tools/lint_multivalue.py [paths...]` also runs independently. Lua expands a final
`select(...)` in a call, table constructor or return. Use `(select(...))` to keep one result,
or use a local. Intentional expansion needs a trailing comment with a reason:

```lua
return select(2, ...) -- multi-value: forward every argument after the event name
```

`tools/typecheck.sh` runs both unittest suites, then the taint, coverage and multi-value checks, then
LuaLS. `python3 -m unittest discover -s tests -p '*_test.py'` exercises the tokenizer/parser and LuaLS
report reader, including Information diagnostics and missing/malformed reports;
`python3 -m unittest discover -s tools -p '*_test.py'` covers the checker and coverage helpers.

## Bench

`luajit tools/perf_bench.lua` loads the bundled data and the frame-free modules over a stubbed
client and prints the Lua time and game-API call count for loading, the login read, a
`CRITERIA_UPDATE` burst and each map, tracker and tooltip build. It shows what a change to the
event reads moves without the game, and is not part of the gate.
