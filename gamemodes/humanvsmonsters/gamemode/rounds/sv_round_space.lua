-- Round spatial policy. Coordinates come from the server's authored map
-- config only, and the actual controlled creature's collision hull is used.
local round=HVM.Round
round.Space=round.Space or {}
local space=round.Space
space.Holds=space.Holds or {}
local holds=space.Holds
local monsters=HVM.Monsters

local function physical(ply)
    if not IsValid(ply) or not ply:Alive() then return end
    return monsters.AdminPhysical(ply)
end
local function velocity_zero(ent)
    if ent.loco then
        ent.loco:SetVelocity(Vector(0,0,0))
        if ent.loco.ClearStuck then ent.loco:ClearStuck() end
    elseif ent:IsPlayer() then
        ent:SetVelocity(-ent:GetVelocity())
    elseif ent.SetLocalVelocity then ent:SetLocalVelocity(Vector(0,0,0)) end
end
local function bounds(ent,ply)
    if ent==ply then return ply:GetHull() end
    return ent:GetCollisionBounds()
end
local function valid_point(point)
    return type(point)=="table" and isvector(point.Pos) and util.IsInWorld(point.Pos)
end
local function valid_room(ent,ply,pos)
    if not isvector(pos) or not util.IsInWorld(pos) then return false end
    local mins,maxs=bounds(ent,ply)
    return isvector(mins) and isvector(maxs) and monsters.HasRoom(ent,ply,pos,mins,maxs)
end
local function find_near(ent,ply,point)
    if not valid_point(point) then return end
    local mins,maxs=bounds(ent,ply)
    if not isvector(mins) or not isvector(maxs) then return end
    local pos=monsters.FindSpawn(ent,ply,mins,maxs,point.Pos)
    local radius=math.Clamp(tonumber(HVM.Config.Rounds.SpawnSearchRadius) or 256,0,512)
    if not isvector(pos) or pos:DistToSqr(point.Pos)>radius*radius or not valid_room(ent,ply,pos) then return end
    return {Pos=pos,Ang=point.Ang}
end
local function human_positions()
    local positions={}
    for _,ply in ipairs(player.GetAll()) do
        local rec=round.GetParticipant and round.GetParticipant(ply)
        if rec and rec.Team==HVM.Constants.Team.HUMANS
            and (rec.Status=="alive" or rec.Status=="downed" or rec.Status=="spawning")
            and IsValid(ply) and ply:Alive() then positions[#positions+1]=ply:GetPos() end
    end
    return positions
end
local function select_far(ply,ent,points,exclude)
    if type(points)~="table" then return end
    local humans=human_positions()
    local best,bestDistance
    -- Stable tie: keep the first authored usable point.
    for _,point in ipairs(points) do
        local safe=find_near(ent,ply,point)
        if safe and (not exclude or safe.Pos:DistToSqr(exclude)>8*8) then
            local minDistance=math.huge
            for _,pos in ipairs(humans) do minDistance=math.min(minDistance,safe.Pos:DistToSqr(pos)) end
            if not best or minDistance>bestDistance then best,bestDistance=safe,minDistance end
        end
    end
    return best
end
local function move(ply,ent,safe)
    if not safe or physical(ply)~=ent or not valid_room(ent,ply,safe.Pos) then return false end
    if ply==ent then
        if ply:InVehicle() then ply:ExitVehicle() end
        velocity_zero(ply)
        ply:SetPos(safe.Pos)
        if isangle(safe.Ang) then ply:SetEyeAngles(safe.Ang) end
    else
        velocity_zero(ent)
        ent:SetPos(safe.Pos)
        if isangle(safe.Ang) then ent:SetAngles(safe.Ang) end
    end
    return true
end
local function ordinary_points(ply,initial,includeCurrent)
    local list={}
    local configured=HVM.Spawns.GetConfiguredPoints("monsters")
    if type(configured)=="table" then for _,point in ipairs(configured) do list[#list+1]=point end end
    if initial then list[#list+1]=initial end
    local ent=physical(ply)
    if includeCurrent~=false and IsValid(ent) then list[#list+1]={Pos=ent:GetPos(),Ang=ply:EyeAngles()} end
    return list
end
local function warn_once(roundID,kind,message)
    space.Warned=space.Warned or {}
    if space.Warned[kind]==roundID then return end
    space.Warned[kind]=roundID
    HVM.Log.Warn("[Round/"..tostring(game.GetMap()).."] "..message)
end
function space.WarnReset() space.Warned={} end

local function clear_provider_input(ent)
    if IsValid(ent) and ent.IsDrGNextbot and monsters.DrG and monsters.DrG.ClearRoundInput then
        monsters.DrG.ClearRoundInput(ent)
    end
end
local function clear_provider_lockon(ent)
    if IsValid(ent) and ent.IsDrGNextbot and monsters.DrG and monsters.DrG.ClearRoundLockOn then
        monsters.DrG.ClearRoundLockOn(ent)
    end
end
function space.Unlock(ply)
    local hold=holds[ply]
    holds[ply]=nil
    if hold and IsValid(hold.Entity) and physical(ply)==hold.Entity
        and ply.HVM_SpawnSerial==hold.Serial and hold.Entity:GetMoveType()==MOVETYPE_NONE then
        hold.Entity:SetMoveType(hold.MoveType)
        clear_provider_input(hold.Entity)
        velocity_zero(hold.Entity)
    end
    if IsValid(ply) then
        ply.HVM_RoundInputAngle=nil
        if ply:GetNW2Bool("HVM.Round.HuntLocked",false) then ply:SetNW2Bool("HVM.Round.HuntLocked",false) end
        if ply:GetNW2Bool("HVM.Round.Blackout",false) then ply:SetNW2Bool("HVM.Round.Blackout",false) end
    end
end
function space.Lock(ply,black,hardLook)
    local ent=physical(ply)
    if not IsValid(ent) then return false end
    local hard=black==true or hardLook==true
    local session=ply.HVM_BodySession
    if ent.IsDrGNextbot and session and session.body==ent and session.linked
        and monsters.DrG and monsters.DrG.InstallRoundInputGate then
        monsters.DrG.InstallRoundInputGate(ent,ply,session)
    end
    local existing=holds[ply]
    if existing and existing.Entity==ent and existing.Serial==ply.HVM_SpawnSerial then
        if hard and not existing.HardLook then
            existing.Angles=ply:EyeAngles()
            if ply.SetNW2Angle then ply:SetNW2Angle("HVM.Round.LockAngle",existing.Angles) end
            clear_provider_lockon(ent)
        end
        existing.Black=black==true
        existing.HardLook=hard
        clear_provider_input(ent)
        ply:SetNW2Bool("HVM.Round.Blackout",existing.Black)
        return true
    end
    if existing then space.Unlock(ply) end
    if ent==ply and ply:InVehicle() then ply:ExitVehicle() end
    holds[ply]={Entity=ent,Serial=ply.HVM_SpawnSerial,Anchor=ent:GetPos(),
        MoveType=ent:GetMoveType(),Angles=ply:EyeAngles(),Black=black==true,HardLook=hard}
    clear_provider_input(ent)
    if hard then clear_provider_lockon(ent) end
    velocity_zero(ent)
    ent:SetMoveType(MOVETYPE_NONE)
    if ply.SetNW2Angle then ply:SetNW2Angle("HVM.Round.LockAngle",holds[ply].Angles) end
    ply:SetNW2Bool("HVM.Round.HuntLocked",true)
    ply:SetNW2Bool("HVM.Round.Blackout",black==true)
    return true
end
function space.Prepare(ply,rec,map)
    local ent=physical(ply)
    if not IsValid(ent) then return false end
    rec.InitialMonsterPoint={Pos=ent:GetPos(),Ang=ply:EyeAngles()}
    local den=map.Den
    local dens=valid_point(den) and {den} or den
    local safe=select_far(ply,ent,dens)
    if safe and move(ply,ent,safe) then
        rec.InDen=true
        return space.Lock(ply,false)
    end
    -- Missing/blocked den never gives an arbitrary destination. Stay at a
    -- validated ordinary spawn until the server opens the hunt.
    warn_once(rec.Round,"den","Логово не настроено или небезопасно; используется ожидание с закрытым экраном.")
    local fallback=select_far(ply,ent,ordinary_points(ply,rec.InitialMonsterPoint))
    if not fallback or not move(ply,ent,fallback) then
        warn_once(rec.Round,"spawn","Не найдена безопасная точка ожидания монстра.")
        return false
    end
    rec.InDen=false
    return space.Lock(ply,true)
end
function space.EnsureHuman(ply)
    local ent=physical(ply)
    if not IsValid(ent) or ent~=ply then return false end
    local points={{Pos=ply:GetPos(),Ang=ply:EyeAngles()}}
    if ply.HVM_RoundBaseSpawn then points[#points+1]=ply.HVM_RoundBaseSpawn end
    local configured=HVM.Spawns.GetConfiguredPoints("humans")
    if type(configured)=="table" then for _,point in ipairs(configured) do points[#points+1]=point end end
    for _,point in ipairs(points) do
        local safe=find_near(ent,ply,point)
        if safe and move(ply,ent,safe) then return true end
    end
    HVM.Log.Warn("[Round/"..tostring(game.GetMap()).."] Не найдена безопасная точка человека: "..ply:Nick())
    return false
end
function space.SpawnOutside(ply,rec,map)
    local ent=physical(ply)
    if not IsValid(ent) then return false end
    local hold=holds[ply]
    local denAnchor=rec.InDen and hold and hold.Anchor or nil
    local exitPoint=select_far(ply,ent,map.MonsterExits,denAnchor)
    if exitPoint and move(ply,ent,exitPoint) then return true end
    warn_once(rec.Round,"exit","Нет безопасного настроенного выхода; проверяем обычные спавны монстра.")
    local fallback=select_far(ply,ent,ordinary_points(ply,rec.InitialMonsterPoint,not rec.InDen),denAnchor)
    return fallback~=nil and move(ply,ent,fallback)
end
function space.Release(ply,rec,map)
    -- Still locked while moving. Revalidate each point against the current
    -- world, players, other monsters and constructions; never telefrag.
    if not space.SpawnOutside(ply,rec,map) then return false end
    space.Unlock(ply)
    rec.InDen=false
    return true
end
function space.GetHold(ply)
    return holds[ply]
end
function space.Tick()
    for ply,hold in pairs(holds) do
        if not IsValid(ply) or ply.HVM_SpawnSerial~=hold.Serial or physical(ply)~=hold.Entity then
            space.Unlock(ply)
        else
            local ent=hold.Entity
            -- NextBot locomotion may ignore a frozen player proxy. Anchor the
            -- actual body's movement and clear its loco velocity, even if a
            -- provider updates desired movement in its own Think.
            if ent:GetMoveType()~=MOVETYPE_NONE then ent:SetMoveType(MOVETYPE_NONE) end
            clear_provider_input(ent)
            velocity_zero(ent)
            if ent:GetPos():DistToSqr(hold.Anchor)>1 then
                -- Never correct into a player/prop that entered the anchor
                -- after it was checked. Retain the current safe point instead.
                if valid_room(ent,ply,hold.Anchor) then ent:SetPos(hold.Anchor)
                elseif valid_room(ent,ply,ent:GetPos()) then hold.Anchor=ent:GetPos() end
            end
        end
    end
end
function space.Clear()
    local players={}
    for ply in pairs(holds) do players[#players+1]=ply end
    for _,ply in ipairs(players) do space.Unlock(ply) end
end
