-- XP para entregar: soma o XP das missões completas no diário (prontas para entregar),
-- pinta esse pedaço na barra de experiência original e diz em que nível e % você fica
-- depois de entregar tudo. O mouse em cima lista as missões, da que dá mais XP.
local _, Qolly = ...

local QX = {}
Qolly.QuestXP = QX

local db
local layer, overlay, label, hooked
local pending, ready = 0, {}

-- XP para passar de cada nível no clássico. Só a proporção entre níveis é usada: o
-- total do nível atual vem do jogo (UnitXPMax), que já tem as taxas do Forever.
local LEVEL_XP = {
    400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600,
    8800, 10100, 11400, 12900, 14400, 16000, 17700, 19400, 21300, 23200,
    25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400,
    50800, 54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700,
    95800, 101000, 106300, 111800, 117500, 123200, 129100, 135100, 141200, 147500,
    153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800,
}
local MAX_LEVEL = 60
local GOLD = "|cffffd100"

local function Plain(value)
    if value == nil or Qolly.IsSecret(value) then
        return nil
    end
    return value
end

local function Short(n)
    n = math.floor(n + 0.5)
    if n >= 10000 then
        return ("%.1fk"):format(n / 1000)
    end
    return tostring(n)
end

-- XP de uma missão do diário. O jogo só responde pela missão selecionada no diário,
-- então ela é selecionada por um instante e a seleção do jogador volta. Guardado por
-- nível: o mesmo XP não é perguntado de novo a cada atualização.
local cache, cacheLevel = {}, nil
local RETRY = 30

local function Select(index, questID)
    if SelectQuestLogEntry then
        SelectQuestLogEntry(index)
    elseif C_QuestLog.SetSelectedQuest then
        C_QuestLog.SetSelectedQuest(questID)
    end
end

local function Selected()
    if GetQuestLogSelection then
        return GetQuestLogSelection(), "index"
    end
    if C_QuestLog.GetSelectedQuest then
        return C_QuestLog.GetSelectedQuest(), "quest"
    end
end

local function QuestXPOf(index, questID)
    local level = UnitLevel("player")
    if level ~= cacheLevel then
        cache, cacheLevel = {}, level
    end
    -- Missão que respondeu 0 (recompensa ainda não carregada) só é perguntada de novo
    -- depois de um tempo: selecionar no diário dispara QUEST_LOG_UPDATE de novo.
    local known = cache[questID]
    if known and (known.xp > 0 or GetTime() - known.at < RETRY) then
        return known.xp
    end
    if type(GetQuestLogRewardXP) ~= "function" then
        return 0
    end
    local before, kind = Selected()
    Select(index, questID)
    local ok, xp = pcall(GetQuestLogRewardXP)
    if before and before ~= 0 then
        if kind == "index" then
            SelectQuestLogEntry(before)
        else
            C_QuestLog.SetSelectedQuest(before)
        end
    end
    xp = ok and Plain(xp) or nil
    xp = type(xp) == "number" and xp > 0 and xp or 0
    cache[questID] = { xp = xp, at = GetTime() }
    return xp
end

local function IsReady(info)
    if Plain(info.isComplete) == true or Plain(info.isComplete) == 1 then
        return true
    end
    if C_QuestLog.ReadyForTurnIn then
        local ok, value = pcall(C_QuestLog.ReadyForTurnIn, info.questID)
        if ok and Plain(value) == true then
            return true
        end
    end
    if C_QuestLog.IsComplete then
        local ok, value = pcall(C_QuestLog.IsComplete, info.questID)
        return ok and Plain(value) == true
    end
    return false
end

local function Scan()
    local total, list = 0, {}
    for index = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(index)
        local questID = info and Plain(info.questID)
        if info and not Plain(info.isHeader) and type(questID) == "number" and questID > 0 and IsReady(info) then
            local xp = QuestXPOf(index, questID)
            if xp > 0 then
                total = total + xp
                list[#list + 1] = { name = Plain(info.title) or ("missão " .. questID), xp = xp }
            end
        end
    end
    table.sort(list, function(a, b) return a.xp > b.xp end)
    return total, list
end

-- Nível e fração depois de somar o XP. Os próximos níveis seguem a proporção do clássico.
function QX.Projection(extra)
    local level = UnitLevel("player")
    local xp, max = Plain(UnitXP("player")) or 0, Plain(UnitXPMax("player")) or 0
    if max <= 0 then
        return level, 0
    end
    xp = xp + extra
    while xp >= max and level < MAX_LEVEL do
        xp = xp - max
        local now, nextLevel = LEVEL_XP[level], LEVEL_XP[level + 1]
        max = (now and nextLevel) and max * nextLevel / now or max
        level = level + 1
    end
    if level >= MAX_LEVEL then
        return MAX_LEVEL, 0
    end
    return level, xp / max
end

-- Barra ------------------------------------------------------------------------------------

-- A barra de XP muda de nome entre versões da interface; procura a StatusBar que mostra
-- o XP do jogador (máximo = UnitXPMax).
local function FindBar(frame, depth)
    if not frame or depth > 5 then
        return nil
    end
    if frame.GetObjectType and frame:GetObjectType() == "StatusBar" then
        local ok, low, high = pcall(frame.GetMinMaxValues, frame)
        local max = Plain(UnitXPMax("player"))
        if ok and Plain(high) and max and high == max and frame:IsVisible() then
            return frame
        end
    end
    for _, child in ipairs({ frame:GetChildren() }) do
        local found = FindBar(child, depth + 1)
        if found then
            return found
        end
    end
end

local function XPBar()
    if _G.MainMenuExpBar then
        return _G.MainMenuExpBar
    end
    for _, root in ipairs({ _G.MainStatusTrackingBarContainer, _G.StatusTrackingBarManager }) do
        local bar = root and FindBar(root, 0)
        if bar then
            return bar
        end
    end
end

-- "35%", ou com uma casa quando é pouco: "0.7%" em vez de um "0%" que parece erro.
local function Percent(fraction)
    local value = fraction * 100
    if value < 10 then
        return ("%.1f%%"):format(math.floor(value * 10) / 10)
    end
    return ("%d%%"):format(value)
end

local function ShowTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(Qolly.TAG .. "XP para entregar")
    local level, fraction = QX.Projection(pending)
    GameTooltip:AddDoubleLine(("%d missões completas"):format(#ready), Short(pending) .. " XP", 1, 1, 1, 1, 0.82, 0)
    GameTooltip:AddDoubleLine("Entregando tudo, você fica", ("nível %d e %s"):format(level, Percent(fraction)),
        1, 1, 1, 0.4, 1, 0.4)
    GameTooltip:AddLine(" ")
    for index, quest in ipairs(ready) do
        if index > 20 then
            GameTooltip:AddLine(("... e mais %d"):format(#ready - 20), 0.6, 0.6, 0.6)
            break
        end
        GameTooltip:AddDoubleLine(quest.name, Short(quest.xp), 0.9, 0.9, 0.9, 1, 0.82, 0)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("O XP é o que o jogo mostra na missão, já com as taxas e buffs.", 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

local function Paint()
    if not db or db.enabled == false or UnitLevel("player") >= MAX_LEVEL then
        if overlay then
            overlay:Hide()
            label:Hide()
        end
        return
    end
    local bar = XPBar()
    if not bar then
        return
    end
    if not overlay then
        -- Num frame próprio acima da barra: os enfeites dela (borda, texto) são frames
        -- filhos e cobririam uma textura posta direto nela.
        layer = CreateFrame("Frame", nil, bar)
        layer:SetAllPoints(bar)
        overlay = layer:CreateTexture(nil, "OVERLAY")
        overlay:SetColorTexture(1, 0.75, 0.1, 0.6)
        label = CreateFrame("Frame", "QollyQuestXP", UIParent)
        label:SetFrameStrata("HIGH")
        label:SetHeight(16)
        label.text = label:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label.text:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
        label.text:SetPoint("RIGHT")
        label:EnableMouse(true)
        label:SetScript("OnEnter", ShowTip)
        label:SetScript("OnLeave", GameTooltip_Hide)
    end
    if layer:GetParent() ~= bar then
        layer:SetParent(bar)
        layer:SetAllPoints(bar)
    end
    layer:SetFrameLevel(bar:GetFrameLevel() + 10)
    if not hooked then
        hooked = true
        bar:HookScript("OnSizeChanged", function()
            Qolly.Safe("xp para entregar", Paint)
        end)
    end
    local xp, max = Plain(UnitXP("player")) or 0, Plain(UnitXPMax("player")) or 0
    if pending <= 0 or max <= 0 then
        overlay:Hide()
        label:Hide()
        return
    end
    local width = bar:GetWidth()
    local start = width * math.min(1, xp / max)
    local size = width * math.min(1, (xp + pending) / max) - start
    overlay:ClearAllPoints()
    overlay:SetPoint("TOPLEFT", bar, "TOPLEFT", start, 0)
    overlay:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", start, 0)
    overlay:SetWidth(math.max(1, size))
    overlay:SetShown(size > 0)

    local level, fraction = QX.Projection(pending)
    label.text:SetText(("%sentregar %s XP|r  ||  lvl %d + %s"):format(GOLD, Short(pending), level, Percent(fraction)))
    label:ClearAllPoints()
    label:SetPoint("BOTTOMRIGHT", bar, "TOPRIGHT", -4, 1)
    label:SetWidth(label.text:GetStringWidth() + 4)
    label:Show()
end

function QX.Refresh()
    if not db then
        return
    end
    pending, ready = Scan()
    Paint()
end

function QX.IsEnabled()
    return db ~= nil and db.enabled ~= false
end

function QX.SetEnabled(on)
    db.enabled = on and true or false
    QX.Refresh()
end

-- Eventos ------------------------------------------------------------------------------

local queued = false
local function Queue()
    if queued then
        return
    end
    queued = true
    C_Timer.After(0.5, function()
        queued = false
        Qolly.Safe("xp para entregar", QX.Refresh)
    end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "PLAYER_XP_UPDATE",
    "PLAYER_LEVEL_UP", "UPDATE_EXHAUSTION" }) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LEVEL_UP" then
        cache = {}
    end
    Queue()
end)

local function Command()
    QX.Refresh()
    if pending <= 0 then
        Qolly.Print("Nenhuma missão completa esperando entrega.")
        return
    end
    local level, fraction = QX.Projection(pending)
    Qolly.Print(("%d missões completas, %s XP. Entregando tudo: nível %d e %s."):format(
        #ready, Short(pending), level, Percent(fraction)))
end

Qolly.RegisterModule("entregar", {
    help = "XP das missões completas e o nível depois de entregar",
    command = Command,
    init = function(moduleDB)
        db = moduleDB
    end,
})
