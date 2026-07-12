# Verified API & pattern notes — 2026-07-12 multi-agent source analysis

Ground truth extracted from the live Ascension AddOns pack
(`C:\Ascension\Launcher\resources\ascension-live\Interface\AddOns`). Every fact cites the
actual source; "verify in-game" marks the ones inferred from call sites only.

## TomTom fork (stock r240 + Ascension edits of 2025-10-04)

- `AddZWaypoint(c, z, x, y, desc, persistent, minimap, world, custom_callbacks, silent, crazy)`
  — x/y in 0–100; **z must be an areaID** (resolved via `C_WorldMap.GetMapFileByAreaID(Z)`,
  TomTom.lua:897). Returns **a plain integer uid** (monotonic counter,
  TomTom_Waypoints.lua:37-67), the *existing* uid on duplicate (title+coord), or nil for
  unknown zones. Public registry: `TomTom.waypoints[uid] = {title, coord, x, y, zone}`.
- **Nil-arg defaults are traps**: `persistent` defaults to
  `profile.persistence.savewaypoints` (stock true), `crazy` defaults to
  `profile.arrow.autoqueue` (true — steals the user's arrow). We correctly pass
  `false/…/true(silent)/false(crazy)` in API mode, but the `/way` fallback path hits the
  defaults.
- **Default distance callbacks are ALWAYS installed** (even alongside custom_callbacks,
  TomTom.lua:765-780): `cleardistance` (default 10 yd) → auto-`RemoveWaypoint` on
  approach; `arrival` (15 yd) → ping sound. See v0.5-findings.md cross-cutting risk.
- `RemoveWaypoint(uid)` also edits TomTom's SavedVariables entry. There is **no
  `ClearWaypoints` plural API** — bulk clear is the `/way reset all` confirm-popup path
  (gated on `profile.general.confirmremoveall`).
- `SetClosestWaypoint()` scans **only the current zone's** waypoints (`/cway`). Cross-zone
  "nearest" needs our own scan.
- `/way` handler: `SlashCmdList['TOMTOM_WAY']` (`/way`, `/tway`, `/tomtomway`); parses
  `[zone words] x y [desc]` (fuzzy zone match) or `reset all | reset <zone>`. The fork
  left a **debug `print(msg)` at TomTom.lua:1048** — every `/way` call spams chat.
- `TomTom:WaypointExists(c,z,x,y,desc)` (Ascension addition) is **broken** — inspects one
  arbitrary uid, ignores coords. Rely on AddZWaypoint's idempotent dedupe instead.
- Waypoint sharing precedent: `SendAddonMessage` prefix `TOMTOM2`, payload
  `zone:coord:title` (TomTom.lua:593-613).
- Astrolabe is **not shipped inside TomTom** — it resolves `DongleStub("Astrolabe-0.4")`
  from `HandyNotes/Libs/Astrolabe/` (works only because H < T alphabetically). Disabling
  HandyNotes hard-breaks TomTom. Never assume TomTom loaded; check at PLAYER_LOGIN.

## Compass/needle techniques (Phase 2)

Three rendering options, all proven on this client:

1. **8-arg SetTexCoord rotation matrix** (any square texture; TomTom_Waypoints.lua:74-92):
   ```lua
   local square_half = math.sqrt(0.5)
   local rad_135 = math.rad(135)          -- texture's native orientation offset
   angle = angle + rad_135
   if GetCVar("rotateMinimap") == "1" then angle = angle - GetPlayerFacing() end
   local sin, cos = math.sin(angle) * square_half, math.cos(angle) * square_half
   arrow:SetTexCoord(0.5-sin, 0.5+cos, 0.5+cos, 0.5+sin, 0.5-cos, 0.5-sin, 0.5+sin, 0.5-cos)
   ```
   Rotates corners around texture center; needs a per-texture orientation offset; distorts
   non-square art. Prototype on a stock square texture (e.g.
   `Interface\Minimap\MiniMap-DeadArrow`) before commissioning custom art.
2. **108-cell sprite sheet** (TomTom_CrazyArrow.lua:166-187): `Images/Arrow.blp` 512×512,
   9 columns of 56×42 pre-rotated frames; `cell = floor(angle/2π*108+0.5) % 108`; arrival
   state swaps to `Arrow-UP` (53×70) with a 55-frame spin. Copying the .blp has
   licensing/packaging questions — check TomTom r240's license first.
3. **Hijack API** (TomTom_CrazyArrow.lua:451-520): `TomTom:HijackCrazyArrow(onupdate)`,
   `SetCrazyArrowDirection(angle)` (pre-subtract GetPlayerFacing), `SetCrazyArrowColor`,
   `SetCrazyArrowTitle`, `ReleaseCrazyArrow`. **Conflicts with the roadmap's independence
   requirement** (wayframe is a singleton — hijacking fights the user's own /way
   navigation). Treat as a prototyping/debug tool only.

Bearing math (Astrolabe.lua:793-803): `dir = atan2(xDist, -yDist)`; if dir > 0 then
`2π - dir` else `-dir` → world bearing [0,2π), 0 = north; screen angle =
`bearing - GetPlayerFacing()`. Distance nil across continents / in instances — handle it.
Needle color feedback: `perc = abs((π - abs(angle)) / π)` → red/yellow/green gradient
(CrazyArrow:171-177). TTA: recompute once per second from distance delta.
Dead state to spec: hide/gray the needle when player or target position reads 0,0
(caves/interiors) — several treasures live exactly there.

Also: `references/LootCollector/Modules/Arrow.lua` is a third-party compass-arrow
implementation for this same client — read before building ours.

## Coordinate & distance backbone

- `C_WorldMap.GetWorldPosition(areaID, x, y)` → world/continent yards. Routes' calibration
  pattern (Routes/Data.lua:11-23): corners `(0,0)` vs `(1,1)` give zone yard dimensions at
  runtime — **no shipped size tables needed**. Verify across all 40 zones in-game (see
  findings checklist). Other observed members: `GetMapFileByAreaID`, `GetZoneIDByAreaID`.
- Astrolabe-0.4 (`HandyNotes/Libs/Astrolabe/`, only copy in the tree; zero HereBeDragons
  anywhere): `ComputeDistance` (yards + deltas between any two zone points),
  `PlaceIconOnWorldMap`, `PlaceIconOnMinimap` (rotate-minimap, indoor zoom, edge clamping,
  coroutine-throttled repositioning). Its hardcoded WorldMapSize tables are stock 3.3.5 —
  and Ascension **does** shift some zone coords (pfQuest-ascension patches Stormwind by
  +6.8/+10.1). A/B ComputeDistance vs GetWorldPosition at known points before choosing.
  Embedding it needs Cesar's sign-off (zero-dependency guardrail); vendor all three files
  + DongleStub if adopted (versioned stub avoids collision with HandyNotes' loaded copy).

## World-map pins (own pins, Phase 2)

Zero-dependency route (pfQuest map.lua:840-846 / HandyNotes direct path): pool of 12×12
Button frames parented to `WorldMapButton`, frameLevel `WorldMapButton:GetFrameLevel()+5`,
OVERLAY texture, `SetHeight/SetWidth` (never SetScale — breaks position scaling), anchor:
```lua
pin:SetPoint("CENTER", WorldMapButton, "TOPLEFT",
             (x/100) * WorldMapButton:GetWidth(), -(y/100) * WorldMapButton:GetHeight())
```
Refresh on `WORLD_MAP_UPDATE`, early-out when `not WorldMapButton:IsVisible()`; since our
data is per-zone, draw only when `GetMapInfo()` matches the zone key (skip Astrolabe
translation entirely). Pin pool: `next(cache)` acquire / `pin:Hide(); cache[pin]=true`
release. OnEnter must null out `WorldMapBlobFrame`'s OnUpdate and restore
`WorldMapBlobFrame_OnUpdate` on leave, or quest-blob tooltips flicker-fight ours. Tooltip:
`WorldMapTooltip` on world map, `GameTooltip` on minimap, ANCHOR_LEFT/RIGHT by comparing
`self:GetCenter()` to `UIParent:GetCenter()`. Right-click menu: frame with
`.displayMode="MENU"`, `.initialize=fn`, `ToggleDropDownMenu(1, nil, menu, self, 0, 0)`.
Minimap dots (nice-to-have): GatherMate2 Display.lua:509-550 — distance alpha-fade +
near-range texture swap, `Minimap:GetViewRadius()` (Ascension-custom method).

## APIDocumentation addon

- One file per system under `Documentation\`; grep recipe: `Name = "FuncName"` with
  `-A 25`; events by `LiteralName = "EVENT_NAME"`. In-game: `/api` slash command.
- Covers ONLY the flat classic API — **zero C_* namespaces, zero widget methods, zero
  worldforged/treasure entries**; some entries are stubs (GetMapInfo empty;
  GetPlayerMapPosition returns mistyped). Authoritative for existence/arity, not types.
- Verified: `GetQuestLogTitle` → 9 returns, **questID is 9th** ✓ (QuestDocumentation.lua:672);
  `QUEST_ACCEPTED` payload = questIndex only ✓; `GetQuestID` global not documented (but
  `C_Quest.GetQuestID` is used by ElvUI) ✓; `GetCurrentMapAreaID`/`GetPlayerFacing`/
  `GetPlayerMapPosition` exist ✓; `SendAddonMessage(prefix, msg, type, target)` — **no
  length limit documented anywhere**; CHAT_MSG_ADDON payload = prefix, message, channel,
  sender; `LOOT_OPENED` payload = autoLoot only.
- **C_Timer.After is called bare ~270× by shipped addons with no polyfill found** —
  likely native on Ascension, contradicting our old assumption. Verify `/dump C_Timer`
  (AdiBags still shims it, so implementation may be partial — e.g. no NewTicker).
- Ascension-custom namespaces confirmed by shipped-addon usage: `C_WorldMap`, `C_Quest`,
  `C_Player` (IsInGroup/IsInRaid), `C_MysticEnchant`, `C_CharacterAdvancement`,
  `C_VanityCollection`, `C_Manastorm`, `C_GameRules`, and (heavily) `C_Timer`. A C_* token
  appearing inside Details/WeakAuras retail-port libs is NOT proof of client support.

## Party-sync protocol references (QuestSync hardening)

- **GatherMate2/DataShare.lua:24-60** — cleanest small protocol in the pack: one message
  per event, `'zoneID:coord:nodeType:nodeID'` over AceComm (GUILD/PARTY/RAID), last-message
  dedupe, per-sender deny list. Direct template for "party member found a treasure" sync.
- **AscensionLogsCompanion/Transport/AddonChannel.lua** — production-grade transport:
  single choke-point send, token bucket (8 msg/s, 2 msg/s for 10s after raid join),
  255-byte guard, versioned chunk framing `ALC|CI|v1|session|guid|seq/total|b64`, guarded
  `if RegisterAddonMessagePrefix then` for 3.3.5. Its *inbound* reassembly is TODO stubs —
  design reference only.
- **references/LootCollector/Modules/Comm.lua + DBSync.lua** — community DB sync with
  AceComm/LibDeflate on this client; also ChatThrottleLib in its libs.
- MaloWAscKillLoot abuses payload-in-prefix `SendAddonMessage('MAKL:'..msg, …)` — works on
  Ascension today, nonstandard, don't copy.

## Immersion / UX patterns (Phase 2 nice-to-haves)

- **Collect toast**: SilverDragon announce.lua:71-81 — LibSink message + `PlaySoundFile`
  + `UIFrameFlash(LowHealthFrame)` screen-edge flash. Compare with
  `references/LootCollector/Modules/Toast.lua`.
- **Typewriter text**: Storyline logic.lua:198-211 — `FontString:SetAlphaGradient(pos, 30)`
  advanced in OnUpdate at ~80 chars/s; click-to-skip jumps pos to end. Could flavor
  treasure descriptions.
- **Proximity list**: `references/LootCollector/Modules/ProximityList.lua`; distances via
  ComputeDistance/GetWorldPosition; GatherMate2's alpha-by-distance styling maps to list
  emphasis. Our `nearestTreasure()` loop generalizes (sort by d instead of min).
- **Rare-scan detection paths** (SilverDragon core.lua): mouseover/target checks and
  mob-cache probing via hidden `SetHyperlink('unit:…')` are robust here; its nameplate
  scanning assumes stock nameplates (ElvUI breaks it) — don't copy that path.
- **Route optimization**: Routes (Ascension-ported) runs Ant Colony TSP (TSP.lua, 1098
  lines) over arbitrary point sets and can feed TomTom sequential waypoints — "optimal
  treasure route per zone" could be an integration (expose our pending treasures as a
  Routes source) rather than code we write.

## Datasets

- `HandyNotes_Ascension_POI/Data.lua` (auto-generated 2025-10-03): `[mapFile][packedCoord]
  = {itemId, name}`, packed key = `floor(x*10000+0.5)*10000 + floor(y*10000+0.5)` with x/y
  as 0–1 fractions. ~1875 entries, 40 zones, ~875 real itemIds (rest itemId=0). Malformed
  keys exist (9-digit Silithus `[167011000]`; leading-zero 7-digit keys) — importer must
  guard `floor(id/10000) > 10000`-style overflow and lost leading zeros.
- `GatherMate2_Data/WorldforgeData.lua`: `[zoneID][534] = {10-digit packed coords}`, icon
  534 = `Treasure\worldforged.tga`, labeled "World Interactable". Undecoded/undiffed.
- Our `data.lua`: `[mapFile] = {{x, y, desc}}` 0–100 coords, 40 zones, 1830 points,
  itemId dropped. Enrichment path: re-import preserving itemId (icons + real tooltips).
