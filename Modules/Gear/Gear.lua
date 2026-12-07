-- Gear: melhorias de equipamento à venda na AH, calculadas pelo GearQuest Forever ou pelo QuestMaster.
-- Durante o scan separamos armas e armaduras até o nível do personagem, pelo link
-- completo (itens "da Baleia", "da Coruja" têm o mesmo id e stats diferentes). No fim,
-- o QuestMaster diz quais são melhoria e se o personagem pode usar.
local _, Qolly = ...
local AH = Qolly.AH

local Gear = {}
Qolly.Gear = Gear

-- Links avaliados por frame: o QuestMaster lê stats e o tooltip de cada item.
local CHUNK = 40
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
-- Percent, ItemId, Role, RoleName), por cima da pontuação de atributos do GearQuest
-- (classe, spec e nível dele). Só chamamos o addon em jogo; nada dele é copiado.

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
    if type(gq) == "table" and type(gq.Compare) == "table" and gq.Compare.ScoreItemLinkStats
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

local function Score(gq, link, slotName)
    if not link then
        return 0
    end
    local ok, value = pcall(gq.Compare.ScoreItemLinkStats, gq.Compare, link, slotName)
    return ok and type(value) == "number" and value or 0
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
    local key = link .. "|" .. slotName
    local value = wornCache[key]
    if not value then
        value = Score(gq, link, slotName)
        if value > 0 then
            wornCache[key] = value
        end
    end
    return value
end

-- { slot, new, old, empty } contra o equipado. Anel e berloque comparam com o mais fraco
-- dos dois; arma de duas mãos com a mão principal + a secundária. nil sem pontuação
-- (item ainda não carregado ou sem atributos que contem para a spec).
function GearQuestGear:Compare(link, info)
    local gq = GQ()
    local slots = gq and info and GQ_SLOTS[info.equipLoc]
    if not slots then
        return nil
    end
    local slotName = slots[1]
    local new = Score(gq, link, slotName)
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
    local ok, spec = pcall(function()
        return gq:GetEffectiveSpec()
    end)
    return ok and spec or ""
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
    -- "armas2": muda quando a regra de quem usa o quê muda, para refazer listas antigas.
    local parts = { "armas2", Gear.db.scanTime or 0, UnitLevel("player"), qm and qm:Role() or "" }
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
    for link in pairs(Gear.db.candidates or {}) do
        links[#links + 1] = link
    end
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
            if info and (info.minLevel or 0) <= level then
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
        local last = math.min(index + CHUNK, #links)
        if not Qolly.Safe("melhorias", Check, index + 1, last) then
            Gear.state = "idle"
            Gear.List.Refresh()
            return
        end
        index = last
        Gear.progress = #links > 0 and index / #links or 1
        if index < #links then
            Gear.List.Refresh()
            C_Timer.After(0, Step)
        else
            Gear.upgrades = found
            Gear.state = "done"
            Qolly.Print(("Gear: %d melhorias na AH para o seu nível."):format(#found))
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
