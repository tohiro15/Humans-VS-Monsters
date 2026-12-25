-- Shared, declarative classes. Register definitions after teams and before consumers.
-- Keep the namespace and registry stable across partial Lua reloads.
-- Other realm modules attach availability/manifest/loadout APIs to it.
HVM.Classes = HVM.Classes or {}
local registry=HVM.Classes._Registry
if not registry then
    registry={byID={},ordered={},configIDs={},dirty=false}
    -- Upgrade an already running pre-registry version without erasing its
    -- available class records. A later manifest/config replacement restores
    -- the complete configured set (including disabled definitions).
    if HVM.Classes.List then
        for _,side in ipairs(HVM.Teams.List()) do
            for _,definition in ipairs(HVM.Classes.List(side.ID)) do
                registry.byID[definition.ID]=definition
                registry.ordered[#registry.ordered+1]=definition
                registry.configIDs[definition.ID]=true
            end
        end
        registry.dirty=true
    end
    HVM.Classes._Registry=registry
end
local classes,ordered=registry.byID,registry.ordered
local hintCache = setmetatable({}, {__mode="k"})

local function byOrder(a, b)
    if (a.Order or 100) ~= (b.Order or 100) then return (a.Order or 100) < (b.Order or 100) end
    return a.ID < b.ID
end

local function sorted()
    if registry.dirty then
        table.sort(ordered, byOrder)
        registry.dirty = false
    end
    return ordered
end

local function validate(id,definition)
    assert(isstring(id) and #id > 0 and #id <= 32 and id:match("^[%w_]+$"), "Invalid class ID")
    assert(istable(definition),"Class must be a table")
    local order=definition.Order
    assert(order==nil or (isnumber(order) and order==order and math.abs(order)<math.huge),"Invalid class order")
    local side=HVM.Teams.GetConfig(definition.Team)
    assert(side and side.IsAdministrative~=true, "Unknown or administrative class team")
    assert(not definition.EntityClass or definition.Backend ~= "player", "NPC class needs an explicit backend")
    assert(not definition.Abilities or #definition.Abilities <= 3, "At most three ability slots are supported")
end
local function precache(definition)
    if SERVER and isstring(definition.Model) and definition.Model ~= "" then util.PrecacheModel(definition.Model) end
end
function HVM.Classes.Register(id, definition)
    validate(id,definition)
    assert(not classes[id], "Duplicate class ID: " .. id)
    precache(definition)
    definition.ID = id
    classes[id] = definition
    ordered[#ordered + 1] = definition
    registry.dirty = true
end

-- Config/manifest replacement is transactional: validate all definitions
-- and conflicts before swapping the lookup tables. Explicitly registered
-- runtime extensions are retained, and deleted config classes are removed.
function HVM.Classes.ReplaceConfigDefinitions(definitions)
    local nextByID,nextOrdered,nextIDs={},{},{}
    for _,definition in ipairs(ordered) do
        if not registry.configIDs[definition.ID] then
            nextByID[definition.ID]=definition
            nextOrdered[#nextOrdered+1]=definition
        end
    end
    for _,definition in ipairs(definitions) do
        local id=definition.ID
        validate(id,definition)
        assert(not nextByID[id],"Duplicate class ID: "..id)
        nextByID[id]=definition
        nextOrdered[#nextOrdered+1]=definition
        nextIDs[id]=true
    end
    table.sort(nextOrdered,byOrder) -- also validate ordering before commit
    for _,definition in ipairs(definitions) do precache(definition) end
    classes,ordered=nextByID,nextOrdered
    registry.byID,registry.ordered,registry.configIDs=classes,ordered,nextIDs
    registry.dirty=false
    hintCache=setmetatable({},{__mode="k"})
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
    -- Authoritative overhead role, independent of the client's class
    -- manifest. Store side, ID, NPC flag and configured title atomically;
    -- labels must not guess a default class after a partial Lua refresh.
    function HVM.Classes.PublishNameplateRole(ply,class)
        local value=""
        if class and isstring(class.Name) and class.Name~="" then
            local prefix=tostring(class.Team).."|"..class.ID.."|"..(class.EntityClass and "1" or "0").."|"
            -- Match only ASCII control bytes; locale-specific %c may split UTF-8.
            local label=class.Name:gsub("[%z\1-\31\127]"," ")
            if #prefix+#label>199 then
                local count=utf8 and utf8.len(label)
                if count then
                    local original=label
                    while #prefix+#label>199 and count>0 do
                        count=count-1
                        label=utf8.sub(original,1,count)
                    end
                else label="" end
            end
            if label~="" then value=prefix..label end
        end
        if ply:GetNWString("HVM.NameplateRole","")~=value then ply:SetNWString("HVM.NameplateRole",value) end
    end

    function HVM.Classes.PublishSelection(ply,class,bodyModel)
        ply:SetNW2String("HVM.Class",class and class.ID or "")
        HVM.Classes.PublishNameplateRole(ply,class)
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

    -- Seed the new role for existing players after a gamemode refresh, rather
    -- than forcing a respawn or overwriting their actual portrait/body model.
    local function refresh_nameplate_roles()
        for _,ply in ipairs(player.GetAll()) do
            if IsValid(ply) then
                local class=HVM.Classes.Get(ply.HVM_ClassID or ply:GetNW2String("HVM.Class",""))
                if class and class.Team==ply:Team() then HVM.Classes.PublishNameplateRole(ply,class)
                elseif not HVM.Teams.GetConfig(ply:Team()) then HVM.Classes.PublishNameplateRole(ply,nil) end
                -- An empty class registry during partial refresh is temporary;
                -- don't erase a previously authoritative selected label.
            end
        end
    end
    HVM.Events.Add("CoreInitialized","HVM.Classes.NameplateRoles",refresh_nameplate_roles)
    hook.Add("OnReloaded","HVM.Classes.NameplateRoles",refresh_nameplate_roles)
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

function HVM.Classes.GetNameplateRole(ply)
    local role=ply:GetNWString("HVM.NameplateRole","")
    if isstring(role) and role~="" then
        local side,id,npc,label=role:match("^(%d+)|([%w_]+)|([01])|(.*)$")
        if tonumber(side)~=ply:Team() or not label or label=="" then return "",nil end
        -- During a same-side transition, two replicated snapshots can arrive
        -- in different frames. Hide a mismatched title, never show old role.
        local _,_,portraitID,authoritative=HVM.Classes.GetPortrait(ply)
        if authoritative and portraitID~=id then return "",npc=="1" end
        return label,npc=="1",id
    end
    -- Compatibility with old server snapshots: exact matching selected role
    -- only; ForPlayer's team-default fallback isn't a presentation fact.
    local class=HVM.Classes.GetPortrait(ply)
    if class and class.Team==ply:Team() then return class.Name or "",class.EntityClass~=nil,class.ID end
    return "",nil
end

function HVM.Classes.ForPlayer(ply)
    local definition = HVM.Classes.Get(ply:GetNW2String("HVM.Class", ""))
    if definition and definition.Team == ply:Team() then return definition end
    return HVM.Classes.Default(ply:Team())
end
