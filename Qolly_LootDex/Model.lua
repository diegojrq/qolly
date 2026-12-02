local _, LD = ...
local Model = {}
LD.Model = Model

function Model.new()
    local self = { active = {}, catalog = {}, order = {}, generation = 0, limit = 500 }
    function self.remove(token) self.active[token] = nil end
    function self.clear() self.active = {} end
    function self.add(token, snapshot)
        if snapshot.status ~= "observed" then self.remove(token); return end
        local old = self.active[token]
        -- An inaccessible/new identity must never inherit the old verified ID.
        if not old or old.npcId ~= snapshot.npcId then
            self.generation = self.generation + 1
            old = { observationId = self.generation }
        end
        local row = {
            observationId = old.observationId, npcId = snapshot.npcId,
            name = snapshot.name, level = snapshot.level,
            classification = snapshot.classification, reason = snapshot.reason,
        }
        self.active[token] = row
        if row.npcId then
            if not self.catalog[row.npcId] then
                self.order[#self.order + 1] = row.npcId
                if #self.order > self.limit then self.catalog[table.remove(self.order, 1)] = nil end
            end
            self.catalog[row.npcId] = row
        end
        return row
    end
    function self.nearby()
        local rows = {}
        for _, row in pairs(self.active) do rows[#rows + 1] = row end
        table.sort(rows, function(a, b) return a.observationId < b.observationId end)
        return rows
    end
    function self.bestiary()
        local rows, seen = {}, {}
        for _, row in ipairs(self.nearby()) do
            if not row.npcId or not seen[row.npcId] then rows[#rows + 1] = row end
            if row.npcId then seen[row.npcId] = true end
        end
        for _, id in ipairs(self.order) do
            if not seen[id] then rows[#rows + 1] = self.catalog[id] end
        end
        return rows
    end
    function self.resolve(identity)
        if not identity then return nil end
        if identity.npcId then
            for _, row in ipairs(self.nearby()) do
                if row.npcId == identity.npcId then return row end
            end
            return self.catalog[identity.npcId]
        end
        for _, row in pairs(self.active) do
            if row.observationId == identity.observationId then return row end
        end
    end
    return self
end

-- Whitelist preferences into a fresh tree: no saved observation data survives.
function Model.preferences(input)
    local result = { schemaVersion = 1 }
    if type(input) ~= "table" or input.schemaVersion ~= 1 then input = {} end
    for _, key in ipairs({ "bestiary", "nearby" }) do
        local old = type(input[key]) == "table" and input[key] or {}
        local value = { shown = key == "nearby", x = key == "nearby" and 360 or 0, y = 0 }
        if type(old.shown) == "boolean" then value.shown = old.shown end
        for _, axis in ipairs({ "x", "y" }) do
            local n = old[axis]
            if type(n) == "number" and n == n and math.abs(n) <= 10000 then value[axis] = n end
        end
        result[key] = value
        if key == "bestiary" then
            value.filtersExpanded=old.filtersExpanded==true
            local tabs = {overview=true, loot=true, quests=true, locations=true, sources=true}
            value.tab = type(old.tab) == "string" and tabs[old.tab] and old.tab or "overview"
        end
    end
    return result
end
