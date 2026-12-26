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
-- Rank cheap canonical coordinates first; do the expensive floor/hull
-- search only for candidates in that order until one succeeds. No blocked
-- point is accepted, and the final dynamic room test is still performed.
local function ranked_points(points,positions)
    local ranked={}
    for i,point in ipairs(points or {}) do
        if valid_point(point) then
            local nearest=math.huge
            for _,pos in ipairs(positions) do nearest=math.min(nearest,point.Pos:DistToSqr(pos)) end
            ranked[#ranked+1]={Point=point,Distance=nearest,Index=i}
        end
    end
    table.sort(ranked,function(a,b)
        return a.Distance>b.Distance or a.Distance==b.Distance and a.Index<b.Index
    end)
    return ranked
end
local function select_far(ply,ent,points,exclude)
    if type(points)~="table" then return end
    for _,candidate in ipairs(ranked_points(points,human_positions())) do
        local safe=find_near(ent,ply,candidate.Point)
        if safe and (not exclude or safe.Pos:DistToSqr(exclude)>8*8) then return safe end
    end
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
        if not (monsters.ReapplyRestrictedHold and monsters.ReapplyRestrictedHold(ply,hold)) then
            hold.Entity:SetMoveType(hold.MoveType)
        end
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
        MoveType=monsters.RestrictedMoveType and monsters.RestrictedMoveType(ply,ent) or ent:GetMoveType(),Angles=ply:EyeAngles(),Black=black==true,HardLook=hard}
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
local function overlaps(pos,points)
    for _,point in ipairs(points) do if valid_point(point) and point.Pos:DistToSqr(pos)<8*8 then return true end end
    return false
end
-- Per-attempt plan is frozen before human body setup. Authored points win;
-- on unconfigured maps reserve a far subset and keep distinct human
-- candidates. A single native point cannot provide that guarantee.
function space.PlanSpawns(map,k)
    local canonical,authored=HVM.Spawns.GetMonsterPoints(map)
    local humans,primary,native={},{},{}
    for _,point in ipairs(HVM.Spawns.GetConfiguredPoints("humans") or {}) do
        if valid_point(point) and not overlaps(point.Pos,humans) then humans[#humans+1]=point end
    end
    local humanAuthored=#humans>0
    for _,point in ipairs(canonical or {}) do
        if valid_point(point) then
            if authored and not point.Reserve then primary[#primary+1]=point else native[#native+1]=point end
        end
    end
    -- A human authored point that duplicates an authored exit is used only
    -- as a last resort; prefer the other human/native points.
    if #primary>0 and #humans>0 then
        local separate={}
        for _,point in ipairs(humans) do if not overlaps(point.Pos,primary) then separate[#separate+1]=point end end
        if #separate>0 then humans=separate else humans={};humanAuthored=false end
    end
    local positions={}
    for _,point in ipairs(humans) do positions[#positions+1]=point.Pos end
    if #positions==0 then positions=human_positions() end
    if #positions==0 and native[1] then positions[1]=native[1].Pos end
    local ranked=ranked_points(native,positions)
    local target=math.max(1,math.floor(tonumber(k) or 1))
    local monsters={}
    for _,point in ipairs(primary) do monsters[#monsters+1]=point end
    local available={}
    for _,entry in ipairs(ranked) do if not overlaps(entry.Point.Pos,humans) then available[#available+1]=entry.Point end end
    local reserveCount=#available
    if not humanAuthored then
        -- Leave at least one separate native for the human side when
        -- possible. Prefer 2K exits for blocked-point alternatives.
        reserveCount=math.min(math.max(0,#available-1),#primary>0 and math.max(target,target*2-#monsters) or target*2)
    end
    for i=1,reserveCount do
        local point=available[i]
        monsters[#monsters+1]={Pos=point.Pos,Ang=point.Ang,Reserve=#primary>0}
    end
    for _,point in ipairs(native) do
        if not overlaps(point.Pos,monsters) and not overlaps(point.Pos,humans) then humans[#humans+1]=point end
    end
    local shared=false
    if #monsters==0 then
        -- No distinct authored/native exit exists: advertise the same
        -- canonical point(s) that the final safe search is allowed to use.
        for _,point in ipairs(canonical or {}) do if valid_point(point) then monsters[#monsters+1]=point end end
        shared=true
    end
    if #humans==0 then
        for _,point in ipairs(native) do humans[#humans+1]=point end
        shared=true
    end
    if shared then warn_once(round.GetState().Round,"shared","Недостаточно раздельных точек спавна; используется проверяемая общая точка карты.") end
    space.Plan={HumanPoints=humans,MonsterPoints=monsters,Authored=authored,Shared=shared}
    space.Markers,space.Authored=monsters,authored
    return space.Plan
end
function space.EnsureHuman(ply)
    local ent=physical(ply)
    if not IsValid(ent) or ent~=ply then return false end
    local points={}
    local plan=space.Plan
    if plan then for _,point in ipairs(plan.HumanPoints) do points[#points+1]=point end end
    points[#points+1]={Pos=ply:GetPos(),Ang=ply:EyeAngles()}
    if ply.HVM_RoundBaseSpawn then points[#points+1]=ply.HVM_RoundBaseSpawn end
    local configured=HVM.Spawns.GetConfiguredPoints("humans")
    if type(configured)=="table" then for _,point in ipairs(configured) do points[#points+1]=point end end
    local fallback
    for _,point in ipairs(points) do
        local safe=find_near(ent,ply,point)
        if safe then
            if not plan or not overlaps(safe.Pos,plan.MonsterPoints) then
                if move(ply,ent,safe) then return true end
            elseif not fallback then fallback=safe end
        end
    end
    if fallback and move(ply,ent,fallback) then
        warn_once(round.GetState().Round,"shared_human","Не найдена раздельная безопасная точка человека; используется проверенная общая точка.")
        return true
    end
    HVM.Log.Warn("[Round/"..tostring(game.GetMap()).."] Не найдена безопасная точка человека: "..ply:Nick())
    return false
end
local MARKERS="HVM.Round.MonsterMarkersV1"
util.AddNetworkString(MARKERS)
local function send_markers(points)
    for _,ply in ipairs(player.GetAll()) do
        if IsValid(ply) and not ply:IsBot() then
            net.Start(MARKERS);net.WriteUInt(#points,7)
            for _,point in ipairs(points) do net.WriteVector(point.Pos) end
            net.Send(ply)
        end
    end
end
function space.Advertise(map)
    if not space.Plan then space.Markers,space.Authored=HVM.Spawns.GetMonsterPoints(map) end
    if #space.Markers==0 then HVM.Log.Warn("[Round] Нет валидных точек появления монстров.") end
    send_markers(space.Markers)
end
function space.ClearMarkers()
    if space.Markers then send_markers({}) end
    -- Keep canonical points for respawns during the current hunt.
end
function space.RecordRisk(monsterPly,records)
    if monsterPly:IsBot() then return end
    local ent=physical(monsterPly)
    if not IsValid(ent) then return end
    local pos=ent:GetPos()
    local meters=tonumber((HVM.Config.Rounds.Risk or {}).RadiusMeters) or 20
    if meters~=meters then meters=20 end
    local radius=math.Clamp(round.MetersToUnits(meters),0,2048)
    for ply,rec in pairs(records) do
        if rec.Team==HVM.Constants.Team.HUMANS and rec.Status=="alive" and IsValid(ply) and ply:Alive() and not ply:IsBot()
            and ply:GetPos():DistToSqr(pos)<=radius*radius then rec.Risk=true end
    end
end
function space.SpawnOutside(ply,rec,map)
    local ent=physical(ply)
    if not IsValid(ent) then return false end
    local hold=holds[ply]
    local denAnchor=rec.InDen and hold and hold.Anchor or nil
    if round.Roles then
        local points=space.Markers or HVM.Spawns.GetMonsterPoints(map)
        local primary,reserve={},{}
        for _,point in ipairs(points) do
            local target=point.Reserve and reserve or primary;target[#target+1]=point
        end
        local safe=select_far(ply,ent,primary,denAnchor) or select_far(ply,ent,reserve,denAnchor)
        return safe~=nil and move(ply,ent,safe)
    end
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
        if not IsValid(ply) or ply.HVM_SpawnSerial~=hold.Serial or physical(ply)~=hold.Entity
            or HVM.AdminDuty and HVM.AdminDuty.IsRestricted and HVM.AdminDuty.IsRestricted(ply) then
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
    space.Plan=nil
    local players={}
    for ply in pairs(holds) do players[#players+1]=ply end
    for _,ply in ipairs(players) do space.Unlock(ply) end
end
