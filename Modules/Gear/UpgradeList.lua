-- Página "Melhorias" da aba Qolly da AH: equipamento à venda que melhora o seu,
-- pela build escolhida, ordenado pelo ganho no conjunto, preço ou GS.
local _, Qolly = ...
local Gear = Qolly.Gear
local AH = Qolly.AH

local List = {}
Gear.List = List

local ROW_HEIGHT = 22
local GREEN, GRAY = "|cff33dd33", "|cff999999"

local frame, content, status, buildButton, onlyBuild
local rows = {}
local sortBy = "build"

-- Filtro por tipo de item, como as categorias da AH (que ficam escondidas na aba Qolly).
local FILTER_WIDTH = 120
local FILTER_HEIGHT = 18
local FILTERS = {
    { label = "Tudo" },
    { label = "Cabeça", locs = { "INVTYPE_HEAD" } },
    { label = "Pescoço", locs = { "INVTYPE_NECK" } },
    { label = "Ombros", locs = { "INVTYPE_SHOULDER" } },
    { label = "Costas", locs = { "INVTYPE_CLOAK" } },
    { label = "Peito", locs = { "INVTYPE_CHEST", "INVTYPE_ROBE" } },
    { label = "Pulsos", locs = { "INVTYPE_WRIST" } },
    { label = "Mãos", locs = { "INVTYPE_HAND" } },
    { label = "Cintura", locs = { "INVTYPE_WAIST" } },
    { label = "Pernas", locs = { "INVTYPE_LEGS" } },
    { label = "Pés", locs = { "INVTYPE_FEET" } },
    { label = "Anel", locs = { "INVTYPE_FINGER" } },
    { label = "Berloque", locs = { "INVTYPE_TRINKET" } },
    { label = "Uma mão", locs = { "INVTYPE_WEAPON", "INVTYPE_WEAPONMAINHAND", "INVTYPE_WEAPONOFFHAND" } },
    { label = "Duas mãos", locs = { "INVTYPE_2HWEAPON" } },
    { label = "Escudo / mão sec.", locs = { "INVTYPE_SHIELD", "INVTYPE_HOLDABLE" } },
    { label = "À distância", locs = { "INVTYPE_RANGED", "INVTYPE_RANGEDRIGHT", "INVTYPE_THROWN", "INVTYPE_RELIC" } },
}
for _, filter in ipairs(FILTERS) do
    if filter.locs then
        filter.set = {}
        for _, loc in ipairs(filter.locs) do
            filter.set[loc] = true
        end
    end
end
local filterIndex = 1
local filterButtons = {}
local shownCount = 0

local function HidesOthers()
    return Gear.db.onlyBuild ~= false
end

local function Matches(entry, filter)
    if HidesOthers() and entry.focused == false then
        return false
    end
    return not filter.set or filter.set[entry.equipLoc] == true
end

-- Ganho no conjunto todo: compara slots diferentes e não infla quando o item equipado é fraco.
-- O QuestMaster só dá o % do slot (slot vazio é o maior ganho possível).
local function GainOf(entry)
    return entry.setPercent or entry.percent or math.huge
end

local function GainText(entry)
    if entry.setPercent then
        return ("%s+%s%%|r"):format(GREEN, (("%.1f"):format(entry.setPercent):gsub("%.", ",")))
    end
    return entry.percent and (GREEN .. "+" .. entry.percent .. "%|r") or (GREEN .. "vazio|r")
end

local SORTS = {
    price = function(a, b)
        if a.price ~= b.price then
            return a.price < b.price
        end
        return GainOf(a) > GainOf(b)
    end,
    build = function(a, b)
        if GainOf(a) ~= GainOf(b) then
            return GainOf(a) > GainOf(b)
        end
        return a.price < b.price
    end,
    score = function(a, b)
        local gainA, gainB = a.scoreGain or -math.huge, b.scoreGain or -math.huge
        if gainA ~= gainB then
            return gainA > gainB
        end
        return a.price < b.price
    end,
}

local function ScoreGainText(gain)
    if not gain then
        return ""
    end
    if gain > 0.05 then
        return ("%s+%.1f|r"):format(GREEN, gain)
    elseif gain < -0.05 then
        return ("|cffff5555%.1f|r"):format(gain)
    end
    return GRAY .. "0|r"
end

local function OnRowClick(self)
    local entry = self.entry
    if not entry then
        return
    end
    if IsModifiedClick("CHATLINK") then
        ChatEdit_InsertLink(entry.link)
        return
    end
    -- O nome base (sem "da Baleia") acha todas as variantes na busca da AH.
    local name = entry.itemID and C_Item.GetItemNameByID(entry.itemID) or entry.name
    Qolly.Safe("busca na AH", AH.Browse, name)
end

local function CreateRow(index)
    local row = CreateFrame("Button", nil, content)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
    row:SetPoint("RIGHT", content, "RIGHT", 0, 0)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 2, 0)

    row.price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.price:SetPoint("RIGHT", -4, 0)
    row.price:SetWidth(100)
    row.price:SetJustifyH("RIGHT")

    row.percent = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.percent:SetPoint("RIGHT", row.price, "LEFT", -6, 0)
    row.percent:SetWidth(52)
    row.percent:SetJustifyH("RIGHT")

    row.score = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.score:SetPoint("RIGHT", row.percent, "LEFT", -6, 0)
    row.score:SetWidth(40)
    row.score:SetJustifyH("RIGHT")

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetPoint("RIGHT", row.score, "LEFT", -6, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    row:SetScript("OnClick", OnRowClick)
    row:SetScript("OnEnter", function(self)
        if self.entry then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(self.entry.link)
            local entry = self.entry
            if entry.setPercent then
                GameTooltip:AddLine(("%s%s no conjunto todo · %s"):format(Qolly.TAG, GainText(entry),
                    entry.percent and ("+%d%% neste slot"):format(entry.percent) or "slot vazio"), 1, 1, 1)
            end
            GameTooltip:AddLine(Qolly.TAG .. "Clique: buscar na AH · Shift+clique: linkar", 0.7, 0.7, 0.7)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    rows[index] = row
    return row
end

local function StatusText()
    if Gear.state == "noquestmaster" then
        return "Precisa do GearQuest Forever ou do QuestMaster ativo para calcular melhorias."
    elseif Gear.state == "working" then
        return ("Calculando melhorias... %d%%"):format((Gear.progress or 0) * 100)
    elseif not Gear.db.scanTime then
        return "Sem scan ainda: clique em Scan da AH, à esquerda."
    elseif Gear.state ~= "done" then
        return ("Scan de há %s guardado: clique em Recalcular para ver as melhorias."):format(
            Qolly.Ago(time() - Gear.db.scanTime))
    end
    local count = ("%d melhorias"):format(shownCount)
    if filterIndex ~= 1 then
        count = ("%s em %s"):format(count, FILTERS[filterIndex].label)
    end
    local hidden = 0
    for _, entry in ipairs(HidesOthers() and Gear.upgrades or {}) do
        hidden = hidden + (entry.focused == false and 1 or 0)
    end
    if hidden > 0 then
        count = ("%s · %d de outras builds escondidas"):format(count, hidden)
    end
    local text = GRAY .. ("%s · scan de há %s|r"):format(count, Qolly.Ago(time() - Gear.db.scanTime))
    if Gear.NeedsEvaluate() then
        text = text .. "   |cffffd200build, equipamento ou nível mudou: Recalcular|r"
    end
    if Gear.scoreNow then
        text = "Seu GS: " .. Gear.Score.Colored(Gear.scoreNow, UnitLevel("player")) .. "   " .. text
    end
    return text
end

local function BuildLabel(id)
    for _, option in ipairs(Gear.BuildOptions() or {}) do
        if option.id == id then
            return option.label
        end
    end
    return id ~= "" and id or "?"
end

local function UpdateBuildButton()
    local options = Gear.BuildOptions()
    buildButton:SetShown(options ~= nil)
    onlyBuild:SetShown(options ~= nil)
    onlyBuild:SetChecked(HidesOthers())
    if options then
        local qm = Gear.QuestMaster()
        local text = BuildLabel(qm:Role())
        if not Gear.ChosenBuild() then
            text = text .. " (auto)"
        end
        buildButton:SetText("Build: " .. text)
    end
end

local function ChooseBuild(id)
    Gear.SetBuild(id)
    UpdateBuildButton()
    if Gear.db.candidates then
        Qolly.Safe("melhorias", Gear.Evaluate)
    end
end

local function OpenBuildMenu(owner)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Melhorias para a build")
        root:CreateRadio("Automático (a do GearQuest)", function()
            return Gear.ChosenBuild() == nil
        end, function()
            ChooseBuild(nil)
        end)
        for _, option in ipairs(Gear.BuildOptions() or {}) do
            root:CreateRadio(option.label, function()
                return Gear.ChosenBuild() == option.id
            end, function()
                ChooseBuild(option.id)
            end)
        end
    end)
end

function List.Refresh()
    if not frame or not frame:IsVisible() then
        return
    end
    UpdateBuildButton()
    local entries = {}
    if Gear.state == "done" then
        for _, entry in ipairs(Gear.upgrades) do
            if Matches(entry, FILTERS[filterIndex]) then
                entries[#entries + 1] = entry
            end
        end
    end
    shownCount = #entries
    -- Quantas melhorias em cada filtro; filtro vazio fica apagado.
    for index, filter in ipairs(FILTERS) do
        local total = 0
        for _, entry in ipairs(Gear.state == "done" and Gear.upgrades or {}) do
            if Matches(entry, filter) then
                total = total + 1
            end
        end
        local button = filterButtons[index]
        button:SetText(("%s |cff999999%d|r"):format(filter.label, total))
        button.selected:SetShown(index == filterIndex)
        button:GetFontString():SetTextColor(total > 0 and 1 or 0.5, total > 0 and 0.82 or 0.5, total > 0 and 0 or 0.5)
    end
    table.sort(entries, SORTS[sortBy])
    status:SetText(StatusText())
    for index, entry in ipairs(entries) do
        local row = rows[index] or CreateRow(index)
        row.entry = entry
        row.icon:SetTexture(entry.icon)
        row.name:SetText(entry.link)
        row.percent:SetText(GainText(entry))
        row.score:SetText(ScoreGainText(entry.scoreGain))
        row.price:SetText(Qolly.Money(entry.price))
        row:Show()
    end
    for index = #entries + 1, #rows do
        rows[index].entry = nil
        rows[index]:Hide()
    end
    content:SetHeight(math.max(1, #entries * ROW_HEIGHT))
end

local function SortButton(label, key, anchor)
    local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    button:SetSize(90, 20)
    if anchor then
        button:SetPoint("LEFT", anchor, "RIGHT", 4, 0)
    else
        button:SetPoint("TOPLEFT", frame, "TOPLEFT", FILTER_WIDTH + 8, -4)
    end
    button:SetText(label)
    button:SetScript("OnClick", function()
        sortBy = key
        Qolly.Safe("lista de melhorias", List.Refresh)
    end)
    return button
end

local function FilterButton(index)
    local button = CreateFrame("Button", nil, frame)
    button:SetSize(FILTER_WIDTH, FILTER_HEIGHT)
    button:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -4 - (index - 1) * FILTER_HEIGHT)
    button:SetNormalFontObject("GameFontNormalSmall")
    button:SetText(FILTERS[index].label)
    local text = button:GetFontString()
    text:ClearAllPoints()
    text:SetPoint("LEFT", button, "LEFT", 6, 0)
    button:SetHighlightTexture("Interface/QuestFrame/UI-QuestTitleHighlight", "ADD")
    button.selected = button:CreateTexture(nil, "BACKGROUND")
    button.selected:SetAllPoints()
    button.selected:SetColorTexture(1, 0.82, 0, 0.2)
    button.selected:Hide()
    button:SetScript("OnClick", function()
        filterIndex = index
        Qolly.Safe("lista de melhorias", List.Refresh)
    end)
    filterButtons[index] = button
end

local function CreateWindow(parent)
    frame = CreateFrame("Frame", "QollyUpgradeList", parent)
    frame:Hide()

    for index in ipairs(FILTERS) do
        FilterButton(index)
    end

    local byBuild = SortButton("Melhoria", "build")
    local byPrice = SortButton("Preço", "price", byBuild)
    local byScore = SortButton("GS", "score", byPrice)

    -- O cálculo pesa: só roda no fim do scan ou neste botão, nunca ao abrir a AH.
    local recalc = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    recalc:SetSize(90, 20)
    recalc:SetPoint("LEFT", byScore, "RIGHT", 12, 0)
    recalc:SetText("Recalcular")
    recalc:SetScript("OnClick", function()
        if Gear.state ~= "working" and Gear.db.candidates then
            Qolly.Safe("melhorias", Gear.Evaluate)
        end
    end)
    recalc:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(Qolly.TAG .. "recalcular melhorias")
        GameTooltip:AddLine("Refaz a lista com o último scan, o seu nível e o que está equipado agora.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    recalc:SetScript("OnLeave", GameTooltip_Hide)

    buildButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    buildButton:SetSize(184, 20)
    buildButton:SetPoint("TOPLEFT", byBuild, "BOTTOMLEFT", 0, -4)
    buildButton:SetScript("OnClick", function(self)
        Qolly.Safe("menu de build", OpenBuildMenu, self)
    end)

    onlyBuild = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    onlyBuild:SetSize(22, 22)
    onlyBuild:SetPoint("LEFT", buildButton, "RIGHT", 8, 0)
    local onlyText = onlyBuild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    onlyText:SetPoint("LEFT", onlyBuild, "RIGHT", 2, 0)
    onlyText:SetText("Só itens da build")
    onlyBuild:SetScript("OnClick", function(self)
        Gear.db.onlyBuild = self:GetChecked() and true or false
        Qolly.Safe("lista de melhorias", List.Refresh)
    end)

    status = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    status:SetPoint("TOPLEFT", buildButton, "BOTTOMLEFT", 0, -6)
    status:SetPoint("RIGHT", frame, "RIGHT", -8, 0)
    status:SetJustifyH("LEFT")

    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", FILTER_WIDTH + 4, -74)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -24, 0)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    -- As linhas ocupam a largura que a página tiver.
    scroll:SetScript("OnSizeChanged", function(_, width)
        content:SetWidth(width)
    end)

    -- Abrir a página só mostra a lista pronta: recalcular deixava a AH lenta toda vez.
    frame:SetScript("OnShow", function()
        Qolly.Safe("lista de melhorias", List.Refresh)
    end)
    -- A idade do scan no status envelhece com a página aberta.
    local sinceStatus = 0
    frame:SetScript("OnUpdate", function(_, delta)
        sinceStatus = sinceStatus + delta
        if sinceStatus >= 5 then
            sinceStatus = 0
            status:SetText(StatusText())
        end
    end)
end

function List.IsShown()
    return frame ~= nil and frame:IsVisible()
end

-- A lista é uma página da aba Qolly da AH: a aba dá o lugar dela.
function List.Embed(parent)
    if not frame then
        CreateWindow(parent)
    end
    frame:SetParent(parent)
    frame:ClearAllPoints()
    frame:SetAllPoints(parent)
    return frame
end

-- Scan novo terminou: a aba abre nas melhorias para mostrar o resultado.
function List.Show()
    if AH.IsOpen() and Qolly.AHTab then
        Qolly.AHTab.Select("upgrades")
    end
end
