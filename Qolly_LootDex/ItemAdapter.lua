local _, LD = ...
LD.ItemAdapter = {}

-- Pure offline filtering. Class compatibility is a Classic reference, not a
-- guarantee of learned skills, level, race or current equipability in Forever.
LD.ItemFilters = {}
local F=LD.ItemFilters
F.classes={{"WARRIOR","Guerreiro",1},{"PALADIN","Paladino",2},{"HUNTER","Caçador",3},
    {"ROGUE","Ladino",4},{"PRIEST","Sacerdote",5},{"SHAMAN","Xamã",7},
    {"MAGE","Mago",8},{"WARLOCK","Bruxo",9},{"DRUID","Druida",11}}
local weapons={WARRIOR={0,1,2,3,4,5,6,7,8,10,13,15,16,18,20},
    PALADIN={0,1,4,5,6,7,8,20},HUNTER={0,1,2,3,6,7,8,10,13,15,16,18,20},
    ROGUE={2,3,4,7,13,15,16,18,20},PRIEST={4,10,15,19,20},
    SHAMAN={0,1,4,5,10,13,15,20},MAGE={7,10,15,19,20},
    WARLOCK={7,10,15,19,20},DRUID={4,5,10,13,15,20}}
local armor={WARRIOR=4,PALADIN=4,HUNTER=3,ROGUE=2,PRIEST=1,SHAMAN=3,MAGE=1,WARLOCK=1,DRUID=2}
function F.classCompatible(item,token)
    local id
    for _,c in ipairs(F.classes) do if c[1]==token then id=c[3] end end
    if not id or type(item.allowableClass)~="number" then return nil end
    if item.allowableClass>=0 and math.floor(item.allowableClass/2^(id-1))%2==0 then return false end
    local kind,sub=item.classId,item.subclassId
    if kind==2 then
        for _,v in ipairs(weapons[token]) do if v==sub then return true end end
        return false
    elseif kind==4 and type(sub)=="number" then
        if sub>=1 and sub<=4 then return sub<=armor[token] end
        if sub==6 then return token=="WARRIOR" or token=="PALADIN" or token=="SHAMAN" end
        if sub==7 then return token=="PALADIN" end
        if sub==8 then return token=="DRUID" end
        if sub==9 then return token=="SHAMAN" end
        if sub==0 and item.inventoryType and item.inventoryType>0 then return true end
    end
    return nil
end
function F.matches(item,f)
    f=f or {}
    if f.quality~=nil and item.quality~=f.quality then return false end
    if f.kind=="equipment" and item.classId~=2 and item.classId~=4 then return false end
    if type(f.kind)=="number" and item.classId~=f.kind then return false end
    if f.subclass~=nil and item.subclassId~=f.subclass then return false end
    if f.slot and item.inventoryType~=f.slot then return false end
    local level=item[f.levelField or "requiredLevel"]
    if f.minLevel and (type(level)~="number" or level<f.minLevel) then return false end
    if f.maxLevel and (type(level)~="number" or level>f.maxLevel) then return false end
    if f.usable and F.classCompatible(item,f.playerClass)~=true then return false end
    return true
end

-- Client boundary: only readable scalar returns enter the bounded cache.
function LD.ItemAdapter.new(api, limit)
    local guard = LD.Adapter.new(api)
    local self = {cache={}, order={}, limit=limit or 256}
    function self.get(id)
        if not LD.StaticCatalog.validId(id) then return {} end
        if self.cache[id] then return self.cache[id] end
        local result, items = {}, api.C_Item or {}
        if type(items.GetItemInfo) == "function" then
            local ok, name, link, quality, _, _, _, _, _, _, icon = pcall(items.GetItemInfo, id)
            if ok then
                if guard.readable(name) and type(name)=="string" and name:find("%S") then result.name=name:gsub("|","||") end
                if guard.readable(quality) and type(quality)=="number" and quality>=0 and quality<=8 then result.quality=quality end
                if guard.readable(icon) and (type(icon)=="number" or type(icon)=="string") then result.icon=icon end
            end
        end
        if not result.icon then
            local icon = guard.read(items.GetItemIconByID, id)
            if type(icon)=="number" or type(icon)=="string" then result.icon=icon end
        end
        -- Missing entries are retried by the visible view, never negative-cached.
        if result.name and result.icon then
            if #self.order >= self.limit then self.cache[table.remove(self.order,1)]=nil end
            self.order[#self.order+1]=id; self.cache[id]=result
        end
        return result
    end
    return self
end
