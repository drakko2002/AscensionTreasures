# Phase 2 — "AscensionCompass" architecture spec (draft for review)

Status: **draft v1, 2026-07-12** — authored from the verified source analysis in
`docs/api-notes.md` + `docs/v0.5-findings.md` + `SOURCES.md`. For review by Cesar and
Claude Web before any code. Every design position cites why; challenge them freely.

Inspiration: the Star Compass from *Made in Abyss* — a physical-feeling instrument whose
needle always trembles toward the nearest unfound relic.

## 0. Positions taken (the decisions this spec is asking you to ratify)

| # | Question | Position | Why |
|---|----------|----------|-----|
| 1 | Ships where? | New files inside **AscensionTreasures** (same .toc), not a third addon | Compass owns treasure state, which lives here; a separate addon would need a cross-addon API for `found[]`/data — pure cost, no benefit. QuestSync stays separate. |
| 2 | Needle rendering | **8-arg `SetTexCoord` rotation matrix** on our own square texture | Works with any square art (custom Star Compass art later = asset swap, zero code change); no TomTom sprite-sheet licensing question; satisfies the independence requirement. Formula already extracted verbatim in api-notes. |
| 3 | TomTom Hijack API | **Not used** (debug tool at most) | Wayframe is a singleton; hijacking fights the user's own `/way` navigation — violates "TomTom keeps quest-nav duty". |
| 4 | Coordinate backbone | **Map-percent math for targeting; runtime yard calibration via `C_WorldMap.GetWorldPosition` (pcall'd, cached); graceful percent-only fallback.** No Astrolabe vendoring, no hardcoded zone tables | Zero-dependency guardrail; Ascension shifts zone coords (pfQuest patches Stormwind +6.8/+10.1) so stock Astrolabe tables are suspect; GetWorldPosition self-calibrates even for Ascension's custom subzone maps — *if* it works, which the diagnostic checklist must confirm before M1 ships. Fallback keeps the compass alive if it doesn't. |
| 5 | coordKey migration | **Prerequisite (M0), before any pin work** | Pins are keyed by the same scheme; migrating later means migrating twice. Findings #1 has the design: key becomes `"%.2f:%.2f:%s"` (desc-qualified); on first load, legacy coord-only keys expand to every data point at that coord (over-marks once, matching old observable behavior). |
| 6 | Subzone maps (`coldridgevalley`, SOURCES §5) | **M1: treat as no-data with a parent-zone hint (current behavior). M5: port LootCollector's ZoneRelationships + runtime dimensions** | Correct-but-limited beats misplaced pins. LootCollector's tables cover the 8 starter subzones; GetWorldPosition may make translation automatic. Needs the in-game subzone inventory first (TODO in SOURCES). |
| 7 | Compass vs TomTom waypoints | **Coexist through Phase 2; TomTom becomes optional the release after the compass is validated** | Roadmap intent, and it de-risks: players keep the arrow they know while the compass earns trust. |

## 1. Module layout

New files in `AscensionTreasures/` (load order matters; all after `data.lua`):

| File | Responsibility | ~Lines |
|------|----------------|-------|
| `zones.lua` | Coordinate backbone. `Zones.GetPlayerPosition()` → `zoneKey, x, y, valid` (0–100, handles the world-map-browsing and 0,0 dead cases); `Zones.GetDimensions(zoneKey)` → yard width/height or nil (runtime calibration: `pcall(C_WorldMap.GetWorldPosition, areaID, 0,0)` vs `(1,1)`, cached in a session table, optionally persisted for diagnostics); `Zones.Distance(zoneKey, x1,y1, x2,y2)` → yards (or map-units when uncalibrated) + signed deltas; subzone→parent table (M5). | ~120 |
| `compass.lua` | The instrument. Target state machine, needle frame + rotation, distance/label text, arrived detection, slash surface (`/treasures compass on\|off\|lock\|clear`). | ~250 |
| `pins.lua` | World-map pins: pool, WORLD_MAP_UPDATE refresh, pending/collected textures, OnEnter tooltip, click-to-lock, right-click menu (clear lock / mark found / TomTom waypoint if present). | ~200 |
| `toast.lua` (M4) | Collect toast on found: frame slide/fade + `PlaySoundFile` + optional `UIFrameFlash`. Subscribes to the found-hook. | ~120 |
| `proximity.lua` (M5) | Nearest-N panel (sortable by distance), reuses `Zones.Distance`. | ~150 |

`core.lua` changes are minimal and listed in §5.

## 2. Target state machine (compass.lua)

One source of truth: `state = { mode, targetKey, targetZone }`.

- **AUTO** (default): target = nearest pending treasure in current zone, re-elected on a
  0.25 s tick and on the found-hook. Empty zone / no data → **IDLE**.
- **LOCKED**: target = the pin the player clicked. Survives re-election. Exits to AUTO
  when: the locked treasure is committed found (any path — the hook fires from
  commitFound, the single verified choke point), the player changes zone, the player
  right-clicks the compass or pin, or `/treasures compass clear`.
- **IDLE**: shown but inert (all-found zone → gold "zone complete" face; no-data zone →
  dim face + optional parent-zone hint on subzone maps). Any zone load with pending
  treasures → AUTO.
- **HIDDEN**: user-disabled (`compass off`, persisted in SavedVariables). Nothing runs —
  the OnUpdate is unset, not just early-returned.

Events that mutate state: `ZONE_CHANGED_NEW_AREA`/`PLAYER_ENTERING_WORLD` (via existing
lastZone guard), pin OnClick (→LOCKED), found-hook (re-elect / unlock), the 0.25 s tick
(AUTO re-election only), slash commands. Nothing else may write `state`.

## 3. Needle & face rendering

- Square texture, rotated with the matrix (api-notes has the verbatim formula):
  `SetTexCoord(0.5-sin, 0.5+cos, 0.5+cos, 0.5+sin, 0.5-cos, 0.5-sin, 0.5+sin, 0.5-cos)`
  with `sin/cos` scaled by `√0.5` and a per-texture orientation offset constant.
- Bearing (Astrolabe convention, verified): `dir = atan2(dxYards, -dyYards)`;
  `bearing = dir > 0 and 2π-dir or -dir`; screen angle = `bearing - GetPlayerFacing()`.
  With uncalibrated dimensions, use percent deltas × an assumed square aspect — bearing
  error stays small except in extreme-aspect zones; distance shown as "map units".
- **Needle smoothing** (the Made in Abyss feel): don't snap — chase the target angle with
  critically-damped lerp (~10 rad/s cap) in the per-frame update; add a subtle idle
  tremble (±0.02 rad sine) when stationary. Cheap: one sin/cos + SetTexCoord per frame.
- **Proximity feedback**: vertex color gradient far→near (muted → warm gold), matching
  TomTom's `perc = |(π-|angle|)/π|` trick but keyed on distance; **arrived** (≤ N yards,
  default 15): needle eases to spin-down, face pulses alpha, optional sound. Arrived is
  *visual only* — found-state still comes from loot detection, never proximity (that's
  what keeps us honest vs finding #13's false commits).
- M1 ships with a stock square texture (e.g. `Interface\Minimap\MiniMap-DeadArrow`) to
  prove the math; commissioned Star Compass art replaces it later (asset + one offset
  constant).
- Frame: movable, scale setting, position persisted in SavedVariables.

## 4. Update loops (complete inventory)

| Loop | Frequency | Work |
|------|-----------|------|
| compass needle OnUpdate | every frame, **only while shown & valid** | smoothing lerp + one SetTexCoord + SetVertexColor |
| compass logic tick | 0.25 s (accumulator in same OnUpdate) | player pos read, distance calc, AUTO re-election, dead-state checks |
| label refresh | 1.0 s | distance text, ETA if we want it |
| pins | event-driven only | WORLD_MAP_UPDATE + found-hook + zone load; early-out when `WorldMapButton` not visible |
| zone calibration | once per zone entry | 2 pcall'd GetWorldPosition probes, cached |
| toast | event-driven | found-hook; one animated frame at a time, queue depth 3 |

No timer frames beyond the existing pattern; if the C_Timer diagnostic confirms native
support we may simplify later, but nothing in this design requires it.

## 5. Integration with existing code (invasiveness budget: small)

1. `commitFound(...)` — add one line: fire `AT_OnFound(zoneKey, key, wp)` (a local
   callback list, not a global event). Toast, compass, pins subscribe. This is the only
   behavioral touch point in the auto-found pipeline.
2. `loadZone(...)` — fire `AT_OnZoneLoaded(zoneKey, pending, total)` after load; compass
   and pins refresh from it. (Also fixes finding #7's clearActive ordering while there.)
3. `nearestTreasure(...)` — lift into a shared helper both core and compass call
   (compass needs "nearest excluding found", which is exactly what it already does).
4. SavedVariables: add `AscensionTreasuresDB.compass = { enabled=true, locked=nil,
   point={...}, scale=1 }` — additive, no migration interaction.
5. `.toc`: add the new files. Folder name unchanged (== toc name, the golden rule).

TomTom paths are untouched; the compass never calls TomTom. (The waypoint-feeding code
keeps its own fixes from M0 independently.)

## 6. Dead states (specified, not accidental)

| Condition | Behavior |
|-----------|----------|
| `GetPlayerMapPosition` = 0,0 (caves/interiors/instances) | Needle drops to 40% alpha and slowly drifts (no bearing); label "position unknown". No garbage bearings. |
| World map open browsing another zone | Position reads go through `Zones.GetPlayerPosition`, which uses `SetMapToCurrentZone` only when `WorldMapFrame` is not shown (finding #16); if unreadable, same as above. |
| Zone with no data (incl. unported subzone maps) | IDLE dim face; chat hint once per zone (subzone: "treasures tracked on the Dun Morogh map"). |
| All treasures found in zone | IDLE gold "complete" face. |
| TomTom absent/broken | Irrelevant — compass has zero TomTom calls. Waypoint feeding degrades per M0's fixed rules. |
| GetWorldPosition unavailable/nil for a zone | Percent-only mode: bearing approximate, distance in map units, one debug note. Never an error, never hidden data. |

## 7. Data changes & prerequisites

- **M0 (prereq patch, before compass code)**: coordKey migration (position #5); plus the
  three findings that corrupt the compass's inputs if left: #3 (apiMode one-way flip —
  make failure per-zone), #5 (tooltip rescan false-negative caching), #7 (clearActive
  ordering). Small diffs, each headless-testable.
- **convert-poi tool** (with M3): regenerate `data.lua` from HandyNotes_Ascension_POI
  preserving `itemId` (per SOURCES §1 anomalies) → pins get `GetItemIcon` icons and real
  item tooltips; three-way diff against GatherMate2 WorldforgeData while at it.
- The Google Sheet (SOURCES §2) enrichment (object → actual item/slot) is a data-only
  upgrade consumed by pin tooltips and proximity list; join on (zone, object name).

## 8. Milestones (each shippable, in-game testable, small diff)

1. **M0 — foundations**: coordKey migration + findings #3/#5/#7 fixes + found-hook +
   `tests/` headless harness with the stubs CLAUDE.md specifies. *Demo: nothing visible;
   all tests green, progress counts survive migration.*
2. **M1 — the needle**: `zones.lua` + `compass.lua` AUTO mode, stock texture,
   `/treasures compass on|off`. *Demo: needle tracks nearest treasure across a zone;
   caves gray it out; calibration diagnostic prints yard sizes.*
3. **M2 — pins & lock**: `pins.lua` pending/collected + click-to-lock + right-click
   clear. *Demo: click a far pin, compass locks; loot it, compass unlocks to AUTO.*
4. **M3 — rich pins**: itemId enrichment via convert-poi, icons + item tooltips, zone
   progress in the map corner. *Demo: hover shows the actual Worldforged item.*
5. **M4 — the moment**: collect toast + arrived pulse + sound. *Demo: the pickup feels
   like something.*
6. **M5 — polish & reach**: proximity panel; subzone translation (port LootCollector
   tables / GetWorldPosition-derived); custom compass art; optional Routes integration
   ("optimal treasure route" — their TSP already feeds TomTom).

## 9. Risks & open verifications (gating)

- `C_WorldMap.GetWorldPosition` coverage across the 40 zones + subzone maps is
  **unverified** — it is the M1 gate; the diagnostic checklist in `docs/v0.5-findings.md`
  answers it in one login. Fallback path exists either way.
- Subzone map inventory unknown (SOURCES §5 TODO) — bounds M5 effort.
- Needle art: matrix rotation distorts non-square textures; commissioned art must be
  square with known "north" orientation.
- `GetPlayerFacing` in vehicles/taxis on Ascension — untested; worst case the needle is
  wrong while on a taxi (acceptable, document).
- Headless testability: `zones.lua` and the state machine must be loadable with stubbed
  `GetPlayerMapPosition`/`GetPlayerFacing`/`C_WorldMap` — a design constraint, listed so
  reviewers hold the implementation to it.

## 10. Explicitly not building (YAGNI)

Minimap treasure dots (Astrolabe-class problem; HandyNotes_Ascension_POI already serves
users who want them), cross-zone compass targeting (SetClosestWaypoint doesn't do it
either; per-zone is the play pattern), waypoint sharing between players (separate feature
with QuestSync-hardening prerequisites), configuration GUI (slash + SavedVariables until
the option count justifies more).
