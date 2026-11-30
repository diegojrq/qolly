-- Buffs de classe de longa duração: fora de combate, um aviso mostra um ícone para cada
-- buff da sua classe que está faltando (ou acabando). Clicar no ícone lança o buff em
-- você. Só entram os buffs que você conhece; o mesmo buff lançado por outro jogador
-- (ou a versão de grupo, como Dom da Natureza) também conta.
-- Os buffs são reconhecidos pelo nome, então qualquer patente da magia serve.
local _, Qolly = ...

local Buffs = {}
Qolly.Buffs = Buffs

local db
-- Grupo -> true: você fechou o aviso com ele. Só nesta sessão.
local dismissed = {}

-- Faltando menos que isso (segundos), o buff já aparece no aviso.
local EXPIRING = 180
-- Releitura periódica: o fim de um buff nem sempre gera evento a tempo.
local TICK = 5
local MAIN_HAND = 16

-- Cada grupo pede um buff. cast: magias que o botão pode lançar, em ordem de
-- preferência (você conhecer uma delas liga o grupo). also: outras que também valem,
-- sem serem lançadas. pick: o botão lança a última do grupo que esteve ativa em
-- você. weapon: vale também um encantamento temporário na arma.
local CLASSES = {
    MAGE = {
        { key = "intelecto", label = "Intelecto Arcano", cast = { 1459 }, also = { 23028 } },
        { key = "armadura", label = "Armadura", pick = true, cast = { 30482, 6117, 7302, 168 } },
    },
    PRIEST = {
        { key = "vigor", label = "Palavra de Poder: Fortitude", cast = { 1243, 21562 } },
        { key = "fogo", label = "Fogo Interior", cast = { 588 } },
    },
    DRUID = {
        { key = "marca", label = "Marca do Selvagem", cast = { 1126 }, also = { 21849 } },
        { key = "espinhos", label = "Espinhos", cast = { 467 } },
    },
    PALADIN = {
        { key = "bencao", label = "Bênção", pick = true, cast = { 19740, 19742, 20217, 1038, 19977, 20911 },
          also = { 25782, 25894, 25898, 25895, 25890, 25899 } },
        { key = "aura", label = "Aura", pick = true, cast = { 465, 7294, 19746, 19876, 19888, 19891, 32223, 317920 } },
    },
    WARLOCK = {
        { key = "armadura", label = "Armadura demoníaca", pick = true, cast = { 28176, 706, 687 } },
        -- Talento; só existe com o demônio invocado.
        { key = "vinculo", label = "Vínculo Anímico", pet = true, cast = { 19028 } },
        -- Talento: sacrifica o demônio e ganha um buff que depende de qual era (18789 é
        -- Sombra Abrasante, da súcubo). O botão lança o Sacrifício; precisa do demônio fora.
        { key = "sacrificio", label = "Sacrifício Demoníaco", cast = { 18788 },
          also = { 18789, 18790, 18791, 18792, 35701 } },
    },
    HUNTER = {
        -- Chita e Bando valem enquanto ativos, mas o botão nunca os lança.
        { key = "aspecto", label = "Aspecto", pick = true, cast = { 61846, 13165, 13163, 20043 }, also = { 5118, 13159 } },
    },
    SHAMAN = {
        { key = "escudo", label = "Escudo", pick = true, cast = { 192106, 324, 52127, 24398, 974 } },
        { key = "arma", label = "Arma encantada", weapon = true, pick = true, cast = { 318038, 33757, 8024, 8232, 8017, 8033 } },
    },
    ROGUE = {
        -- 2842 é a habilidade Venenos dos clients antigos (veneno é item, aplicado à mão).
        { key = "veneno", label = "Veneno na arma", weapon = true, cast = { 315584, 2823, 8679 }, also = {}, known = { 2842 } },
    },
    EVOKER = {
        { key = "bronze", label = "Bênção do Bronze", cast = { 364342 } },
    },
}

local function Plain(value)
    if value == nil or Qolly.IsSecret(value) then
        return nil
    end
    return value
end

local function Known(spellID)
    local ok, known = pcall(IsPlayerSpell, spellID)
    if ok and Plain(known) then
        return true
    end
    ok, known = pcall(IsSpellKnown, spellID)
    return ok and Plain(known) == true
end

local function NameOf(spellID)
    local name = C_Spell.GetSpellName(spellID)
    return Plain(name)
end

-- Buffs em você agora: nome -> segundos restantes (math.huge quando não acaba), e a
-- lista com os detalhes de cada um. nil quando o jogo esconde os buffs (auras "secretas",
-- em alguns momentos): aí o aviso fica como está, em vez de achar que tudo acabou.
local function ActiveAuras()
    local active, list = {}, {}
    for index = 1, 40 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", index, "HELPFUL")
        if not ok then
            return nil
        end
        if not aura then
            break
        end
        local name = Plain(aura.name)
        if name then
            local expires = Plain(aura.expirationTime)
            local left = (expires and expires > 0) and (expires - GetTime()) or math.huge
            active[name] = math.max(active[name] or 0, left)
            list[#list + 1] = { name = name, left = left, icon = Plain(aura.icon), spellID = Plain(aura.spellId), data = aura }
        end
    end
    return active, list
end

-- Segundos restantes do encantamento temporário da mão principal, ou nil.
local function WeaponLeft()
    if not GetInventoryItemID("player", MAIN_HAND) then
        return nil, false
    end
    local has, expiresMs = GetWeaponEnchantInfo()
    if Plain(has) then
        return (Plain(expiresMs) or 0) / 1000, true
    end
    return nil, true
end

-- A magia que o botão do grupo lança: a última que você usou dele, ou a primeira conhecida.
local function SpellToCast(group)
    local first
    for _, id in ipairs(group.cast) do
        if Known(id) then
            local name = NameOf(id)
            if name and name == db.last[group.key] then
                return id, name
            end
            first = first or id
        end
    end
    return first, first and NameOf(first)
end

local function Relevant(group)
    if group.pet and not (UnitExists("pet") and not UnitIsDead("pet")) then
        return false
    end
    if SpellToCast(group) then
        return true
    end
    for _, id in ipairs(group.known or {}) do
        if Known(id) then
            return true
        end
    end
    return false
end

-- Quanto falta do buff do grupo: 0 se não está ativo, nil se o grupo não se aplica agora.
local function TimeLeft(group, active)
    local best = 0
    local function Check(ids, remember)
        for _, id in ipairs(ids or {}) do
            local name = NameOf(id)
            local left = name and active[name]
            if left then
                if left > best then
                    best = left
                end
                if remember then
                    db.last[group.key] = name
                end
            end
        end
    end
    Check(group.cast, group.pick)
    Check(group.also, false)
    if group.weapon then
        local left, armed = WeaponLeft()
        if not armed then
            return nil
        end
        if left and left > best then
            best = left
        end
    end
    return best
end

-- Bônus de XP ------------------------------------------------------------------------
-- O texto do buff diz quanto de experiência ele dá ("Aumenta em 3% o ganho de
-- experiência"). O Qolly lê a frase que fala de experiência e pega a porcentagem dela.

-- spellID -> porcentagem de XP (0 quando o buff não fala de XP).
local xpCache = {}

local function DescriptionOf(aura)
    local id = aura.auraInstanceID
    if C_TooltipInfo and C_TooltipInfo.GetUnitBuffByAuraInstanceID and id then
        local ok, info = pcall(C_TooltipInfo.GetUnitBuffByAuraInstanceID, "player", id)
        if ok and type(info) == "table" and info.lines then
            local parts = {}
            for index = 2, #info.lines do
                local text = Plain(info.lines[index].leftText)
                if text then
                    parts[#parts + 1] = text
                end
            end
            if #parts > 0 then
                return table.concat(parts, " ")
            end
        end
    end
    local spellID = Plain(aura.spellId)
    return spellID and Plain(C_Spell.GetSpellDescription(spellID))
end

-- A porcentagem da frase que fala de experiência ("3.5%" e "3,5%" também valem).
-- "Experiência", "XP" e "EXP" contam ("ganho de XP aumentado em 5 %" também).
local function TalksXP(sentence)
    local lower = " " .. sentence:lower() .. " "
    return lower:find("xperi") or lower:find("[^%a]e?xp[^%a]")
end

local function XPPercent(text)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    for sentence in (text .. ". "):gmatch("(.-)[%.;\n]%s") do
        if TalksXP(sentence) then
            local number = sentence:match("(%d+[%.,]?%d*)%s*%%")
            if number then
                return tonumber((number:gsub(",", "."))) or 0
            end
        end
    end
    return 0
end

-- Releitura periódica do texto de cada buff: ele pode chegar incompleto na primeira vez,
-- e alguns mudam a porcentagem sem trocar de magia.
local RECHECK = 10
local xpChecked = {}

local function MaxLevel()
    local level = Plain(UnitLevel("player")) or 0
    local max = GetMaxPlayerLevel and GetMaxPlayerLevel() or 60
    return level >= max or (IsXPUserDisabled and IsXPUserDisabled())
end

-- Comida com bônus de XP -------------------------------------------------------------
-- É o "Bem Alimentado" que também dá XP. O Qolly aprende qual comida você comeu
-- (o item da bolsa cuja magia você acabou de usar) e o botão do aviso come dela.

local FOOD = { key = "comida", label = "Comida com bônus de XP", food = true }
local WELL_FED = { 19705, 19706, 24799, 46899 }
local FOOD_ICON = "Interface/Icons/INV_Misc_Food_14"
local LEARN_WINDOW = 60

local function IsWellFed(name)
    for _, id in ipairs(WELL_FED) do
        if NameOf(id) == name then
            return true
        end
    end
    local lower = name:lower()
    return lower:find("aliment") ~= nil or lower:find("well fed") ~= nil
end

-- Item da bolsa que acabou de ser usado (comida em andamento) e quando.
local eaten, eatenAt

-- Só comida e bebida (consumível, subclasse 5). Sem isso, usar um item de missão logo
-- antes de aparecer o Bem Alimentado fazia o Qolly "aprender" o item errado.
local function IsFood(itemID)
    local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
    return classID == 0 and subClassID == 5
end

local function ItemOfSpell(spellID)
    for bag = 0, 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local itemID = C_Container.GetContainerItemID(bag, slot)
            if itemID then
                local _, itemSpell = C_Item.GetItemSpell(itemID)
                if itemSpell == spellID then
                    return itemID
                end
            end
        end
    end
end

-- Saco de dormir ----------------------------------------------------------------------
-- "Descansado" (429959) vem do Saco de Dormir Aconchegante (211527): +1% de XP por stack.
-- Outro item que der o buff é aprendido como a comida: o usado logo antes dele aparecer.
local REST = { key = "descansado", label = "Descansado (saco de dormir)", rest = true }
local WELL_RESTED = 429959
local SLEEPING_BAGS = { 211527 }
local REST_ICON = "Interface/Icons/INV_Misc_Bag_BigBagofEnchantments"

local used, usedAt

local function RestLeft(auras)
    local best = 0
    for _, aura in ipairs(auras) do
        if aura.spellID == WELL_RESTED then
            best = math.max(best, aura.left)
            if used and GetTime() - usedAt < LEARN_WINDOW then
                db.restItem = used
                used = nil
            end
        end
    end
    return best
end

-- Saco de dormir para o botão: como brinquedo ou na bolsa. "toy" ou "item", e o ID.
local function RestItem()
    local list = { db.restItem }
    for _, id in ipairs(SLEEPING_BAGS) do
        list[#list + 1] = id
    end
    for _, itemID in ipairs(list) do
        if PlayerHasToy and Plain(PlayerHasToy(itemID)) then
            return "toy", itemID
        end
        if (C_Item.GetItemCount(itemID) or 0) > 0 then
            return "item", itemID
        end
    end
end

local function OnSpellCast(spellID)
    spellID = Plain(spellID)
    local itemID = spellID and ItemOfSpell(spellID)
    if itemID and IsFood(itemID) then
        eaten, eatenAt = itemID, GetTime()
    elseif itemID then
        used, usedAt = itemID, GetTime()
    end
end

-- Quanto falta do Bem Alimentado (0 se não tem). Aprende a comida quando o buff
-- aparece logo depois de comer.
local function FoodLeft(auras)
    local best = 0
    for _, aura in ipairs(auras) do
        if aura.name and IsWellFed(aura.name) then
            best = math.max(best, aura.left)
            if eaten and GetTime() - eatenAt < LEARN_WINDOW then
                db.food = eaten
                eaten = nil
            end
        end
    end
    return best
end

-- A comida aprendida, se ainda tem na bolsa.
local function FoodItem()
    local itemID = db.food
    if itemID and not IsFood(itemID) then
        db.food = nil
        return nil
    end
    if itemID and (C_Item.GetItemCount(itemID) or 0) > 0 then
        return itemID
    end
end

-- O Bem Alimentado não diz no próprio texto que dá XP: quem diz é a comida ("...ganhará
-- 5% a mais de experiência"). Lê o tooltip da comida que você comeu.
local function ItemXP(itemID)
    if not itemID or not (C_TooltipInfo and C_TooltipInfo.GetItemByID) then
        return 0
    end
    local ok, info = pcall(C_TooltipInfo.GetItemByID, itemID)
    if not ok or type(info) ~= "table" or not info.lines then
        return 0
    end
    local parts = {}
    for _, line in ipairs(info.lines) do
        local text = Plain(line.leftText)
        if text then
            parts[#parts + 1] = text
        end
    end
    return XPPercent(table.concat(parts, ". "))
end

local function FoodXP()
    db.foodXP = db.foodXP or {}
    local itemID = eaten or db.food
    if not itemID then
        return 0
    end
    local percent = ItemXP(itemID)
    if percent > 0 then
        db.foodXP[itemID] = percent
    end
    return db.foodXP[itemID] or 0
end

-- Buffs que dão XP agora: { name, percent, left, icon, spellID }, e a soma.
local function XPBonuses(auras)
    local list, total = {}, 0
    local now = GetTime()
    for _, aura in ipairs(auras) do
        local spellID = aura.spellID
        -- Por instância do buff e relido de tempos em tempos: alguns mudam o texto sem
        -- trocar de magia.
        local key = (aura.data and aura.data.auraInstanceID) or spellID
        local percent = key and xpCache[key]
        if percent and now - (xpChecked[key] or 0) > RECHECK then
            percent = nil
        end
        if not percent then
            local text = DescriptionOf(aura.data)
            if text and text ~= "" then
                percent = XPPercent(text)
                if key then
                    xpCache[key] = percent
                    xpChecked[key] = now
                end
            end
        end
        if (not percent or percent == 0) and IsWellFed(aura.name) then
            percent = FoodXP()
        end
        -- Buff que empilha (Descansado: +1% por stack). O texto às vezes já traz o total
        -- e às vezes ainda o de uma aplicação: o Qolly guarda o valor visto com 1 stack
        -- e usa o maior entre o texto e esse valor vezes os stacks.
        local stacks = aura.data and Plain(aura.data.applications) or 0
        if percent and percent > 0 and spellID then
            db.xpStack = db.xpStack or {}
            if stacks <= 1 then
                db.xpStack[spellID] = percent
            else
                local single = db.xpStack[spellID] or (percent < stacks and percent) or nil
                if single then
                    percent = math.max(percent, single * stacks)
                end
            end
        end
        if percent and percent > 0 then
            list[#list + 1] = { name = aura.name, percent = percent, left = aura.left, icon = aura.icon, spellID = spellID, stacks = stacks }
            total = total + percent
        end
    end
    return list, total
end


-- Grupos da sua classe com o buff faltando ou acabando.
local function Missing(active, auras)
    local list = {}
    local function Consider(group, left)
        if left and left >= EXPIRING then
            dismissed[group.key] = nil
        elseif left and not dismissed[group.key] then
            list[#list + 1] = { group = group, left = left }
        end
    end
    for _, group in ipairs(CLASSES[select(2, UnitClass("player"))] or {}) do
        if Relevant(group) then
            Consider(group, TimeLeft(group, active))
        end
    end
    if db.foodAlert ~= false and not MaxLevel() then
        Consider(FOOD, FoodLeft(auras))
    end
    if db.restAlert ~= false and not MaxLevel() and RestItem() then
        Consider(REST, RestLeft(auras))
    end
    return list
end

local function Blocked()
    return UnitIsDeadOrGhost("player") or UnitOnTaxi("player")
        or (UnitInVehicle and UnitInVehicle("player")) or IsResting() and db.skipResting
end

-- Texto do bônus de XP ---------------------------------------------------------------
-- "XP +8%  ·  descanso 45%" no canto esquerdo da barra de experiência. O mouse em cima
-- mostra de onde vem cada parte.

local xpFrame
local xpBonuses, xpTotal = {}, 0

local function Duration(seconds)
    if seconds == math.huge then
        return ""
    end
    if seconds >= 3600 then
        local minutes = math.floor(seconds / 60 + 0.5)
        local hours, rest = math.floor(minutes / 60), minutes % 60
        return rest > 0 and ("%dh%02d"):format(hours, rest) or ("%dh"):format(hours)
    end
    return ("%d min"):format(math.max(1, seconds / 60))
end

local function RestedPercent()
    local rested = Plain(GetXPExhaustion()) or 0
    local max = Plain(UnitXPMax("player")) or 0
    if max <= 0 then
        return 0
    end
    return rested / max * 100
end

-- Barraca de acampamento: ela enche o descanso de uma vez e põe o "Descanso Melhorado"
-- (1h sem poder ganhar de outra barraca). O jogo não diz quanto deu, então o Qolly mede:
-- o descanso logo antes do bloqueio aparecer contra o maior valor nos segundos seguintes.
local TENT_LOCK = 1229451
local TENT_WINDOW = 20
local lastRested, tent = nil, nil

local function TentLock()
    if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then
        return nil
    end
    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, TENT_LOCK)
    if not ok or type(aura) ~= "table" then
        return nil
    end
    local expires = Plain(aura.expirationTime)
    return (expires and expires > 0) and (expires - GetTime()) or math.huge, Plain(aura.auraInstanceID)
end

local function WatchTent(rested)
    local left, instance = TentLock()
    if left then
        if not tent or tent.instance ~= instance then
            tent = { instance = instance, base = lastRested or rested, seen = GetTime() }
        end
        if GetTime() - tent.seen <= TENT_WINDOW then
            local gain = rested - tent.base
            if gain > 0.5 then
                db.tentGain = math.floor(gain + 0.5)
            end
        end
    else
        tent = nil
    end
    lastRested = rested
    return left
end

local function ShowXPTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(Qolly.TAG .. "bônus de experiência")
    for _, bonus in ipairs(xpBonuses) do
        local icon = bonus.icon and ("|T%s:14|t "):format(bonus.icon) or ""
        GameTooltip:AddDoubleLine(icon .. bonus.name .. ((bonus.stacks or 0) > 1 and (" x" .. bonus.stacks) or ""), ("+%s%%  %s"):format(bonus.percent, Duration(bonus.left)), 1, 1, 1, 0.4, 1, 0.4)
    end
    if #xpBonuses == 0 then
        GameTooltip:AddLine("Nenhum buff de XP ativo.", 0.8, 0.8, 0.8)
    end
    local rested = RestedPercent()
    if rested > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Descanso acumulado", ("%d%% do nível"):format(rested), 1, 1, 1, 0.5, 0.7, 1)
        GameTooltip:AddLine("Enquanto durar, abates dão XP em dobro.", 0.8, 0.8, 0.8, true)
    end
    local lock = TentLock()
    -- Só enquanto o "Descanso Melhorado" estiver em você (barraca usada há pouco).
    if lock then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Descanso Melhorado (barraca)",
            db.tentGain and ("+%d%% do nível em descanso"):format(db.tentGain) or "ganho não medido",
            1, 1, 1, 0.5, 0.7, 1)
        GameTooltip:AddLine("Outra barraca só dá descanso em " .. Duration(lock) .. ".", 0.8, 0.8, 0.8, true)
    end
    GameTooltip:Show()
end

local function XPAnchor()
    return _G.MainStatusTrackingBarContainer or _G.StatusTrackingBarManager or _G.MainMenuExpBar
end

local function CreateXPFrame()
    xpFrame = CreateFrame("Frame", "QollyXPBonus", UIParent)
    xpFrame:SetFrameStrata("HIGH")
    xpFrame:SetHeight(16)
    xpFrame.text = xpFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    xpFrame.text:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
    xpFrame.text:SetPoint("LEFT", xpFrame, "LEFT", 0, 0)
    xpFrame:EnableMouse(true)
    xpFrame:SetScript("OnEnter", ShowXPTip)
    xpFrame:SetScript("OnLeave", GameTooltip_Hide)
    local anchor = XPAnchor()
    if anchor then
        xpFrame:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 4, 1)
    else
        xpFrame:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 2)
    end
end

local function UpdateXP(auras)
    if not xpFrame then
        CreateXPFrame()
    end
    if db.xpText == false or MaxLevel() then
        xpFrame:Hide()
        return
    end
    xpBonuses, xpTotal = XPBonuses(auras)
    local rested = RestedPercent()
    WatchTent(rested)
    local parts = {}
    if xpTotal > 0 then
        parts[#parts + 1] = ("|cff66ff66XP +%s%%|r"):format(xpTotal)
    end
    if rested > 0 then
        parts[#parts + 1] = ("|cff88aaffdescanso %d%%|r"):format(rested)
    end
    -- Descanso Melhorado: barraca usada há pouco; mostra quanto falta para outra valer.
    local lock = TentLock()
    if lock and lock < math.huge then
        parts[#parts + 1] = ("|cffffbb55barraca %s|r"):format(Duration(lock))
    end
    if #parts == 0 then
        xpFrame:Hide()
        return
    end
    xpFrame.text:SetText(table.concat(parts, "  ·  "))
    xpFrame:SetWidth(xpFrame.text:GetStringWidth() + 4)
    xpFrame:Show()
end

-- Aviso ---------------------------------------------------------------------------

local SIZE = 28
local SPACING = 5
-- Espaço entre o grupo "faltando" e o "acabando".
local GAP = 12
local MISSING_COLOR = { 1, 0.2, 0.2 }
local EXPIRING_COLOR = { 1, 0.8, 0.1 }
local popup
local buttons = {}
local waitingCombat = false

-- "45s" ou "2:30".
local function Clock(seconds)
    seconds = math.max(0, math.floor(seconds))
    if seconds < 60 then
        return seconds .. "s"
    end
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end

local function ShowTip(button)
    GameTooltip:SetOwner(button, "ANCHOR_BOTTOM")
    local action
    if button.itemID and button.group.rest then
        GameTooltip:SetItemByID(button.itemID)
        action = "clique para deitar no saco (Descansado: +1% de XP por stack)"
    elseif button.itemID then
        GameTooltip:SetItemByID(button.itemID)
        action = "clique para comer"
    elseif button.spellID then
        GameTooltip:SetSpellByID(button.spellID)
        action = "clique para lançar em você"
    elseif button.group.food then
        GameTooltip:AddLine(button.group.label)
        action = "coma uma comida que dá bônus de XP. Depois da primeira vez, o Qolly lembra qual foi e este botão come dela."
    else
        GameTooltip:AddLine(button.group.label)
        action = "aplique pela bolsa"
    end
    if button.expires then
        GameTooltip:AddLine("Acaba em " .. Clock(button.expires - GetTime()), unpack(EXPIRING_COLOR))
    else
        GameTooltip:AddLine("Faltando", unpack(MISSING_COLOR))
    end
    GameTooltip:AddLine(Qolly.TAG .. action, 0.4, 0.8, 1, true)
    GameTooltip:Show()
end

-- Contagem do que está acabando, a cada 0,2 s. Só mexe em texto: roda até em combate.
local function Tick(button, elapsed)
    button.wait = (button.wait or 0) - elapsed
    if button.wait > 0 or not button.expires then
        return
    end
    button.wait = 0.2
    local left = button.expires - GetTime()
    button.timer:SetText(Clock(left))
    if left < 30 then
        button.timer:SetTextColor(1, 0.35, 0.35)
    else
        button.timer:SetTextColor(1, 1, 1)
    end
end

local function Button(index)
    local button = buttons[index]
    if button then
        return button
    end
    button = CreateFrame("Button", nil, popup, "SecureActionButtonTemplate")
    button:SetSize(SIZE, SIZE)
    button:RegisterForClicks("AnyUp", "AnyDown")
    -- Moldura colorida atrás do ícone: vermelha faltando (pulsa), amarela acabando.
    button.border = button:CreateTexture(nil, "BACKGROUND")
    button.border:SetAllPoints()
    button.border:SetColorTexture(1, 1, 1, 1)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetPoint("TOPLEFT", 2, -2)
    button.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    -- Faixa escura embaixo do ícone para a contagem ser legível.
    button.shade = button:CreateTexture(nil, "ARTWORK", nil, 1)
    button.shade:SetPoint("BOTTOMLEFT", button.icon)
    button.shade:SetPoint("BOTTOMRIGHT", button.icon)
    button.shade:SetHeight(11)
    button.shade:SetColorTexture(0, 0, 0, 0.65)
    button.timer = button:CreateFontString(nil, "OVERLAY")
    button.timer:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
    button.timer:SetPoint("BOTTOM", button.icon, "BOTTOM", 0, 1)
    button:SetHighlightTexture("Interface/Buttons/ButtonHilight-Square", "ADD")

    local pulse = button.border:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.25)
    fade:SetDuration(0.7)
    fade:SetSmoothing("IN_OUT")
    button.pulse = pulse

    button:SetScript("OnEnter", ShowTip)
    button:SetScript("OnLeave", GameTooltip_Hide)
    button:SetScript("OnUpdate", Tick)
    buttons[index] = button
    return button
end

-- Faltando: moldura vermelha pulsando, sem contagem. Acabando: amarela, com o tempo.
local function Paint(button, left)
    if left > 0 then
        button.expires = GetTime() + left
        button.wait = 0
        button.border:SetVertexColor(unpack(EXPIRING_COLOR))
        button.pulse:Stop()
        button.border:SetAlpha(1)
        button.shade:Show()
        button.timer:Show()
    else
        button.expires = nil
        button.border:SetVertexColor(unpack(MISSING_COLOR))
        if not button.pulse:IsPlaying() then
            button.pulse:Play()
        end
        button.shade:Hide()
        button.timer:Hide()
    end
end

local function CreatePopup()
    -- Fechado, cada buff só volta a ser pedido depois de ativo e acabar de novo.
    popup = Qolly.Notice("QollyBuffsPopup", "buffs", function()
        if InCombatLockdown() then
            return
        end
        for _, button in ipairs(buttons) do
            if button:IsShown() then
                dismissed[button.group.key] = true
            end
        end
        popup:Hide()
    end)
    popup:SetHeight(SIZE + 12)
    popup.divider = popup:CreateTexture(nil, "ARTWORK")
    popup.divider:SetColorTexture(1, 1, 1, 0.3)
    popup.divider:SetSize(1, SIZE)
end

-- Mexer em botão seguro em combate é bloqueado: espera o combate acabar.
local function Refresh()
    if InCombatLockdown() then
        waitingCombat = true
        return
    end
    waitingCombat = false
    if not popup then
        CreatePopup()
    end
    local active, auras = ActiveAuras()
    if not active then
        return
    end
    Qolly.Safe("bônus de XP", UpdateXP, auras)
    local missing = (db.enabled ~= false and not Blocked()) and Missing(active, auras) or {}
    -- Os que faltam primeiro; depois os que estão acabando, do que acaba antes.
    table.sort(missing, function(a, b)
        local aGone, bGone = a.left <= 0, b.left <= 0
        if aGone ~= bGone then
            return aGone
        end
        return a.left < b.left
    end)
    local gone, ending = 0, 0
    for _, entry in ipairs(missing) do
        if entry.left <= 0 then
            gone = gone + 1
        else
            ending = ending + 1
        end
    end
    local title = {}
    if gone > 0 then
        title[#title + 1] = ("|cffff5555%d faltando|r"):format(gone)
    end
    if ending > 0 then
        title[#title + 1] = ("|cffffcc22%d acabando|r"):format(ending)
    end
    popup.title:SetText(Qolly.TAG .. "buffs  " .. table.concat(title, "  "))
    local x = popup:ContentLeft()
    popup.divider:Hide()
    for index, entry in ipairs(missing) do
        local group = entry.group
        local button = Button(index)
        local spellID, name
        local itemID = group.food and FoodItem()
        local restKind, restID
        if group.rest then
            restKind, restID = RestItem()
        elseif not group.food then
            spellID, name = SpellToCast(group)
        end
        button.group, button.spellID, button.itemID = group, spellID, itemID or restID
        if group.rest then
            button:SetAttribute("type", restKind)
            button:SetAttribute(restKind or "item", restKind == "toy" and restID or ("item:" .. tostring(restID)))
            button.icon:SetTexture(C_Item.GetItemIconByID(restID) or REST_ICON)
        elseif itemID then
            button:SetAttribute("type", "item")
            button:SetAttribute("item", "item:" .. itemID)
            button.icon:SetTexture(FOOD_ICON)
        elseif group.food then
            button:SetAttribute("type", nil)
            button.icon:SetTexture(FOOD_ICON)
        elseif spellID then
            button:SetAttribute("type", "spell")
            button:SetAttribute("spell", name)
            button:SetAttribute("unit", "player")
            button.icon:SetTexture(C_Spell.GetSpellTexture(spellID))
        else
            button:SetAttribute("type", nil)
            button.icon:SetTexture("Interface/Icons/Trade_BrewPoison")
        end
        Paint(button, entry.left)
        -- Entre o último que falta e o primeiro que está acabando, um separador.
        if index > 1 and entry.left > 0 and missing[index - 1].left <= 0 then
            x = x - SPACING + GAP / 2
            popup.divider:ClearAllPoints()
            popup.divider:SetPoint("CENTER", popup, "LEFT", x, 0)
            popup.divider:Show()
            x = x + GAP / 2
        end
        button:ClearAllPoints()
        -- Botão protegido só pode se prender a frame, não ao texto do título.
        button:SetPoint("LEFT", popup, "LEFT", x, 0)
        x = x + SIZE + SPACING
        button:Show()
    end
    for index = #missing + 1, #buttons do
        buttons[index]:Hide()
    end
    if #missing == 0 then
        popup:Hide()
        return
    end
    popup:Fit(x - SPACING - popup:ContentLeft())
    popup:Show()
end

-- Roda a cada 5 s: um erro aqui vai inteiro para o log, mas só aparece no chat uma vez.
local failed = false
local function Schedule()
    local ok, failure = xpcall(Refresh, debugstack and function(message)
        return tostring(message) .. "\n" .. debugstack(2)
    end or tostring)
    if not ok and not failed then
        failed = true
        Qolly.Print("ERRO em buffs (só aviso uma vez): " .. tostring(failure):match("^[^\n]*"))
        Qolly.Log(tostring(failure))
    end
end

-- Vários UNIT_AURA chegam juntos: um refresh só, um instante depois.
local pending = false
local function Soon()
    if pending then
        return
    end
    pending = true
    C_Timer.After(0.5, function()
        pending = false
        Schedule()
    end)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_ALIVE")
events:RegisterEvent("PLAYER_UNGHOST")
events:RegisterEvent("SPELLS_CHANGED")
events:RegisterEvent("PLAYER_UPDATE_RESTING")
events:RegisterUnitEvent("UNIT_AURA", "player")
events:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
events:RegisterUnitEvent("UNIT_PET", "player")
events:RegisterEvent("PLAYER_XP_UPDATE")
events:RegisterEvent("UPDATE_EXHAUSTION")
events:RegisterEvent("PLAYER_LEVEL_UP")
events:SetScript("OnEvent", function(_, event, _, _, spellID)
    if not db then
        return
    end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        Qolly.Safe("comida", OnSpellCast, spellID)
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then
        Schedule()
    elseif not InCombatLockdown() then
        Soon()
    end
end)

C_Timer.NewTicker(TICK, function()
    if db and not InCombatLockdown() then
        Schedule()
    end
end)

function Buffs.IsEnabled()
    return db.enabled ~= false
end

function Buffs.SetEnabled(on)
    db.enabled = on and true or false
    Schedule()
end

-- Opções ligadas por padrão: foodAlert (comida de XP no aviso), xpText (texto na barra).
function Buffs.GetOption(key)
    return db[key] ~= false
end

function Buffs.SetOption(key, on)
    db[key] = on and true or false
    Schedule()
end

function Buffs.SkipsResting()
    return db.skipResting == true
end

function Buffs.SetSkipResting(on)
    db.skipResting = on and true or false
    Schedule()
end

Qolly.RegisterModule("buffs", {
    help = "(liga/desliga o aviso de buffs de classe faltando; 'xp' mostra o texto de cada buff)",
    command = function(argument)
        if argument == "xp" then
            local _, auras = ActiveAuras()
            if not auras then
                Qolly.Print("Os buffs estão escondidos pelo jogo agora; tente de novo.")
                return
            end
            for _, aura in ipairs(auras) do
                local text = DescriptionOf(aura.data) or "?"
                Qolly.Print(("%s (%s): XP %s%% | %s"):format(aura.name, tostring(aura.spellID), XPPercent(text), text))
            end
            return
        end
        wipe(dismissed)
        Buffs.SetEnabled(not Buffs.IsEnabled())
        Qolly.Print("Aviso de buffs " .. (Buffs.IsEnabled() and "ligado." or "desligado."))
    end,
    init = function(moduleDB)
        db = moduleDB
        db.last = db.last or {}
    end,
})
