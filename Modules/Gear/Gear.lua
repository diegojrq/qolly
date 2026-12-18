-- Gear: melhorias de equipamento à venda na AH, calculadas pelo GearQuest Forever ou pelo QuestMaster.
-- Durante o scan separamos armas e armaduras até o nível do personagem, pelo link
-- completo (itens "da Baleia", "da Coruja" têm o mesmo id e stats diferentes). No fim,
-- o QuestMaster diz quais são melhoria e se o personagem pode usar.
local _, Qolly = ...
local AH = Qolly.AH

local Gear = {}
Qolly.Gear = Gear

-- Links avaliados por vez e o tempo (ms) que o cálculo pode tomar de cada frame.
local CHUNK = 20
local FRAME_BUDGET = 8
-- Item que o jogo ainda não carregou volta para a fila: quantas vezes e a cada quanto tempo.
local MAX_PASSES = 5
local RETRY_SECONDS = 1.5
local WEAPON, ARMOR = 2, 4

Gear.upgrades = {}
Gear.state = "idle" -- "idle", "working", "done", "noquestmaster"

local candidates, equippable, scanLevel
local token = 0

local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant

-- A parte do QuestMaster que compara equipamento, ou nil se ele não estiver carregado.
local function QuestMasterGear()
    local qm = _G.QuestMaster
    local gear = type(qm) == "table" and qm.Gear
    if type(gear) == "table" and gear.Compare and gear.IsUpgrade and gear.Wearable and gear.ItemInfo then
        return gear
    end
end

-- GearQuest Forever --------------------------------------------------------------------
-- Mesma interface que o QuestMaster.Gear (ItemInfo, Compare, IsUpgrade, Wearable,
-- Percent, ItemId, Role, RoleName), com os pesos de atributo do GearQuest para a build.
-- Só lemos o addon em jogo; nada dele é copiado.

-- Tipo de slot -> nome de slot do GearQuest e os slots de inventário que ele ocupa.
local GQ_SLOTS = {
    INVTYPE_HEAD = { "Head", { 1 } },
    INVTYPE_NECK = { "Neck", { 2 } },
    INVTYPE_SHOULDER = { "Shoulder", { 3 } },
    INVTYPE_CLOAK = { "Back", { 15 } },
    INVTYPE_CHEST = { "Chest", { 5 } },
    INVTYPE_ROBE = { "Chest", { 5 } },
    INVTYPE_WRIST = { "Wrist", { 9 } },
    INVTYPE_HAND = { "Hands", { 10 } },
    INVTYPE_WAIST = { "Waist", { 6 } },
    INVTYPE_LEGS = { "Legs", { 7 } },
    INVTYPE_FEET = { "Feet", { 8 } },
    INVTYPE_FINGER = { "Finger", { 11, 12 } },
    INVTYPE_TRINKET = { "Trinket", { 13, 14 } },
    INVTYPE_WEAPON = { "MainHand", { 16 } },
    INVTYPE_2HWEAPON = { "MainHand", { 16 } },
    INVTYPE_WEAPONMAINHAND = { "MainHand", { 16 } },
    INVTYPE_WEAPONOFFHAND = { "SecondaryHand", { 17 } },
    INVTYPE_SHIELD = { "SecondaryHand", { 17 } },
    INVTYPE_HOLDABLE = { "SecondaryHand", { 17 } },
    INVTYPE_RANGED = { "Ranged", { 18 } },
    INVTYPE_RANGEDRIGHT = { "Ranged", { 18 } },
    INVTYPE_THROWN = { "Ranged", { 18 } },
    INVTYPE_RELIC = { "Ranged", { 18 } },
}

local GearQuestGear = { source = "GearQuest" }

local function GQ()
    local gq = _G.GearQuest
    if type(gq) == "table" and type(gq.ScoringWeights) == "table"
        and type(gq.Equip) == "table" then
        return gq
    end
end

function GearQuestGear.ItemId(link)
    return tonumber(tostring(link):match("item:(%d+)"))
end

function GearQuestGear.ItemInfo(link)
    local name, _, _, _, minLevel, _, _, _, equipLoc, icon = GetItemInfo(link)
    if not name or not GQ_SLOTS[equipLoc] then
        return nil
    end
    return { name = name, minLevel = minLevel or 0, equipLoc = equipLoc, icon = icon, itemID = GearQuestGear.ItemId(link) }
end

-- Build ---------------------------------------------------------------------------------
-- A build (Feral, Urso, Equilíbrio...) decide o peso de cada atributo. "Automático" segue a
-- que o GearQuest está usando; a escolhida na página Melhorias vale só no Qolly, por personagem.
-- Os pesos são lidos da tabela do GearQuest em jogo e a conta é feita aqui: a leitura de
-- tooltip dele procura o texto em inglês, e num jogo em português a arma ficava sem DPS.

local function CharKey()
    return ("%s-%s"):format(UnitName("player") or "?", GetRealmName() or "?")
end

local function PlayerClass()
    return (select(2, UnitClass("player")))
end

-- As builds da sua classe ({ id, label, icon }), ou nil sem o GearQuest.
function Gear.BuildOptions()
    local gq = GQ()
    if not (gq and gq.Spec and gq.Spec.GetOptions) then
        return nil
    end
    local ok, options = pcall(gq.Spec.GetOptions, gq.Spec, PlayerClass())
    if not ok or type(options) ~= "table" then
        return nil
    end
    local list = {}
    for _, option in ipairs(options) do
        if not option.comingLater then
            list[#list + 1] = option
        end
    end
    return #list > 0 and list or nil
end

-- A build escolhida no Qolly, ou nil em "Automático".
function Gear.ChosenBuild()
    local chosen = Gear.db and Gear.db.builds and Gear.db.builds[CharKey()]
    if chosen then
        for _, option in ipairs(Gear.BuildOptions() or {}) do
            if option.id == chosen then
                return chosen
            end
        end
    end
end

-- O cálculo pergunta a build milhares de vezes por frame: guarda a resposta do frame.
local buildNow, buildNowAt
local function CurrentBuild(gq)
    if buildNowAt ~= GetTime() then
        local ok, spec = pcall(gq.GetEffectiveSpec, gq)
        buildNow = Gear.ChosenBuild() or (ok and type(spec) == "string" and spec) or ""
        buildNowAt = GetTime()
    end
    return buildNow
end

function Gear.SetBuild(id)
    Gear.db.builds = Gear.db.builds or {}
    Gear.db.builds[CharKey()] = id
    buildNowAt = nil
end

local HEALERS = {
    PRIEST = { holy = true, discipline = true },
    PALADIN = { holy = true },
    DRUID = { restoration = true },
    SHAMAN = { restoration = true },
}
-- Atributo do jogo -> peso. Vários nomes do mesmo atributo não somam: vale o maior.
local STAT_WEIGHTS = {
    ITEM_MOD_AGILITY_SHORT = "agi", ITEM_MOD_STRENGTH_SHORT = "str", ITEM_MOD_STAMINA_SHORT = "sta",
    ITEM_MOD_INTELLECT_SHORT = "int", ITEM_MOD_SPIRIT_SHORT = "spi",
    ITEM_MOD_ATTACK_POWER_SHORT = "ap", ITEM_MOD_MELEE_ATTACK_POWER_SHORT = "ap",
    ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "rap", ITEM_MOD_FERAL_ATTACK_POWER_SHORT = "feralAp",
    ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "sp", ITEM_MOD_SPELL_HEALING_DONE_SHORT = "heal",
    ITEM_MOD_HIT_RATING_SHORT = "hit", ITEM_MOD_HIT_MELEE_RATING_SHORT = "hit",
    ITEM_MOD_HIT_RANGED_RATING_SHORT = "hit", ITEM_MOD_HIT_SPELL_RATING_SHORT = "hit",
    ITEM_MOD_CRIT_RATING_SHORT = "crit", ITEM_MOD_CRIT_MELEE_RATING_SHORT = "crit",
    ITEM_MOD_CRIT_RANGED_RATING_SHORT = "crit", ITEM_MOD_CRIT_SPELL_RATING_SHORT = "crit",
    ITEM_MOD_HASTE_RATING_SHORT = "haste", ITEM_MOD_HASTE_MELEE_RATING_SHORT = "haste",
    ITEM_MOD_HASTE_SPELL_RATING_SHORT = "haste", ITEM_MOD_EXPERTISE_RATING_SHORT = "expertise",
    ITEM_MOD_SHADOW_SPELL_POWER = "spShadow", ITEM_MOD_FIRE_SPELL_POWER = "spFire",
    ITEM_MOD_FROST_SPELL_POWER = "spFrost", ITEM_MOD_NATURE_SPELL_POWER = "spNature",
    ITEM_MOD_ARCANE_SPELL_POWER = "spArcane", ITEM_MOD_HOLY_SPELL_POWER = "spHoly",
    ITEM_MOD_MANA_REGENERATION_SHORT = "mp5", ITEM_MOD_POWER_REGEN0_SHORT = "mp5",
    ITEM_MOD_HEALTH_REGEN_SHORT = "hp5", ITEM_MOD_HEALTH_SHORT = "health", ITEM_MOD_MANA_SHORT = "mana",
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "defense", ITEM_MOD_DODGE_RATING_SHORT = "dodge",
    ITEM_MOD_PARRY_RATING_SHORT = "parry", ITEM_MOD_BLOCK_RATING_SHORT = "blockRating",
    ITEM_MOD_BLOCK_VALUE_SHORT = "blockValue",
    RESISTANCE0_NAME = "armor", RESISTANCE1_NAME = "resist", RESISTANCE2_NAME = "resist",
    RESISTANCE3_NAME = "resist", RESISTANCE4_NAME = "resist", RESISTANCE5_NAME = "resist",
    RESISTANCE6_NAME = "resist",
}
local ATTRIBUTES = { "agi", "str", "sta", "int", "spi" }
local OFFENSIVE = { "ap", "rap", "feralAp", "feralCombat", "sp", "heal", "hit", "crit", "haste", "expertise", "mp5",
    "spShadow", "spFire", "spFrost", "spNature", "spArcane", "spHoly" }
local DEFENSIVE = { "defense", "dodge", "parry", "blockRating", "blockValue", "armor" }

-- Os atributos que definem a build: os que pesam perto do melhor atributo dela. Vigor e
-- defesa só contam para quem é tanque. Num Feral: agilidade, força, poder de ataque, crítico...
local function FocusOf(weights)
    local best = 0
    for _, key in ipairs(ATTRIBUTES) do
        best = math.max(best, weights[key] or 0)
    end
    local focus = {}
    for _, key in ipairs(ATTRIBUTES) do
        focus[key] = best > 0 and (weights[key] or 0) >= best * 0.45
    end
    for _, key in ipairs(OFFENSIVE) do
        focus[key] = (weights[key] or 0) >= 0.15
    end
    if focus.sta and (weights.dodge or 0) >= 2 then
        for _, key in ipairs(DEFENSIVE) do
            focus[key] = (weights[key] or 0) > 0
        end
    end
    return focus
end

-- { build, weights, focus, dps, dpsRanged, armor } da build atual, ou nil se o GearQuest não tiver.
local profile, profileAt
local function Profile(gq)
    local build = CurrentBuild(gq)
    if profile and profile.build == build and GetTime() - profileAt < 5 then
        return profile
    end
    local class, level = PlayerClass(), UnitLevel("player")
    local weights, dps, dpsRanged
    local base = build
    local okCustom, record = pcall(function()
        return gq.Custom:Get(class, build)
    end)
    if okCustom and type(record) == "table" then
        base = record.base
        local ok, w, d, r = pcall(gq.Custom.Weights, gq.Custom, class, record, level)
        if ok then
            weights, dps, dpsRanged = w, d, r
        end
    else
        local specs = type(gq.ScoringWeights) == "table" and gq.ScoringWeights[class]
        local row = specs and ((level <= 9 and not Gear.ChosenBuild() and specs.levelling_1_9) or specs[build])
        if row then
            weights, dps, dpsRanged = row.weights, row.dpsWeight, row.dpsWeightRanged
        end
    end
    if type(weights) ~= "table" then
        return nil
    end
    local copy = {}
    for key, value in pairs(weights) do
        copy[key] = tonumber(value)
    end
    -- Cura só vale para quem cura.
    if not (HEALERS[class] and HEALERS[class][base]) then
        copy.heal = 0
    end
    local armor = type(gq.StatWeightsArmorClass) == "table" and gq.StatWeightsArmorClass[class]
    profile = {
        build = build, weights = copy, focus = FocusOf(copy), dps = dps or 0, dpsRanged = dpsRanged or 0,
        armor = class ~= "HUNTER" and class ~= "WARLOCK" and armor and (armor[base] or armor.default) or {},
    }
    profileAt = GetTime()
    return profile
end

local GetItemStats = (C_Item and C_Item.GetItemStats) or GetItemStats
local ARMOR_NAMES = { "Cloth", "Leather", "Mail", "Plate" }

-- DPS escrito no tooltip, no idioma do jogo: só quando a API não devolve o número.
local dpsPattern
local function TooltipDps(link)
    if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink and type(DPS_TEMPLATE) == "string") then
        return 0
    end
    if not dpsPattern then
        local text = DPS_TEMPLATE:gsub("%%[%d%$%.]*[sf]", "\1")
        dpsPattern = text:gsub("[%(%)%.%%%+%-%*%?%[%]%^%$]", "%%%0"):gsub("\1", "([%%d%%.,]+)")
    end
    local data = C_TooltipInfo.GetHyperlink(link)
    for _, line in ipairs(data and data.lines or {}) do
        local text = line.leftText
        if type(text) == "string" and not Qolly.IsSecret(text) then
            local found = text:match(dpsPattern)
            if found then
                return tonumber((found:gsub(",", "."))) or 0
            end
        end
    end
    return 0
end

-- Pontos do item para a build, e quantos deles vêm dos atributos que definem a build.
local function Score(gq, link, slotName)
    local p = link and Profile(gq)
    if not (p and GetItemStats) then
        return 0, 0
    end
    local ok, stats = pcall(GetItemStats, link)
    if not ok or type(stats) ~= "table" then
        return 0, 0
    end
    local amounts = {}
    for stat, value in pairs(stats) do
        local key = STAT_WEIGHTS[stat]
        value = tonumber(value)
        if key and value then
            amounts[key] = math.max(amounts[key] or 0, value)
        end
    end
    -- "Poder mágico" é dano e cura juntos.
    local power = tonumber(stats.ITEM_MOD_SPELL_POWER_SHORT)
    if power then
        amounts.sp = math.max(amounts.sp or 0, power)
        amounts.heal = math.max(amounts.heal or 0, power)
    end
    local total, focus = 0, 0
    for key, value in pairs(amounts) do
        local points = value * (p.weights[key] or 0)
        total = total + points
        if p.focus[key] then
            focus = focus + points
        end
    end
    local _, _, _, equipLoc, _, classID, subClassID = GetItemInfoInstant(link)
    if classID == WEAPON then
        local weight = slotName == "Ranged" and p.dpsRanged or p.dps
        if weight > 0 then
            local dps = tonumber(stats.ITEM_MOD_DAMAGE_PER_SECOND_SHORT) or TooltipDps(link)
            total, focus = total + dps * weight, focus + dps * weight
        end
    elseif classID == ARMOR and equipLoc ~= "INVTYPE_CLOAK" then
        -- Pano num druida feral, por exemplo, vale menos.
        local factor = p.armor[ARMOR_NAMES[subClassID] or ""] or 1
        total, focus = total * factor, focus * factor
    end
    return total, focus
end

-- O equipado é pontuado de novo para cada candidato do scan: guarda por uns segundos.
local wornCache, wornCacheAt = {}, 0
local function WornScore(gq, link, slotName)
    if not link then
        return 0
    end
    if GetTime() - wornCacheAt > 5 then
        wornCache, wornCacheAt = {}, GetTime()
    end
    local key = CurrentBuild(gq) .. "|" .. link .. "|" .. slotName
    local value = wornCache[key]
    if not value then
        value = Score(gq, link, slotName)
        if value > 0 then
            wornCache[key] = value
        end
    end
    return value
end

-- Pontos de tudo o que está equipado: a régua para comparar ganhos de slots diferentes.
local totalCache = {}
local function WornTotal(gq)
    local build = CurrentBuild(gq)
    if totalCache.build == build and GetTime() - totalCache.at < 5 then
        return totalCache.total
    end
    local total = 0
    for slot in pairs(Gear.Score.SLOTS) do
        local slotName = slot == 18 and "Ranged" or slot == 17 and "SecondaryHand" or "MainHand"
        total = total + WornScore(gq, GetInventoryItemLink("player", slot), slotName)
    end
    totalCache = { build = build, at = GetTime(), total = total }
    return total
end

-- { slot, new, old, empty, focused, setPercent } contra o equipado. Anel e berloque comparam com o mais fraco
-- dos dois; arma de duas mãos com a mão principal + a secundária. nil sem pontuação
-- (item ainda não carregado ou sem atributos que contem para a spec).
function GearQuestGear:Compare(link, info)
    local gq = GQ()
    local slots = gq and info and GQ_SLOTS[info.equipLoc]
    if not slots then
        return nil
    end
    local slotName = slots[1]
    local new, focus = Score(gq, link, slotName)
    if new <= 0 then
        return nil
    end
    local best
    for _, invSlot in ipairs(slots[2]) do
        local worn = GetInventoryItemLink("player", invSlot)
        local old = WornScore(gq, worn, slotName)
        if info.equipLoc == "INVTYPE_2HWEAPON" then
            old = old + WornScore(gq, GetInventoryItemLink("player", 17), "SecondaryHand")
            worn = worn or GetInventoryItemLink("player", 17)
        elseif invSlot == 17 and not worn then
            -- Mão secundária vazia por causa de uma arma de duas mãos: compara com ela.
            local main = GetInventoryItemLink("player", 16)
            if main and select(4, GetItemInfoInstant(main)) == "INVTYPE_2HWEAPON" then
                worn, old = main, WornScore(gq, main, "MainHand")
            end
        end
        if not best or old < best.old then
            best = { slot = invSlot, new = new, old = old, empty = worn == nil }
        end
    end
    -- Metade dos pontos ou mais nos atributos da build; o resto é item de outra build.
    best.focused = focus >= new * 0.5
    local total = WornTotal(gq)
    best.setPercent = total > 0 and (best.new - best.old) / total * 100 or nil
    return best
end

function GearQuestGear.IsUpgrade(result)
    return result ~= nil and result.new > result.old
end

-- % sobre o equipado, ou nil quando o slot está vazio (ou o equipado não pontua).
function GearQuestGear.Percent(result)
    if not result or result.empty or result.old <= 0 then
        return nil
    end
    return math.floor((result.new - result.old) / result.old * 100 + 0.5)
end

-- Armas que cada classe pode aprender (subclasse de arma do jogo): o resto não aparece
-- nas melhorias nem no tooltip, mesmo que o GearQuest pontue os atributos. 14 (diversos)
-- e 20 (vara de pescar) valem para todos.
-- 0 machado 1M, 1 machado 2M, 2 arco, 3 arma de fogo, 4 maça 1M, 5 maça 2M, 6 arma de
-- haste, 7 espada 1M, 8 espada 2M, 10 cajado, 13 punho, 15 adaga, 16 arremesso,
-- 18 besta, 19 varinha.
local function Set(...)
    local set = { [14] = true, [20] = true }
    for _, id in ipairs({ ... }) do
        set[id] = true
    end
    return set
end
local CLASS_WEAPONS = {
    WARRIOR = Set(0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18),
    PALADIN = Set(0, 1, 4, 5, 6, 7, 8),
    HUNTER = Set(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18),
    ROGUE = Set(2, 3, 4, 7, 13, 15, 16, 18),
    PRIEST = Set(4, 10, 15, 19),
    SHAMAN = Set(0, 1, 4, 5, 10, 13, 15),
    MAGE = Set(7, 10, 15, 19),
    WARLOCK = Set(7, 10, 15, 19),
    DRUID = Set(4, 5, 10, 13, 15),
}
local WEAPON_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Weapon) or 2

local function ClassUsesWeapon(link)
    local _, _, _, _, _, classID, subClassID = GetItemInfoInstant(link)
    if classID ~= WEAPON_CLASS then
        return true
    end
    local _, classFile = UnitClass("player")
    local allowed = CLASS_WEAPONS[classFile]
    return not allowed or allowed[subClassID] == true
end
Gear.ClassUsesWeapon = ClassUsesWeapon

-- "yes", "level" (só no nível dado) ou nil quando a classe não usa.
function GearQuestGear:Wearable(info, _, _, link)
    local gq = GQ()
    if not gq or not info then
        return nil
    end
    if link and not ClassUsesWeapon(link) then
        return nil
    end
    local itemID = info.itemID or GearQuestGear.ItemId(link)
    local okSkill, skill = pcall(gq.Equip.PlayerHasWeaponSkill, gq.Equip, itemID)
    if okSkill and skill == false then
        return nil
    end
    local slotName = GQ_SLOTS[info.equipLoc] and GQ_SLOTS[info.equipLoc][1]
    if gq.Equip.SlotUsesArmorSubclass and gq.Equip:SlotUsesArmorSubclass(slotName) then
        local okArmor, subclass = pcall(gq.Equip.GetItemArmorSubclass, gq.Equip, itemID)
        if okArmor and subclass then
            local _, classFile = UnitClass("player")
            if not gq.Equip:ClassCanWearArmorSubclass(subclass, classFile, MAX_PLAYER_LEVEL or 60) then
                return nil
            end
            if not gq.Equip:ClassCanWearArmorSubclass(subclass, classFile, UnitLevel("player")) then
                return "level", 40
            end
        end
    end
    if (info.minLevel or 0) > UnitLevel("player") then
        return "level", info.minLevel
    end
    return "yes"
end

function GearQuestGear:Role()
    local gq = GQ()
    return gq and CurrentBuild(gq) or ""
end

function GearQuestGear:RoleName(spec)
    local gq = GQ()
    if gq and gq.Spec and gq.Spec.GetSpecLabel and spec and spec ~= "" then
        local ok, label = pcall(gq.Spec.GetSpecLabel, gq.Spec, spec)
        if ok and type(label) == "string" then
            return label .. ", GearQuest"
        end
    end
    return "GearQuest"
end

-- Quem compara equipamento: o GearQuest Forever se estiver ativo, senão o QuestMaster.
function Gear.QuestMaster()
    if GQ() then
        return GearQuestGear
    end
    return QuestMasterGear()
end
Gear.Comparer = Gear.QuestMaster

-- O que está equipado agora, slot -> link, nos slots que o Gear Score conta.
local function WornLinks(score)
    local links = {}
    for slot in pairs(score.SLOTS) do
        links[slot] = GetInventoryItemLink("player", slot)
    end
    return links
end

-- Quanto o GS sobe trocando o item do slot pelo link. Arma de duas mãos tira a off-hand.
local function ScoreGain(score, worn, now, link, slot, info)
    local links = {}
    for wornSlot, wornLink in pairs(worn) do
        links[wornSlot] = wornLink
    end
    links[slot] = link
    if info.equipLoc == "INVTYPE_2HWEAPON" then
        links[17] = nil
    end
    return (score.Links(links)) - now
end

-- Arma ou armadura que pode ser usada até o nível do personagem. Cacheado por itemID
-- durante o scan, que tem dezenas de milhares de linhas.
local function IsCandidate(itemID)
    local known = equippable[itemID]
    if known ~= nil then
        return known
    end
    local _, _, _, equipLoc, _, classID = GetItemInfoInstant(itemID)
    local ok = (classID == WEAPON or classID == ARMOR) and equipLoc ~= nil and equipLoc ~= ""
    if ok then
        -- Item ainda fora do cache não tem nível: fica, e o QuestMaster decide no fim.
        local minLevel = select(5, GetItemInfo(itemID))
        ok = minLevel == nil or minLevel <= scanLevel
    end
    equippable[itemID] = ok
    return ok
end

AH.AddListener({
    begin = function()
        candidates, equippable = {}, {}
        scanLevel = UnitLevel("player")
    end,
    row = function(index, itemID, count, buyout)
        if not IsCandidate(itemID) then
            return
        end
        local link = C_AuctionHouse.GetReplicateItemLink(index)
        if not link or Qolly.IsSecret(link) then
            return
        end
        local unit = buyout / count
        if not candidates[link] or unit < candidates[link] then
            candidates[link] = unit
        end
    end,
    finish = function()
        Gear.db.candidates = candidates
        Gear.db.scanTime = time()
        candidates, equippable = nil, nil
        -- O cálculo pesa: pergunta antes. Sem ele, a lista antiga fica com o aviso
        -- "Recalcular" (o scan mudou).
        Gear.List.Refresh()
        if next(Gear.db.candidates) then
            StaticPopup_Show("QOLLY_GEAR_EVALUATE")
        end
    end,
})

StaticPopupDialogs["QOLLY_GEAR_EVALUATE"] = {
    text = "Qolly: scan da AH concluído.\n\nCalcular agora as melhorias de equipamento à venda?\n"
        .. "|cff999999O jogo pode engasgar uns segundos. Dá para fazer depois no botão Recalcular, na aba Melhorias.|r",
    button1 = "Calcular",
    button2 = "Agora não",
    OnAccept = function()
        if Gear.state ~= "working" and Gear.db.candidates then
            Qolly.Safe("melhorias", Gear.Evaluate)
            Gear.List.Show()
        end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- O que decide o resultado: scan, nível, papel do QuestMaster e o que está equipado.
-- Igual ao do último cálculo, a lista pronta continua valendo.
local function Signature()
    local qm = Gear.QuestMaster()
    -- "build1": muda quando a regra de quem usa o quê muda, para refazer listas antigas.
    local parts = { "build1", Gear.db.scanTime or 0, UnitLevel("player"), qm and qm:Role() or "" }
    for slot in pairs(Gear.Score.SLOTS) do
        parts[#parts + 1] = slot .. "=" .. (GetInventoryItemLink("player", slot) or "")
    end
    table.sort(parts, function(a, b)
        return tostring(a) < tostring(b)
    end)
    return table.concat(parts, ";")
end

-- Precisa recalcular? Não enquanto um cálculo roda, nem se nada mudou desde o último.
function Gear.NeedsEvaluate()
    if Gear.state == "working" or not Gear.db.candidates then
        return false
    end
    if Gear.state ~= "done" then
        return true
    end
    return Gear.signature ~= Signature()
end

-- Armadura mais pesada de cada classe: 1 pano, 2 couro, 3 malha, 4 placa.
local MAX_ARMOR = { PRIEST = 1, MAGE = 1, WARLOCK = 1, DRUID = 2, ROGUE = 2, HUNTER = 3, SHAMAN = 3 }

-- Recalcula as melhorias a partir dos candidatos do último scan, alguns por frame.
function Gear.Evaluate()
    local qm = Gear.QuestMaster()
    if not qm then
        Gear.state = "noquestmaster"
        Gear.upgrades = {}
        Gear.List.Refresh()
        return
    end

    token = token + 1
    local myToken = token
    Gear.signature = Signature()
    local links = {}
    local maxArmor = MAX_ARMOR[PlayerClass()] or 4
    for link in pairs(Gear.db.candidates or {}) do
        -- O que a classe nunca usa sai já aqui, sem esperar o item carregar.
        local _, _, _, _, _, classID, subClassID = GetItemInfoInstant(link)
        local tooHeavy = classID == ARMOR and subClassID and subClassID <= 4 and subClassID > maxArmor
        if not tooHeavy and ClassUsesWeapon(link) then
            links[#links + 1] = link
        end
    end
    local pending, pass = {}, 1
    local level = UnitLevel("player")
    local found, index = {}, 0
    local score = Gear.Score
    local worn = WornLinks(score)
    local now = score.Unit("player")
    Gear.scoreNow = now
    Gear.state = "working"
    Gear.progress = 0
    Gear.List.Refresh()

    local function Check(first, last)
        for i = first, last do
            local link = links[i]
            local info = qm.ItemInfo(link)
            if not info and not GetItemInfo(link) then
                pending[#pending + 1] = link
            elseif info and (info.minLevel or 0) <= level then
                local result = qm:Compare(link, info)
                if qm.IsUpgrade(result) and ClassUsesWeapon(link) and qm:Wearable(info, nil, nil, link) == "yes" then
                    local itemID = qm.ItemId(link)
                    -- Classe, subclasse e tipo de slot: o que as categorias da AH filtram.
                    local _, _, _, equipLoc, _, classID, subClassID = GetItemInfoInstant(link)
                    found[#found + 1] = {
                        equipLoc = equipLoc,
                        classID = classID,
                        subClassID = subClassID,
                        inventoryType = itemID and C_Item.GetItemInventoryTypeByID
                            and C_Item.GetItemInventoryTypeByID(itemID),
                        link = link,
                        name = info.name,
                        icon = info.icon,
                        itemID = itemID,
                        price = Gear.db.candidates[link],
                        -- nil quando o slot está vazio
                        percent = qm.Percent(result),
                        -- Quanto o conjunto todo melhora, e se o item é mesmo desta build
                        setPercent = result.setPercent,
                        focused = result.focused ~= false,
                        scoreGain = ScoreGain(score, worn, now, link, result.slot, info),
                    }
                end
            end
        end
    end

    local function Step()
        if myToken ~= token then
            return
        end
        local started = debugprofilestop()
        repeat
            local last = math.min(index + CHUNK, #links)
            if not Qolly.Safe("melhorias", Check, index + 1, last) then
                Gear.state = "idle"
                Gear.List.Refresh()
                return
            end
            index = last
        until index >= #links or debugprofilestop() - started > FRAME_BUDGET
        Gear.progress = #links > 0 and index / #links or 1
        if index < #links then
            Gear.List.Refresh()
            C_Timer.After(0, Step)
        elseif #pending > 0 and pass < MAX_PASSES then
            links, pending, index, pass = pending, {}, 0, pass + 1
            C_Timer.After(RETRY_SECONDS, Step)
        else
            Gear.upgrades = found
            Gear.state = "done"
            local focused = 0
            for _, entry in ipairs(found) do
                focused = focused + (entry.focused and 1 or 0)
            end
            local role = qm.RoleName and qm:RoleName(qm:Role())
            Qolly.Print(("Gear: %d melhorias na AH para a sua build%s."):format(focused, role and (" (" .. role .. ")") or ""))
            if #pending > 0 then
                Qolly.Print(("Gear: %d anúncios não carregaram; Recalcular tenta de novo."):format(#pending))
            end
            Gear.List.Refresh()
        end
    end
    Step()
end

Qolly.RegisterModule("gear", {
    help = "list (melhorias na aba Qolly da AH, precisa do GearQuest Forever ou do QuestMaster) | gs (diagnóstico do Gear Score)",
    command = function(input)
        if strtrim(input):lower() == "gs" then
            Gear.DebugScore()
            return
        end
        if not AH.IsOpen() then
            Qolly.Print("Abra a casa de leilão para ver as melhorias.")
            return
        end
        Qolly.AHTab.Select("upgrades")
    end,
    init = function(moduleDB)
        Gear.db = moduleDB
    end,
})
