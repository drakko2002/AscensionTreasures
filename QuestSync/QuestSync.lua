-- QuestSync v0.3 - share party quest logs so you always know who's on what.
-- Built for small groups (e.g. you + Victor) doing Conquest of Azeroth challenges.
--
-- CORE: broadcasts your quest titles to the party; "/qsync" shows a merged view
--       of who has which quests, and flags quests you have that the leader lacks.
-- OPTIONAL: warns when you accept a quest not on the leader's list; and an
--       experimental strict mode that auto-declines such quests LOCALLY.
--
-- SCOPE (honest): this only reads YOUR quest log and shares it over the party
-- addon channel. It CANNOT enforce anything on the server. "Blocking" only
-- declines a quest on the local client, and only for members running this addon.
-- It is coordination tooling, not automation of gameplay.

local PREFIX   = "QSYNC"
local peers    = {}    -- peers[name]    = { [title]=level, ... }  committed snapshots
local building = {}    -- building[name] = temp table while a snapshot streams in
local strict   = false -- experimental auto-decline (opt-in)
local throttle = 0

local function myName() return (UnitName("player")) end

-- ---------- read own quest log (title-based; robust on 3.3.5a / CoA) ----------
-- No client do Ascension, GetQuestLogTitle retorna questID como 9o valor
-- (ver AddOns/APIDocumentation/Documentation/QuestDocumentation.lua).
-- Sincronizar por ID evita colisao de titulos em quests customizadas.
local function questKey(id, title)
    if id and id > 0 then return "#" .. id end
    return title
end

local function myQuests()
    local list = {}
    for i = 1, GetNumQuestLogEntries() do
        local title, level, _, _, isHeader, _, _, _, questID = GetQuestLogTitle(i)
        if title and not isHeader then
            list[#list + 1] = { title = title, level = level or 0, id = questID or 0 }
        end
    end
    return list
end

-- ---------- broadcast own quest log to the party ----------
-- SendAddonMessage tem limite de 255 bytes (prefixo + \t + corpo). Enviar uma
-- mensagem por quest (~25 msgs de uma vez) arrisca throttle/desconexão em
-- alguns servidores; empacotamos varias quests por mensagem (lotes de ~230B).
local MAXBODY = 230

local function broadcast()
    if GetNumPartyMembers() == 0 then return end
    local list = myQuests()
    SendAddonMessage(PREFIX, "BEGIN", "PARTY")
    local buf = nil
    for _, q in ipairs(list) do
        local entry = q.id .. "\031" .. q.level .. "\031" .. q.title -- US (0x1F)
        if buf and #buf + 1 + #entry > MAXBODY then
            SendAddonMessage(PREFIX, "B2\t" .. buf, "PARTY") -- flush do lote
            buf = nil
        end
        buf = buf and (buf .. "\030" .. entry) or entry     -- RS (0x1E) separa quests
    end
    if buf then SendAddonMessage(PREFIX, "B2\t" .. buf, "PARTY") end
    SendAddonMessage(PREFIX, "END\t" .. #list, "PARTY")
end

-- ---------- receive snapshots from party members ----------
local function onAddonMsg(prefix, msg, _, sender)
    if prefix ~= PREFIX or not sender then return end
    sender = sender:match("^[^-]+") or sender          -- strip realm suffix if any
    if sender == myName() then return end              -- ignore our own echo
    if msg == "BEGIN" then
        building[sender] = {}
    elseif msg:sub(1, 2) == "Q\t" then                     -- compat v0.1
        local title, level = msg:match("^Q\t(.+)\t(%-?%d+)$")
        if title and building[sender] then
            building[sender][title] = { title = title, level = tonumber(level) or 0 }
        end
    elseif msg:sub(1, 2) == "B\t" then                     -- compat lote v0.2
        if building[sender] then
            for entry in string.gmatch(msg:sub(3), "[^\030]+") do
                local title, level = entry:match("^(.+)\031(%-?%d+)$")
                if title then
                    building[sender][title] = { title = title, level = tonumber(level) or 0 }
                end
            end
        end
    elseif msg:sub(1, 3) == "B2\t" then                    -- lote v0.3 (questID)
        if building[sender] then
            for entry in string.gmatch(msg:sub(4), "[^\030]+") do
                local id, level, title = entry:match("^(%d+)\031(%-?%d+)\031(.+)$")
                if title then
                    building[sender][questKey(tonumber(id), title)] =
                        { title = title, level = tonumber(level) or 0 }
                end
            end
        end
    elseif msg:sub(1, 3) == "END" then
        local expected = tonumber(msg:match("END\t(%d+)"))
        local got = building[sender]
        if got then
            local c = 0; for _ in pairs(got) do c = c + 1 end
            if (not expected) or c == expected then
                peers[sender] = got                    -- commit only if complete
            end
        end
        building[sender] = nil
    end
end

-- ---------- leader detection ----------
local function leaderName()
    if GetNumPartyMembers() == 0 then return nil end
    if IsPartyLeader() then return myName() end
    for i = 1, GetNumPartyMembers() do
        if UnitIsPartyLeader("party" .. i) then return (UnitName("party" .. i)) end
    end
    return nil
end

-- ---------- merged view ----------
local function dump(who, tbl)
    local names = {}
    for _, v in pairs(tbl) do names[#names + 1] = v.title or "?" end
    table.sort(names)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd100" .. who .. "|r (" .. #names .. "):")
    for _, t in ipairs(names) do DEFAULT_CHAT_FRAME:AddMessage("   - " .. t) end
end

local function show()
    DEFAULT_CHAT_FRAME:AddMessage("|cff66ccff== QuestSync ==|r")
    local mine = {}
    for _, q in ipairs(myQuests()) do
        mine[questKey(q.id, q.title)] = { title = q.title, level = q.level }
    end
    dump(myName() .. " (you)", mine)
    for name, tbl in pairs(peers) do dump(name, tbl) end
    local ldr = leaderName()
    if ldr and ldr ~= myName() and peers[ldr] then
        local extra = {}
        for k, v in pairs(mine) do
            if not peers[ldr][k] then extra[#extra + 1] = v.title end
        end
        if #extra > 0 then
            table.sort(extra)
            DEFAULT_CHAT_FRAME:AddMessage("|cffff8000Quests you have that " .. ldr ..
                " does NOT:|r " .. table.concat(extra, ", "))
        end
    end
end

-- ---------- events ----------
local f = CreateFrame("Frame")
f:RegisterEvent("CHAT_MSG_ADDON")
f:RegisterEvent("QUEST_LOG_UPDATE")
f:RegisterEvent("PARTY_MEMBERS_CHANGED")
f:RegisterEvent("QUEST_ACCEPTED")
f:RegisterEvent("QUEST_DETAIL")
f:SetScript("OnEvent", function(self, event, a1, a2, a3, a4)
    if event == "CHAT_MSG_ADDON" then
        onAddonMsg(a1, a2, a3, a4)
    elseif event == "QUEST_LOG_UPDATE" or event == "PARTY_MEMBERS_CHANGED" then
        if event == "PARTY_MEMBERS_CHANGED" then
            -- remove snapshots de quem nao esta mais no grupo
            local inParty = {}
            for i = 1, GetNumPartyMembers() do
                local n = UnitName("party" .. i)
                if n then inParty[n] = true end
            end
            for name in pairs(peers) do
                if not inParty[name] then peers[name] = nil; building[name] = nil end
            end
        end
        throttle = 1.5   -- debounce, then broadcast
    elseif event == "QUEST_ACCEPTED" then
        local ldr = leaderName()
        if ldr and ldr ~= myName() and peers[ldr] then
            local title, _, _, _, _, _, _, _, qid
            if a1 then title, _, _, _, _, _, _, _, qid = GetQuestLogTitle(a1) end
            if title and not peers[ldr][questKey(qid, title)]
               and not peers[ldr][title] then                -- fallback p/ peer v0.1/v0.2
                DEFAULT_CHAT_FRAME:AddMessage("|cffff2020[QuestSync] Warning:|r you took \"" ..
                    title .. "\" which is NOT on " .. ldr .. "'s list.")
            end
        end
        throttle = 0.5
    elseif event == "QUEST_DETAIL" then
        if strict then
            local ldr = leaderName()
            if ldr and ldr ~= myName() and peers[ldr] then
                local title = GetTitleText()
                local known = false
                if title then
                    if peers[ldr][title] then known = true end
                    for _, v in pairs(peers[ldr]) do
                        if v.title == title then known = true; break end
                    end
                end
                if title and not known then
                    DEFAULT_CHAT_FRAME:AddMessage("|cffff2020[QuestSync] strict:|r declining \"" ..
                        title .. "\" (not on " .. ldr .. "'s list).")
                    DeclineQuest()
                end
            end
        end
    end
end)

f:SetScript("OnUpdate", function(self, elapsed)
    if throttle > 0 then
        throttle = throttle - elapsed
        if throttle <= 0 then broadcast() end
    end
end)

-- ---------- slash ----------
-- /qsync            -> show merged "who is on what" view
-- /qsync sync       -> force a broadcast of your quest log now
-- /qsync strict on  -> experimental: auto-decline quests not on the leader's list (LOCAL only)
-- /qsync strict off -> turn that off
SLASH_QUESTSYNC1 = "/qsync"
SlashCmdList["QUESTSYNC"] = function(msg)
    msg = string.lower(msg or "")
    if msg == "strict on" then
        strict = true
        DEFAULT_CHAT_FRAME:AddMessage("|cffff8000[QuestSync]|r strict auto-decline ON (local only, experimental).")
    elseif msg == "strict off" then
        strict = false
        DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[QuestSync]|r strict auto-decline OFF.")
    elseif msg == "sync" then
        broadcast()
        DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[QuestSync]|r broadcast sent.")
    else
        show()
    end
end
