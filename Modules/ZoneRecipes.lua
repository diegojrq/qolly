-- Receitas da zona: aba lateral no mapa com as receitas de profissão da zona aberta nele,
-- separadas por quem vende (NPC com coordenada) e por quem dropa (mob com coordenada e
-- nível). Clicar marca o lugar no mapa; Shift+clique numa receita linka no chat.
--
-- De onde vêm os dados (tudo dentro do Qolly, sem depender de outro addon ligado):
--   - Receitas e vendedores: Qolly.RecipeData (ZoneRecipesData.lua), um recorte do
--     ForeverDB gerado por tools/import_foreverdb_recipes.py: perícia exigida, receitas
--     novas do Forever, preço, estoque limitado, reputação, Merchant's Favor e onde cada
--     vendedor fica (visto no Forever ou ainda do Classic).
--   - Drops: Qolly.RecipeDrops (ZoneRecipeDrops.lua), do CMaNGOS classic-db, gerado por
--     tools/import_cmangos_recipe_drops.py: quem dropa cada receita, com a chance, e onde
--     esses bichos nascem (coordenadas do mundo, convertidas aqui para o mapa da zona).
--     Receita que cai de bicho demais (drop mundial) fica de fora: não é "da zona".
--   - Questie (opcional): se estiver ligado, soma o banco dele do Forever, que tem as zonas
--     e os bichos novos (Hyjal etc.) que o Classic não tem, e os vendedores que o ForeverDB
--     não tem; e os nomes dos NPCs saem em português. Esse índice é montado uma vez por
--     sessão, aos poucos, na primeira vez que a aba abre.
local _, Qolly = ...

local ZR = {}
Qolly.ZoneRecipes = ZR

local WIDTH, HEIGHT = 380, 560
local ROW_HEIGHT, HEADER_HEIGHT = 18, 20
-- Largura das abas de outros addons na borda do mapa (mesma das Missões concluídas).
local TAB_GAP = 46
-- Receitas checadas no Questie por quadro na montagem do índice.
local BATCH = 150
-- Receita que cai de mais bichos que isto é drop mundial.
local WORLD_DROP = 20

local db
local panel, tab
local rows = {}
local questieIndex     -- [areaId] = { vendors = {[npcID] = source}, drops = {[npcID] = source} }
local building         -- montagem em andamento: { ids, at }
local waiting = {}     -- quem espera o índice ficar pronto
local vendorsByMap     -- [mapa do jogo] = {[npcID] = source}, do ForeverDB
local recipes = {}     -- [itemID] = { id, line, skill, spell, new, rep, fav, chance, classic }

local function Plain(value)
    if value == nil or (Qolly.IsSecret and Qolly.IsSecret(value)) then
        return nil
    end
    return value
end

local function Module(name)
    local loader = _G.QuestieLoader
    if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then
        return nil
    end
    local ok, module = pcall(loader.ImportModule, loader, name)
    return ok and type(module) == "table" and module or nil
end

local function Lib()
    local lib = _G.LibQuestieDB
    if Qolly.HasAddon("Questie") and type(lib) == "table" and lib.Item and lib.Npc then
        return lib
    end
end

local function Data()
    return Qolly.RecipeData
end

local function Drops()
    return Qolly.RecipeDrops
end

function ZR.Available()
    return Data() ~= nil
end

function ZR.HasQuestie()
    return Lib() ~= nil and Qolly.ZoneLeads ~= nil
end

local function Get(entity, id, field)
    local ok, value = pcall(entity.Get, id, field)
    return ok and value or nil
end

-- Receitas do ForeverDB -------------------------------------------------------------------

local function Recipe(item)
    local recipe = recipes[item]
    if recipe then
        return recipe
    end
    local row = Data() and Data().recipes[item]
    if not row then
        return nil
    end
    recipe = {
        id = item, line = row[1], skill = row[2], spell = row[3], new = row[4] == 1,
        rep = row[5] ~= 0 and row[5] or nil, fav = row[6] ~= 0 and row[6] or nil,
    }
    recipes[item] = recipe
    return recipe
end

local function PlayerSide()
    local faction = UnitFactionGroup("player")
    return faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
end

-- Nome do NPC no idioma do jogo (Questie, se ligado) ou o dos dados, em inglês.
local function NpcName(npc, fallback)
    local lib = Lib()
    return (lib and Plain(Get(lib.Npc, npc, "name"))) or fallback or ("#" .. npc)
end

-- Vendedores por mapa, montado uma vez (são poucas centenas).
local function VendorsByMap()
    if vendorsByMap then
        return vendorsByMap
    end
    vendorsByMap = {}
    local data = Data()
    if not data then
        return vendorsByMap
    end
    local side = PlayerSide()
    for item, row in pairs(data.vendors) do
        local recipe = Recipe(item)
        for at = 1, #row, 3 do
            local npc, price, limited = row[at], row[at + 1], row[at + 2] == 1
            local place = data.npcs[npc]
            if recipe and place and (place[5] == "" or not side or place[5] == side) then
                local map = place[2]
                local list = vendorsByMap[map]
                if not list then
                    list = {}
                    vendorsByMap[map] = list
                end
                local source = list[npc]
                if not source then
                    source = { npc = npc, fallback = place[1], x = place[3] / 100, y = place[4] / 100,
                        seen = place[6] == 1, items = {}, prices = {}, limited = {} }
                    list[npc] = source
                end
                source.items[#source.items + 1] = recipe
                source.prices[item] = price
                source.limited[item] = limited
            end
        end
    end
    return vendorsByMap
end

-- Drops (CMaNGOS) ---------------------------------------------------------------------------
-- Os spawns vêm em coordenadas do mundo; o próprio cliente diz onde fica cada mapa no mundo
-- (C_Map.GetWorldPosFromMapPos) e de qual zona é cada ponto do continente
-- (C_Map.GetMapInfoAtPosition), então a conversão é feita aqui, uma vez por zona.

local mapRects = {}    -- [mapa] = { continent, top, left, height, width } ou false

local function MapRect(map)
    local rect = mapRects[map]
    if rect ~= nil then
        return rect or nil
    end
    rect = false
    if C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local ok, continent, topLeft = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(0, 0))
        local ok2, _, bottomRight = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(1, 1))
        if ok and ok2 and continent and topLeft and bottomRight then
            local top, left = topLeft:GetXY()
            local bottom, right = bottomRight:GetXY()
            if top ~= bottom and left ~= right then
                rect = { continent = continent, top = top, left = left,
                    height = top - bottom, width = left - right }
            end
        end
    end
    mapRects[map] = rect
    return rect or nil
end

-- Mundo (x para o norte, y para o oeste) -> mapa (0-1).
local function ToMap(rect, worldX, worldY)
    return (rect.left - worldY) / rect.width, (rect.top - worldX) / rect.height
end

-- A página Farm da AH usa as mesmas contas e nomes.
ZR.NpcName, ZR.MapRect, ZR.ToMap = NpcName, MapRect, ToMap

local function ContinentOf(map)
    local info = C_Map.GetMapInfo(map)
    for _ = 1, 6 do
        if not info then
            return nil
        end
        if Enum.UIMapType and info.mapType == Enum.UIMapType.Continent then
            return info.mapID
        end
        info = info.parentMapID and info.parentMapID ~= 0 and C_Map.GetMapInfo(info.parentMapID)
    end
end

-- O ponto do mundo é da zona `map`? O retângulo de uma zona pega pedaço das vizinhas, então
-- pergunta ao continente de quem é o ponto. Sem como perguntar, vale o retângulo.
local function InZone(map, continent, worldX, worldY)
    local rect = continent and MapRect(continent)
    if not (rect and C_Map.GetMapInfoAtPosition) then
        return true
    end
    local u, v = ToMap(rect, worldX, worldY)
    local ok, info = pcall(C_Map.GetMapInfoAtPosition, continent, u, v)
    if not ok then
        return true
    end
    for _ = 1, 4 do
        if not info then
            return false
        end
        if info.mapID == map then
            return true
        end
        info = info.parentMapID and info.parentMapID ~= 0 and C_Map.GetMapInfo(info.parentMapID)
    end
    return false
end

-- Um ponto para marcar: o spawn mais perto do meio dos spawns na zona (0-1).
local function Spot(spots)
    local sumX, sumY = 0, 0
    for _, spot in ipairs(spots) do
        sumX, sumY = sumX + spot[1], sumY + spot[2]
    end
    local best, bestDistance
    for _, spot in ipairs(spots) do
        local distance = (spot[1] - sumX / #spots) ^ 2 + (spot[2] - sumY / #spots) ^ 2
        if not bestDistance or distance < bestDistance then
            best, bestDistance = spot, distance
        end
    end
    return best[1], best[2], #spots
end

local dropsByMap = {}  -- [mapa] = {[bicho] = source}

local function DropsForMap(map)
    local cached = dropsByMap[map]
    if cached then
        return cached
    end
    local result = {}
    dropsByMap[map] = result
    local data, rect = Drops(), MapRect(map)
    if not (data and rect) then
        return result
    end
    local continent = ContinentOf(map)
    for mob, row in pairs(data.mobs) do
        local spots = {}
        for c, x, y in row[4]:gmatch("(%d+) (%-?%d+) (%-?%d+)") do
            if tonumber(c) == rect.continent then
                x, y = tonumber(x), tonumber(y)
                local u, v = ToMap(rect, x, y)
                if u >= 0 and u <= 1 and v >= 0 and v <= 1 and InZone(map, continent, x, y) then
                    spots[#spots + 1] = { u, v }
                end
            end
        end
        if #spots > 0 then
            local x, y, count = Spot(spots)
            result[mob] = { npc = mob, fallback = row[1], minLevel = row[2], maxLevel = row[3],
                x = x, y = y, count = count, items = {}, chances = {} }
        end
    end
    for item, list in pairs(data.drops) do
        local recipe = Recipe(item)
        for at = 1, #list, 2 do
            local source = recipe and result[list[at]]
            if source then
                source.items[#source.items + 1] = recipe
                source.chances[item] = list[at + 1] / 100
            end
        end
    end
    for mob, source in pairs(result) do
        if #source.items == 0 then
            result[mob] = nil
        end
    end
    return result
end

-- Drops e vendedores do Questie (opcional) ------------------------------------------------

local npcCache = {}

local function NpcFacts(lib, questieDB, npc)
    local facts = npcCache[npc]
    if facts then
        return facts
    end
    facts = {
        minLevel = Get(lib.Npc, npc, "minLevel"),
        maxLevel = Get(lib.Npc, npc, "maxLevel"),
        spawns = Get(lib.Npc, npc, "spawns"),
        friendly = true,
    }
    if questieDB and questieDB.IsFriendlyToPlayer then
        local ok, result = pcall(questieDB.IsFriendlyToPlayer, Get(lib.Npc, npc, "friendlyToFaction"))
        facts.friendly = (not ok) or (result and true or false)
    end
    npcCache[npc] = facts
    return facts
end

-- Pontos do Questie (0-100) que caem no mapa, em 0-1.
local function QuestieSpots(points)
    local spots = {}
    for _, xy in ipairs(points) do
        local x, y = tonumber(xy[1]), tonumber(xy[2])
        if x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
            spots[#spots + 1] = { x / 100, y / 100 }
        end
    end
    return spots
end

local function AddSource(lib, questieDB, kind, npc, recipe)
    local facts = NpcFacts(lib, questieDB, npc)
    if kind == "vendors" and not facts.friendly then
        return
    end
    if type(facts.spawns) ~= "table" then
        return
    end
    for area, points in pairs(facts.spawns) do
        if type(area) == "number" and type(points) == "table" then
            local zone = questieIndex[area]
            if not zone then
                zone = { vendors = {}, drops = {} }
                questieIndex[area] = zone
            end
            local source = zone[kind][npc]
            if not source then
                local spots = QuestieSpots(points)
                local x, y, count
                if #spots > 0 then
                    x, y, count = Spot(spots)
                end
                source = { npc = npc, x = x, y = y, count = count,
                    minLevel = facts.minLevel, maxLevel = facts.maxLevel, items = {} }
                zone[kind][npc] = source
            end
            source.items[#source.items + 1] = recipe
        end
    end
end

local function CheckItem(lib, questieDB, id)
    local recipe = Recipe(id)
    for _, npc in ipairs(Get(lib.Item, id, "vendors") or {}) do
        AddSource(lib, questieDB, "vendors", npc, recipe)
    end
    local drops = Get(lib.Item, id, "npcDrops")
    if type(drops) == "table" and #drops <= WORLD_DROP then
        for _, npc in ipairs(drops) do
            AddSource(lib, questieDB, "drops", npc, recipe)
        end
    end
end

local function Step()
    local job = building
    local lib = Lib()
    if not (job and lib) then
        building = nil
        return
    end
    local questieDB = Module("QuestieDB")
    local last = math.min(job.at + BATCH - 1, #job.ids)
    for at = job.at, last do
        CheckItem(lib, questieDB, job.ids[at])
    end
    job.at = last + 1
    if job.at <= #job.ids then
        C_Timer.After(0, function()
            Qolly.Safe("receitas da zona", Step)
        end)
        return
    end
    building = nil
    npcCache = {}
    local callbacks = waiting
    waiting = {}
    for _, callback in ipairs(callbacks) do
        Qolly.Safe("receitas da zona", callback)
    end
end

-- O índice do Questie pronto, ou nil enquanto monta (chama `onReady` quando terminar).
local function QuestieIndex(onReady)
    if questieIndex and not building then
        return questieIndex
    end
    if onReady then
        waiting[#waiting + 1] = onReady
    end
    if building or not (Lib() and Data()) then
        return nil
    end
    local ids = {}
    for item in pairs(Data().recipes) do
        ids[#ids + 1] = item
    end
    questieIndex = {}
    building = { ids = ids, at = 1 }
    C_Timer.After(0, function()
        Qolly.Safe("receitas da zona", Step)
    end)
    return nil
end

-- Profissões e conhecidas -------------------------------------------------------------

local function MySkillLines()
    local mine = {}
    if GetProfessions and GetProfessionInfo then
        for _, prof in ipairs({ GetProfessions() }) do
            if prof then
                local _, _, rank, _, _, _, skillLine = GetProfessionInfo(prof)
                if skillLine then
                    mine[skillLine] = rank or 0
                end
            end
        end
    end
    return mine
end

local function Known(recipe)
    local spell = recipe.spell
    if type(spell) ~= "number" or spell <= 0 then
        return false
    end
    local ok, known = pcall(IsPlayerSpell, spell)
    if ok and Plain(known) then
        return true
    end
    ok, known = pcall(IsSpellKnown, spell)
    return ok and Plain(known) == true
end

local PROFESSION = {
    [171] = "Alquimia", [164] = "Ferraria", [333] = "Encantamento", [202] = "Engenharia",
    [165] = "Couraria", [197] = "Alfaiataria", [185] = "Culinária", [129] = "Primeiros Socorros",
    [356] = "Pesca", [755] = "Joalheria", [186] = "Mineração", [182] = "Herborismo", [393] = "Esfolamento",
}

local function ProfessionName(line)
    if C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillDisplayName then
        local ok, name = pcall(C_TradeSkillUI.GetTradeSkillDisplayName, line)
        if ok and Plain(name) and name ~= "" then
            return name
        end
    end
    return PROFESSION[line] or "?"
end

-- Zona aberta no mapa ---------------------------------------------------------------------

local function OpenMap()
    if not (WorldMapFrame and WorldMapFrame:IsShown() and WorldMapFrame.GetMapID) then
        return nil
    end
    local map = WorldMapFrame:GetMapID()
    local info = map and C_Map.GetMapInfo(map)
    if not info or (Enum.UIMapType and info.mapType ~= Enum.UIMapType.Zone) then
        return map, nil
    end
    local area = Qolly.ZoneLeads and Qolly.ZoneLeads.AreaForMap(map)
    return map, true, area
end

local function MapName(map)
    local info = map and C_Map.GetMapInfo(map)
    return info and Plain(info.name)
end

-- O que mostrar: { vendors = {group}, drops = {group} }, filtrado e ordenado; group =
-- { kind, source, items }.
local function Sources(map, area)
    local mine = MySkillLines()
    local hasProfession = next(mine) ~= nil
    local result, hidden = { vendors = {}, drops = {} }, 0
    local function Add(kind, source)
        local items = {}
        for _, recipe in ipairs(source.items) do
            local skip = (db.mine ~= false and hasProfession and not mine[recipe.line])
                or (db.hideKnown ~= false and Known(recipe))
            if skip then
                hidden = hidden + 1
            else
                items[#items + 1] = recipe
            end
        end
        if #items > 0 then
            table.sort(items, function(a, b)
                if a.line ~= b.line then
                    return a.line < b.line
                end
                if a.skill ~= b.skill then
                    return a.skill < b.skill
                end
                return a.id < b.id
            end)
            source.name = NpcName(source.npc, source.fallback)
            local list = result[kind]
            list[#list + 1] = { kind = kind, source = source, items = items }
        end
    end
    local vendors, drops = VendorsByMap()[map] or {}, DropsForMap(map)
    for _, source in pairs(vendors) do
        Add("vendors", source)
    end
    -- Do Questie: só quem os dados do Qolly não têm (bicho ou vendedor do Forever), e as
    -- receitas que faltam num bicho que os dois conhecem.
    local zone = area and questieIndex and questieIndex[area]
    local extra = {}
    if zone then
        for npc, source in pairs(zone.vendors) do
            if not vendors[npc] then
                Add("vendors", source)
            end
        end
        for npc, source in pairs(zone.drops) do
            local known = drops[npc]
            if not known then
                Add("drops", source)
            else
                local merged = extra[npc] or { npc = npc, fallback = known.fallback,
                    minLevel = known.minLevel, maxLevel = known.maxLevel, x = known.x, y = known.y,
                    count = known.count, chances = known.chances, items = {} }
                extra[npc] = merged
                local have = {}
                for _, recipe in ipairs(known.items) do
                    have[recipe.id] = true
                    merged.items[#merged.items + 1] = recipe
                end
                for _, recipe in ipairs(source.items) do
                    if recipe and not have[recipe.id] then
                        have[recipe.id] = true
                        merged.items[#merged.items + 1] = recipe
                    end
                end
            end
        end
    end
    for npc, source in pairs(drops) do
        Add("drops", extra[npc] or source)
    end
    for _, kind in ipairs({ "vendors", "drops" }) do
        table.sort(result[kind], function(a, b)
            return a.source.name < b.source.name
        end)
    end
    return result, hidden
end

-- Marcar no mapa ------------------------------------------------------------------------

local function Waypoint(source)
    local map = panel and panel.map
    if not (map and source.x and C_Map and C_Map.SetUserWaypoint and UiMapPoint) then
        Qolly.Print(("%s: sem lugar no mapa ."):format(source.name))
        return
    end
    if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(map) then
        return
    end
    local ok = pcall(function()
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(map, Qolly.WaypointSpot(source.x, source.y)))
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
            C_SuperTrack.SetSuperTrackedUserWaypoint(true)
        end
    end)
    if ok then
        Qolly.Print(("Marcado no mapa: %s (%s %.1f, %.1f)."):format(source.name, MapName(map) or "?",
            source.x * 100, source.y * 100))
    end
end

-- Painel --------------------------------------------------------------------------------

local function Coords(source)
    if not source.x then
        return "?"
    end
    return ("%.0f, %.0f"):format(source.x * 100, source.y * 100)
end

local function Levels(source)
    local low, high = tonumber(source.minLevel), tonumber(source.maxLevel)
    if not low or low <= 0 then
        return ""
    end
    if high and high > low then
        return ("nv %d-%d  "):format(low, high)
    end
    return ("nv %d  "):format(low)
end

local function FactionName(id)
    local getter = (C_Reputation and C_Reputation.GetFactionDataByID) or nil
    if getter then
        local ok, data = pcall(getter, id)
        if ok and type(data) == "table" and Plain(data.name) then
            return data.name
        end
    end
    if GetFactionInfoByID then
        local ok, name = pcall(GetFactionInfoByID, id)
        if ok and Plain(name) then
            return name
        end
    end
    return "facção " .. id
end

local function Chance(percent)
    return percent < 0.1 and ("%.2f%%"):format(percent) or ("%.1f%%"):format(percent)
end

local function ShowTip(row)
    local entry = row.entry
    if not entry then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    local source, recipe = entry.source, entry.recipe
    if recipe then
        GameTooltip:SetItemByID(recipe.id)
        GameTooltip:AddLine(" ")
    else
        GameTooltip:AddLine(source.name, 1, 0.82, 0)
    end
    local verb = entry.kind == "vendors" and "Vende" or "Dropa"
    GameTooltip:AddLine(("%s: %s  %s"):format(verb, source.name, Coords(source)), 1, 1, 1)
    if recipe then
        GameTooltip:AddLine(("%s %d"):format(ProfessionName(recipe.line), recipe.skill), 0.8, 0.8, 0.8)
        local price = source.prices and source.prices[recipe.id]
        if price and price > 0 then
            GameTooltip:AddLine("Preço: " .. Qolly.Money(price), 1, 1, 1)
        end
        if source.limited and source.limited[recipe.id] then
            GameTooltip:AddLine("Estoque limitado: pode estar esgotado, volta com o tempo.", 1, 0.6, 0.2, true)
        end
        if recipe.rep then
            GameTooltip:AddLine("Pede reputação com " .. FactionName(recipe.rep), 1, 0.6, 0.2, true)
        end
        if recipe.fav then
            GameTooltip:AddLine(("Custa %d de Merchant's Favor"):format(recipe.fav), 1, 0.6, 0.2)
        end
        local chance = source.chances and source.chances[recipe.id]
        if chance then
            GameTooltip:AddLine(("Chance de drop: %s (dado do Classic)"):format(Chance(chance)), 0.8, 0.8, 0.8)
        end
        if recipe.new then
            GameTooltip:AddLine("Receita nova do Forever", 0.4, 0.8, 1)
        end
    end
    if entry.kind == "drops" and source.count and source.count > 1 then
        GameTooltip:AddLine(("%d pontos de spawn na zona"):format(source.count), 0.7, 0.7, 0.7)
    end
    if entry.kind == "vendors" and source.seen == false then
        GameTooltip:AddLine("Lugar do Classic: ainda não confirmado no Forever.", 0.7, 0.7, 0.7, true)
    end
    GameTooltip:AddLine(Qolly.TAG .. "clique: marcar no mapa" .. (recipe and " · Shift+clique: linkar" or ""),
        0.4, 1, 0.4)
    GameTooltip:Show()
end

local function OnRowClick(row)
    local entry = row.entry
    if not entry then
        return
    end
    if entry.recipe and IsModifiedClick("CHATLINK") then
        local _, link = GetItemInfo(entry.recipe.id)
        if link then
            ChatEdit_InsertLink(link)
        end
        return
    end
    Waypoint(entry.source)
end

local function Row(at)
    local row = rows[at]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, panel.content)
    row:SetHeight(ROW_HEIGHT)
    row.background = row:CreateTexture(nil, "BACKGROUND")
    row.background:SetAllPoints()
    row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
    row.highlight:SetAllPoints()
    row.highlight:SetColorTexture(1, 1, 1, 0.08)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(14, 14)
    row.icon:SetPoint("LEFT", 14, 0)
    row.status = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.status:SetPoint("RIGHT", -6, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row:SetScript("OnEnter", ShowTip)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", OnRowClick)
    rows[at] = row
    return row
end

-- Linha de título (seção ou NPC) ou de receita.
local function Place(at, y, width, header)
    local row = Row(at)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -y)
    row:SetWidth(width)
    row:SetHeight(header and HEADER_HEIGHT or ROW_HEIGHT)
    row.name:ClearAllPoints()
    row.name:SetPoint("RIGHT", row.status, "LEFT", -6, 0)
    if header then
        row.icon:Hide()
        row.name:SetPoint("LEFT", 6, 0)
        row.name:SetFontObject("GameFontNormalSmall")
    else
        row.icon:Show()
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
        row.name:SetFontObject("GameFontHighlightSmall")
    end
    row:Show()
    return row
end

local SECTION = {
    vendors = { "Vendedores", 0.3, 0.9, 0.4 },
    drops = { "Dropam de mobs", 1, 0.45, 0.3 },
}

-- Marcas curtas ao lado da receita: estoque limitado, reputação, chance.
local function RecipeStatus(kind, source, recipe)
    local parts = {}
    if source.limited and source.limited[recipe.id] then
        parts[#parts + 1] = "|cffff9933lim|r"
    end
    if recipe.rep then
        parts[#parts + 1] = "|cffff9933rep|r"
    end
    local chance = source.chances and source.chances[recipe.id]
    if chance then
        parts[#parts + 1] = Chance(chance)
    end
    parts[#parts + 1] = ("%s %d"):format(ProfessionName(recipe.line), recipe.skill)
    return table.concat(parts, "  ")
end

function ZR.Refresh()
    if not (panel and panel:IsShown()) then
        return
    end
    for _, row in ipairs(rows) do
        row:Hide()
        row.entry = nil
    end
    local map, isZone, area = OpenMap()
    panel.map = map
    panel.empty:Hide()
    panel.zone:SetText(map and (MapName(map) or "?") or "")
    panel.content:SetHeight(1)
    if not ZR.Available() then
        panel.empty:SetText("Faltam os dados de receitas do Qolly.")
        panel.empty:Show()
        return
    end
    if not isZone then
        panel.empty:SetText("Abra o mapa numa zona.")
        panel.empty:Show()
        panel.footer:SetText("")
        return
    end
    -- Com o Questie: os dados do Qolly aparecem já; os do Questie entram quando o índice fica pronto.
    local loading = false
    if ZR.HasQuestie() and not QuestieIndex(function()
        Qolly.Safe("receitas da zona", ZR.Refresh)
    end) then
        loading = true
    end
    local sources, hidden = Sources(map, (not loading) and area or nil)
    local width = panel.scroll:GetWidth()
    local y, at, total = 0, 0, 0
    for _, kind in ipairs({ "vendors", "drops" }) do
        local list = sources[kind]
        local style = SECTION[kind]
        if #list > 0 or (kind == "drops" and loading) then
            at = at + 1
            local title = Place(at, y, width, true)
            title.background:SetColorTexture(style[2], style[3], style[4], 0.18)
            title.name:SetText(style[1])
            title.name:SetTextColor(style[2], style[3], style[4])
            title.status:SetText(("%d%s"):format(#list, (kind == "drops" and loading) and " · lendo o Questie..." or ""))
            y = y + HEADER_HEIGHT + 2
        end
        for _, group in ipairs(list) do
            local source = group.source
            at = at + 1
            local header = Place(at, y, width, true)
            header.entry = { kind = kind, source = source }
            header.background:SetColorTexture(1, 0.82, 0, 0.08)
            header.name:SetText(source.name)
            header.name:SetTextColor(1, 0.82, 0)
            header.status:SetText(Levels(source) .. Coords(source))
            y = y + HEADER_HEIGHT
            for _, recipe in ipairs(group.items) do
                at = at + 1
                total = total + 1
                local row = Place(at, y, width, false)
                row.entry = { kind = kind, source = source, recipe = recipe }
                row.background:SetColorTexture(0, 0, 0, 0)
                local name, link, _, _, _, _, _, _, _, icon = GetItemInfo(recipe.id)
                if not link and C_Item and C_Item.RequestLoadItemDataByID then
                    C_Item.RequestLoadItemDataByID(recipe.id)
                end
                row.icon:SetTexture(icon or (GetItemIcon and GetItemIcon(recipe.id)) or 134939)
                row.name:SetText(link or name or ("#" .. recipe.id))
                row.name:SetTextColor(1, 1, 1)
                row.status:SetText(RecipeStatus(kind, source, recipe))
                y = y + ROW_HEIGHT
            end
            y = y + 3
        end
        if #list > 0 then
            y = y + 8
        end
    end
    panel.content:SetHeight(math.max(1, y))
    if total == 0 and not loading then
        panel.empty:SetText(hidden > 0 and "Nada novo para você nesta zona." or "Nenhuma receita vendida ou dropada nesta zona.")
        panel.empty:Show()
    end
    local filters = {}
    if db.mine ~= false then
        filters[#filters + 1] = "só suas profissões"
    end
    if db.hideKnown ~= false then
        filters[#filters + 1] = "sem as que já sabe"
    end
    panel.footer:SetText(("%d receita(s)%s · dados: ForeverDB.net, CMaNGOS%s"):format(total,
        #filters > 0 and (" (" .. table.concat(filters, ", ") .. ")") or "",
        ZR.HasQuestie() and " e Questie" or " (sem Questie: sem as zonas novas)"))
end

local function Host()
    return _G.WorldMapFrame
end

local function Layout()
    local host = Host()
    local open = panel and panel:IsShown()
    if panel and host then
        panel:ClearAllPoints()
        panel:SetPoint("TOPLEFT", host, "TOPRIGHT", TAB_GAP, 0)
        panel:SetPoint("BOTTOMLEFT", host, "BOTTOMRIGHT", TAB_GAP, 0)
    end
    if tab and host then
        tab:ClearAllPoints()
        tab:SetPoint("TOPLEFT", open and panel or host, "TOPRIGHT", open and 8 or 0, -220)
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
        self:SetChecked(db[key] ~= false)
    end)
    button:SetScript("OnClick", function(self)
        db[key] = self:GetChecked() and true or false
        ZR.Refresh()
    end)
    return button
end

-- Painel das Missões concluídas, que abre no mesmo lugar: um de cada vez.
local function OtherPanel()
    return _G.QollyCompletedQuests
end

local function CreatePanel()
    local host = Host()
    panel = Qolly.SidePanel(host, "QollyZoneRecipes", "Receitas da zona", WIDTH, function()
        ZR.SetOpen(false)
    end)
    panel:SetHeight(HEIGHT)
    panel:SetClampedToScreen(true)

    local mine = OptionButton("Só minhas profissões", "mine")
    OptionButton("Esconder as que já sei", "hideKnown", mine)

    panel.zone = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    panel.zone:SetPoint("TOPLEFT", 14, -68)
    panel.scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    panel.scroll:SetPoint("TOPLEFT", 8, -88)
    panel.scroll:SetPoint("BOTTOMRIGHT", -30, 26)
    panel.content = CreateFrame("Frame", nil, panel.scroll)
    panel.content:SetSize(WIDTH - 40, 1)
    panel.scroll:SetScrollChild(panel.content)
    panel.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    panel.empty:SetPoint("CENTER")
    panel.empty:SetWidth(WIDTH - 60)
    panel.empty:Hide()
    panel.footer = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.footer:SetPoint("BOTTOMLEFT", 12, 8)
    panel.footer:SetPoint("RIGHT", -12, 0)
    panel.footer:SetJustifyH("LEFT")
    panel.footer:SetWordWrap(false)

    panel:SetScript("OnShow", function()
        Layout()
        ZR.Refresh()
    end)
    panel:SetScript("OnHide", Layout)
    -- Mudou a zona do mapa: a lista acompanha. Abriram as Missões concluídas: sai.
    local elapsed = 0
    panel:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        if elapsed < 0.3 then
            return
        end
        elapsed = 0
        local other = OtherPanel()
        if other and other:IsShown() then
            ZR.SetOpen(false)
            return
        end
        if OpenMap() ~= panel.map then
            Qolly.Safe("receitas da zona", ZR.Refresh)
        end
    end)
end

function ZR.IsEnabled()
    return db ~= nil and db.enabled ~= false
end

function ZR.SetOpen(open)
    if open and not ZR.IsEnabled() then
        Qolly.Print("Receitas da zona: desligado nas configurações.")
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
    if open then
        local other = OtherPanel()
        if other and other:IsShown() and Qolly.CompletedQuests then
            Qolly.CompletedQuests.SetOpen(false)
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
    if tab or not host or not ZR.IsEnabled() then
        return
    end
    tab = Qolly.SideTab(host, "Interface/Icons/INV_Scroll_03", "Receitas da zona",
        "Receitas de profissão da zona aberta no mapa: quem vende e quem dropa, com coordenadas. Dados do ForeverDB.net, do CMaNGOS e do Questie (se ligado).",
        function()
            ZR.SetOpen(not (panel and panel:IsShown()))
        end)
    host:HookScript("OnShow", Layout)
    Layout()
end

function ZR.SetEnabled(on)
    db.enabled = on and true or false
    if on then
        CreateTab()
    end
    if tab then
        tab:SetShown(ZR.IsEnabled())
    end
    if not ZR.IsEnabled() and panel then
        panel:Hide()
    end
end

-- Eventos -------------------------------------------------------------------------------

local queued = false
local function Later()
    if queued or not (panel and panel:IsShown()) then
        return
    end
    queued = true
    C_Timer.After(0.5, function()
        queued = false
        Qolly.Safe("receitas da zona", ZR.Refresh)
    end)
end

local events = CreateFrame("Frame")
-- Nem todo cliente tem todos esses eventos: registrar um que não existe dá erro.
for _, name in ipairs({ "PLAYER_ENTERING_WORLD", "GET_ITEM_INFO_RECEIVED", "SKILL_LINES_CHANGED",
    "LEARNED_SPELL_IN_TAB", "NEW_RECIPE_LEARNED" }) do
    pcall(events.RegisterEvent, events, name)
end
events:SetScript("OnEvent", function(_, event)
    if not db then
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        Qolly.Safe("receitas da zona", CreateTab)
        return
    end
    Later()
end)

Qolly.RegisterModule("receitas", {
    help = "- receitas de profissão da zona aberta no mapa: quem vende e quem dropa (aba no mapa)",
    init = function(saved)
        db = saved
    end,
    command = function()
        ZR.SetOpen(not (panel and panel:IsShown()))
    end,
})
