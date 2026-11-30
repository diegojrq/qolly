-- Recargas: receitas com tempo de recarga (Transmutar: Arcanita, Tecido-lunar...).
-- Guarda por personagem quando cada uma fica pronta e avisa no chat quando libera,
-- inclusive as de outro personagem seu. As transmutações dividem uma recarga só: a
-- lista mostra o grupo uma vez, com o nome da que você fez.
-- db.chars[personagem][spellID] = { n = nome, ready = hora em que libera (0 = pronta),
-- told = já avisou que liberou }.
local _, Qolly = ...

local Cooldowns = {}
Qolly.Cooldowns = Cooldowns

local db

-- Receitas com recarga conhecidas (o id da receita é o da magia). group junta as que
-- dividem a recarga.
local KNOWN = {
    [17187] = "transmutar",   -- Arcanita
    [1317279] = "transmutar", -- Legionita
    [17559] = "transmutar", [17560] = "transmutar", [17561] = "transmutar", [17562] = "transmutar",
    [17563] = "transmutar", [17564] = "transmutar", [17565] = "transmutar", [17566] = "transmutar",
    [11479] = "ferro",        -- Ferro em Ouro
    [11480] = "mithril",      -- Mithril em Verag
    [18560] = "lunar",        -- Tecido-lunar
}
local GROUP_NAMES = {
    transmutar = "Transmutação",
}
-- Recarga menor que isso é a recarga global ou um conjurar, não da receita.
local MIN_SECONDS = 60
local GREEN, GREY, GOLD = "|cff66ff66", "|cff999999", "|cffffd100"

local function Plain(value)
    if value == nil or Qolly.IsSecret(value) then
        return nil
    end
    return value
end

local function Character()
    -- Mesma chave do livro de receitas da página Profissões. Neste servidor o reino
    -- costuma vir vazio ("Khu-").
    local name, realm = UnitName("player"), GetRealmName()
    if not Plain(name) then
        return nil
    end
    return ("%s-%s"):format(name, Plain(realm) or "")
end

local function ShortName(char)
    return (char:match("^([^-]+)")) or char:gsub("-$", "")
end

-- Tempo até liberar em português: "2d 3h", "5h 12m", "8m".
local function Left(seconds)
    seconds = math.max(0, math.floor(seconds))
    local days, hours, minutes = math.floor(seconds / 86400), math.floor(seconds % 86400 / 3600), math.floor(seconds % 3600 / 60)
    if days > 0 then
        return ("%dd %dh"):format(days, hours)
    elseif hours > 0 then
        return ("%dh %dm"):format(hours, minutes)
    end
    return ("%dm"):format(math.max(1, minutes))
end

-- Segundos até a magia liberar (0 se pronta), ou nil se o jogo não disse.
local function SpellLeft(spellID)
    local start, duration
    if C_Spell and C_Spell.GetSpellCooldown then
        local ok, info = pcall(C_Spell.GetSpellCooldown, spellID)
        if ok and type(info) == "table" then
            start, duration = Plain(info.startTime), Plain(info.duration)
        end
    elseif GetSpellCooldown then
        local ok, s, d = pcall(GetSpellCooldown, spellID)
        if ok then
            start, duration = Plain(s), Plain(d)
        end
    end
    if not (start and duration) then
        return nil
    end
    if duration < MIN_SECONDS or start == 0 then
        return 0
    end
    -- Recarga longa depois de relogar: o jogo dá o início "no futuro", com o contador
    -- de milissegundos dando a volta (2^32 ms, ~49,7 dias). Tecido-lunar aparecia como
    -- 50d 17h em vez de 1d.
    local now = GetTime()
    while start > now do
        start = start - 4294967.296
    end
    return math.min(duration, math.max(0, start + duration - now))
end

-- Com a janela da profissão aberta o jogo também diz a recarga pela receita.
local function RecipeLeft(recipeID)
    if not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown) then
        return nil
    end
    local ok, cooldown = pcall(C_TradeSkillUI.GetRecipeCooldown, recipeID)
    if not ok then
        return nil
    end
    return Plain(cooldown)
end

local function Known(spellID)
    if IsPlayerSpell then
        local ok, known = pcall(IsPlayerSpell, spellID)
        if ok and Plain(known) then
            return true
        end
    end
    -- O livro de receitas que a página Profissões guardou.
    local Craft = Qolly.Craft
    local char = Character()
    local book = Craft and Craft.db and Craft.db.book and char and Craft.db.book[char]
    if book then
        for _, profession in pairs(book) do
            for _, recipe in ipairs(profession.recipes or {}) do
                if recipe.id == spellID then
                    return recipe.learned == true
                end
            end
        end
    end
    return false
end

local function SpellName(spellID)
    if C_Spell and C_Spell.GetSpellName then
        local ok, name = pcall(C_Spell.GetSpellName, spellID)
        if ok and Plain(name) then
            return name
        end
    end
    if GetSpellInfo then
        local ok, name = pcall(GetSpellInfo, spellID)
        if ok and Plain(name) then
            return name
        end
    end
    return "receita " .. spellID
end

local function Mine()
    local char = Character()
    if not char then
        return nil
    end
    db.chars[char] = db.chars[char] or {}
    return db.chars[char]
end

-- Lê a recarga de cada receita conhecida deste personagem e guarda.
local function Update()
    local mine = Mine()
    if not mine then
        return
    end
    local now = time()
    for spellID in pairs(KNOWN) do
        if Known(spellID) then
            local left = RecipeLeft(spellID) or SpellLeft(spellID)
            local entry = mine[spellID] or {}
            entry.n = SpellName(spellID)
            if left and left >= MIN_SECONDS then
                local ready = now + left
                -- Mesma recarga lida de novo: não reabre o aviso.
                if not entry.ready or math.abs(entry.ready - ready) > 120 then
                    entry.told = nil
                end
                entry.ready = ready
            elseif left == 0 then
                -- Pronta. Logo no login o jogo pode ainda não ter a recarga: uma
                -- guardada que falta mais de 5 min fica valendo.
                if not (entry.ready and entry.ready > now + 300) then
                    entry.ready = 0
                end
            end
            mine[spellID] = entry
        elseif mine[spellID] then
            mine[spellID] = nil
        end
    end
end

-- Linhas para mostrar: { char, label, ready, ids }, juntando o grupo da transmutação.
local function Rows()
    local rows = {}
    local now = time()
    for char, spells in pairs(db.chars) do
        local groups = {}
        for spellID, entry in pairs(spells) do
            local group = KNOWN[spellID] or ("id" .. spellID)
            local row = groups[group]
            local ready = entry.ready or 0
            if not row then
                row = { char = char, names = {}, ready = ready, ids = {} }
                groups[group] = row
                rows[#rows + 1] = row
            end
            row.names[#row.names + 1] = entry.n or ("receita " .. spellID)
            row.ids[#row.ids + 1] = spellID
            row.ready = math.max(row.ready, ready)
            if entry.last then
                row.lastName = entry.n
            end
        end
        for group, row in pairs(groups) do
            table.sort(row.names)
            if #row.names > 1 then
                row.label = (row.lastName or GROUP_NAMES[group] or row.names[1]) .. GREY .. (" (+%d que dividem a recarga)|r"):format(#row.names - 1)
            else
                row.label = row.names[1]
            end
            row.isReady = row.ready <= now
        end
    end
    table.sort(rows, function(a, b)
        if a.isReady ~= b.isReady then
            return a.isReady
        end
        if a.ready ~= b.ready then
            return a.ready < b.ready
        end
        return a.char < b.char
    end)
    return rows
end
Cooldowns.Rows = Rows

local function RowText(row, now)
    local state = row.isReady and (GREEN .. "pronta|r") or ("em " .. GOLD .. Left(row.ready - now) .. "|r")
    return ("%s: %s, %s"):format(ShortName(row.char), row.label, state)
end

local function PrintList()
    local rows = Rows()
    if #rows == 0 then
        Qolly.Print("Recargas: nenhuma receita com recarga. Abra a janela da profissão de cada personagem uma vez.")
        return
    end
    local now = time()
    Qolly.Print("Recargas:")
    for _, row in ipairs(rows) do
        Qolly.Print("   " .. RowText(row, now))
    end
end

-- Avisa uma vez cada recarga que liberou (de qualquer personagem).
local function CheckReady(quietIfNone)
    local now = time()
    local told = {}
    for char, spells in pairs(db.chars) do
        local seen = {}
        for spellID, entry in pairs(spells) do
            local group = KNOWN[spellID] or spellID
            if entry.ready and entry.ready > 0 and entry.ready <= now and not entry.told then
                entry.told = true
                if not seen[group] then
                    seen[group] = true
                    local label = (group == "transmutar") and "Transmutação" or (entry.n or "receita")
                    told[#told + 1] = ("%s pronta (%s)"):format(label, ShortName(char))
                end
            end
        end
    end
    if #told > 0 then
        Qolly.Print("Recarga liberada: " .. table.concat(told, ", ") .. ".")
        if PlaySound and SOUNDKIT and SOUNDKIT.UI_PROFESSIONS_CRAFTING_COMPLETE then
            pcall(PlaySound, SOUNDKIT.UI_PROFESSIONS_CRAFTING_COMPLETE)
        end
    end
end

-- Resumo curto no login: o que está pronto e o que libera em breve.
local function LoginSummary()
    local rows = Rows()
    if #rows == 0 then
        return
    end
    local now, parts = time(), {}
    for _, row in ipairs(rows) do
        parts[#parts + 1] = RowText(row, now)
    end
    Qolly.Print("Recargas: " .. table.concat(parts, " | "))
    -- O que já estava pronto no login entra no resumo, não num aviso a mais.
    for _, spells in pairs(db.chars) do
        for _, entry in pairs(spells) do
            if entry.ready and entry.ready <= now then
                entry.told = true
            end
        end
    end
end

local pendingUpdate
local function QueueUpdate(delay)
    if pendingUpdate then
        return
    end
    pendingUpdate = true
    C_Timer.After(delay or 1, function()
        pendingUpdate = nil
        Qolly.Safe("recargas", Update)
    end)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("SPELL_UPDATE_COOLDOWN")
events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE" }) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, _, _, spellID)
    if not db then
        return
    end
    if event == "PLAYER_LOGIN" then
        -- A recarga das magias chega um pouco depois do login.
        C_Timer.After(5, function()
            Qolly.Safe("recargas", function()
                Update()
                LoginSummary()
            end)
        end)
        C_Timer.NewTicker(30, function()
            Qolly.Safe("recargas", CheckReady)
        end)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        spellID = Plain(spellID)
        if spellID and KNOWN[spellID] then
            local mine = Mine()
            if mine then
                -- A última feita dá o nome ao grupo.
                for id, entry in pairs(mine) do
                    if KNOWN[id] == KNOWN[spellID] then
                        entry.last = nil
                    end
                end
                mine[spellID] = mine[spellID] or {}
                mine[spellID].last = true
            end
            QueueUpdate(1)
        end
    else
        QueueUpdate(2)
    end
end)

local function Command(argument)
    argument = (argument or ""):lower()
    if argument == "limpar" then
        db.chars = {}
        Qolly.Print("Recargas: lista limpa. Abra a profissão de cada personagem para ler de novo.")
        return
    end
    Qolly.Safe("recargas", Update)
    PrintList()
end

Qolly.RegisterModule("recargas", {
    help = "quando a Arcanita, o Tecido-lunar e outras receitas com recarga liberam | limpar",
    command = Command,
    init = function(moduleDB)
        db = moduleDB
        db.chars = db.chars or {}
    end,
})
