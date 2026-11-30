-- Escrituras do Artífice (Craftsman's Writ): página no painel Qolly da AH com todas as
-- escrituras à venda e quanto custa a reputação de cada uma: escritura + item pedido -
-- Bolsa de Moedas da recompensa, dividido pela rep que ela dá.
-- O que o jogo não diz de antemão o Qolly aprende ao entregar: a rep (mensagem de
-- reputação logo depois), o ID da missão (para saber se já foi feita hoje) e quanto a
-- Bolsa de Moedas paga (dinheiro que entra ao abrir a bolsa).
local _, Qolly = ...
local AH = Qolly.AH
local Craft = Qolly.Craft

local Writs = {}
Qolly.Writs = Writs

local db

local AH_CUT = 0.95
local DEFAULT_REP = 125 -- escritura Expert; Journeyman dá 75 e Artisan 200
local PREFIXES = { ["Escritura do Artífice"] = true, ["Craftsman's Writ"] = true }
-- IDs das escrituras vistas na AH; nomes fora do cache são pedidos ao servidor.
local RANGE_FIRST, RANGE_LAST = 263900, 264700
local KEEP_PURSES = 40
local REP_WINDOW = 5    -- segundos depois da entrega em que a rep conta para a escritura
local PURSE_WINDOW = 5  -- segundos depois de abrir a bolsa em que o dinheiro conta

local GREEN, RED, GREY, GOLD = "|cff66ff66", "|cffff6666", "|cff999999", "|cffffd100"

-- Custo em ouro; negativo (dá lucro) em verde.
local function Signed(copper)
    copper = math.floor(copper + 0.5)
    return (copper < 0 and GREEN or "") .. Qolly.Money(copper) .. (copper < 0 and "|r" or "")
end

local function Plain(value)
    if value == nil or Qolly.IsSecret(value) then
        return nil
    end
    return value
end

-- "Escritura do Artífice: Saco de Magitrama Encantado" -> "Saco de Magitrama Encantado"
local function Target(name)
    local prefix, rest = (name or ""):match("^(.-):%s*(.+)$")
    if prefix and PREFIXES[prefix] then
        return rest
    end
end

-- Nomes ------------------------------------------------------------------------------

-- Pedidos de informação de item ao servidor: um por item por sessão. Pedir de novo a
-- cada redesenho enchia a fila do jogo, e a compra na AH (que espera a informação do
-- item comprado) ficava carregando para sempre.
local requested = {}  -- itemID -> true: já pedido nesta sessão
local arrived = false -- chegou algo que pedimos: refazer a lista

local function ItemName(itemID)
    local name = C_Item.GetItemNameByID(itemID)
    if not name and not requested[itemID] then
        requested[itemID] = true
        C_Item.RequestLoadItemDataByID(itemID)
    end
    return Plain(name)
end

-- Acha as escrituras entre os itens com preço. Nomes que o cliente ainda não tem
-- chegam depois por ITEM_DATA_LOAD_RESULT.
local function FindWrits()
    for itemID in pairs(Craft.db.prices) do
        if not db.writs[itemID] then
            local name
            if itemID >= RANGE_FIRST and itemID <= RANGE_LAST then
                name = ItemName(itemID)
            else
                name = Plain(C_Item.GetItemNameByID(itemID))
            end
            if name and Target(name) then
                db.writs[itemID] = name
            end
        end
    end
end

-- nome -> itemID dos itens com preço (só os que o cliente já conhece), montado sob demanda.
local nameIndex
local function ResolveByName(name)
    local _, link = C_Item.GetItemInfo(name)
    local id = Plain(link) and tonumber(link:match("item:(%d+)"))
    if id then
        return id
    end
    if not nameIndex then
        nameIndex = {}
        for itemID in pairs(Craft.db.prices) do
            local itemName = Plain(C_Item.GetItemNameByID(itemID))
            if itemName and not Target(itemName) then
                nameIndex[itemName] = itemID
            end
        end
    end
    return nameIndex[name]
end

-- Quantas unidades a escritura pede: "solicita 2x ..." no texto do item, ou 1.
local function RequestedQty(writID)
    if not (C_TooltipInfo and C_TooltipInfo.GetItemByID) then
        return nil
    end
    local ok, data = pcall(C_TooltipInfo.GetItemByID, writID)
    if not (ok and type(data) == "table" and data.lines) then
        return nil
    end
    for _, line in ipairs(data.lines) do
        local text = Plain(line.leftText)
        local qty = text and tonumber(text:match("(%d+)%s*[xX]%s"))
        if qty then
            return qty
        end
    end
end

-- { id, qty } do item pedido, guardado depois de achado. O que não se acha (item fora do
-- cache, tooltip sem "2x") só é tentado de novo depois de um scan novo.
local tried = {} -- writID -> true: já procurado desde o último scan
local function Request(writID)
    local saved = db.targets[writID]
    if saved and saved.id and saved.qtyRead then
        return saved
    end
    local target = Target(db.writs[writID])
    if not target then
        return nil
    end
    saved = saved or {}
    if tried[writID] then
        return saved.id and saved or nil
    end
    tried[writID] = true
    saved.id = saved.id or ResolveByName(target)
    local qty = RequestedQty(writID)
    if qty then
        saved.qty, saved.qtyRead = qty, true
    end
    saved.qty = saved.qty or 1
    db.targets[writID] = saved
    return saved
end

-- Conta ------------------------------------------------------------------------------

-- Custo dos mats de uma receita aprendida (qualquer personagem) que faz o item.
local function CraftCost(itemID)
    local evaluate = Craft.Professions and Craft.Professions.Evaluate
    if not (evaluate and Craft.db.book) then
        return nil
    end
    local best
    for _, professions in pairs(Craft.db.book) do
        for _, profession in pairs(professions) do
            for _, recipe in ipairs(profession.recipes or {}) do
                if recipe.learned and recipe.out == itemID then
                    local result = evaluate(recipe)
                    if result.missing == 0 and result.cost > 0 then
                        local unit = result.cost / (recipe.made or 1)
                        if not best or unit < best then
                            best = unit
                        end
                    end
                end
            end
        end
    end
    return best
end

local function Average(list)
    if not list or #list == 0 then
        return nil
    end
    local sum = 0
    for _, value in ipairs(list) do
        sum = sum + value
    end
    return sum / #list
end

local function Info(name)
    db.info[name] = db.info[name] or {}
    return db.info[name]
end

-- Dados fixos (Modules/WritsData.lua) da escritura, pelo itemID ou pela missão.
local byQuest
local function Static(writID, questID)
    local data = Qolly.WritsData
    if not data then
        return nil
    end
    if writID and data[writID] then
        return data[writID]
    end
    if questID then
        if not byQuest then
            byQuest = {}
            for _, static in pairs(data) do
                byQuest[static.q] = static
            end
        end
        return byQuest[questID]
    end
end

-- Onde entregar: o ponto do mapa da missão aceita, o da tabela fixa ou, sem nenhum,
-- onde já foi entregue. zone, texto com as coordenadas, NPC.
local function Place(info, writID)
    local static = Static(writID, info and info.quest)
    local npc = static and static.npc
    local dest = info and info.dest
    if dest and dest.zone then
        return dest.zone, ("%s %.1f, %.1f"):format(dest.zone, dest.x * 100, dest.y * 100), npc
    end
    if static and static.x then
        local map = static.m and C_Map.GetMapInfo(static.m)
        local zone = map and Plain(map.name) or static.z or "?"
        return zone, ("%s %.1f, %.1f"):format(zone, static.x, static.y), npc
    end
    if info and info.place then
        local zone = info.place:gsub("^.-, ", "")
        return zone, info.place, npc
    end
end

-- Já feita hoje: pela missão aprendida na entrega ou pela da tabela fixa.
local function Done(info, writID)
    local static = Static(writID)
    local quest = (info and info.quest) or (static and static.q)
    if quest and C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        local ok, done = pcall(C_QuestLog.IsQuestFlaggedCompleted, quest)
        return ok and Plain(done) == true
    end
    return false
end

-- Item pedido e o custo dele, calculados uma vez por scan: o custo de craftar passa por
-- todas as receitas de todos os personagens.
local costs, costsScan = {}, nil
local function ItemCost(writID)
    if costsScan ~= Craft.db.scanTime then
        wipe(costs)
        wipe(tried)
        costsScan = Craft.db.scanTime
    end
    local cost = costs[writID]
    if not cost then
        local request = Request(writID)
        cost = { qty = request and request.qty or 1, itemID = request and request.id }
        if cost.itemID then
            cost.ahUnit = Craft.Prices.Get(cost.itemID)
            cost.craftUnit = CraftCost(cost.itemID)
        end
        -- Sem o item ainda (nome fora do cache) não guarda: tenta de novo quando chegar.
        if cost.itemID then
            costs[writID] = cost
        end
    end
    return cost
end

-- Média das bolsas das escrituras que dão a mesma rep: a bolsa cresce com o nível
-- (75 de rep pagou 20-47s, 125 pagou 95s). Recalculada quando entra bolsa nova.
local tierPurses, tierCount
local function TierPurse(rep)
    if tierCount ~= #db.purses then
        tierPurses, tierCount = {}, #db.purses
        for writID, name in pairs(db.writs) do
            local other = db.info[name]
            if other and other.purses then
                local static = Static(writID)
                local tier = other.rep or (static and static.r)
                if tier then
                    tierPurses[tier] = tierPurses[tier] or {}
                    for _, value in ipairs(other.purses) do
                        table.insert(tierPurses[tier], value)
                    end
                end
            end
        end
    end
    return Average(tierPurses[rep])
end

local function Evaluate(writID)
    local name = db.writs[writID]
    local row = Craft.db.prices[writID]
    local entry = {
        id = writID, name = name, target = Target(name),
        writPrice = row and row[1], onAH = row and row[2] or 0, seen = row and row[3],
        owned = C_Item.GetItemCount(writID) or 0,
    }
    local info = db.info[name]
    entry.done = Done(info, writID)
    entry.doneAt = info and info.at

    local cost = ItemCost(writID)
    entry.qty, entry.itemID = cost.qty, cost.itemID
    if entry.itemID then
        local ahUnit, craftUnit = cost.ahUnit, cost.craftUnit
        entry.ahUnit, entry.craftUnit = ahUnit, craftUnit
        local unit = ahUnit
        entry.source = "ah"
        if craftUnit and (not unit or craftUnit < unit) then
            unit, entry.source = craftUnit, "craft"
        end
        entry.itemCost = unit and unit * entry.qty
    end

    local static = Static(writID)
    entry.rep = (info and info.rep) or (static and static.r) or DEFAULT_REP
    entry.repGuess = not ((info and info.rep) or (static and static.r))

    entry.reward = Average(info and info.purses)
    entry.rewardGuess = entry.reward == nil
    if entry.rewardGuess then
        entry.reward = TierPurse(entry.rep)
        entry.rewardTier = entry.reward ~= nil
        entry.reward = entry.reward or Average(db.purses)
    end

    if entry.writPrice and entry.itemCost then
        entry.net = entry.writPrice + entry.itemCost - (entry.reward or 0)
        entry.perRep = entry.net / entry.rep
    end
    return entry
end

-- Meta de reputação e plano de compra ----------------------------------------------------

-- Rep de cada nível até o seguinte (reaction: 4 neutro, 5 amigável, 6 honrado, ...).
local RANK_SIZE = { [4] = 3000, [5] = 6000, [6] = 12000, [7] = 21000 }
local RANK_NAMES = { [5] = "Amigável", [6] = "Honrado", [7] = "Reverenciado", [8] = "Exaltado" }
-- A escritura dá rep às duas facções de suprimento; a meta é a do lado do personagem.
local SUPPLY_WORDS = {
    Horde = { "Durotar" },
    Alliance = { "Commerce", "Comércio" },
}

local function IsSupply(name)
    for _, word in ipairs(SUPPLY_WORDS[UnitFactionGroup("player")] or {}) do
        if name:find(word, 1, true) then
            return true
        end
    end
end

-- nome, reaction, rep dentro do nível, tamanho do nível; nil sem a facção na lista.
local function Standing()
    local api = C_Reputation
    if api and api.GetNumFactions and api.GetFactionDataByIndex then
        for index = 1, api.GetNumFactions() do
            local ok, data = pcall(api.GetFactionDataByIndex, index)
            local name = ok and type(data) == "table" and Plain(data.name)
            if name and IsSupply(name) and data.nextReactionThreshold then
                return name, data.reaction, data.currentStanding - data.currentReactionThreshold,
                    data.nextReactionThreshold - data.currentReactionThreshold
            end
        end
    elseif GetNumFactions and GetFactionInfo then
        for index = 1, GetNumFactions() do
            local name, _, standing, low, high, value, _, _, isHeader = GetFactionInfo(index)
            name = Plain(name)
            if name and not isHeader and IsSupply(name) then
                return name, standing, value - low, high - low
            end
        end
    end
end

-- { faction, need, target }: quanta rep falta para a meta escolhida.
local function Goal()
    local name, reaction, have, size = Standing()
    if not (name and reaction and have and size) then
        return nil
    end
    local need, target = math.max(0, size - have), reaction + 1
    if db.goal == "honored" and reaction < 6 then
        for rank = reaction + 1, 5 do
            need = need + (RANK_SIZE[rank] or 0)
        end
        target = 6
    end
    return { faction = name, need = need, target = RANK_NAMES[target] or "próximo nível" }
end

local plan

-- Da rep mais barata para a mais cara até fechar a meta; as que dão lucro entram sempre.
-- Escritura que você já tem não entra no gasto, só o item.
local function BuildPlan(list)
    local sorted = {}
    for _, entry in ipairs(list) do
        entry.inPlan = nil
        if entry.perRep and not entry.done then
            sorted[#sorted + 1] = entry
        end
    end
    table.sort(sorted, function(a, b)
        return a.perRep < b.perRep
    end)
    local goal = Goal()
    plan = { goal = goal, spend = 0, net = 0, rep = 0, list = {} }
    for _, entry in ipairs(sorted) do
        local wanted = goal and plan.rep < goal.need or (not goal and #plan.list < 10)
        if entry.net <= 0 or wanted then
            local writ = entry.owned > 0 and 0 or entry.writPrice
            entry.inPlan = true
            plan.list[#plan.list + 1] = entry
            plan.spend = plan.spend + writ + entry.itemCost
            plan.net = plan.net + entry.net - (entry.writPrice - writ)
            plan.rep = plan.rep + entry.rep
        end
    end
    return plan
end

local function PlanText()
    if not plan then
        return ""
    end
    local goal = plan.goal
    local head
    if goal then
        if goal.need == 0 then
            head = GOLD .. "Meta " .. goal.target .. " já alcançada.|r "
        else
            head = GOLD .. ("Meta %s: faltam %d rep.|r "):format(goal.target, goal.need)
        end
    else
        head = GREY .. "Facção de suprimentos não achada na janela de reputação (as 10 melhores).|r "
    end
    if #plan.list == 0 then
        return head .. "Nenhuma escritura com a conta completa."
    end
    local text = head .. ("Plano: %d escrituras, %d rep, gasta %s na AH, custo líquido %s"):format(
        #plan.list, plan.rep, Qolly.Money(plan.spend), Signed(plan.net))
    if plan.rep > 0 then
        text = text .. (" (%s por 100 rep)"):format(Signed(plan.net / plan.rep * 100))
    end
    if goal and plan.rep < goal.need then
        text = text .. RED .. (" · faltam %d rep: não há escrituras novas suficientes hoje|r"):format(goal.need - plan.rep)
    end
    return text
end

-- Lista de compras no chat, agrupada pelo lugar de entrega já visto.
local function PrintShopping()
    if not (plan and #plan.list > 0) then
        Qolly.Print("Escrituras: sem plano. Abra a página Escrituras na AH depois de um scan.")
        return
    end
    local groups, order = {}, {}
    for _, entry in ipairs(plan.list) do
        local info = db.info[entry.name]
        local place = Place(info, entry.id) or "local ainda desconhecido"
        if not groups[place] then
            groups[place] = {}
            order[#order + 1] = place
        end
        table.insert(groups[place], entry)
    end
    table.sort(order, function(a, b)
        return #groups[a] > #groups[b]
    end)
    Qolly.Print(PlanText())
    for _, place in ipairs(order) do
        Qolly.Print(GOLD .. place .. "|r")
        for _, entry in ipairs(groups[place]) do
            local writ = entry.owned > 0 and "já tenho" or Qolly.Money(entry.writPrice)
            local _, where = Place(db.info[entry.name], entry.id)
            Qolly.Print(("  %s: escritura %s + %dx item %s%s = %s por 100 rep%s"):format(entry.target, writ,
                entry.qty, Qolly.Money(entry.itemCost), entry.source == "craft" and " (craftando)" or "",
                Signed(entry.perRep * 100), where and (GREY .. " · " .. where .. "|r") or ""))
        end
    end
end

-- Diário de missões: escrituras aceitas e o ponto de entrega de cada uma -----------------

-- uiMapID, x, y (0-1) do ponto de entrega de uma missão aceita.
local function Waypoint(questID)
    if C_QuestLog.GetNextWaypoint then
        local ok, mapID, x, y = pcall(C_QuestLog.GetNextWaypoint, questID)
        if ok and Plain(mapID) and Plain(x) and Plain(y) then
            return mapID, x, y
        end
    end
    -- Sem waypoint: o mapa da missão e o marcador dela nesse mapa.
    local ok, mapID = pcall(GetQuestUiMapID, questID)
    mapID = ok and Plain(mapID)
    if mapID and mapID > 0 and C_QuestLog.GetQuestsOnMap then
        local found, quests = pcall(C_QuestLog.GetQuestsOnMap, mapID)
        for _, quest in ipairs(found and type(quests) == "table" and quests or {}) do
            if Plain(quest.questID) == questID and Plain(quest.x) and Plain(quest.y) then
                return mapID, quest.x, quest.y
            end
        end
    end
end

-- Escrituras no diário: { name, questID, ready } (ready = item já na bolsa, pronta).
local function LogWrits()
    local list = {}
    if not (C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then
        return list
    end
    for index = 1, C_QuestLog.GetNumQuestLogEntries() do
        local ok, info = pcall(C_QuestLog.GetInfo, index)
        local title = ok and type(info) == "table" and not info.isHeader and Plain(info.title)
        local questID = title and Plain(info.questID)
        if questID and Target(title) then
            local complete = C_QuestLog.IsComplete and C_QuestLog.IsComplete(questID)
            list[#list + 1] = { name = title, questID = questID, ready = Plain(complete) == true }
        end
    end
    return list
end

-- Guarda missão e ponto de entrega de cada escritura aceita.
local function ScanQuestLog()
    local changed = false
    for _, writ in ipairs(LogWrits()) do
        local info = Info(writ.name)
        info.quest = writ.questID
        local mapID, x, y = Waypoint(writ.questID)
        if mapID then
            local map = C_Map.GetMapInfo(mapID)
            local dest = { map = mapID, x = x, y = y, zone = map and Plain(map.name) or ("mapa " .. mapID) }
            local old = info.dest
            if not (old and old.map == dest.map and math.abs(old.x - x) < 0.001 and math.abs(old.y - y) < 0.001) then
                info.dest = dest
                changed = true
                Qolly.Log(("Escrituras: %s entrega em %s %.1f, %.1f (mapa %d)."):format(
                    writ.name, dest.zone, x * 100, y * 100, mapID))
            end
        end
    end
    return changed
end

-- Rota no chat: as escrituras do diário agrupadas pela zona de entrega.
local function PrintRoute()
    ScanQuestLog()
    local groups, order = {}, {}
    for _, writ in ipairs(LogWrits()) do
        local info = db.info[writ.name]
        local zone = Place(info) or "sem ponto no mapa"
        if not groups[zone] then
            groups[zone] = {}
            order[#order + 1] = zone
        end
        table.insert(groups[zone], writ)
    end
    if #order == 0 then
        Qolly.Print("Escrituras: nenhuma no diário. Use as escrituras da bolsa para aceitar as missões.")
        return
    end
    table.sort(order, function(a, b)
        return #groups[a] > #groups[b]
    end)
    for _, zone in ipairs(order) do
        Qolly.Print(("%s%s|r (%d)"):format(GOLD, zone, #groups[zone]))
        for _, writ in ipairs(groups[zone]) do
            local _, where = Place(db.info[writ.name])
            Qolly.Print(("  %s%s · %s"):format(Target(writ.name), writ.ready and "" or (RED .. " (falta o item)|r"),
                where or "?"))
        end
    end
end

-- Entregas: rep, ID da missão e a Bolsa de Moedas --------------------------------------

local turnIn      -- { name, at } da escritura sendo entregue agora
local lastTurnIn  -- a última entregue, para a mensagem de reputação
local opening     -- { at, money } da bolsa aberta agora
-- A mensagem de reputação chega antes do QUEST_TURNED_IN: fica guardada até a entrega.
local earlyRep    -- { amount, at }

local function OnQuestComplete()
    local title = Plain(GetTitleText and GetTitleText())
    if not (title and Target(title)) then
        turnIn = nil
        return
    end
    turnIn = { name = title }
    local link = GetQuestItemLink and Plain(GetQuestItemLink("reward", 1))
    local purse = link and tonumber(link:match("item:(%d+)"))
    if purse then
        db.purseIDs[purse] = true
    end
end

local function OnTurnedIn(questID)
    questID = Plain(questID)
    local title = questID and Plain(C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(questID))
    local name = (title and Target(title) and title) or (turnIn and turnIn.name)
    turnIn = nil
    if not name then
        return
    end
    local info = Info(name)
    info.quest, info.at = questID or info.quest, time()
    -- Onde foi entregue: se repetir sempre igual, dá para planejar a compra por zona.
    local zone, sub = Plain(GetRealZoneText()), Plain(GetSubZoneText())
    if zone then
        info.zones = info.zones or {}
        local place = (sub and sub ~= "" and sub ~= zone) and (sub .. ", " .. zone) or zone
        info.zones[place] = (info.zones[place] or 0) + 1
        info.place = place
    end
    lastTurnIn = { name = name, at = GetTime(), rep = 0 }
    if earlyRep and GetTime() - earlyRep.at <= REP_WINDOW then
        lastTurnIn.rep = earlyRep.amount
        info.rep = earlyRep.amount
    end
    earlyRep = nil
    db.unopened[#db.unopened + 1] = name
    Qolly.Log(("Escrituras: entregue %s (missão %s)."):format(name, tostring(questID)))
    Writs.Refresh()
end

local function OnFaction(message)
    message = Plain(message)
    local amount = message and tonumber(message:match("(%d+)%D*$"))
    if not amount then
        return
    end
    if not (lastTurnIn and GetTime() - lastTurnIn.at <= REP_WINDOW) then
        -- Entrega ainda não registrada: guarda a maior das que chegarem juntas.
        if not (earlyRep and GetTime() - earlyRep.at <= REP_WINDOW and earlyRep.amount >= amount) then
            earlyRep = { amount = amount, at = GetTime() }
        end
        return
    end
    -- A escritura também pode dar rep a outras facções: fica a maior.
    if amount and amount > lastTurnIn.rep then
        lastTurnIn.rep = amount
        Info(lastTurnIn.name).rep = amount
        Writs.Refresh()
    end
end

local function OnUseItem(bag, slot)
    local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
    local itemID = ok and type(info) == "table" and Plain(info.itemID)
    if itemID and db.purseIDs[itemID] then
        opening = { at = GetTime(), money = GetMoney() }
    end
end

local function OnMoney()
    if not (opening and GetTime() - opening.at <= PURSE_WINDOW) then
        return
    end
    local gained = GetMoney() - opening.money
    opening = nil
    if gained <= 0 then
        return
    end
    db.purses[#db.purses + 1] = gained
    while #db.purses > KEEP_PURSES do
        table.remove(db.purses, 1)
    end
    -- A bolsa é da escritura mais antiga ainda não aberta.
    local name = table.remove(db.unopened, 1)
    if name then
        local info = Info(name)
        info.purses = info.purses or {}
        table.insert(info.purses, gained)
        while #info.purses > 5 do
            table.remove(info.purses, 1)
        end
    end
    Qolly.Log(("Escrituras: Bolsa de Moedas deu %s (%s)."):format(Qolly.Money(gained), name or "escritura antiga"))
    Writs.Refresh()
end

if C_Container and C_Container.UseContainerItem then
    hooksecurefunc(C_Container, "UseContainerItem", function(bag, slot)
        if db then
            pcall(OnUseItem, bag, slot)
        end
    end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "QUEST_COMPLETE", "QUEST_TURNED_IN", "CHAT_MSG_COMBAT_FACTION_CHANGE",
    "PLAYER_MONEY", "ITEM_DATA_LOAD_RESULT", "BAG_UPDATE_DELAYED", "QUEST_LOG_UPDATE", "QUEST_ACCEPTED" }) do
    pcall(events.RegisterEvent, events, event)
end

local loadTimer, questTimer
events:SetScript("OnEvent", function(_, event, ...)
    if not db then
        return
    end
    if event == "QUEST_COMPLETE" then
        Qolly.Safe("escrituras", OnQuestComplete)
    elseif event == "QUEST_TURNED_IN" then
        Qolly.Safe("escrituras", OnTurnedIn, ...)
    elseif event == "CHAT_MSG_COMBAT_FACTION_CHANGE" then
        Qolly.Safe("escrituras", OnFaction, ...)
    elseif event == "PLAYER_MONEY" then
        Qolly.Safe("escrituras", OnMoney)
    elseif event == "QUEST_LOG_UPDATE" or event == "QUEST_ACCEPTED" then
        -- O diário muda o tempo todo: lê no máximo uma vez a cada 2 s.
        if not questTimer then
            questTimer = C_Timer.NewTimer(2, function()
                questTimer = nil
                Qolly.Safe("escrituras", function()
                    if ScanQuestLog() then
                        Writs.Refresh()
                    end
                end)
            end)
        end
    else
        -- Só a informação que nós pedimos conta: a AH e outros addons carregam milhares
        -- de itens, e redesenhar a cada um travava a compra.
        if event == "ITEM_DATA_LOAD_RESULT" then
            local itemID = Plain((...))
            if not (itemID and requested[itemID]) then
                return
            end
            arrived = true
        end
        if not Writs.IsOpen() or loadTimer then
            return
        end
        loadTimer = C_Timer.NewTimer(2, function()
            loadTimer = nil
            Qolly.Safe("escrituras", function()
                if arrived then
                    arrived = false
                    wipe(tried)
                    FindWrits()
                end
                Writs.Refresh()
            end)
        end)
    end
end)

AH.AddListener({
    finish = function()
        nameIndex = nil
        FindWrits()
        Writs.Refresh()
    end,
})

-- Página ---------------------------------------------------------------------------------

local ROW_HEIGHT = 20
local COLUMNS = {
    { label = "Escritura (item pedido)", x = 8, width = 226 },
    { label = "Escritura", x = 238, width = 76, right = true },
    { label = "Item pedido", x = 318, width = 84, right = true },
    { label = "Bolsa", x = 406, width = 66, right = true },
    { label = "Custo líquido", x = 476, width = 84, right = true },
    { label = "/ 100 rep", x = 564, width = 70, right = true },
    { label = "Hoje", x = 640, width = 80 },
}

local frame, content, status
local rows = {}
local entries = {}

local function Guess(text, guess)
    return guess and (GREY .. "~|r" .. text) or text
end

local SORTS = {
    rep = function(a, b)
        if (a.perRep ~= nil) ~= (b.perRep ~= nil) then
            return a.perRep ~= nil
        end
        if a.perRep and a.perRep ~= b.perRep then
            return a.perRep < b.perRep
        end
        return (a.target or "") < (b.target or "")
    end,
    name = function(a, b)
        return (a.target or "") < (b.target or "")
    end,
}

local function ShowTip(row)
    local entry = row.entry
    if not entry then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(entry.id)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(Qolly.TAG .. "a conta", 1, 0.82, 0)
    local function Line(left, right)
        GameTooltip:AddDoubleLine(left, right, 1, 1, 1, 1, 1, 1)
    end
    Line(("Escritura na AH (%d à venda)"):format(entry.onAH), entry.writPrice and Qolly.Money(entry.writPrice) or "sem preço")
    if not entry.itemID then
        Line(entry.target or "?", GREY .. "item não achado|r")
    else
        local label = ("%dx %s"):format(entry.qty, entry.target)
        if entry.ahUnit then
            Line(label .. " na AH", Qolly.Money(entry.ahUnit * entry.qty))
        else
            Line(label .. " na AH", GREY .. "sem preço|r")
        end
        if entry.craftUnit then
            Line("  ou craftando (mats)", Qolly.Money(entry.craftUnit * entry.qty))
        end
    end
    if entry.reward then
        Line(entry.rewardGuess and (entry.rewardTier and ("Bolsa de Moedas (média das de %d de rep)"):format(entry.rep)
            or "Bolsa de Moedas (média das outras)") or "Bolsa de Moedas (desta escritura)",
            "-" .. Qolly.Money(entry.reward))
    else
        Line("Bolsa de Moedas", GREY .. "ainda não aprendida|r")
    end
    if entry.net then
        Line("Custo líquido", Signed(entry.net))
        Line(("Reputação%s"):format(entry.repGuess and " (padrão Expert)" or ""), tostring(entry.rep))
        Line("Custo por 100 de rep", Signed(entry.perRep * 100))
    end
    if entry.writPrice then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(("Vender a escritura em vez de entregar: %s (já sem os 5%%)."):format(
            Qolly.Money(entry.writPrice * AH_CUT)), 0.7, 0.7, 0.7, true)
    end
    local info = db.info[entry.name]
    local _, where, npc = Place(info, entry.id)
    if where then
        GameTooltip:AddLine(" ")
        Line("Entregar em", where)
        if npc then
            Line("  para", npc)
        end
    end
    if info and info.zones then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Entregue em:", 1, 0.82, 0)
        for place, count in pairs(info.zones) do
            Line("  " .. place, count .. "x")
        end
    end
    if entry.done then
        GameTooltip:AddLine("Já entregue: o jogo ainda não libera de novo.", 1, 0.4, 0.4, true)
    end
    GameTooltip:AddLine(Qolly.TAG .. "Clique: buscar a escritura · Shift+clique: buscar o item", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function CreateRow(index)
    local row = CreateFrame("Button", nil, content)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
    row:SetPoint("RIGHT", content, "RIGHT", 0, 0)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.planMark = row:CreateTexture(nil, "ARTWORK")
    row.planMark:SetPoint("TOPLEFT", 0, -2)
    row.planMark:SetPoint("BOTTOMLEFT", 0, 2)
    row.planMark:SetWidth(3)
    row.planMark:SetColorTexture(1, 0.82, 0, 0.9)
    row.owned = row:CreateTexture(nil, "BACKGROUND")
    row.owned:SetAllPoints()
    row.owned:SetColorTexture(0.3, 0.6, 1, 0.15)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", COLUMNS[1].x - 4, 0)
    row.cells = {}
    for column, spec in ipairs(COLUMNS) do
        local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetPoint("LEFT", row, "LEFT", spec.x, 0)
        text:SetWidth(spec.width)
        text:SetJustifyH(spec.right and "RIGHT" or "LEFT")
        text:SetWordWrap(false)
        row.cells[column] = text
    end
    row.cells[1]:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.cells[1]:SetWidth(COLUMNS[1].width - 18)
    row:SetScript("OnClick", function(self)
        local entry = self.entry
        if not entry then
            return
        end
        if IsShiftKeyDown() and entry.target then
            AH.Browse(entry.target)
        else
            AH.Browse(entry.name)
        end
    end)
    row:SetScript("OnEnter", function(self)
        Qolly.Safe("escrituras", ShowTip, self)
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    rows[index] = row
    return row
end

local function TodayText(entry)
    local info = db.info[entry.name]
    local place = Place(info, entry.id)
    if place then
        place = " " .. GREY .. place .. "|r"
    end
    if entry.done then
        return RED .. "feita|r" .. (place or "")
    end
    return GREEN .. "livre|r" .. (place or "")
end

local function StatusText(count, priced)
    if not Craft.db.scanTime then
        return "Sem scan ainda: clique em Scan da AH, no alto."
    end
    local text = ("%d escrituras na AH, %d com a conta completa · scan de há %s"):format(
        count, priced, Qolly.Ago(time() - Craft.db.scanTime))
    if #db.purses == 0 then
        text = text .. GREY .. " · Bolsa de Moedas ainda não aprendida: abra uma depois de entregar|r"
    end
    return text
end

function Writs.Refresh()
    if not (frame and frame:IsVisible()) then
        return
    end
    wipe(entries)
    local priced = 0
    for writID in pairs(db.writs) do
        if Craft.db.prices[writID] or C_Item.GetItemCount(writID) > 0 then
            local entry = Evaluate(writID)
            if not (db.hideDone and entry.done) then
                entries[#entries + 1] = entry
            end
            if entry.perRep then
                priced = priced + 1
            end
        end
    end
    table.sort(entries, SORTS[db.sort or "rep"])
    status:SetText(StatusText(#entries, priced))
    BuildPlan(entries)
    frame.plan:SetText(PlanText())
    frame.goal:SetText(db.goal == "honored" and "Meta: Honrado" or "Meta: próximo nível")
    for index, entry in ipairs(entries) do
        local row = rows[index] or CreateRow(index)
        row.entry = entry
        row.icon:SetTexture(C_Item.GetItemIconByID(entry.itemID or entry.id) or 134400)
        row.owned:SetShown(entry.owned > 0)
        row.planMark:SetShown(entry.inPlan == true)
        local label = (entry.target or entry.name or "?")
        if entry.qty > 1 then
            label = entry.qty .. "x " .. label
        end
        if entry.owned > 0 then
            label = label .. GOLD .. " (tenho)|r"
        end
        local cells = row.cells
        cells[1]:SetText(entry.done and (GREY .. label .. "|r") or label)
        cells[2]:SetText(entry.writPrice and Qolly.Money(entry.writPrice) or GREY .. "-|r")
        if entry.itemCost then
            cells[3]:SetText((entry.source == "craft" and (GOLD .. "c|r ") or "") .. Qolly.Money(entry.itemCost))
        else
            cells[3]:SetText(GREY .. (entry.itemID and "sem preço" or "?") .. "|r")
        end
        cells[4]:SetText(entry.reward and Guess(Qolly.Money(entry.reward), entry.rewardGuess) or GREY .. "?|r")
        cells[5]:SetText(entry.net and Signed(entry.net) or GREY .. "-|r")
        cells[6]:SetText(entry.perRep and Guess(Signed(entry.perRep * 100), entry.repGuess or entry.rewardGuess) or GREY .. "-|r")
        cells[7]:SetText(TodayText(entry))
        row:Show()
    end
    for index = #entries + 1, #rows do
        rows[index].entry = nil
        rows[index]:Hide()
    end
    content:SetHeight(math.max(1, #entries * ROW_HEIGHT))
end

local function CreatePage(parent)
    frame = CreateFrame("Frame", "QollyWritsPage", parent)

    local previous
    for _, sort in ipairs({ { key = "rep", label = "Custo da rep" }, { key = "name", label = "Nome" } }) do
        local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        button:SetSize(100, 20)
        if previous then
            button:SetPoint("LEFT", previous, "RIGHT", 4, 0)
        else
            button:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -4)
        end
        button:SetText(sort.label)
        button:SetScript("OnClick", function()
            db.sort = sort.key
            Qolly.Safe("escrituras", Writs.Refresh)
        end)
        previous = button
    end

    local hide = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    hide:SetSize(22, 22)
    hide:SetPoint("LEFT", previous, "RIGHT", 10, 0)
    hide.text = hide:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hide.text:SetPoint("LEFT", hide, "RIGHT", 2, 0)
    hide.text:SetText("Esconder as já feitas")
    hide:SetScript("OnShow", function(self)
        self:SetChecked(db.hideDone and true or false)
    end)
    hide:SetScript("OnClick", function(self)
        db.hideDone = self:GetChecked() and true or false
        Qolly.Safe("escrituras", Writs.Refresh)
    end)

    local search = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    search:SetSize(150, 20)
    search:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -4)
    search:SetText("Buscar escrituras")
    search:SetScript("OnClick", function()
        AH.Browse("Escritura do Artífice")
    end)

    frame.goal = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.goal:SetSize(140, 20)
    frame.goal:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -28)
    frame.goal:SetScript("OnClick", function()
        db.goal = db.goal ~= "honored" and "honored" or nil
        Qolly.Safe("escrituras", Writs.Refresh)
    end)

    local shopping = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    shopping:SetSize(120, 20)
    shopping:SetPoint("LEFT", frame.goal, "RIGHT", 4, 0)
    shopping:SetText("Lista de compras")
    shopping:SetScript("OnClick", function()
        Qolly.Safe("escrituras", PrintShopping)
    end)

    status = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    status:SetPoint("LEFT", shopping, "RIGHT", 8, 0)
    status:SetPoint("RIGHT", frame, "RIGHT", -8, 0)
    status:SetJustifyH("LEFT")
    status:SetWordWrap(false)

    frame.plan = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.plan:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -52)
    frame.plan:SetPoint("RIGHT", frame, "RIGHT", -8, 0)
    frame.plan:SetHeight(24)
    frame.plan:SetJustifyH("LEFT")
    frame.plan:SetJustifyV("TOP")

    for _, column in ipairs(COLUMNS) do
        local header = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        header:SetPoint("TOPLEFT", frame, "TOPLEFT", 4 + column.x, -80)
        header:SetWidth(column.width)
        header:SetJustifyH(column.right and "RIGHT" or "LEFT")
        header:SetText(column.label)
    end

    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -96)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -24, 22)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    scroll:SetScript("OnSizeChanged", function(_, width)
        content:SetWidth(width)
    end)

    local legend = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    legend:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 8, 6)
    legend:SetPoint("RIGHT", frame, "RIGHT", -8, 0)
    legend:SetJustifyH("LEFT")
    legend:SetText("barra dourada = no plano · ~ = estimado (rep 125 ou bolsa média) · c = craftar sai mais barato · verde = dá lucro · azul = você tem")

    frame:SetScript("OnShow", function()
        Qolly.Safe("escrituras", function()
            FindWrits()
            Writs.Refresh()
        end)
    end)
end

function Writs.IsOpen()
    return frame ~= nil and frame:IsVisible()
end

function Writs.Embed(parent)
    if not frame then
        CreatePage(parent)
    end
    frame:SetParent(parent)
    frame:ClearAllPoints()
    frame:SetAllPoints(parent)
    C_Timer.After(0, function()
        Qolly.Safe("escrituras", Writs.Refresh)
    end)
    return frame
end

Qolly.RegisterModule("escrituras", {
    help = "(as 5 escrituras com a rep mais barata) | compras (plano até a meta, por local de entrega) | rota (as do diário por zona de entrega)",
    command = function(argument)
        if strtrim(argument or ""):lower() == "rota" then
            PrintRoute()
            return
        end
        FindWrits()
        local all, list = {}, {}
        for writID in pairs(db.writs) do
            if Craft.db.prices[writID] or C_Item.GetItemCount(writID) > 0 then
                local entry = Evaluate(writID)
                all[#all + 1] = entry
                if entry.perRep and not entry.done then
                    list[#list + 1] = entry
                end
            end
        end
        if strtrim(argument or ""):lower() == "compras" then
            BuildPlan(all)
            PrintShopping()
            return
        end
        table.sort(list, SORTS.rep)
        if #list == 0 then
            Qolly.Print("Escrituras: nenhuma com a conta completa. Faça um scan da AH.")
            return
        end
        for index = 1, math.min(5, #list) do
            local entry = list[index]
            Qolly.Print(("%s: %s por 100 de rep (escritura %s + item %s)"):format(entry.target,
                Signed(entry.perRep * 100), Qolly.Money(entry.writPrice), Qolly.Money(entry.itemCost)))
        end
    end,
    init = function(saved)
        db = saved
        db.writs = db.writs or {}       -- itemID -> nome da escritura
        db.targets = db.targets or {}   -- itemID -> { id, qty } do item pedido
        db.info = db.info or {}         -- nome -> { quest, at, rep, purses }
        db.purses = db.purses or {}     -- dinheiro de cada Bolsa de Moedas aberta
        db.purseIDs = db.purseIDs or {} -- itemID das bolsas de recompensa
        db.purseIDs[284584] = true      -- Bolsa de Moedas (Coin Pouch)
        db.unopened = db.unopened or {} -- escrituras entregues com a bolsa ainda fechada
    end,
})
