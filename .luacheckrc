-- Luacheck config for AscensionTreasures + QuestSync
-- Target: WoW 3.3.5a client (Project Ascension) = Lua 5.1, no 5.2+ features.
std = "lua51"
max_line_length = false
self = false
codes = true

-- Our own SavedVariables / data globals (defined by our addons)
globals = {
    "AscensionTreasuresDB",
    "AscensionTreasures_Data",
    "QuestSyncDB",
    "SlashCmdList",  -- we register handlers into it (field writes)
}

ignore = {
    "11./SLASH_.*",  -- slash-command registration writes SLASH_* globals by design
    "211",           -- unused local variable (common in WoW event handler signatures)
    "212",           -- unused argument (self, event, ... in handlers)
    "213",           -- unused loop variable
}

-- WoW 3.3.5 / Ascension client API surface actually used by the codebase.
-- Extend as new API calls are added; keep alphabetized.
read_globals = {
    -- frames & UI
    "CreateFrame",
    "DEFAULT_CHAT_FRAME",
    "GameTooltip",
    "UIParent",
    -- map & position
    "GetCurrentMapAreaID",
    "GetCurrentMapContinent",
    "GetCurrentMapZone",
    "GetMapInfo",
    "GetPlayerFacing",
    "GetPlayerMapPosition",
    "SetMapByID",
    "SetMapToCurrentZone",
    -- quest log & quest dialog
    "DeclineQuest",
    "GetNumQuestLogEntries",
    "GetQuestLogTitle",
    "GetTitleText",
    "SelectQuestLogEntry",
    -- loot & items
    "GetItemInfo",
    "GetLootSlotInfo",
    "GetNumLootItems",
    -- global strings (loot patterns)
    "LOOT_ITEM_CREATED_SELF",
    "LOOT_ITEM_PUSHED_SELF",
    "LOOT_ITEM_SELF",
    -- party / comms
    "GetNumPartyMembers",
    "GetNumRaidMembers",
    "IsInInstance",
    "IsPartyLeader",
    "SendAddonMessage",
    "UnitInParty",
    "UnitIsPartyLeader",
    "UnitName",
    -- misc
    "GetTime",
    -- cross-addon (optional dependency, always pcall-wrapped)
    "TomTom",
}
