local _, LD = ...
local Catalog = {}
LD.StaticCatalog = Catalog

function Catalog.validId(id)
    return type(id) == "number" and id > 0 and id <= 2147483647 and id == math.floor(id)
end

function Catalog.new(data)
    local self = { data = data, rows = {}, names = {} }
    for id, record in pairs(data.Creatures) do
        self.rows[#self.rows + 1] = record
        self.names[id] = record.name:lower()
    end
    table.sort(self.rows, function(a, b)
        if a.name == b.name then return a.npcId < b.npcId end
        return a.name < b.name
    end)
    function self.getById(id)
        if Catalog.validId(id) then return data.Creatures[id] end
    end
    function self.search(query)
        query = (query or ""):lower():match("^%s*(.-)%s*$")
        if query == "" then return self.rows end
        local id = tonumber(query)
        if id then
            local row = self.getById(id)
            return row and { row } or {}
        end
        local rows = {}
        for _, row in ipairs(self.rows) do
            if self.names[row.npcId]:find(query, 1, true) then rows[#rows + 1] = row end
        end
        return rows
    end
    -- One selection cache. Full catalogue never rebuilt on nameplate events.
    local lastId, lastLoot
    function self.getLoot(id)
        if not Catalog.validId(id) then return {} end
        if id == lastId then return lastLoot end
        local record, result = self.getById(id), {}
        local function expand(method, templateId, path, seen)
            local key = method .. ":" .. templateId
            if seen[key] then return end -- corrupted snapshots fail safely
            seen[key] = true
            for _, row in ipairs(data.Loot[key] or {}) do
                local edge = {itemId=row[1], rawChance=row[2], groupId=row[3], minCountOrRef=row[4],
                    maxCount=row[5], conditionId=row[6], sourceId="cmangos", templateKey=key}
                if edge.minCountOrRef < 0 then
                    local nextPath = {}
                    for i, p in ipairs(path) do nextPath[i] = p end
                    nextPath[#nextPath + 1] = edge
                    expand("reference", -edge.minCountOrRef, nextPath, seen)
                else
                    edge.path, edge.method = path, method
                    if #path > 0 then edge.method = path[1].templateKey:match("^(%a+):") end
                    result[#result + 1] = edge
                end
            end
            seen[key] = nil
        end
        if record then
            for _, method in ipairs({"creature", "skinning", "pickpocketing"}) do
                local tid = (record.lootTemplates or {})[method]
                if tid then expand(method, tid, {}, {}) end
            end
        end
        -- Qolly: chances medidas no Forever (ForeverDB.net, Data/ForeverRates.lua) e nos seus
        -- saques (anotados pelo Qolly) por cima das do Classic; item que só o Forever ou você
        -- viu entra como drop novo.
        local forever = LD.ForeverRates and LD.ForeverRates[id]
        local mine = type(QollyLootDex_Observed) == "function" and QollyLootDex_Observed(id) or nil
        if mine and not ((mine.loots or 0) > 0 and type(mine.items) == "table") then mine = nil end
        if forever or mine then
            local present = {}
            local function annotate(edge)
                local rate = forever and forever[edge.itemId]
                if rate then
                    edge.foreverRate, edge.foreverSamples, edge.foreverSource = rate[1], rate[2], rate[3]
                end
                if mine then
                    edge.mineCount, edge.mineLoots = mine.items[edge.itemId] or 0, mine.loots
                end
            end
            for _, edge in ipairs(result) do
                if edge.method == "creature" then
                    annotate(edge)
                    present[edge.itemId] = true
                end
            end
            local function add(item, sourceId)
                if present[item] then return end
                present[item] = true
                local edge = { itemId=item, method="creature", path={}, sourceId=sourceId }
                annotate(edge)
                result[#result + 1] = edge
            end
            for item in pairs(forever or {}) do add(item, "foreverdb") end
            for item in pairs(mine and mine.items or {}) do add(item, "mine") end
        end
        lastId, lastLoot = id, result
        return result
    end
    -- Qolly: um saque novo foi anotado; a próxima leitura refaz a lista.
    function self.invalidate() lastId, lastLoot = nil, nil end
    return self
end
