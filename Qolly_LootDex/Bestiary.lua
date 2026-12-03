local _, LD = ...
local T=LD.Theme
local L=T.layout
local tabs={{"overview","Visão geral"},{"loot","Drops"},{"quests","Quests"},{"locations","Localizações"},{"sources","Extras"}}

-- Wrap UTF-8 by codepoints, never cut a multibyte name. Bounded visible text.
local function wrap(text, width)
    local lines = {}
    for line in (text .. "\n"):gmatch("(.-)\n") do
        local current, length = "", 0
        for char in line:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
            if length >= width then lines[#lines+1] = current; current, length = "", 0 end
            current, length = current .. char, length + 1
        end
        lines[#lines+1] = current
    end
    return lines
end
LD.WrapBestiaryText = wrap

function LD.CreateBestiary(prefs, selectRow)
    local catalog = LD.WithLocalData(LD.StaticCatalog.new(LD.Data), LD.LocalData)
    local repo = LD.CreatureRepository.new(catalog)
    local view = { catalog=catalog, repository=repo, tab=prefs.tab or "overview", page=1, mode="catalog", query="", lines={} }
    view.frame = LD.UI.window("LootDex 0.4.0 — Bestiário · por Urubudo", L.width, L.height, prefs)
    LD.UI.panel(view.frame,12,-48,284,552,"panel")
    LD.UI.panel(view.frame,304,-48,1,548,"divider")
    LD.UI.text(view.frame,T.fonts.small,22,-57,254):SetText(T.ink("CATÁLOGO DE CRIATURAS","secondary"))
    view.context=LD.UI.text(view.frame,T.fonts.small,316,-589,616)
    view.context:SetText(T.ink("LootDex por Urubudo · no Qolly · Chance: |cff4cff4cForever|r · |cff66ccffseus saques|r · |cffa0a0a0~Classic|r","secondary"))
    view.search = CreateFrame("EditBox", nil, view.frame, "InputBoxTemplate")
    view.search:SetSize(186, 26)
    view.search:SetPoint("TOPLEFT", view.frame, "TOPLEFT", 22, -82)
    view.search:SetAutoFocus(false)
    view.search:SetMaxLetters(100)
    view.search:SetText("")
    view.list = LD.UI.list(view.frame, 268, 20, -154, 14, selectRow)
    view.list.empty:SetText("Sem resultados. Busque por nome em inglês ou NPC ID; use Sessão para observações.")
    view.details = LD.UI.text(view.frame, "GameFontHighlight", 316, -190, 602)
    view.details:SetJustifyV("TOP")
    view.pageLabel = LD.UI.text(view.frame, "GameFontHighlightSmall", 378, -566, 450)
    view.tabButtons = {}
    view.header = LD.UI.text(view.frame, "GameFontNormalLarge", 316, -62, 518)
    view.header:SetHeight(22)
    view.meta = LD.UI.text(view.frame, "GameFontHighlightSmall", 316, -96, 602)
    view.panels = LD.CreateBestiaryPanels(view.frame, catalog)
    view.itemFilters={}
    view.filterFrame=CreateFrame("Frame",nil,view.frame)
    view.filterFrame:SetAllPoints(view.frame)
    local ff=view.filterFrame
    view.advanced=CreateFrame("Frame",nil,ff); view.advanced:SetAllPoints(ff)
    view.advancedOpen=prefs.filtersExpanded==true
    view.activeLabels={}
    local selectors={}
    local active=LD.UI.text(ff,T.fonts.small,316,-244,602)
    local function updateLabels()
        local labels={}
        for _,key in ipairs({"type","quality","slot","level","class"}) do if view.activeLabels[key] then labels[#labels+1]=T.ink("["..view.activeLabels[key].."]","accent") end end
        active:SetText(#labels>0 and table.concat(labels,"  ") or T.ink("Todos os drops","muted"))
    end
    local function changed()
        view.panels.offset=0; updateLabels(); view.rebuild()
    end
    local function cycle(options,x,y,width,apply,initialIndex,advanced,key)
        local b=LD.UI.select(advanced and view.advanced or ff,options,width,x,y,function(v)
            if key then view.activeLabels[key]=v[2]~=nil and v[1] or nil end
            apply(v); changed()
        end,initialIndex)
        selectors[#selectors+1]=b
        return b
    end
    local kind=cycle({{"Tipo: todos"},{"Equipamentos","equipment"},{"Armas",2},{"Armaduras",4},
        {"Tecido",4,1},{"Couro",4,2},{"Malha",4,3},{"Placas",4,4},{"Escudos",4,6}},316,-182,148,
        function(v) view.itemFilters.kind=v[2]; view.itemFilters.subclass=v[3] end,nil,false,"type")
    local quality=cycle({{"Raridade: todas"},{"Inferior",0},{"Comum",1},{"Incomum",2},{"Raro",3},{"Épico",4},{"Lendário",5},{"Artefato",6}},468,-182,140,
        function(v) view.itemFilters.quality=v[2] end,nil,false,"quality")
    local slot=cycle({{"Slot: todos"},{"Cabeça",1},{"Pescoço",2},{"Ombros",3},{"Peito",5},{"Cintura",6},{"Pernas",7},
        {"Pés",8},{"Pulsos",9},{"Mãos",10},{"Anel",11},{"Berloque",12},{"Uma mão",13},{"Escudo",14},
        {"À distância",15},{"Costas",16},{"Duas mãos",17},{"Bolsa",18},{"Tabardo",19},{"Vestes",20},
        {"Mão principal",21},{"Mão secundária",22},{"Segurado",23},{"Relíquia",28}},612,-182,146,
        function(v) view.itemFilters.slot=v[2] end,nil,false,"slot")
    local levelMode=cycle({{"Nv. exigido","requiredLevel"},{"Nv. do item","itemLevel"}},316,-244,114,
        function(v)
            view.itemFilters.levelField=v[2]
            local lo,hi=view.itemFilters.minLevel,view.itemFilters.maxLevel
            view.activeLabels.level=(lo or hi) and ((v[2]=="itemLevel" and "Item " or "Nv. ")..(lo or "0").."–"..(hi or "∞")) or nil
        end,nil,true)
    local function levelBox(x)
        local e=CreateFrame("EditBox",nil,view.advanced,"InputBoxTemplate")
        e:SetSize(44,23); e:SetPoint("TOPLEFT",view.advanced,"TOPLEFT",x,-244)
        e:SetAutoFocus(false); e:SetMaxLetters(3); e:SetText("")
        e:SetScript("OnEscapePressed",function(b) b:ClearFocus() end)
        return e
    end
    local minimum,maximum=levelBox(440),levelBox(514)
    LD.UI.text(view.advanced,"GameFontHighlightSmall",490,-250,20):SetText("a")
    local hint=LD.UI.text(view.advanced,"GameFontHighlightSmall",316,-276,602)
    local function applyLevels()
        local lo,hi=tonumber(minimum:GetText()),tonumber(maximum:GetText())
        if (minimum:GetText()~="" and (not lo or lo<0)) or (maximum:GetText()~="" and (not hi or hi<0)) or (lo and hi and lo>hi) then
            hint:SetText("Faixa de nível inválida"); return
        end
        view.itemFilters.minLevel,view.itemFilters.maxLevel=lo,hi
        view.activeLabels.level=(lo or hi) and ((view.itemFilters.levelField=="itemLevel" and "Item " or "Nv. ")..(lo or "0").."–"..(hi or "∞")) or nil
        minimum:ClearFocus(); maximum:ClearFocus(); hint:SetText(""); changed()
    end
    minimum:SetScript("OnEnterPressed",applyLevels); maximum:SetScript("OnEnterPressed",applyLevels)
    LD.UI.button(view.advanced,"Aplicar",80,23,570,-244,applyLevels)
    local classes={{"Classe: selecione"}}
    for _,c in ipairs(LD.ItemFilters.classes) do classes[#classes+1]={c[2],c[1]} end
    local detected=LD.Adapter.new(_G).playerClass()
    local classIndex=1
    for i,c in ipairs(classes) do
        if c[2] and c[2]==detected then classIndex=i; view.itemFilters.playerClass=detected end
    end
    cycle(classes,654,-244,278,function(v)
        view.itemFilters.playerClass=v[2]
        hint:SetText(view.itemFilters.usable and (v[2] and "Compatibilidade Classic" or "Selecione sua classe") or "")
    end,classIndex,true)
    local usable
    usable=LD.UI.button(ff,"[ ] Minha classe",182,24,446,-212,function()
        view.itemFilters.usable=not view.itemFilters.usable
        view.activeLabels.class=view.itemFilters.usable and "Minha classe" or nil
        usable:SetSelected(view.itemFilters.usable)
        usable:SetText((view.itemFilters.usable and "[x]" or "[ ]").." Minha classe")
        hint:SetText(view.itemFilters.usable and (view.itemFilters.playerClass and "Compatibilidade Classic" or "Selecione sua classe") or "")
        changed()
    end)
    usable:SetScript("OnEnter",function(b)
        local tip=view.panels.tip
        tip:SetOwner(b,"ANCHOR_CURSOR"); tip:ClearLines()
        tip:AddLine("Compatibilidade de equipamento por classe",1,1,1)
        tip:AddLine("Selecione sua classe acima. Usa restrições e proficiências Classic como referência; dados desconhecidos são ocultados.",.75,.8,.9,true)
        tip:AddLine("Não verifica treino, talentos, raça ou nível atual. Use a faixa de nível exigido para limitar os resultados.",.75,.8,.9,true)
        tip:Show()
    end)
    usable:SetScript("OnLeave",function() view.panels.tip:Hide() end)
    LD.UI.button(ff,"Limpar",70,24,862,-212,function()
        local playerClass=view.itemFilters.playerClass
        view.itemFilters={playerClass=playerClass}; kind.reset(); quality.reset(); slot.reset(); levelMode.reset()
        minimum:SetText(""); maximum:SetText(""); usable:SetText("[ ] Minha classe"); usable:SetSelected(false); hint:SetText(""); view.activeLabels={}; changed()
    end)
    view.filter = "creature"
    local sortKeys={"id","quality","name"}
    local sortLabels={"ID","Qualidade","Nome"}
    view.sortIndex=1
    view.sortButton=LD.UI.select(ff,{{"Ordem: ID",1},{"Ordem: qualidade",2},{"Ordem: nome",3}},170,762,-182,function(v)
        view.sortIndex=v[2]; changed()
    end)
    selectors[#selectors+1]=view.sortButton

    view.advancedButton=LD.UI.button(ff,"Filtros +",122,24,316,-212,function()
        view.advancedOpen=not view.advancedOpen; prefs.filtersExpanded=view.advancedOpen
        for _,selector in ipairs(selectors) do selector.popup:Hide() end
        changed()
    end)
    function view.render()
        for _,selector in ipairs(selectors) do selector.popup:Hide() end
        if view.tab=="loot" then
            ff:Show(); view.sortButton:Show()
            if view.advancedOpen then view.advanced:Show() else view.advanced:Hide() end
            view.advancedButton:SetText(view.advancedOpen and "Filtros −" or "Filtros +")
            view.advancedButton:SetSelected(view.advancedOpen)
            active:ClearAllPoints(); active:SetPoint("TOPLEFT",ff,"TOPLEFT",316,view.advancedOpen and -304 or -244)
        else ff:Hide() end
        if view.tab~="sources" then
            view.previous:Hide(); view.next:Hide(); view.details:Hide()
            view.panels.render(1); view.page=1
            view.pageLabel:SetText(T.ink("Role para consultar · Passe o mouse para detalhes","secondary"))
            return
        end
        view.panels.hide(); view.previous:Show(); view.next:Show(); view.details:Show()
        local pages=math.max(1,math.ceil(#view.lines/22))
        view.page=math.max(1,math.min(view.page,pages))
        local text={}
        for i=(view.page-1)*22+1,math.min(view.page*22,#view.lines) do text[#text+1]=view.lines[i] end
        view.details:SetText(T.ink(table.concat(text,"\n"),"secondary"))
        view.pageLabel:SetText(T.ink("Extras · "..view.page.." / "..pages,"secondary"))
    end
    function view.rebuild()
        local p=view.profile
        local r=p and p.reference or {}
        local o=p and p.observed or {}
        view.header:SetText(T.ink(p and p.name or "Selecione uma criatura","primary"))
        local ranks={elite="+ Elite",Elite="+ Elite",rare="* Raro",Rare="* Raro",rareelite="*+ Elite raro",["Rare elite"]="*+ Elite raro",worldboss="! Chefe",Boss="! Chefe",normal="Normal",Normal="Normal"}
        local rank=ranks[o.classification or r.rank] or ""
        local level=o.level or (r.minLevel and (r.minLevel.."-"..(r.maxLevel or r.minLevel))) or "?"
        local origin=o.level and "Observado / " or ""
        view.meta:SetText(T.ink("#"..tostring(p and p.npcId or "?").."   ·   Nv. "..level.."   ·   "..rank.."   ·   "..(r.type or ""),"secondary"))
        view.context:SetText(T.ink(origin..(r.quality=="forever-reference" and "Referência Forever" or "Referência Classic").." · Dados offline · Fontes e limites em Extras","secondary"))
        view.sortButton:SetText("Ordem: "..sortLabels[view.sortIndex])
        view.panels.setViewport(view.tab=="loot" and (view.advancedOpen and L.advancedTop or L.filterTop) or L.bodyTop)
        if view.tab~="sources" then view.panels.buildPage(p,view.tab,sortKeys[view.sortIndex],view.itemFilters) end
        view.lines = {}
        if view.tab~="sources" then view.lines=view.panels.rows; view.render(); return end
        if not view.profile then
            view.lines = {view.selected and "Observação expirada ou registro fora do limite da sessão." or "Selecione uma criatura para ver sua ficha."}
        else
            for _, entry in ipairs(repo.entries(view.profile, view.tab)) do
                for _, line in ipairs(wrap(entry.text, 76)) do view.lines[#view.lines+1] = line end
                view.lines[#view.lines+1] = ""
            end
        end
        view.render()
    end
    function view.setTab(key)
        if not view.tabButtons[key] then key="overview" end
        view.panels.offset=0
        view.tab, prefs.tab, view.page = key, key, 1
        for tabKey, button in pairs(view.tabButtons) do
            button:SetText(button.tabLabel); button:SetSelected(tabKey==key)
        end
        view.rebuild()
    end
    for i, spec in ipairs(tabs) do
        local key, label = spec[1], spec[2]
        local b = LD.UI.button(view.frame, label, 117, 28, 316+(i-1)*121, -144, function() view.setTab(key) end)
        b.tabLabel = label
        view.tabButtons[key] = b
    end
    view.previous = LD.UI.button(view.frame, "<", 48, 25, 316, -564, function() view.page=view.page-1; view.render() end)
    view.next = LD.UI.button(view.frame, ">", 48, 25, 884, -564, function() view.page=view.page+1; view.render() end)
    function view.searchNow(query)
        if LD.UI.openPopup then LD.UI.openPopup:Hide() end
        view.query = (query or ""):lower():match("^%s*(.-)%s*$")
        view.list.page = 1
        if view.mode == "catalog" then view.list.update(catalog.search(view.query))
        elseif view.model then view.updateSession() end
    end
    local function submit()
        view.searchNow(view.search:GetText())
        view.search:ClearFocus()
    end
    LD.UI.button(view.frame, "Buscar", 68, 26, 216, -82, submit)
    view.search:SetScript("OnEnterPressed", submit)
    view.search:SetScript("OnEscapePressed", function(edit) edit:ClearFocus() end)
    view.catalogButton=LD.UI.button(view.frame,"Catálogo",130,24,20,-116,function()
        view.mode="catalog"; view.catalogButton:SetSelected(true); view.sessionButton:SetSelected(false); view.searchNow(view.query)
    end)
    view.sessionButton=LD.UI.button(view.frame,"Sessão",130,24,158,-116,function()
        view.mode="session"; view.catalogButton:SetSelected(false); view.sessionButton:SetSelected(true); view.searchNow(view.query)
    end)
    view.catalogButton:SetSelected(true)
    function view.updateSession()
        local rows = {}
        for _, row in ipairs(view.model.bestiary()) do
            if view.query == "" or tostring(row.npcId or "") == view.query or (row.name or ""):lower():find(view.query, 1, true) then rows[#rows+1]=row end
        end
        view.list.update(rows)
    end
    function view.refresh(model, selected)
        view.model = model
        if view.mode == "session" then view.updateSession() end
        local profile = repo.get(selected, model)
        local oldObserved = view.profile and view.profile.observed or {}
        local newObserved = profile and profile.observed or {}
        local changed = view.selected ~= selected or (profile == nil) ~= (view.profile == nil)
        changed = changed or oldObserved.name ~= newObserved.name or oldObserved.level ~= newObserved.level
            or oldObserved.classification ~= newObserved.classification
        view.selected, view.profile = selected, profile
        view.list.selectedId=selected and selected.npcId
        if changed then
            for i,row in ipairs(view.list.rows or {}) do
                if row.npcId and row.npcId==view.list.selectedId then view.list.page=math.ceil(i/view.list.count); break end
            end
            view.list.render()
        end
        if changed or not view.initialized then
            view.initialized = true
            if view.lastIdentity ~= selected then view.page=1; view.panels.offset=0; view.lastIdentity=selected end
            view.rebuild()
        end
    end
    updateLabels()
    view.searchNow("")
    view.setTab(view.tab)
    return view
end
