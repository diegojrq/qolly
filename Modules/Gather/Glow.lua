-- Brilho na erva: quando você chega perto de uma erva (ou minério, se ligado), um brilho
-- pulsante na cor da sua perícia aparece em cima dela, com o nome e o nível pedido.
--
-- Addon não desenha no mundo. O truque é o alvo de interação do jogo: com as CVars de
-- "soft target" ligadas, o objeto interagível mais perto vira a unidade "softinteract"
-- e ganha uma placa de nome; o Qolly prende o brilho nessa placa. O objeto é reconhecido
-- pelo ID no GUID, contra o banco de nós (Data.lua), ou pelo nome.
local _, Qolly = ...

local Gather = Qolly.Gather

-- Valores enquanto o brilho está ligado. Os originais ficam no banco e voltam ao desligar
-- (ou no próximo login, se o jogo fechar no meio).
local CVARS = {
    SoftTargetInteract = "3",
    SoftTargetInteractRange = "25",
    SoftTargetInteractArc = "2",
    SoftTargetInteractOnlyInRange = "0",
    SoftTargetIconGameObject = "1",
    SoftTargetNameplateInteract = "1",
}

local GUID_OBJECT = "^GameObject%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"
local SIZE = 64

local function Plain(value)
    if value == nil or Qolly.IsSecret(value) then
        return nil
    end
    return value
end

local function DB()
    return Gather.db
end

local function Wanted(kind)
    local db = DB()
    if kind == "herb" then
        return db.glow ~= false
    elseif kind == "ore" then
        return db.glowOre == true
    end
    return false
end

local function AnyOn()
    return Wanted("herb") or Wanted("ore")
end

-- CVars -----------------------------------------------------------------------------

local pendingCVars = false

local function ApplyCVars()
    if InCombatLockdown() then
        pendingCVars = true
        return
    end
    pendingCVars = false
    local db = DB()
    db.glowSaved = db.glowSaved or {}
    local on = AnyOn()
    for name, value in pairs(CVARS) do
        local current = C_CVar.GetCVar(name)
        if current ~= nil then
            if on then
                if db.glowSaved[name] == nil then
                    db.glowSaved[name] = current
                end
                if current ~= value then
                    C_CVar.SetCVar(name, value)
                end
            elseif db.glowSaved[name] ~= nil then
                C_CVar.SetCVar(name, db.glowSaved[name])
                db.glowSaved[name] = nil
            end
        end
    end
end

-- Reconhecer o objeto ---------------------------------------------------------------

local byName

local function InfoByName(name)
    if not byName then
        byName = {}
        for _, info in pairs(Qolly.GatherData or {}) do
            byName[info.name] = info
        end
    end
    return byName[name]
end

-- Entrada do banco do objeto de interação atual, se for erva/minério.
local function Target()
    if not UnitExists("softinteract") then
        return nil
    end
    local guid = Plain(UnitGUID("softinteract"))
    local objectID = guid and tonumber(guid:match(GUID_OBJECT))
    local info = objectID and Qolly.GatherData and Qolly.GatherData[objectID]
    if not info then
        local name = Plain(UnitName("softinteract"))
        info = name and InfoByName(name)
    end
    return info
end

-- Cor da perícia: vermelho (não coleta), laranja, amarelo, verde, cinza.
local function SkillColor(skill, levels)
    if not skill or skill < levels[1] then
        return 1, 0.15, 0.15
    elseif not levels[2] then
        return 1, 1, 1
    elseif skill < levels[2] then
        return 1, 0.5, 0.25
    elseif skill < levels[3] then
        return 1, 1, 0
    elseif skill < levels[4] then
        return 0.25, 0.85, 0.25
    end
    return 0.6, 0.6, 0.6
end

-- O brilho --------------------------------------------------------------------------

local glow

local function CreateGlow()
    glow = CreateFrame("Frame", "QollyHerbGlow", UIParent)
    glow:SetSize(SIZE, SIZE)
    glow:SetFrameStrata("BACKGROUND")
    glow:EnableMouse(false)

    glow.halo = glow:CreateTexture(nil, "BACKGROUND")
    glow.halo:SetTexture("Interface/GLUES/Models/UI_Draenei/GenericGlow64")
    glow.halo:SetBlendMode("ADD")
    glow.halo:SetPoint("CENTER")
    glow.halo:SetSize(SIZE * 1.6, SIZE * 1.6)

    glow.star = glow:CreateTexture(nil, "ARTWORK")
    glow.star:SetTexture("Interface/Cooldown/star4")
    glow.star:SetBlendMode("ADD")
    glow.star:SetPoint("CENTER")
    glow.star:SetSize(SIZE, SIZE)

    glow.ring = glow:CreateTexture(nil, "OVERLAY")
    glow.ring:SetTexture("Interface/Minimap/Ping/ping5")
    glow.ring:SetBlendMode("ADD")
    glow.ring:SetPoint("CENTER")
    glow.ring:SetSize(SIZE, SIZE)

    glow.text = glow:CreateFontString(nil, "OVERLAY")
    glow.text:SetFont(STANDARD_TEXT_FONT, 12, "OUTLINE")
    glow.text:SetPoint("TOP", glow, "BOTTOM", 0, 4)

    -- Estrela girando e pulsando; anel abrindo e sumindo.
    local spin = glow.star:CreateAnimationGroup()
    spin:SetLooping("REPEAT")
    local rotate = spin:CreateAnimation("Rotation")
    rotate:SetDegrees(-360)
    rotate:SetDuration(6)
    spin:Play()

    local pulse = glow:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.45)
    fade:SetDuration(0.8)
    fade:SetSmoothing("IN_OUT")
    pulse:Play()

    local wave = glow.ring:CreateAnimationGroup()
    wave:SetLooping("REPEAT")
    local grow = wave:CreateAnimation("Scale")
    grow:SetScaleFrom(0.4, 0.4)
    grow:SetScaleTo(1.8, 1.8)
    grow:SetDuration(1.4)
    local vanish = wave:CreateAnimation("Alpha")
    vanish:SetFromAlpha(1)
    vanish:SetToAlpha(0)
    vanish:SetDuration(1.4)
    wave:Play()

    glow:Hide()
end

-- Placa do objeto, quando o jogo já criou.
local function Plate()
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, "softinteract")
    if ok and plate then
        return plate
    end
end

local function Update()
    if not glow then
        CreateGlow()
    end
    local db = DB()
    if not db or not AnyOn() then
        glow:Hide()
        return
    end
    local info = Target()
    if not info or not Wanted(info.kind) then
        glow:Hide()
        return
    end
    local skill = Gather.Skill(info.kind)
    -- Sem a profissão, nada brilha.
    if not skill then
        glow:Hide()
        return
    end
    local r, g, b = SkillColor(skill, info.levels)
    glow.halo:SetVertexColor(r, g, b, 0.9)
    glow.star:SetVertexColor(r, g, b, 1)
    glow.ring:SetVertexColor(r, g, b, 1)
    glow.text:SetTextColor(r, g, b)
    local need = info.levels[1] or 1
    glow.text:SetText(skill < need and ("%s  (precisa %d)"):format(info.name, need) or info.name)

    glow:ClearAllPoints()
    local plate = Plate()
    if plate then
        glow:SetPoint("BOTTOM", plate, "CENTER", 0, -6)
    else
        -- Sem placa (outra configuração ou addon de placas mexeu): no meio da tela.
        glow:SetPoint("CENTER", UIParent, "CENTER", 0, 140)
    end
    glow:Show()
end

local function Refresh()
    Qolly.Safe("brilho de coleta", Update)
end

function Gather.RefreshGlow()
    Qolly.Safe("brilho de coleta (cvars)", ApplyCVars)
    Refresh()
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_SOFT_INTERACT_CHANGED")
events:RegisterEvent("NAME_PLATE_UNIT_ADDED")
events:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
events:RegisterEvent("SKILL_LINES_CHANGED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        Gather.RefreshGlow()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingCVars then
            Gather.RefreshGlow()
        end
    elseif event == "PLAYER_SOFT_INTERACT_CHANGED" then
        Refresh()
        -- A placa às vezes chega um instante depois da troca de alvo.
        C_Timer.After(0.1, Refresh)
    else
        Refresh()
    end
end)
