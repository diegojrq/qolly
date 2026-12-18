-- Lutas: guarda o dano (e a cura) por pessoa e por magia de cada chefe, para ver depois
-- quem fez quanto com o quê. O Forever não dá o registro de combate para addons; os
-- números vêm do medidor de dano do próprio jogo (C_DamageMeter), que fica secreto
-- durante o combate e se abre quando ele acaba. Por isso a luta é lida alguns segundos
-- depois do fim do chefe, tentando de novo enquanto ainda estiver secreta.
-- Fica salvo em QollyDB.lutas (no /reload ou ao sair do jogo).
local _, Qolly = ...

local Fights = {}
Qolly.Fights = Fights

local MAX_FIGHTS = 30
local RETRY_SECONDS = 2
local MAX_TRIES = 45

local db
local pending -- luta esperando os números se abrirem

local function Secret(value)
    return Qolly.IsSecret(value)
end

-- Copia só os campos simples (número, texto, sim/não) e não secretos de uma tabela da API.
-- Os nomes dos campos não estão documentados para o Forever; copiar o que vier deixa
-- o arquivo útil mesmo se algum nome for diferente do esperado.
local function Plain(source)
    local copy = {}
    if type(source) ~= "table" then
        return copy
    end
    for key, value in pairs(source) do
        if type(key) == "string" and not Secret(value) then
            local kind = type(value)
            if kind == "number" or kind == "string" or kind == "boolean" then
                copy[key] = value
            end
        end
    end
    return copy
end

local function HasSecret(source)
    if type(source) ~= "table" then
        return Secret(source)
    end
    for _, value in pairs(source) do
        if Secret(value) then
            return true
        end
    end
    return false
end

local function Api()
    return C_DamageMeter and C_DamageMeter.GetAvailableCombatSessions and C_DamageMeter
end

local function Types()
    local types = Enum and Enum.DamageMeterType
    if not types then
        return {}
    end
    local list = {}
    if types.DamageDone then list[#list + 1] = { "dano", types.DamageDone } end
    if types.HealingDone then list[#list + 1] = { "cura", types.HealingDone } end
    return list
end

-- A sessão mais nova (maior ID) que o medidor do jogo tem.
local function LatestSession(api)
    local sessions = api.GetAvailableCombatSessions()
    local best
    for _, info in ipairs(sessions or {}) do
        local id = info.sessionID
        if id and not Secret(id) and (not best or id > best.sessionID) then
            best = info
        end
    end
    return best
end

local function SpellName(spellID)
    if C_Spell and C_Spell.GetSpellName then
        return C_Spell.GetSpellName(spellID)
    end
    return GetSpellInfo and (GetSpellInfo(spellID))
end

-- Lê uma sessão inteira. Devolve nil se ainda tiver número secreto (tentar de novo).
local function ReadSession(api, sessionID)
    local result = { kinds = {} }
    for _, pair in ipairs(Types()) do
        local label, meterType = pair[1], pair[2]
        local session = api.GetCombatSessionFromID(sessionID, meterType)
        if session then
            if HasSecret(session) then
                return nil
            end
            local kind = Plain(session)
            kind.sources = {}
            for _, source in ipairs(session.combatSources or {}) do
                if HasSecret(source) then
                    return nil
                end
                local entry = Plain(source)
                entry.spells = {}
                local detail = source.sourceGUID and api.GetCombatSessionSourceFromID
                    and api.GetCombatSessionSourceFromID(sessionID, meterType, source.sourceGUID, source.sourceCreatureID)
                if detail then
                    for _, spell in ipairs(detail.combatSpells or {}) do
                        if HasSecret(spell) then
                            return nil
                        end
                        local row = Plain(spell)
                        if row.spellID and not row.name then
                            row.name = SpellName(row.spellID)
                        end
                        entry.spells[#entry.spells + 1] = row
                    end
                end
                kind.sources[#kind.sources + 1] = entry
            end
            result.kinds[label] = kind
        end
    end
    if not next(result.kinds) then
        return nil
    end
    return result
end

local function Store(fight)
    table.insert(db.fights, 1, fight)
    while #db.fights > MAX_FIGHTS do
        table.remove(db.fights)
    end
end

local function TryRead()
    local job = pending
    if not job then
        return
    end
    local api = Api()
    if not api then
        pending = nil
        return
    end
    job.tries = job.tries + 1
    local info = LatestSession(api)
    local data = info and not InCombatLockdown() and ReadSession(api, info.sessionID)
    if data then
        pending = nil
        data.boss = job.boss
        data.killed = job.killed
        data.zone = job.zone
        data.time = job.time
        data.duration = info.durationSeconds or (data.kinds.dano and data.kinds.dano.durationSeconds)
        Store(data)
        if not job.quiet then
            local result = job.killed == nil and "" or (job.killed and " (morto)" or " (wipe)")
            Qolly.Print(("Luta salva: %s%s. Veja com /qolly lutas"):format(job.boss, result))
        end
        return
    end
    if job.tries >= MAX_TRIES then
        pending = nil
        Qolly.Print("Não consegui ler a luta \"" .. job.boss .. "\": os números do jogo continuaram fechados.")
        return
    end
    C_Timer.After(RETRY_SECONDS, TryRead)
end

local function Queue(boss, killed, quiet)
    if not Api() then
        Qolly.Print("Este cliente não tem o medidor de dano do jogo (C_DamageMeter); não dá para salvar lutas.")
        return
    end
    pending = {
        boss = boss, killed = killed, quiet = quiet, tries = 0,
        zone = GetRealZoneText and GetRealZoneText() or "", time = time(),
    }
    C_Timer.After(RETRY_SECONDS, TryRead)
end

local events = CreateFrame("Frame")
events:RegisterEvent("ENCOUNTER_END")
events:SetScript("OnEvent", function(_, _, _, encounterName, _, _, success)
    if not db or db.enabled == false then
        return
    end
    local name = Secret(encounterName) and "chefe" or (encounterName or "chefe")
    local killed = nil
    if not Secret(success) then
        killed = success == 1 or success == true
    end
    Queue(name, killed)
end)

-- ---------------------------------------------------------------- mostrar no chat

local function Short(amount)
    amount = tonumber(amount) or 0
    if amount >= 1e6 then return ("%.2fM"):format(amount / 1e6) end
    if amount >= 1e3 then return ("%.1fK"):format(amount / 1e3) end
    return tostring(math.floor(amount + 0.5))
end

local function Total(entry)
    return tonumber(entry.totalAmount) or 0
end

local function Sorted(list)
    local copy = {}
    for i, item in ipairs(list or {}) do copy[i] = item end
    table.sort(copy, function(a, b) return Total(a) > Total(b) end)
    return copy
end

local function FightTitle(index, fight)
    local result = fight.killed == nil and "" or (fight.killed and "" or " (wipe)")
    local seconds = tonumber(fight.duration)
    return ("%d. %s%s - %s, %s%s"):format(index, fight.boss or "?", result, fight.zone or "",
        date("%d/%m %H:%M", fight.time or 0), seconds and (" (" .. math.floor(seconds) .. "s)") or "")
end

local function List()
    if #db.fights == 0 then
        Qolly.Print("Nenhuma luta salva ainda. Mate um chefe (ou use /qolly lutas salvar depois de uma luta).")
        return
    end
    Qolly.Print("Lutas salvas (use /qolly lutas <número> [nome]):")
    for i, fight in ipairs(db.fights) do
        Qolly.Print("   " .. FightTitle(i, fight))
    end
end

local function ShowFight(fight, index, who)
    local damage = fight.kinds and fight.kinds.dano
    if not damage then
        Qolly.Print("Essa luta não tem dano salvo.")
        return
    end
    local seconds = tonumber(fight.duration) or tonumber(damage.durationSeconds) or 0
    if who == "" then
        Qolly.Print(FightTitle(index, fight) .. ":")
        local total = Total(damage)
        for i, source in ipairs(Sorted(damage.sources)) do
            if i > 25 then break end
            local share = total > 0 and (" %d%%"):format(Total(source) / total * 100 + 0.5) or ""
            local dps = seconds > 0 and (" (%s/s)"):format(Short(Total(source) / seconds)) or ""
            Qolly.Print(("   %d. %s %s%s%s"):format(i, source.name or "?", Short(Total(source)), dps, share))
        end
        Qolly.Print("   Por magia: /qolly lutas " .. index .. " <nome>")
        return
    end
    who = who:lower()
    for _, source in ipairs(damage.sources) do
        local name = (source.name or ""):lower()
        if name:find(who, 1, true) then
            local total = Total(source)
            local dps = seconds > 0 and (" (%s/s)"):format(Short(total / seconds)) or ""
            Qolly.Print(("%s em %s: %s%s"):format(source.name, fight.boss or "?", Short(total), dps))
            for i, spell in ipairs(Sorted(source.spells)) do
                if i > 20 then break end
                local share = total > 0 and (" %d%%"):format(Total(spell) / total * 100 + 0.5) or ""
                local label = spell.name or ("magia " .. tostring(spell.spellID))
                if spell.spellID and C_Spell and C_Spell.GetSpellLink then
                    label = C_Spell.GetSpellLink(spell.spellID) or label
                end
                Qolly.Print(("   %s %s%s"):format(label, Short(Total(spell)), share))
            end
            return
        end
    end
    Qolly.Print("Ninguém com \"" .. who .. "\" no nome nessa luta.")
end

-- Para descobrir os campos que o jogo dá (vai para o log).
local function Probe()
    local api = Api()
    if not api then
        Qolly.Print("Sem C_DamageMeter neste cliente.")
        return
    end
    local info = LatestSession(api)
    if not info then
        Qolly.Print("O medidor do jogo não tem nenhuma luta agora.")
        return
    end
    local function Dump(label, source)
        local parts = {}
        for key, value in pairs(source or {}) do
            parts[#parts + 1] = tostring(key) .. "=" .. (type(value) == "table" and "{...}" or Qolly.Describe(value))
        end
        table.sort(parts)
        Qolly.Log(label .. ": " .. table.concat(parts, ", "))
    end
    Dump("sessão", info)
    for _, pair in ipairs(Types()) do
        local session = api.GetCombatSessionFromID(info.sessionID, pair[2])
        Dump(pair[1], session)
        local source = session and session.combatSources and session.combatSources[1]
        Dump(pair[1] .. " fonte 1", source)
        local detail = source and api.GetCombatSessionSourceFromID
            and api.GetCombatSessionSourceFromID(info.sessionID, pair[2], source.sourceGUID, source.sourceCreatureID)
        Dump(pair[1] .. " detalhe", detail)
        Dump(pair[1] .. " magia 1", detail and detail.combatSpells and detail.combatSpells[1])
    end
    Qolly.Print("Campos do medidor do jogo gravados no log (aparece no arquivo depois do /reload).")
end

Qolly.RegisterModule("lutas", {
    help = "[salvar | <número> [nome] | teste | ligar | desligar] - dano por pessoa e por magia de cada chefe",
    init = function(saved)
        db = saved
        db.fights = db.fights or {}
    end,
    command = function(argument)
        local first, rest = strtrim(argument or ""):match("^(%S*)%s*(.-)$")
        first = (first or ""):lower()
        if first == "" then
            List()
        elseif first == "salvar" then
            if InCombatLockdown() then
                Qolly.Print("Espere o combate acabar; salvo assim que os números se abrirem.")
            end
            Queue(rest ~= "" and rest or "luta", nil)
        elseif first == "teste" then
            Probe()
        elseif first == "ligar" or first == "desligar" then
            db.enabled = first == "ligar"
            Qolly.Print("Salvar chefes: " .. (db.enabled and "ligado" or "desligado") .. ".")
        elseif tonumber(first) then
            local index = tonumber(first)
            local fight = db.fights[index]
            if not fight then
                Qolly.Print("Não tem luta " .. index .. ". Veja a lista com /qolly lutas")
                return
            end
            ShowFight(fight, index, rest or "")
        else
            List()
        end
    end,
})
