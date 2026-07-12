-- Ascension Treasures v0.5 - per-zone Worldforged loader for TomTom (3.3.5a)
-- Novidades v0.3:
--   * Limpa os waypoints da zona anterior ao trocar de zona (sem acumular lixo)
--   * Marca tesouros como coletados (/treasures found) com persistência (SavedVariables)
--   * Progresso por zona (/treasures progress)
--   * Usa a API do TomTom (AddZWaypoint/RemoveWaypoint) quando disponível,
--     com fallback automático para o slash /way (compatível com o fork do Ascension)

local lastZone   = nil
local activeUIDs = {}   -- [coordKey] = uid TomTom da zona atual (só no modo API)
local apiMode    = nil  -- nil = ainda não testado; true/false depois

-- contexto de loot p/ auto-found (padrão estudado no LootCollector/Detect.lua)
local lootCtx = { x = nil, y = nil, at = 0 }
local LOOT_POS_WINDOW = 15    -- segundos de validade da posição do LOOT_OPENED
local FOUND_RADIUS    = 1.5   -- unidades de mapa (0-100) p/ casar item<->ponto
local wfCache = {}            -- [itemLink] = true/false (tooltip scan)
local retryLink, retryAt = nil, 0

-- ---------------------------------------------------------------- helpers --

local function chat(msg) DEFAULT_CHAT_FRAME:AddMessage(msg) end

local function coordKey(wp)
    return string.format("%.2f:%.2f", wp.x, wp.y)
end

local function db()
    AscensionTreasuresDB = AscensionTreasuresDB or {}
    AscensionTreasuresDB.found = AscensionTreasuresDB.found or {}
    if AscensionTreasuresDB.autoload  == nil then AscensionTreasuresDB.autoload  = true end
    if AscensionTreasuresDB.autofound == nil then AscensionTreasuresDB.autofound = true end
    return AscensionTreasuresDB
end

local function getWayHandler()
    for token, func in pairs(SlashCmdList) do
        local i = 1
        while true do
            local cmd = _G["SLASH_" .. token .. i]
            if not cmd then break end
            if type(cmd) == "string" and string.lower(cmd) == "/way" then
                return func
            end
            i = i + 1
        end
    end
    return nil
end

local function currentZoneKey()
    if SetMapToCurrentZone then SetMapToCurrentZone() end
    return GetMapInfo()   -- e.g. "Teldrassil", "DunMorogh" -- matches data keys
end

-- ------------------------------------------------------- TomTom API layer --

-- Tenta usar a API direta do TomTom; se o fork do Ascension não expuser
-- essas funções, cai para o handler de slash "/way" (comportamento v0.2).
local function detectApi()
    if apiMode ~= nil then return apiMode end
    apiMode = (type(TomTom) == "table"
        and type(TomTom.AddZWaypoint) == "function"
        and type(TomTom.RemoveWaypoint) == "function")
    return apiMode
end

-- O fork do TomTom do Ascension (r240 modificado) resolve a zona via
-- C_WorldMap.GetMapFileByAreaID(z): o parametro z de AddZWaypoint precisa ser
-- o MapAreaID (GetCurrentMapAreaID), NAO o indice de GetCurrentMapZone().
-- Assinatura: AddZWaypoint(c, z, x, y, desc, persistent, minimap, world,
--                          custom_callbacks, silent, crazy)
local function addWaypoint(wp, key)
    if detectApi() and GetCurrentMapAreaID then
        local c, z = GetCurrentMapContinent(), GetCurrentMapAreaID()
        local ok, uid = pcall(TomTom.AddZWaypoint, TomTom, c, z, wp.x, wp.y,
                              wp.desc or "",
                              false,  -- persistent: nao gravar no SV do TomTom
                              true,   -- minimap
                              true,   -- world map
                              nil,    -- callbacks padrao (auto-clear ao chegar)
                              true,   -- silent: sem 1 linha de chat por ponto
                              false)  -- crazy: seta ajustada 1x ao final do load
        if ok and uid then
            activeUIDs[key] = uid
            return true
        end
        -- API falhou em runtime: desliga e usa slash daqui em diante
        apiMode = false
    end
    local way = getWayHandler()
    if not way then return false end
    way(string.format("%s %s %s", tostring(wp.x), tostring(wp.y), wp.desc or ""))
    return true
end

local function clearActive()
    if detectApi() then
        for _, uid in pairs(activeUIDs) do
            pcall(TomTom.RemoveWaypoint, TomTom, uid)
        end
    end
    activeUIDs = {}
end

local function removeOne(key)
    local uid = activeUIDs[key]
    if uid and detectApi() then
        pcall(TomTom.RemoveWaypoint, TomTom, uid)
        activeUIDs[key] = nil
        if TomTom.SetClosestWaypoint then pcall(TomTom.SetClosestWaypoint, TomTom) end
        return true
    end
    return false
end

-- ------------------------------------------------------------ zone loader --

local function loadZone(announce)
    local data = AscensionTreasures_Data or {}
    local key  = currentZoneKey()
    if not key or not data[key] then
        if announce then
            chat("|cffffff00[Treasures]|r No Worldforged listed for this zone"
                .. (key and (" (" .. key .. ")") or "") .. ".")
        end
        return
    end
    if not detectApi() and not getWayHandler() then
        chat("|cffff0000[Treasures]|r TomTom /way not found. Is TomTom enabled?")
        return
    end
    clearActive()
    local found = db().found[key] or {}
    local n, skipped = 0, 0
    for _, wp in ipairs(data[key]) do
        if found[coordKey(wp)] then
            skipped = skipped + 1
        elseif addWaypoint(wp, coordKey(wp)) then
            n = n + 1
        end
    end
    if detectApi() and n > 0 and TomTom.SetClosestWaypoint then
        pcall(TomTom.SetClosestWaypoint, TomTom)   -- seta -> tesouro mais proximo
    end
    local mode = detectApi() and "api" or "/way"
    chat("|cff00ff00[Treasures]|r Loaded " .. n .. " Worldforged in " .. key
        .. (skipped > 0 and (" (" .. skipped .. " já coletados)") or "")
        .. " |cff888888[" .. mode .. "]|r")
end

-- ------------------------------------------------------- found / progress --

local function nearestTreasure(key)
    local data = AscensionTreasures_Data or {}
    if not key or not data[key] then return nil end
    local px, py = GetPlayerMapPosition("player")
    if not px or (px == 0 and py == 0) then return nil end
    px, py = px * 100, py * 100
    local best, bestD
    local found = db().found[key] or {}
    for _, wp in ipairs(data[key]) do
        if not found[coordKey(wp)] then
            local dx, dy = wp.x - px, wp.y - py
            local d = dx * dx + dy * dy
            if not bestD or d < bestD then best, bestD = wp, d end
        end
    end
    return best, bestD and math.sqrt(bestD)
end

local function commitFound(zoneName, wp, dist, auto)
    db().found[zoneName] = db().found[zoneName] or {}
    db().found[zoneName][coordKey(wp)] = true
    chat(string.format("|cff00ff00[Treasures]|r %s: %s (%.1f, %.1f)%s",
        auto and "Coletado (auto)" or "Marcado como coletado",
        wp.desc or "?", wp.x, wp.y,
        dist and string.format(" |cff888888a %.1f un.|r", dist) or ""))
    if not removeOne(coordKey(wp)) then
        loadZone(false)   -- fallback: recarrega a zona sem o coletado
    end
end

local function markFound()
    local key = currentZoneKey()
    local wp, dist = nearestTreasure(key)
    if not wp then
        chat("|cffffff00[Treasures]|r Nenhum tesouro pendente nesta zona.")
        return
    end
    commitFound(key, wp, dist, false)
end

-- ------------------------------------------------- auto-found (loot scan) --
-- Padrão do LootCollector: a posição precisa é a do LOOT_OPENED (na hora em
-- que a janela de loot abre voce esta EM CIMA do objeto); o CHAT_MSG_LOOT
-- chega logo depois. Identificamos Worldforged escaneando o tooltip do item.

local scanTip
local function isWorldforged(link)
    if wfCache[link] ~= nil then return wfCache[link] end
    if not scanTip then
        scanTip = CreateFrame("GameTooltip", "AscTreasuresScanTip", nil,
                              "GameTooltipTemplate")
        scanTip:SetOwner(UIParent, "ANCHOR_NONE")
    end
    scanTip:ClearLines()
    scanTip:SetHyperlink(link)
    local l1 = _G["AscTreasuresScanTipTextLeft1"]
    if l1 and l1:GetText() == "Retrieving item information..." then
        return nil   -- item ainda não está no cache do cliente; tentar de novo
    end
    for i = 2, 6 do
        local fs = _G["AscTreasuresScanTipTextLeft" .. i]
        local txt = fs and fs:GetText()
        if txt and string.find(string.lower(txt), "worldforged", 1, true) then
            wfCache[link] = true
            return true
        end
    end
    wfCache[link] = false
    return false
end

local function tryAutoFound(link)
    if not db().autofound then return end
    local wf = isWorldforged(link)
    if wf == nil then
        retryLink, retryAt = link, GetTime() + 0.6   -- 1 retry qdo tooltip carregar
        return
    end
    if not wf then return end
    local key = currentZoneKey()
    local wp, dist = nearestTreasure(key)
    if not wp then return end
    -- usa a posição capturada no LOOT_OPENED se for recente; senão a atual
    if lootCtx.x and (GetTime() - lootCtx.at) <= LOOT_POS_WINDOW then
        local dx, dy = wp.x - lootCtx.x, wp.y - lootCtx.y
        -- recalcula o mais próximo em relação ao ponto do loot
        local data = AscensionTreasures_Data or {}
        local found = db().found[key] or {}
        local best, bestD
        for _, cand in ipairs(data[key] or {}) do
            if not found[coordKey(cand)] then
                local cdx, cdy = cand.x - lootCtx.x, cand.y - lootCtx.y
                local d = cdx * cdx + cdy * cdy
                if not bestD or d < bestD then best, bestD = cand, d end
            end
        end
        if best then wp, dist = best, math.sqrt(bestD) end
    end
    if dist and dist <= FOUND_RADIUS then
        commitFound(key, wp, dist, true)
    end
end

local function progress()
    local data = AscensionTreasures_Data or {}
    local key = currentZoneKey()
    chat("|cff66ccff== Treasures: progresso ==|r")
    local gTot, gDone = 0, 0
    for zone, pts in pairs(data) do
        local found = db().found[zone] or {}
        local done = 0
        for _, wp in ipairs(pts) do
            if found[coordKey(wp)] then done = done + 1 end
        end
        gTot, gDone = gTot + #pts, gDone + done
        if zone == key or done > 0 then
            chat(string.format("  %s%s|r: %d/%d", zone == key and "|cffffd100" or "|cffffffff",
                zone, done, #pts))
        end
    end
    chat(string.format("  |cff00ff00Total: %d/%d|r", gDone, gTot))
end

-- ----------------------------------------------------------------- events --

local LOOT_SELF_PATTERNS = {}
do
    -- converte as global strings do cliente ("You receive loot: %s") em padrões
    for _, g in ipairs({ LOOT_ITEM_SELF, LOOT_ITEM_PUSHED_SELF, LOOT_ITEM_CREATED_SELF }) do
        if type(g) == "string" then
            local p = g:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)")
            LOOT_SELF_PATTERNS[#LOOT_SELF_PATTERNS + 1] = "^" .. p
        end
    end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("ZONE_CHANGED_NEW_AREA")
f:RegisterEvent("LOOT_OPENED")
f:RegisterEvent("CHAT_MSG_LOOT")
f:SetScript("OnEvent", function(self, event, a1)
    if event == "LOOT_OPENED" then
        local px, py = GetPlayerMapPosition("player")
        if px and (px ~= 0 or py ~= 0) then
            lootCtx.x, lootCtx.y, lootCtx.at = px * 100, py * 100, GetTime()
        end
        return
    elseif event == "CHAT_MSG_LOOT" then
        local msg = a1
        if not msg then return end
        local mine = false
        for _, p in ipairs(LOOT_SELF_PATTERNS) do
            if msg:find(p) then mine = true; break end
        end
        if not mine then return end
        local link = msg:match("|Hitem:%d+:[^|]+|h%[[^%]]+%]|h")
        if link then tryAutoFound(link) end
        return
    end
    if not db().autoload then return end
    local key = currentZoneKey()
    if key and key ~= lastZone then
        lastZone = key
        loadZone(false)
    end
end)
f:SetScript("OnUpdate", function()
    if retryLink and GetTime() >= retryAt then
        local link = retryLink
        retryLink = nil
        tryAutoFound(link)
    end
end)

-- ------------------------------------------------------------------ slash --
-- /treasures            -> (re)carrega os Worldforged da zona atual
-- /treasures found      -> marca o tesouro pendente mais próximo como coletado
-- /treasures progress   -> progresso por zona e total
-- /treasures reset      -> desmarca todos os coletados DA ZONA ATUAL
-- /treasures auto on|off      -> liga/desliga o carregamento automático por zona
-- /treasures autofound on|off -> liga/desliga a detecção automática de coleta
-- /treasures clear            -> limpa TODOS os waypoints do TomTom
SLASH_ASCTREASURES1 = "/treasures"
SlashCmdList["ASCTREASURES"] = function(msg)
    msg = string.lower(msg or "")
    if msg == "clear" then
        clearActive()
        local way = getWayHandler()
        if way then way("reset all") end
        lastZone = nil
        chat("|cffffff00[Treasures]|r Cleared ALL TomTom waypoints.")
    elseif msg == "found" then
        markFound()
    elseif msg == "progress" then
        progress()
    elseif msg == "reset" then
        local key = currentZoneKey()
        if key then
            db().found[key] = nil
            chat("|cffffff00[Treasures]|r Coletados de " .. key .. " desmarcados.")
            loadZone(false)
        end
    elseif msg == "autofound on" then
        db().autofound = true
        chat("|cff00ff00[Treasures]|r auto-found ON (loot Worldforged marca sozinho).")
    elseif msg == "autofound off" then
        db().autofound = false
        chat("|cffffff00[Treasures]|r auto-found OFF.")
    elseif msg == "auto on" then
        db().autoload = true
        chat("|cff00ff00[Treasures]|r auto-load ON.")
    elseif msg == "auto off" then
        db().autoload = false
        chat("|cffffff00[Treasures]|r auto-load OFF.")
    else
        lastZone = currentZoneKey()
        loadZone(true)
    end
end
