local access = HVM.Access

local function can_build(ply)
    if not IsValid(ply) or not ply:Alive() then return false end
    local class = HVM.Classes.ForPlayer(ply)
    return class and class.CanBuild == true and not ply.HVM_ChoosingTeam
end

function access.CanOpenMenu(ply)
    return access.HasSpawnMenuOverride(ply) or can_build(ply)
end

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
    if access.IsToolBlocked(ply,tool) then return false end
    if not access.HasSection(ply, "tools") then return false end
    if tool == "duplicator" and not access.HasSection(ply, "dupes") then return false end
    if access.HasSpawnMenuOverride(ply) then return true end
    if not can_build(ply) then return false end
    local class = HVM.Classes.ForPlayer(ply)
    return class.Tools and class.Tools[tool]
end

hook.Add("CanArmDupe", "HVM.Classes.Dupes", function(ply)
    if not can_tool(ply, "duplicator") then return false end
end)

hook.Add("CanTool", "HVM.Classes.Tools", function(ply, trace, tool)
    if not can_tool(ply, tool) then return false end
    if access.HasSpawnMenuOverride(ply) then return end
    local ent = trace.Entity
    if IsValid(ent) and not ent:IsWorld() and ent:GetCreator() ~= ply then return false end
end)

hook.Add("PhysgunPickup", "HVM.Classes.Physgun", function(ply, ent)
    if access.HasSpawnMenuOverride(ply) then return end
    if not can_build(ply) or ent:GetCreator() ~= ply then return false end
end)

hook.Add("CanProperty", "HVM.Classes.Properties", function(ply)
    if not access.HasSpawnMenuOverride(ply) then return false end
end)

hook.Add("CanPlayerSuicide", "HVM.Access.Suicide", function(ply)
    if not access.CanSuicide(ply) then return false end
end)
