local _, LD = ...

-- Optional, generated private tables. Never mutate the public Classic snapshot.
function LD.WithLocalData(catalog, extra)
    if type(extra)~="table" or extra.schemaVersion~=1 then return catalog end
    local base = catalog
    local data = {}
    for k,v in pairs(base.data) do data[k]=v end
    for _,kind in ipairs({"Creatures","Items","Quests"}) do
        data[kind]={}
        for id,row in pairs(base.data[kind]) do data[kind][id]=row end
        for id,row in pairs(extra[kind] or {}) do
            if LD.StaticCatalog.validId(id) then
                local merged, sources = {}, {}
                for k,v in pairs(data[kind][id] or {}) do merged[k]=v; sources[k]="wff" end
                for k,v in pairs(row) do merged[k]=v; sources[k]=(row.fieldSources or {})[k] or row.sourceId end
                merged.fieldSources=sources
                if kind=="Creatures" then merged.name=merged.name or ("NPC #"..id) end
                data[kind][id]=merged
            end
        end
    end
    data.LocalSources=extra.Sources or {}
    data.QuestRelations={}
    for id,rows in pairs(base.data.QuestRelations) do data.QuestRelations[id]=rows end
    for id,rows in pairs(extra.QuestRelations or {}) do
        local merged={}
        for _,r in ipairs(data.QuestRelations[id] or {}) do merged[#merged+1]=r end
        for _,r in ipairs(rows) do merged[#merged+1]={r.questId,r.kind,0,0,sourceId=r.sourceId,note=r.note} end
        data.QuestRelations[id]=merged
    end
    local self = LD.StaticCatalog.new(data)
    local lastId, lastLoot
    function self.getLoot(id)
        if not LD.StaticCatalog.validId(id) then return {} end
        if lastId==id then return lastLoot end
        local rows, preferred = {}, {}
        for _,edge in ipairs((extra.Loot or {})[id] or {}) do
            local copy={}
            for k,v in pairs(edge) do copy[k]=v end
            copy.path={}; rows[#rows+1]=copy
            preferred[edge.method..":"..edge.itemId]=true
        end
        for _,edge in ipairs(base.getLoot(id)) do
            if not preferred[edge.method..":"..edge.itemId] then rows[#rows+1]=edge end
        end
        lastId,lastLoot=id,rows
        return rows
    end
    self.base=base
    return self
end
