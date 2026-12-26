local access = HVM.Access
local function suspended(ply)
    local duty=HVM.AdminDuty
    return duty and (duty.IsSuspended(ply) or duty.IsAdministrative(ply) and duty.IsRestricted(ply)) or false
end

local function round_blocked(ply)
    local round=HVM.Round
    if SERVER and round and round.CanInteract then return not round.CanInteract(ply) end
    if CLIENT and round and round.CanClientInteract then return not round.CanClientInteract(ply) end
    return false
end

-- Call only after the round and duty gates. Keep their decision local
-- to this hook invocation so changes in restrictions take effect immediately.
local function builder_class(ply)
    if not IsValid(ply) or not ply:Alive() or ply.HVM_ChoosingTeam then return end
    local class=HVM.Classes.ForPlayer(ply)
    if class and class.CanBuild==true then return class end
end

function access.CanOpenMenu(ply)
    return not suspended(ply) and not round_blocked(ply) and (access.HasSpawnMenuOverride(ply) or builder_class(ply)~=nil)
end

-- For ordinary players the only entity property is removing their own
-- registered, pristine construction. Client ownership is display-only:
-- server always consults its live building registry, not client/NW data.
function access.CanContextProperty(ply,property,ent)
    if suspended(ply) or round_blocked(ply) then return false end
    if access.HasContextMenu(ply) then return true end
    if HVM.Config.QMenu.ContextOwnPropRemove==false
        or (property~="remover" and property~="remove")
        or not builder_class(ply) or not IsValid(ent) or ent:IsPlayer() then return false end
    if CLIENT then
        return ent:GetNW2Entity("HVM.PropOwner")==ply
            and not ent:GetNW2Bool("HVM.PropRemovalLocked",false)
    end
    return HVM.Building and HVM.Building.IsOwnedProp(ply,ent)
        and not HVM.Building.IsRemovalLocked(ent) or false
end

-- Denials only: native Sandbox, SAM Jail and damaged prop vetoes still apply.
hook.Add("CanProperty","HVM.Classes.Properties",function(ply,property,ent)
    if not access.CanContextProperty(ply,property,ent) then return false end
end)

-- The entity property editor has a separate native editvariable network
-- path. Enforce C permission on it too; let base/SAM decide allowed edits.
hook.Add("CanEditVariable","HVM.ContextMenu.EditVariable",function(_,ply)
    if suspended(ply) or round_blocked(ply) or not access.HasContextMenu(ply) then return false end
end)

if CLIENT then
    hook.Add("SpawnMenuOpen", "HVM.Classes.BuildMenu", function()
        if not access.CanOpenMenu(LocalPlayer()) then return false end
    end)
    return
end

-- SAM's default Spawning hooks also handle these events. QMenu owns the
-- section check, while Sandbox still enforces limits and SAM checks admin SWEPs.
access.SpawnSections = {
    PlayerSpawnSENT = "entities", PlayerSpawnNPC = "npcs", PlayerSpawnVehicle = "vehicles",
    PlayerGiveSWEP = "weapons", PlayerSpawnSWEP = "weapons",
}

access.ManagedSpawnEvents = {PlayerSpawnObject=true,PlayerSpawnProp=true,PlayerSpawnRagdoll=true,PlayerSpawnEffect=true}
for event in pairs(access.SpawnSections) do access.ManagedSpawnEvents[event]=true end

-- Denials only: successful checks must still reach Sandbox limits and other hooks.
-- SAM calls this same gate before its own early-return spawning handlers.
function access.CheckSandboxSpawn(event, ply, argument)
    if not access.CanOpenMenu(ply) then return false end
    if event=="PlayerSpawnProp" and HVM.Building and not HVM.Building.CanSpawn(ply) then return false end
    local section = access.SpawnSections[event]
    if section then
        if (section == "npcs" or section == "entities") and isstring(argument)
            and (list.GetEntry("DrGBaseNextbots",argument) or list.GetEntry("DrGBaseSpawners",argument)) then
            section="drgbase"
        end
        if not access.HasSection(ply,section) then return false end
    elseif not access.CanSpawnModel(ply,argument) then return false end
end
for event in pairs(access.ManagedSpawnEvents) do
    hook.Add(event,"HVM.Classes.RestrictSpawn",function(ply,argument)
        return access.CheckSandboxSpawn(event,ply,argument)
    end)
end

local function can_tool(ply, tool)
    if suspended(ply) or round_blocked(ply) or access.IsToolBlocked(ply,tool) then return false end
    if not access.HasSection(ply, "tools") then return false end
    if tool == "duplicator" and not access.HasSection(ply, "dupes") then return false end
    if access.HasSpawnMenuOverride(ply) then return true,true end
    local class=builder_class(ply)
    return class and class.Tools and class.Tools[tool],false
end

hook.Add("CanArmDupe", "HVM.Classes.Dupes", function(ply)
    if not can_tool(ply, "duplicator") then return false end
end)

hook.Add("CanTool", "HVM.Classes.Tools", function(ply, trace, tool)
    local allowed,override=can_tool(ply,tool)
    if not allowed then return false end
    if override then return end
    local ent = trace.Entity
    if IsValid(ent) and not ent:IsWorld() and ent:GetCreator() ~= ply then return false end
end)

hook.Add("PhysgunPickup", "HVM.Classes.Physgun", function(ply, ent)
    if suspended(ply) or round_blocked(ply) then return false end
    if access.HasSpawnMenuOverride(ply) then return end
    if not builder_class(ply) or ent:GetCreator() ~= ply then return false end
end)

hook.Add("CanPlayerSuicide", "HVM.Access.Suicide", function(ply)
    if round_blocked(ply) or not access.CanSuicide(ply) then return false end
end)
