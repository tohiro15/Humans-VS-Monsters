-- Shared, declarative classes. Register definitions after teams and before consumers.
HVM.Classes = {}
local classes, ordered = {}, {}
local dirty = false
local hintCache = setmetatable({}, {__mode="k"})

local function byOrder(a, b)
    if (a.Order or 100) ~= (b.Order or 100) then return (a.Order or 100) < (b.Order or 100) end
    return a.ID < b.ID
end

local function sorted()
    if dirty then
        table.sort(ordered, byOrder)
        dirty = false
    end
    return ordered
end

function HVM.Classes.Register(id, definition)
    assert(isstring(id) and #id > 0 and #id <= 32 and id:match("^[%w_]+$"), "Invalid class ID")
    assert(not classes[id], "Duplicate class ID: " .. id)
    assert(HVM.Teams.GetConfig(definition.Team), "Unknown class team")
    assert(not definition.EntityClass or definition.Backend ~= "player", "NPC class needs an explicit backend")
    assert(not definition.Abilities or #definition.Abilities <= 3, "At most three ability slots are supported")
    -- Precache before any player spawns: client PrecacheModel is a no-op.
    if SERVER and isstring(definition.Model) and definition.Model ~= "" then
        util.PrecacheModel(definition.Model)
    end
    definition.ID = id
    classes[id] = definition
    ordered[#ordered + 1] = definition
    dirty = true
end

function HVM.Classes.Get(id)
    return classes[id]
end

-- Selectable slots and extra fixed NPC controls share the same presentation.
-- Only Abilities have a Slot: Controls never enter the loadout protocol.
function HVM.Classes.ActionHints(definition)
    if not definition then return {} end
    if hintCache[definition] then return hintCache[definition] end
    local result = {}
    for slot, ability in ipairs(definition and definition.Abilities or {}) do
        result[#result+1] = {Slot=slot, Ability=ability}
    end
    for _, ability in ipairs(definition and definition.Controls or {}) do
        result[#result+1] = {Ability=ability}
    end
    -- Class files are immutable after registration; HUD consumes this every frame.
    hintCache[definition] = result
    return result
end

function HVM.Classes.List(teamID)
    local result = {}
    for _, definition in ipairs(sorted()) do
        if definition.Team == teamID and definition.Enabled ~= false then
            result[#result + 1] = definition
        end
    end
    return result
end

function HVM.Classes.Default(teamID)
    for _, definition in ipairs(sorted()) do
        if definition.Team == teamID and HVM.Classes.IsAvailable(definition) then return definition end
    end
end

-- Resolve late, after mounted addons have registered their entities.
function HVM.Classes.PreviewModel(definition)
    if not definition then return end
    if definition.Model then return definition.Model end
    local name = definition.EntityClass
    if not name or not scripted_ents.GetStored(name) then return end
    local model = scripted_ents.GetMember(name, "Models") or scripted_ents.GetMember(name, "Model")
    if istable(model) then model = model[1] end
    if isstring(model) and model ~= "" then return model end
end

-- TAB is visible regardless of PVS. The gameplay NW2 class is unchanged;
-- one atomic, bounded NW string carries the selected portrait for all clients.
if SERVER then
    function HVM.Classes.PublishSelection(ply,class,bodyModel)
        ply:SetNW2String("HVM.Class",class and class.ID or "")
        local value=""
        if class then
            local prefix=tostring(class.Team).."|"..class.ID.."|"
            local model=isstring(bodyModel) and bodyModel~="" and bodyModel~="models/error.mdl"
                and util.IsValidModel(bodyModel) and bodyModel or HVM.Classes.PreviewModel(class) or ""
            value=prefix..model
            -- Old NW strings have a small engine size limit, so a long custom
            -- model path falls back to the registry rather than being truncated.
            if #value>199 then value=prefix end
        end
        if ply:GetNWString("HVM.Portrait","")~=value then ply:SetNWString("HVM.Portrait",value) end
    end
end

function HVM.Classes.GetPortrait(ply)
    local value=ply:GetNWString("HVM.Portrait","")
    if isstring(value) and value~="" then
        local side,id,model=value:match("^(%d+)|([%w_]+)|(.*)$")
        if tonumber(side)==ply:Team() then
            local definition=HVM.Classes.Get(id)
            if definition and definition.Team~=ply:Team() then return nil,nil,"" end
            return definition,model,id,true
        end
        return nil,nil,""
    end
    -- Compatibility during AutoRefresh before an existing player respawns.
    local id=ply:GetNW2String("HVM.Class","")
    local definition=HVM.Classes.Get(id)
    if definition and definition.Team==ply:Team() then
        return definition,HVM.Classes.PreviewModel(definition),id
    end
    return nil,nil,""
end

function HVM.Classes.ForPlayer(ply)
    local definition = HVM.Classes.Get(ply:GetNW2String("HVM.Class", ""))
    if definition and definition.Team == ply:Team() then return definition end
    return HVM.Classes.Default(ply:Team())
end
