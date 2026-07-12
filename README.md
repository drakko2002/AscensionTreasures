# AscensionTreasures

Adventure-assistant addons for **Project Ascension** (WotLK 3.3.5a client, Interface 30300, Lua 5.1):

- **AscensionTreasures** — guides you to Worldforged treasure objects: per-zone TomTom
  waypoints, personal found-progress tracking, automatic pickup detection by loot scanning.
- **QuestSync** — shares party quest logs over addon messages so everyone can see who is
  on which quest; optional strict mode auto-declines quests the leader doesn't have.

Current versions: AscensionTreasures **v0.5**, QuestSync **v0.3**.

## In-game usage

- `/treasures [load] | found | progress | reset | auto on|off | autofound on|off | clear`
- `/questsync` — see the addon's own help output.

## Development

See `CLAUDE.md` for the full project memory (environment constraints, TomTom fork API,
data provenance, roadmap). Short version:

```powershell
.\tools\setup-dev.ps1   # once: install lua5.1 / luac5.1 / luacheck
.\tools\check.ps1       # syntax gate (luac5.1 -p) + luacheck on every change
.\tools\deploy.ps1      # copy addons into the game folder, then /reload in-game
```

Hard rules: Lua 5.1 only (no `C_Timer`, no retail `C_Map`), folder name must equal the
`.toc` filename, all cross-addon calls wrapped in `pcall`, and never "fix" Blizzard's
intentional mapFile typos in `data.lua` ("Aszhara", "Hilsbrad").

## Roadmap

- **Phase 1 (current)** — in-game validation of v0.5: TomTom API mode, auto-found hit
  rate on real Worldforged pickups, false-positive checks near mob loot.
- **Phase 2 — "AscensionCompass"** — a standalone compass whose needle continuously
  points at the nearest pending treasure (Star Compass from *Made in Abyss* as the
  inspiration), own world-map pins with collected/pending states, collect toast,
  proximity list.
