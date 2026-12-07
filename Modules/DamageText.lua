-- Números de dano ao lado da placa: o dano no mob aparece perto da placa de nome dele,
-- subindo e sumindo, em vez de em cima da placa, onde os números do jogo ficam escondidos
-- atrás da barra. Normal e crítico têm posição, tamanho e subida próprios, escolhidos na
-- prévia das opções (arrastando). Crítico pode vir com um "pulo" e uma tremida. Os números
-- do jogo podem ser escondidos (CVar, devolvida ao desligar).
-- A fonte é a dos números de dano do jogo (DAMAGE_TEXT_FONT), a mesma que o FontMagic troca.
local _, Qolly = ...

local DamageText = {}
Qolly.DamageText = DamageText

local db
-- Posições: o centro do número em relação à borda direita da placa (x) e ao meio dela (y).
local DEFAULTS = {
    enabled = true, hideBlizzard = true, pet = true, spread = true, shake = true,
    duration = 1.1,
    normalX = 36, normalY = 0, normalSize = 22, normalRise = 40,
    critX = 56, critY = 16, critSize = 30, critRise = 30,
}

-- CVars dos números do jogo: dano seu, do pet e dos efeitos periódicos no alvo. Clients
-- novos usam o nome com "_v2"; vale o que existir.
local BLIZZARD_CVARS = {
    "floatingCombatTextCombatDamage",
    "floatingCombatTextCombatLogPeriodicSpells",
    "floatingCombatTextPetMeleeDamage",
    "floatingCombatTextPetSpellDamage",
}

local SCHOOL_COLORS = {
    [1] = { 1, 1, 1 },          -- físico
    [2] = { 1, 0.9, 0.5 },      -- sagrado
    [4] = { 1, 0.55, 0.1 },     -- fogo
    [8] = { 0.4, 1, 0.3 },      -- natureza
    [16] = { 0.5, 0.9, 1 },     -- gelo
    [32] = { 0.8, 0.5, 1 },     -- sombra
    [64] = { 1, 0.55, 1 },      -- arcano
}
local OTHER_COLOR = { 1, 0.85, 0.3 }

local CRIT_EXTRA = 0.4
local SLOTS = { 0, -14, 14, -28, 28 }
local MAX_TEXTS = 40

local function Plain(value)
    if value == nil or Qolly.IsSecret(value) then
        return nil
    end
    return value
end

local function Value(key)
    if db and db[key] ~= nil then
        return db[key]
    end
    return DEFAULTS[key]
end

-- Placas abertas: GUID do mob -> token "nameplateN".
local plateByGuid = {}

local function Font()
    return DAMAGE_TEXT_FONT or STANDARD_TEXT_FONT
end

local function Short(amount)
    if amount >= 100000 then
        return ("%dk"):format(amount / 1000)
    elseif amount >= 10000 then
        return (("%.1fk"):format(amount / 1000):gsub("%.", ","))
    end
    return tostring(amount)
end

-- Aparência de um número (normal ou crítico) numa fonte.
local function Style(label, crit, school, fromPet)
    local kind = crit and "crit" or "normal"
    local size = Value(kind .. "Size")
    if fromPet then
        size = size * 0.75
    end
    label:SetFont(Font(), size, crit and "THICKOUTLINE" or "OUTLINE")
    local color = SCHOOL_COLORS[school] or OTHER_COLOR
    local dim = fromPet and 0.8 or 1
    label:SetTextColor(color[1] * dim, color[2] * dim, color[3] * dim)
    if crit then
        label:SetShadowColor(1, 0.45, 0, 0.9)
        label:SetShadowOffset(2, -2)
    else
        label:SetShadowColor(0, 0, 0, 0)
        label:SetShadowOffset(0, 0)
    end
end

-- Textos ---------------------------------------------------------------------------------

local pool, active = {}, {}
local slotByPlate = setmetatable({}, { __mode = "k" })

local function Release(text)
    text:Hide()
    text:ClearAllPoints()
    text.plate = nil
    for index, other in ipairs(active) do
        if other == text then
            table.remove(active, index)
            break
        end
    end
    pool[#pool + 1] = text
end

local function OnUpdate(text, elapsed)
    text.age = text.age + elapsed
    local progress = text.age / text.duration
    if progress >= 1 or not (text.plate and text.plate:IsVisible()) then
        Release(text)
        return
    end
    local x, y = text.x, text.y + text.rise * progress
    if text.shake then
        -- Pulo: começa grande e encolhe; tremida nos primeiros instantes.
        local pop = math.max(0, 1 - text.age / 0.15)
        text:SetScale(1 + 0.8 * pop)
        if text.age < 0.25 then
            x = x + math.sin(text.age * 90) * 3
        end
    end
    local scale = text:GetScale()
    text:ClearAllPoints()
    text:SetPoint("CENTER", text.plate, "RIGHT", x / scale, y / scale)
    text:SetAlpha(progress < 0.6 and 1 or (1 - (progress - 0.6) / 0.4))
end

-- holder: a prévia das opções; sem ele o número vai para a tela (UIParent).
local function Acquire(holder)
    local text = table.remove(pool)
    if not text then
        text = CreateFrame("Frame", nil, UIParent)
        text:SetSize(1, 1)
        text.label = text:CreateFontString(nil, "OVERLAY")
        text.label:SetPoint("CENTER")
        text:SetScript("OnUpdate", OnUpdate)
    end
    if #active >= MAX_TEXTS then
        Release(active[1])
    end
    if holder then
        text:SetParent(holder)
        text:SetFrameStrata(holder:GetFrameStrata())
        text:SetFrameLevel(holder:GetFrameLevel() + 20)
    else
        text:SetParent(UIParent)
        text:SetFrameStrata("HIGH")
    end
    active[#active + 1] = text
    return text
end

local function Show(plate, amount, school, crit, fromPet, holder)
    local text = Acquire(holder)
    Style(text.label, crit, school, fromPet)
    if Qolly.IsSecret(amount) then
        pcall(text.label.SetText, text.label, amount)
    else
        text.label:SetText(Short(amount) .. (crit and "!" or ""))
    end
    local kind = crit and "crit" or "normal"
    local offset = 0
    if Value("spread") then
        -- Cada número novo da mesma placa nasce numa altura diferente, para não empilhar.
        local slot = ((slotByPlate[plate] or 0) % #SLOTS) + 1
        slotByPlate[plate] = slot
        offset = SLOTS[slot]
    end
    text.plate = plate
    text.shake = crit and Value("shake")
    text.age = 0
    text.duration = Value("duration") + (crit and CRIT_EXTRA or 0)
    text.x = Value(kind .. "X")
    text.y = Value(kind .. "Y") + offset
    text.rise = Value(kind .. "Rise")
    text:SetScale(1)
    text:SetAlpha(1)
    text:Show()
    OnUpdate(text, 0)
end

-- A referência é a barra de vida que aparece: o quadro da placa é bem mais largo que ela,
-- e o Plater esconde a barra do jogo e desenha a dele (plate.unitFrame, minúsculo).
local function Anchor(plate)
    local plater = plate.unitFrame
    if plater and plater.healthBar and plater.healthBar:IsVisible() then
        return plater.healthBar
    end
    local frame = plate.UnitFrame
    local bar = frame and (frame.healthBar or (frame.HealthBarsContainer and frame.HealthBarsContainer.healthBar))
    if bar and bar:IsVisible() then
        return bar
    end
    return plate
end

-- Largura da barra da placa de verdade (em unidades da tela), para a prévia ter o mesmo
-- tamanho.
local function Measure(plate)
    local bar = Anchor(plate)
    local width = bar:GetWidth()
    local scale, screen = bar:GetEffectiveScale(), UIParent:GetEffectiveScale()
    if db and width and width > 20 and scale and screen and screen > 0 then
        db.barWidth = math.floor(width * scale / screen + 0.5)
    end
end

local measured = false

local function ShowOn(token, amount, school, crit, fromPet)
    local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit(token)
    if plate then
        -- Mede no primeiro número: na hora em que a placa abre, a barra do Plater pode
        -- ainda não estar pronta.
        if not measured then
            measured = pcall(Measure, plate)
        end
        Show(Anchor(plate), amount, school, crit, fromPet)
    end
end

-- Log de combate -------------------------------------------------------------------------

local function OnCombatLog()
    local _, event, _, sourceGUID, _, _, _, destGUID = CombatLogGetCurrentEventInfo()
    sourceGUID, destGUID = Plain(sourceGUID), Plain(destGUID)
    if not (sourceGUID and destGUID) then
        return
    end
    local fromPet = false
    if sourceGUID ~= UnitGUID("player") then
        if not (db.pet and sourceGUID == UnitGUID("pet")) then
            return
        end
        fromPet = true
    end
    local amount, school, crit
    if event == "SWING_DAMAGE" then
        local _, _, _, _, _, _, _, _, _, _, _, a, _, s, _, _, _, c = CombatLogGetCurrentEventInfo()
        amount, school, crit = a, s, c
    elseif event == "SPELL_DAMAGE" or event == "RANGE_DAMAGE" or event == "SPELL_PERIODIC_DAMAGE" then
        local _, _, _, _, _, _, _, _, _, _, _, _, _, s, a, _, _, _, _, _, c = CombatLogGetCurrentEventInfo()
        amount, school, crit = a, s, c
    else
        return
    end
    local token = plateByGuid[destGUID]
    if not token or amount == nil then
        return
    end
    ShowOn(token, amount, Plain(school), Plain(crit) == true, fromPet)
end

-- Sem o log de combate (o Forever não deixa addon ler): UNIT_COMBAT, o "levou dano" que o
-- jogo manda para o alvo e as placas. Não diz quem bateu: todo dano no mob aparece (sozinho,
-- é o seu e o do pet). O mesmo golpe pode vir pelo "target" e pela placa: só um aparece.
local useLog = false
local lastPlate, lastAmount, lastAt
local plateEvents = false   -- as placas recebem o evento: o do "target" fica de fora
local ApplyBlizzard

local function OnUnitCombat(unit, action, descriptor, amount, school)
    unit, action = Plain(unit), Plain(action)
    if action ~= "WOUND" or not unit or amount == nil then
        return
    end
    local token
    if unit == "target" then
        if plateEvents then
            return
        end
        local guid = Plain(UnitGUID("target"))
        token = guid and plateByGuid[guid]
    elseif unit:find("^nameplate") then
        plateEvents = true
        token = unit
    end
    if not token then
        return
    end
    local plain = Plain(amount)
    if plain and plain <= 0 then
        return
    end
    local now = GetTime()
    if lastPlate == token and lastAt == now and plain ~= nil and lastAmount == plain then
        return
    end
    lastPlate, lastAmount, lastAt = token, plain, now
    ShowOn(token, amount, Plain(school), Plain(descriptor) == "CRITICAL", false)
    -- Já mostrou um número: daqui em diante (também nos próximos logins) os do jogo somem.
    if not db.confirmed then
        db.confirmed = true
        ApplyBlizzard()
    end
end

local working = false
local log = CreateFrame("Frame")
if CombatLogGetCurrentEventInfo and pcall(log.RegisterEvent, log, "COMBAT_LOG_EVENT_UNFILTERED") then
    working, useLog = true, true
    log:SetScript("OnEvent", function()
        if db and db.enabled then
            Qolly.Safe("números de dano", OnCombatLog)
        end
    end)
elseif pcall(log.RegisterEvent, log, "UNIT_COMBAT") then
    working = true
    log:SetScript("OnEvent", function(_, _, ...)
        if db and db.enabled then
            Qolly.Safe("números de dano", OnUnitCombat, ...)
        end
    end)
    Qolly.Log("Números de dano: sem log de combate, pelo UNIT_COMBAT.")
else
    Qolly.Log("Números de dano: sem log de combate nem UNIT_COMBAT; os números do jogo continuam.")
end

function DamageText.UsesLog()
    return useLog
end

local plates = CreateFrame("Frame")
plates:RegisterEvent("NAME_PLATE_UNIT_ADDED")
plates:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
plates:SetScript("OnEvent", function(_, event, token)
    token = Plain(token)
    if not token then
        return
    end
    for guid, other in pairs(plateByGuid) do
        if other == token then
            plateByGuid[guid] = nil
        end
    end
    if event == "NAME_PLATE_UNIT_ADDED" then
        local guid = Plain(UnitGUID(token))
        if guid then
            plateByGuid[guid] = token
        end
        local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit(token)
        if plate then
            slotByPlate[Anchor(plate)] = nil
        end
    end
end)

-- Números do jogo ------------------------------------------------------------------------
-- Escondidos só quando os do Qolly funcionam; o valor original fica no banco e volta ao
-- desligar. Em combate o jogo não deixa mudar: fica para quando o combate acabar.

local cvarsPending = false
local warned = false

function ApplyBlizzard()
    if not (db and C_CVar) then
        return
    end
    if InCombatLockdown() then
        cvarsPending = true
        return
    end
    cvarsPending = false
    local hide = working and (useLog or db.confirmed) and db.enabled and db.hideBlizzard
    local found = false
    for _, base in ipairs(BLIZZARD_CVARS) do
        for _, name in ipairs({ base, base .. "_v2" }) do
            local current = C_CVar.GetCVar(name)
            if current ~= nil then
                found = true
                if hide then
                    if db.saved[name] == nil then
                        db.saved[name] = current
                    end
                    pcall(C_CVar.SetCVar, name, "0")
                elseif db.saved[name] ~= nil then
                    pcall(C_CVar.SetCVar, name, db.saved[name])
                    db.saved[name] = nil
                end
            end
        end
    end
    if hide and not found and not warned then
        warned = true
        Qolly.Log("Números de dano: nenhuma CVar dos números do jogo encontrada; eles continuam.")
    end
end

local afterCombat = CreateFrame("Frame")
afterCombat:RegisterEvent("PLAYER_REGEN_ENABLED")
afterCombat:SetScript("OnEvent", function()
    if cvarsPending then
        Qolly.Safe("números do jogo", ApplyBlizzard)
    end
end)

-- Prévia ---------------------------------------------------------------------------------
-- Uma placa de mentira com os números passando sem parar. O número normal e o crítico
-- parados (meio apagados) são as alças: arraste para mudar onde eles nascem.

local previews = {}

local function RefreshPreviews()
    for _, preview in ipairs(previews) do
        if preview:IsVisible() then
            preview:Refresh()
        end
    end
end

function DamageText.Get(key)
    return Value(key) ~= false
end

function DamageText.Set(key, on)
    db[key] = on
    ApplyBlizzard()
    RefreshPreviews()
end

function DamageText.GetValue(key)
    return Value(key)
end

function DamageText.SetValue(key, value)
    db[key] = value
    RefreshPreviews()
end

function DamageText.Reset()
    for key, value in pairs(DEFAULTS) do
        if type(value) == "number" then
            db[key] = value
        end
    end
    db.spread, db.shake = DEFAULTS.spread, DEFAULTS.shake
    RefreshPreviews()
    Qolly.Print("Números de dano: posições e tamanhos voltaram ao padrão.")
end

function DamageText.Works()
    return working
end

local SAMPLE_SCHOOLS = { 32, 4, 1, 16, 8 }
local LIMIT_X, LIMIT_Y = 320, 220

local function Handle(preview, plate, kind)
    local crit = kind == "crit"
    local handle = CreateFrame("Button", nil, preview)
    handle:SetFrameLevel(preview:GetFrameLevel() + 30)
    handle.label = handle:CreateFontString(nil, "OVERLAY")
    handle.label:SetPoint("CENTER")
    handle.tag = handle:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    handle.tag:SetPoint("TOP", handle, "BOTTOM", 0, 0)
    handle.tag:SetText(crit and "crítico" or "normal")

    function handle:Place()
        -- Fonte antes do texto: SetText sem fonte definida dá erro.
        Style(self.label, crit, crit and 4 or 1)
        self.label:SetText(crit and "2.468!" or "1.234")
        self:SetSize(self.label:GetStringWidth() + 8, self.label:GetStringHeight() + 4)
        self:ClearAllPoints()
        self:SetPoint("CENTER", plate, "RIGHT", Value(kind .. "X"), Value(kind .. "Y"))
        self:SetAlpha(self.dragging and 1 or 0.45)
    end

    local function Cursor()
        local x, y = GetCursorPosition()
        local scale = handle:GetEffectiveScale()
        return x / scale, y / scale
    end
    handle:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then
            return
        end
        self.dragging = true
        self.fromX, self.fromY = Cursor()
        self.startX, self.startY = Value(kind .. "X"), Value(kind .. "Y")
        self:Place()
    end)
    handle:SetScript("OnMouseUp", function(self)
        self.dragging = false
        self:Place()
    end)
    handle:SetScript("OnUpdate", function(self)
        if not self.dragging then
            return
        end
        if not IsMouseButtonDown("LeftButton") then
            self.dragging = false
            self:Place()
            return
        end
        local x, y = Cursor()
        x = math.floor(math.max(-LIMIT_X, math.min(LIMIT_X, self.startX + x - self.fromX)) + 0.5)
        y = math.floor(math.max(-LIMIT_Y, math.min(LIMIT_Y, self.startY + y - self.fromY)) + 0.5)
        db[kind .. "X"], db[kind .. "Y"] = x, y
        self:Place()
    end)
    handle:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(Qolly.TAG .. "Número " .. (crit and "crítico" or "normal"))
        GameTooltip:AddLine("Arraste para mudar onde ele aparece, em relação à placa.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    handle:SetScript("OnLeave", GameTooltip_Hide)
    return handle
end

function DamageText.Preview(parent)
    local preview = CreateFrame("Frame", nil, parent)
    preview:SetSize(420, 260)
    if preview.SetClipsChildren then
        preview:SetClipsChildren(true)
    end
    local back = preview:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0.12, 0.14, 0.1, 0.9)
    local caption = preview:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    caption:SetPoint("TOPLEFT", 6, -4)
    caption:SetText("Prévia: arraste os números apagados para posicionar")

    -- A placa: do tamanho da barra de verdade (a última vista), à esquerda do centro, e o
    -- bicho embaixo dela (a placa fica em cima da cabeça dele).
    local plate = CreateFrame("Frame", nil, preview)
    plate:SetPoint("TOP", preview, "TOP", -110, -40)
    local body = preview:CreateTexture(nil, "BORDER")
    body:SetSize(150, 170)
    body:SetPoint("TOP", plate, "BOTTOM", 0, -6)
    body:SetTexture("Interface/CHARACTERFRAME/TempPortraitAlphaMask")
    body:SetVertexColor(0.35, 0.3, 0.45, 0.55)
    local bodyLabel = preview:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    bodyLabel:SetPoint("CENTER", body, "CENTER", 0, 0)
    bodyLabel:SetText("o bicho")
    local fill = plate:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT")
    fill:SetPoint("BOTTOMLEFT")
    fill:SetColorTexture(0.85, 0.1, 0.1, 1)
    local plateBack = plate:CreateTexture(nil, "BACKGROUND")
    plateBack:SetPoint("TOPLEFT", -1, 1)
    plateBack:SetPoint("BOTTOMRIGHT", 1, -1)
    plateBack:SetColorTexture(0, 0, 0, 0.85)
    local name = plate:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    name:SetPoint("BOTTOM", plate, "TOP", 0, 3)
    name:SetText("Boneco de Treino")

    local handles = { Handle(preview, plate, "normal"), Handle(preview, plate, "crit") }

    function preview:Refresh()
        local width = math.max(80, math.min(320, Value("barWidth") or 140))
        plate:SetSize(width, 14)
        fill:SetWidth(width * 0.62)
        for _, handle in ipairs(handles) do
            handle:Place()
        end
    end

    -- Um número a cada pouco, um crítico a cada três.
    local wait, count = 0, 0
    preview:SetScript("OnUpdate", function(_, elapsed)
        wait = wait - elapsed
        if wait > 0 or not db then
            return
        end
        wait = 0.55
        count = count + 1
        local crit = count % 3 == 0
        local amount = math.random(140, 330) * (crit and 2 or 1)
        Show(plate, amount, SAMPLE_SCHOOLS[count % #SAMPLE_SCHOOLS + 1], crit, false, preview)
    end)
    preview:SetScript("OnShow", preview.Refresh)

    previews[#previews + 1] = preview
    preview:Refresh()
    return preview
end

Qolly.RegisterModule("dano", {
    help = "- números de dano ao lado da placa do mob (ajustes em /qolly config, Números de dano)",
    init = function(moduleDB)
        db = moduleDB
        -- Versão antiga: um tamanho só.
        if db.size and not db.normalSize then
            db.normalSize = db.size
            db.critSize = math.floor(db.size * 1.35 + 0.5)
        end
        db.size = nil
        for key, value in pairs(DEFAULTS) do
            if db[key] == nil then
                db[key] = value
            end
        end
        db.saved = db.saved or {}
        ApplyBlizzard()
    end,
    command = function()
        DamageText.Set("enabled", not db.enabled)
        Qolly.Print("Números de dano: " .. (db.enabled and "ligados" or "desligados") .. ".")
    end,
})
