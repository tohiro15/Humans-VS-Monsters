-- HumanVsMonsters | Atomic, versioned round snapshot shared by both realms.
-- Only the server driver may advance the match; clients read its display state.
HVM.Round=HVM.Round or {}
local round=HVM.Round
round.Phase={IDLE="idle",WARMUP="warmup",PREPARATION="preparation",ACTIVE="active",FINISHED="finished",MAPVOTE="mapvote"}
round.StateKey="HVM.Round.State"
local phases={}
for _,phase in pairs(round.Phase) do phases[phase]=true end
function round.IsPhase(phase) return phases[phase]==true end

local function idle()
    return {Phase=round.Phase.IDLE,Round=0,EndsAt=0,HumanScore=0,MonsterScore=0,Revision=0}
end
function round.DefaultState() return idle() end

local function uint(value,max)
    return type(value)=="number" and value>=0 and value<=max and value==math.floor(value)
end
function round.IsValidState(state)
    return type(state)=="table" and round.IsPhase(state.Phase)
        and uint(state.Round,2147483647) and uint(state.Revision,2147483647)
        and uint(state.HumanScore,65535) and uint(state.MonsterScore,65535)
        and type(state.EndsAt)=="number" and state.EndsAt>=0 and state.EndsAt<math.huge
end

-- One global string provides atomic fields and automatic late-join
-- replication; no per-frame net messages or client-to-server receiver.
function round.Encode(state)
    if not round.IsValidState(state) then return end
    return string.format("1|%s|%d|%.3f|%d|%d|%d",state.Phase,state.Round,state.EndsAt,
        state.HumanScore,state.MonsterScore,state.Revision)
end
function round.Decode(value)
    if type(value)~="string" then return end
    local phase,number,ending,human,monster,revision=value:match("^1|(%a+)|(%d+)|(%d+%.%d+)|(%d+)|(%d+)|(%d+)$")
    if not phase then return end
    local state={Phase=phase,Round=tonumber(number),EndsAt=tonumber(ending),
        HumanScore=tonumber(human),MonsterScore=tonumber(monster),Revision=tonumber(revision)}
    if round.IsValidState(state) then return state end
end

local function copy(state)
    return {Phase=state.Phase,Round=state.Round,EndsAt=state.EndsAt,HumanScore=state.HumanScore,
        MonsterScore=state.MonsterScore,Revision=state.Revision}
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
function round.InputLockPolicy(state,teamID,status,held,blackout)
    local p=state.Phase
    if p==round.Phase.IDLE or p==round.Phase.WARMUP then return false,false end
    if p==round.Phase.FINISHED or p==round.Phase.MAPVOTE then return true,true end
    if TEAM_SPECTATOR~=nil and teamID==TEAM_SPECTATOR and status=="dead" then return true,false end
    if p==round.Phase.PREPARATION then
        if teamID==HVM.Constants.Team.HUMANS and status=="alive" then return false,false end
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
    if cfg.Enabled~=true or cfg.Automatic~=true or not IsValid(ply) then return false,false end
    if HVM.Teams.IsAdministrativeTeam(ply:Team()) or
        HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant and HVM.AdminDuty.IsNonCombatant(ply) then return false,false end
    local status=ply:GetNW2Bool("HVM.Round.Participant",false) and ply:GetNW2String("HVM.Round.Status","") or nil
    return round.InputLockPolicy(read_state(),ply:Team(),status,
        ply:GetNW2Bool("HVM.Round.HuntLocked",false),ply:GetNW2Bool("HVM.Round.Blackout",false))
end
function round.ClearLockedCommand(cmd,angles)
    cmd:ClearButtons()
    cmd:ClearMovement()
    if cmd.SetImpulse then cmd:SetImpulse(0) end
    if angles then cmd:SetViewAngles(angles) end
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
function round.CanClientInteract(ply)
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
            or state.Phase==round.Phase.PREPARATION and ply:Team()==HVM.Constants.Team.HUMANS)
end
