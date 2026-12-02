-- Pegar antes de ir: para uma zona (a aberta no mapa), as missões que você pode pegar
-- agora FORA dela e que mandam para ela (a missão é da zona, tem objetivo lá ou é
-- entregue lá). Serve para limpar o caminho: passar nos NPCs antes de viajar.
--
-- Os dados vêm do banco do Questie (LibQuestieDB e os módulos QuestieDB/ZoneDB),
-- lidos em tempo de jogo. Sem o Questie, fica quieto. A busca percorre todas as missões
-- do banco em partes, alguns quadros por vez, e guarda o resultado até algo mudar
-- (nível, missão entregue ou aceita).
local _, Qolly = ...

local Leads = {}
Qolly.ZoneLeads = Leads

-- Missões checadas por quadro.
local BATCH = 200
-- Mostra também as que liberam até este tanto de níveis acima do seu.
local LEVEL_AHEAD = 2
-- Itens de objetivo: quantos bichos/objetos que dropam olhar (alguns têm dezenas).
local DROP_LIMIT = 8

local cache = {}       -- [areaId] = resultado pronto
local running          -- busca em andamento: { area, map, ids, index, list, waiting }
local stamp = 0        -- muda quando algo invalida o cache

local function Plain(value)
    if value == nil or (Qolly.IsSecret and Qolly.IsSecret(value)) then
        return nil
    end
    return value
end

local function Module(name)
    local loader = _G.QuestieLoader
    if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then
        return nil
    end
    local ok, module = pcall(loader.ImportModule, loader, name)
    return ok and type(module) == "table" and module or nil
end

-- Banco do Questie pronto para uso: lib, QuestieDB, ZoneDB. nil sem Questie ou antes
-- dele terminar de carregar.
local function Sources()
    local lib = _G.LibQuestieDB
    if not (Qolly.HasAddon("Questie") and type(lib) == "table" and lib.Quest and lib.Npc and lib.Object) then
        return nil
    end
    local questieDB, zoneDB = Module("QuestieDB"), Module("ZoneDB")
    if not (questieDB and zoneDB and type(questieDB.QuestPointers) == "table"
        and type(questieDB.IsDoable) == "function" and zoneDB.GetAreaIdByUiMapId) then
        return nil
    end
    return lib, questieDB, zoneDB
end

function Leads.Available()
    return Sources() ~= nil
end

local function Get(entity, id, field)
    local ok, value = pcall(entity.Get, id, field)
    return ok and value or nil
end

-- Zona do Questie (AreaTable) de um mapa do jogo; só zonas (não continente).
function Leads.AreaForMap(map)
    local _, _, zoneDB = Sources()
    if not (zoneDB and type(map) == "number") then
        return nil
    end
    local info = C_Map.GetMapInfo(map)
    if not info or (Enum.UIMapType and info.mapType ~= Enum.UIMapType.Zone) then
        return nil
    end
    local ok, area = pcall(zoneDB.GetAreaIdByUiMapId, zoneDB, map)
    return ok and type(area) == "number" and area > 0 and area or nil
end

local function MapForArea(zoneDB, area)
    local ok, map = pcall(zoneDB.GetUiMapIdByAreaId, zoneDB, area)
    return ok and type(map) == "number" and map or nil
end

local function SpawnsIn(spawns, area)
    return type(spawns) == "table" and type(spawns[area]) == "table" and #spawns[area] > 0
end

-- Algum dos bichos (ou objetos) tem spawn na zona?
local function AnyIn(entity, ids, area, limit)
    if type(ids) ~= "table" then
        return false
    end
    for index, id in ipairs(ids) do
        if limit and index > limit then
            break
        end
        if SpawnsIn(Get(entity, id, "spawns"), area) then
            return true
        end
    end
    return false
end

-- Por que a missão manda para a zona: "zona", "objetivo", "entrega" ou nil.
local function Reason(lib, id, area)
    local finished = Get(lib.Quest, id, "finishedBy")
    if type(finished) == "table" and (AnyIn(lib.Npc, finished[1], area) or AnyIn(lib.Object, finished[2], area)) then
        return "entrega"
    end
    local objectives = Get(lib.Quest, id, "objectives")
    if type(objectives) == "table" then
        for _, objective in ipairs(objectives[1] or {}) do
            if SpawnsIn(Get(lib.Npc, objective[1], "spawns"), area) then
                return "objetivo"
            end
        end
        for _, objective in ipairs(objectives[2] or {}) do
            if SpawnsIn(Get(lib.Object, objective[1], "spawns"), area) then
                return "objetivo"
            end
        end
        for _, objective in ipairs(objectives[5] or {}) do
            if AnyIn(lib.Npc, objective[1], area, DROP_LIMIT) then
                return "objetivo"
            end
        end
        if lib.Item then
            for _, objective in ipairs(objectives[3] or {}) do
                if AnyIn(lib.Npc, Get(lib.Item, objective[1], "npcDrops"), area, DROP_LIMIT)
                    or AnyIn(lib.Object, Get(lib.Item, objective[1], "objectDrops"), area, DROP_LIMIT) then
                    return "objetivo"
                end
            end
        end
    end
    local trigger = Get(lib.Quest, id, "triggerEnd")
    if type(trigger) == "table" and SpawnsIn(trigger[2], area) then
        return "objetivo"
    end
    if Get(lib.Quest, id, "zoneOrSort") == area then
        return "zona"
    end
end

-- Quem dá a missão fora da zona: { name, map, x, y } (x, y de 0 a 1), ou nil quando
-- ela começa na própria zona, num item ou num lugar que o banco não conhece.
local function Starter(lib, questieDB, zoneDB, id, area)
    local started = Get(lib.Quest, id, "startedBy")
    if type(started) ~= "table" then
        return nil
    end
    local best
    local function Try(entity, ids, npc)
        for _, giver in ipairs(type(ids) == "table" and ids or {}) do
            local spawns = Get(entity, giver, "spawns")
            if SpawnsIn(spawns, area) then
                return true -- pega aqui mesmo
            end
            local friendly = true
            if npc and questieDB.IsFriendlyToPlayer then
                local ok, result = pcall(questieDB.IsFriendlyToPlayer, Get(entity, giver, "friendlyToFaction"))
                friendly = not ok or result
            end
            if friendly and not best and type(spawns) == "table" then
                for spawnArea, points in pairs(spawns) do
                    local point = points[1]
                    local map = MapForArea(zoneDB, spawnArea)
                    if map and point and point[1] and point[1] >= 0 and point[2] >= 0 then
                        best = { name = Plain(Get(entity, giver, "name")) or "?", map = map,
                            x = point[1] / 100, y = point[2] / 100, npc = npc }
                        break
                    end
                end
            end
        end
    end
    if Try(lib.Npc, started[1], true) or Try(lib.Object, started[2], false) then
        return nil
    end
    return best
end

local function InLog(id)
    local index = C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(id)
    return index ~= nil and index > 0
end

-- Checa uma missão; devolve a entrada da lista ou nil.
local function Check(lib, questieDB, zoneDB, id, area, level)
    local required = Get(lib.Quest, id, "requiredLevel") or 1
    if required > level + LEVEL_AHEAD then
        return nil
    end
    local questLevel = Get(lib.Quest, id, "questLevel")
    if questLevel and questLevel > 0 and questieDB.IsTrivial then
        local ok, trivial = pcall(questieDB.IsTrivial, questLevel)
        if ok and trivial then
            return nil
        end
    end
    local ok, doable = pcall(questieDB.IsDoable, id)
    if not (ok and doable) or InLog(id) then
        return nil
    end
    local reason = Reason(lib, id, area)
    if not reason then
        return nil
    end
    local start = Starter(lib, questieDB, zoneDB, id, area)
    if not start then
        return nil
    end
    local name = Plain(Get(lib.Quest, id, "name"))
        or Plain(C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(id)) or ("#" .. id)
    local mapInfo = C_Map.GetMapInfo(start.map)
    start.zone = mapInfo and Plain(mapInfo.name) or "?"
    return {
        id = id,
        name = name,
        level = (questLevel and questLevel > 0) and questLevel or required,
        required = required,
        reason = reason,
        start = start,
        lead = true,
    }
end

local function Finish()
    local job = running
    running = nil
    table.sort(job.list, function(a, b)
        if a.start.zone ~= b.start.zone then
            return a.start.zone < b.start.zone
        end
        if a.level ~= b.level then
            return a.level < b.level
        end
        return a.name < b.name
    end)
    cache[job.area] = { list = job.list, stamp = job.stamp }
    for _, callback in ipairs(job.waiting) do
        Qolly.Safe("pegar antes de ir", callback)
    end
end

local function Step(job)
    -- Outra busca tomou o lugar (o mapa mudou de zona): esta para.
    if running ~= job then
        return
    end
    local lib, questieDB, zoneDB = Sources()
    if not lib or job.stamp ~= stamp then
        running = nil
        return
    end
    local level = UnitLevel("player") or 1
    local last = math.min(job.index + BATCH - 1, #job.ids)
    for index = job.index, last do
        local entry = Check(lib, questieDB, zoneDB, job.ids[index], job.area, level)
        if entry then
            job.list[#job.list + 1] = entry
        end
    end
    job.index = last + 1
    if job.index > #job.ids then
        Finish()
    else
        C_Timer.After(0, function()
            Qolly.Safe("pegar antes de ir", Step, job)
        end)
    end
end

-- Lista para a zona do Questie `area`: a lista pronta, ou nil enquanto busca (chama
-- `onReady` quando terminar).
function Leads.Get(area, onReady)
    local hit = cache[area]
    if hit and hit.stamp == stamp then
        return hit.list
    end
    local _, questieDB = Sources()
    if not questieDB then
        return nil
    end
    if running and running.area == area and running.stamp == stamp then
        if onReady then
            running.waiting[#running.waiting + 1] = onReady
        end
        return nil
    end
    local ids = {}
    for id in pairs(questieDB.QuestPointers) do
        ids[#ids + 1] = id
    end
    local job = { area = area, ids = ids, index = 1, list = {}, waiting = { onReady }, stamp = stamp }
    running = job
    C_Timer.After(0, function()
        Qolly.Safe("pegar antes de ir", Step, job)
    end)
    return nil
end

function Leads.Invalidate()
    stamp = stamp + 1
    cache = {}
end

local events = CreateFrame("Frame")
events:RegisterEvent("QUEST_TURNED_IN")
events:RegisterEvent("QUEST_ACCEPTED")
events:RegisterEvent("QUEST_REMOVED")
events:RegisterEvent("PLAYER_LEVEL_UP")
events:SetScript("OnEvent", function()
    Leads.Invalidate()
end)
