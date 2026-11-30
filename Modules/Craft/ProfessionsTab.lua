-- Aba lateral do Qolly na janela de profissão: a mesma página de lucro da AH
-- (Craft.Professions), aberta na profissão que está na janela.
local _, Qolly = ...
local Craft = Qolly.Craft
local Professions = Craft.Professions

local WIDTH = 760

local tab, panel

local function Host()
    return _G.ProfessionsFrame
end

local function Layout()
    local host = Host()
    local open = panel and panel:IsShown()
    if tab and host then
        tab:ClearAllPoints()
        tab:SetPoint("TOPLEFT", open and panel or host, "TOPRIGHT", open and 8 or 0, -60)
        tab:SetActive(open)
    end
end

local function Open(open)
    local host = Host()
    if not host then
        return
    end
    if not panel then
        panel = Qolly.SidePanel(host, "QollyProfessionsSide", "Profissões e lucro", WIDTH, function()
            Craft.db.profTabOpen = false
            panel:Hide()
            Layout()
        end)
        panel:SetPoint("TOPLEFT", host, "TOPRIGHT", 2, 0)
        panel:SetPoint("BOTTOMLEFT", host, "BOTTOMRIGHT", 2, 0)
        panel:SetScript("OnShow", function()
            -- A página é a mesma da AH: volta para cá e mostra a profissão aberta.
            local name = Professions.OpenName()
            if name then
                Craft.db.profession = name
            end
            Professions.Embed(panel.body)
            Layout()
        end)
        panel:SetScript("OnHide", Layout)
    end
    Craft.db.profTabOpen = open and true or false
    panel:SetShown(open)
    Layout()
end

local function Create()
    local host = Host()
    if tab or not host or not Craft.db then
        return tab ~= nil
    end
    tab = Qolly.SideTab(host, "Interface/Icons/INV_Misc_Coin_02", "Profissões e lucro",
        "Custo, venda e lucro de cada receita desta profissão, com os preços do scan da AH.", function()
            Open(not (panel and panel:IsShown()))
        end)
    host:HookScript("OnShow", function()
        if Craft.db.profTabOpen then
            Open(true)
        end
        Layout()
    end)
    if host:IsShown() and Craft.db.profTabOpen then
        Open(true)
    end
    Layout()
    return true
end

-- Blizzard_Professions carrega só quando a janela abre pela primeira vez.
local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("TRADE_SKILL_SHOW")
loader:SetScript("OnEvent", function(self)
    if Qolly.Safe("aba de profissões", Create) and tab then
        self:UnregisterAllEvents()
    end
end)

-- Trocou de profissão com a aba aberta: a página acompanha.
local follow = CreateFrame("Frame")
for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_DATA_SOURCE_CHANGED" }) do
    pcall(follow.RegisterEvent, follow, event)
end
follow:SetScript("OnEvent", function()
    C_Timer.After(0.5, function()
        if panel and panel:IsShown() then
            local name = Professions.OpenName()
            if name and name ~= Craft.db.profession then
                Craft.db.profession = name
                Craft.db.profSelected = nil
                Qolly.Safe("profissões", Professions.Refresh)
            end
        end
    end)
end)
