HVM.Monsters = HVM.Monsters or {}

-- Use a volume rather than DrGBase's single camera ray. The volume includes
-- the near plane, preventing walls from becoming transparent at close range.
function HVM.Monsters.BodyView(body, ply)
    local preset = body.PossessionViews[1]
    local scale = body:GetModelScale()
    local offset = preset.offset or Vector(0,0,0)
    local anchor = body:WorldSpaceCenter()
    local focus = anchor + (body:PossessorForward()*offset.x
        + body:PossessorRight()*offset.y + body:PossessorUp()*offset.z)*scale
    local function clear_point(from, to)
        local tr = util.TraceHull({start=from, endpos=to, mins=Vector(-18,-18,-18),
            maxs=Vector(18,18,18), filter={ply,body}, mask=MASK_SOLID})
        if tr.StartSolid or tr.AllSolid then return from end
        return tr.Hit and tr.HitPos+tr.HitNormal*2 or to
    end
    focus = clear_point(anchor, focus)
    local desired = focus-body:PossessorNormal()*(preset.distance or 400)*scale
    return clear_point(focus, desired), ply:EyeAngles()
end

function HVM.Monsters.InstallBodyView(body)
    if body.HVM_ViewInstalled or not body.IsDrGNextbot or not isfunction(body.PossessorView) then return end
    local owner = body:GetPossessor()
    if HVM.Monsters.GetBody(owner) ~= body then return end
    local class = HVM.Classes.ForPlayer(owner)
    if not class or class.Adapter ~= "siren_head" then return end
    local original = body.PossessorView
    body.PossessorView = function(self)
        local ply = self:GetPossessor()
        if HVM.Monsters.GetBody(ply) == self then return HVM.Monsters.BodyView(self,ply) end
        return original(self)
    end
    body.HVM_ViewInstalled = true
end
