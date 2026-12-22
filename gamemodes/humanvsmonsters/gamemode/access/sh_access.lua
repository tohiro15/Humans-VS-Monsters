HVM.Access = HVM.Access or {}
HVM.Access.SpawnMenuPermission = "hvm_spawnmenu"

function HVM.Access.HasSpawnMenuOverride(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return false end
    if sam and sam.permissions then
        return sam.permissions.exists(HVM.Access.SpawnMenuPermission)
            and isfunction(ply.HasPermission)
            and ply:HasPermission(HVM.Access.SpawnMenuPermission) == true
    end
    -- Keep standalone development usable when SAM is not installed.
    return ply:IsAdmin()
end
