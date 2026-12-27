-- SAM still authorises commands against the player. Only the spatial part
-- is delegated here, so admin actions can address the real active NPC body.
local monsters=HVM.Monsters

-- Server-local session is authoritative. The network entity is for clients
-- and cannot justify teleporting into the hidden proxy during transitions.
function monsters.AdminPhysical(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return nil,false end
    local session=ply.HVM_BodySession
    if session then
        local body=session.body
        if session.linked and not session.dying and IsValid(body) and not body:IsMarkedForDeletion()
            and body.HVM_BodyOwner==ply then return body,true end
        return nil,true
    end
    local class=HVM.Classes.ForPlayer(ply)
    if class and (class.Backend or "player")~="player" then return nil,true end
    return ply,false
end

-- A round observer is intentionally not Alive(). Never route a camera
-- relocation through Spawn(), which can reset native spectator movement.
function monsters.AdminFreeObserver(ply)
    local round=HVM.Round
    return IsValid(ply) and ply:IsPlayer() and not ply:Alive()
        and TEAM_SPECTATOR~=nil and ply:Team()==TEAM_SPECTATOR and ply.HVM_RoundFreeObserver==true
        and round and round.CanFreeObserve and round.CanFreeObserve(ply) or false
end

function monsters.AdminNoclip(ply)
    local duty=HVM.AdminDuty
    return IsValid(ply) and ply:IsPlayer() and ply:Alive()
        and MOVETYPE_NOCLIP~=nil and ply.GetMoveType and ply:GetMoveType()==MOVETYPE_NOCLIP
        and duty and duty.CanNoClip and duty.CanNoClip(ply) or false
end
function monsters.RestoreAdminNoclip(ply,wasFlying)
    local duty=HVM.AdminDuty
    if wasFlying and IsValid(ply) and ply:Alive() and duty and duty.CanNoClip and duty.CanNoClip(ply)
        and ply:GetMoveType()~=MOVETYPE_NOCLIP then ply:SetMoveType(MOVETYPE_NOCLIP) end
end

local function observer_pos(ply,destination,targetBody)
    if not isvector(destination) or not util or not util.IsInWorld or not util.TraceHull then return end
    local offsets=IsValid(targetBody) and {{64,0,20},{-64,0,20},{0,64,20},{0,-64,20},{0,0,64}}
        or {{0,0,0},{32,0,0},{-32,0,0},{0,32,0},{0,-32,0},{0,0,32}}
    local mins,maxs=Vector(-6,-6,-6),Vector(6,6,6)
    local filter={ply}
    if IsValid(targetBody) then filter[#filter+1]=targetBody end
    for _,offset in ipairs(offsets) do
        local pos=destination+Vector(offset[1],offset[2],offset[3])
        if util.IsInWorld(pos) then
            local trace=util.TraceHull({start=pos,endpos=pos,mins=mins,maxs=maxs,filter=filter,mask=MASK_SOLID})
            if not trace.Hit and not trace.StartSolid and not trace.AllSolid then return pos end
        end
    end
end

function monsters.TeleportPhysical(ply,destination,targetBody)
    if not IsValid(ply) or not ply:IsPlayer() then return false end
    if monsters.AdminFreeObserver(ply) then
        local pos=observer_pos(ply,destination,targetBody)
        if not pos or not monsters.AdminFreeObserver(ply) then return false end
        local mode=OBS_MODE_ROAMING or 6
        if ply:GetObserverMode()~=mode or IsValid(ply:GetObserverTarget()) then
            ply:Spectate(mode);ply:SpectateEntity(NULL)
        end
        if MOVETYPE_OBSERVER and ply:GetMoveType()~=MOVETYPE_OBSERVER then ply:SetMoveType(MOVETYPE_OBSERVER) end
        if ply.SetLocalVelocity then ply:SetLocalVelocity(Vector(0,0,0)) else ply:SetVelocity(-ply:GetVelocity()) end
        ply:SetPos(pos)
        -- SetPos does not confer any privilege; reapply only the mode this
        -- same authoritative observer already possessed.
        if MOVETYPE_OBSERVER and monsters.AdminFreeObserver(ply) and ply:GetMoveType()~=MOVETYPE_OBSERVER then
            ply:SetMoveType(MOVETYPE_OBSERVER)
        end
        return true
    end
    if not ply:Alive() then return false end
    local entity=monsters.AdminPhysical(ply)
    if not IsValid(entity) then return false end
    local body=entity~=ply and entity or nil
    local mins,maxs
    if entity==ply then
        mins,maxs=ply:GetHull()
    else
        local session=ply.HVM_BodySession
        if not session or session.body~=body or session.dying then return false end
        mins,maxs=body:GetCollisionBounds()
    end
    if not isvector(mins) or not isvector(maxs) then return false end
    local pos=monsters.FindSpawn(entity,ply,mins,maxs,destination,targetBody)
    if not pos then return false end
    -- Do not move or unlink the hidden player proxy when a monster is active.
    if entity~=ply then
        if monsters.AdminPhysical(ply)~=body then return false end
        if body.loco then
            body.loco:SetVelocity(Vector(0,0,0))
            if body.loco.ClearStuck then body.loco:ClearStuck() end
        elseif body.SetLocalVelocity then body:SetLocalVelocity(Vector(0,0,0)) end
        body:SetPos(pos)
    else
        local flying=monsters.AdminNoclip(ply)
        ply:ExitVehicle()
        ply:SetVelocity(-ply:GetVelocity())
        ply:SetPos(pos)
        monsters.RestoreAdminNoclip(ply,flying)
    end
    return true
end
