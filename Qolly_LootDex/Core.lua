local addonName, LD = ...
local adapter = LD.Adapter.new(_G)
local model = LD.Model.new()
local controller = { adapter = adapter, model = model, events = {} }
LD.Controller = controller
local eventFrame = CreateFrame("Frame")
local ready = false

local function message(text)
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffffd100LootDex:|r " .. text) end
end
local function refresh()
    if not ready then return end
    controller.bestiary.refresh(model, controller.selected)
    controller.nearby.refresh(model)
end
local function selectRow(row)
    controller.selected = row.npcId and { npcId = row.npcId } or { observationId = row.observationId }
    controller.bestiary.frame:Show()
    refresh()
end
local function toggle(frame) if frame:IsShown() then frame:Hide() else frame:Show() end end
local function initialize()
    if ready then return end
    QollyLootDexDB = LD.Model.preferences(QollyLootDexDB)
    controller.bestiary = LD.CreateBestiary(QollyLootDexDB.bestiary, selectRow)
    controller.nearby = LD.CreateNearby(QollyLootDexDB.nearby, selectRow)
    LD.UI.button(controller.bestiary.frame, "Nearby", 90, 24, 850, -65,
        function() toggle(controller.nearby.frame) end)
    ready = true
    refresh()
    message("0.4.0, por Urubudo, carregado no Qolly. /qolly lootdex — Bestiário | /qolly lootdex nearby")
    if not controller.events.NAME_PLATE_UNIT_ADDED or not controller.events.NAME_PLATE_UNIT_REMOVED then
        message("Eventos de nameplate indisponíveis; observação desativada.")
    end
end

local function command(text)
    initialize()
    text = (text or ""):lower():match("^%s*(.-)%s*$")
    if text == "nearby" then toggle(controller.nearby.frame)
    elseif text == "reset" then
        for _, key in ipairs({ "bestiary", "nearby" }) do
            local frame = controller[key].frame
            QollyLootDexDB[key].x, QollyLootDexDB[key].y = key == "nearby" and 360 or 0, 0
            frame:ClearAllPoints()
            frame:SetPoint("CENTER", UIParent, "CENTER", key == "nearby" and 360 or 0, 0)
            frame:Show()
        end
    elseif text == "status" then
        local version, build, _, interface
        if type(GetBuildInfo) == "function" then
            local ok
            ok, version, build, _, interface = pcall(GetBuildInfo)
            if not ok then version, build, interface = nil, nil, nil end
        end
        local function safe(value)
            if adapter.readable(value) and (type(value) == "string" or type(value) == "number") then return tostring(value) end
            return "indisponível"
        end
        message("Versão " .. safe(version) .. "; build " .. safe(build) .. "; interface " .. safe(interface))
        message("Observações: " .. #model.nearby() .. "; registros: " .. #model.bestiary()
            .. "; ADDED=" .. tostring(controller.events.NAME_PLATE_UNIT_ADDED)
            .. "; REMOVED=" .. tostring(controller.events.NAME_PLATE_UNIT_REMOVED))
    elseif text == "bestiary" or text == "glossario" then controller.bestiary.frame:Show()
    elseif text == "" then
        controller.bestiary.frame:Hide()
        controller.nearby.frame:Show()
    else message("/qolly lootdex [nearby | reset | status]") end
    refresh()
end
-- Qolly: o Qolly abre por aqui (/qolly lootdex). Os comandos do LootDex só entram se o
-- LootDex original não estiver instalado junto, para um não tomar o do outro.
QollyLootDex_Command = command
-- Qolly: o Qolly anotou um saque novo; a lista de drops aberta se refaz.
function QollyLootDex_Changed()
    local catalog = controller.bestiary and controller.bestiary.catalog
    if catalog and catalog.invalidate then catalog.invalidate() end
    local bestiary = controller.bestiary
    if ready and bestiary and bestiary.frame:IsShown() and bestiary.rebuild then bestiary.rebuild() end
end
if not SlashCmdList.LOOTDEX then
    SLASH_QOLLYLOOTDEX1 = "/ld"
    SLASH_QOLLYLOOTDEX2 = "/lootdex"
    SlashCmdList.QOLLYLOOTDEX = command
    SLASH_QOLLYLOOTDEXGLOSSARIO1 = "/ldglossario"
    SlashCmdList.QOLLYLOOTDEXGLOSSARIO = function() command("glossario") end
end

eventFrame:SetScript("OnEvent", function(_, event, value)
    if event == "ADDON_LOADED" then
        if adapter.readable(value) and value == addonName then initialize() end
    elseif event == "PLAYER_LOGIN" then initialize()
    elseif event == "PLAYER_LEAVING_WORLD" or event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        model.clear()
        refresh()
    elseif controller.events.NAME_PLATE_UNIT_ADDED and controller.events.NAME_PLATE_UNIT_REMOVED then
        local token = adapter.token(value)
        if not token then return end
        if event == "NAME_PLATE_UNIT_REMOVED" then model.remove(token)
        elseif event == "NAME_PLATE_UNIT_ADDED" then model.add(token, adapter.observe(token)) end
        refresh()
    end
end)
for _, event in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_LEAVING_WORLD", "PLAYER_ENTERING_WORLD",
    "ZONE_CHANGED_NEW_AREA", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED" }) do
    controller.events[event] = pcall(eventFrame.RegisterEvent, eventFrame, event)
end
