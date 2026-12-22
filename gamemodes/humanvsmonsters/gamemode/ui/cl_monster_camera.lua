-- Camera presentation only. Attack traces must still originate on the server.
hook.Add("Think", "HVM.Monster.BodyCamera", function()
    local body = HVM.Monsters.GetBody(LocalPlayer())
    if IsValid(body) then HVM.Monsters.InstallBodyView(body) end
end)
hook.Add("CalcView", "HVM.Monster.Camera", function(ply, origin, angles, fov)
    if not IsValid(ply) or not ply:Alive() or ply:InVehicle()
        or (HVM.TeamPicker and HVM.TeamPicker.IsOpen) then return end
    local class = HVM.Classes.ForPlayer(ply)
    if not class or class.EntityClass or not class.ThirdPerson then return end
    local config = class.ThirdPerson
    local target = origin + Vector(0, 0, config.Height or 0)
    local trace = util.TraceHull({
        start = origin,
        endpos = target - angles:Forward() * (config.Distance or 150)
            + angles:Right() * (config.Shoulder or 0),
        mins = Vector(-12, -12, -12), maxs = Vector(12, 12, 12),
        filter = ply, mask = MASK_SOLID
    })
    return { origin = trace.HitPos, angles = angles, fov = fov, drawviewer = true }
end)
hook.Add("PreDrawViewModel", "HVM.Monster.HideHands", function(_, ply)
    local class = HVM.Classes.ForPlayer(ply)
    if class and class.ThirdPerson then return true end
end)
