-- Maldições (bruxo): círculo de seleção. Segure a tecla (Teclas > Qolly > "Maldição:
-- círculo", por exemplo Alt+1): abre um círculo com as maldições que você conhece em volta
-- do mouse. Aponte o mouse para uma e solte a tecla: ela é lançada no alvo. Soltar sem
-- sair do meio (o X) cancela.
--
-- Funciona em combate porque abrir, fechar e escolher rodam num trecho seguro do jogo
-- (SecureHandlerWrapScript), que pode mexer no botão de lançar em combate. A escolha é
-- só conta: a direção do mouse a partir do centro, comparada com a direção de cada fatia.
-- O destaque da fatia enquanto você mexe o mouse é só visual (código comum).
--
-- A lista (as maldições que você conhece) só é montada fora de combate.
local _, Qolly = ...

local Curses = {}
Qolly.Curses = Curses

local RADIUS = 78
local ICON = 40
-- Raio do meio (em pixels da tela do UIParent): soltar aqui (o X) cancela.
local DEAD = 36

-- Primeiro posto de cada maldição, na ordem do círculo (começando no topo, sentido
-- horário). Conhecer o posto 1 basta: lançar pelo nome usa o maior posto que você tem.
-- Agonia e Destruição ficam de fora: no Forever são "Ruínas" e não dividem o espaço de
-- maldição com as outras. Elementos e Sombra têm outro ID no Forever; entram pelo
-- grimório (KnownCurses).
local CURSES = {
    1490,  -- Elementos
    17862, -- Sombra
    702,   -- Fraqueza
    704,   -- Imprudência
    1714,  -- Línguas
    18223, -- Exaustão (talento)
}

local db
local header, tracker, display, caster
local slots = {}
local list = {}      -- { {id, name, icon} } das conhecidas, na ordem do círculo
local pending = false

local function Plain(value)
    if value == nil or (Qolly.IsSecret and Qolly.IsSecret(value)) then
        return nil
    end
    return value
end

local function Known(spellID)
    local ok, known = pcall(IsPlayerSpell, spellID)
    if ok and Plain(known) then
        return true
    end
    ok, known = pcall(IsSpellKnown, spellID)
    return ok and Plain(known) == true
end

-- Conhece a maldição em qualquer posto? O grimório pode guardar só o posto mais alto
-- (aí o posto 1 dá "não conhecido"); pelo nome, o jogo acha o posto que você tem.
local function KnownCurse(spellID, name)
    if Known(spellID) then
        return true
    end
    local info = name and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(name)
    local id = info and Plain(info.spellID)
    if id and Known(id) then
        return true
    end
    if name and C_SpellBook and C_SpellBook.FindSpellBookSlotForSpell then
        local ok, slot = pcall(C_SpellBook.FindSpellBookSlotForSpell, name)
        return ok and Plain(slot) ~= nil
    end
    return false
end

-- Magias do grimório (aba do jogador), em ordem: { {name, id} }. Usa a API nova
-- (C_SpellBook) ou a antiga (abas e GetSpellBookItemName), a que o cliente tiver.
local function SpellBook()
    local spells = {}
    local function Add(name, id)
        name, id = Plain(name), Plain(id)
        if name and id then
            spells[#spells + 1] = { name = name, id = id }
        end
    end
    local book = C_SpellBook
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
    if book and book.GetNumSpellBookSkillLines and book.GetSpellBookItemInfo and bank then
        for line = 1, book.GetNumSpellBookSkillLines() do
            local info = book.GetSpellBookSkillLineInfo(line)
            if info and not info.shouldHide then
                for slot = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
                    local item = book.GetSpellBookItemInfo(slot, bank)
                    if item and not item.isPassive then
                        Add(item.name, item.spellID or item.actionID)
                    end
                end
            end
        end
    elseif GetNumSpellTabs and GetSpellTabInfo and GetSpellBookItemName then
        for tab = 1, GetNumSpellTabs() do
            local _, _, offset, count = GetSpellTabInfo(tab)
            for slot = offset + 1, offset + count do
                local name = GetSpellBookItemName(slot, "spell")
                local _, id = GetSpellBookItemInfo(slot, "spell")
                Add(name, id)
            end
        end
    end
    return spells
end

local function FirstWord(text)
    return text and text:match("^(%S+)")
end

-- Maldições que você tem: as da lista (na ordem dela) e, depois, qualquer outra magia
-- do grimório que comece com a mesma palavra ("Maldição", "Curse"), menos a Agonia.
-- Assim entra a maldição de posto ou ID diferente do Classic (a dos Elementos tem um
-- posto a mais no Forever).
local function KnownCurses()
    local book = SpellBook()
    local byName = {}
    for _, spell in ipairs(book) do
        byName[spell.name] = spell.id
    end
    local agony = Plain(C_Spell.GetSpellName(980))
    local found, seen = {}, {}
    -- A palavra vem da Fraqueza, que é maldição em todo cliente ("Maldição", "Curse").
    local word = FirstWord(Plain(C_Spell.GetSpellName(702)))
    for _, id in ipairs(CURSES) do
        local name = Plain(C_Spell.GetSpellName(id))
        if name and not seen[name] and (byName[name] or KnownCurse(id, name)) then
            seen[name] = true
            local spellID = byName[name] or id
            found[#found + 1] = { id = id, name = name, icon = C_Spell.GetSpellTexture(spellID) or C_Spell.GetSpellTexture(id) }
        end
    end
    for _, spell in ipairs(book) do
        if word and not seen[spell.name] and spell.name ~= agony and FirstWord(spell.name) == word then
            seen[spell.name] = true
            found[#found + 1] = { id = spell.id, name = spell.name, icon = C_Spell.GetSpellTexture(spell.id) }
        end
    end
    return found, book
end

local function IsWarlock()
    local _, class = UnitClass("player")
    return class == "WARLOCK"
end

function Curses.IsEnabled()
    return db ~= nil and db.enabled ~= false and IsWarlock()
end

-- Trecho seguro, antes do clique no botão de lançar. Apertar: guarda onde o mouse está,
-- abre o círculo ali (ou no lugar fixo) e não lança. Soltar: fecha, escolhe a fatia pela
-- direção do mouse a partir do centro do círculo e deixa o clique seguir (o botão só age
-- no soltar). `false` cancela o clique.
local PRE_CLICK = ([[
    local display = owner:GetFrameRef("display")
    local tracker = owner:GetFrameRef("tracker")
    local count = owner:GetAttribute("count") or 0
    if down then
        local x, y = tracker:GetMousePosition()
        if not x or count < 1 then
            return false
        end
        -- O centro é o do círculo: no mouse ou no lugar fixo. A escolha mede dali.
        if owner:GetAttribute("fixed") then
            x, y = owner:GetAttribute("fx"), owner:GetAttribute("fy")
        end
        owner:SetAttribute("cx", x)
        owner:SetAttribute("cy", y)
        display:ClearAllPoints()
        display:SetPoint("CENTER", tracker, "BOTTOMLEFT", x * tracker:GetWidth(), y * tracker:GetHeight())
        display:Show()
        return false
    end
    if not display:IsShown() then
        return false
    end
    display:Hide()
    local x, y = tracker:GetMousePosition()
    local cx, cy = owner:GetAttribute("cx"), owner:GetAttribute("cy")
    if not (x and cx) then
        return false
    end
    local dx = (x - cx) * tracker:GetWidth()
    local dy = (y - cy) * tracker:GetHeight()
    local index
    if dx * dx + dy * dy < %d then
        return false -- soltou no X do meio: cancela
    else
        local best
        for i = 1, count do
            local dot = dx * owner:GetAttribute("dx" .. i) + dy * owner:GetAttribute("dy" .. i)
            if not best or dot > best then
                best, index = dot, i
            end
        end
    end
    local spell = index and owner:GetAttribute("curse" .. index)
    if not spell then
        return false
    end
    self:SetAttribute("spell", spell)
]]):format(DEAD * DEAD)

-- Fatia na direção do mouse a partir do centro do círculo (só para o destaque): índice
-- ou nil no meio. Mesma conta do trecho seguro.
local function Hovered()
    local cx, cy = header:GetAttribute("cx"), header:GetAttribute("cy")
    if not cx then
        return nil
    end
    local scale = tracker:GetEffectiveScale()
    local mx, my = GetCursorPosition()
    local dx = mx / scale - cx * tracker:GetWidth()
    local dy = my / scale - cy * tracker:GetHeight()
    if dx * dx + dy * dy < DEAD * DEAD then
        return nil
    end
    local best, index
    for i, slot in ipairs(slots) do
        if slot:IsShown() then
            local dot = dx * slot.dx + dy * slot.dy
            if not best or dot > best then
                best, index = dot, i
            end
        end
    end
    return index
end

local function Highlight()
    if display.moving then
        return
    end
    local hovered = Hovered()
    for i, slot in ipairs(slots) do
        local on = i == hovered
        slot:SetSize(on and ICON + 12 or ICON, on and ICON + 12 or ICON)
        slot.border:SetColorTexture(on and 1 or 0.45, on and 0.82 or 0.2, on and 0 or 0.6, 1)
        slot.icon:SetAlpha(on and 1 or 0.75)
    end
    local curse = hovered and list[hovered]
    -- No meio: o X aceso (soltar cancela). Numa fatia: o nome dela.
    display.cancel:SetShown(not hovered)
    display.label:SetText(curse and curse.name or "")
    display.label:SetTextColor(1, 0.82, 0)
end

local function Slot(index)
    local slot = slots[index]
    if slot then
        return slot
    end
    slot = CreateFrame("Frame", nil, display)
    slot:SetSize(ICON, ICON)
    slot.border = slot:CreateTexture(nil, "BACKGROUND")
    slot.border:SetAllPoints()
    slot.icon = slot:CreateTexture(nil, "ARTWORK")
    slot.icon:SetPoint("TOPLEFT", 2, -2)
    slot.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    slot.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    slots[index] = slot
    return slot
end

local function CreateFrames()
    if header then
        return
    end
    header = CreateFrame("Frame", "QollyCurseHeader", UIParent, "SecureHandlerBaseTemplate")

    -- Tela inteira, só para saber onde está o mouse no trecho seguro.
    tracker = CreateFrame("Frame", nil, UIParent, "SecureFrameTemplate")
    tracker:SetAllPoints(UIParent)
    tracker:EnableMouse(false)

    display = CreateFrame("Frame", "QollyCurseRingDisplay", UIParent, "SecureFrameTemplate")
    display:SetSize(2 * (RADIUS + ICON), 2 * (RADIUS + ICON))
    display:SetFrameStrata("DIALOG")
    display:EnableMouse(false)
    display:Hide()
    -- Discos: cor lisa recortada em círculo.
    local function Disc(layer, size, r, g, b, a)
        local disc = display:CreateTexture(nil, layer)
        disc:SetSize(size, size)
        disc:SetPoint("CENTER")
        disc:SetColorTexture(r, g, b, a)
        local mask = display:CreateMaskTexture()
        mask:SetAllPoints(disc)
        mask:SetTexture("Interface/CharacterFrame/TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        disc:AddMaskTexture(mask)
        return disc
    end
    display.ring = Disc("BACKGROUND", 2 * RADIUS + ICON + 20, 0.12, 0.02, 0.18, 0.6)
    -- O disco escuro é exatamente a área que cancela.
    display.center = Disc("BORDER", 2 * DEAD, 0, 0, 0, 0.55)
    display.label = display:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    display.label:SetPoint("CENTER")
    display.label:SetWidth(2 * RADIUS - ICON)
    display.cancel = display:CreateFontString(nil, "OVERLAY")
    display.cancel:SetFont(STANDARD_TEXT_FONT, 34, "OUTLINE")
    display.cancel:SetPoint("CENTER", 0, 1)
    display.cancel:SetText("X")
    display.cancel:SetTextColor(1, 0.25, 0.25)
    display:SetScript("OnUpdate", Highlight)

    caster = CreateFrame("Button", "QollyCurseRing", UIParent, "SecureActionButtonTemplate")
    caster:SetSize(1, 1)
    caster:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -10, 10)
    caster:EnableMouse(false)
    caster:RegisterForClicks("AnyDown", "AnyUp")
    -- Lança no soltar (o apertar só abre o círculo), qualquer que seja a opção do jogo.
    caster:SetAttribute("useOnKeyDown", false)
    caster:SetAttribute("type", "spell")
    caster:SetAttribute("unit", "target")

    header:SetFrameRef("display", display)
    header:SetFrameRef("tracker", tracker)
    SecureHandlerWrapScript(caster, "OnClick", header, PRE_CLICK)
end

-- Monta as fatias nos atributos (só fora de combate).
local function Build()
    if InCombatLockdown() then
        pending = true
        return
    end
    pending = false
    if not Curses.IsEnabled() then
        if header then
            header:SetAttribute("count", 0)
            display:Hide()
        end
        return
    end
    CreateFrames()
    list = KnownCurses()
    local count = #list
    for index = 1, math.max(#slots, count) do
        local curse = list[index]
        local slot = Slot(index)
        if curse then
            -- Do topo, em sentido horário.
            local angle = (index - 1) * 2 * math.pi / count
            local dx, dy = math.sin(angle), math.cos(angle)
            slot.dx, slot.dy = dx, dy
            slot:ClearAllPoints()
            slot:SetPoint("CENTER", display, "CENTER", dx * RADIUS, dy * RADIUS)
            slot.icon:SetTexture(curse.icon)
            slot:Show()
            header:SetAttribute("curse" .. index, curse.name)
            header:SetAttribute("dx" .. index, dx)
            header:SetAttribute("dy" .. index, dy)
        else
            slot:Hide()
            header:SetAttribute("curse" .. index, nil)
        end
    end
    header:SetAttribute("count", count)
    header:SetAttribute("fixed", db.atMouse == false and db.fixed ~= nil)
    header:SetAttribute("fx", db.fixed and db.fixed[1] or 0.5)
    header:SetAttribute("fy", db.fixed and db.fixed[2] or 0.5)
end

function Curses.GetOption(key)
    return db ~= nil and db[key] ~= false
end

function Curses.SetOption(key, on)
    db[key] = on and true or false
    if InCombatLockdown() then
        pending = true
        return
    end
    Build()
end

-- Posicionar: o círculo aparece parado na tela para arrastar; clique direito (ou entrar
-- em combate) termina e guarda o lugar. Liga "lugar fixo".
local function StopMoving()
    if not (display and display.moving) or InCombatLockdown() then
        return
    end
    display.moving = false
    display:StopMovingOrSizing()
    local x, y = display:GetCenter()
    local width, height = UIParent:GetSize()
    if x and width > 0 and height > 0 then
        db.fixed = { x / width, y / height }
        db.atMouse = false
    end
    display:EnableMouse(false)
    display:SetMovable(false)
    display:Hide()
    Build()
    Qolly.Print("Maldições: o círculo abre sempre nesse lugar. Para voltar ao mouse, ligue \"Abrir no mouse\" nas opções.")
end

function Curses.StartMoving()
    if InCombatLockdown() then
        Qolly.Print("Maldições: posicione fora de combate.")
        return
    end
    if not Curses.IsEnabled() then
        Qolly.Print("Maldições: ligue o círculo primeiro.")
        return
    end
    Build()
    display.moving = true
    display:ClearAllPoints()
    local fixed = db.fixed or { 0.5, 0.5 }
    local width, height = UIParent:GetSize()
    display:SetPoint("CENTER", UIParent, "BOTTOMLEFT", fixed[1] * width, fixed[2] * height)
    display:SetMovable(true)
    if display.SetDontSavePosition then
        display:SetDontSavePosition(true)
    end
    display:SetClampedToScreen(true)
    display:EnableMouse(true)
    display:RegisterForDrag("LeftButton")
    display:SetScript("OnDragStart", display.StartMoving)
    display:SetScript("OnDragStop", display.StopMovingOrSizing)
    display:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            StopMoving()
        end
    end)
    for _, slot in ipairs(slots) do
        slot:SetSize(ICON, ICON)
        slot.icon:SetAlpha(1)
    end
    display.label:SetText("arraste\nclique direito: pronto")
    display.label:SetTextColor(1, 0.82, 0)
    display.cancel:Hide()
    display:Show()
end

-- Botão "Posicionar" no painel de opções.
function Curses.MoveButton(parent)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(300, 26)
    local button = CreateFrame("Button", nil, holder, "UIPanelButtonTemplate")
    button:SetSize(170, 24)
    button:SetPoint("LEFT")
    button:SetText("Posicionar o círculo")
    button:SetScript("OnClick", function()
        Curses.StartMoving()
    end)
    return holder
end

function Curses.SetEnabled(on)
    db.enabled = on and true or false
    if InCombatLockdown() then
        pending = true
        Qolly.Print("Maldições: muda quando o combate acabar.")
        return
    end
    Build()
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("SPELLS_CHANGED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:SetScript("OnEvent", function(_, event)
    if not db then
        return
    end
    if event == "PLAYER_REGEN_DISABLED" then
        -- Combate começando no meio do posicionar: termina antes de travar.
        Qolly.Safe("maldições", StopMoving)
        return
    end
    if event == "PLAYER_REGEN_ENABLED" and not pending then
        return
    end
    Qolly.Safe("maldições", Build)
end)

_G["BINDING_NAME_CLICK QollyCurseRing:LeftButton"] = "Maldição: círculo (segure, aponte, solte)"

Qolly.RegisterModule("maldicao", {
    help = "- círculo das maldições do bruxo (segure a tecla de Teclas > Qolly, aponte, solte); 'lista' mostra quais entram",
    init = function(saved)
        db = saved
    end,
    command = function(argument)
        if argument == "lista" then
            local found, book = KnownCurses()
            local word = FirstWord(Plain(C_Spell.GetSpellName(702)))
            Qolly.Print(("Grimório lido: %d magias. Procurando \"%s ...\"."):format(#book, word or "?"))
            for _, spell in ipairs(book) do
                if word and FirstWord(spell.name) == word then
                    Qolly.Print(("Grimório: %s (%d)"):format(spell.name, spell.id))
                end
            end
            local names = {}
            for _, curse in ipairs(found) do
                names[#names + 1] = curse.name
            end
            Qolly.Print(("No círculo (%d): %s"):format(#found, table.concat(names, ", ")))
            return
        end
        if not IsWarlock() then
            Qolly.Print("Maldições: só para bruxo.")
            return
        end
        Curses.SetEnabled(not Curses.IsEnabled())
        Qolly.Print("Maldições: " .. (Curses.IsEnabled() and "ligado" or "desligado") .. ".")
    end,
})
