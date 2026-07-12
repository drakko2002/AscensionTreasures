# AscensionTreasures + QuestSync — Project Memory

Two World of Warcraft addons for **Project Ascension** (custom server, WotLK 3.3.5a
client, Interface 30300, **Lua 5.1**). Developed by Cesar; Victor helps test in-game.

- **AscensionTreasures/** — guides the player to "Worldforged" treasure objects.
  Feeds per-zone waypoints into TomTom, tracks personal progress (SavedVariables),
  auto-detects pickups by scanning loot. Current: **v0.5**.
- **QuestSync/** — shares party quest logs over addon messages so members can see
  who is on which quest; optional strict mode auto-declines quests the leader
  doesn't have. Current: **v0.3**.

Claude (chat) and Cesar built v0.3→v0.5 together; this file carries that context.

## Environment constraints (violating these breaks the addon silently)

- Lua **5.1** only. No `C_Timer`, no `RegisterAddonMessagePrefix`, no retail
  `C_Map`. Use hidden frames with `OnUpdate` for timers. Validate every touched
  file with `luac5.1 -p` before considering a change done.
- One folder per addon; **folder name must equal the .toc filename** or the
  client silently ignores the addon (this bug shipped once — never again).
- The authoritative API reference is the **APIDocumentation** addon in the user's
  AddOns folder (Blizzard-style docs ported to 3.3.5 by Ascension). Check it
  before assuming any function signature exists. Verified facts we rely on:
  - `GetQuestLogTitle(i)` returns **questID as the 9th value** (Ascension custom).
  - `QUEST_ACCEPTED` payload = questIndex. `GetQuestID()` is **not** documented —
    don't rely on it (that's why strict mode compares titles).
  - `GetCurrentMapAreaID()` and `GetPlayerFacing()` exist.
- Zone keys in data.lua are 3.3.5 `GetMapInfo()` mapFile names **including
  Blizzard's intentional typos** ("Aszhara", "Hilsbrad"). Never "fix" them.
- `SendAddonMessage` hard limit: 255 bytes (prefix + tab + body). QuestSync
  batches multiple quests per message to respect it; keep it that way.

## The TomTom fork gotcha (most important lesson of this project)

Ascension ships a **modified TomTom r240**. Its API differs from stock wrath TomTom:

- `TomTom:AddZWaypoint(c, z, x, y, desc, persistent, minimap, world,
  custom_callbacks, silent, crazy)` — **z must be the MapAreaID from
  `GetCurrentMapAreaID()`**, not the `GetCurrentMapZone()` index. The fork
  resolves it via `C_WorldMap.GetMapFileByAreaID(z)`. Wrong z = nil return or
  waypoints in the wrong zone. Returns a uid table; duplicate desc+coord returns
  the existing uid.
- We call it with `persistent=false, silent=true, crazy=false`, then
  `TomTom:SetClosestWaypoint()` once per zone load so the arrow points at the
  nearest treasure without thrashing.
- `TomTom:RemoveWaypoint(uid)` for individual removal (we track
  `activeUIDs[coordKey] = uid`).
- Fallback path: if the API is missing/fails, we locate the `/way` slash handler
  by scanning `SlashCmdList` and feed `"x y desc"` strings (no uid tracking in
  that mode). Never let a missing TomTom throw — degrade with a chat notice.
- Wrap all cross-addon calls in `pcall`.
- Reference source lives in the user's AddOns folder: `TomTom/TomTom.lua`
  (ground truth), `TomTom_CrazyArrow.lua` (needle rotation reference for Phase 2).

## Data provenance (data.lua)

- 1830 points across 40 Eastern Kingdoms/Kalimdor zones. Format:
  `AscensionTreasures_Data[mapFile] = { {x=?, y=?, desc="?"}, ... }`, coords 0–100.
- Converted from `HandyNotes_Ascension_POI/Data.lua` (coord-packed keys
  `XXXXYYYY` = x·100, y·100). Known source quirks already handled:
  - Coords with 3 decimals were packed ×1000 → 9-digit keys; we divided x by 10
    (5 entries fixed). Watch for this if re-importing.
  - Two malformed keys encoding negative y (`[4500-140]`, `[4310-150]`) were
    dropped intentionally.
  - 43 exact duplicates removed. **Same-coord different-name entries are
    legitimate stacked objects — keep them.**
- Don't reformat data.lua wholesale (diff noise). `desc` is the ground-object
  name, not the item it contains.
- Enrichment TODO: Google Sheet "World Forge Item List" maps object name → real
  item name/type/slot; could enrich descs/tooltips later.

## Current implementation notes

- **core.lua v0.5**: auto-load on `PLAYER_ENTERING_WORLD` /
  `ZONE_CHANGED_NEW_AREA` (guarded by lastZone); clears previous zone's uids;
  SavedVariables `AscensionTreasuresDB = { found={ [zone]={ [coordKey]=true } },
  autoload, autofound }`; coordKey = `"%.2f:%.2f"`.
- **Auto-found** (pattern learned from LootCollector's Detect.lua):
  `LOOT_OPENED` snapshots player position (×100, 15s validity — that's when
  you're standing on the object); `CHAT_MSG_LOOT` filtered to self-loot via
  `LOOT_ITEM_SELF` / `LOOT_ITEM_PUSHED_SELF` / `LOOT_ITEM_CREATED_SELF` global
  strings converted to patterns; item link scanned with a hidden GameTooltip for
  the "worldforged" line (cached per link; one 0.6s retry when tooltip says
  "Retrieving item information..."); nearest pending treasure within
  `FOUND_RADIUS = 1.5` map units of the loot position gets committed and its
  single waypoint removed.
- Slash: `/treasures [load] | found | progress | reset | auto on|off |
  autofound on|off | clear`.
- **QuestSync v0.3**: batched `B2\t` frames (entries `id\031level\031title`,
  records separated by `\030`, BEGIN/END framing); parses legacy `Q\t` (v0.1)
  and `B\t` (v0.2) for backward compat; quest key = `"#"..questID` with title
  fallback; peers pruned on `PARTY_MEMBERS_CHANGED`; 1.5s debounce.

## Dev & test workflow

- Syntax gate: `luac5.1 -p <file>` on every change.
- Headless smoke tests: run `lua5.1` with stubbed WoW API — stub
  `DEFAULT_CHAT_FRAME`, `CreateFrame` (capture OnEvent/OnUpdate), `TomTom`
  (replicate fork semantics: **AddZWaypoint returns nil for unknown areaID**),
  `GetPlayerMapPosition`, loot global strings; `dofile` data.lua + core.lua and
  drive events by calling the captured handler. If a `tests/` folder exists,
  follow its pattern; if not, creating one is welcome.
- In-game loop: edit → `/reload` → check with `/console scriptErrors 1` on.
  SavedVariables land in `WTF/Account/<acct>/SavedVariables/AscensionTreasuresDB.lua`.
- Reference addons available locally (read-only study material): TomTom,
  APIDocumentation, LootCollector (Detect/Toast/ProximityList patterns),
  HandyNotes 1.1.5 (pin recycling), HandyNotes_Ascension_POI (data source).
  Adjust paths in prompts to wherever Cesar keeps them.

## Roadmap / intentions

**Phase 1 — functionality closeout (current).** Validate v0.5 in-game: does API
mode report `[api]`? Auto-found hit rate on real Worldforged pickups? False
positives near mob loot? Handle treasures whose items lack the "worldforged"
tooltip line (manual `/treasures found` is the fallback; investigate cases as
reported). Only then move to Phase 2.

**Phase 2 — aesthetics: "AscensionCompass"** (inspired by the Star Compass from
Made in Abyss). Intentions:
- A standalone compass frame whose needle continuously points to the **nearest
  pending treasure**. Bearing = atan2 of (treasure − player) vs
  `GetPlayerFacing()`; needle rotation via the SetTexCoord rotation-matrix
  technique — reference implementation in `TomTom_CrazyArrow.lua`.
- **Deliberately independent from TomTom's arrow**: TomTom keeps quest/general
  navigation duty; the compass owns treasure tracking. Once the compass ships,
  TomTom becomes optional for treasures.
- Own world-map pins (pin-recycling pattern from HandyNotes.lua) with
  collected/pending visual states; **clicking a pin sets the compass target**
  (overrides "nearest" until reached or cleared).
- Nice-to-haves: collect toast (reference: LootCollector Toast.lua), proximity
  list panel (reference: LootCollector ProximityList.lua).

## Conventions & guardrails

- Zero hard dependencies by design — no Ace3/libs unless a concrete need is
  agreed with Cesar first.
- User-facing chat strings: short, `|cff...|r` colored, prefixed `[Treasures]`
  / `[QuestSync]`. Codebase currently mixes PT-BR and EN in comments/strings —
  keep each file internally consistent; don't mass-translate without asking.
- Keep changes small and reviewable; Cesar tests in-game between iterations.
- When unsure about a client API, check APIDocumentation first, TomTom source
  second — never assume retail or stock-wrath behavior.
