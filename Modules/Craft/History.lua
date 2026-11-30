-- Histórico das receitas: a cada scan da AH guarda, por receita, o custo dos mats, o
-- preço de venda e quantos estavam à venda. Serve para ver se uma receita continua
-- valendo com o tempo (o preço cai? a AH está enchendo?), e não só no scan de agora.
-- db.history[recipeID] = { {time, custo, venda (0 = fora da AH), à venda}, ... }
local _, Qolly = ...
local Craft = Qolly.Craft
local Prices = Craft.Prices

local History = {}
Craft.History = History

-- Por enquanto alquimia e culinária. A chave é o nome da profissão no livro de receitas.
History.PROFESSIONS = { ["Alquimia"] = true, ["Alchemy"] = true, ["Culinária"] = true, ["Cooking"] = true }
-- Registros por receita; os mais velhos saem primeiro.
local MAX_ENTRIES = 400
local AH_CUT = 0.95

local function Log()
    Craft.db.history = Craft.db.history or {}
    return Craft.db.history
end

-- Receitas das profissões acompanhadas, de todos os personagens, sem repetir.
local function TrackedRecipes()
    local list, seen = {}, {}
    for _, professions in pairs(Craft.db.book or {}) do
        for name, book in pairs(professions) do
            if History.PROFESSIONS[name] then
                for _, recipe in ipairs(book.recipes) do
                    if recipe.out and not seen[recipe.id] then
                        seen[recipe.id] = true
                        list[#list + 1] = recipe
                    end
                end
            end
        end
    end
    return list
end

-- Chamado ao fim de cada scan, depois de gravar os preços. Um item que não apareceu
-- neste scan entra com venda 0 e 0 à venda: esgotou, o que também interessa.
function History.Record()
    local scan = Craft.db.scanTime
    if not scan then
        return 0
    end
    local log, count = Log(), 0
    for _, recipe in ipairs(TrackedRecipes()) do
        local result = Craft.Professions.Evaluate(recipe)
        local row = Craft.db.prices[recipe.out]
        local fresh = row and row[3] == scan
        local entries = log[recipe.id] or {}
        log[recipe.id] = entries
        local last = entries[#entries]
        if not (last and last[1] == scan) then
            entries[#entries + 1] = {
                scan,
                math.floor(result.cost + 0.5),
                fresh and math.floor(row[1] + 0.5) or 0,
                fresh and row[2] or 0,
            }
            while #entries > MAX_ENTRIES do
                table.remove(entries, 1)
            end
            count = count + 1
        end
    end
    return count
end

function History.Entries(recipeID)
    return Craft.db.history and Craft.db.history[recipeID]
end

-- Lucro de um registro, ou nil quando o item não estava na AH.
function History.Profit(recipe, entry)
    if entry[3] <= 0 then
        return nil
    end
    return math.floor(entry[3] * (recipe.made or 1) * AH_CUT - entry[2] + 0.5)
end

-- Resumo para a conta: registros, desde quando, lucro médio/mín/máx e a tendência.
function History.Summary(recipe)
    local entries = History.Entries(recipe.id)
    if not entries or #entries == 0 then
        return nil
    end
    local sum, n, low, high, firstSale, lastSale
    sum, n = 0, 0
    for _, entry in ipairs(entries) do
        local profit = History.Profit(recipe, entry)
        if profit then
            sum, n = sum + profit, n + 1
            low = low and math.min(low, profit) or profit
            high = high and math.max(high, profit) or profit
            firstSale = firstSale or entry
            lastSale = entry
        end
    end
    return {
        count = #entries,
        since = entries[1][1],
        average = n > 0 and math.floor(sum / n + 0.5) or nil,
        low = low,
        high = high,
        empty = #entries - n,
        first = firstSale,
        last = lastSale,
    }
end

function History.Tracked(professionName)
    return History.PROFESSIONS[professionName] == true
end

-- /qolly craft historico: quantas receitas e registros há.
function History.Status()
    local recipes, entries = 0, 0
    for _, list in pairs(Craft.db.history or {}) do
        recipes = recipes + 1
        entries = entries + #list
    end
    return recipes, entries
end

-- O scan que já está gravado vira o primeiro ponto, sem esperar o próximo.
local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_ENTERING_WORLD")
loader:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    C_Timer.After(5, function()
        if Craft.db then
            Qolly.Safe("histórico", History.Record)
        end
    end)
end)
