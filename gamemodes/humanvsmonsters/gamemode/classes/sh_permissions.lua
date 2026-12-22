local function can_build(ply)
    if not IsValid(ply) or not ply:Alive() then return false end
    local class = HVM.Classes.ForPlayer(ply)
    return class and class.CanBuild == true and not ply.HVM_ChoosingTeam
end

if CLIENT then
    hook.Add("SpawnMenuOpen", "HVM.Classes.BuildMenu", function()
        local ply = LocalPlayer()
        if not HVM.Access.HasSpawnMenuOverride(ply) and not can_build(ply) then return false end
    end)
end

if SERVER then
    hook.Add("PlayerSpawnProp", "HVM.Classes.Props", function(ply)
        if not HVM.Access.HasSpawnMenuOverride(ply) and not can_build(ply) then return false end
    end)
    for _, event in ipairs({ "PlayerSpawnSENT", "PlayerSpawnSWEP", "PlayerGiveSWEP",
        "PlayerSpawnNPC", "PlayerSpawnVehicle", "PlayerSpawnRagdoll", "PlayerSpawnEffect" }) do
        hook.Add(event, "HVM.Classes.RestrictSpawn", function(ply)
            if not HVM.Access.HasSpawnMenuOverride(ply) then return false end
        end)
    end
    hook.Add("CanTool", "HVM.Classes.Tools", function(ply, trace, tool)
        if HVM.Access.HasSpawnMenuOverride(ply) then return end
        local class = HVM.Classes.ForPlayer(ply)
        if not can_build(ply) or not class.Tools or not class.Tools[tool] then return false end
        local ent = trace.Entity
        if IsValid(ent) and not ent:IsWorld() and ent:GetCreator() ~= ply then return false end
    end)
    hook.Add("PhysgunPickup", "HVM.Classes.Physgun", function(ply, ent)
        if HVM.Access.HasSpawnMenuOverride(ply) then return end
        if not can_build(ply) or ent:GetCreator() ~= ply then return false end
    end)
    hook.Add("CanProperty", "HVM.Classes.Properties", function(ply)
        if not HVM.Access.HasSpawnMenuOverride(ply) then return false end
    end)
end
