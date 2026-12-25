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

function monsters.TeleportPhysical(ply,destination,targetBody)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return false end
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
        ply:ExitVehicle()
        ply:SetVelocity(-ply:GetVelocity())
        ply:SetPos(pos)
    end
    return true
end
