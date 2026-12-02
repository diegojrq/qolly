-- Missões concluídas: aba lateral no mapa (e /qolly concluidas) com as missões que este
-- personagem já entregou, separadas por zona, com busca. Seguindo o mapa, mostra só a
-- zona aberta nele, quantas dela você já fez e, se quiser, as que ainda faltam; clicar
-- numa que falta marca no mapa onde pegar.
--
-- O jogo só dá os IDs das concluídas. Nome, nível e zona vêm do banco do QuestMaster
-- (lido em tempo de jogo); sem ele, só o nome que o jogo tiver no cache, sem zonas.
local _, Qolly = ...

local CQ = {}
Qolly.CompletedQuests = CQ

local WIDTH, HEIGHT = 380, 560
local ROW_HEIGHT, HEADER_HEIGHT = 18, 22
-- Largura das abas de outros addons na borda do mapa.
local TAB_GAP = 46
local OTHER = "outras"
local OTHER_NAME = "Classe, profissão e outras"

local db
local panel, tab
local rows, headers = {}, {}
local opened = {}
-- Concluídas agrupadas por zona; nil quando precisa refazer.
local cache

local function Plain(value)
    if value == nil or (Qolly.IsSecret and Qolly.IsSecret(value)) then
        return nil
    end
    return value
end

-- QuestMaster -------------------------------------------------------------------------

local function QM()
    local qm = _G.QuestMaster
    if type(qm) == "table" and type(qm.DB) == "table" and type(qm.DB.GetQuest) == "function" then
        return qm
    end
end

local function Raw(qm, id)
    local data = qm.DB.questData or qm.DB.quests
    return type(data) == "table" and data[id] or nil
end

local function DungeonIndex(qm)
    if type(qm.DB.DungeonIndex) ~= "function" then
        return nil
    end
    local ok, index = pcall(qm.DB.DungeonIndex, qm.DB)
    return ok and type(index) == "table" and index or nil
end

local function MapName(map)
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    return info and Plain(info.name)
end

-- Zona de uma missão: chave, nome. Chave é o mapID da zona, "d<area>" para masmorra ou
-- OTHER (classe, profissão, evento: o banco usa número negativo para esses grupos).
local function ZoneOf(qm, raw, dungeons)
    local schema = qm.DB.questSchema or {}
    local area = raw and raw[schema.qArea or 17]
    if type(area) == "number" and area > 0 then
        local dungeon = dungeons and dungeons.byArea and dungeons.byArea[area]
        if dungeon and dungeon.name then
            return "d" .. (dungeon.areaId or area), dungeon.name
        end
        local ok, map = pcall(qm.DB.GetZoneMapId, qm.DB, area)
        local name = ok and map and MapName(map)
        if name then
            return map, name
        end
    end
    return OTHER, OTHER_NAME
end

local function Info(qm, id)
    if qm then
        local ok, quest = pcall(qm.DB.GetQuest, qm.DB, id)
        if ok and quest then
            return Plain(quest.name), quest.questLevel or quest.minLevel
        end
    end
end

-- Dados ---------------------------------------------------------------------------------

local function Done(id)
    return C_QuestLog.IsQuestFlaggedCompleted(id) == true
end

local function InLog(id)
    local index = C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(id)
    return index ~= nil and index > 0
end

-- IDs das concluídas. Conforme o cliente vem lista ({id, id}) ou mapa ({[id] = true}).
local function CompletedIDs()
    local source
    if C_QuestLog.GetAllCompletedQuestIDs then
        source = C_QuestLog.GetAllCompletedQuestIDs()
    elseif GetQuestsCompleted then
        source = GetQuestsCompleted()
    end
    local ids = {}
    for key, value in pairs(type(source) == "table" and source or {}) do
        local id = (value == true) and key or value
        if type(id) == "number" then
            ids[#ids + 1] = id
        end
    end
    return ids
end

-- { groups = { [key] = { key, name, quests = { {id, name, level} } } }, total, hidden }
-- hidden: marcadores internos do jogo, sem nome em lugar nenhum.
local function Build()
    local qm = QM()
    local dungeons = qm and DungeonIndex(qm)
    local groups, total, hidden = {}, 0, 0
    for _, id in ipairs(CompletedIDs()) do
        local name, level = Info(qm, id)
        if not name and C_QuestLog.GetTitleForQuestID then
            name = Plain(C_QuestLog.GetTitleForQuestID(id))
        end
        if name then
            local key, zone = OTHER, qm and OTHER_NAME or "Missões"
            if qm then
                key, zone = ZoneOf(qm, Raw(qm, id), dungeons)
            end
            local group = groups[key]
            if not group then
                group = { key = key, name = zone, quests = {} }
                groups[key] = group
            end
            group.quests[#group.quests + 1] = { id = id, name = name, level = level, done = true }
            total = total + 1
        else
            hidden = hidden + 1
        end
    end
    return { groups = groups, total = total, hidden = hidden }
end

local function Data()
    if not cache then
        cache = Build()
    end
    return cache
end

-- Missões que contam para a zona (as do QuestMaster: da sua raça e classe, sem diárias
-- nem de evento). nil enquanto o QuestMaster monta a lista, ou sem ele.
local function ZoneList(map)
    local qm = QM()
    local achievements = qm and qm.Achievements
    if type(map) ~= "number" or not (achievements and achievements.ZoneQuests) then
        return nil
    end
    local ok, zones = pcall(achievements.ZoneQuests, achievements)
    if ok and type(zones) == "table" then
        return zones[map] or false
    end
end

-- A zona aberta no mapa, quando "Seguir o mapa" está ligado e ela tem missões.
local function MapZone()
    if db.follow == false or not (WorldMapFrame and WorldMapFrame:IsShown() and WorldMapFrame.GetMapID) then
        return nil
    end
    local map = WorldMapFrame:GetMapID()
    if type(map) ~= "number" then
        return nil
    end
    if Data().groups[map] or ZoneList(map) then
        return map
    end
end

-- Cadeia da missão aberta no diário ----------------------------------------------------
-- Pré-requisitos e sequência vêm do QuestMaster ou, sem ele, do Questie (os dois usam o
-- mesmo formato: 12 = todas antes, 13 = uma delas antes, 22 = a próxima da cadeia).
local CHAIN_KEY = "cadeia"
local CHAIN_MAX = 15

local function Questie()
    local loader = _G.QuestieLoader
    if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then
        return nil
    end
    local ok, questieDB = pcall(loader.ImportModule, loader, "QuestieDB")
    if ok and type(questieDB) == "table" and type(questieDB.GetQuest) == "function" then
        return questieDB
    end
end

local function List(value)
    return type(value) == "table" and value or {}
end

-- { name, level, all = {ids}, any = {ids}, next = id } de uma missão, ou nil.
local function QuestFacts(id)
    local qm = QM()
    if qm then
        local raw = Raw(qm, id)
        if raw then
            local name, level = Info(qm, id)
            return { name = name, level = level, all = List(raw[12]), any = List(raw[13]), next = raw[22] }
        end
    end
    local questieDB = Questie()
    if questieDB then
        local ok, quest = pcall(questieDB.GetQuest, id)
        if ok and type(quest) == "table" then
            return {
                name = Plain(quest.name),
                level = quest.questLevel or quest.requiredLevel,
                all = List(quest.preQuestGroup),
                any = List(quest.preQuestSingle),
                next = quest.nextQuestInChain,
            }
        end
    end
end

local function ChainSource()
    return (QM() and "QuestMaster") or (Questie() and "Questie") or nil
end

-- A missão aberta nos detalhes do diário do mapa.
local function SelectedQuest()
    local details = _G.QuestMapFrame and QuestMapFrame.DetailsFrame
    if not (details and details:IsVisible()) then
        return nil
    end
    local id = (QuestMapFrame_GetDetailQuestID and QuestMapFrame_GetDetailQuestID())
        or (C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest())
    id = Plain(id)
    return type(id) == "number" and id > 0 and id or nil
end

local function ChainEntry(id, facts, role)
    local name = facts and facts.name
    if not name and C_QuestLog.GetTitleForQuestID then
        name = Plain(C_QuestLog.GetTitleForQuestID(id))
    end
    return { id = id, name = name or ("#" .. id), level = facts and facts.level, done = Done(id), inLog = InLog(id), role = role }
end

-- Lista em ordem: os pré-requisitos (dos mais antigos), a missão, e as seguintes.
-- "uma de": quando basta uma, segue pela já feita (ou pela primeira).
local function Chain(id)
    local facts = QuestFacts(id)
    if not facts then
        return nil
    end
    local before, seen = {}, { [id] = true }
    local function Back(questID, depth)
        local info = QuestFacts(questID)
        if not info or depth > CHAIN_MAX then
            return
        end
        local pres = {}
        for _, pre in ipairs(info.all) do
            pres[#pres + 1] = { id = pre }
        end
        if #info.any > 0 then
            local pick = info.any[1]
            for _, pre in ipairs(info.any) do
                if Done(pre) or InLog(pre) then
                    pick = pre
                    break
                end
            end
            pres[#pres + 1] = { id = pick, choice = #info.any > 1 and #info.any or nil }
        end
        for _, pre in ipairs(pres) do
            if type(pre.id) == "number" and pre.id > 0 and not seen[pre.id] then
                seen[pre.id] = true
                Back(pre.id, depth + 1)
                local entry = ChainEntry(pre.id, QuestFacts(pre.id), "antes")
                entry.choice = pre.choice
                before[#before + 1] = entry
            end
        end
    end
    Back(id, 1)
    local list = before
    list[#list + 1] = ChainEntry(id, facts, "esta")
    local nextID, steps = facts.next, 0
    while type(nextID) == "number" and nextID > 0 and not seen[nextID] and steps < CHAIN_MAX do
        seen[nextID] = true
        steps = steps + 1
        local info = QuestFacts(nextID)
        list[#list + 1] = ChainEntry(nextID, info, "depois")
        nextID = info and info.next
    end
    return list, facts
end

-- Onde pegar: mapID, x, y (0-1) do primeiro lugar que o banco conhece.
local function StartPoint(id)
    local qm = QM()
    if not (qm and qm.DB.GetQuestStartLocations) then
        return nil
    end
    local ok, places = pcall(qm.DB.GetQuestStartLocations, qm.DB, id)
    if ok and type(places) == "table" then
        for _, place in ipairs(places) do
            if place.mapId and place.x and place.y and place.x >= 0 and place.y >= 0 then
                return place.mapId, place.x, place.y
            end
        end
    end
end

local function Waypoint(entry)
    local map, x, y
    if entry.start then
        map, x, y = entry.start.map, entry.start.x, entry.start.y
    else
        map, x, y = StartPoint(entry.id)
    end
    if not (map and C_Map and C_Map.SetUserWaypoint and UiMapPoint) then
        return false
    end
    if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(map) then
        return false
    end
    local ok = pcall(function()
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(map, Qolly.WaypointSpot(x, y)))
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
            C_SuperTrack.SetSuperTrackedUserWaypoint(true)
        end
    end)
    if ok then
        Qolly.Print(("Marcado no mapa: %s (%s %.1f, %.1f)."):format(entry.name, MapName(map) or "?", x * 100, y * 100))
    end
    return ok
end

-- O que mostrar: lista de { key, name, quests, done, total }.
local function Groups(only, query)
    local data = Data()
    local list = {}
    local function Matches(entry)
        return query == "" or entry.name:lower():find(query, 1, true) or tostring(entry.id) == query
    end
    local function Add(group, extra, done, total)
        local quests = {}
        for _, entry in ipairs(group and group.quests or {}) do
            if Matches(entry) then
                quests[#quests + 1] = entry
            end
        end
        for _, entry in ipairs(extra or {}) do
            if Matches(entry) then
                quests[#quests + 1] = entry
            end
        end
        if #quests > 0 or only then
            table.sort(quests, function(a, b)
                if a.done ~= b.done then
                    return not a.done
                end
                if (a.level or 0) ~= (b.level or 0) then
                    return (a.level or 0) < (b.level or 0)
                end
                return a.name < b.name
            end)
            list[#list + 1] = {
                key = group and group.key or only,
                name = group and group.name or MapName(only) or "?",
                quests = quests,
                done = done or (group and #group.quests or 0),
                total = total,
            }
        end
    end
    if only then
        local zone = ZoneList(only)
        local missing, done, total = {}, nil, nil
        if zone then
            local qm = QM()
            done, total = 0, #zone
            for _, id in ipairs(zone) do
                if Done(id) then
                    done = done + 1
                elseif db.showMissing then
                    local name, level = Info(qm, id)
                    missing[#missing + 1] = { id = id, name = name or ("#" .. id), level = level, inLog = InLog(id) }
                end
            end
        end
        Add(data.groups[only], missing, done, total)
        return list, zone == nil
    end
    for _, group in pairs(data.groups) do
        Add(group)
    end
    table.sort(list, function(a, b)
        if (a.key == OTHER) ~= (b.key == OTHER) then
            return b.key == OTHER
        end
        return a.name < b.name
    end)
    return list
end

-- Pegar antes de ir ---------------------------------------------------------------------
-- Missões que se pega fora da zona aberta no mapa e que mandam para ela (Qolly.ZoneLeads).
local LEADS_KEY = "antes"
local LEAD_REASON = {
    entrega = "entrega lá",
    objetivo = "objetivo lá",
    zona = "missão da zona",
}
local LEAD_STATUS = {
    entrega = "|cff88aaffentrega lá|r",
    objetivo = "|cff88aaffobjetivo lá|r",
    zona = "|cff88aaffda zona|r",
}

-- Zona aberta no mapa e a área dela no banco do Questie.
local function LeadsZone()
    local leads = Qolly.ZoneLeads
    if db.leads == false or not (leads and leads.Available()) then
        return nil
    end
    if not (WorldMapFrame and WorldMapFrame:IsShown() and WorldMapFrame.GetMapID) then
        return nil
    end
    local map = WorldMapFrame:GetMapID()
    local area = leads.AreaForMap(map)
    if area then
        return map, area
    end
end

-- Texto ---------------------------------------------------------------------------------

local function ShowRowTip(row)
    local entry = row.entry
    if not entry then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(entry.name, 1, 0.82, 0)
    if entry.level then
        GameTooltip:AddLine(("Nível %d"):format(entry.level), 0.8, 0.8, 0.8)
    end
    GameTooltip:AddLine("ID " .. entry.id, 0.6, 0.6, 0.6)
    if entry.lead then
        local start = entry.start
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(("Pegar com %s"):format(start.name), 1, 1, 1)
        GameTooltip:AddLine(("%s  %.1f, %.1f"):format(start.zone, start.x * 100, start.y * 100), 0.8, 0.8, 0.8)
        local why = LEAD_REASON[entry.reason] or entry.reason
        GameTooltip:AddLine(("Leva para %s: %s"):format(panel.leadsName or "a zona", why), 0.6, 0.8, 1)
        local level = UnitLevel("player") or 1
        if entry.required > level then
            GameTooltip:AddLine(("Libera no nível %d"):format(entry.required), 1, 0.4, 0.4)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Qolly.TAG .. "clique: marcar no mapa onde pegar", 0.4, 1, 0.4)
        GameTooltip:Show()
        return
    end
    if entry.role == "antes" then
        GameTooltip:AddLine(entry.choice and ("Pré-requisito (basta uma de %d opções)"):format(entry.choice)
            or "Pré-requisito", 0.6, 0.8, 1)
    elseif entry.role == "depois" then
        GameTooltip:AddLine("Continuação da cadeia", 0.6, 0.8, 1)
    end
    GameTooltip:AddLine(" ")
    if entry.done then
        GameTooltip:AddLine("Concluída.", 0.4, 1, 0.4)
    elseif entry.inLog then
        GameTooltip:AddLine("No seu diário.", 1, 0.82, 0)
    else
        GameTooltip:AddLine("Ainda não feita.", 1, 0.4, 0.4)
        if StartPoint(entry.id) then
            GameTooltip:AddLine(Qolly.TAG .. "clique: marcar no mapa onde pegar", 0.4, 1, 0.4)
        end
    end
    GameTooltip:Show()
end

-- Painel --------------------------------------------------------------------------------

local function Row(index)
    local row = rows[index]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, panel.content)
    row:SetHeight(ROW_HEIGHT)
    row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
    row.highlight:SetAllPoints()
    row.highlight:SetColorTexture(1, 1, 1, 0.08)
    row.level = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.level:SetPoint("LEFT", 8, 0)
    row.level:SetWidth(22)
    row.level:SetJustifyH("LEFT")
    row.status = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.status:SetPoint("RIGHT", -6, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.level, "RIGHT", 2, 0)
    row.name:SetPoint("RIGHT", row.status, "LEFT", -6, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row:SetScript("OnEnter", ShowRowTip)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", function(self)
        local entry = self.entry
        if entry and not entry.done and not entry.inLog and not Waypoint(entry) then
            Qolly.Print("Sem local conhecido para pegar " .. entry.name .. ".")
        end
    end)
    rows[index] = row
    return row
end

local function Header(index)
    local header = headers[index]
    if header then
        return header
    end
    header = CreateFrame("Button", nil, panel.content)
    header:SetHeight(HEADER_HEIGHT)
    header.background = header:CreateTexture(nil, "BACKGROUND")
    header.background:SetAllPoints()
    header.background:SetColorTexture(1, 0.82, 0, 0.12)
    header.text = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    header.text:SetPoint("LEFT", 6, 0)
    header.info = header:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    header.info:SetPoint("RIGHT", -6, 0)
    header:SetScript("OnClick", function(self)
        if self.key == CHAIN_KEY then
            db.chainClosed = not db.chainClosed
            CQ.Refresh()
            return
        end
        if self.key == LEADS_KEY then
            db.leadsClosed = not db.leadsClosed
            CQ.Refresh()
            return
        end
        opened[self.key] = not opened[self.key]
        CQ.Refresh()
    end)
    headers[index] = header
    return header
end

local retry
function CQ.Refresh()
    if not (panel and panel:IsShown()) then
        return
    end
    for _, row in ipairs(rows) do
        row:Hide()
    end
    for _, header in ipairs(headers) do
        header:Hide()
    end
    local query = strtrim(panel.search:GetText() or ""):lower()
    local only = MapZone()
    panel.following = only
    local list, building = Groups(only, query)
    -- O QuestMaster monta a lista das zonas aos poucos: volta quando ela estiver pronta.
    if building and QM() and not retry then
        retry = C_Timer.NewTimer(1, function()
            retry = nil
            Qolly.Safe("missões concluídas", CQ.Refresh)
        end)
    end
    local y, rowIndex, headerIndex = 0, 0, 0
    local width = panel.scroll:GetWidth()

    -- Missão aberta no diário: a cadeia dela no topo.
    local selected = SelectedQuest()
    panel.selected = selected
    if selected and ChainSource() then
        local chain, facts = Chain(selected)
        headerIndex = 1
        local header = Header(1)
        header.key = CHAIN_KEY
        header.background:SetColorTexture(0.3, 0.55, 1, 0.18)
        header:SetPoint("TOPLEFT", 0, -y)
        header:SetWidth(width)
        local title = (facts and facts.name) or Plain(C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(selected))
            or ("#" .. selected)
        header.text:SetText((db.chainClosed and "+ " or "") .. "Cadeia: " .. title)
        local count, doneCount = chain and #chain or 0, 0
        for _, entry in ipairs(chain or {}) do
            if entry.done then
                doneCount = doneCount + 1
            end
        end
        header.info:SetText(count > 1 and ("%d de %d feitas"):format(doneCount, count)
            or (chain and "sem pré-requisito nem sequência" or "fora do banco"))
        header:Show()
        y = y + HEADER_HEIGHT + 2
        if chain and count > 1 and not db.chainClosed then
            for _, entry in ipairs(chain) do
                rowIndex = rowIndex + 1
                local row = Row(rowIndex)
                row.entry = entry
                row:SetPoint("TOPLEFT", 0, -y)
                row:SetWidth(width)
                row.level:SetText(entry.level or "")
                local name = entry.name
                if entry.choice then
                    name = name .. " |cff888888(ou outra)|r"
                end
                if entry.role == "esta" then
                    row.name:SetText("|cffffd200> |r" .. name)
                else
                    row.name:SetText(name)
                end
                if entry.done then
                    row.name:SetTextColor(0.6, 0.6, 0.6)
                    row.status:SetText("|cff66ff66feita|r")
                elseif entry.inLog then
                    row.name:SetTextColor(1, 0.82, 0)
                    row.status:SetText(entry.role == "esta" and "|cffffd200esta|r" or "|cffffd200no diário|r")
                else
                    row.name:SetTextColor(1, 1, 1)
                    row.status:SetText(entry.role == "depois" and "|cff88aaffdepois|r" or "|cffff6666falta|r")
                end
                row:Show()
                y = y + ROW_HEIGHT
            end
        end
        y = y + 8
    end

    -- Zona aberta no mapa: o que pegar fora dela antes de ir para lá.
    local leadsMap, leadsArea = LeadsZone()
    panel.leadsMap = leadsMap
    panel.leadsName = leadsMap and MapName(leadsMap)
    local showingLeads = false
    if leadsMap and query == "" then
        local leads = Qolly.ZoneLeads.Get(leadsArea, function()
            Qolly.Safe("missões concluídas", CQ.Refresh)
        end)
        showingLeads = true
        headerIndex = headerIndex + 1
        local header = Header(headerIndex)
        header.key = LEADS_KEY
        header.background:SetColorTexture(0.3, 0.9, 0.4, 0.16)
        header:SetPoint("TOPLEFT", 0, -y)
        header:SetWidth(width)
        header.text:SetText((db.leadsClosed and "+ " or "") .. "Pegar antes de ir: " .. (panel.leadsName or "?"))
        header.info:SetText(not leads and "procurando..."
            or (#leads == 0 and "nada fora da zona" or ("%d missão(ões)"):format(#leads)))
        header:Show()
        y = y + HEADER_HEIGHT + 2
        if leads and not db.leadsClosed then
            local level = UnitLevel("player") or 1
            local lastZone
            for _, entry in ipairs(leads) do
                if entry.start.zone ~= lastZone then
                    lastZone = entry.start.zone
                    rowIndex = rowIndex + 1
                    local label = Row(rowIndex)
                    label.entry = nil
                    label:SetPoint("TOPLEFT", 0, -y)
                    label:SetWidth(width)
                    label.level:SetText("")
                    label.name:SetText("em " .. lastZone)
                    label.name:SetTextColor(0.55, 0.85, 0.55)
                    label.status:SetText("")
                    label:Show()
                    y = y + ROW_HEIGHT
                end
                rowIndex = rowIndex + 1
                local row = Row(rowIndex)
                row.entry = entry
                row:SetPoint("TOPLEFT", 0, -y)
                row:SetWidth(width)
                row.level:SetText(entry.level or "")
                row.name:SetText("  " .. entry.name)
                if entry.required > level then
                    row.name:SetTextColor(0.6, 0.6, 0.6)
                    row.status:SetText(("|cffff6666nível %d|r"):format(entry.required))
                else
                    row.name:SetTextColor(1, 1, 1)
                    row.status:SetText(LEAD_STATUS[entry.reason] or "")
                end
                row:Show()
                y = y + ROW_HEIGHT
            end
        end
        y = y + 8
    end

    for index, group in ipairs(list) do
        local open = only or query ~= "" or opened[group.key]
        local header = Header(index + headerIndex)
        header.background:SetColorTexture(1, 0.82, 0, 0.12)
        header.key = group.key
        header:SetPoint("TOPLEFT", 0, -y)
        header:SetWidth(width)
        header.text:SetText((open and "" or "+ ") .. group.name)
        if group.total then
            header.info:SetText(("%d de %d"):format(group.done, group.total))
        else
            header.info:SetText(("%d feita(s)"):format(group.done))
        end
        header:Show()
        y = y + HEADER_HEIGHT + 2
        if open then
            for _, entry in ipairs(group.quests) do
                rowIndex = rowIndex + 1
                local row = Row(rowIndex)
                row.entry = entry
                row:SetPoint("TOPLEFT", 0, -y)
                row:SetWidth(width)
                row.level:SetText(entry.level or "")
                row.name:SetText(entry.name)
                if entry.done then
                    row.name:SetTextColor(0.85, 0.85, 0.85)
                    row.status:SetText("|cff66ff66feita|r")
                elseif entry.inLog then
                    row.name:SetTextColor(1, 0.82, 0)
                    row.status:SetText("|cffffd200no diário|r")
                else
                    row.name:SetTextColor(1, 1, 1)
                    row.status:SetText("|cffff6666falta|r")
                end
                row:Show()
                y = y + ROW_HEIGHT
            end
        end
        y = y + 4
    end
    panel.content:SetHeight(math.max(1, y))
    panel.empty:SetText(query ~= "" and "Nenhuma missão com esse nome."
        or (only and "Nenhuma missão desta zona concluída.") or "Nenhuma missão concluída.")
    panel.empty:SetShown(not panel.selected and not showingLeads and (#list == 0 or (only and #list[1].quests == 0)))
    local data = Data()
    local source = QM() and "" or ("  (sem o QuestMaster: sem zonas" .. (Questie() and "; cadeia pelo Questie)" or ")"))
    panel.footer:SetText(("%d missões concluídas neste personagem.%s"):format(data.total, source))
end

local function Host()
    return _G.WorldMapFrame
end

local function Layout()
    local host = Host()
    local open = panel and panel:IsShown()
    if panel and host then
        panel:ClearAllPoints()
        -- Outros addons põem abas de ícone na borda direita do mapa (Questie...): o
        -- painel abre depois delas, para não ficar por baixo.
        panel:SetPoint("TOPLEFT", host, "TOPRIGHT", TAB_GAP, 0)
        panel:SetPoint("BOTTOMLEFT", host, "BOTTOMRIGHT", TAB_GAP, 0)
    end
    if tab and host then
        tab:ClearAllPoints()
        tab:SetPoint("TOPLEFT", open and panel or host, "TOPRIGHT", open and 8 or 0, -170)
        tab:SetActive(open)
    end
end

local function OptionButton(label, key, previous)
    local button = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    button:SetSize(22, 22)
    if previous then
        button:SetPoint("LEFT", previous.label, "RIGHT", 12, 0)
    else
        button:SetPoint("TOPLEFT", panel.title, "BOTTOMLEFT", -2, -4)
    end
    button.label = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    button.label:SetPoint("LEFT", button, "RIGHT", 2, 0)
    button.label:SetText(label)
    button:SetScript("OnShow", function(self)
        self:SetChecked(db[key] and true or false)
    end)
    button:SetScript("OnClick", function(self)
        db[key] = self:GetChecked() and true or false
        CQ.Refresh()
    end)
    return button
end

local function SearchBox()
    local ok, box = pcall(CreateFrame, "EditBox", nil, panel, "SearchBoxTemplate")
    if not ok then
        box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
        box:SetAutoFocus(false)
    end
    box:SetHeight(20)
    box:SetPoint("TOPLEFT", 16, -66)
    box:SetPoint("RIGHT", -14, 0)
    box:HookScript("OnTextChanged", function()
        Qolly.Safe("missões concluídas", CQ.Refresh)
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
    end)
    return box
end

local function CreatePanel()
    local host = Host()
    panel = Qolly.SidePanel(host, "QollyCompletedQuests", "Missões concluídas", WIDTH, function()
        CQ.SetOpen(false)
    end)
    panel:SetHeight(HEIGHT)
    panel:SetClampedToScreen(true)

    local follow = OptionButton("Seguir o mapa", "follow")
    OptionButton("Mostrar as que faltam", "showMissing", follow)

    panel.search = SearchBox()
    panel.scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    panel.scroll:SetPoint("TOPLEFT", 8, -94)
    panel.scroll:SetPoint("BOTTOMRIGHT", -30, 26)
    panel.content = CreateFrame("Frame", nil, panel.scroll)
    panel.content:SetSize(WIDTH - 40, 1)
    panel.scroll:SetScrollChild(panel.content)
    panel.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    panel.empty:SetPoint("CENTER")
    panel.empty:Hide()
    panel.footer = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.footer:SetPoint("BOTTOMLEFT", 12, 8)

    panel:SetScript("OnShow", function()
        Layout()
        CQ.Refresh()
    end)
    panel:SetScript("OnHide", Layout)
    -- Mudou a zona do mapa: a lista acompanha.
    local elapsed = 0
    panel:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        if elapsed < 0.3 then
            return
        end
        elapsed = 0
        if MapZone() ~= panel.following or SelectedQuest() ~= panel.selected or LeadsZone() ~= panel.leadsMap then
            Qolly.Safe("missões concluídas", CQ.Refresh)
        end
    end)
end

function CQ.IsEnabled()
    return db ~= nil and db.enabled ~= false
end

function CQ.Get(key)
    return db ~= nil and db[key] ~= false
end

function CQ.Set(key, on)
    if db then
        db[key] = on and true or false
        CQ.Refresh()
    end
end

function CQ.SetOpen(open)
    if open and not CQ.IsEnabled() then
        Qolly.Print("Missões concluídas: desligado nas configurações.")
        return
    end
    local host = Host()
    if not host then
        return
    end
    if open and not host:IsShown() then
        if ToggleWorldMap then
            ToggleWorldMap()
        else
            ShowUIPanel(host)
        end
    end
    if not panel then
        CreatePanel()
    end
    panel:SetShown(open)
    Layout()
end

local function CreateTab()
    local host = Host()
    if tab or not host or not CQ.IsEnabled() then
        return
    end
    tab = Qolly.SideTab(host, "Interface/Icons/INV_Misc_Book_11", "Missões concluídas",
        "As missões que você já fez, por zona, e as que faltam na zona do mapa.", function()
            CQ.SetOpen(not (panel and panel:IsShown()))
        end)
    host:HookScript("OnShow", Layout)
    Layout()
end

function CQ.SetEnabled(on)
    db.enabled = on and true or false
    if on then
        CreateTab()
    end
    if tab then
        tab:SetShown(CQ.IsEnabled())
    end
    if not CQ.IsEnabled() and panel then
        panel:Hide()
    end
end

-- Eventos -------------------------------------------------------------------------------

local pending = false
local function Later()
    cache = nil
    if pending or not (panel and panel:IsShown()) then
        return
    end
    pending = true
    -- A entrega só aparece como concluída um instante depois do evento.
    C_Timer.After(1, function()
        pending = false
        cache = nil
        Qolly.Safe("missões concluídas", CQ.Refresh)
    end)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("QUEST_TURNED_IN")
events:RegisterEvent("QUEST_ACCEPTED")
events:RegisterEvent("QUEST_REMOVED")
events:SetScript("OnEvent", function(_, event)
    if not db then
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        Qolly.Safe("missões concluídas", CreateTab)
        return
    end
    Later()
end)

Qolly.RegisterModule("concluidas", {
    help = "- missões que você já fez, por zona (aba no mapa)",
    init = function(saved)
        db = saved
        if db.follow == nil then
            db.follow = true
        end
        if db.showMissing == nil then
            db.showMissing = false
        end
        if db.leads == nil then
            db.leads = true
        end
    end,
    command = function()
        CQ.SetOpen(not (panel and panel:IsShown()))
    end,
})
