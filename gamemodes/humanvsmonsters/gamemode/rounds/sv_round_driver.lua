-- Authoritative survival MVP. One throttled driver; deferred spawn callbacks
-- use identity + round + serial, not independent per-round timers.
local round=HVM.Round
local phase=round.Phase
local HUMAN,MONSTER=HVM.Constants.Team.HUMANS,HVM.Constants.Team.MONSTERS
round.Driver=round.Driver or {Records={},Permits={},Completed=0,VoteID=0,Ready=false}
local driver=round.Driver
local records,permits=driver.Records,driver.Permits
driver.Attempted=driver.Attempted or 0
local roles=round.Roles
local restore_role,open_waiting
local function cfg() return HVM.Config.Rounds or {} end
local function bounded(value,default,low,high)
    local n=tonumber(value) or default
    if n~=n then n=default end
    return math.Clamp(n,low,high)
end
local function duration(name,default,low,high)
    return bounded((cfg().PhaseSeconds or {})[name],default,low,high)
end
local function map_config()
    local map=((HVM.Config.Maps or {}).ByName or {})[game.GetMap()]
    return type(map)=="table" and type(map.Round)=="table" and map.Round or {}
end
local function series_limit()
    return driver.Planned or math.floor(bounded(map_config().RoundsPerMap,cfg().RoundsPerMap or 3,1,20))
end
local roster=round.Roster
local human_side,player_valid,duty=roster.IsPlayingSide,roster.IsPlayer,roster.IsStaff
local human_preference,equal_loadout=roster.HumanPreference,roster.EqualLoadout
-- Server-local immutable published state, no per-command table allocation.
local function snapshot() return round._State or round.DefaultState() end
local function now() return CurTime() end
function round.UsesRoleLottery()
    return roles~=nil and cfg().Enabled==true and cfg().Automatic==true
end
function round.IsDriving()
    return driver.Ready==true and cfg().Enabled==true and cfg().Automatic==true
end
function round.IsActive() return round.IsDriving() and snapshot().Phase==phase.ACTIVE end
function round.IsHuntOpen() return round.IsActive() and now()<snapshot().EndsAt end
function round.CanChoose(ply)
    if round.IsRestricted(ply) then return false end
    if not round.IsDriving() then
        if cfg().Enabled~=true or cfg().Automatic==true then return true end
        local p=snapshot().Phase
        return p==phase.IDLE or p==phase.WARMUP
    end
    local p=snapshot().Phase
    return not duty(ply) and (p==phase.IDLE or p==phase.WARMUP)
end
function round.GetParticipant(ply)
    if not player_valid(ply) or duty(ply) then return end
    local rec=records[ply]
    if rec and rec.Ply==ply and rec.UserID==ply:UserID() and rec.Round==snapshot().Round
        and rec.Status~="withdrawn" then return rec end
end
function round.IsVoteEligible(ply)
    return player_valid(ply) and not ply:IsBot() and round.GetParticipant(ply)~=nil
end
function round.GetVoteTeam(ply)
    local rec=round.GetParticipant(ply)
    return rec and (rec.Team==MONSTER and "monsters" or "humans")
end
local function set_status(rec,status)
    rec.Status=status
    if player_valid(rec.Ply) and rec.Ply:UserID()==rec.UserID then
        local ply=rec.Ply
        ply:SetNW2Bool("HVM.Round.Participant",status~="withdrawn")
        ply:SetNW2String("HVM.Round.Status",status)
        if ply.SetNW2Int then ply:SetNW2Int("HVM.Round.Team",status~="withdrawn" and rec.Team or 0) end
    end
end
local function clear_public(ply)
    if not player_valid(ply) then return end
    ply:SetNW2Bool("HVM.Round.Participant",false)
    ply:SetNW2String("HVM.Round.Status","")
    ply.HVM_RoundDeclined=nil;ply:SetNW2Bool("HVM.Round.Declined",false)
    ply.HVM_RoundFreeObserver=nil;ply:SetNW2Bool("HVM.Round.FreeObserver",false)
    ply:SetNW2Bool("HVM.Round.HuntLocked",false);ply:SetNW2Bool("HVM.Round.Blackout",false)
    ply.HVM_RoundInputAngle=nil;ply.HVM_RoundWaitAngles=nil
    if ply.SetNW2Angle then ply:SetNW2Angle("HVM.Round.LockAngle",ply:EyeAngles()) end
    if ply.SetNW2Int then ply:SetNW2Int("HVM.Round.Team",0) end
end
local function pause_alive(rec,at)
    if rec.AliveSince then
        rec.Stats.Survival=(rec.Stats.Survival or 0)+math.max(0,at-rec.AliveSince)
        rec.AliveSince=nil
    end
end
local function stat_add(rec,field,value)
    if not rec then return end
    value=tonumber(value) or 0
    if value~=value or value<=0 then return end
    rec.Stats[field]=math.min(4294967295,(rec.Stats[field] or 0)+value)
end
local function progression(rec,event,units,key)
    if HVM.Progression and HVM.Progression.Record then HVM.Progression.Record(rec,event,units,key) end
end
local function enemy_record(ply,victim)
    local source=round.GetParticipant(ply)
    if not source or source==victim or source.Team==victim.Team or round.IsRestricted(ply) then return end
    return source
end
function round.AddStat(ply,field,value)
    if round.IsRestricted(ply) or not round.IsHuntOpen() or (field~="Damage" and field~="Healing" and field~="Repairs") then return end
    local rec=round.GetParticipant(ply)
    if rec and rec.Status=="alive" then stat_add(rec,field,value) end
end
function round.SetDowned(ply,attacker)
    local rec=round.IsHuntOpen() and round.GetParticipant(ply)
    if not rec or rec.Team~=HUMAN or rec.Status~="alive" then return false end
    pause_alive(rec,math.min(now(),snapshot().EndsAt))
    set_status(rec,"downed")
    rec.DownAttacker=attacker
    local owner=HVM.KillCredit and HVM.KillCredit.Resolve(attacker) or attacker
    local source=enemy_record(owner,rec)
    if source and source.Status=="alive" then
        progression(rec,"Downed",1,source.Identity)
        progression(source,"DownEnemy",1,rec.Identity)
    end
    return true
end
function round.SetRevived(ply,helper,healedAmount)
    local rec=round.IsActive() and round.GetParticipant(ply)
    local ally=round.GetParticipant(helper)
    if not rec or not ally or round.IsRestricted(helper) or rec.Team~=HUMAN or ally.Team~=HUMAN or rec.Status~="downed"
        or ally.Status~="alive" or ply==helper then return false end
    rec.DownAttacker=nil
    rec.AliveSince=math.min(now(),snapshot().EndsAt)
    set_status(rec,"alive")
    stat_add(ally,"Revives",1)
    stat_add(ally,"Healing",healedAmount)
    progression(ally,"Revive",1,rec.Identity)
    if tonumber(healedAmount) and healedAmount>0 then progression(ally,"AllyHeal",healedAmount,rec.Identity) end
    return true
end
function round.CanInteract(ply)
    if round.IsRestricted(ply) or player_valid(ply) and ply.HVM_RoundRestrictedReturn then return false end
    if not round.IsDriving() or duty(ply) then return true end
    local p=snapshot().Phase
    if p==phase.IDLE or p==phase.WARMUP then return player_valid(ply) and ply:Alive() end
    local rec=round.GetParticipant(ply)
    return rec~=nil and rec.Status=="alive" and ply:Alive()
        and (not round.Downed or not round.Downed.IsReviving(ply))
        and (p==phase.ACTIVE and now()<snapshot().EndsAt or p==phase.PREPARATION and rec.Team==HUMAN and round.PreparationInteract(snapshot()))
end
-- Server-only input gate. Client NW2 values are never used as authority.
function round.CanFreeObserve(ply)
    if not round.IsHuntOpen() or not player_valid(ply) or duty(ply)
        or HVM.AdminDuty and HVM.AdminDuty.IsRestricted and HVM.AdminDuty.IsRestricted(ply) then return false end
    local rec=round.GetParticipant(ply)
    return rec and rec.Status=="dead" or not rec and ply.HVM_RoundQueuedJoin==true or false
end
function round.GetInputLock(ply)
    if round.IsRestricted(ply) then
        local frozen=HVM.AdminDuty and HVM.AdminDuty.IsFrozen and HVM.AdminDuty.IsFrozen(ply)
        return frozen==true,frozen==true
    end
    if not round.IsDriving() or not player_valid(ply) or duty(ply) then return false,false end
    local rec=round.GetParticipant(ply)
    local hold=round.Space and round.Space.GetHold(ply)
    if hold and hold.Serial and hold.Serial~=ply.HVM_SpawnSerial then hold=nil end
    local blocked,look=round.InputLockPolicy(snapshot(),ply:Team(),rec and rec.Status,hold~=nil,hold and hold.Black,round.CanFreeObserve(ply))
    return blocked,look,look and (hold and hold.Angles or ply.HVM_RoundWaitAngles) or nil
end
function round.CanCombat(ply)
    if round.IsRestricted(ply) or player_valid(ply) and ply.HVM_RoundRestrictedReturn then return false end
    if not round.IsDriving() then return true end
    local rec=round.GetParticipant(ply)
    return round.IsHuntOpen() and rec~=nil and rec.Status=="alive"
        and (not round.Downed or not round.Downed.IsReviving(ply))
end
-- A committed human can be hurt by the environment during the actual
-- grace window, not in warmup/selection/reveal/release. Combat is still closed.
local function grace_environment_record(ply)
    local state=snapshot()
    if not round.IsDriving() or state.Phase~=phase.PREPARATION or round.GetPreparationStage(state)~="grace"
        or now()>=state.EndsAt or not player_valid(ply) or duty(ply) or round.IsRestricted(ply)
        or ply.HVM_PendingSelection or ply.HVM_RoundRestrictedReturn or ply:Team()~=HUMAN then return end
    local rec=round.GetParticipant(ply)
    if rec and rec.Team==HUMAN and rec.Status=="alive" then return rec end
end
function round.IsGraceEnvironmentTarget(ply)
    return grace_environment_record(ply)~=nil and ply:Alive()
end
function round.NoteGraceEnvironmentalHit(ply,damage)
    local rec=grace_environment_record(ply)
    if not rec or not ply:Alive() then return end
    -- Only a native DoPlayerDeath with the exact admitted damage evidence
    -- from the same life/tick can settle a lifetime (not round) death.
    rec.GraceEnvironmentHit={Serial=ply.HVM_SpawnSerial,At=now(),Source=damage:GetAttacker(),
        Inflictor=damage:GetInflictor(),Kind=damage.GetDamageType and damage:GetDamageType() or nil}
end
function round.ConfirmGraceEnvironmentalDeath(ply,damage)
    local rec=grace_environment_record(ply)
    local hit=rec and rec.GraceEnvironmentHit
    if not hit or not damage or hit.Serial~=ply.HVM_SpawnSerial or hit.At~=now()
        or hit.Source~=damage:GetAttacker() or hit.Inflictor~=damage:GetInflictor()
        or hit.Kind~=(damage.GetDamageType and damage:GetDamageType() or nil) then return false end
    hit.Confirmed=true
    return true
end
function round.IsGraceEnvironmentalDeath(ply)
    local rec=grace_environment_record(ply)
    local hit=rec and rec.GraceEnvironmentHit
    return hit~=nil and hit.Confirmed==true and hit.Serial==ply.HVM_SpawnSerial and hit.At==now()
end
-- Damage to ordinary world entities remains unrestricted when the driver is
-- disabled. Outside the hunt only explicitly admitted grace hazards can hurt
-- a committed human; no player attack/direct addon action receives this bypass.
function round.BlockDamage(target,attacker,environmental)
    if player_valid(attacker) and round.IsRestricted(attacker) then return true end
    if not round.IsDriving() then return false end
    if environmental==true and (not player_valid(attacker) or attacker==target)
        and round.IsGraceEnvironmentTarget(target) then return false end
    if player_valid(attacker) and not duty(attacker) and not round.CanCombat(attacker) then return true end
    if player_valid(target) and not duty(target) then
        local rec=round.GetParticipant(target)
        if not round.IsActive() or now()>=snapshot().EndsAt or not rec
            or (rec.Status~="alive" and rec.Status~="downed") then return true end
    end
    return false
end
function round.DirectAction(attacker,target)
    -- Managed add-on Grab/Jumpscare can kill without DamageInfo. During the
    -- hunt, a human's first lethal direct action becomes a downed episode.
    if not round.IsDriving() then return false end
    if round.BlockDamage(target,attacker) then return true end
    local rec=round.GetParticipant(target)
    if rec and rec.Team==HUMAN then
        if rec.Status=="downed" then return true end
        if rec.Status=="alive" and round.Downed then
            local before=target:Health()
            if round.Downed.Begin(target,attacker) then
                if round.RecordDamage then round.RecordDamage(attacker,target,math.max(0,before-target:Health())) end
                return true
            end
        end
    end
    return false
end

local function internal_kill(ply)
    if not ply:Alive() then return end
    ply.HVM_RoundInternalDeath=true
    local ok,err=pcall(ply.KillSilent,ply)
    ply.HVM_RoundInternalDeath=nil
    if not ok then HVM.Log.Warn("[Round] Internal silent death failed: "..tostring(err)) end
end
local function clear_free_observer(ply,fixed)
    if not player_valid(ply) or not ply.HVM_RoundFreeObserver then return end
    ply.HVM_RoundFreeObserver=nil
    ply.HVM_RoundObserverCycle=nil
    ply:SetNW2Bool("HVM.Round.FreeObserver",false)
    if fixed then ply:Spectate(OBS_MODE_FIXED);ply:SpectateEntity(NULL) end
end
local function ensure_free_observer(ply)
    if not round.CanFreeObserve(ply) then return false end
    local mode=OBS_MODE_ROAMING or 6 -- engine observer mode, no followed entity
    local enter=not ply.HVM_RoundFreeObserver or ply:Team()~=TEAM_SPECTATOR or ply:Alive()
    if enter then
        HVM.Monsters.Cleanup(ply);internal_kill(ply)
        ply:SetTeam(TEAM_SPECTATOR);ply:StripWeapons();ply:RemoveAllAmmo()
        ply:SetNoDraw(true);ply:DrawShadow(false);ply:SetNotSolid(true);ply:GodEnable()
        ply.HVM_RoundInputAngle=nil;ply.HVM_RoundWaitAngles=nil
        ply:SetNW2Bool("HVM.Round.HuntLocked",false);ply:SetNW2Bool("HVM.Round.Blackout",false)
        ply.HVM_RoundFreeObserver=true;ply:SetNW2Bool("HVM.Round.FreeObserver",true)
    end
    if enter or ply.GetObserverMode and ply:GetObserverMode()~=mode or ply.GetObserverTarget and IsValid(ply:GetObserverTarget()) then
        ply:Spectate(mode);ply:SpectateEntity(NULL)
        if MOVETYPE_OBSERVER then ply:SetMoveType(MOVETYPE_OBSERVER) end
    end
    return true
end
-- An observer click may relocate the free camera once; it is never a
-- request to follow/possess another entity. The input gate still strips every
-- attack bit, and the server alone chooses the target and destination.
local OBSERVER_CYCLE="HVM.Round.ObserverCycleV2"
util.AddNetworkString(OBSERVER_CYCLE)
net.Receive("HVM.Round.ObserverCycleV1",function() end) -- retire the old ACK layout on AutoRefresh
local observerOffsets={ {100,0,24},{-100,0,24},{0,100,24},{0,-100,24},{50,50,45},{-50,-50,45} }
local function observer_destination(ply,target,body)
    local center=body.WorldSpaceCenter and body:WorldSpaceCenter() or body:GetPos()+Vector(0,0,35)
    local mins,maxs=Vector(-6,-6,-6),Vector(6,6,6)
    local filter={ply,target,body}
    for _,offset in ipairs(observerOffsets) do
        local to=center+Vector(offset[1],offset[2],offset[3])
        if not util.IsInWorld or util.IsInWorld(to) then
            local trace=util.TraceHull({start=center,endpos=to,mins=mins,maxs=maxs,filter=filter,mask=MASK_SOLID})
            if not trace.Hit and not trace.StartSolid and not trace.AllSolid then return to,center end
        end
    end
end
local function observer_target(ply)
    if not player_valid(ply) or not ply:Alive() or duty(ply) or round.IsRestricted(ply)
        or ply.sam_get_nwvar and ply:sam_get_nwvar("cloaked",false)==true then return end
    local rec=round.GetParticipant(ply)
    if not rec or rec.Status~="alive" and rec.Status~="downed"
        or rec.Team~=HUMAN and rec.Team~=MONSTER or ply:Team()~=rec.Team then return end
    local body=HVM.Monsters.GetBody and HVM.Monsters.GetBody(ply)
    if IsValid(body) then
        local session=ply.HVM_BodySession
        if not session or session.body~=body or not session.linked or session.dying or session.releasing then return end
    else body=ply end
    if body.GetNoDraw and body:GetNoDraw() or body.IsMarkedForDeletion and body:IsMarkedForDeletion()
        or body.Health and body:Health()<=0 then return end
    return body
end
net.Receive(OBSERVER_CYCLE,function(length,ply)
    if length~=1 or not round.CanFreeObserve(ply) or ply:Alive() or ply:Team()~=TEAM_SPECTATOR
        or not ply.HVM_RoundFreeObserver or ply.HVM_TeamPickerOpen
        or ply:GetObserverMode()~=(OBS_MODE_ROAMING or 6)
        or ply.GetObserverTarget and IsValid(ply:GetObserverTarget()) then return end
    local state=snapshot()
    local cycle=ply.HVM_RoundObserverCycle
    local at=now()
    if cycle and at<cycle.NextAt then return end
    local previous=cycle and cycle.Round==state.Round and cycle.UserID
    cycle={Round=state.Round,NextAt=at+.35,UserID=previous}
    ply.HVM_RoundObserverCycle=cycle
    local forward=net.ReadBool()
    local candidates={}
    for _,target in ipairs(player.GetAll()) do
        local body=observer_target(target)
        if body then candidates[#candidates+1]={Ply=target,Body=body,ID=target:UserID()} end
    end
    table.sort(candidates,function(a,b)return a.ID<b.ID end)
    if #candidates==0 then return end
    -- Starting without a prior target: next starts at first, previous last.
    -- A disconnected prior UID still anchors the sorted insertion point.
    local start=forward and 1 or #candidates
    if previous then
        for i,row in ipairs(candidates) do
            if forward and row.ID>previous then start=i;break end
            if not forward and row.ID<previous then start=i end
        end
    end
    for i=0,#candidates-1 do
        local index=(start-1+(forward and i or -i))%#candidates+1
        local row=candidates[index]
        if observer_target(row.Ply)==row.Body then
            local pos,look=observer_destination(ply,row.Ply,row.Body)
            if pos then
                cycle.UserID=row.ID
                -- Relocation preserves native roaming and existing input.
                ply:SetPos(pos)
                ply:SetEyeAngles((look-pos):Angle())
                local record=round.GetParticipant(row.Ply)
                local class=record and HVM.Classes.Get(record.ClassID)
                local public=HVM.PublicProfile
                local level=row.Ply:IsBot() and 0 or public and public.Level and public.Level(row.Ply)
                if type(level)~="number" or level%1~=0 or level<0 or level>100 then level=127 end
                -- Only this verified observer receives the public identity
                -- needed for the short-lived relocation card. No XP/chance.
                net.Start(OBSERVER_CYCLE);net.WriteUInt(state.Round,31);net.WriteUInt(state.Revision,31)
                net.WriteEntity(row.Ply);net.WriteUInt(row.ID,32);net.WriteUInt(record.Team,8)
                net.WriteUInt(level,7);net.WriteString(class and class.Team==record.Team and class.ID or "")
                net.WriteString(row.Ply:Nick());net.Send(ply)
                return
            end
        end
    end
end)
local function activate_free_observers()
    for _,ply in ipairs(player.GetAll()) do
        if ply.HVM_RoundRestrictedReturn and not round.IsRestricted(ply) and round.ResumeRestricted then round.ResumeRestricted(ply) end
        if not ensure_free_observer(ply) then clear_free_observer(ply,not round.IsRestricted(ply)) end
    end
end
local function observer(ply,rec)
    if not player_valid(ply) or duty(ply) then return end
    if round.Space then round.Space.Unlock(ply) end
    if round.Downed then round.Downed.Clear(ply) end
    HVM.Monsters.Cleanup(ply)
    internal_kill(ply)
    ply:SetTeam(TEAM_SPECTATOR)
    ply.HVM_HasChosenTeam=true
    ply.HVM_ClassID=nil
    ply.HVM_AbilityLoadout=nil
    ply.HVM_PendingSelection=nil
    ply.HVM_PickerCamera=false;ply.HVM_TeamPickerOpen=false
    ply.HVM_ChoosingTeam=false
    HVM.Classes.PublishSelection(ply,nil)
    ply:StripWeapons();ply:RemoveAllAmmo()
    ply:SetNoDraw(true);ply:DrawShadow(false);ply:SetNotSolid(true)
    if not ensure_free_observer(ply) then
        clear_free_observer(ply,false)
        rec.SpectateTarget,rec.SpectateEntity,rec.SpectateMode=nil,nil,OBS_MODE_FIXED
        ply:Spectate(OBS_MODE_FIXED);ply:SpectateEntity(NULL)
    end
end
local function role_snapshot(rec)
    if not rec then return end
    if roles then return human_preference(rec.Ply) end
    return {Team=rec.Team,ClassID=rec.ClassID,Loadout=rec.Loadout}
end
local function awaiting(rec)
    return rec and (rec.Status=="selecting_monster" or rec.Status=="waiting_monster" or rec.Status=="waiting_human")
end
local function fixed_monster(ply,rec)
    observer(ply,rec)
    -- Never use the ally camera during hidden preparation.
    rec.SpectateTarget,rec.SpectateEntity,rec.SpectateMode=nil,nil,OBS_MODE_FIXED
    ply:Spectate(OBS_MODE_FIXED);ply:SpectateEntity(NULL)
    ply.HVM_RoundWaitAngles=ply:EyeAngles()
    if ply.SetNW2Angle then ply:SetNW2Angle("HVM.Round.LockAngle",ply.HVM_RoundWaitAngles) end
    ply:SetNW2Bool("HVM.Round.HuntLocked",true)
    ply:SetNW2Bool("HVM.Round.Blackout",true)
end
function round.GetMonsterAssignment(ply)
    if not round.UsesRoleLottery() or round.IsRestricted(ply) then return end
    local rec=round.GetParticipant(ply)
    if awaiting(rec) and rec.Team==MONSTER and round.GetPreparationStage(snapshot())=="selection" then return rec end
end
-- Start the actual decision window after the client has presented the reveal.
-- The initial hard cap also covers a missing acknowledgement, slow loading,
-- or a client deliberately refusing to acknowledge.
local function selection_seconds()
    return bounded((cfg().Roles or {}).SelectionSeconds,30,5,30)
end
local function entry_end(at)
    local settings=cfg().Roles or {}
    return at+bounded(settings.RevealSeconds,3,0,3)+bounded(settings.ReadyGraceSeconds,8,1,8)
end
local function selection_hard_end(at,replacement)
    local settings=cfg().Roles or {}
    local base=replacement and bounded(settings.ReplacementSelectionSeconds,selection_seconds(),5,30) or selection_seconds()
    return entry_end(at)+base
end
function round.MonsterPickerReady(ply,nonce)
    local rec=round.GetMonsterAssignment(ply)
    if not rec or rec.Status~="selecting_monster" or rec.Nonce~=nonce or rec.SelectionReady
        or now()>=(rec.EntryEnds or rec.SelectionEnds) then return false end
    rec.SelectionReady=true
    rec.SelectionEnds=math.min(rec.SelectionHardEnds or rec.SelectionEnds,now()+(rec.SelectionWindow or selection_seconds()))
    HVM.Teams.BroadcastPickerState()
    return true
end
function round.ChooseAssignedMonster(ply,classID,choices,nonce)
    local rec=round.GetMonsterAssignment(ply)
    if not rec or rec.Status~="selecting_monster" or nonce~=rec.Nonce or not rec.SelectionReady or now()>=rec.SelectionEnds then return false end
    local class=HVM.Classes.Get(classID)
    local loadout=class and class.Team==MONSTER and HVM.Classes.IsAvailable(class) and HVM.Classes.ValidateLoadout(class,choices)
    if not loadout then return false end
    rec.ClassID,rec.Loadout=class.ID,loadout
    if util and util.PrecacheModel and type(class.Model)=="string" and class.Model~="" then util.PrecacheModel(class.Model) end
    rec.Confirmed=true
    set_status(rec,"waiting_monster")
    return true
end
local function queue(ply,desired,silent)
    if not player_valid(ply) or duty(ply) or round.IsRestricted(ply) then return end
    if round.Space then round.Space.Unlock(ply) end
    if round.Downed then round.Downed.Clear(ply) end
    HVM.Monsters.Cleanup(ply)
    ply.HVM_RoundQueuedJoin=true
    ply.HVM_RoundWaitAngles=ply.HVM_RoundWaitAngles or ply:EyeAngles()
    ply.HVM_RoundQueuedSelection=desired or ply.HVM_RoundQueuedSelection
    ply.HVM_HasChosenTeam=false
    ply.HVM_ClassID=nil
    ply.HVM_AbilityLoadout=nil
    ply.HVM_PendingSelection=nil
    ply:SetTeam(TEAM_UNASSIGNED)
    HVM.Classes.PublishSelection(ply,nil)
    ply:StripWeapons()
    ply:RemoveAllAmmo()
    ply:SetNoDraw(true)
    ply:DrawShadow(false)
    ply:SetNotSolid(true)
    ply:SetMoveType(MOVETYPE_NONE)
    ply:GodEnable()
    ensure_free_observer(ply)
    HVM.Teams.CloseForDuty(ply) -- just close the picker; no duty transition
    if not silent and not ply:IsBot() and not ply.HVM_RoundWaitNotice then
        ply.HVM_RoundWaitNotice=true
        ply:ChatPrint("Раунд уже идёт. Вы сможете выбрать сторону перед следующим раундом.")
    end
end
local function quarantine_nonparticipants()
    if not roles then return end
    for _,ply in ipairs(player.GetAll()) do
        if player_valid(ply) and not duty(ply) and not round.IsRestricted(ply) and not ply.HVM_RoundRestrictedReturn
            and human_side(ply:Team()) and not round.GetParticipant(ply) and not ply.HVM_RoundQueuedJoin then
            local pref=human_preference(ply)
            queue(ply,pref,true)
            if not round.CanFreeObserve(ply) then
                internal_kill(ply)
                ply:SetTeam(TEAM_SPECTATOR);ply:Spectate(OBS_MODE_FIXED);ply:SpectateEntity(NULL)
            end
        end
    end
end
function round.QueueJoin(ply)
    if not round.IsDriving() or round.CanChoose(ply) then return false end
    queue(ply)
    return true
end
function round.QueueDutyReturn(ply,saved)
    if round.IsRestricted(ply) then return false end
    local p=snapshot().Phase
    if not round.IsDriving() or p==phase.IDLE or p==phase.WARMUP then return false end
    if player_valid(ply) then
        -- Duty exit's current team may still be administration. It has already
        -- revoked the duty state; transition to unassigned before queueing.
        ply:SetTeam(TEAM_UNASSIGNED)
        ply.HVM_DutyReturnSnapshot=nil
        local desired
        if roles then desired=human_preference(ply)
        elseif saved then desired={Team=saved.teamID,ClassID=saved.classID,Loadout=saved.loadout} end
        queue(ply,desired)
    end
    return true
end
local function withdraw(rec,at,internalFailure)
    if not internalFailure then rec.RetryEligible=nil end
    if rec.Status=="withdrawn" then return end
    if internalFailure and rec.Team==MONSTER and rec.Confirmed and round.GetPreparationStage(snapshot())=="release" then
        rec.RetryEligible=true
    end
    -- Preserve consent across disconnect/duty even if the entity is already
    -- invalid. Only an unconfirmed real assignment triggers the ready gate.
    if roles and rec.Team==MONSTER and rec.Status=="selecting_monster" and not rec.Confirmed and not rec.Bot then
        roles.MarkDeclinedIdentity(rec.Identity)
    end
    rec.BeforeWithdrawStatus=rec.Status
    rec.WithdrawAt=at
    local state=snapshot()
    if state.Phase==phase.ACTIVE then at=math.min(at,state.EndsAt) end
    pause_alive(rec,at)
    set_status(rec,"withdrawn")
    local ply=rec.Ply
    if round.Space then round.Space.Unlock(ply) end
    if round.Downed then round.Downed.Clear(ply) end
end
-- Refusal or timeout changes the same committed record into a human
-- reservation, never a new participant or a second lottery chance.
-- SAM punishment is not a respawn/spectate action. Preserve its native
-- position and lock; only the administrator module owns physical suspension.
function round.SuspendRestricted(ply,jailed,force)
    if not player_valid(ply) or duty(ply) or not round.IsRestricted(ply) then return false end
    local rec=round.GetParticipant(ply)
    local state=snapshot()
    if not force and not jailed then
        if not round.IsDriving() and not ply.HVM_PendingSelection and not ply.HVM_LoadoutPending then return true end
        if state.Phase==phase.ACTIVE and rec and (rec.Status=="alive" or rec.Status=="downed" or rec.Status=="dead") then
            if not rec.RestrictedFrozen then
                rec.RestrictedFrozen=true
                pause_alive(rec,math.min(now(),state.EndsAt))
            end
            clear_free_observer(ply,false)
            return true
        end
    end
    if ply.HVM_RoundRestrictedReturn then return true end
    local saved=human_preference(ply) or role_snapshot(rec)
    ply.HVM_RoundRestrictedReturn={Selection=saved}
    if records[ply] then withdraw(records[ply],now()) end
    permits[ply]=nil
    ply.HVM_SpawnSerial=(ply.HVM_SpawnSerial or 0)+1
    ply.HVM_PendingSelection=nil;ply.HVM_LoadoutPending=nil
    ply.HVM_RoundQueuedJoin=nil;ply.HVM_RoundQueuedSelection=nil
    clear_public(ply)
    if ply.HVM_TeamPickerOpen then HVM.Teams.CloseForDuty(ply) end
    if HVM.AdminDuty and HVM.AdminDuty.SuspendRoundRestricted then HVM.AdminDuty.SuspendRoundRestricted(ply) end
    return true
end
function round.ResumeRestricted(ply)
    if not player_valid(ply) or duty(ply) or round.IsRestricted(ply) then return false end
    local rec=round.GetParticipant(ply)
    local thawed=rec and rec.RestrictedFrozen
    if thawed then
        rec.RestrictedFrozen=nil
        if rec.Team==HUMAN and rec.Status=="alive" and round.IsHuntOpen() then rec.AliveSince=now() end
        if rec.Status=="dead" then ensure_free_observer(ply) end
    end
    local suspended=ply.HVM_RoundRestrictedReturn
    if not suspended then return thawed==true end
    if not round.IsDriving() and not round.CanChoose(ply) then return false end
    ply.HVM_RoundRestrictedReturn=nil
    local state=snapshot()
    if round.IsDriving() and state.Phase~=phase.IDLE and state.Phase~=phase.WARMUP then
        queue(ply,suspended.Selection,true)
    else
        ply.HVM_RoundQueuedJoin=true;ply.HVM_RoundQueuedSelection=suspended.Selection
        if not round.IsDriving() and round.CanChoose(ply) and open_waiting then open_waiting() end
    end
    return true
end
function round.OnRestrictionChanged(ply,restricted,jailed,frozen)
    if restricted then return round.SuspendRestricted(ply,jailed==true) end
    return round.ResumeRestricted(ply)
end
local function decline_monster(rec,at,explicit)
    local ply=rec.Ply
    if not player_valid(ply) or duty(ply) or round.IsRestricted(ply) or rec.Status~="selecting_monster" or rec.Confirmed then return false end
    roles.MarkDeclinedIdentity(rec.Identity)
    local pref=roster.PreferenceOrDefault(ply)
    if not pref then
        rec.HumanFallbackFailed=true;withdraw(rec,at);queue(ply,nil,true)
        HVM.Teams.CloseForDuty(ply)
        return true
    end
    rec.Team,rec.ClassID,rec.Loadout=HUMAN,pref.ClassID,pref.Loadout
    rec.RefusedMonster=true;rec.Confirmed=nil;rec.Nonce=nil;rec.SelectionReady=nil;rec.EntryEnds=nil;rec.SelectionEnds=nil;rec.SelectionHardEnds=nil;rec.SelectionWindow=nil
    set_status(rec,"waiting_human")
    HVM.Teams.CloseForDuty(ply)
    fixed_monster(ply,rec)
    ply:ChatPrint(explicit and "Назначение передано. В этом раунде вы играете за человека." or "Время выбора истекло. В этом раунде вы играете за человека.")
    return true
end
function round.DeclineMonsterAssignment(ply,nonce)
    local rec=round.GetMonsterAssignment(ply)
    if not rec or rec.Status~="selecting_monster" or nonce~=rec.Nonce or now()>=rec.SelectionEnds then return false end
    return decline_monster(rec,now(),true)
end
round.DeclineMonsterSelection=round.DeclineMonsterAssignment
function round.BeforePlayerSpawn(ply)
    if player_valid(ply) and not duty(ply) and round.IsRestricted(ply) then
        round.SuspendRestricted(ply,true,true)
        return true
    end
    if not round.IsDriving() or duty(ply) then return false end
    local state=snapshot()
    if state.Phase==phase.IDLE or state.Phase==phase.WARMUP then return false end
    local rec=round.GetParticipant(ply)
    if rec and permits[ply]==rec then return false end
    if records[ply] then records[ply].RetryEligible=nil end
    -- Base respawn, SAM respawn, direct Spawn() and late assignments cannot
    -- introduce a new combat body. A genuine final spectator stays one.
    if awaiting(rec) then fixed_monster(ply,rec);return true end
    if rec and rec.Status=="dead" then observer(ply,rec);return true end
    if rec and rec.Status=="respawning" then
        internal_kill(ply)
        ply:StripWeapons()
        return true
    end
    if rec then
        local desired=role_snapshot(rec)
        withdraw(rec,now())
        queue(ply,desired)
    else queue(ply) end
    return true
end
function round.HandleDeathThink(ply)
    if not round.IsDriving() or duty(ply) then return false end
    local p=snapshot().Phase
    return p~=phase.IDLE and p~=phase.WARMUP
end
-- The actual monster body can die a tick before its hidden player proxy.
-- Snapshot the first physical fatal timestamp and explicit attacker (which
-- may arrive just after CallOnRemove) for the round deadline.
function round.NoteBodyFatal(ply,session)
    local rec=round.IsActive() and round.GetParticipant(ply)
    if not rec or rec.Team~=MONSTER or rec.Status~="alive" then return end
    local fatal=rec.PendingBodyFatal
    if not fatal then
        local state=snapshot()
        fatal={Session=session,Serial=ply.HVM_SpawnSerial,At=now(),Cutoff=state.EndsAt}
        rec.PendingBodyFatal=fatal
    end
    if fatal.Session==session and session.deathCredit then fatal.Attacker=session.deathCredit.attacker end
end
function round.HandleDeath(victim,attacker)
    if not player_valid(victim) or victim.HVM_RoundInternalDeath or not round.IsDriving() then return end
    local rec=round.GetParticipant(victim)
    if not rec or awaiting(rec) or rec.Status=="dead" or rec.Status=="respawning" or rec.Status=="withdrawn"
        or rec.DeathSerial==victim.HVM_SpawnSerial then return end
    local state=snapshot()
    local fatal=rec.PendingBodyFatal
    if fatal and fatal.Serial~=victim.HVM_SpawnSerial then fatal=nil end
    -- A synthetic PlayerDeath on a still-living body cannot consume this
    -- life's serial, clear its downed timer, or grant a kill. The only live
    -- exceptions are our authoritative bleedout fallback and a previously
    -- recorded real managed-body fatal for this exact spawn transaction.
    if victim:Alive() and not (state.Phase==phase.ACTIVE and
        (rec.Team==HUMAN and rec.Status=="downed" and rec.Finalizing==true
         or rec.Team==MONSTER and rec.Status=="alive" and fatal and fatal.Session~=nil)) then return end
    rec.DeathSerial=victim.HVM_SpawnSerial
    if round.Space then round.Space.Unlock(victim) end
    if round.Downed then round.Downed.Clear(victim) end
    if state.Phase~=phase.ACTIVE then
        withdraw(rec,now())
        queue(victim,role_snapshot(rec))
        return
    end
    local silent=rec.PendingSilent
    if silent and silent.Serial~=victim.HVM_SpawnSerial then silent=nil end
    rec.BeforeDeathStatus=rec.Status
    rec.DeathAt=fatal and fatal.At or rec.Finalizing and math.min(now(),state.EndsAt)
        or silent and silent.At or now()
    local cutoff=fatal and fatal.Cutoff or silent and silent.Cutoff or state.EndsAt
    if fatal and IsValid(fatal.Attacker) then attacker=fatal.Attacker end
    rec.PendingBodyFatal=nil;rec.PendingSilent=nil
    pause_alive(rec,math.min(rec.DeathAt,cutoff))
    if rec.DeathAt<=cutoff then
        stat_add(rec,"Deaths",1)
        local owner=HVM.KillCredit and HVM.KillCredit.Resolve(attacker) or attacker
        local killer=round.GetParticipant(owner)
        if killer and killer~=rec and killer.Team~=rec.Team then
            stat_add(killer,"Kills",1)
            if not round.IsRestricted(owner) then
                if rec.Team==MONSTER then progression(killer,"KillMonster",1,rec.Identity)
                elseif rec.Team==HUMAN then progression(killer,"KillHuman",1,rec.Identity) end
                progression(rec,"Death",1,killer.Identity)
            end
        end
    end
    rec.DownAttacker=nil
    local delay=bounded(cfg().MonsterRespawnSeconds,8,0,120)
    if rec.Team==MONSTER and delay>0 and now()<state.EndsAt then
        set_status(rec,"respawning");rec.RespawnAt=rec.DeathAt+delay
    else
        set_status(rec,"dead")
        if round.IsRestricted(victim) then rec.RestrictedFrozen=true;clear_free_observer(victim,false) else observer(victim,rec) end
    end
end
function round.IsFinalizing(ply)
    local rec=round.GetParticipant(ply)
    if not rec then return false end
    local fatal=rec.PendingBodyFatal
    local silent=rec.PendingSilent
    return rec.Finalizing==true or ply.HVM_RoundBodyDeathTransfer==true and fatal~=nil
        and fatal.Serial==ply.HVM_SpawnSerial and fatal.At<=fatal.Cutoff
        or silent~=nil and silent.Serial==ply.HVM_SpawnSerial and silent.At<=silent.Cutoff
end
function round.CompleteBodyTransfer(ply,session)
    local rec=round.GetParticipant(ply)
    local fatal=rec and rec.PendingBodyFatal
    if not fatal or fatal.Session~=session or fatal.Serial~=ply.HVM_SpawnSerial then return end
    -- A provider/addon may throw or swallow the actual player death hook.
    -- The known body nevertheless died once at the recorded moment.
    round.HandleDeath(ply,fatal.Attacker or game.GetWorld())
    if ply:Alive() then internal_kill(ply) end
end
function round.Bleedout(ply,attacker)
    local rec=round.IsActive() and round.GetParticipant(ply)
    if not rec or rec.Team~=HUMAN or rec.Status~="downed" or rec.Finalizing then return false end
    rec.Finalizing=true
    local credit=HVM.KillCredit and HVM.KillCredit.Resolve(attacker) or attacker
    if not player_valid(credit) or duty(credit) then credit=game.GetWorld() end
    if ply:Alive() then
        local ok,err
        if HVM.KillCredit then ok,err=pcall(HVM.KillCredit.ForceSilent,ply,credit,credit)
        else ok,err=pcall(ply.Kill,ply) end
        if not ok then HVM.Log.Warn("[Round] Bleedout death failed: "..tostring(err)) end
        -- A throwing addon cannot retain a privileged synthetic-credit flag.
        ply.HVM_ForcedCredit=nil
    end
    -- Expiry is authoritative even if a third-party hook suppresses native
    -- death. Observer conversion also strips the body and all weapons.
    if rec.Status=="downed" then round.HandleDeath(ply,credit) end
    rec.Finalizing=nil
    return rec.Status=="dead"
end

-- Refresh once per second from existing connected role history and valid
-- next-round preferences. Profile requests read only a tiny cached snapshot.
local function chance_stage(state)
    return state.Phase==phase.IDLE or state.Phase==phase.WARMUP or state.Phase==phase.ACTIVE
        or state.Phase==phase.FINISHED and not driver.LastFinal and not driver.ForceMatchEnd
end
local function refresh_profile_chances(at,state)
    if not roles or not chance_stage(state) or driver.MonsterProviderReady==false then driver.ProfileChances=nil;return end
    if at<(driver.ProfileChanceAt or 0) and driver.ProfileChancePhase==state.Phase then return end
    driver.ProfileChanceAt=at+1;driver.ProfileChancePhase=state.Phase
    local nextBoundary=state.Phase==phase.ACTIVE or state.Phase==phase.FINISHED
    driver.ProfileChances=roster.Forecast(nextBoundary)
end
function round.ProfileChance(ply)
    if not roles or not round.IsDriving() or not player_valid(ply) or duty(ply)
        or HVM.AdminDuty and HVM.AdminDuty.IsRestricted and HVM.AdminDuty.IsRestricted(ply) then return {state="unavailable"} end
    local state=snapshot();local rec=round.GetParticipant(ply)
    if state.Phase==phase.PREPARATION then
        if rec and rec.Team==MONSTER and (rec.Status=="selecting_monster" or rec.Status=="waiting_monster" or rec.Status=="spawning" or rec.Status=="alive") then
            local history=roles.History[roles.Identity(ply)]
            return {state="assigned",percent=100,waitRounds=history and history.Wait or 0}
        end
        return {state="unavailable"}
    end
    if not chance_stage(state) or driver.ProfileChancePhase~=state.Phase then return {state="unavailable"} end
    local value=driver.ProfileChances and driver.ProfileChances[ply]
    if not value then return {state="unavailable"} end
    return {state=value.state,percent=value.percent,waitRounds=value.waitRounds}
end
local function spawn_record(rec)
    local ply=rec.Ply
    if not player_valid(ply) or duty(ply) or ply:UserID()~=rec.UserID then withdraw(rec,now());return false end
    if round.IsRestricted(ply) then round.SuspendRestricted(ply,true,true);return false end
    local class=HVM.Classes.Get(rec.ClassID)
    local valid=class and class.Team==rec.Team and HVM.Classes.IsAvailable(class)
        and HVM.Classes.ValidateLoadout(class,rec.Loadout)
    if not valid or not equal_loadout(valid,rec.Loadout) then
        HVM.Log.Warn("[Round] Класс/способности изменились перед спавном: "..ply:Nick())
        withdraw(rec,now(),true);queue(ply,role_snapshot(rec));return false
    end
    if round.Downed then round.Downed.Clear(ply) end
    if round.Space then round.Space.Unlock(ply) end
    HVM.Monsters.Cleanup(ply)
    if ply.UnSpectate then ply:UnSpectate() end
    ply.HVM_ClassID=rec.ClassID
    ply.HVM_AbilityLoadout=rec.Loadout
    ply.HVM_HasChosenTeam=true
    ply.HVM_ChoosingTeam=false
    ply.HVM_PendingSelection=nil
    ply.HVM_RoundQueuedJoin=nil;ply.HVM_RoundQueuedSelection=nil;ply.HVM_RoundWaitNotice=nil
    HVM.Teams.CloseForDuty(ply)
    ply:SetTeam(rec.Team)
    rec.ExpectedSerial=(ply.HVM_SpawnSerial or 0)+1
    rec.SpawnDeadline=now()+bounded(cfg().SpawnTimeout,6,1,30)
    rec.DeathSerial=nil;rec.DeathAt=nil;rec.BeforeDeathStatus=nil;rec.PendingBodyFatal=nil;rec.PendingSilent=nil
    set_status(rec,"spawning")
    permits[ply]=rec
    local ok,err=pcall(ply.Spawn,ply)
    permits[ply]=nil
    if not ok then
        HVM.Log.Warn("[Round] Spawn failed: "..tostring(err))
        withdraw(rec,now(),true);queue(ply,role_snapshot(rec));return false
    end
    return true
end
HVM.Events.Add("PlayerSpawned","HVM.Round.SpawnCommitted",function(ply,teamID)
    local rec=round.GetParticipant(ply)
    if not rec or rec.Status~="spawning" or teamID~=rec.Team or rec.ExpectedSerial~=ply.HVM_SpawnSerial then return end
    if round.IsRestricted(ply) then round.SuspendRestricted(ply,true,true);return end
    local state=snapshot()
    if state.Phase~=phase.PREPARATION and state.Phase~=phase.ACTIVE then return end
    if not ply:Alive() then return end
    if ply.HVM_ClassID~=rec.ClassID or not equal_loadout(rec.Loadout,ply.HVM_ActiveAbilities) then
        HVM.Log.Warn("[Round] Фактический класс/способности не совпали с резервом: "..ply:Nick())
        withdraw(rec,now(),true);queue(ply,role_snapshot(rec));return
    end
    set_status(rec,"alive")
    local valid=true
    if rec.Team==MONSTER and round.Space then
        if state.Phase==phase.PREPARATION and roles then
            valid=round.Space.SpawnOutside(ply,rec,map_config())
            if valid then valid=round.Space.Lock(ply,true,true) end
        elseif state.Phase==phase.PREPARATION then valid=round.Space.Prepare(ply,rec,map_config())
        else valid=round.Space.SpawnOutside(ply,rec,map_config()) end
    elseif round.Space and round.Space.EnsureHuman then valid=round.Space.EnsureHuman(ply) end
    if not valid then
        withdraw(rec,now(),true)
        queue(ply,role_snapshot(rec))
    elseif state.Phase==phase.ACTIVE and rec.Team==MONSTER and rec.RespawnAt and rec.RespawnAt<=now()
        and now()<state.EndsAt then
        rec.RespawnAt=nil
        progression(rec,"MonsterRespawn",1)
    end
end)
-- Lifecycle provider failure: validate the exact outstanding server permit.
-- Never use a generic Spawn() fallback for a committed body.
function round.FailCommittedSpawn(ply,serial,teamID)
    local rec=round.GetParticipant(ply)
    if not rec or rec.Status~="spawning" or rec.ExpectedSerial~=serial or ply.HVM_SpawnSerial~=serial
        or rec.Team~=teamID or ply:Team()~=teamID then return false end
    local state=snapshot()
    if state.Phase~=phase.PREPARATION and state.Phase~=phase.ACTIVE then return false end
    withdraw(rec,now(),true);queue(ply,role_snapshot(rec))
    return true
end
local function clear_buildings()
    if HVM.Building and HVM.Building.ClearRoundProps then HVM.Building.ClearRoundProps() end
end
local function reset_transient()
    if round.Downed then round.Downed.ClearAll() end
    if round.Space then round.Space.Clear();round.Space.WarnReset() end
    if round.MapVote then round.MapVote.Cancel() end
    if roles then roles.ClearDeclined() end
    for _,ply in ipairs(player.GetAll()) do clear_free_observer(ply,not round.IsRestricted(ply)) end
    driver.GraceReady=nil;driver.ChangePending=nil;driver.ChangeDeadline=nil;driver.WarmupWaitUntil=nil
    driver.ProfileChances=nil;driver.ProfileChanceAt=nil;driver.ProfileChancePhase=nil
    driver.ReleaseStarted=nil;driver.SpawnQueue=nil;driver.ReleaseRetriesQueued=nil;driver.SelectionEnds=nil;driver.GraceEnds=nil;driver.ReplacementHardEnds=nil;driver.PracticeCleared=nil
    if round.Space and round.Space.ClearMarkers then round.Space.ClearMarkers() end
    driver.FatalWaitUntil=nil
    driver.ForceMatchEnd=nil;driver.LastWinner=nil;driver.LastFinal=nil;driver.AdminForcedRound=nil
end
restore_role=function(ply,saved)
    if not player_valid(ply) or duty(ply) or round.IsRestricted(ply) or roles and (not saved or saved.Team~=HUMAN) then return false end
    if ply.UnSpectate then ply:UnSpectate() end
    local class=saved and HVM.Classes.Get(saved.ClassID)
    if not class or class.Team~=saved.Team or not human_side(saved.Team)
        or not HVM.Classes.IsAvailable(class) or not HVM.Teams.CanJoin(ply,saved.Team) then return false end
    local loadout=HVM.Classes.ValidateLoadout(class,saved.Loadout)
    if not loadout then return false end
    ply.HVM_HasChosenTeam=true
    ply.HVM_ChoosingTeam=false
    ply.HVM_ClassID=class.ID
    ply.HVM_AbilityLoadout=loadout
    ply.HVM_PendingSelection=nil
    ply:SetTeam(saved.Team)
    HVM.Classes.PublishSelection(ply,class)
    local ok,err=pcall(ply.Spawn,ply)
    if not ok then HVM.Log.Warn("[Round] Не удалось вернуть класс: "..tostring(err)) end
    return ok
end
open_waiting=function()
    for _,ply in ipairs(player.GetAll()) do
        if player_valid(ply) and not duty(ply)
            and not (HVM.AdminDuty and HVM.AdminDuty.IsRestricted and HVM.AdminDuty.IsRestricted(ply))
            and ply.HVM_RoundQueuedJoin and (not round.UsesRoleLottery() or cfg().CountBots~=false or not ply:IsBot()) then
            local saved=ply.HVM_RoundQueuedSelection
            if ply.HVM_TeamPickerOpen then HVM.Teams.CloseForDuty(ply) end
            ply.HVM_RoundQueuedJoin=nil;ply.HVM_RoundQueuedSelection=nil;ply.HVM_RoundWaitNotice=nil;ply.HVM_RoundWaitAngles=nil
            clear_public(ply)
            if not restore_role(ply,saved) then
                if ply.UnSpectate then ply:UnSpectate() end
                ply:SetTeam(TEAM_UNASSIGNED)
                ply.HVM_HasChosenTeam=false
                ply.HVM_ClassID=nil;ply.HVM_AbilityLoadout=nil
                local ok,err=pcall(ply.Spawn,ply)
                if not ok then HVM.Log.Warn("[Round] Обычный спавн не завершился: "..tostring(err)) end
                if ply:IsBot() and HVM.Teams.AssignBot then
                    if ok then
                        local assigned,failure=pcall(HVM.Teams.AssignBot,ply)
                        if not assigned then HVM.Log.Warn("[Round] Назначение бота не завершилось: "..tostring(failure)) end
                    end
                else HVM.Teams.OpenPicker(ply) end
            end
        end
    end
end
local function restore_roster(restoreAll)
    reset_transient()
    for ply,rec in pairs(records) do
        if player_valid(ply) and ply:UserID()==rec.UserID then
            -- Explicitly close the assigned picker before restoring a human
            -- role, even if PREPARATION never reached the client's snapshot.
            if rec.Team==MONSTER or ply.HVM_TeamPickerOpen then HVM.Teams.CloseForDuty(ply) end
            if round.IsRestricted(ply) then round.SuspendRestricted(ply,true,true) end
            clear_public(ply)
            if not duty(ply) and not round.IsRestricted(ply) and not ply.HVM_RoundRestrictedReturn and (restoreAll or roles and rec.Team==MONSTER or rec.Status=="dead" or rec.Status=="downed"
                or rec.Status=="respawning" or rec.Status=="spawning" or not ply:Alive()
                or ply:Team()==TEAM_SPECTATOR or ply:Team()==TEAM_UNASSIGNED) then
                ply.HVM_RoundQueuedJoin=true
                if roles then ply.HVM_RoundQueuedSelection=human_preference(ply)
                else ply.HVM_RoundQueuedSelection=ply.HVM_RoundQueuedSelection or role_snapshot(rec) end
            end
        end
        records[ply]=nil
    end
    for ply in pairs(permits) do permits[ply]=nil end
    open_waiting()
    HVM.Teams.BroadcastPickerState()
end
local function abort_start(reason)
    HVM.Log.Warn("[Round] "..reason)
    round.CancelStart()
    if roles then roles.RecordAbortedDeclines() end
    restore_roster(true)
    clear_buildings()
    if roles then driver.RetryNotBefore=now()+bounded((cfg().Roles or {}).RetryBackoffSeconds,5,1,20) end
end
local function begin_grace(list)
    -- Only the actual draw/spawn needs a stable order. Never sort during polling.
    table.sort(list,function(a,b)return a:UserID()<b:UserID() end)
    local started=now()
    if not round.SetPhase(phase.PREPARATION,roles and selection_hard_end(started)-started or 0,roles and "selection" or "grace") then return end
    if not roles then clear_buildings() end
    local current=snapshot()
    driver.GraceReady=false
    driver.SpawnDeadline=now()+bounded(cfg().SpawnTimeout,6,1,30)
    local picked,chances
    if roles then
        driver.Nonce=(driver.Nonce or 0)+1
        driver.SelectionEnds=selection_hard_end(started)
        driver.ReplacementHardEnds=selection_hard_end(driver.SelectionEnds,true)
        driver.DesiredMonsters=roles.Capacity(#list)
        driver.Replacements=0
        picked,chances=roles.Draw(list,driver.DesiredMonsters)
        driver.Planned=roles.Planned(list,driver.Completed)
        if round.SetPlannedRounds then round.SetPlannedRounds(driver.Planned) end
    end
    -- Commit the entire roster before the first spawn event can complete.
    for _,ply in ipairs(list) do
        local rec={Ply=ply,UserID=ply:UserID(),Round=current.Round,Team=ply:Team(),ClassID=ply.HVM_ClassID,
            Identity=roles and roles.Identity(ply),Bot=ply:IsBot(),Loadout=HVM.Classes.ValidateLoadout(HVM.Classes.Get(ply.HVM_ClassID),ply.HVM_AbilityLoadout),
            RefusedMonster=roles and roles.IsLotteryExcluded(ply) or nil,
            Status="spawning",Stats={Kills=0,Deaths=0,Damage=0,Healing=0,Revives=0,Repairs=0,Survival=0}}
        if roles and picked[ply] then
            rec.Team=MONSTER;rec.ClassID=nil;rec.Loadout=nil;rec.Nonce=driver.Nonce;rec.EntryEnds=entry_end(started);rec.SelectionEnds=rec.EntryEnds;rec.SelectionHardEnds=driver.SelectionEnds;rec.SelectionWindow=selection_seconds()
        end
        records[ply]=rec
        set_status(rec,roles and (picked[ply] and "selecting_monster" or "alive") or "spawning")
        if roles and ply.SetNW2Int then ply:SetNW2Int("HVM.Round.MonsterChance",math.floor((chances[ply] or 0)*100+.5)) end
    end
    quarantine_nonparticipants()
    for _,ply in ipairs(list) do
        local rec=records[ply]
        if roles and rec.Team==MONSTER then
            fixed_monster(ply,rec)
            if not ply:IsBot() then HVM.Teams.OpenPicker(ply) end
        elseif not roles then spawn_record(rec) end
    end
    HVM.Teams.BroadcastPickerState()
end
local function reconcile(at,state)
    for _,ply in ipairs(player.GetAll()) do
        if ply.HVM_RoundRestrictedReturn and not round.IsRestricted(ply) then round.ResumeRestricted(ply) end
    end
    quarantine_nonparticipants()
    for ply,rec in pairs(records) do
        if rec.RestrictedFrozen and not round.IsRestricted(ply) then round.ResumeRestricted(ply) end
        if rec.Status~="withdrawn" then
            if player_valid(ply) and not duty(ply) and round.IsRestricted(ply) then
                local jailed=HVM.AdminDuty and HVM.AdminDuty.IsJailed and HVM.AdminDuty.IsJailed(ply)
                if state.Phase==phase.ACTIVE and not jailed and (rec.Status=="alive" or rec.Status=="downed") and not ply:Alive() then
                    round.HandleDeath(ply,game.GetWorld())
                end
                round.SuspendRestricted(ply,jailed==true)
            elseif not player_valid(ply) or ply:UserID()~=rec.UserID or duty(ply)
                or (rec.Status~="dead" and not awaiting(rec) and ply:Team()~=rec.Team) then
                withdraw(rec,at)
            elseif awaiting(rec) then
                if ply:Team()~=TEAM_SPECTATOR or ply:Alive() then fixed_monster(ply,rec)
                elseif ply.GetObserverMode and ply:GetObserverMode()~=OBS_MODE_FIXED or ply.GetObserverTarget and IsValid(ply:GetObserverTarget()) then
                    ply:Spectate(OBS_MODE_FIXED);ply:SpectateEntity(NULL)
                end
            elseif rec.Status=="spawning" and at>=(rec.SpawnDeadline or math.huge) then
                HVM.Log.Warn("[Round] Не завершился спавн "..ply:Nick())
                withdraw(rec,at,true);queue(ply,role_snapshot(rec))
            elseif state.Phase==phase.ACTIVE and rec.Status=="respawning" and at>=(rec.RespawnAt or math.huge)
                and at<state.EndsAt then spawn_record(rec)
            elseif (rec.Status=="alive" or rec.Status=="downed") and not ply:Alive() then
                -- Native PlayerDeath normally accounted already; silent-only
                -- addon paths are finalized once without fabricating a killer.
                round.HandleDeath(ply,game.GetWorld())
            elseif state.Phase==phase.ACTIVE and rec.Status=="downed" and round.Downed
                and not round.Downed.IsDowned(ply) then
                -- A stale same-life rescue state must not leave an immortal
                -- participant; legitimate AutoRefresh keeps the rescue timer.
                HVM.Log.Warn("[Round] Не найдено состояние ранения: "..ply:Nick())
                round.Bleedout(ply,rec.DownAttacker)
            elseif rec.Status=="dead" then
                if not ensure_free_observer(ply) then clear_free_observer(ply,not round.IsRestricted(ply)) end
            end
        end
    end
    if state.Phase==phase.ACTIVE then activate_free_observers() end
end
local function counts(cutoff)
    local h,m,spawning,hDead,mPotential,readyCount,mDead=0,0,0,0,0,0,0
    for _,rec in pairs(records) do
        local status=rec.Status
        -- A disconnect, duty change or direct administrative death AFTER
        -- the deadline cannot retroactively change who was alive at it.
        if cutoff and status=="withdrawn" and rec.WithdrawAt and rec.WithdrawAt>cutoff then
            status=rec.BeforeWithdrawStatus
        end
        if cutoff and (status=="dead" or status=="respawning") and rec.DeathAt and rec.DeathAt>cutoff then
            status=rec.BeforeDeathStatus
        end
        if status=="spawning" then spawning=spawning+1 end
        if (status=="alive" or status=="downed" or status=="spawning") and player_valid(rec.Ply)
            and (cfg().CountBots~=false or not rec.Ply:IsBot()) then readyCount=readyCount+1 end
        if rec.Team==HUMAN then
            if status=="alive" or status=="downed" then h=h+1
            elseif status=="dead" then hDead=hDead+1 end
        elseif rec.Team==MONSTER then
            if status=="alive" then m=m+1 end
            if status=="dead" then mDead=mDead+1 end
            if status=="alive" or status=="respawning" or status=="spawning" then mPotential=mPotential+1 end
        end
    end
    return h,m,spawning,hDead,mPotential,readyCount,mDead
end
local function choose_default(rec)
    local list={}
    for _,class in ipairs(HVM.Classes.List(MONSTER)) do
        if HVM.Classes.IsAvailable(class) and not (rec.Tried and rec.Tried[class.ID]) then
            local loadout=HVM.Classes.ValidateLoadout(class,{})
            if loadout then list[#list+1]={ClassID=class.ID,Loadout=loadout} end
        end
    end
    if #list==0 then return false end
    local selected=list[math.random(#list)]
    rec.ClassID,rec.Loadout=selected.ClassID,selected.Loadout
    rec.Confirmed=true;rec.SelectionReady=true
    local class=HVM.Classes.Get(rec.ClassID)
    if util and util.PrecacheModel and class and type(class.Model)=="string" and class.Model~="" then util.PrecacheModel(class.Model) end
    set_status(rec,"waiting_monster")
    return true
end
-- Check the exact ratio on *this* ready roster, never the older lottery size.
local function confirmed_roster(includeWaitingHumans)
    local humans,reserved=0,0
    for _,rec in pairs(records) do
        if rec.Team==MONSTER and rec.Status=="waiting_monster" and rec.Confirmed and not round.IsRestricted(rec.Ply) then reserved=reserved+1
        elseif rec.Team==HUMAN and not round.IsRestricted(rec.Ply) and (rec.Status=="alive" or includeWaitingHumans and rec.Status=="waiting_human") then humans=humans+1 end
    end
    local total=humans+reserved
    return humans>=1 and reserved>=1 and total>=math.floor(bounded(cfg().MinPlayers,2,2,128)) and reserved==roles.Capacity(total)
end
local RELEASE_INTERVAL=.1
local function release_entries(retry)
    local entries={}
    for ply,rec in pairs(records) do
        if rec.Team==MONSTER and rec.Confirmed and player_valid(ply) and not duty(ply) and not round.IsRestricted(ply)
            and (not retry and rec.Status=="waiting_monster" or retry and rec.Status=="withdrawn" and rec.RetryEligible and not rec.Retried) then
            if retry then
                rec.Retried=true;rec.RetryEligible=nil
                if ply:IsBot() then
                    rec.Tried={[rec.ClassID]=true}
                    choose_default(rec)
                else
                    local class=HVM.Classes.Get(rec.ClassID)
                    if class and HVM.Classes.IsAvailable(class) then set_status(rec,"waiting_monster") end
                end
            end
            if rec.Status=="waiting_monster" then
                if retry then fixed_monster(ply,rec) end
                entries[#entries+1]={Rec=rec,Round=rec.Round,Nonce=rec.Nonce,ClassID=rec.ClassID,Serial=ply.HVM_SpawnSerial,ExpectedTeam=ply:Team()}
            end
        end
    end
    table.sort(entries,function(a,b)return a.Rec.UserID<b.Rec.UserID end)
    return entries
end
local function release_step(at)
    local q=driver.SpawnQueue
    if not q or q.NextIndex>#q.Entries then return false end
    if at+1e-6<q.NextAt then return true end
    -- At most one actual body start per tick. Validation is repeated just
    -- before dequeue, since a pending reservation may have disconnected.
    local entry=q.Entries[q.NextIndex]
    q.NextIndex=q.NextIndex+1;q.NextAt=at+RELEASE_INTERVAL
    local rec=entry.Rec
    local ply=rec.Ply
    if round.GetParticipant(ply)==rec and not round.IsRestricted(ply) and rec.Status=="waiting_monster" and rec.Confirmed
        and rec.Round==entry.Round and rec.Nonce==entry.Nonce and rec.ClassID==entry.ClassID
        and ply.HVM_SpawnSerial==entry.Serial and ply:Team()==entry.ExpectedTeam then
        spawn_record(rec)
    elseif rec.Status=="waiting_monster" then
        if round.IsRestricted(ply) then round.SuspendRestricted(ply,true,true)
        else
            withdraw(rec,at)
            if player_valid(ply) and not duty(ply) then queue(ply,role_snapshot(rec)) end
        end
    end
    return true
end
local function role_grace_tick(at)
    reconcile(at,snapshot())
    if round.Space then round.Space.Tick() end
    local stage=round.GetPreparationStage(snapshot())
    if stage=="selection" then
        local selecting=false
        for ply,rec in pairs(records) do
            if rec.Status=="selecting_monster" then
                if ply:IsBot() then
                    if not choose_default(rec) then withdraw(rec,at);queue(ply,role_snapshot(rec)) end
                    HVM.Teams.CloseForDuty(ply)
                elseif at>=rec.SelectionEnds then decline_monster(rec,at)
                else selecting=true end
            end
        end
        local reserved,humanTotal=0,0;local candidates={}
        for ply,rec in pairs(records) do
            if rec.HumanFallbackFailed then abort_start("Раунд отменён: не найден класс человека.");return end
            if rec.Team==MONSTER and rec.Status~="withdrawn" then reserved=reserved+1
            elseif rec.Team==HUMAN and (rec.Status=="alive" or rec.Status=="waiting_human") and player_valid(ply) and not duty(ply) then
                humanTotal=humanTotal+1
                if rec.Status=="alive" and not round.IsRestricted(ply) and not rec.RefusedMonster and not roles.IsLotteryExcluded(ply) then candidates[#candidates+1]=ply end
            end
        end
        if humanTotal==0 then abort_start("Раунд отменён: не осталось людей.");return end
        local target=roles.Capacity(reserved+humanTotal)
        local missing=math.min(math.max(0,target-reserved),#candidates,humanTotal-1)
        -- One replacement wave, after the first assignments resolve. The
        -- absolute deadline is fixed at initial reservation, never slid.
        if missing>0 and not selecting and (driver.Replacements or 0)<1 and at<driver.ReplacementHardEnds then
            driver.Replacements=1
            driver.Nonce=driver.Nonce+1
            local selected,chances=roles.Draw(candidates,missing)
            for ply,chance in pairs(chances) do if ply.SetNW2Int then ply:SetNW2Int("HVM.Round.MonsterChance",math.floor(chance*100+.5)) end end
            for ply in pairs(selected) do
                local rec=records[ply]
                rec.Team=MONSTER;rec.ClassID=nil;rec.Loadout=nil;rec.Nonce=driver.Nonce;rec.Confirmed=nil
                rec.SelectionHardEnds=math.min(selection_hard_end(at,true),driver.ReplacementHardEnds)
                rec.EntryEnds=math.min(entry_end(at),rec.SelectionHardEnds)
                rec.SelectionEnds=rec.EntryEnds;rec.SelectionReady=nil
                rec.SelectionWindow=bounded((cfg().Roles or {}).ReplacementSelectionSeconds,selection_seconds(),5,30)
                set_status(rec,"selecting_monster");fixed_monster(ply,rec)
                if not ply:IsBot() then HVM.Teams.OpenPicker(ply) end
            end
        end
        local deadline=at
        for _,rec in pairs(records) do
            if rec.Status=="selecting_monster" then deadline=math.max(deadline,rec.SelectionEnds) end
        end
        if deadline>at then round.SetDeadline(deadline);return end
        if not confirmed_roster(true) then abort_start("Раунд отменён: не хватило подтверждённых ролей.");return end
        driver.SpawnDeadline=at+bounded(cfg().SpawnTimeout,6,1,30)
        if not round.SetPreparationStage("setup",driver.SpawnDeadline) then return end
        if not driver.PracticeCleared then driver.PracticeCleared=true;clear_buildings() end
        if round.Space and round.Space.PlanSpawns then round.Space.PlanSpawns(map_config(),roles.Capacity(humanTotal+reserved)) end
        -- Only this boundary consumes training equipment and props. The
        -- actual grace begins after every retained human is ready.
        for ply,rec in pairs(records) do
            if rec.Team==HUMAN and not round.IsRestricted(ply) and (rec.Status=="alive" or rec.Status=="waiting_human") then
                rec.SetupRequired=true
                local pref=human_preference(ply)
                if pref then rec.ClassID,rec.Loadout=pref.ClassID,pref.Loadout;spawn_record(rec)
                else withdraw(rec,at);queue(ply,role_snapshot(rec)) end
            end
        end
        return
    elseif stage=="setup" then
        local _,_,spawning=counts()
        if spawning>0 and at<driver.SpawnDeadline then return end
        for _,rec in pairs(records) do
            if rec.SetupRequired and rec.Status~="alive" then abort_start("Раунд отменён: не завершилась подготовка человека.");return end
        end
        if not confirmed_roster() then abort_start("Раунд отменён: не хватило людей после подготовки.");return end
        round.SetPreparationStage("reveal",at+bounded((cfg().Roles or {}).HumanRevealSeconds,3,0,10))
        return
    elseif stage=="reveal" then
        if not confirmed_roster() then abort_start("Раунд отменён: состав изменился при распределении ролей.");return end
        if at<snapshot().EndsAt then return end
        driver.GraceEnds=at+bounded(map_config().Grace,duration("preparation",20,0,180),0,180)
        if round.SetPreparationStage("grace",driver.GraceEnds) and round.Space and round.Space.Advertise then round.Space.Advertise(map_config()) end
        return
    elseif stage=="grace" then
        if not confirmed_roster() then abort_start("Раунд отменён: состав изменился во время форы.");return end
        if at<snapshot().EndsAt then return end
        driver.ReleaseStarted=true
        local entries=release_entries(false)
        local timeout=bounded(cfg().SpawnTimeout,6,1,30)
        -- Initial + one retry batch, scheduling slack and per-record
        -- timeout. This is an absolute cap, never extended by a callback.
        driver.SpawnDeadline=at+2*timeout+2*#entries*RELEASE_INTERVAL+2
        if not round.SetPreparationStage("release",driver.SpawnDeadline) then return end
        driver.SpawnQueue={Entries=entries,NextIndex=1,NextAt=at}
        release_step(at)
        return
    elseif stage~="release" then return end
    if at>=driver.SpawnDeadline then abort_start("Раунд отменён: истёк срок загрузки монстров.");return end
    if release_step(at) then return end
    local h,m,spawning=counts()
    if spawning>0 then return end
    if not driver.ReleaseRetriesQueued then
        driver.ReleaseRetriesQueued=true
        local retries=release_entries(true)
        if #retries>0 then
            driver.SpawnQueue={Entries=retries,NextIndex=1,NextAt=at}
            release_step(at)
            return
        end
    end
    driver.SpawnQueue=nil
    if h==0 or m==0 or h+m<math.floor(bounded(cfg().MinPlayers,2,2,128)) or m~=roles.Capacity(h+m) then
        abort_start("Раунд отменён: нет безопасного состава после спавна.");return
    end
    local hunt=bounded(map_config().Duration,duration("active",600,10,3600),10,3600)
    if round.SetPhase(phase.ACTIVE,hunt) then
        driver.Attempted=driver.Attempted+1
        roles.Commit(records)
        if HVM.Stats and HVM.Stats.RoundStarted then HVM.Stats.RoundStarted(records) end
        activate_free_observers()
        for ply,rec in pairs(records) do
            if rec.Team==HUMAN and rec.Status=="alive" then rec.AliveSince=at
            elseif rec.Team==MONSTER and rec.Status=="alive" and round.Space then
                if round.Space.RecordRisk then round.Space.RecordRisk(ply,records) end
                round.Space.Unlock(ply)
            end
        end
        if round.Space and round.Space.ClearMarkers then round.Space.ClearMarkers() end
    end
end
local function grace_tick(at)
    if roles then return role_grace_tick(at) end
    reconcile(at,snapshot())
    if round.Space then round.Space.Tick() end
    local h,m,spawning,_,_,readyCount=counts()
    if spawning>0 and at<driver.SpawnDeadline then return end
    if h==0 or m==0 or readyCount<math.floor(bounded(cfg().MinPlayers,2,2,128)) then
        abort_start("Раунд отменён: не удалось собрать минимальный состав обеих сторон.");return
    end
    if not driver.GraceReady then
        driver.GraceReady=true
        local seconds=bounded(map_config().Grace,duration("preparation",20,0,180),0,180)
        round.SetDeadline(at+seconds)
        return
    end
    if at<snapshot().EndsAt then return end
    for ply,rec in pairs(records) do
        if rec.Team==MONSTER and rec.Status=="alive" and round.Space
            and not round.Space.Release(ply,rec,map_config()) then
            HVM.Log.Warn("[Round] Не найден безопасный выход для "..ply:Nick())
            withdraw(rec,at);queue(ply,role_snapshot(rec))
        end
    end
    local afterH,afterM,_,_,_,afterCount=counts()
    if afterH==0 or afterM==0 or afterCount<math.floor(bounded(cfg().MinPlayers,2,2,128)) then
        abort_start("Раунд отменён: после безопасного выхода не хватает состава.");return
    end
    local hunt=bounded(map_config().Duration,duration("active",600,10,3600),10,3600)
    if round.SetPhase(phase.ACTIVE,hunt) then
        if HVM.Stats and HVM.Stats.RoundStarted then HVM.Stats.RoundStarted(records) end
        activate_free_observers()
        for _,rec in pairs(records) do if rec.Team==HUMAN and rec.Status=="alive" then rec.AliveSince=at end end
    end
end
local function finish(winner,at)
    local state=snapshot()
    if state.Phase~=phase.ACTIVE then return end
    local cutoff=math.min(at,state.EndsAt)
    local forced=driver.AdminForcedRound==true or driver.ForceMatchEnd==true
    local competitive=winner=="humans" or winner=="monsters"
    local h,m=state.HumanScore,state.MonsterScore
    if winner=="humans" then h=math.min(65535,h+1)
    elseif winner=="monsters" then m=math.min(65535,m+1) end
    local completed=driver.Completed+(winner~="none" and 1 or 0)
    local planned=driver.Planned
    if roles then
        local eligible={}
        for _,ply in ipairs(player.GetAll()) do
            if player_valid(ply) and not duty(ply) and not round.IsRestricted(ply) and not ply.HVM_RoundRestrictedReturn and (cfg().CountBots~=false or not ply:IsBot()) and human_preference(ply) then eligible[#eligible+1]=ply end
        end
        planned=roles.Planned(eligible,completed)
    end
    local final=driver.ForceMatchEnd==true or completed>=(planned or series_limit())
        or roles and driver.Attempted>=math.floor(bounded((cfg().DynamicRounds or {}).Max,6,1,20))
    -- Publish exactly once. Failure does not alter scores, consume a round,
    -- finalize persistent statistics or leave a fake result packet behind.
    if not round.Finish(duration("finished",15,3,120),h,m,planned) then return end
    driver.Completed=completed;driver.Planned=planned
    driver.LastWinner=winner;driver.LastFinal=final
    for _,rec in pairs(records) do pause_alive(rec,cutoff) end
    -- At cutoff the risk award is independent of voluntary activity;
    -- the progression settlement validates competitive roster and identity.
    if roles and competitive and not forced then
        for ply,rec in pairs(records) do
            local status=rec.Status
            if (status=="dead" or status=="respawning") and rec.DeathAt and rec.DeathAt>cutoff then
                status=rec.BeforeDeathStatus or status
            end
            if rec.Risk and rec.HVMStatsRun and rec.HVMStatsRun.Competitive and status=="alive"
                and player_valid(ply) and not ply:IsBot() and not duty(ply) and not round.IsRestricted(ply) then
                rec.RiskSurvived=true
            end
        end
    end
    if HVM.Stats and HVM.Stats.RoundFinished then HVM.Stats.RoundFinished(records,winner,{Competitive=competitive,Cutoff=cutoff,Forced=forced}) end
    driver.AdminForcedRound=nil
    if final and HVM.Stats and HVM.Stats.MatchFinished then HVM.Stats.MatchFinished(true,records) end
    -- Settlement is in-memory and the result includes its authoritative XP.
    -- Publish before slower physical cleanup.
    if round.Results then
        local ok,err=pcall(round.Results.Publish,records,snapshot(),winner,final)
        if not ok then HVM.Log.Warn("[Round] Results publish failed: "..tostring(err)) end
    end
    for _,ply in ipairs(player.GetAll()) do clear_free_observer(ply,not round.IsRestricted(ply)) end
    if round.Downed then round.Downed.ClearAll() end
    for ply,rec in pairs(records) do
        if round.Space and round.GetParticipant(ply)==rec and not round.IsRestricted(ply) and ply:Alive()
            and (rec.Status=="alive" or rec.Status=="downed") then round.Space.Lock(ply,false,true) end
    end
    clear_buildings()
end

-- SAM commands only request the standard authoritative transition; they
-- never award scores directly, bypass participants or execute changelevel.
function round.AdminEndRound()
    if not round.IsDriving() or driver.Cleaning then return false,"Система раундов недоступна." end
    if not round.IsActive() then return false,"Команда доступна во время охоты." end
    local at=now()
    if snapshot().EndsAt<=at then return false,"Раунд уже завершается." end
    if not round.SetDeadline(at) then return false,"Не удалось завершить раунд." end
    driver.AdminForcedRound=true
    return true,"Текущий раунд завершается. Сейчас появятся итоги."
end
function round.AdminEndMatch()
    if not round.IsDriving() or driver.Cleaning then return false,"Система раундов недоступна." end
    local state=snapshot()
    if state.Phase~=phase.ACTIVE and state.Phase~=phase.FINISHED then
        return false,"Команда доступна во время охоты или на экране итогов."
    end
    if driver.ForceMatchEnd or driver.LastFinal then return false,"Матч уже завершается." end
    if state.Phase==phase.FINISHED then
        -- Promote the currently displayed round results to the final match
        -- screen, without adding points or counting the round twice.
        if not round.SetDeadline(now()+duration("finished",15,3,120)) then
            return false,"Не удалось показать итоги матча."
        end
        driver.ForceMatchEnd=true;driver.LastFinal=true
        if HVM.Stats and HVM.Stats.MatchFinished then HVM.Stats.MatchFinished(true,records) end
        if round.Results then round.Results.Publish(records,snapshot(),driver.LastWinner or "none",true) end
    else
        if state.EndsAt>now() and not round.SetDeadline(now()) then
            return false,"Не удалось завершить матч."
        end
        driver.ForceMatchEnd=true
    end
    return true,"Матч завершается: итоговый счёт, затем голосование за карту."
end
-- A downed player can only be rescued by another admitted standing human.
-- Run after the complete Downed.Tick and roster reconciliation: calling
-- Bleedout from SetDowned would race construction of the downed state.
local function finalize_unrescuable(at,state)
    if state.Phase~=phase.ACTIVE or not round.Downed then return end
    local cutoff=at>=state.EndsAt and state.EndsAt or nil
    local patients
    for ply,rec in pairs(records) do
        if rec.Team==HUMAN and rec.Round==state.Round then
            -- A standing player who left or died AFTER the published cutoff
            -- cannot retroactively make the last downed patient lose.
            if cutoff and (rec.Status=="withdrawn" and rec.WithdrawAt and rec.WithdrawAt>cutoff
                and rec.BeforeWithdrawStatus=="alive"
                or rec.Status=="dead" and rec.DeathAt and rec.DeathAt>cutoff
                and rec.BeforeDeathStatus=="alive") then return end
            if (rec.Status=="alive" or rec.Status=="downed") and player_valid(ply)
                and ply:Alive() and ply:Team()==HUMAN and round.GetParticipant(ply)==rec then
                if rec.Status=="alive" and not round.IsRestricted(ply) then return end
                if rec.Status=="downed" and not rec.Finalizing then
                    patients=patients or {}
                    patients[#patients+1]=rec
                end
            end
        end
    end
    -- All patients finish using their own original knockdown credit. A
    -- snapshot avoids mutating records while iterating and lets the ordinary
    -- hunt count/finish path publish one result after the whole team dies.
    if not patients then return end
    for _,rec in ipairs(patients) do
        local ply=rec.Ply
        if round.GetParticipant(ply)==rec and rec.Status=="downed" then
            round.Bleedout(ply,rec.DownAttacker)
        end
    end
end
local function hunt_tick(at)
    local state=snapshot()
    if round.Downed then round.Downed.Tick(math.min(at,state.EndsAt)) end
    reconcile(at,state)
    finalize_unrescuable(at,state)
    local h,m,spawning,hDead,mPotential,_,mDead=counts(at>=state.EndsAt and state.EndsAt or nil)
    local terminal=h==0 or mPotential==0 or at>=state.EndsAt
    if terminal then
        local pending={}
        local cutoff=math.min(at,state.EndsAt)
        for ply,rec in pairs(records) do
            local fatal=rec.PendingBodyFatal
            if player_valid(ply) and rec.Status=="alive" and fatal and fatal.Serial==ply.HVM_SpawnSerial
                and fatal.At<=cutoff then pending[#pending+1]={ply,fatal} end
        end
        if #pending>0 then
            -- Let the native deferred death deliver its real killfeed and
            -- attacker before sending one-shot results. This is bounded;
            -- damage is already closed at a deadline, not extended.
            driver.FatalWaitUntil=driver.FatalWaitUntil or at+.5
            if at<driver.FatalWaitUntil then return end
            for _,entry in ipairs(pending) do
                HVM.Log.Warn("[Round] Просрочен перенос смерти тела: "..entry[1]:Nick())
                round.HandleDeath(entry[1],entry[2].Attacker or game.GetWorld())
                HVM.Monsters.Cleanup(entry[1]);internal_kill(entry[1])
            end
            h,m,spawning,hDead,mPotential,_,mDead=counts(at>=state.EndsAt and state.EndsAt or nil)
        end
    else driver.FatalWaitUntil=nil end
    if h==0 then finish(hDead>0 and "monsters" or "none",at)
    elseif at>=state.EndsAt then
        -- Downed humans still count at cutoff when a standing rescuer remains.
        -- Actual final monster deaths are not abandonment.
        finish((mPotential>0 or mDead>0) and "humans" or "none",at)
    elseif mPotential==0 then
        -- Eliminating the last non-respawning monster ends the hunt. In
        -- contrast, all monsters withdrawing/disconnecting gives no free win.
        finish(mDead>0 and "humans" or "none",at)
    end
end
local function next_round(resetMap)
    if resetMap then
        driver.CompetitiveTainted=nil
        if HVM.Stats and HVM.Stats.ResetMatch then HVM.Stats.ResetMatch() end
    end
    if resetMap then driver.Completed=0;driver.Attempted=0;driver.Planned=nil;driver.RetryNotBefore=nil;if roles then roles.Reset() end;round.ResetMapCounters() else round.Reset(true) end
    restore_roster(roles~=nil)
end
local function finish_tick(at,state)
    if round.Space then round.Space.Tick() end
    if at<state.EndsAt then return end
    if driver.ForceMatchEnd or driver.LastFinal or driver.Completed>=series_limit() then
        if round.MapVote then
            driver.VoteID=(driver.VoteID+1)%4294967295
            if driver.VoteID==0 then driver.VoteID=1 end
            local seconds=bounded((cfg().Vote or {}).Seconds,30,5,120)
            if round.MapVote.Begin(driver.VoteID,seconds) then
                round.SetPhase(phase.MAPVOTE,seconds)
                for _,ply in ipairs(player.GetAll()) do
                    if player_valid(ply) and ply.HVM_TeamPickerOpen then HVM.Teams.CloseForDuty(ply) end
                end
                local ending=round.MapVote.GetEndsAt()
                if ending then round.SetDeadline(ending) end
                return
            end
        end
        HVM.Log.Warn("[Round] Нет других установленных карт с конфигами; новый цикл на текущей.")
        next_round(true)
    else next_round(false) end
end
local function vote_tick(at)
    if round.Space then round.Space.Tick() end
    if driver.ChangePending then
        if at>=driver.ChangeDeadline then
            HVM.Log.Warn("[Round] Смена карты не завершилась; продолжаем на текущей.")
            next_round(true)
        end
        return
    end
    local ending=round.MapVote.GetEndsAt()
    if ending then round.SetDeadline(ending) end
    local choice=round.MapVote.Tick()
    if type(choice)=="string" and choice:match("^[%w_%-]+$") and choice~=game.GetMap()
        and file.Exists("maps/"..choice..".bsp","GAME") then
        driver.ChangePending=true;driver.ChangeDeadline=at+15
        RunConsoleCommand("changelevel",choice)
    elseif choice==false then next_round(true) end
end

local function ensure_spectator_team()
    if driver.SpectatorReady then return end
    local spectator=round.GetSpectatorConfig()
    if spectator then
        team.SetUp(spectator.ID,spectator.Name,spectator.Color,false)
        driver.SpectatorReady=true
    end
end
local function normalize_free_monsters()
    if not roles then return end
    for _,ply in ipairs(player.GetAll()) do
        if player_valid(ply) and not duty(ply)
            and not (HVM.AdminDuty and HVM.AdminDuty.IsRestricted and HVM.AdminDuty.IsRestricted(ply))
            and ply:Team()==MONSTER then
            local pref=roster.PreferenceOrDefault(ply)
            -- Supersede any deferred free-mode body transaction before
            -- restoring the human preference via the ordinary spawn path.
            ply.HVM_SpawnSerial=(ply.HVM_SpawnSerial or 0)+1
            ply.HVM_PendingSelection=nil;ply.HVM_LoadoutPending=nil
            if cfg().CountBots==false and ply:IsBot() then
                queue(ply,pref,true)
                internal_kill(ply);ply:SetTeam(TEAM_SPECTATOR);ply:Spectate(OBS_MODE_FIXED);ply:SpectateEntity(NULL)
            else
                ply.HVM_RoundQueuedJoin=true;ply.HVM_RoundQueuedSelection=pref
            end
        end
    end
end
function driver.Initialize()
    if driver.Ready then return end
    driver.Ready=true
    if round.IsDriving() then
        ensure_spectator_team()
        round.ResetMapCounters()
        driver.WasDriving=true
    end
end
-- Workshop content can be missing or become available after startup.
-- Never offer a role with no usable class. Poll at most once per second
-- while waiting; revalidate immediately at the actual lottery boundary.
local function monster_provider_ready(at,list,force)
    if not roles then return true end
    if force or at>=(driver.ProviderCheckAt or 0) then
        driver.ProviderCheckAt=at+1
        local usable=false
        for _,class in ipairs(HVM.Classes.List(MONSTER)) do
            if HVM.Classes.IsAvailable(class) and HVM.Classes.ValidateLoadout(class,{}) then usable=true;break end
        end
        driver.MonsterProviderReady=usable
        if usable then driver.ProviderMissingNotified=nil end
    end
    if driver.MonsterProviderReady then return true end
    if not driver.ProviderMissingNotified then
        driver.ProviderMissingNotified=setmetatable({},{__mode="k"})
        HVM.Log.Warn("[Round] No usable monster class; waiting for server content.")
    end
    for _,ply in ipairs(list or {}) do
        if player_valid(ply) and not ply:IsBot() and not driver.ProviderMissingNotified[ply] then
            driver.ProviderMissingNotified[ply]=true
            ply:ChatPrint("Ожидание запуска: на сервере пока нет доступных классов монстров. Сообщите администрации.")
        end
    end
    return false
end

function driver.Tick(at)
    at=at or now()
    if not round.IsDriving() then
        if driver.WasDriving then
            driver.WasDriving=false;driver.Completed=0;driver.Attempted=0;driver.Planned=nil;driver.RetryNotBefore=nil;if roles then roles.Reset() end
            driver.CompetitiveTainted=nil
            if HVM.Stats and HVM.Stats.ResetMatch then HVM.Stats.ResetMatch() end
            round.PublishIdle();restore_roster(true);clear_buildings()
        end
        -- A manual phase can end after SAM has lifted a restriction. Restore
        -- only explicit deferred restriction returns, never unrelated roles.
        for _,ply in ipairs(player.GetAll()) do
            if ply.HVM_RoundRestrictedReturn and not round.IsRestricted(ply) and round.CanChoose(ply) then round.ResumeRestricted(ply) end
        end
        return
    end
    ensure_spectator_team()
    if not driver.WasDriving then
        -- A manual/free mode may have left an unrelated phase or picker.
        -- Begin an automatic series cleanly on the next safe driver tick.
        round.ResetMapCounters()
        for _,ply in ipairs(player.GetAll()) do
            if player_valid(ply) and not duty(ply)
                and not (HVM.AdminDuty and HVM.AdminDuty.IsRestricted and HVM.AdminDuty.IsRestricted(ply))
                and ply.HVM_TeamPickerOpen then
                HVM.Teams.CloseForDuty(ply)
                if ply:Team()==TEAM_UNASSIGNED and not ply.HVM_PendingSelection then HVM.Teams.OpenPicker(ply) end
            end
        end
    end
    driver.WasDriving=true
    if driver.Cleaning then return end
    local state=snapshot()
    refresh_profile_chances(at,state)
    if state.Phase==phase.IDLE or state.Phase==phase.WARMUP then
        for _,ply in ipairs(player.GetAll()) do
            if ply.HVM_RoundRestrictedReturn and not round.IsRestricted(ply) then round.ResumeRestricted(ply) end
        end
        normalize_free_monsters()
        open_waiting()
        local list,h,m,count,pendingH,pendingM,pendingCount=roster.Ready()
        if state.Phase==phase.IDLE then
            driver.WarmupWaitUntil=nil
            if (not roles or at>=(driver.RetryNotBefore or 0)) and roster.Sufficient(list,h,m,count)
                and monster_provider_ready(at,list,false) then
                if roles then driver.Planned=roles.Planned(list,driver.Completed);if round.SetPlannedRounds then round.SetPlannedRounds(driver.Planned) end end
                round.Begin(duration("warmup",15,1,120),true)
            end
        else
            local ready=roster.Sufficient(list,h,m,count)
            local pending=pendingH+pendingM>0
            local possible=not ready and pending and roster.Sufficient(list,h+pendingH,m+pendingM,count+pendingCount)
            if not ready and not possible or not monster_provider_ready(at,list,false) then
                driver.WarmupWaitUntil=nil;round.CancelStart()
            elseif at>=state.EndsAt then
                if pending then
                    driver.WarmupWaitUntil=driver.WarmupWaitUntil or (state.EndsAt+bounded(cfg().SpawnTimeout,6,1,30))
                    if at>=driver.WarmupWaitUntil then driver.WarmupWaitUntil=nil;round.CancelStart() end
                elseif ready then
                    driver.WarmupWaitUntil=nil
                    if monster_provider_ready(at,list,true) then begin_grace(list) else round.CancelStart() end
                end
            end
        end
    elseif state.Phase==phase.PREPARATION then grace_tick(at)
    elseif state.Phase==phase.ACTIVE then hunt_tick(at)
    elseif state.Phase==phase.FINISHED then finish_tick(at,state)
    elseif state.Phase==phase.MAPVOTE then vote_tick(at) end
end

hook.Add("InitPostEntity","HVM.Round.Initialize",driver.Initialize)
hook.Add("Think","HVM.Round.Driver",function()
    local at=now()
    if at<(driver.NextTick or 0) then return end
    driver.NextTick=at+.1
    driver.Tick(at)
end)
-- Explicit external cleanup (e.g. admin command) is not a combat event.
-- Detach managed bodies before engine removes map entities; spawn only
-- after cleanup, and never respawn a duty administrator.
hook.Add("PreCleanupMap","HVM.Round.PreCleanup",function()
    if not round.IsDriving() then return end
    driver.Cleaning=true;driver.CompetitiveTainted=nil
    if HVM.Stats and HVM.Stats.ResetMatch then HVM.Stats.ResetMatch() end
    reset_transient()
    local state=snapshot()
    if state.Phase==phase.WARMUP or state.Phase==phase.PREPARATION then round.CancelStart()
    else round.Reset(true) end
    for _,ply in ipairs(player.GetAll()) do
        if player_valid(ply) and not duty(ply) and round.IsRestricted(ply) then
            round.SuspendRestricted(ply,true,true)
        elseif player_valid(ply) and not duty(ply) then
            local rec=records[ply]
            local desired
            if roles then desired=human_preference(ply) else desired=role_snapshot(rec) end
            if not roles and not desired and human_side(ply:Team()) then
                desired={Team=ply:Team(),ClassID=ply.HVM_ClassID,Loadout=ply.HVM_AbilityLoadout}
            end
            if desired or roles and (rec or human_side(ply:Team())) then
                if ply.HVM_TeamPickerOpen or rec and rec.Team==MONSTER then HVM.Teams.CloseForDuty(ply) end
                -- Invalidate an old provider transaction before engine cleanup.
                ply.HVM_SpawnSerial=(ply.HVM_SpawnSerial or 0)+1
                HVM.Monsters.Cleanup(ply)
                ply.HVM_RoundQueuedJoin=true
                ply.HVM_RoundQueuedSelection=desired
                ply.HVM_PendingSelection=nil
            end
            clear_public(ply)
        end
    end
    for ply in pairs(records) do records[ply]=nil end
    for ply in pairs(permits) do permits[ply]=nil end
end)
hook.Add("PostCleanupMap","HVM.Round.PostCleanup",function() driver.Cleaning=false end)
hook.Add("PlayerDisconnected","HVM.Round.Disconnect",function(ply)
    local rec=records[ply]
    if rec then withdraw(rec,now()) end
    permits[ply]=nil
    if round.Space then round.Space.Unlock(ply) end
end)
hook.Add("OnPlayerChangedTeam","HVM.Round.DutyTransition",function(ply,old,new)
    local rec=records[ply]
    if round.IsDriving() and HVM.Teams.IsAdministrativeTeam(new) then
        clear_free_observer(ply,false)
        if rec then withdraw(rec,now()) end
    end
end)
hook.Add("PlayerSilentDeath","HVM.Round.SilentDeath",function(ply)
    if ply.HVM_RoundInternalDeath or not round.IsDriving() then return end
    local rec=round.GetParticipant(ply)
    local serial=ply.HVM_SpawnSerial
    if not rec then return end
    local state=snapshot()
    if state.Phase==phase.ACTIVE and (rec.Status=="alive" or rec.Status=="downed")
        and not rec.PendingSilent then
        rec.PendingSilent={Serial=serial,At=now(),Cutoff=state.EndsAt}
    end
    -- A managed DrG death may emit a synthetic PlayerDeath immediately after
    -- KillSilent. Wait one tick so explicit killer credit wins exactly once.
    timer.Simple(0,function()
        if round.GetParticipant(ply)==rec and ply.HVM_SpawnSerial==serial and not ply:Alive() then
            round.HandleDeath(ply,game.GetWorld())
        end
    end)
end)
hook.Remove("KeyPress","HVM.Round.SpectatorCycle") -- migrate older hot-reload hook
hook.Add("StartCommand","HVM.Round.RestrictInput",function(ply,cmd)
    if round.ApplyRestriction(ply,cmd) then return end
    if not round.IsDriving() or duty(ply) then ply.HVM_RoundInputAngle=nil return end
    if round.CanFreeObserve(ply) then
        ensure_free_observer(ply);round.ClearObserverActions(cmd);return
    end
    clear_free_observer(ply,true)
    local p=snapshot().Phase
    if roles and (p==phase.IDLE or p==phase.WARMUP) and ply:Team()==HUMAN and ply:Alive()
        and roles.IsLotteryExcluded(ply) and cmd.GetButtons and cmd:GetButtons()~=0 then
        roles.ConfirmHumanReady(ply)
    end
    local rec=round.GetParticipant(ply)
    if rec and rec.Status=="alive" and not ply:IsBot() and round.IsHuntOpen() and round.CanCombat(ply)
        and now()>=(rec.NextProgressActivity or 0) then
        rec.NextProgressActivity=now()+1
        local mask=(IN_FORWARD or 0)+(IN_BACK or 0)+(IN_MOVELEFT or 0)+(IN_MOVERIGHT or 0)
            +(IN_JUMP or 0)+(IN_DUCK or 0)+(IN_ATTACK or 0)+(IN_ATTACK2 or 0)+(IN_USE or 0)
        if cmd.GetButtons and bit.band(cmd:GetButtons(),mask)~=0 then progression(rec,"ActivitySample",1) end
    end
    if rec and round.PreparationMovementOnly(snapshot(),rec.Team,rec.Status) then
        ply.HVM_RoundInputAngle=nil;round.ClearObserverActions(cmd);return
    end
    local locked,look,angles=round.GetInputLock(ply)
    if not locked or not look then ply.HVM_RoundInputAngle=nil end
    if not locked then return end
    if look then
        ply.HVM_RoundInputAngle=angles or ply.HVM_RoundInputAngle or ply:EyeAngles()
    end
    round.ClearLockedCommand(cmd,look and ply.HVM_RoundInputAngle or nil)
end)
-- Server movement is still authoritative even if a different StartCommand
-- hook reads or alters a raw command first (e.g. possession or bots).
local function lock_move(ply,mv)
    local blocked,look=round.GetInputLock(ply)
    if blocked and (ply:Team()~=TEAM_SPECTATOR or look) then round.ClearLockedMove(mv) end
end
hook.Add("SetupMove","HVM.Round.LockedMove",lock_move)
hook.Add("FinishMove","HVM.Round.LockedMove",lock_move)

-- Defence in depth for native vehicle/use/weapon interactions. The only
-- pickup exception is the server-committed current spawn's equipment pass.
local function current_spawn(ply)
    local rec=round.GetParticipant(ply)
    return rec and rec.Status=="spawning" and rec.ExpectedSerial==ply.HVM_SpawnSerial
end
for _,event in ipairs({"PlayerUse","PlayerCanPickupItem","CanPlayerEnterVehicle","GravGunPickupAllowed"}) do
    hook.Add(event,"HVM.Round.Interactions",function(ply)
        if round.IsDriving() and not round.CanInteract(ply) then return false end
    end)
end
hook.Add("PlayerCanPickupWeapon","HVM.Round.Interactions",function(ply)
    if round.IsDriving() and not round.CanInteract(ply) and not current_spawn(ply) then return false end
end)
hook.Add("PlayerSwitchWeapon","HVM.Round.Interactions",function(ply)
    if round.IsDriving() and not round.CanInteract(ply) and not current_spawn(ply) then return true end
end)
