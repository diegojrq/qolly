local _, LD = ...
local T=LD.Theme
local L=T.layout
local methods={creature="Saque",skinning="Esfolamento",pickpocketing="Furto",quest="Itens de quest"}
local symbols={STARTS="!",ENDS="?",OBJECTIVE="+",QUEST_ITEM_SOURCE="*",OTHER="~"}
local roles={STARTS="Inicia",ENDS="Entrega",OBJECTIVE="Objetivo",QUEST_ITEM_SOURCE="Fonte possível de item",OTHER="Relacionada"}
-- Qolly: chance medida no Forever (verde) ou, sem ela, a do Classic quando é uma rolagem
-- direta (cinza, com "~": aproximada, pode diferir no Forever).
-- Seus saques valem mais que a medição do Forever quando têm mais amostras (azul).
local function MineBetter(edge)
    if (edge.mineCount or 0)<=0 or (edge.mineLoots or 0)<=0 then return false end
    return type(edge.foreverRate)~="number" or edge.mineLoots>(edge.foreverSamples or 0)
end
local function ForeverPercent(edge)
    if MineBetter(edge) then return "|cff66ccff"..string.format("%.3g%%",edge.mineCount/edge.mineLoots*100).."|r" end
    if type(edge.foreverRate)=="number" then return "|cff4cff4c"..string.format("%.3g%%",edge.foreverRate).."|r" end
end
local function ClassicPercent(edge)
    local chance=edge.rawChance
    if type(chance)~="number" or chance<=0 or (edge.groupId or 0)~=0 then return nil end
    for _,step in ipairs(edge.path or {}) do
        if type(step.rawChance)~="number" or step.rawChance<=0 or (step.groupId or 0)~=0 then return nil end
        chance=chance*step.rawChance/100
    end
    return "|cffa0a0a0~"..string.format("%.2g%%",chance).."|r"
end
local SAMPLE_KIND={b="kills",c="corpos abertos"}
local SOURCE_NAME={b="ForeverDB.net (chefes)",c="Drop Tables contributors, via ForeverDB.net",i="ForeverDB.net (drop principal do item)"}
function LD.ForeverRateText(edge)
    local lines={}
    if (edge.mineLoots or 0)>0 then
        lines[#lines+1]="Seus saques: "..string.format("%.3g%%",(edge.mineCount or 0)/edge.mineLoots*100)
            .." ("..(edge.mineCount or 0).." em "..edge.mineLoots.." corpos abertos)"
    end
    if type(edge.foreverRate)=="number" then
        local text="Chance no Forever: "..string.format("%.3g%%",edge.foreverRate)
        if (edge.foreverSamples or 0)>0 then text=text.." em "..edge.foreverSamples.." "..(SAMPLE_KIND[edge.foreverSource] or "amostras") end
        lines[#lines+1]=text.."\nFonte: "..(SOURCE_NAME[edge.foreverSource] or "ForeverDB.net")
    end
    return #lines>0 and table.concat(lines,"\n") or nil
end
function LD.DropPercent(edge)
    local forever=ForeverPercent(edge)
    if forever then return forever end
    local rate=edge.rate
    -- Only explicit, verified per-kill percentages qualify for the compact column.
    -- Classic weights and local source percentages with unknown methods do not.
    if edge.quality=="verified" and edge.rateKind=="per-kill" and edge.sourceId
        and type(rate)=="number" and rate>=0 and rate<=100 then
        return string.format("%.4g%%",rate)
    end
    return ClassicPercent(edge) or "-"
end
local function value(v)
    if type(v)~="table" then return tostring(v or "—") end
    local rows={}; for _,x in ipairs(v) do rows[#rows+1]=tostring(x) end
    return table.concat(rows," / ")
end
local function source(data,id)
    if id=="foreverdb" then return "Visto no Forever (ForeverDB.net) • não está na referência Classic" end
    if id=="mine" then return "Visto nos seus saques • não está na referência Classic" end
    local s=(data.LocalSources or {})[id]
    return s and (s.name.." • "..s.build) or "Referência Classic • não confirmada no Forever"
end
local function brief(v)
    if type(v)=="number" then return v==math.floor(v) and tostring(v) or string.format("%.1f",v) end
    if type(v)=="table" then
        local parts={}; for _,n in ipairs(v) do parts[#parts+1]=brief(n) end
        return table.concat(parts," – ")
    end
    return value(v)
end

function LD.CreateBestiaryPanels(parent, catalog)
    local self={buttons={},rows={},page=1,perPage=12,height=276, adapter=LD.ItemAdapter.new(_G)}
    local viewport=CreateFrame("ScrollFrame",nil,parent)
    viewport:SetPoint("TOPLEFT",parent,"TOPLEFT",316,-274); viewport:SetSize(602,276)
    local content=CreateFrame("Frame",nil,viewport); content:SetSize(602,276)
    viewport:SetScrollChild(content)
    local bar=CreateFrame("Slider",nil,parent)
    bar:SetPoint("TOPLEFT",parent,"TOPLEFT",924,-274); bar:SetSize(16,276)
    bar:SetOrientation("VERTICAL"); bar:SetMinMaxValues(0,0); bar:SetValueStep(24)
    local thumb=bar:CreateTexture(nil,"OVERLAY"); thumb:SetSize(16,32); T.paint(thumb,"accent")
    bar:SetThumbTexture(thumb)
    local track=bar:CreateTexture(nil,"BACKGROUND"); track:SetAllPoints(bar); T.paint(track,"panel")
    self.viewport,self.content,self.scrollbar,self.offset=viewport,content,bar,0
    function self.setViewport(top)
        self.height=L.bottom-top
        viewport:ClearAllPoints(); viewport:SetPoint("TOPLEFT",parent,"TOPLEFT",L.content,-top); viewport:SetSize(L.contentWidth,self.height)
        bar:ClearAllPoints(); bar:SetPoint("TOPLEFT",parent,"TOPLEFT",L.content+L.contentWidth+6,-top); bar:SetSize(12,self.height)
    end
    viewport:Hide(); bar:Hide()
    function self.scrollTo(offset)
        self.offset=math.max(0,math.min(offset,self.maxOffset or 0))
        self.retries=0
        bar:SetValue(self.offset)
        viewport:SetVerticalScroll(self.offset)
        self.render(self.page)
    end
    bar:SetScript("OnValueChanged",function(_,value)
        if self.offset~=value then self.scrollTo(value) end
    end)
    local function wheel(_,delta) if self.mode=="combined" then self.scrollTo(self.offset-delta*48) end end
    viewport:EnableMouseWheel(true); viewport:SetScript("OnMouseWheel",wheel)
    local tip=CreateFrame("GameTooltip","QollyLootDexTooltip",parent,"GameTooltipTemplate")
    self.tip=tip
    local function showTip(button)
        local row=button.row
        if not row then return end
        tip:SetOwner(button,"ANCHOR_CURSOR")
        tip:ClearLines()
        if row.itemId then
            local info=self.adapter.get(row.itemId)
            local ok=false
            if info.name then ok=pcall(tip.SetHyperlink,tip,"item:"..row.itemId) end
            if not ok then tip:AddLine(row.title,1,1,1) end
        else tip:AddLine(row.title,1,1,1) end
        for line in (row.tooltip.."\n"):gmatch("(.-)\n") do tip:AddLine(line,.75,.8,.9,true) end
        tip:Show()
    end
    -- Fixed pool includes partially clipped rows in the scrolling viewport.
    for i=1,48 do
        local b=CreateFrame("Button",nil,parent)
        b.border=b:CreateTexture(nil,"BACKGROUND"); b.border:SetAllPoints(b)
        b.fill=b:CreateTexture(nil,"BORDER"); b.fill:SetPoint("TOPLEFT",b,"TOPLEFT",2,-2); b.fill:SetSize(68,76); b.fill:SetColorTexture(.04,.055,.075,1)
        b.iconBorder=b:CreateTexture(nil,"BORDER"); b.iconBorder:SetPoint("TOPLEFT",b,"TOPLEFT",4,-4); b.iconBorder:SetSize(28,28)
        b.quantity=LD.UI.text(b,T.fonts.small,T.columns.quantityX,-4,T.columns.quantityWidth); b.quantity:SetHeight(28); b.quantity:SetJustifyH("RIGHT"); b.quantity:SetJustifyV("MIDDLE")
        b.icon=b:CreateTexture(nil,"ARTWORK"); b.icon:SetPoint("TOPLEFT",b,"TOPLEFT",3,-3); b.icon:SetSize(42,42)
        b.label=LD.UI.text(b,"GameFontHighlight",6,-8,590)
        b.count=LD.UI.text(b,"GameFontHighlight",3,-46,64)
        b:SetScript("OnEnter",function(button) T.paint(button.border,"hover"); showTip(button) end)
        b:SetScript("OnLeave",function(button) T.paint(button.border,(button.row and button.row.stripe) and "alternate" or "row"); tip:Hide() end)
        b:SetScript("OnHide",function() tip:Hide() end)
        b:EnableMouseWheel(true); b:SetScript("OnMouseWheel",wheel)
        b:Hide(); self.buttons[i]=b
    end
    function self.hide(keepScroll)
        tip:Hide()
        if not keepScroll then viewport:Hide(); bar:Hide() end
        for _,b in ipairs(self.buttons) do b:Hide(); b.row=nil end
    end
    local function itemLine(b,row)
        local info=self.adapter.get(row.itemId)
        local quality=info.quality or row.quality
        local red,green,blue=T.qualityRGB(quality)
        T.paint(b.border,row.stripe and "alternate" or "row")
        b.fill:Hide()
        b.iconBorder:SetColorTexture(red,green,blue,1); b.iconBorder:Show()
        b.icon:ClearAllPoints(); b.icon:SetPoint("TOPLEFT",b,"TOPLEFT",5,-5); b.icon:SetSize(L.icon,L.icon)
        b.icon:SetTexture(info.icon or "Interface\\Icons\\INV_Misc_QuestionMark"); b.icon:Show()
        b.label:ClearAllPoints(); b.label:SetPoint("TOPLEFT",b,"TOPLEFT",T.columns.nameX,-4)
        b.label:SetSize(T.columns.nameWidth,T.columns.height); b.label:SetJustifyH("LEFT"); b.label:SetJustifyV("MIDDLE")
        local name=info.name or (row.title and row.title:find("%S") and row.title) or ("Item #"..row.itemId)
        b.label:SetText(T.ink(name,T.quality[quality] or T.text.primary)); b.label:Show()
        b.quantity:SetText(T.ink(row.count~="" and row.count or "-","secondary")); b.quantity:Show()
        b.count:ClearAllPoints(); b.count:SetPoint("TOPLEFT",b,"TOPLEFT",T.columns.rateX,-4)
        b.count:SetSize(T.columns.rateWidth,T.columns.height); b.count:SetJustifyH("RIGHT"); b.count:SetJustifyV("MIDDLE")
        b.count:SetText((row.special and T.ink("* ","accent") or "")..(row.percent or "-")); b.count:Show()
        if not info.name or not info.icon then self.missing=true end
    end
    function self.render(page)
        self.hide(self.mode=="combined")
        if self.mode=="combined" then
            viewport:Show(); if (self.maxOffset or 0)>0 then bar:Show() else bar:Hide() end; self.missing=false
            local slot=0
            local first,last=1,#self.rows
            while first<=last do
                local mid=math.floor((first+last)/2)
                if self.rows[mid].y+self.rows[mid].height<=self.offset then first=mid+1 else last=mid-1 end
            end
            for index=first,#self.rows do
                local row=self.rows[index]
                if row.y>=self.offset+self.height then break end
                if row.y+row.height>self.offset and row.y<self.offset+self.height then
                    slot=slot+1
                    local b=self.buttons[slot]
                    if not b then break end
                    b:SetParent(content); b.row=row; b:ClearAllPoints()
                    b:SetPoint("TOPLEFT",content,"TOPLEFT",row.x,-row.y); b:SetSize(row.width,row.height)
                    b.label:ClearAllPoints()
                    if row.itemId then
                        itemLine(b,row)
                    else
                        b.icon:Hide(); b.iconBorder:Hide(); b.fill:Hide(); b.count:Hide(); b.quantity:Hide()
                        T.paint(b.border,row.section and "panel" or (row.stripe and "alternate" or "row"))
                        b.label:SetPoint("TOPLEFT",b,"TOPLEFT",8,-6); b.label:SetWidth(row.width-16); b.label:SetHeight(row.height-10)
                        b.label:SetJustifyV("MIDDLE"); b.label:Show()
                        b.label:SetText(T.ink(row.title,row.section and "accent" or "primary"))
                        if row.columnHeader then
                            b.label:SetWidth(402)
                            b.quantity:SetText(T.ink("Qtd.","secondary")); b.quantity:Show()
                            b.count:ClearAllPoints(); b.count:SetPoint("TOPLEFT",b,"TOPLEFT",T.columns.rateX,-4)
                            b.count:SetSize(T.columns.rateWidth,T.columns.height); b.count:SetText(T.ink("Chance","secondary")); b.count:Show()
                        elseif row.questRole then
                            b.label:SetWidth(490)
                            b.count:ClearAllPoints(); b.count:SetPoint("TOPLEFT",b,"TOPLEFT",T.columns.rateX,-4)
                            b.count:SetSize(T.columns.rateWidth,T.columns.height); b.count:SetText(T.ink(row.questLevel and ("Nv. "..row.questLevel) or "-","secondary")); b.count:Show()
                        end
                    end
                    b:Show()
                end
            end
            return 1,1
        end
        self.page=math.max(1,math.min(page,math.max(1,math.ceil(#self.rows/self.perPage))))
        self.missing=false
        for i=1,self.perPage do
            local row=self.rows[(self.page-1)*self.perPage+i]
            if row then
                local b=self.buttons[i]; b:SetParent(parent); b.row=row; b:ClearAllPoints()
                if self.mode=="loot" then
                    b:SetSize(602,36); b:SetPoint("TOPLEFT",parent,"TOPLEFT",316,-190-(i-1)*40)
                    itemLine(b,row)
                else
                    local card=self.mode=="overview"
                    b:SetSize(card and 300 or 618,card and 64 or 29)
                    b:SetPoint("TOPLEFT",parent,"TOPLEFT",316+(card and ((i-1)%2)*318 or 0),-190-(card and math.floor((i-1)/2)*70 or (i-1)*30))
                    b.border:SetColorTexture(.08,.105,.14,1); b.fill:Hide(); b.icon:Hide(); b.iconBorder:Hide(); b.count:Hide(); b.quantity:Hide()
                    b.label:ClearAllPoints(); b.label:SetPoint("TOPLEFT",b,"TOPLEFT",8,-8); b.label:SetWidth(card and 284 or 600)
                    b.label:SetText(row.title)
                    b.label:SetHeight(card and 44 or 16)
                end
                b:Show()
            end
        end
        return self.page,math.max(1,math.ceil(#self.rows/self.perPage))
    end
    -- Bounded retry only while the loot panel is visible; no plate-event rebuild.
    local timer=CreateFrame("Frame",nil,parent)
    self.timer=timer
    local elapsed=0
    timer:SetScript("OnUpdate",function(_,dt)
        if not parent:IsShown() or (self.mode~="loot" and self.mode~="combined") or not self.missing or self.retries>=8 then return end
        elapsed=elapsed+dt
        if elapsed>=1 then elapsed=0; self.retries=self.retries+1; self.render(self.page) end
    end)
    function self.build(profile,tab,filter,sortKey,itemFilters)
        self.rows={}; self.groups={}; self.mode=tab; self.retries=0
        self.perPage=tab=="loot" and 9 or (tab=="overview" and 10 or 12)
        if not profile then return end
        local data=catalog.data; local r=profile.reference or {}; local o=profile.observed or {}
        local function add(title,tooltip) self.rows[#self.rows+1]={title=title,tooltip=tooltip or ""} end
        if tab=="loot" then
            local groups, seen={creature={},skinning={},pickpocketing={},quest={}},{}
            local questItems={}
            for _,rel in ipairs(data.QuestRelations[profile.npcId] or {}) do
                if rel[2]=="QUEST_ITEM_SOURCE" and rel[3] and rel[3]>0 then questItems[rel[3]]=true end
            end
            for _,edge in ipairs(catalog.getLoot(profile.npcId)) do
                local method=((edge.rawChance and edge.rawChance<0) or questItems[edge.itemId]) and "quest" or edge.method
                local key=method..":"..edge.itemId
                local item=data.Items[edge.itemId] or {}
                if LD.ItemFilters.matches(item,itemFilters) then
                local text=methods[edge.method].." • Item #"..edge.itemId.."\n"..source(data,edge.sourceId).."\n"..LD.CreatureRepository.rate(edge)
                local foreverText=LD.ForeverRateText(edge)
                if foreverText then text=foreverText.."\n\n"..text end
                if edge.reportedChance then text=text.."\nValor da fonte: "..edge.reportedChance.."; metodologia não declarada." end
                if edge.conditionId and edge.conditionId~=0 then text=text.."\nCondição #"..edge.conditionId end
                if edge.groupId and edge.groupId~=0 then text=text.."\nGrupo #"..edge.groupId end
                if method=="quest" then text=text.."\nRelação com item de quest" end
                if edge.minCountOrRef then text=text.."\nQuantidade por rolagem: "..edge.minCountOrRef.."–"..edge.maxCount end
                for _,step in ipairs(edge.path or {}) do text=text.."\nPool #"..(-step.minCountOrRef).." • "..LD.CreatureRepository.rate(step) end
                if seen[key] then
                    -- Keep alternate-path details bounded; never sum chances/counts.
                    local row=seen[key]; row.paths=row.paths+1; row.percent=row.foreverPercent or "-"
                    if row.paths<=3 then row.tooltip=row.tooltip.."\n\nOutra relação:\n"..text end
                else
                    local row={special=(method=="quest" or (edge.conditionId and edge.conditionId~=0) or (edge.groupId and edge.groupId~=0) or #(edge.path or {})>0),itemId=edge.itemId,title=item.name or ("Item #"..edge.itemId),quality=item.quality,tooltip=text,paths=1,percent=LD.DropPercent(edge),foreverPercent=ForeverPercent(edge),
                        count=edge.minCountOrRef and (edge.minCountOrRef==edge.maxCount and tostring(edge.maxCount) or (edge.minCountOrRef.."–"..edge.maxCount)) or ""}
                    seen[key]=row; groups[method][#groups[method]+1]=row
                end
                end
            end
            self.counts={}; self.groups=groups
            for _,method in ipairs({"creature","skinning","pickpocketing","quest"}) do
                table.sort(groups[method],function(a,b)
                    if sortKey=="quality" and a.quality~=b.quality then return (a.quality or -1)>(b.quality or -1) end
                    if sortKey=="name" and a.title~=b.title then return a.title<b.title end
                    return a.itemId<b.itemId
                end)
                self.counts[method]=#groups[method]
                if filter=="all" then
                    for _,row in ipairs(groups[method]) do row.method=method; self.rows[#self.rows+1]=row end
                elseif method==(filter or "creature") then self.rows=groups[method] end
            end
            for _,row in ipairs(self.rows) do if row.paths>1 then row.tooltip=row.tooltip.."\nRelações de origem: "..row.paths.." (até 3 detalhes acima)."; row.count="*" end end
        elseif tab=="quests" then
            for _,rel in ipairs(data.QuestRelations[profile.npcId] or {}) do
                local q=data.Quests[rel[1]] or {}
                add((symbols[rel[2]] or "~").."  "..(q.name or ("Quest #"..rel[1])),
                    (roles[rel[2]] or rel[2]).." • Quest #"..rel[1].."\n"..source(data,rel.sourceId or "wff").."\nTítulo/requisitos: "..source(data,q.sourceId or "wff")
                    .."\nNível mínimo: "..value(q.minLevel).."\nRaças / classes (máscaras): "..value(q.requiredRacesMask).." / "..value(q.requiredClassesMask)
                    .."\nItem de objetivo: "..value(rel[3]).." • Quantidade: "..value(rel[4])
                    .."\nHabilidade / valor: "..value(q.requiredSkillId).." / "..value(q.requiredSkillValue)
                    .."\nCondição: "..value(q.requiredConditionId).." • Nível máximo: "..value(q.requiredMaxLevel)
                    .."\nReputação exigida: "..LD.CreatureRepository.value(q.requiredReputation)
                    .."\nAnterior / próxima: "..value(q.previousQuestId).." / "..value(q.nextQuestId).."\n"..(rel.note or ""))
                self.rows[#self.rows].questRole=rel[2]; self.rows[#self.rows].questLevel=q.questLevel
            end
        elseif tab=="overview" then
            local fields={{"Vida","healthRange"},{"Mana","manaRange"},{"Armadura","armor"},{"Dano corpo a corpo","meleeDamageRange"},{"Dano à distância","rangedDamageRange"},{"Família","family"},{"Facção","factionName"},{"Funções","roles"},{"Tipo","type"},{"Classificação","rank"}}
            for _,f in ipairs(fields) do
                local v=r[f[2]]
                if v~=nil and (type(v)~="table" or next(v)) then
                    local marks={healthRange="HP",manaRange="MP",armor="AR",meleeDamageRange="DM",rangedDamageRange="DM",type="TP",rank="CL",roles="SV",family="FM"}
                    add((marks[f[2]] and (marks[f[2]].."  ") or "")..f[1].."\n"..brief(v),f[1]..": "..value(v).."\n"..source(data,(r.fieldSources or {})[f[2]] or "wff"))
                end
            end
            local extra=(data.Extras or {})[profile.npcId] or {}
            if extra.resistances then
                for _,school in ipairs({{"Holy","Sagrado"},{"Fire","Fogo"},{"Nature","Natureza"},{"Frost","Gelo"},{"Shadow","Sombra"},{"Arcane","Arcano"}}) do
                    local amount=extra.resistances[school[1]]
                    if amount~=nil then add("RS  "..school[2].."\n"..brief(amount),"Resistência: "..school[2].."\n"..source(data,"cmangos")) end
                end
            end
        elseif tab=="locations" then
            local seen={}
            for _,zone in ipairs(r.zoneNames or r.maps or {}) do
                local label=type(zone)=="number" and ("Mapa #"..zone) or value(zone)
                if not seen[label] then seen[label]=true; add(label,source(data,(r.fieldSources or {}).zoneNames or "wff")) end
            end
            local locations=data.Locations[profile.npcId] or {}
            if #locations>0 then add(#locations.." registros de posição Classic", "Coordenadas de mundo Classic; não são posições verificadas no mapa Forever.") end
        end
    end
    -- All main tabs use the same bounded scrolling renderer; build metadata once.
    function self.buildPage(profile,tab,sortKey,itemFilters)
        self.build(profile,tab,tab=="loot" and "all" or nil,sortKey,itemFilters)
        local entries=self.rows
        local rows,y={},0
        local function section(title)
            rows[#rows+1]={title=title,tooltip=title,section=true,x=0,y=y,width=L.contentWidth,height=28}; y=y+32
        end
        local function append(row,column)
            local card=tab=="overview"
            row.x=card and column*302 or 0; row.y=y
            row.width=card and 298 or L.contentWidth; row.height=card and 72 or L.row
            row.stripe=#rows%2==0; rows[#rows+1]=row
            if not card or column==1 then y=y+row.height+L.gap end
        end
        if tab=="loot" then
            section("Item"); rows[#rows].columnHeader=true
            for _,method in ipairs({"creature","skinning","pickpocketing","quest"}) do
                local group=(self.groups or {})[method] or {}
                if #group>0 then section(methods[method].." · "..#group); for _,row in ipairs(group) do append(row) end end
            end
        elseif tab=="quests" then
            for _,role in ipairs({"STARTS","ENDS","OBJECTIVE","QUEST_ITEM_SOURCE","OTHER"}) do
                local group={}
                for _,row in ipairs(entries) do if row.questRole==role or (role=="OTHER" and not roles[row.questRole]) then group[#group+1]=row end end
                if #group>0 then section((symbols[role] or "~").."  "..roles[role].." · "..#group); for _,row in ipairs(group) do append(row) end end
            end
        else
            for i,row in ipairs(entries) do append(row,(i-1)%2) end
            if tab=="overview" and #entries%2==1 then y=y+76 end
        end
        if #entries==0 then
            append({title=not profile and "Selecione uma criatura no catálogo" or (tab=="loot" and "Nenhum drop com estes filtros" or "Sem dados cadastrados"),tooltip="Dados ausentes permanecem desconhecidos."},0)
            y=math.max(y,76)
        end
        self.rows,self.mode,self.retries=rows,"combined",0
        self.maxOffset=math.max(0,y-self.height)
        content:SetHeight(math.max(self.height,y)); bar:SetMinMaxValues(0,self.maxOffset)
        self.offset=math.min(self.offset,self.maxOffset); bar:SetValue(self.offset); viewport:SetVerticalScroll(self.offset)
    end
    function self.buildCombined(profile,sortKey,itemFilters)
        local rows,y={},0
        local function section(title)
            rows[#rows+1]={title=title,tooltip=title,section=true,x=0,y=y,width=602,height=28}
            y=y+32
        end
        local function append(entries,columns,width,height)
            if #entries==0 then
                entries={{title="Sem dados cadastrados",tooltip="Ausência de registro não significa ausência no jogo."}}
                columns,width,height=1,602,28
            end
            for i,row in ipairs(entries) do
                row.x=((i-1)%columns)*(width+4); row.y=y+math.floor((i-1)/columns)*(height+4)
                row.width,row.height=width,height; rows[#rows+1]=row
            end
            y=y+math.ceil(#entries/columns)*(height+4)+12
        end
        self.build(profile,"overview"); section("Visão geral"); append(self.rows,2,298,64)
        section("Loot")
        local hasLoot=false
        for _,method in ipairs({"creature","skinning","pickpocketing","quest"}) do
            self.build(profile,"loot",method,sortKey,itemFilters)
            if #self.rows>0 then hasLoot=true; section(methods[method].." ("..#self.rows..")"); append(self.rows,1,602,36) end
        end
        if not hasLoot then append({{title="Nenhum drop com estes filtros",tooltip="Limpe os filtros para ver todos os registros. Campos desconhecidos não atendem a um filtro ativo."}},1,602,28) end
        self.build(profile,"quests"); section("Quests ("..#self.rows..")"); append(self.rows,1,602,29)
        self.rows,self.mode,self.retries=rows,"combined",0
        self.maxOffset=math.max(0,y-self.height)
        content:SetHeight(math.max(self.height,y)); bar:SetMinMaxValues(0,self.maxOffset)
        self.offset=math.min(self.offset,self.maxOffset); bar:SetValue(self.offset); viewport:SetVerticalScroll(self.offset)
    end
    return self
end
