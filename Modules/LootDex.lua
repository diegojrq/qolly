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
    _G.QollyLootDex_Command(argument ~= "" and argument or "glossario")
end

Qolly.RegisterModule("lootdex", {
    help = "[nearby] - bestiário do LootDex, por Urubudo: criaturas, drops, quests e onde ficam",
    command = function(argument)
        LootDex.Open(argument)
    end,
})
