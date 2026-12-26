-- SAM is the authority for punishments; HVM only releases its own controller
-- or holds its real body. No SAM flags, walls, timers or exclusivity are changed.
local duty,monsters=HVM.AdminDuty,HVM.Monsters
local observed=duty.RoundRestrictions or setmetatable({},{__mode="k"})
duty.RoundRestrictions=observed
local frozenBodies=monsters.RestrictedBodies or setmetatable({},{__mode="k"})
monsters.RestrictedBodies=frozenBodies

local function active_body(ply)
    local session=IsValid(ply) and ply.HVM_BodySession
    if not session or not session.linked or session.dying then return end
    local body=session.body
    if not IsValid(body) or body:IsMarkedForDeletion() or body.HVM_BodyOwner~=ply then return end
    return body,session
end
local function round_hold(ply,body)
    local round=HVM.Round
    local hold=round and round.Space and round.Space.GetHold and round.Space.GetHold(ply)
    if hold and hold.Entity==body and hold.Serial==ply.HVM_SpawnSerial then return hold end
end
local function hold_body(ply,inherited)
    local body,session=active_body(ply)
    if not body then frozenBodies[ply]=nil;return false end
    local old=session.RestrictionHold
    if not old then
        local space=inherited or round_hold(ply,body)
        old={Body=body,MoveType=space and space.MoveType or body:GetMoveType(),Anchor=body:GetPos()}
        session.RestrictionHold=old
    end
    frozenBodies[ply]=session
    if body:GetMoveType()~=MOVETYPE_NONE then body:SetMoveType(MOVETYPE_NONE) end
    if body.IsDrGNextbot and monsters.DrG and monsters.DrG.ClearRoundInput then
        monsters.DrG.ClearRoundInput(body)
    end
    if body.loco then body.loco:SetVelocity(Vector(0,0,0))
    elseif body.SetLocalVelocity then body:SetLocalVelocity(Vector(0,0,0)) end
    -- Keep native root motion or external force on the actual body from
    -- escaping the freeze. Do not teleport through occupied geometry.
    if body:GetPos():DistToSqr(old.Anchor)>1 then
        local mins,maxs=body:GetCollisionBounds()
        if monsters.HasRoom(body,ply,old.Anchor,mins,maxs) then body:SetPos(old.Anchor)
        elseif monsters.HasRoom(body,ply,body:GetPos(),mins,maxs) then old.Anchor=body:GetPos() end
    end
    return true
end
function monsters.RestrictedMoveType(ply,body)
    local session=IsValid(ply) and ply.HVM_BodySession
    local hold=session and session.RestrictionHold
    if hold and hold.Body==body then return hold.MoveType end
end
function monsters.ReapplyRestrictedHold(ply,inherited)
    if not duty.IsFrozen(ply) then return false end
    if inherited and inherited.Entity==ply then ply:Lock();return true end
    return hold_body(ply,inherited)
end
local function release_hold(ply)
    local body,session=active_body(ply)
    frozenBodies[ply]=nil
    if not session then return end
    local old=session.RestrictionHold
    if not old or old.Body~=body then return end
    session.RestrictionHold=nil
    local space=round_hold(ply,body)
    if space then
        -- Round hold still owns movement; it must later restore the native
        -- value, not MOVETYPE_NONE captured during the SAM hold.
        space.MoveType=old.MoveType
        return
    end
    if body:GetMoveType()==MOVETYPE_NONE then body:SetMoveType(old.MoveType) end
end
function monsters.ReleaseRestrictedBody(ply)
    if not IsValid(ply) or not duty.IsRestricted(ply) then return false end
    if not ply.HVM_BodySession then return false end
    local pos=ply:GetPos()
    frozenBodies[ply]=nil
    monsters.Cleanup(ply) -- clears the session before release/remove callbacks
    if duty.IsJailed(ply) and isvector(ply.sam_jail_pos) then pos=ply.sam_jail_pos end
    if isvector(pos) then ply:SetPos(pos) end
    if duty.IsFrozen(ply) then ply:Lock() end
    return true
end
function duty.SuspendRoundRestricted(ply)
    if not IsValid(ply) or not duty.IsRestricted(ply) then return false end
    local pos=ply:GetPos()
    monsters.ReleaseRestrictedBody(ply)
    -- Exit only HVM's observer camera, without spawning or killing a player.
    if ply.UnSpectate then ply:UnSpectate() end
    ply:StripWeapons();ply:RemoveAllAmmo()
    ply:GodDisable();ply:SetNoTarget(false);ply:SetNotSolid(false)
    ply:SetNoDraw(false);ply:DrawShadow(true);ply:SetCollisionGroup(COLLISION_GROUP_PLAYER)
    if ply.DrawViewModel then ply:DrawViewModel(true) end
    if ply.DrawWorldModel then ply:DrawWorldModel(true) end
    if duty.IsFrozen(ply) then ply:Lock() else ply:SetMoveType(MOVETYPE_WALK) end
    if duty.IsJailed(ply) and isvector(ply.sam_jail_pos) then pos=ply.sam_jail_pos end
    if isvector(pos) then ply:SetPos(pos) end
    return true
end
local function recheck(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    if duty.IsAdministrative(ply) or duty.IsSuspended(ply) then
        observed[ply]=nil;return -- existing duty restriction/revocation policy owns this path
    end
    local jailed,frozen=duty.IsJailed(ply),duty.IsFrozen(ply)
    local state=jailed and "jail" or frozen and "freeze" or nil
    if observed[ply]~=state then
        observed[ply]=state
        if HVM.Round and HVM.Round.OnRestrictionChanged then
            HVM.Round.OnRestrictionChanged(ply,state~=nil,jailed,frozen)
        elseif state then duty.SuspendRoundRestricted(ply) end
    end
    if jailed then monsters.ReleaseRestrictedBody(ply)
    elseif frozen then hold_body(ply)
    else release_hold(ply) end
end
hook.Add("SAM.RanCommand","HVM.Round.Restriction",function(_,name,_,_,result)
    if name~="freeze" and name~="unfreeze" and name~="jail" and name~="unjail" then return end
    for _,ply in ipairs(type(result)=="table" and result[1] or {}) do recheck(ply) end
end)
-- Native timed unjail has no command callback. The polling fallback also
-- catches restriction changes from other SAM integrations.
timer.Create("HVM.Round.Restriction",0.5,0,function()
    for _,ply in ipairs(player.GetAll()) do recheck(ply) end
end)
hook.Add("Think","HVM.Monsters.RestrictedHold",function()
    for ply,session in pairs(frozenBodies) do
        if not IsValid(ply) or ply.HVM_BodySession~=session then frozenBodies[ply]=nil
        elseif duty.IsFrozen(ply) then hold_body(ply)
        else release_hold(ply) end
    end
end)
hook.Add("PlayerDisconnected","HVM.Round.Restriction",function(ply)
    observed[ply]=nil;frozenBodies[ply]=nil
end)
