local _, LD = ...
local Adapter = {}
LD.Adapter = Adapter

-- Only this module reads unit APIs. Guards precede type checks, equality,
-- string operations and table indexing on every client-supplied value.
function Adapter.new(api)
    local self = {}
    function self.readable(value)
        if type(api.issecretvalue) ~= "function" or type(api.canaccessvalue) ~= "function" then
            return false, "unsupported"
        end
        local ok, secret = pcall(api.issecretvalue, value)
        if not ok or secret ~= false then return false, "secret-or-inaccessible" end
        local accessible
        ok, accessible = pcall(api.canaccessvalue, value)
        if not ok or accessible ~= true then return false, "secret-or-inaccessible" end
        return true
    end
    function self.read(fn, ...)
        if type(fn) ~= "function" then return nil, "unsupported" end
        local ok, value = pcall(fn, ...)
        if not ok then return nil, "restricted" end
        local readable, reason = self.readable(value)
        if not readable then return nil, reason end
        return value
    end
    function self.token(value)
        if not self.readable(value) then return nil end
        if type(value) == "string" and value:match("^nameplate%d+$") then return value end
    end
    function self.playerClass()
        if type(api.UnitClass) ~= "function" then return nil end
        local ok, _, token = pcall(api.UnitClass, "player")
        if ok and self.readable(token) and type(token) == "string" then return token end
    end
    function self.observe(token)
        local snapshot = { status = "observed" }
        local plates = api.C_NamePlate
        if type(plates) == "table" then
            local frame, reason = self.read(plates.GetNamePlateForUnit, token)
            -- Never read, retain or mutate a nameplate frame.
            if not reason and frame == nil then return { status = "absent" } end
        end
        local guid, reason = self.read(api.UnitGUID, token)
        snapshot.reason = reason or "missing-guid"
        if type(guid) == "string" then
            -- Match the complete seven-field structure; only capture NPC ID.
            -- Server/spawn fields are deliberately not interpreted or retained.
            local digits = guid:match("^Creature%-[^%-]+%-[^%-]+%-[^%-]+%-[^%-]+%-(%d+)%-[^%-]+$")
            if digits then
                local id = tonumber(digits)
                if id and id > 0 and id <= 2147483647 and id == math.floor(id) then
                    snapshot.npcId, snapshot.reason = id, nil
                else
                    snapshot.reason = "invalid-guid"
                end
            elseif guid:match("^Player%-") or guid:match("^Pet%-") or guid:match("^Vehicle%-")
                or guid:match("^GameObject%-") then
                return { status = "excluded", reason = "non-creature" }
            else
                snapshot.reason = "invalid-guid"
            end
        end
        local name = self.read(api.UnitName, token)
        if type(name) == "string" and name ~= "" then
            -- Escape UI markup; keep only a bounded display value.
            snapshot.name = name:sub(1, 160):gsub("|", "||"):gsub("[%c]", " ")
        end
        local level = self.read(api.UnitLevel, token)
        if type(level) == "number" and level >= 0 and level <= 10000 and level == math.floor(level) then
            snapshot.level = level
        end
        local classification = self.read(api.UnitClassification, token)
        local allowed = { normal=true, elite=true, rare=true, rareelite=true, worldboss=true, trivial=true, minus=true }
        if type(classification) == "string" and allowed[classification] then snapshot.classification = classification end
        return snapshot
    end
    return self
end
