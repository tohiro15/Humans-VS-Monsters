-- HumanVsMonsters | Atomic, versioned round snapshot shared by both realms.
-- Only the server driver may advance the match; clients read its display state.
HVM.Round=HVM.Round or {}
local round=HVM.Round
round.Phase={IDLE="idle",WARMUP="warmup",PREPARATION="preparation",ACTIVE="active",FINISHED="finished",MAPVOTE="mapvote"}
round.StateKey="HVM.Round.State"
-- Source distance convention: one Hammer unit = one inch.
local unitMeters=.0254
function round.UnitsToMeters(units) return units*unitMeters end
function round.MetersToUnits(meters) return meters/unitMeters end
local phases={}
for _,phase in pairs(round.Phase) do phases[phase]=true end
function round.IsPhase(phase) return phases[phase]==true end
local stages={selection=true,setup=true,reveal=true,grace=true,release=true}
function round.IsPreparationStage(stage) return stages[stage]==true end
function round.GetPreparationStage(state)
    if state.Phase~=round.Phase.PREPARATION then return "none" end
    return state.PrepStage or "grace" -- legacy v1/v2 and hot refresh
end
function round.PreparationMovementOnly(state,teamID,status)
    if state.Phase~=round.Phase.PREPARATION or teamID~=HVM.Constants.Team.HUMANS or status~="alive" then return false end
    local stage=round.GetPreparationStage(state)
    return stage=="release" or stage=="grace" and state.EndsAt>0 and CurTime()>=state.EndsAt
end
function round.IsRestricted(ply)
    return IsValid(ply) and HVM.AdminDuty and HVM.AdminDuty.IsRestricted and HVM.AdminDuty.IsRestricted(ply)==true or false
end
function round.PreparationInteract(state)
    local stage=round.GetPreparationStage(state)
    return stage=="selection" or stage=="grace" and (state.EndsAt==0 or CurTime()<state.EndsAt)
end

local function idle()
    return {Phase=round.Phase.IDLE,Round=0,EndsAt=0,HumanScore=0,MonsterScore=0,Revision=0,PlannedRounds=0,PrepStage="none"}
end
function round.DefaultState() return idle() end

local function uint(value,max)
    return type(value)=="number" and value>=0 and value<=max and value==math.floor(value)
end
function round.IsValidState(state)
    return type(state)=="table" and round.IsPhase(state.Phase)
        and uint(state.Round,2147483647) and uint(state.Revision,2147483647)
        and (state.Phase==round.Phase.PREPARATION and stages[round.GetPreparationStage(state)]
            or state.Phase~=round.Phase.PREPARATION and (state.PrepStage==nil or state.PrepStage=="none"))
        and uint(state.PlannedRounds or 0,20) and uint(state.HumanScore,65535) and uint(state.MonsterScore,65535)
        and type(state.EndsAt)=="number" and state.EndsAt>=0 and state.EndsAt<math.huge
end

-- One global string provides atomic fields and automatic late-join
-- replication; no per-frame net messages or client-to-server receiver.
function round.Encode(state)
    if not round.IsValidState(state) then return end
    return string.format("3|%s|%d|%.3f|%d|%d|%d|%d|%s",state.Phase,state.Round,state.EndsAt,
        state.HumanScore,state.MonsterScore,state.Revision,state.PlannedRounds or 0,round.GetPreparationStage(state))
end
function round.Decode(value)
    if type(value)~="string" then return end
    local phase,number,ending,human,monster,revision,planned,stage=value:match("^3|(%a+)|(%d+)|(%d+%.%d+)|(%d+)|(%d+)|(%d+)|(%d+)|(%a+)$")
    if not phase then phase,number,ending,human,monster,revision,planned=value:match("^2|(%a+)|(%d+)|(%d+%.%d+)|(%d+)|(%d+)|(%d+)|(%d+)$") end
    if not phase then phase,number,ending,human,monster,revision=value:match("^1|(%a+)|(%d+)|(%d+%.%d+)|(%d+)|(%d+)|(%d+)$") end
    if not phase then return end
    local state={Phase=phase,Round=tonumber(number),EndsAt=tonumber(ending),
        HumanScore=tonumber(human),MonsterScore=tonumber(monster),Revision=tonumber(revision),PlannedRounds=tonumber(planned) or 0,PrepStage=stage or (phase==round.Phase.PREPARATION and "grace" or "none")}
    if round.IsValidState(state) then return state end
end

local function copy(state)
    return {Phase=state.Phase,Round=state.Round,EndsAt=state.EndsAt,HumanScore=state.HumanScore,
        MonsterScore=state.MonsterScore,Revision=state.Revision,PlannedRounds=state.PlannedRounds or 0,PrepStage=round.GetPreparationStage(state)}
end
local cachedWire,cachedState
local function read_state()
    if (HVM.Config.Rounds or {}).Enabled~=true then return idle() end
    if SERVER then return round._State or idle() end
    local wire=GetGlobalString(round.StateKey,"")
    if wire~=cachedWire or not cachedState then
        cachedWire=wire
        cachedState=round.Decode(wire) or idle()
    end
    return cachedState
end
-- Returned snapshots are copies, not mutable authoritative data.
function round.GetState() return copy(read_state()) end
function round.GetRemaining(state)
    state=state or read_state()
    if not round.IsValidState(state) or state.EndsAt==0 then return 0 end
    return math.max(0,state.EndsAt-CurTime())
end

-- Engine spectator is display-only, not a selectable HVM team or a class.
local spectatorConfig
function round.GetSpectatorConfig()
    if (HVM.Config.Rounds or {}).Enabled~=true or TEAM_SPECTATOR==nil then return end
    if not spectatorConfig then
        spectatorConfig={ID=TEAM_SPECTATOR,Key="spectators",Name="Наблюдатели",IsSpectator=true,
            Color=Color(130,145,163),TextColor=Color(194,204,217)}
    end
    return spectatorConfig
end
-- Shared phase policy; the server supplies its authoritative participant
-- record, the client only its replicated presentation state. A real den
-- keeps its camera orbit; the fallback, results and map vote freeze view.
local function free_observer(state,teamID,status,blackout,enabled)
    return enabled==true and TEAM_SPECTATOR~=nil and teamID==TEAM_SPECTATOR and state.Phase==round.Phase.ACTIVE
        and CurTime()<state.EndsAt and not blackout and (status==nil or status=="" or status=="withdrawn" or status=="dead")
end
function round.IsClientFreeObserver(ply)
    if not IsValid(ply) then return false end
    local status=ply:GetNW2Bool("HVM.Round.Participant",false) and ply:GetNW2String("HVM.Round.Status","") or nil
    return free_observer(read_state(),ply:Team(),status,ply:GetNW2Bool("HVM.Round.Blackout",false),ply:GetNW2Bool("HVM.Round.FreeObserver",false))
end
function round.InputLockPolicy(state,teamID,status,held,blackout,free)
    local p=state.Phase
    if p==round.Phase.IDLE or p==round.Phase.WARMUP then return false,false end
    if p==round.Phase.FINISHED or p==round.Phase.MAPVOTE then return true,true end
    if free_observer(state,teamID,status,blackout,free) then return false,false end
    if TEAM_SPECTATOR~=nil and teamID==TEAM_SPECTATOR and status=="dead" then return true,true end
    if p==round.Phase.PREPARATION then
        if teamID==HVM.Constants.Team.HUMANS and status=="alive" and (round.PreparationInteract(state) or round.PreparationMovementOnly(state,teamID,status)) then return false,false end
        local stage=round.GetPreparationStage(state)
        if stage=="setup" or stage=="reveal" or stage=="release" then return true,true end
        return true,not held or blackout==true
    end
    if p==round.Phase.ACTIVE then
        if status==nil or status=="" or status=="spawning" or status=="respawning"
            or status=="withdrawn" or status=="dead" or CurTime()>=state.EndsAt then return true,true end
    end
    return false,false
end
function round.GetClientInputLock(ply)
    local cfg=HVM.Config.Rounds or {}
    if not IsValid(ply) then return false,false end
    if round.IsRestricted(ply) then
        local frozen=HVM.AdminDuty and HVM.AdminDuty.IsFrozen and HVM.AdminDuty.IsFrozen(ply)
        return frozen==true,frozen==true
    end
    if cfg.Enabled~=true or cfg.Automatic~=true then return false,false end
    if HVM.Teams.IsAdministrativeTeam(ply:Team()) or
        HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant and HVM.AdminDuty.IsNonCombatant(ply) then return false,false end
    local status=ply:GetNW2Bool("HVM.Round.Participant",false) and ply:GetNW2String("HVM.Round.Status","") or nil
    return round.InputLockPolicy(read_state(),ply:Team(),status,
        ply:GetNW2Bool("HVM.Round.HuntLocked",false),ply:GetNW2Bool("HVM.Round.Blackout",false),ply:GetNW2Bool("HVM.Round.FreeObserver",false))
end
-- Keep free-flight movement and speed/vertical inputs, not attack, use,
-- reload, weapon selection or engine observer mode switching commands.
function round.IsClientHumanRelease(ply)
    local cfg=HVM.Config.Rounds or {}
    return cfg.Enabled==true and cfg.Automatic==true and IsValid(ply) and ply:GetNW2Bool("HVM.Round.Participant",false)
        and not (HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant and HVM.AdminDuty.IsNonCombatant(ply))
        and round.PreparationMovementOnly(read_state(),ply:Team(),ply:GetNW2String("HVM.Round.Status",""))
end
local observerMovement=(IN_FORWARD or 0)+(IN_BACK or 0)+(IN_MOVELEFT or 0)+(IN_MOVERIGHT or 0)
        +(IN_JUMP or 0)+(IN_DUCK or 0)+(IN_SPEED or 0)+(IN_WALK or 0)
function round.ClearObserverActions(cmd)
    cmd:SetButtons(bit.band(cmd:GetButtons(),observerMovement))
    if cmd.SetImpulse then cmd:SetImpulse(0) end
    -- No weapon can be selected: the observer is stripped and the server
    -- PlayerSwitchWeapon gate rejects it. SelectWeapon requires a Weapon.
end
function round.ClearLockedCommand(cmd,angles)
    cmd:ClearButtons()
    cmd:ClearMovement()
    if cmd.SetImpulse then cmd:SetImpulse(0) end
    if angles then cmd:SetViewAngles(angles) end
end
-- Predicted and authoritative commands must agree on SAM restrictions.
-- Jail still permits observation. Freeze also suppresses movement.
function round.ApplyRestriction(ply,cmd)
    if not round.IsRestricted(ply) then return false end
    local duty=HVM.AdminDuty
    if duty and duty.IsFrozen and duty.IsFrozen(ply) then
        round.ClearLockedCommand(cmd,nil)
    else
        round.ClearObserverActions(cmd)
    end
    return true
end
-- CMoveData is predicted in both realms. Never change its origin or the
-- actual player position here; that would fight normal engine prediction.
local zeroMoveVelocity
function round.ClearLockedMove(mv)
    mv:SetButtons(0)
    mv:SetForwardSpeed(0)
    mv:SetSideSpeed(0)
    mv:SetUpSpeed(0)
    mv:SetMaxSpeed(0)
    mv:SetMaxClientSpeed(0)
    zeroMoveVelocity=zeroMoveVelocity or Vector(0,0,0)
    mv:SetVelocity(zeroMoveVelocity)
end
-- A downed patient being actively rescued cannot supply locomotion input.
-- Preserve view angles, existing vertical motion and stronger external forces;
-- unlike a general round freeze this neither teleports nor freezes the entity.
local reviveMovement=(IN_FORWARD or 0)+(IN_BACK or 0)+(IN_MOVELEFT or 0)+(IN_MOVERIGHT or 0)
    +(IN_JUMP or 0)+(IN_SPEED or 0)+(IN_WALK or 0)
function round.BlockDownedReviveCommand(cmd)
    cmd:RemoveKey(reviveMovement)
    cmd:ClearMovement()
    cmd:AddKey(IN_DUCK)
end
function round.BlockDownedReviveMove(mv,crawlSpeed,grounded)
    mv:SetButtons(bit.bor(bit.band(mv:GetButtons(),bit.bnot(reviveMovement)),IN_DUCK))
    mv:SetForwardSpeed(0);mv:SetSideSpeed(0);mv:SetUpSpeed(0)
    mv:SetMaxSpeed(0);mv:SetMaxClientSpeed(0)
    local v=mv:GetVelocity()
    local horizontal=v.x*v.x+v.y*v.y
    -- Stop the residual ordinary crawl on the ground, not a shove or fall.
    if grounded and horizontal>0 and horizontal<=(crawlSpeed+1)^2 then
        mv:SetVelocity(Vector(0,0,v.z))
    end
end
function round.CanClientInteract(ply)
    if round.IsRestricted(ply) then return false end
    local cfg=HVM.Config.Rounds or {}
    if cfg.Enabled~=true or cfg.Automatic~=true then return true end
    if not IsValid(ply) then return false end
    if HVM.Teams.IsAdministrativeTeam(ply:Team()) then return true end
    local state=read_state()
    if state.Phase==round.Phase.IDLE or state.Phase==round.Phase.WARMUP then
        return ply:Alive()
    end
    return ply:Alive() and ply:GetNW2Bool("HVM.Round.Participant",false)
        and ply:GetNW2String("HVM.Round.Status","")=="alive"
        and not ply:GetNW2Bool("HVM.Round.Reviving",false)
        and (state.Phase==round.Phase.ACTIVE and CurTime()<state.EndsAt
            or state.Phase==round.Phase.PREPARATION and ply:Team()==HVM.Constants.Team.HUMANS and round.PreparationInteract(state))
end
