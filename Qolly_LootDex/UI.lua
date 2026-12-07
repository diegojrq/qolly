local _, LD = ...
local UI = {}
local T=LD.Theme
LD.UI = UI

function UI.text(parent, size, x, y, width)
    local text = parent:CreateFontString(nil, "OVERLAY", size or "GameFontNormal")
    text:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    text:SetWidth(width)
    text:SetJustifyH("LEFT")
    return text
end

function UI.panel(parent,x,y,width,height,color)
    local texture=parent:CreateTexture(nil,"BACKGROUND")
    texture:SetPoint("TOPLEFT",parent,"TOPLEFT",x,y); texture:SetSize(width,height)
    T.paint(texture,color or "panel"); return texture
end
function UI.button(parent,label,width,height,x,y,action)
    local button=CreateFrame("Button",nil,parent)
    button:SetSize(width,height); button:SetPoint("TOPLEFT",parent,"TOPLEFT",x,y)
    button.background=UI.panel(button,0,0,width,height,"row")
    button.mark=UI.panel(button,0,-height+2,width,2,"accent"); button.mark:Hide()
    button.caption=UI.text(button,T.fonts.small,8,-2,width-16)
    button.caption:SetHeight(height-4); button.caption:SetJustifyV("MIDDLE")
    button.caption:SetJustifyH("CENTER")
    function button:SetText(value) self.text=value; self.caption:SetText(T.ink(value,self.selected and "accent" or "primary")) end
    function button:SetSelected(selected)
        self.selected=selected; T.paint(self.background,selected and "selected" or "row")
        if selected then self.mark:Show() else self.mark:Hide() end
        self:SetText(self.text or "")
    end
    button:SetText(label)
    button:SetScript("OnEnter",function(b) T.paint(b.background,"hover") end)
    button:SetScript("OnLeave",function(b) T.paint(b.background,b.selected and "selected" or "row") end)
    button:SetScript("OnClick",action)
    return button
end
-- Bounded popup: at most eight option rows, wheel navigation for long selectors.
function UI.select(parent,options,width,x,y,apply,index)
    local b,popup
    b=UI.button(parent,"",width,24,x,y,function()
        if popup:IsShown() then popup:Hide() else
            if UI.openPopup then UI.openPopup:Hide() end
            UI.openPopup=popup; popup:Show()
        end
    end)
    b.index=index or 1
    popup=CreateFrame("Frame",nil,b); popup:SetPoint("TOPLEFT",b,"BOTTOMLEFT",0,-2)
    popup:SetSize(width,math.min(8,#options)*26+4); popup:SetFrameStrata("TOOLTIP")
    UI.panel(popup,0,0,width,math.min(8,#options)*26+4,"popup")
    b.popup=popup; b.options=options
    local offset=0; local rows={}; b.optionRows=rows
    local function render()
        for i,r in ipairs(rows) do local option=options[offset+i]; r.option=offset+i; r:SetText(option[1]); r:SetSelected(r.option==b.index) end
    end
    function b.choose(i,notify)
        b.index=i; b:SetText(options[i][1].."  v"); popup:Hide()
        if notify then apply(options[i]) end
    end
    for i=1,math.min(8,#options) do
        rows[i]=UI.button(popup,"",width-4,24,2,-2-(i-1)*26,function(r) b.choose(r.option,true) end)
    end
    local function wheel(_,delta) offset=math.max(0,math.min(math.max(0,#options-8),offset-delta)); render() end
    popup:EnableMouseWheel(true); popup:SetScript("OnMouseWheel",wheel)
    for _,r in ipairs(rows) do r:EnableMouseWheel(true); r:SetScript("OnMouseWheel",wheel) end
    popup:SetScript("OnShow",render); b:SetScript("OnHide",function() popup:Hide() end)
    b.reset=function() b.choose(1,false) end
    b.choose(b.index,false)
    return b
end

-- Qolly: a moldura do Qolly (retrato com o ícone, título, fechar e caixas internas) no
-- lugar da janela lisa do LootDex. O conteúdo fica num quadro interno, descido abaixo do
-- retrato; Show/Hide/IsShown/SetPoint dele mandam na moldura.
UI.ICON="Interface/Icons/INV_Misc_Book_09"
UI.TOP=20
function UI.window(title, width, height, prefs, name, insets)
    local ok, outer = pcall(CreateFrame, "Frame", name, UIParent, "PortraitFrameTemplate")
    if not ok then outer = CreateFrame("Frame", name, UIParent) end
    outer:SetSize(width, height + UI.TOP)
    outer:SetPoint("CENTER", UIParent, "CENTER", prefs.x, prefs.y)
    outer:SetFrameStrata("HIGH")
    outer:SetClampedToScreen(true)
    outer:SetMovable(true)
    outer:EnableMouse(true)
    outer:RegisterForDrag("LeftButton")
    if name then tinsert(UISpecialFrames, name) end
    if outer.SetTitle then outer:SetTitle(title) end
    if outer.SetPortraitToAsset then pcall(outer.SetPortraitToAsset, outer, UI.ICON) end
    if not outer.CloseButton then
        local background = outer:CreateTexture(nil, "BACKGROUND")
        background:SetAllPoints(); background:SetColorTexture(0.05, 0.05, 0.05, 0.92)
        local close = CreateFrame("Button", nil, outer, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", outer, "TOPRIGHT", 0, 0)
        local caption = outer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        caption:SetPoint("TOP", outer, "TOP", 0, -6); caption:SetText(title)
    end
    for _, box in ipairs(insets or {}) do
        local okInset, inset = pcall(CreateFrame, "Frame", nil, outer, "InsetFrameTemplate")
        if not okInset then
            inset = CreateFrame("Frame", nil, outer)
            local fill = inset:CreateTexture(nil, "BACKGROUND"); fill:SetAllPoints(); fill:SetColorTexture(0, 0, 0, 0.35)
        end
        inset:SetPoint("TOPLEFT", outer, "TOPLEFT", box[1], box[2] - UI.TOP)
        inset:SetSize(box[3], box[4])
    end
    local frame = CreateFrame("Frame", nil, outer)
    frame:SetPoint("TOPLEFT", outer, "TOPLEFT", 0, -UI.TOP)
    frame:SetSize(width, height)
    frame:SetFrameLevel(outer:GetFrameLevel() + 5)
    frame.outer = outer
    function frame:Show() outer:Show() end
    function frame:Hide() outer:Hide() end
    function frame:IsShown() return outer:IsShown() end
    function frame:ClearAllPoints() outer:ClearAllPoints() end
    function frame:SetPoint(...) outer:SetPoint(...) end
    local function stop()
        outer:StopMovingOrSizing()
        local x, y = outer:GetCenter()
        local px, py = UIParent:GetCenter()
        if x and y and px and py then prefs.x, prefs.y = x - px, y - py end
    end
    outer:SetScript("OnDragStart", function() outer:StartMoving() end)
    outer:SetScript("OnDragStop", stop)
    outer:SetScript("OnShow", function() prefs.shown = true end)
    outer:SetScript("OnHide", function() stop(); prefs.shown = false; if UI.openPopup then UI.openPopup:Hide() end end)
    if not prefs.shown then outer:Hide() end
    return frame
end

function UI.list(frame, width, x, y, count, selectRow)
    local list = { page = 1, rows = {}, buttons = {}, count = count }
    for i = 1, count do
        local button = UI.button(frame, "", width, 25, x, y - (i - 1) * 28, function(button)
            if button.entry then list.selectedId=button.entry.npcId; list.render(); selectRow(button.entry) end
        end)
        button.caption:SetJustifyH("LEFT"); button.caption:SetWidth(width-76)
        button.idLabel=UI.text(button,T.fonts.small,width-66,-2,58)
        button.idLabel:SetHeight(21); button.idLabel:SetJustifyH("RIGHT"); button.idLabel:SetJustifyV("MIDDLE")
        button:EnableMouseWheel(true)
        button:SetScript("OnMouseWheel",function(_,delta) list.page=list.page-delta; list.render() end)
        list.buttons[i] = button
    end
    list.empty = UI.text(frame, "GameFontHighlightSmall", x, y - 6, width)
    list.empty:SetText("Nenhuma criatura observada.\nAtive as nameplates e aproxime a câmera de uma criatura.")
    local footerY = y - count * 28 - 4
    UI.button(frame, "<", 32, 24, x, footerY, function() list.page = list.page - 1; list.render() end)
    UI.button(frame, ">", 32, 24, x + width - 32, footerY, function() list.page = list.page + 1; list.render() end)
    list.label = UI.text(frame, "GameFontHighlightSmall", x + 40, footerY - 6, width - 80)
    function list.render()
        local pages = math.max(1, math.ceil(#list.rows / count))
        list.page = math.max(1, math.min(list.page, pages))
        list.label:SetText(list.page .. "/" .. pages .. "  (" .. #list.rows .. ")")
        if #list.rows == 0 then list.empty:Show() else list.empty:Hide() end
        for i, button in ipairs(list.buttons) do
            local row = list.rows[(list.page - 1) * count + i]
            button.entry = row
            if row then
                local suffix = row.npcId and (" [" .. row.npcId .. "]") or " [?]"
                button:SetText(row.name or "Nome indisponível")
                button.idLabel:SetText(T.ink(row.npcId or "?","muted"))
                button:SetSelected(row.npcId~=nil and row.npcId==list.selectedId)
                button:Show()
            else button:Hide() end
        end
    end
    function list.update(rows) list.rows = rows; list.render() end
    return list
end
