-- Caçada: missões de achar um bicho específico ("PROCURA-SE: Califa Escorpicada"). O
-- Qolly tira do banco do QuestMaster quem você precisa achar e:
--   * mostra um aviso com o botão "Mirar": cada clique (ou a tecla do atalho) faz
--     /targetexact em cada procurado;
--   * quando a placa de nome de um deles aparece, toca um som e avisa no meio da tela;
--     mirando pelo botão, ele ganha uma caveira.
-- Mirar sozinho, sem clique, o jogo não deixa addon fazer: por isso o botão e o atalho.
--
-- Entra como procurado o bicho de um objetivo com no máximo MAX_PER_QUEST bichos possíveis
-- (o que dropa o item da missão, ou o que precisa morrer). Missão de "mate 10 lobos"
-- não entra: são muitos e qualquer um serve. /qolly cacar <nome> põe um à mão.
local _, Qolly = ...

local Hunt = {}
Qolly.Hunt = Hunt

local db
local MAX_PER_QUEST = 2
-- Mesmo bicho só toca de novo depois disso (segundos).
local ALERT_AGAIN = 90
local SKULL = 8

local function Plain(value)
    if value == nil or Qolly.IsSecret(value) then
        return nil
    end
    return value
end

local function QM()
    local qm = _G.QuestMaster
    if type(qm) == "table" and type(qm.DB) == "table"
        and type(qm.DB.GetQuest) == "function" and type(qm.DB.GetNPC) == "function" then
        return qm
    end
end

local function IsComplete(questID)
    if C_QuestLog.IsComplete then
        local ok, value = pcall(C_QuestLog.IsComplete, questID)
        return ok and Plain(value) == true
    end
    return false
end

-- Lista do banco ({ {id, texto}, ... } ou { id, id }) -> ids.
local function Ids(list)
    local out = {}
    if type(list) ~= "table" then
        return out
    end
    for _, entry in pairs(list) do
        local id = type(entry) == "table" and entry[1] or entry
        if type(id) == "number" then
            out[#out + 1] = id
        end
    end
    return out
end

-- Missão de achar um: todo objetivo que falta pede 1 só ("0/1 Cabeça da Califa").
-- "Mate 8 Moitagulhas" fica de fora: qualquer um serve e tocaria a cada placa.
local function WantsOne(questID)
    local ok, objectives = pcall(C_QuestLog.GetQuestObjectives, questID)
    if not ok or type(objectives) ~= "table" or #objectives == 0 then
        return false
    end
    local any = false
    for _, objective in ipairs(objectives) do
        if not Plain(objective.finished) then
            if Plain(objective.numRequired) ~= 1 then
                return false
            end
            any = true
        end
    end
    return any
end

-- Bichos que a missão pede para achar: nome -> título da missão.
local function QuestTargets(qm, questID, title, out)
    if not WantsOne(questID) then
        return
    end
    local ok, quest = pcall(qm.DB.GetQuest, qm.DB, questID)
    local goals = ok and quest and quest.objectives
    if type(goals) ~= "table" then
        return
    end
    local npcs = {}
    for _, id in ipairs(Ids(goals[1])) do
        npcs[id] = true
    end
    if type(qm.DB.GetItem) == "function" then
        for _, itemID in ipairs(Ids(goals[3])) do
            local okItem, item = pcall(qm.DB.GetItem, qm.DB, itemID)
            local droppers = okItem and item and Ids(item.droppedBy) or {}
            if #droppers <= MAX_PER_QUEST then
                for _, id in ipairs(droppers) do
                    npcs[id] = true
                end
            end
        end
    end
    local count = 0
    for _ in pairs(npcs) do
        count = count + 1
    end
    if count == 0 or count > MAX_PER_QUEST then
        return
    end
    for id in pairs(npcs) do
        local okNpc, npc = pcall(qm.DB.GetNPC, qm.DB, id)
        local name = okNpc and npc and npc.name
        -- Com dois possíveis, só os de elite/raro (o outro costuma ser bicho comum).
        local special = count == 1 or (okNpc and npc and type(npc.rank) == "number" and npc.rank > 0)
        if special and type(name) == "string" and name ~= "" then
            out[name] = title
        end
    end
end

-- Todos os procurados agora: nome -> de onde veio (título da missão ou "à mão").
local function Targets()
    local out = {}
    local qm = QM()
    if qm and db.auto ~= false then
        for index = 1, C_QuestLog.GetNumQuestLogEntries() do
            local info = C_QuestLog.GetInfo(index)
            local questID = info and Plain(info.questID)
            if info and not Plain(info.isHeader) and type(questID) == "number" and questID > 0
                and not IsComplete(questID) then
                QuestTargets(qm, questID, Plain(info.title) or ("missão " .. questID), out)
            end
        end
    end
    -- Sem o QuestMaster (ou fora do banco dele): o nome no título "PROCURA-SE: X".
    for index = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(index)
        local title = info and not Plain(info.isHeader) and Plain(info.title)
        local questID = info and Plain(info.questID)
        if type(title) == "string" and questID and not IsComplete(questID) then
            local name = title:match("^PROCURA%-SE:%s*(.-)%s*$") or title:match("^WANTED:%s*(.-)%s*$")
            if name and name ~= "" and not out[name] then
                out[name] = title
            end
        end
    end
    for name in pairs(db.manual) do
        out[name] = "à mão"
    end
    -- Ignorado (fechou o aviso) que saiu da lista volta a valer da próxima vez.
    for name in pairs(db.ignore) do
        if out[name] then
            out[name] = nil
        else
            db.ignore[name] = nil
        end
    end
    return out
end

-- Aviso e botão ----------------------------------------------------------------------

local notice, button
local current = {}
local pending = false

-- Objetivo cujo bicho não está no mapa: ele nasce quando você usa o item da missão no
-- cadáver de outro. O botão mira nesse outro, vivo ou morto (o cadáver é o que serve).
local CORPSE_ALIASES = {
    -- Espíritos Guinchadores (Feralas): o Ramo de Yeh'kinya no cadáver.
    ["Espírito Guinchador"] = { "Guinchador do Vale", "Guinchador Errante do Vale" },
    ["Screecher Spirit"] = { "Vale Screecher", "Rogue Vale Screecher" },
}

-- Nome -> lista do que mirar de fato e se cadáver serve.
local function Aim(name)
    local alias = CORPSE_ALIASES[name]
    if alias then
        return alias, true
    end
    return { name }, false
end
Hunt.Aim = Aim

local MAX_PLATES = 8

-- Placas de nome visíveis de bichos vivos com um desses nomes (placa some quando o
-- bicho morre): tokens "nameplateN".
local function LivePlates(wanted)
    local tokens = {}
    if not (C_NamePlate and C_NamePlate.GetNamePlates) then
        return tokens
    end
    local ok, plates = pcall(C_NamePlate.GetNamePlates)
    if not ok or type(plates) ~= "table" then
        return tokens
    end
    for _, plate in ipairs(plates) do
        local token = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
        token = Plain(token)
        if type(token) == "string" and #tokens < MAX_PLATES then
            local name = Plain(UnitName(token))
            if name and wanted[name] and not Plain(UnitIsDead(token)) then
                tokens[#tokens + 1] = token
            end
        end
    end
    return tokens
end

-- Macro de mirar que prefere bicho vivo. /targetexact pega o mais perto com o nome,
-- vivo ou morto (e o mais perto costuma ser o cadáver que você acabou de matar).
-- Com vários nomes, cada /targetexact só roda enquanto não há alvo ([noexists]): o
-- primeiro nome com um bicho vivo perto fica, em vez de o último nome passar por cima;
-- cadáver é largado logo em seguida. Se nenhum serviu (o mais perto de cada nome era
-- cadáver), as placas de nome vivas com os nomes entram. Os nomes de CORPSE_ALIASES
-- aceitam cadáver.
-- Placas mudam: a macro é refeita a cada segundo fora de combate.
-- start: por qual nome começar (a rotação: cada clique começa num nome diferente).
local MACRO_LIMIT = 1000
local function Rotated(list, start)
    local out, count = {}, #list
    for at = 0, count - 1 do
        out[#out + 1] = list[(start - 1 + at) % count + 1]
    end
    return out
end

local function TargetMacro(names, start)
    names = Rotated(names, start or 1)
    local lines, wanted, corpseLines = { "/cleartarget" }, {}, {}
    local size = #lines[1]
    local function Add(line, into)
        if size + #line + 1 > MACRO_LIMIT then
            return false
        end
        size = size + #line + 1
        into = into or lines
        into[#into + 1] = line
        return true
    end
    local skull = ("/tm [@target,exists,nodead,harm] %d"):format(SKULL)
    local stop = "/stopmacro [exists]"
    size = size + 2 * (#skull + 1) + #stop + 1  -- reservado para o fim
    for _, name in ipairs(names) do
        local targets, corpse = Aim(name)
        for _, target in ipairs(targets) do
            if corpse then
                -- Cadáver serve: tenta por último, só se nada vivo apareceu.
                Add("/targetexact [noexists] " .. target, corpseLines)
            else
                wanted[target] = true
                if Add("/targetexact [noexists] " .. target) then
                    Add("/cleartarget [dead]")
                end
            end
        end
    end
    lines[#lines + 1] = skull
    lines[#lines + 1] = stop
    local plates = LivePlates(wanted)
    for _, token in ipairs(Rotated(plates, start or 1)) do
        if not Add(("/target [@%s,exists,nodead] %s"):format(token, token)) then
            break
        end
    end
    for _, line in ipairs(corpseLines) do
        lines[#lines + 1] = line
    end
    lines[#lines + 1] = skull
    return table.concat(lines, "\n")
end
Hunt.TargetMacro = TargetMacro

-- Rotação: o botão guarda uma macro por nome de partida (qmacro1..N). A cada clique
-- (no soltar, que sempre vem), um trecho protegido passa para a próxima, então clicar de
-- novo começa pelo nome seguinte e acha outro bicho. Roda em combate também: o trecho
-- protegido pode trocar atributos do próprio botão; só montar as macros espera o combate.
local aimHeader
local ROTATE = [[
    if not down then
        local count = self:GetAttribute("qcount") or 1
        if count > 1 then
            local index = (self:GetAttribute("qindex") or 1) % count + 1
            self:SetAttribute("qindex", index)
            self:SetAttribute("macrotext", self:GetAttribute("qmacro" .. index))
        end
    end
]]

local function WrapAim(button)
    if not aimHeader then
        local ok, frame = pcall(CreateFrame, "Frame", nil, UIParent, "SecureHandlerBaseTemplate")
        aimHeader = ok and frame or false
    end
    if aimHeader and SecureHandlerWrapScript then
        pcall(SecureHandlerWrapScript, button, "OnClick", aimHeader, ROTATE)
    end
end

-- Fora de combate. Nomes novos voltam a rotação para o primeiro.
local function SetAim(button, names)
    local key = table.concat(names, "\n")
    if button.namesKey ~= key then
        button.namesKey = key
        button:SetAttribute("qindex", 1)
    end
    button.names = names
    local count = math.max(1, #names)
    local index = button:GetAttribute("qindex") or 1
    if index > count then
        index = 1
        button:SetAttribute("qindex", 1)
    end
    button:SetAttribute("qcount", count)
    for at = 1, count do
        button:SetAttribute("qmacro" .. at, TargetMacro(names, at))
    end
    button:SetAttribute("macrotext", button:GetAttribute("qmacro" .. index))
end

-- Depois do clique de mirar: se o alvo agora é vivo e é um dos procurados, toca um som.
-- A macro já rodou quando o PostClick chega. Um som por clique (o botão recebe o apertar
-- e o soltar).
local lastAimSound = 0
local function AimSound(self)
    local names = self.names
    if not names or not Plain(UnitExists("target")) then
        return
    end
    local name = Plain(UnitName("target"))
    if not name then
        return
    end
    local dead = Plain(UnitIsDead("target"))
    local hit = false
    for _, wanted in ipairs(names) do
        local targets, corpse = Aim(wanted)
        for _, target in ipairs(targets) do
            -- Cadáver só conta nos que pedem cadáver (CORPSE_ALIASES).
            hit = hit or (target == name and (corpse or not dead))
        end
    end
    local now = GetTime()
    if not hit or now - lastAimSound < 0.4 then
        return
    end
    lastAimSound = now
    local sound = SOUNDKIT.MAP_PING or SOUNDKIT.READY_CHECK or SOUNDKIT.RAID_WARNING
    if sound then
        PlaySound(sound, "Master")
    end
end

local function SortedNames()
    local names = {}
    for name in pairs(current) do
        names[#names + 1] = name
    end
    table.sort(names)
    return names
end

local function ShowTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(Qolly.TAG .. "caçada")
    for _, name in ipairs(SortedNames()) do
        GameTooltip:AddDoubleLine(name, current[name], 1, 1, 1, 0.7, 0.7, 0.7)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Clique (ou o atalho em Teclas > Qolly) mira no procurado, se ele estiver por perto. Quando a placa dele aparecer, toca um som.", 0.4, 0.8, 1, true)
    GameTooltip:AddLine("X: esconder estes até saírem das suas missões", 0, 1, 0)
    GameTooltip:Show()
end

local function Create()
    notice = Qolly.Notice("QollyHuntNotice", "caçada", function()
        for name in pairs(current) do
            db.ignore[name] = true
        end
        Hunt.Refresh()
    end)
    notice.text = notice:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    notice.text:SetPoint("LEFT", notice.title, "RIGHT", 6, 0)

    button = CreateFrame("Button", "QollyHuntButton", notice, "SecureActionButtonTemplate, UIPanelButtonTemplate")
    button:SetSize(60, 22)
    button:SetText("Mirar")
    button:RegisterForClicks("AnyUp", "AnyDown")
    button:SetAttribute("type", "macro")
    WrapAim(button)
    button:SetScript("PostClick", AimSound)
    button:SetScript("OnEnter", ShowTip)
    button:SetScript("OnLeave", GameTooltip_Hide)
    notice:EnableMouse(true)
    notice:SetScript("OnEnter", ShowTip)
    notice:SetScript("OnLeave", GameTooltip_Hide)
end

-- Atributos de botão protegido só mudam fora de combate.
local function Apply()
    if InCombatLockdown() then
        pending = true
        return
    end
    pending = false
    if not notice then
        Create()
    end
    local names = SortedNames()
    if #names == 0 or db.enabled == false then
        notice:Hide()
        return
    end
    SetAim(button, names)
    local label = names[1] .. (#names > 1 and (" +" .. (#names - 1)) or "")
    notice.text:SetText(label)
    local textWidth = notice.text:GetStringWidth()
    button:ClearAllPoints()
    button:SetPoint("LEFT", notice, "LEFT", notice:ContentLeft() + textWidth + 6, 0)
    notice:Fit(textWidth + 6 + 60 + 6)
    notice:Show()
end

function Hunt.Refresh()
    if not db then
        return
    end
    current = Targets()
    Apply()
end

-- Achou ------------------------------------------------------------------------------

local alerted = {}

local function Found(unit)
    local name = Plain(UnitName(unit))
    if not name or not current[name] or db.enabled == false then
        return
    end
    if Plain(UnitIsDead(unit)) then
        return
    end
    -- A caveira vem do botão Mirar (/tm na macro): SetRaidTarget direto é bloqueado.
    local now = GetTime()
    if alerted[name] and now - alerted[name] < ALERT_AGAIN then
        return
    end
    alerted[name] = now
    for _, sound in ipairs({ SOUNDKIT.RAID_WARNING, SOUNDKIT.READY_CHECK }) do
        if sound then
            PlaySound(sound, "Master")
        end
    end
    if RaidNotice_AddMessage and RaidWarningFrame then
        RaidNotice_AddMessage(RaidWarningFrame, ("%s por perto!"):format(name), ChatTypeInfo.RAID_WARNING)
    end
    local hasTarget = UnitExists("target")
    Qolly.Print(("|cffff5555%s|r por perto (%s).%s"):format(name, current[name],
        hasTarget and "" or " Clique em Mirar no aviso para mirar nele."))
    if notice and notice:IsShown() and UIFrameFlash then
        UIFrameFlash(notice, 0.3, 0.3, 3, true, 0, 0)
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("QUEST_LOG_UPDATE")
events:RegisterEvent("QUEST_ACCEPTED")
events:RegisterEvent("QUEST_REMOVED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("NAME_PLATE_UNIT_ADDED")
events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
events:RegisterEvent("PLAYER_TARGET_CHANGED")

-- O diário dispara QUEST_LOG_UPDATE muitas vezes seguidas: relê uma vez só.
local queued = false
local function Queue()
    if queued then
        return
    end
    queued = true
    C_Timer.After(1, function()
        queued = false
        Qolly.Safe("caçada", Hunt.Refresh)
    end)
end

events:SetScript("OnEvent", function(_, event, unit)
    if event == "NAME_PLATE_UNIT_ADDED" then
        Qolly.Safe("caçada", Found, unit)
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        Qolly.Safe("caçada", Found, "mouseover")
    elseif event == "PLAYER_TARGET_CHANGED" then
        Qolly.Safe("caçada", Found, "target")
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pending then
            Qolly.Safe("caçada", Apply)
        end
    elseif event == "PLAYER_LOGIN" then
        -- O QuestMaster monta o banco depois do login.
        C_Timer.After(5, Queue)
    else
        Queue()
    end
end)

-- Rastreador do Questie ----------------------------------------------------------------
-- Um botãozinho de mira à direita de cada objetivo de matar ou de item que cai de bicho
-- ainda por fazer, nas linhas do rastreador do Questie. Os arquivos do Questie não são
-- mexidos: o Qolly lê as linhas dele (frames "linePool1", "linePool2", ...) e prende os
-- botões nelas. Botão protegido só muda fora de combate; em combate ficam como estavam.

local QUESTIE_TICK = 1
local MAX_LINES = 400
local MAX_NAMES = 6
local ICON = "Interface/Icons/Ability_Hunter_SniperShot"
local lineButtons = {}

local function ObjectiveNames(objective)
    local names, seen = {}, {}
    local function Add(name)
        if type(name) == "string" and name ~= "" and not seen[name] and #names < MAX_NAMES then
            seen[name] = true
            names[#names + 1] = name
        end
    end
    local qm = QM()
    if type(objective.spawnList) == "table" then
        for id, spawn in pairs(objective.spawnList) do
            -- Item que vem de objeto (baú, planta) não tem bicho para mirar.
            local isNpc = true
            if qm and type(id) == "number" then
                local ok, npc = pcall(qm.DB.GetNPC, qm.DB, id)
                isNpc = ok and npc ~= nil
            end
            if isNpc and type(spawn) == "table" then
                Add(spawn.Name)
            end
        end
    end
    if #names == 0 and objective.Type == "monster" then
        if qm and type(objective.Id) == "number" then
            local ok, npc = pcall(qm.DB.GetNPC, qm.DB, objective.Id)
            Add(ok and npc and npc.name)
        end
        if #names == 0 then
            Add(type(objective.Description) == "string" and objective.Description:gsub("^%d+/%d+%s*", ""))
        end
    end
    table.sort(names)
    return names
end

local function ShowLineTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(Qolly.TAG .. "mirar")
    for _, name in ipairs(self.names or {}) do
        local targets, corpse = Aim(name)
        if corpse then
            GameTooltip:AddLine(("%s: mira em %s (use o item da missão no cadáver)"):format(name, table.concat(targets, " ou ")), 1, 1, 1, true)
        else
            GameTooltip:AddLine(name, 1, 1, 1)
        end
    end
    GameTooltip:AddLine("Clique: mira no mais perto com esse nome, se houver, e toca um som quando acha. Cadáver não conta. Com vários nomes, clique de novo para ir ao próximo.", 0.4, 0.8, 1, true)
    GameTooltip:Show()
end

local function LineButton(index)
    local button = lineButtons[index]
    if not button then
        button = CreateFrame("Button", "QollyHuntLine" .. index, UIParent, "SecureActionButtonTemplate")
        button:SetSize(13, 13)
        button:SetFrameStrata("HIGH")
        button:RegisterForClicks("AnyUp", "AnyDown")
        button:SetAttribute("type", "macro")
        WrapAim(button)
        local icon = button:CreateTexture(nil, "ARTWORK")
        icon:SetAllPoints()
        icon:SetTexture(ICON)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        button:SetHighlightTexture("Interface/Buttons/ButtonHilight-Square", "ADD")
        button:SetScript("PostClick", AimSound)
        button:SetScript("OnEnter", ShowLineTip)
        button:SetScript("OnLeave", GameTooltip_Hide)
        lineButtons[index] = button
    end
    return button
end

-- Fim do texto da linha e meio vertical dela, nas coordenadas do UIParent.
local function LineSpot(region)
    local left, bottom, top = region:GetLeft(), region:GetBottom(), region:GetTop()
    if not (left and bottom and top) or Qolly.IsSecret(left) then
        return nil
    end
    local right = region:GetRight() or left
    if region.GetStringWidth then
        local width = region:GetStringWidth()
        if width and width > 0 then
            right = math.min(right, left + width)
        end
    end
    local ratio = region:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return right * ratio, (bottom + top) / 2 * ratio
end

function Hunt.HasQuestie()
    return Qolly.HasAddon("Questie")
end

function Hunt.HasQuestMaster()
    return QM() ~= nil
end

function Hunt.Get(key)
    return db ~= nil and db[key] ~= false
end

local function UpdateQuestieButtons()
    if InCombatLockdown() then
        return
    end
    local used = 0
    -- Sem o Questie não há rastreador dele: nada a ler.
    if db.enabled ~= false and db.questie ~= false and Hunt.HasQuestie() then
        for index = 1, MAX_LINES do
            local line = _G["linePool" .. index]
            if not line then
                break
            end
            local objective = line.mode == "objective" and line:IsVisible() and line.Objective
            if type(objective) == "table" and not objective.Completed
                and (objective.Type == "monster" or objective.Type == "item") then
                local names = ObjectiveNames(objective)
                if #names > 0 then
                    used = used + 1
                    local button = LineButton(used)
                    SetAim(button, names)
                    -- Botão protegido não pode se prender a frame de outro addon: vai
                    -- por coordenada de tela, relida a cada segundo.
                    local x, y = LineSpot(line.label or line)
                    if x then
                        button:ClearAllPoints()
                        button:SetPoint("LEFT", UIParent, "BOTTOMLEFT", x + 4, y)
                        button:Show()
                    else
                        button:Hide()
                    end
                end
            end
        end
    end
    for index = used + 1, #lineButtons do
        lineButtons[index]:Hide()
    end
end

C_Timer.NewTicker(QUESTIE_TICK, function()
    if db then
        Qolly.Safe("caçada (Questie)", UpdateQuestieButtons)
        -- As placas vivas mudam: refaz a macro do botão Mirar também.
        if button and notice and notice:IsShown() and button.names and not InCombatLockdown() then
            SetAim(button, button.names)
        end
    end
end)

function Hunt.Set(key, on)
    db[key] = on and true or false
    Hunt.Refresh()
    Qolly.Safe("caçada (Questie)", UpdateQuestieButtons)
end

_G.BINDING_HEADER_QOLLY = "Qolly"
_G["BINDING_NAME_CLICK QollyHuntButton:LeftButton"] = "Caçada: mirar no procurado"

Qolly.RegisterModule("cacar", {
    help = "<nome> (põe um procurado à mão) | tirar <nome> | limpar | questie (botões no rastreador do Questie) | on | off | lista",
    command = function(input)
        local text = strtrim(input or "")
        local lower = text:lower()
        if lower == "on" then
            db.enabled = true
        elseif lower == "off" then
            db.enabled = false
        elseif lower == "questie" then
            if not Hunt.HasQuestie() then
                Qolly.Print("Caçada: o Questie não está ativo, então não há rastreador dele para os botões.")
                return
            end
            db.questie = db.questie == false
            Qolly.Print("Caçada: botões no rastreador do Questie " .. (db.questie ~= false and "|cff33dd33ligados|r" or "|cffff5555desligados|r") .. ".")
            UpdateQuestieButtons()
            return
        elseif lower == "limpar" then
            db.manual, db.ignore = {}, {}
        elseif lower:match("^tirar ") then
            local name = strtrim(text:sub(7))
            db.manual[name] = nil
            db.ignore[name] = true
        elseif text ~= "" and lower ~= "lista" then
            db.manual[text] = true
            db.ignore[text] = nil
        end
        Hunt.Refresh()
        local names = SortedNames()
        if #names == 0 then
            Qolly.Print(QM() and "Caçada: nenhum procurado nas suas missões." or "Caçada: sem o QuestMaster, só os que você põe à mão (/qolly cacar <nome>).")
        else
            for _, name in ipairs(names) do
                Qolly.Print(("Caçada: %s  (%s)"):format(name, current[name]))
            end
        end
    end,
    init = function(moduleDB)
        db = moduleDB
        db.manual = db.manual or {}
        db.ignore = db.ignore or {}
    end,
})
