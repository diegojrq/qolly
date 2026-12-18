-- Farm: o que farmar, pelos preços do scan da AH. Página "Farm" na aba Qolly da AH.
--   Bichos: cada bicho comum pelo ouro que 100 kills rendem (moedas, o que ele larga vendido
--   na AH ou no vendedor, e o couro se você esfola).
--   Materiais: matéria-prima que vale farmar: preço, quanto tem à venda e o melhor bicho.
-- Drops, quantidades, moedas e onde os bichos nascem: Modules/FarmData.lua (CMaNGOS
-- classic-db, dado do Classic 1.12). Preços: o último scan completo da AH.
local _, Qolly = ...
local AH = Qolly.AH

local Farm = {}
Qolly.Farm = Farm

local db

local AH_CUT = 0.95          -- a AH fica com 5% da venda
local CHEAPEST = 0.15        -- preço: média dos 15% de unidades mais baratas
local MIN_LISTED = 3         -- com menos à venda, o preço da AH não conta (vale o do vendedor)
local NEAR_BELOW, NEAR_ABOVE = 10, 3  -- "perto do meu nível": bichos desse intervalo
local MIN_GROUP = 4          -- no mundo aberto, só bichos com pelo menos isso de spawns juntos
local MIN_ITEM_CHANCE = 2    -- material entra na lista com pelo menos 2% de chance
local MIN_ITEM_PER100 = 10 * 10000 -- e rendendo 10g a cada 100 kills
-- Drop raro é sorte: com menos de 10% de chance, conta só uma parte do valor (2% vale 1/5).
-- Assim 20% de um item de 9g fica na frente de 2% de um de 90g, que quase nunca cai.
local SURE_CHANCE = 0.10
local TRADE_GOODS, REAGENT = 7, 5
local SKINNING = { 8613, 8617, 8618, 10768 }
-- Continente do servidor (dados do CMaNGOS) -> mapa do jogo.
local CONTINENT_MAP = { [0] = 1415, [1] = 1414 }

local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

local function Data()
    return Qolly.FarmData
end

-- Preços --------------------------------------------------------------------------------

local byItem -- itemID -> { {unit, qty}, ... } do scan em andamento

AH.AddListener({
    begin = function()
        byItem = Data() and {} or nil
    end,
    row = function(_, itemID, count, buyout)
        if not byItem or buyout <= 0 or count <= 0 then
            return
        end
        local item = Data().items[itemID]
        if not item or item[2] == 1 then
            return
        end
        local list = byItem[itemID]
        if not list then
            list = {}
            byItem[itemID] = list
        end
        list[#list + 1] = { buyout / count, count }
    end,
    finish = function()
        if not byItem then
            return
        end
        local prices = {}
        for itemID, list in pairs(byItem) do
            table.sort(list, function(a, b)
                return a[1] < b[1]
            end)
            local total = 0
            for _, listing in ipairs(list) do
                total = total + listing[2]
            end
            local want = math.max(1, math.ceil(total * CHEAPEST))
            local taken, sum = 0, 0
            for _, listing in ipairs(list) do
                local take = math.min(listing[2], want - taken)
                taken, sum = taken + take, sum + take * listing[1]
                if taken >= want then
                    break
                end
            end
            prices[itemID] = { math.floor(sum / taken + 0.5), total }
        end
        byItem = nil
        db.prices, db.scanTime = prices, time()
        Farm.Rebuild()
    end,
})

-- Quanto 1 unidade rende: o maior entre a AH (com o corte e se tem mercado) e o vendedor.
-- Devolve valor e se veio da AH.
local function Value(itemID)
    local item = Data().items[itemID]
    if not item then
        return 0, false
    end
    local vendor = item[1]
    local price = item[2] ~= 1 and db.prices and db.prices[itemID]
    if price and price[2] >= MIN_LISTED and price[1] * AH_CUT > vendor then
        return price[1] * AH_CUT, true
    end
    return vendor, false
end

local function KnowsSkinning()
    for _, spell in ipairs(SKINNING) do
        local ok, known = pcall(IsPlayerSpell, spell)
        if ok and known then
            return true
        end
    end
    return false
end

-- Bichos ---------------------------------------------------------------------------------

local Shown -- Farm.Shown, definido abaixo

-- { id, row, perKill, sure, parts = { {item, value, sure, chance, qty, ah, skin} } } de cada bicho.
-- perKill: a média contando tudo; sure: o que dá para contar (drop raro pesa menos).
local mobs, materials
local function Evaluate(id, row, skin)
    local perKill, sure = row[5], row[5]
    local parts = {}
    local function Add(list, skinned)
        for at = 1, #list, 3 do
            local item, chance, qty = list[at], list[at + 1] / 1000, list[at + 2] / 10
            local value, fromAH = Value(item)
            local each = chance * qty * value
            if each > 0 then
                local counted = each * math.min(1, chance / SURE_CHANCE)
                perKill, sure = perKill + each, sure + counted
                parts[#parts + 1] = { item = item, value = each, sure = counted, chance = chance, qty = qty,
                    ah = fromAH, skin = skinned }
            end
        end
    end
    Add(row[9], false)
    if skin then
        Add(row[10], true)
    end
    table.sort(parts, function(a, b)
        return a.sure > b.sure
    end)
    return { id = id, row = row, perKill = perKill, sure = sure, parts = parts }
end

function Farm.Rebuild()
    local data = Data()
    if not data or not db then
        return
    end
    local skin = db.skinning
    if skin == nil then
        skin = KnowsSkinning()
    end
    mobs, materials = {}, {}
    local best = {} -- item -> { mob, rende por 100 kills, chance }
    for id, row in pairs(data.mobs) do
        local mob = Evaluate(id, row, skin)
        mobs[#mobs + 1] = mob
        -- O melhor bicho de cada material, entre os que os filtros mostram.
        for _, part in ipairs(Farm.Shown(mob) and mob.parts or {}) do
            local current = best[part.item]
            if part.ah and (not current or part.value > current.value) then
                best[part.item] = { mob = mob, value = part.value, chance = part.chance }
            end
        end
    end
    for item, source in pairs(best) do
        local info = data.items[item]
        if (info[3] == TRADE_GOODS or info[3] == REAGENT) and source.chance * 100 >= MIN_ITEM_CHANCE
            and source.value * 100 >= MIN_ITEM_PER100 then
            materials[#materials + 1] = { item = item, mob = source.mob, per100 = source.value * 100 }
        end
    end
    table.sort(mobs, function(a, b)
        return a.sure > b.sure
    end)
    table.sort(materials, function(a, b)
        return a.per100 > b.per100
    end)
    Farm.Refresh()
end

-- Onde: zona e coordenadas do ponto onde o bicho mais se junta, pelo próprio cliente.
local places = {}
local function Place(mob)
    local cached = places[mob.id]
    if cached ~= nil then
        return cached or nil
    end
    places[mob.id] = false
    local ZR = Qolly.ZoneRecipes
    local m, x, y = mob.row[8]:match("^(%d+) (%-?%d+) (%-?%d+)$")
    local continent = m and CONTINENT_MAP[tonumber(m)]
    if not (continent and ZR and ZR.MapRect and C_Map and C_Map.GetMapInfoAtPosition) then
        return nil
    end
    x, y = tonumber(x), tonumber(y)
    local rect = ZR.MapRect(continent)
    if not rect then
        return nil
    end
    local u, v = ZR.ToMap(rect, x, y)
    local ok, info = pcall(C_Map.GetMapInfoAtPosition, continent, u, v)
    for _ = 1, 4 do
        if not (ok and info) or info.mapType == (Enum.UIMapType and Enum.UIMapType.Zone) then
            break
        end
        info = info.parentMapID and info.parentMapID ~= 0 and C_Map.GetMapInfo(info.parentMapID)
    end
    if not (ok and info and info.mapID ~= continent) then
        return nil
    end
    local zoneRect = ZR.MapRect(info.mapID)
    local place = { map = info.mapID, zone = info.name }
    if zoneRect then
        place.x, place.y = ZR.ToMap(zoneRect, x, y)
    end
    places[mob.id] = place
    return place
end

local function MobName(mob)
    local ZR = Qolly.ZoneRecipes
    return ZR and ZR.NpcName and ZR.NpcName(mob.id, mob.row[1]) or mob.row[1]
end

local function Levels(row)
    return row[2] == row[3] and tostring(row[2]) or ("%d-%d"):format(row[2], row[3])
end

function Farm.Shown(mob)
    local row = mob.row
    if not db.everywhere and (row[4] == 1 or row[8] == "" or row[7] < MIN_GROUP) then
        return false
    end
    if db.nearLevel ~= false then
        local level = UnitLevel("player")
        if row[3] < level - NEAR_BELOW or row[2] > level + NEAR_ABOVE then
            return false
        end
    end
    return true
end

Shown = Farm.Shown

-- Página ---------------------------------------------------------------------------------

local ROW_HEIGHT = 22
local frame, content, status, views, checks
local rows = {}

local function ItemName(item)
    local name, link = GetItemInfo(item)
    return link or name or ("item " .. item)
end

local function Waypoint(mob)
    local place = Place(mob)
    if not (place and place.x and C_Map.SetUserWaypoint and UiMapPoint) then
        Qolly.Print(("%s: sem lugar no mapa (masmorra ou zona desconhecida)."):format(MobName(mob)))
        return
    end
    local ok = pcall(function()
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(place.map, Qolly.WaypointSpot(place.x, place.y)))
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
            C_SuperTrack.SetSuperTrackedUserWaypoint(true)
        end
    end)
    if ok then
        Qolly.Print(("Marcado no mapa: %s (%s %.0f, %.0f)."):format(MobName(mob), place.zone, place.x * 100, place.y * 100))
    end
end

local function MobTooltip(owner, mob)
    local row = mob.row
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(("%s  |cff999999nível %s%s|r"):format(MobName(mob), Levels(row), row[4] == 1 and ", elite" or ""))
    local place = Place(mob)
    if place then
        GameTooltip:AddLine(("%s %s · %d spawns juntos (%d no total)"):format(place.zone,
            place.x and ("%.0f, %.0f"):format(place.x * 100, place.y * 100) or "", row[7], row[6]), 0.8, 0.8, 0.8)
    elseif row[8] == "" then
        GameTooltip:AddLine("Só em masmorra.", 0.8, 0.8, 0.8)
    end
    GameTooltip:AddDoubleLine("A cada 100 kills", Qolly.Money(mob.sure * 100), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine("   moedas", Qolly.Money(row[5] * 100), 0.8, 0.8, 0.8, 1, 1, 1)
    for index, part in ipairs(mob.parts) do
        if index > 10 then
            break
        end
        local where = part.skin and "esfolar" or part.ah and "AH" or "vendedor"
        local rare = part.chance < SURE_CHANCE and ", raro" or ""
        GameTooltip:AddDoubleLine(("   %s %s(%.0f%%, %s%s)|r"):format(ItemName(part.item), "|cff999999",
            part.chance * 100, where, rare), Qolly.Money(part.sure * 100), 1, 1, 1, 1, 1, 1)
    end
    if mob.perKill > mob.sure * 1.05 then
        GameTooltip:AddDoubleLine("Na média, com a sorte toda", Qolly.Money(mob.perKill * 100), 0.6, 0.6, 0.6, 0.6, 0.6, 0.6)
        GameTooltip:AddLine("Drop com menos de 10% conta só uma parte: é sorte, não renda.", 0.6, 0.6, 0.6, true)
    end
    GameTooltip:AddLine("Dado de drop do Classic (CMaNGOS); no Forever pode mudar.", 0.6, 0.6, 0.6, true)
    GameTooltip:AddLine(Qolly.TAG .. "Clique: marcar no mapa", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end

local function MaterialTooltip(owner, entry)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(entry.item)
    local price = db.prices and db.prices[entry.item]
    if price then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(("%sPreço (15%% mais baratos): %s · %d à venda"):format(Qolly.TAG, Qolly.Money(price[1]), price[2]), 1, 1, 1)
    end
    GameTooltip:AddLine(("Melhor bicho: %s (nível %s): %s a cada 100 kills"):format(MobName(entry.mob),
        Levels(entry.mob.row), Qolly.Money(entry.per100)), 1, 1, 1, true)
    GameTooltip:AddLine(Qolly.TAG .. "Clique: marcar o bicho no mapa", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end

local function CreateRow(index)
    local row = CreateFrame("Button", nil, content)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
    row:SetPoint("RIGHT", content, "RIGHT", 0, 0)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    local function Text(width, justify)
        local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetJustifyH(justify)
        text:SetWordWrap(false)
        if width then
            text:SetWidth(width)
        end
        return text
    end
    row.value = Text(100, "RIGHT")
    row.value:SetPoint("RIGHT", -4, 0)
    row.third = Text(150, "LEFT")
    row.third:SetPoint("RIGHT", row.value, "LEFT", -8, 0)
    row.second = Text(140, "LEFT")
    row.second:SetPoint("RIGHT", row.third, "LEFT", -8, 0)
    row.first = Text(nil, "LEFT")
    row.first:SetPoint("LEFT", 4, 0)
    row.first:SetPoint("RIGHT", row.second, "LEFT", -8, 0)
    row:SetScript("OnClick", function(self)
        local mob = self.mob or (self.entry and self.entry.mob)
        if self.entry and IsModifiedClick("CHATLINK") then
            local _, link = GetItemInfo(self.entry.item)
            if link then
                ChatEdit_InsertLink(link)
            end
        elseif mob then
            Waypoint(mob)
        end
    end)
    row:SetScript("OnEnter", function(self)
        if self.mob then
            MobTooltip(self, self.mob)
        elseif self.entry then
            MaterialTooltip(self, self.entry)
        end
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    rows[index] = row
    return row
end

local function ZoneText(mob)
    local place = Place(mob)
    return place and place.zone or (mob.row[8] == "" and "masmorra" or "?")
end

function Farm.Refresh()
    if not (frame and frame:IsVisible()) then
        return
    end
    for key, button in pairs(views) do
        button.selected:SetShown(key == (db.view or "mobs"))
    end
    checks.near:SetChecked(db.nearLevel ~= false)
    checks.everywhere:SetChecked(db.everywhere == true)
    local skin = db.skinning
    if skin == nil then
        skin = KnowsSkinning()
    end
    checks.skin:SetChecked(skin)

    local shown = {}
    if not db.scanTime then
        status:SetText("Sem preços ainda: faça um Scan da AH (no alto). Os drops vêm com o Qolly.")
    elseif mobs then
        if db.view == "materials" then
            for _, entry in ipairs(materials) do
                shown[#shown + 1] = entry
            end
        else
            for _, mob in ipairs(mobs) do
                if mob.sure > 0 and Shown(mob) then
                    shown[#shown + 1] = mob
                end
                if #shown >= 200 then
                    break
                end
            end
        end
        status:SetText(("|cff999999%d %s · preços do scan de há %s · ouro por 100 kills|r"):format(#shown,
            db.view == "materials" and "materiais" or "bichos", Qolly.Ago(time() - db.scanTime)))
    end

    for index, entry in ipairs(shown) do
        local row = rows[index] or CreateRow(index)
        if db.view == "materials" then
            local price = db.prices[entry.item]
            row.mob, row.entry = nil, entry
            row.first:SetText(ItemName(entry.item))
            row.second:SetText(("%s |cff999999· %d|r"):format(Qolly.Money(price[1]), price[2]))
            row.third:SetText(("%s |cff999999%s|r"):format(MobName(entry.mob), Levels(entry.mob.row)))
            row.value:SetText(Qolly.Money(entry.per100))
        else
            local best = entry.parts[1]
            row.mob, row.entry = entry, nil
            row.first:SetText(("%s |cff999999%s%s|r"):format(MobName(entry), Levels(entry.row), entry.row[4] == 1 and " elite" or ""))
            row.second:SetText(ZoneText(entry))
            row.third:SetText(best and ItemName(best.item) or "|cff999999moedas|r")
            row.value:SetText(Qolly.Money(entry.sure * 100))
        end
        row:Show()
    end
    for index = #shown + 1, #rows do
        rows[index].mob, rows[index].entry = nil, nil
        rows[index]:Hide()
    end
    content:SetHeight(math.max(1, #shown * ROW_HEIGHT))
end

local function Check(label, tip, anchor, set)
    local check = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    check:SetSize(22, 22)
    check:SetPoint("LEFT", anchor, "RIGHT", anchor.isCheck and anchor.label:GetStringWidth() + 10 or 12, 0)
    check.isCheck = true
    check.label = check:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    check.label:SetPoint("LEFT", check, "RIGHT", 2, 0)
    check.label:SetText(label)
    check:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        Qolly.Safe("farm", Farm.Rebuild)
    end)
    check:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(label)
        GameTooltip:AddLine(tip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    check:SetScript("OnLeave", GameTooltip_Hide)
    return check
end

local function ViewButton(key, label, anchor)
    local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    button:SetSize(90, 20)
    if anchor then
        button:SetPoint("LEFT", anchor, "RIGHT", 4, 0)
    else
        button:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -4)
    end
    button:SetText(label)
    button.selected = button:CreateTexture(nil, "OVERLAY")
    button.selected:SetPoint("BOTTOMLEFT", 6, 2)
    button.selected:SetPoint("BOTTOMRIGHT", -6, 2)
    button.selected:SetHeight(2)
    button.selected:SetColorTexture(1, 0.82, 0, 0.9)
    button:SetScript("OnClick", function()
        db.view = key
        Qolly.Safe("farm", Farm.Refresh)
    end)
    views[key] = button
    return button
end

local function CreatePage(parent)
    frame = CreateFrame("Frame", "QollyFarmPage", parent)
    views, checks = {}, {}
    local byMobs = ViewButton("mobs", "Bichos")
    local byItems = ViewButton("materials", "Materiais", byMobs)
    checks.near = Check("Perto do meu nível", ("Bichos de até %d níveis abaixo e %d acima do seu."):format(NEAR_BELOW, NEAR_ABOVE),
        byItems, function(on) db.nearLevel = on end)
    checks.everywhere = Check("Elites e masmorras", ("Sem isto: só bichos normais no mundo aberto, com pelo menos %d spawns juntos."):format(MIN_GROUP),
        checks.near, function(on) db.everywhere = on end)
    checks.skin = Check("Esfolar", "Soma o couro de esfolar cada bicho. Começa ligado se você sabe Esfolamento.",
        checks.everywhere, function(on) db.skinning = on end)

    status = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    status:SetPoint("TOPLEFT", byMobs, "BOTTOMLEFT", 0, -6)
    status:SetPoint("RIGHT", frame, "RIGHT", -8, 0)
    status:SetJustifyH("LEFT")

    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -48)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -24, 0)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    scroll:SetScript("OnSizeChanged", function(_, width)
        content:SetWidth(width)
    end)
    frame:SetScript("OnShow", function()
        if not mobs and db.scanTime then
            Qolly.Safe("farm", Farm.Rebuild)
        else
            Qolly.Safe("farm", Farm.Refresh)
        end
    end)
end

function Farm.Embed(parent)
    if not frame then
        CreatePage(parent)
    end
    frame:SetParent(parent)
    frame:ClearAllPoints()
    frame:SetAllPoints(parent)
    return frame
end

-- Nomes de item chegando: redesenha a página aberta, no máximo uma vez por segundo.
local infoTimer
local infoEvents = CreateFrame("Frame")
infoEvents:RegisterEvent("GET_ITEM_INFO_RECEIVED")
infoEvents:SetScript("OnEvent", function()
    if infoTimer or not (frame and frame:IsVisible()) then
        return
    end
    infoTimer = C_Timer.NewTimer(1, function()
        infoTimer = nil
        Qolly.Safe("farm", Farm.Refresh)
    end)
end)

Qolly.RegisterModule("farm", {
    help = "(o que farmar: página Farm na aba Qolly da AH)",
    command = function()
        if not AH.IsOpen() then
            Qolly.Print("Abra a casa de leilão para ver a página Farm.")
            return
        end
        Qolly.AHTab.Select("farm")
    end,
    init = function(saved)
        db = saved
    end,
})
