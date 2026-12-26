-- Authoritative survival MVP. One throttled driver; deferred spawn callbacks
-- use identity + round + serial, not independent per-round timers.
local round=HVM.Round
local phase=round.Phase
local HUMAN,MONSTER=HVM.Constants.Team.HUMANS,HVM.Constants.Team.MONSTERS
round.Driver=round.Driver or {Records={},Permits={},Completed=0,VoteID=0,Ready=false}
local driver=round.Driver
driver.QueueBoundary=driver.QueueBoundary or 0
local records,permits=driver.Records,driver.Permits
local function new_queue_boundary(rotate)
    driver.QueueBoundary=driver.QueueBoundary+1
    driver.QueueRotation=rotate==true
end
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
    return math.floor(bounded(map_config().RoundsPerMap,cfg().RoundsPerMap or 3,1,20))
end
local function human_side(id) return id==HUMAN or id==MONSTER end
local function player_valid(ply) return IsValid(ply) and ply:IsPlayer() end
local function duty(ply)
    return player_valid(ply) and (HVM.Teams.IsAdministrativeTeam(ply:Team())
        or HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant(ply)) or false
end
-- Server-local immutable published state, no per-command table allocation.
local function snapshot() return round._State or round.DefaultState() end
local function now() return CurTime() end
function round.IsDriving()
    return driver.Ready==true and cfg().Enabled==true and cfg().Automatic==true
end
function round.IsActive() return round.IsDriving() and snapshot().Phase==phase.ACTIVE end
function round.IsHuntOpen() return round.IsActive() and now()<snapshot().EndsAt end
function round.CanChoose(ply)
    if not round.IsDriving() then return true end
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
function round.AddStat(ply,field,value)
    if not round.IsHuntOpen() or (field~="Damage" and field~="Healing" and field~="Repairs") then return end
    local rec=round.GetParticipant(ply)
    if rec and rec.Status=="alive" then stat_add(rec,field,value) end
end
function round.SetDowned(ply,attacker)
    local rec=round.IsHuntOpen() and round.GetParticipant(ply)
    if not rec or rec.Team~=HUMAN or rec.Status~="alive" then return false end
    pause_alive(rec,math.min(now(),snapshot().EndsAt))
    set_status(rec,"downed")
    rec.DownAttacker=attacker
    return true
end
function round.SetRevived(ply,helper,healedAmount)
    local rec=round.IsActive() and round.GetParticipant(ply)
    local ally=round.GetParticipant(helper)
    if not rec or not ally or rec.Team~=HUMAN or ally.Team~=HUMAN or rec.Status~="downed"
        or ally.Status~="alive" or ply==helper then return false end
    rec.DownAttacker=nil
    rec.AliveSince=math.min(now(),snapshot().EndsAt)
    set_status(rec,"alive")
    stat_add(ally,"Revives",1)
    stat_add(ally,"Healing",healedAmount)
    return true
end
function round.CanInteract(ply)
    if not round.IsDriving() or duty(ply) then return true end
    local p=snapshot().Phase
    if p==phase.IDLE or p==phase.WARMUP then return player_valid(ply) and ply:Alive() end
    local rec=round.GetParticipant(ply)
    return rec~=nil and rec.Status=="alive" and ply:Alive()
        and (not round.Downed or not round.Downed.IsReviving(ply))
        and (p==phase.ACTIVE and now()<snapshot().EndsAt or p==phase.PREPARATION and rec.Team==HUMAN)
end
-- Server-only input gate. Client NW2 values are never used as authority.
function round.GetInputLock(ply)
    if not round.IsDriving() or not player_valid(ply) or duty(ply) then return false,false end
    local rec=round.GetParticipant(ply)
    local hold=round.Space and round.Space.GetHold(ply)
    if hold and hold.Serial and hold.Serial~=ply.HVM_SpawnSerial then hold=nil end
    local blocked,look=round.InputLockPolicy(snapshot(),ply:Team(),rec and rec.Status,hold~=nil,hold and hold.Black)
    return blocked,look,look and (hold and hold.Angles or ply.HVM_RoundWaitAngles) or nil
end
function round.CanCombat(ply)
    if not round.IsDriving() then return true end
    local rec=round.GetParticipant(ply)
    return round.IsHuntOpen() and rec~=nil and rec.Status=="alive"
        and (not round.Downed or not round.Downed.IsReviving(ply))
end
-- Damage to ordinary world entities can still occur outside rounds when the
-- driver is disabled. Participating players/monsters are never vulnerable
-- (or able to hurt anyone) outside the hunt.
function round.BlockDamage(target,attacker)
    if not round.IsDriving() then return false end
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
                local source=round.GetParticipant(attacker)
                if source and source.Team~=rec.Team then stat_add(source,"Damage",math.max(0,before-target:Health())) end
                return true
            end
        end
    end
    return false
end

local function spectator_body(ply,rec,target)
    if not player_valid(target) or target==ply or not target:Alive() or duty(target)
        or target:Team()~=rec.Team then return end
    local candidate=round.GetParticipant(target)
    if not candidate or candidate.Round~=rec.Round or candidate.Team~=rec.Team
        or (candidate.Status~="alive" and candidate.Status~="downed") then return end
    local body=HVM.Monsters.AdminPhysical(target)
    return IsValid(body) and body or nil
end
local function spectator_target(ply,rec,step)
    local allies={}
    for other in pairs(records) do
        local body=spectator_body(ply,rec,other)
        if body then allies[#allies+1]={Ply=other,Body=body} end
    end
    table.sort(allies,function(a,b)return a.Ply:UserID()<b.Ply:UserID() end)
    if #allies==0 then
        local changed=rec.SpectateTarget~=nil or rec.SpectateMode~=OBS_MODE_FIXED
            or ply.GetObserverMode and ply:GetObserverMode()~=OBS_MODE_FIXED
            or ply.GetObserverTarget and IsValid(ply:GetObserverTarget())
        rec.SpectateTarget,rec.SpectateEntity,rec.SpectateMode=nil,nil,OBS_MODE_FIXED
        if changed then ply:Spectate(OBS_MODE_FIXED);ply:SpectateEntity(NULL) end
        return
    end
    local index=1
    for i,entry in ipairs(allies) do if entry.Ply==rec.SpectateTarget then index=i break end end
    if step then index=((index-1+step)%#allies)+1 end
    local entry=allies[index]
    rec.SpectateTarget,rec.SpectateEntity,rec.SpectateMode=entry.Ply,entry.Body,OBS_MODE_CHASE
    ply:Spectate(OBS_MODE_CHASE)
    ply:SpectateEntity(entry.Body)
end
local function ensure_observer(ply,rec,allowSearch)
    -- Fixed observers only search for new allies on the throttled driver tick,
    -- not each user command. Native camera tampering is still corrected.
    if not rec.SpectateTarget and rec.SpectateMode==OBS_MODE_FIXED
        and (not ply.GetObserverMode or ply:GetObserverMode()==OBS_MODE_FIXED)
        and (not ply.GetObserverTarget or not IsValid(ply:GetObserverTarget())) then
        if allowSearch then spectator_target(ply,rec) end
        return
    end
    local body=spectator_body(ply,rec,rec.SpectateTarget)
    if not IsValid(body) or body~=rec.SpectateEntity
        or rec.SpectateMode~=OBS_MODE_CHASE
        or ply.GetObserverMode and ply:GetObserverMode()~=OBS_MODE_CHASE
        or ply.GetObserverTarget and ply:GetObserverTarget()~=body then spectator_target(ply,rec) end
end
local function internal_kill(ply)
    if not ply:Alive() then return end
    ply.HVM_RoundInternalDeath=true
    local ok,err=pcall(ply.KillSilent,ply)
    ply.HVM_RoundInternalDeath=nil
    if not ok then HVM.Log.Warn("[Round] Internal silent death failed: "..tostring(err)) end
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
    ply.HVM_TeamPickerOpen=false
    ply.HVM_ChoosingTeam=false
    HVM.Classes.PublishSelection(ply,nil)
    ply:StripWeapons()
    ply:SetNoDraw(true)
    ply:DrawShadow(false)
    ply:SetNotSolid(true)
    spectator_target(ply,rec)
end
local function role_snapshot(rec)
    return rec and {Team=rec.Team,ClassID=rec.ClassID,Loadout=rec.Loadout} or nil
end
local function queue(ply,desired)
    if not player_valid(ply) or duty(ply) then return end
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
    HVM.Teams.CloseForDuty(ply) -- just close the picker; no duty transition
    if not ply:IsBot() and not ply.HVM_RoundWaitNotice then
        ply.HVM_RoundWaitNotice=true
        ply:ChatPrint("Раунд уже идёт. Вы сможете выбрать сторону перед следующим раундом.")
    end
end
function round.QueueJoin(ply)
    if not round.IsDriving() or round.CanChoose(ply) then return false end
    queue(ply)
    return true
end
function round.QueueDutyReturn(ply,saved)
    local p=snapshot().Phase
    if not round.IsDriving() or p==phase.IDLE or p==phase.WARMUP then return false end
    if player_valid(ply) then
        -- Duty exit's current team may still be administration. It has already
        -- revoked the duty state; transition to unassigned before queueing.
        ply:SetTeam(TEAM_UNASSIGNED)
        ply.HVM_DutyReturnSnapshot=nil
        queue(ply,saved and {Team=saved.teamID,ClassID=saved.classID,Loadout=saved.loadout})
    end
    return true
end
local function withdraw(rec,at)
    if rec.Status=="withdrawn" then return end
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
function round.BeforePlayerSpawn(ply)
    if not round.IsDriving() or duty(ply) then return false end
    local state=snapshot()
    if state.Phase==phase.IDLE or state.Phase==phase.WARMUP then return false end
    local rec=round.GetParticipant(ply)
    if rec and permits[ply]==rec then return false end
    -- Base respawn, SAM respawn, direct Spawn() and late assignments cannot
    -- introduce a new combat body. A genuine final spectator stays one.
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
    if victim.HVM_RoundInternalDeath or not round.IsDriving() then return end
    local rec=round.GetParticipant(victim)
    if not rec or rec.Status=="dead" or rec.Status=="respawning" or rec.Status=="withdrawn"
        or rec.DeathSerial==victim.HVM_SpawnSerial then return end
    rec.DeathSerial=victim.HVM_SpawnSerial
    local state=snapshot()
    if round.Space then round.Space.Unlock(victim) end
    if round.Downed then round.Downed.Clear(victim) end
    if state.Phase~=phase.ACTIVE then
        withdraw(rec,now())
        queue(victim,role_snapshot(rec))
        return
    end
    local fatal=rec.PendingBodyFatal
    if fatal and fatal.Serial~=victim.HVM_SpawnSerial then fatal=nil end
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
        if killer and killer~=rec and killer.Team~=rec.Team then stat_add(killer,"Kills",1) end
    end
    rec.DownAttacker=nil
    local delay=bounded(cfg().MonsterRespawnSeconds,8,0,120)
    if rec.Team==MONSTER and delay>0 and now()<state.EndsAt then
        set_status(rec,"respawning");rec.RespawnAt=rec.DeathAt+delay
    else
        set_status(rec,"dead")
        observer(victim,rec)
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

local function candidate(ply)
    if not player_valid(ply) or duty(ply) or not human_side(ply:Team())
        or ply.HVM_HasChosenTeam~=true or ply.HVM_PendingSelection then return false end
    local class=HVM.Classes.Get(ply.HVM_ClassID)
    return class~=nil and class.Team==ply:Team() and HVM.Classes.IsAvailable(class)
        and HVM.Classes.ValidateLoadout(class,ply.HVM_AbilityLoadout)~=nil
end
local function equal_loadout(a,b)
    if type(a)~="table" or type(b)~="table" or #a~=#b then return false end
    for i,value in ipairs(a) do if b[i]~=value then return false end end
    return true
end
local function ready_roster()
    local list,h,m,count={},0,0,0
    local pendingH,pendingM,pendingCount=0,0,0
    for _,ply in ipairs(player.GetAll()) do
        if candidate(ply) then
            list[#list+1]=ply
            if ply:Team()==HUMAN then h=h+1 else m=m+1 end
            if cfg().CountBots~=false or not ply:IsBot() then count=count+1 end
        elseif player_valid(ply) and not duty(ply) and ply.HVM_PendingSelection and human_side(ply:Team()) then
            if ply:Team()==HUMAN then pendingH=pendingH+1 else pendingM=pendingM+1 end
            if cfg().CountBots~=false or not ply:IsBot() then pendingCount=pendingCount+1 end
        end
    end
    table.sort(list,function(a,b)return a:UserID()<b:UserID() end)
    return list,h,m,count,pendingH,pendingM,pendingCount
end
local function sufficient(list,h,m,count)
    return h>0 and m>0 and count>=math.floor(bounded(cfg().MinPlayers,2,2,128))
end
local function spawn_record(rec)
    local ply=rec.Ply
    if not player_valid(ply) or duty(ply) or ply:UserID()~=rec.UserID then withdraw(rec,now());return false end
    local class=HVM.Classes.Get(rec.ClassID)
    local valid=class and class.Team==rec.Team and HVM.Classes.IsAvailable(class)
        and HVM.Classes.ValidateLoadout(class,rec.Loadout)
    if not valid or not equal_loadout(valid,rec.Loadout) then
        HVM.Log.Warn("[Round] Класс/способности изменились перед спавном: "..ply:Nick())
        withdraw(rec,now());queue(ply,role_snapshot(rec));return false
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
        withdraw(rec,now());queue(ply,role_snapshot(rec));return false
    end
    return true
end
HVM.Events.Add("PlayerSpawned","HVM.Round.SpawnCommitted",function(ply,teamID)
    local rec=round.GetParticipant(ply)
    if not rec or rec.Status~="spawning" or teamID~=rec.Team or rec.ExpectedSerial~=ply.HVM_SpawnSerial then return end
    local state=snapshot()
    if state.Phase~=phase.PREPARATION and state.Phase~=phase.ACTIVE then return end
    if not ply:Alive() then return end
    if ply.HVM_ClassID~=rec.ClassID or not equal_loadout(rec.Loadout,ply.HVM_ActiveAbilities) then
        HVM.Log.Warn("[Round] Фактический класс/способности не совпали с резервом: "..ply:Nick())
        withdraw(rec,now());queue(ply,role_snapshot(rec));return
    end
    set_status(rec,"alive")
    local valid=true
    if rec.Team==MONSTER and round.Space then
        if state.Phase==phase.PREPARATION then valid=round.Space.Prepare(ply,rec,map_config())
        else valid=round.Space.SpawnOutside(ply,rec,map_config()) end
    elseif round.Space and round.Space.EnsureHuman then valid=round.Space.EnsureHuman(ply) end
    if not valid then
        withdraw(rec,now())
        queue(ply,role_snapshot(rec))
    end
end)
local function clear_buildings()
    if HVM.Building and HVM.Building.ClearRoundProps then HVM.Building.ClearRoundProps() end
end
local function reset_transient()
    if round.Downed then round.Downed.ClearAll() end
    if round.Space then round.Space.Clear();round.Space.WarnReset() end
    if round.MapVote then round.MapVote.Cancel() end
    driver.GraceReady=nil;driver.ChangePending=nil;driver.ChangeDeadline=nil;driver.WarmupWaitUntil=nil
    driver.FatalWaitUntil=nil
    driver.ForceMatchEnd=nil;driver.LastWinner=nil;driver.LastFinal=nil
end
local function restore_role(ply,saved)
    if not player_valid(ply) or duty(ply) then return false end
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
local function open_waiting()
    for _,ply in ipairs(player.GetAll()) do
        if player_valid(ply) and not duty(ply) and ply.HVM_RoundQueuedJoin then
            local saved=ply.HVM_RoundQueuedSelection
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
            clear_public(ply)
            if not duty(ply) and (restoreAll or rec.Status=="dead" or rec.Status=="downed"
                or rec.Status=="respawning" or rec.Status=="spawning" or not ply:Alive()
                or ply:Team()==TEAM_SPECTATOR or ply:Team()==TEAM_UNASSIGNED) then
                ply.HVM_RoundQueuedJoin=true
                ply.HVM_RoundQueuedSelection=ply.HVM_RoundQueuedSelection or role_snapshot(rec)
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
    new_queue_boundary(false) -- not a played round; retry edits without rotation
    restore_roster()
    clear_buildings()
end
local function begin_grace(list)
    if not round.SetPhase(phase.PREPARATION,0) then return end
    clear_buildings()
    local current=snapshot()
    driver.GraceReady=false
    driver.SpawnDeadline=now()+bounded(cfg().SpawnTimeout,6,1,30)
    -- Commit the entire roster before the first spawn event can complete.
    for _,ply in ipairs(list) do
        local rec={Ply=ply,UserID=ply:UserID(),Round=current.Round,Team=ply:Team(),ClassID=ply.HVM_ClassID,
            Loadout=HVM.Classes.ValidateLoadout(HVM.Classes.Get(ply.HVM_ClassID),ply.HVM_AbilityLoadout),
            Status="spawning",Stats={Kills=0,Deaths=0,Damage=0,Healing=0,Revives=0,Repairs=0,Survival=0}}
        records[ply]=rec
        set_status(rec,"spawning")
    end
    for _,ply in ipairs(list) do spawn_record(records[ply]) end
    HVM.Teams.BroadcastPickerState()
end
local function reconcile(at,state)
    for ply,rec in pairs(records) do
        if rec.Status~="withdrawn" then
            if not player_valid(ply) or ply:UserID()~=rec.UserID or duty(ply)
                or (rec.Status~="dead" and ply:Team()~=rec.Team) then
                withdraw(rec,at)
            elseif rec.Status=="spawning" and at>=(rec.SpawnDeadline or math.huge) then
                HVM.Log.Warn("[Round] Не завершился спавн "..ply:Nick())
                withdraw(rec,at);queue(ply,role_snapshot(rec))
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
            elseif rec.Status=="dead" and ply:Team()==TEAM_SPECTATOR then
                ensure_observer(ply,rec,true)
            end
        end
    end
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
local function grace_tick(at)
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
        for _,rec in pairs(records) do if rec.Team==HUMAN and rec.Status=="alive" then rec.AliveSince=at end end
    end
end
local function finish(winner,at)
    local state=snapshot()
    if state.Phase~=phase.ACTIVE then return end
    local cutoff=math.min(at,state.EndsAt)
    for _,rec in pairs(records) do pause_alive(rec,cutoff) end
    local h,m=state.HumanScore,state.MonsterScore
    if winner=="humans" then h=math.min(65535,h+1)
    elseif winner=="monsters" then m=math.min(65535,m+1) end
    if winner~="none" then driver.Completed=driver.Completed+1 end
    driver.LastWinner=winner
    driver.LastFinal=driver.ForceMatchEnd==true or driver.Completed>=series_limit()
    round.SetScores(h,m)
    round.SetPhase(phase.FINISHED,duration("finished",15,3,120))
    if round.Downed then round.Downed.ClearAll() end
    for ply,rec in pairs(records) do
        if round.Space and round.GetParticipant(ply)==rec and ply:Alive()
            and (rec.Status=="alive" or rec.Status=="downed") then round.Space.Lock(ply,false,true) end
    end
    clear_buildings()
    if round.Results then round.Results.Publish(records,snapshot(),winner,driver.LastFinal) end
end

-- SAM commands only request the standard authoritative transition; they
-- never award scores directly, bypass participants or execute changelevel.
function round.AdminEndRound()
    if not round.IsDriving() or driver.Cleaning then return false,"Система раундов недоступна." end
    if not round.IsActive() then return false,"Команда доступна во время охоты." end
    local at=now()
    if snapshot().EndsAt<=at then return false,"Раунд уже завершается." end
    if not round.SetDeadline(at) then return false,"Не удалось завершить раунд." end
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
        if round.Results then round.Results.Publish(records,snapshot(),driver.LastWinner or "none",true) end
    else
        if state.EndsAt>now() and not round.SetDeadline(now()) then
            return false,"Не удалось завершить матч."
        end
        driver.ForceMatchEnd=true
    end
    return true,"Матч завершается: итоговый счёт, затем голосование за карту."
end
local function hunt_tick(at)
    local state=snapshot()
    if round.Downed then round.Downed.Tick(math.min(at,state.EndsAt)) end
    reconcile(at,state)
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
        -- A downed human has not suffered final death. Actual final monster
        -- deaths are not abandonment; surviving a contested hunt wins.
        finish((mPotential>0 or mDead>0) and "humans" or "none",at)
    elseif mPotential==0 then
        -- Eliminating the last non-respawning monster ends the hunt. In
        -- contrast, all monsters withdrawing/disconnecting gives no free win.
        finish(mDead>0 and "humans" or "none",at)
    end
end
local function next_round(resetMap)
    if resetMap then driver.Completed=0;round.ResetMapCounters() else round.Reset(true) end
    new_queue_boundary(true) -- only a genuinely finished hunt opens rotation
    restore_roster()
end
local function finish_tick(at,state)
    if round.Space then round.Space.Tick() end
    if at<state.EndsAt then return end
    if driver.ForceMatchEnd or driver.Completed>=series_limit() then
        if round.MapVote then
            driver.VoteID=(driver.VoteID+1)%4294967295
            if driver.VoteID==0 then driver.VoteID=1 end
            local seconds=bounded((cfg().Vote or {}).Seconds,30,5,120)
            if round.MapVote.Begin(driver.VoteID,seconds) then
                round.SetPhase(phase.MAPVOTE,seconds)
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

function driver.Initialize()
    if driver.Ready then return end
    driver.Ready=true
    if round.IsDriving() then
        local spectator=round.GetSpectatorConfig()
        if spectator then team.SetUp(spectator.ID,spectator.Name,spectator.Color,false) end
        round.ResetMapCounters()
    end
end
function driver.Tick(at)
    at=at or now()
    if not round.IsDriving() then
        if driver.WasDriving then
            driver.WasDriving=false;driver.Completed=0
            round.PublishIdle();new_queue_boundary(false);restore_roster(true);clear_buildings()
        end
        if round.Queue then round.Queue.ApplyBoundary(driver.QueueBoundary,false) end
        return
    end
    driver.WasDriving=true
    if driver.Cleaning then return end
    local state=snapshot()
    if state.Phase==phase.IDLE or state.Phase==phase.WARMUP then
        open_waiting()
        -- A queue transaction owns its exact pending selection until it
        -- commits or safely rolls back. Never snapshot a half-switched body.
        if round.Queue and round.Queue.ApplyBoundary(driver.QueueBoundary,driver.QueueRotation==true) then return end
        local list,h,m,count,pendingH,pendingM,pendingCount=ready_roster()
        if state.Phase==phase.IDLE then
            driver.WarmupWaitUntil=nil
            if sufficient(list,h,m,count) then round.Begin(duration("warmup",15,1,120),true) end
        else
            local ready=sufficient(list,h,m,count)
            local pending=pendingH+pendingM>0
            local possible=sufficient(list,h+pendingH,m+pendingM,count+pendingCount)
            if not ready and not (pending and possible) then
                driver.WarmupWaitUntil=nil;round.CancelStart()
            elseif at>=state.EndsAt then
                if pending then
                    driver.WarmupWaitUntil=driver.WarmupWaitUntil or (state.EndsAt+bounded(cfg().SpawnTimeout,6,1,30))
                    if at>=driver.WarmupWaitUntil then driver.WarmupWaitUntil=nil;round.CancelStart() end
                elseif ready then driver.WarmupWaitUntil=nil;driver.QueueRotation=false;begin_grace(list) end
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
    driver.Cleaning=true
    new_queue_boundary(false)
    reset_transient()
    local state=snapshot()
    if state.Phase==phase.WARMUP or state.Phase==phase.PREPARATION then round.CancelStart()
    else round.Reset(true) end
    for _,ply in ipairs(player.GetAll()) do
        if player_valid(ply) and not duty(ply) then
            local rec=records[ply]
            local desired=role_snapshot(rec)
            if not desired and human_side(ply:Team()) then
                desired={Team=ply:Team(),ClassID=ply.HVM_ClassID,Loadout=ply.HVM_AbilityLoadout}
            end
            if desired then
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
    if round.IsDriving() and rec and HVM.Teams.IsAdministrativeTeam(new) then withdraw(rec,now()) end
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
    if not round.IsDriving() or duty(ply) then ply.HVM_RoundInputAngle=nil return end
    local rec=round.GetParticipant(ply)
    local locked,look,angles=round.GetInputLock(ply)
    if locked and not look and rec and rec.Status=="dead" and ply:Team()==TEAM_SPECTATOR then
        -- Consume native observer controls before they can select an enemy
        -- or free roaming. Orbit/look remains available on the allowed ally.
        local forward=cmd.KeyDown and cmd:KeyDown(IN_ATTACK) or false
        local back=cmd.KeyDown and cmd:KeyDown(IN_ATTACK2) or false
        if forward and not rec.SpecForward then spectator_target(ply,rec,1)
        elseif back and not rec.SpecBack then spectator_target(ply,rec,-1)
        else ensure_observer(ply,rec) end
        rec.SpecForward,rec.SpecBack=forward,back
        ply.HVM_RoundInputAngle=nil
        round.ClearLockedCommand(cmd)
        return
    end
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
