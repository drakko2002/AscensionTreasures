# SOURCES.md — Data provenance & external references

Companion to `CLAUDE.md`. Everything here is context about **where the data came
from**, how it was transformed, and which external/local materials inform
development. Keep this updated when re-importing or enriching data — and credit
these sources in the public README (project is open source).

## 1. Primary coordinate source

**HandyNotes_Ascension_POI** — https://github.com/ascensionhandynotespoi/HandyNotes_Ascension_POI
Community-maintained HandyNotes plugin listing Worldforged spawn points for
Project Ascension. Our `data.lua` was converted from its `Data.lua`.

### Coordinate encoding of the source
- Keys are packed integers `XXXXYYYY` where `XXXX = x·100` and `YYYY = y·100`
  (e.g. `[28906750]` → x=28.90, y=67.50), coords in 0–100 map percent.
- **Anomaly 1:** entries whose original x had 3 decimal places were packed
  ×1000, producing 9-digit keys (e.g. `[302010470]` = x 30.201, y 4.70). A naive
  ÷100 decode yields x>100. Our conversion fixed 5 such entries by dividing x
  by 10. If re-importing, detect keys with 9 digits and decode accordingly.
- **Anomaly 2:** two keys contain a minus sign and are evaluated by Lua as
  arithmetic (`[4500-140]` = key 4360). They encode **negative y** (objects just
  past the map's north edge). Dropped intentionally; recover manually if ever
  needed:
  - Redridge `[4500-140]` "Mysterious Cache" (x=45.00, y=-1.40)
  - Stranglethorn `[4310-150]` "Defias Night Blade Blade" (x=43.10, y=-1.50)
- Source had 1875 text entries → 1873 decodable → **43 exact duplicates**
  (same zone+coord+name) removed → **1830 points, 40 zones** in data.lua.
- Same-coord *different-name* entries are stacked objects: intentional, keep.
- Zone table keys are 3.3.5 `GetMapInfo()` mapFile names, including Blizzard's
  canonical typos ("Aszhara", "Hilsbrad"). Coverage is Eastern Kingdoms +
  Kalimdor classic zones only — no TBC starting zones, Outland or Northrend
  entries exist in the source as of the July 2026 snapshot.

## 2. Item metadata source (enrichment, not yet applied)

**"World Forge Item List" (Google Sheet)** —
https://docs.google.com/spreadsheets/d/1q3KZE1bWoz-eo8u6SQO4JMDeVeyEUjq2zDYdBT9w2dY/
Maps **ground-object name** ("Drop Location", which is what our `desc` holds) →
**actual item** it yields, with item type and equipment slot (e.g. "Warlock's
Supplies" → "Ashstone Robes", Cloth, Chest). Organized in tabs per continent,
grouped by zone. Planned use: enrich waypoint descs/tooltips and enable
filtering by slot/type. Note: object names repeat across zones with different
item yields — join on (zone, object name), not object name alone.

## 3. Visual verification

**Bronzebeard Maps** — https://bronzebeardmaps.pages.dev/
Interactive community map of Ascension treasure locations (state is URL-encoded).
Useful to eyeball-verify suspicious coordinates after conversion fixes.

## 4. Local reference addons (study material, not dependencies)

Present in Cesar's AddOns folder; read-only ground truth:
- **TomTom** (Ascension fork of r240): `TomTom.lua` is the authority on the
  waypoint API (see CLAUDE.md for the MapAreaID gotcha);
  `TomTom_CrazyArrow.lua` is the reference for Phase-2 needle rotation.
- **APIDocumentation**: Blizzard-style API docs ported to the 3.3.5 client —
  first stop for any signature question.
- **LootCollector (StepOnLegos version)**: mature Worldforged-collection addon.
  Patterns already ported: Detect.lua (tooltip WF scan + LOOT_OPENED position).
  Patterns earmarked: Toast.lua (collect notification), ProximityList.lua
  (nearest-N panel), **ZoneRelationships.lua + CustomZoneData.lua (see §5)**.
- **HandyNotes v1.1.5** (stock 2010 release): world-map/minimap pin framework
  with pin recycling — Phase-2 reference for our own clickable pins.

## 5. Known issue: Ascension custom subzone maps

**Observed in-game (v0.5, 2026-07):** in Coldridge Valley the addon reported
`No Worldforged listed for this zone (coldridgevalley)`. Ascension ships custom
*subzone* maps (lowercase mapFile names) for revamped leveling areas; while the
client is on such a map, `GetMapInfo()` returns the subzone key, which doesn't
exist in our data (keyed by parent zones like `DunMorogh`).

Implications and approach:
- Waypoints for the parent zone can't be naively loaded under the subzone map:
  **coordinates are relative to the current map**, so parent-zone percentages
  would land in the wrong place on the subzone map.
- LootCollector already solves subzone↔parent mapping — port the tables/logic
  from `Modules/ZoneRelationships.lua` and `Modules/CustomZoneData.lua`
  (coordinate translation between overlapping maps) instead of rediscovering
  the offsets.
- Interim mitigation: keep the current "no Worldforged listed" notice (correct
  behavior, no misplaced pins), optionally suggesting the parent zone.
- TODO: inventory which lowercase subzone maps exist (walk starting areas and
  log `GetMapInfo()`), decide translate-vs-alias per subzone.

## 6. Open-source publication checklist

- **License & credits:** data.lua is a derived work of HandyNotes_Ascension_POI —
  check that repo for a license before publishing the converted data; credit it,
  the World Forge Item List sheet, and Bronzebeard Maps in the README either way.
  LootCollector/HandyNotes/TomTom are study references (patterns, no copied
  code); TomTom is a runtime *optional* dependency, never bundled.
- **Repo hygiene:** `.gitignore` for `WTF/`, `*.blp`, packaging artifacts;
  never commit SavedVariables (they can contain character/account names).
  Short-lived public-only deploy credentials (as configured) are the right call.
- **Releases:** ship zips containing the two addon folders at archive root
  (folder name = toc name), tagged per version; note client target
  (Ascension, Interface 30300) prominently in the README.
