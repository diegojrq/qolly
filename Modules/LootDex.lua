-- LootDex: o bestiário offline do LootDex (por Urubudo), que vem com o Qolly como o addon
-- à parte Qolly_LootDex. Ele só carrega quando abre: os dados (criaturas, drops, quests e
-- localizações do Classic) são grandes e não precisam pesar no login.
local _, Qolly = ...

local LootDex = {}
Qolly.LootDex = LootDex

local ADDON = "Qolly_LootDex"

local function Info()
    if C_AddOns and C_AddOns.GetAddOnInfo then
        return C_AddOns.GetAddOnInfo(ADDON)
    end
    if GetAddOnInfo then
        return GetAddOnInfo(ADDON)
    end
end

-- Instalado (a pasta existe), mesmo que ainda não carregado.
function LootDex.Installed()
    local ok, name = pcall(Info)
    return ok and name ~= nil
end

local function Load()
    if Qolly.HasAddon(ADDON) then
        return true
    end
    local load = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
    if not load then
        return false
    end
    local ok, loaded, reason = pcall(load, ADDON)
    if not (ok and loaded) then
        local why = ok and reason and (_G["ADDON_" .. reason] or reason) or "erro"
        if reason == "DISABLED" then
            why = "está desligado na lista de addons"
        end
        Qolly.Print(("LootDex: não deu para carregar o %s (%s)."):format(ADDON, tostring(why)))
        return false
    end
    return true
end

-- argument: "" abre o bestiário; "nearby", "reset" e "status" são os do LootDex.
function LootDex.Open(argument)
    if not Load() or type(_G.QollyLootDex_Command) ~= "function" then
        return
    end
    argument = argument and strtrim(argument) or ""
    -- O painel do Qolly fica por cima (DIALOG); fecha para o bestiário aparecer inteiro.
    if _G.QollyOptions and _G.QollyOptions:IsShown() then
        _G.QollyOptions:Hide()
    end
    _G.QollyLootDex_Command(argument ~= "" and argument or "glossario")
end

-- Seus saques ---------------------------------------------------------------------------
-- Nenhuma base tem os drops dos bichos novos do Forever. Então o Qolly anota, sempre (mesmo
-- com o LootDex fechado), o que cai de cada bicho que você saqueia: quantos corpos abriu e
-- em quantos veio cada item. O LootDex mostra a chance que você viu. Corpo vazio não abre,
-- então a chance sai um pouco acima da real; e reabrir o mesmo corpo (esfolar, coletar)
-- não conta de novo.

local db
local counted = {}  -- [guid] = true: corpos já contados nesta sessão

local function Plain(value)
    if value == nil or (Qolly.IsSecret and Qolly.IsSecret(value)) then
        return nil
    end
    return value
end

local function NpcFromGuid(guid)
    guid = Plain(guid)
    if type(guid) ~= "string" then
        return nil
    end
    local kind, _, _, _, _, id = strsplit("-", guid)
    if kind ~= "Creature" then
        return nil
    end
    return tonumber(id)
end

local function Record()
    if not (db and GetLootSourceInfo and GetNumLootItems) then
        return
    end
    if IsFishingLoot and IsFishingLoot() then
        return
    end
    local corpses = {}  -- [guid] = { npc, items = {[item] = true} }
    for slot = 1, GetNumLootItems() do
        local link = Plain(GetLootSlotLink(slot))
        local item = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
        local sources = { GetLootSourceInfo(slot) }
        for at = 1, #sources, 2 do
            local guid = Plain(sources[at])
            local npc = NpcFromGuid(guid)
            if npc then
                local corpse = corpses[guid]
                if not corpse then
                    corpse = { npc = npc, items = {} }
                    corpses[guid] = corpse
                end
                if item then
                    corpse.items[item] = true
                end
            end
        end
    end
    local changed = false
    for guid, corpse in pairs(corpses) do
        if not counted[guid] then
            counted[guid] = true
            local row = db.observed[corpse.npc]
            if not row then
                row = { loots = 0, items = {} }
                db.observed[corpse.npc] = row
            end
            row.loots = row.loots + 1
            for item in pairs(corpse.items) do
                row.items[item] = (row.items[item] or 0) + 1
            end
            changed = true
        end
    end
    if changed and type(_G.QollyLootDex_Changed) == "function" then
        Qolly.Safe("lootdex", _G.QollyLootDex_Changed)
    end
end

-- Para o Qolly_LootDex: { loots = corpos abertos, items = {[item] = corpos com ele} } ou nil.
function QollyLootDex_Observed(npc)
    return db and db.observed and db.observed[npc] or nil
end

local events = CreateFrame("Frame")
pcall(events.RegisterEvent, events, "LOOT_OPENED")
events:SetScript("OnEvent", function()
    Qolly.Safe("lootdex: saque", Record)
end)

Qolly.RegisterModule("lootdex", {
    help = "[nearby] - bestiário do LootDex, por Urubudo: criaturas, drops, quests e onde ficam",
    init = function(saved)
        db = saved
        db.observed = db.observed or {}
    end,
    command = function(argument)
        LootDex.Open(argument)
    end,
})
