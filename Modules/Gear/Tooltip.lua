-- Linha de melhoria no tooltip de equipamento: quanto o item vale a mais (ou a menos)
-- que o equipado no mesmo slot, pelos pesos de atributo do GearQuest Forever ou do QuestMaster,
-- e quanto o Gear Score muda com a troca.
local _, Qolly = ...
local Gear = Qolly.Gear

local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant

local MAIN, OFF = 16, 17
local GREEN, RED, GRAY, GOLD = "|cff55dd55", "|cffff5050", "|cff999999", "|cffffd100"

-- Quanto o GS muda trocando o item do slot pelo link. Duas mãos tiram a off-hand.
local function ScoreGain(link, slot)
    local score = Gear.Score
    local links = {}
    for wornSlot in pairs(score.SLOTS) do
        links[wornSlot] = GetInventoryItemLink("player", wornSlot)
    end
    local now = score.Links(links)
    links[slot] = link
    local equipLoc = select(4, GetItemInfoInstant(link))
    if equipLoc == "INVTYPE_2HWEAPON" then
        links[OFF] = nil
    elseif slot == OFF and links[MAIN] and select(4, GetItemInfoInstant(links[MAIN])) == "INVTYPE_2HWEAPON" then
        links[MAIN] = nil
    end
    return score.Links(links) - now
end

local function GainText(gain)
    local rounded = math.floor(gain + 0.5)
    if rounded > 0 then
        return ("%sGS +%d|r"):format(GREEN, rounded)
    elseif rounded < 0 then
        return ("%sGS %d|r"):format(RED, rounded)
    end
    return GRAY .. "GS igual|r"
end

-- Na prática ---------------------------------------------------------------------------
-- O % é o placar de peça contra peça; aqui vai o que muda de fato com a troca: a diferença
-- de atributos (a mesma do tooltip do jogo) e o que ela vira para a sua classe e nível:
-- Intelecto em mana e crítico mágico, Vigor em vida, Agilidade em crítico, armadura e
-- poder de ataque, Força em poder de ataque. As taxas de crítico são as do nível 60
-- escaladas pelo nível: aproximadas ("~").

local GetItemStats = (C_Item and C_Item.GetItemStats) or GetItemStats

-- Intelecto por 1% de crítico mágico no 60 (só quem lança feitiço de dano ou cura).
local INT_PER_CRIT = { DRUID = 60, MAGE = 59.5, PALADIN = 54, PRIEST = 59.2, SHAMAN = 59.5, WARLOCK = 60.6 }
-- Agilidade por 1% de crítico físico no 60 (quem bate ou atira).
local AGI_PER_CRIT = { ROGUE = 29, HUNTER = 53, WARRIOR = 20, PALADIN = 20, SHAMAN = 20, DRUID = 20 }
-- Poder de ataque por ponto de Força / de Agilidade.
local AP_PER_STR = { WARRIOR = 2, PALADIN = 2, SHAMAN = 2, DRUID = 2, ROGUE = 1, HUNTER = 1 }
local AP_PER_AGI = { ROGUE = 1, HUNTER = 2 }
local NO_MANA = { WARRIOR = true, ROGUE = true }

-- Ordem em que os atributos aparecem; o resto vem depois, pelo nome.
local ORDER = {
    ITEM_MOD_INTELLECT_SHORT = 1, ITEM_MOD_STAMINA_SHORT = 2, ITEM_MOD_AGILITY_SHORT = 3,
    ITEM_MOD_STRENGTH_SHORT = 4, ITEM_MOD_SPIRIT_SHORT = 5,
    ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 0, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 6,
}

local function Stats(link)
    if not (link and GetItemStats) then
        return {}
    end
    local ok, stats = pcall(GetItemStats, link)
    if not (ok and type(stats) == "table") then
        return {}
    end
    -- "Poder mágico" (dano e cura juntos) entra nos dois: assim um item com poder compara
    -- certo com outro que tem dano e cura separados, como faz o tooltip do jogo.
    local out = {}
    for key, value in pairs(stats) do
        out[key] = value
    end
    local power = tonumber(out.ITEM_MOD_SPELL_POWER_SHORT)
    if power and _G.ITEM_MOD_SPELL_DAMAGE_DONE_SHORT and _G.ITEM_MOD_SPELL_HEALING_DONE_SHORT then
        out.ITEM_MOD_SPELL_POWER_SHORT = nil
        out.ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = (tonumber(out.ITEM_MOD_SPELL_DAMAGE_DONE_SHORT) or 0) + power
        out.ITEM_MOD_SPELL_HEALING_DONE_SHORT = (tonumber(out.ITEM_MOD_SPELL_HEALING_DONE_SHORT) or 0) + power
    end
    return out
end

local function Number(value, decimals)
    local text = ("%." .. (decimals or 0) .. "f"):format(math.abs(value)):gsub("%.", ",")
    return (value < 0 and "−" or "+") .. text
end

-- Uma linha por atributo ("−10 Intelecto (−150 mana, ~−0,17% crítico mágico)"), ou nil sem diferença.
local function Practical(link, slot)
    local new, old = Stats(link), Stats(GetInventoryItemLink("player", slot))
    local _, class = UnitClass("player")
    local level = math.max(10, UnitLevel("player") or 60)
    local scale = level / 60
    local keys = {}
    for key in pairs(new) do keys[key] = true end
    for key in pairs(old) do keys[key] = true end
    local list = {}
    for key in pairs(keys) do
        local delta = (tonumber(new[key]) or 0) - (tonumber(old[key]) or 0)
        local name = _G[key]
        if delta ~= 0 and type(name) == "string" and not key:find("^EMPTY_SOCKET") then
            list[#list + 1] = { key = key, delta = delta, name = name }
        end
    end
    if #list == 0 then
        return nil
    end
    table.sort(list, function(a, b)
        local oa, ob = ORDER[a.key] or 99, ORDER[b.key] or 99
        if oa ~= ob then return oa < ob end
        return a.name < b.name
    end)
    local parts = {}
    for _, stat in ipairs(list) do
        local d, effects = stat.delta, {}
        if stat.key == "ITEM_MOD_INTELLECT_SHORT" then
            if not NO_MANA[class] then
                effects[#effects + 1] = Number(d * 15) .. " mana"
            end
            if INT_PER_CRIT[class] then
                effects[#effects + 1] = "~" .. Number(d / (INT_PER_CRIT[class] * scale), 2) .. "% crítico mágico"
            end
        elseif stat.key == "ITEM_MOD_STAMINA_SHORT" then
            effects[#effects + 1] = Number(d * 10) .. " vida"
        elseif stat.key == "ITEM_MOD_AGILITY_SHORT" then
            if AGI_PER_CRIT[class] then
                effects[#effects + 1] = "~" .. Number(d / (AGI_PER_CRIT[class] * scale), 2) .. "% crítico"
            end
            if AP_PER_AGI[class] then
                effects[#effects + 1] = Number(d * AP_PER_AGI[class]) .. " poder de ataque"
            end
            effects[#effects + 1] = Number(d * 2) .. " armadura"
        elseif stat.key == "ITEM_MOD_STRENGTH_SHORT" then
            if AP_PER_STR[class] then
                effects[#effects + 1] = Number(d * AP_PER_STR[class]) .. " poder de ataque"
            end
        end
        local text = (d > 0 and GREEN or RED) .. Number(d) .. " " .. stat.name .. "|r"
        if #effects > 0 then
            text = text .. GRAY .. " (" .. table.concat(effects, ", ") .. ")|r"
        end
        parts[#parts + 1] = text
    end
    return parts
end

-- Texto da esquerda e da direita, ou nil quando o item não é equipamento para você.
local function Lines(link)
    local qm = Gear.QuestMaster()
    if not qm then
        return nil
    end
    local info = qm.ItemInfo(link)
    if not info then
        return nil
    end
    local result = qm:Compare(link, info)
    if not result then
        return nil
    end
    local wearable, level = qm:Wearable(info, nil, nil, link)
    if not wearable or (Gear.ClassUsesWeapon and not Gear.ClassUsesWeapon(link)) then
        return nil
    end
    local percent = qm.Percent(result)
    local text
    if not percent then
        text = GREEN .. "Melhoria: slot vazio|r"
    elseif percent > 0 then
        text = ("%sMelhoria +%d%%|r"):format(GREEN, percent)
    elseif percent < 0 then
        text = ("%sPior %d%%|r"):format(RED, percent)
    else
        text = GRAY .. "Igual ao equipado|r"
    end
    local role = qm.RoleName and qm:RoleName(qm:Role())
    if role then
        text = ("%s %s(%s)|r"):format(text, GRAY, role)
    end
    if wearable == "level" then
        text = ("%sNo nível %d:|r %s"):format(GOLD, level or info.minLevel or 0, text)
    end
    local practical
    if not result.empty then
        practical = Practical(link, result.slot)
    end
    return text, GainText(ScoreGain(link, result.slot)), practical
end

-- O QuestMaster pode ler o item num tooltip de varredura, que passa por este mesmo
-- gancho: sem a trava, um chamaria o outro sem fim.
local busy = false

local function OnItem(tooltip)
    if busy or (Gear.db and Gear.db.tooltip == false) then
        return
    end
    if tooltip:IsForbidden() or not tooltip.GetItem then
        return
    end
    local _, link = tooltip:GetItem()
    if type(link) ~= "string" or Qolly.IsSecret(link) then
        return
    end
    busy = true
    local ok, left, right, practical = pcall(Lines, link)
    busy = false
    if ok and left then
        tooltip:AddDoubleLine(Qolly.TAG .. left, right)
        if practical then
            tooltip:AddLine(GRAY .. "Na troca:|r")
            for _, line in ipairs(practical) do
                tooltip:AddLine("   " .. line, 1, 1, 1, true)
            end
        end
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItem)
else
    Qolly.Log("Gear: sem TooltipDataProcessor, sem melhoria no tooltip.")
end
