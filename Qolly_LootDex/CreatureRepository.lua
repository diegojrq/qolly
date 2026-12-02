local _, LD = ...
local Repository = {}
LD.CreatureRepository = Repository
local unknown = "Desconhecido"
local ranks = {normal="Normal", elite="Elite", rare="Raro", rareelite="Elite raro", worldboss="Chefe", trivial="Trivial", minus="Menor",
    Normal="Normal", Elite="Elite", Rare="Raro", ["Rare elite"]="Elite raro", ["Rare Elite"]="Elite raro", Boss="Chefe"}
local methods = {creature="Saque", skinning="Esfolamento", pickpocketing="Furto"}
local roles = {STARTS="Iniciada", ENDS="Concluída", OBJECTIVE="Objetivo", QUEST_ITEM_SOURCE="Fonte possível de item exigido", OTHER="Outra relação"}
local function value(v)
    if v == nil then return unknown end
    if type(v) ~= "table" then return tostring(v) end
    local parts = {}
    for k, x in pairs(v) do parts[#parts+1] = tostring(k) .. ": " .. value(x) end
    table.sort(parts)
    return #parts > 0 and table.concat(parts, "; ") or "Sem dados cadastrados"
end
local function range(v)
    return v and (value(v[1]) .. " – " .. value(v[2])) or unknown
end
Repository.value = value

function Repository.rate(edge)
    -- Database weights are never empirical Forever probabilities.
    local text = "Taxa desconhecida (Forever)"
    if edge.rawChance ~= nil then text = text .. "; valor bruto Classic: " .. edge.rawChance .. "%" end
    if edge.rawChance and edge.rawChance < 0 then text = text .. "; exclusivo de quest" end
    if edge.groupId and edge.groupId > 0 then text = text .. "; grupo exclusivo " .. edge.groupId end
    if edge.rawChance == 0 then text = text .. "; seleção de pool, não 0%" end
    if edge.conditionId and edge.conditionId ~= 0 then text = text .. "; condição #" .. edge.conditionId end
    return text
end

function Repository.new(catalog)
    local self = {catalog=catalog}
    function self.get(identity, model)
        local observed = model.resolve(identity)
        local reference = identity and identity.npcId and catalog.getById(identity.npcId)
        if not observed and not reference then return nil end
        return {npcId=identity.npcId, observed=observed, reference=reference,
            name=(observed and observed.name) or (reference and reference.name) or "Nome indisponível"}
    end
    function self.entries(profile, tab)
        local r, o = profile.reference or {}, profile.observed or {}
        local result = {}
        local function add(text, itemId) result[#result+1] = {text=text, itemId=itemId} end
        if tab == "overview" then
            add(profile.name .. " | NPC ID: " .. value(profile.npcId))
            add("OBSERVADO NESTA SESSÃO\nNome: " .. value(o.name) .. "\nNível: " .. value(o.level) .. " | Classificação: " .. (ranks[o.classification] or unknown))
            add("REFERÊNCIA CLASSIC — não confirmada no Forever\nNome: " .. value(r.name) .. "\nNível: " .. value(r.minLevel) .. " – " .. value(r.maxLevel) .. " | Classificação: " .. (ranks[r.rank] or value(r.rank)))
            if o.level and r.minLevel and (o.level < r.minLevel or o.level > r.maxLevel) then add("Divergência de nível: preservados o observado e a referência.") end
            if o.classification and r.rank and ranks[o.classification] ~= ranks[r.rank] then add("Divergência de classificação: valores de origens diferentes.") end
            add("Tipo: " .. value(r.type) .. " | Família: " .. value(r.family) .. "\nFacção (template Classic): " .. value(r.factionTemplateId) .. "\nFunções: " .. value(r.roles))
            add("Vida: " .. range(r.healthRange) .. " | Mana: " .. range(r.manaRange) .. "\nArmadura: " .. value(r.armor) .. "\nDano corpo a corpo: " .. range(r.meleeDamageRange) .. "\nDano à distância: " .. range(r.rangedDamageRange))
            add("Ataque corpo a corpo (ms): " .. value(r.meleeAttackTimeMs) .. "\nAtaque à distância (ms): " .. value(r.rangedAttackTimeMs) .. "\nComportamento no Forever: desconhecido")
            if not profile.reference then add("NPC ausente do catálogo. Ficha parcial da sessão.\nDados de loot ainda não disponíveis; ausência não prova inexistência.") end
        elseif tab == "loot" then
            add("Classic / CMaNGOS: relações de referência, sem taxa confirmada no Forever. Pools mantêm caminhos e multiplicidades.")
            for _, edge in ipairs(catalog.getLoot(profile.npcId)) do
                local item = catalog.data.Items[edge.itemId] or {}
                local qualities = {[0]="Pobre", [1]="Comum", [2]="Incomum", [3]="Raro", [4]="Épico", [5]="Lendário", [6]="Artefato"}
                local text = (item.name or "Item desconhecido") .. " [" .. edge.itemId .. "]\n" .. (methods[edge.method] or edge.method) .. "; quantidade por rolagem: " .. edge.minCountOrRef .. "–" .. edge.maxCount .. "; qualidade: " .. (qualities[item.quality] or unknown)
                text = text .. "\n" .. Repository.rate(edge)
                for _, step in ipairs(edge.path) do
                    text = text .. "\nPool " .. (-step.minCountOrRef) .. "; rolagens: " .. step.maxCount .. "; " .. Repository.rate(step)
                end
                if edge.conditionId ~= 0 then text = text .. "\nCondição bruta: " .. value(catalog.data.Conditions[edge.conditionId]) end
                add(text .. "\nFonte: CMaNGOS 2026-11-11 / Classic", edge.itemId)
            end
        elseif tab == "quests" then
            add("Relações por ID; referência Classic. Fonte de item não significa que este NPC oferece a quest.")
            for _, rel in ipairs(catalog.data.QuestRelations[profile.npcId] or {}) do
                local q = catalog.data.Quests[rel[1]] or {}
                local text = (roles[rel[2]] or rel[2]) .. ": " .. (q.name or unknown) .. " [" .. rel[1] .. "]\nNível: " .. value(q.questLevel) .. "; mínimo: " .. value(q.minLevel)
                if rel[3] > 0 then text = text .. "\nItem exigido #" .. rel[3] .. "; aquisição depende das condições da aba Loot." end
                if rel[4] > 0 then text = text .. "\nQuantidade de objetivo: " .. rel[4] end
                text = text .. "\nRaças (máscara): " .. value(q.requiredRacesMask) .. "; classes: " .. value(q.requiredClassesMask)
                text = text .. "\nHabilidade: " .. value(q.requiredSkillId) .. "/" .. value(q.requiredSkillValue) .. "; condição: " .. value(q.requiredConditionId)
                text = text .. "\nLimite superior exigido: " .. value(q.requiredMaxLevel) .. "; repetível: " .. value(q.repeatable)
                text = text .. "\nReputação exigida: " .. value(q.requiredReputation) .. "\nAnterior: " .. value(q.previousQuestId) .. "; próxima: " .. value(q.nextQuestId)
                text = text .. "\nSituação: " .. value(q.baselineStatus)
                add(text .. "\nFonte: WFF Classic" .. (rel[3] > 0 and " + CMaNGOS loot" or ""))
            end
        elseif tab == "locations" then
            add("Mapas de referência: " .. value(r.maps) .. "\nCoordenadas abaixo: mundo Classic (x/y/z), NÃO porcentagens de mapa nem posição atual no Forever.")
            for _, loc in ipairs(catalog.data.Locations[profile.npcId] or {}) do
                add(string.format("Mapa Classic #%d | x %.2f | y %.2f | z %.2f\nRespawn de referência: %s–%s s; não confirmado no Forever.\nFonte: CMaNGOS 2026-11-11", loc[1], loc[2], loc[3], loc[4], loc[5], loc[6]))
            end
        elseif tab == "sources" then
            local manifest = catalog.data.Manifest
            add("Snapshot " .. manifest.datasetVersion .. " | GPL-3.0\nCliente-alvo: Forever 1.60.1 / 70862 / 16001\nDados: Classic 1.12; não verificados no Forever.\nCampos observados: nameplates desta sessão; não persistidos.")
            for _, key in ipairs({"wff", "cmangos"}) do
                local source = manifest.sources[key]
                add(key .. ": " .. value(source.name or source.release) .. "\n" .. source.url .. "\nVersão: " .. value(source.sourceGame) .. "\nData: " .. value(source.date or source.extractedAt) .. "\nLicença: " .. source.license .. "\nSHA-256: " .. value(source.revision or source.dbSha256))
            end
            add("Campos básicos / quests / itens: WFF (outubro). Loot / coordenadas / resistências / reputação: CMaNGOS (novembro). Diferenças entre snapshots são possíveis. Campos ausentes permanecem desconhecidos.")
            add("Habilidades (IDs de referência WFF): " .. value(r.spellIds))
            local extra = catalog.data.Extras[profile.npcId] or {}
            add("Resistências Classic: " .. value(extra.resistances))
            add("Reputação ao derrotar (campos Classic): " .. value(extra.reputation))
            add("APIs de item e tooltip testadas em Forever 1.60.1 / build 70888 / interface 16001. Consulta ausente mantém nome/ID offline. Isso não confirma todos os itens nem taxas de loot.")
            for _,key in ipairs({"journal","discovery","bis","shared"}) do
                local source=(catalog.data.LocalSources or {})[key]
                if source then add(source.name.."\nVersão: "..source.version.."\nBuild da fonte: "..source.build.."\n"..source.license) end
            end
            if catalog.base and profile.npcId then
                local classic=catalog.base.getById(profile.npcId) or {}
                for _,key in ipairs({"name","minLevel","maxLevel","rank","type"}) do
                    if classic[key]~=nil and classic[key]~=r[key] then
                        add("Divergência "..key..": Classic "..value(classic[key]).."; referência local "..value(r[key]).."\nFonte do campo: "..value((r.fieldSources or {})[key]))
                    end
                end
            end
        end
        if #result <= 1 and tab ~= "overview" then add("Sem dados cadastrados. Isso não prova ausência de loot, quests ou localizações.") end
        return result
    end
    return self
end
