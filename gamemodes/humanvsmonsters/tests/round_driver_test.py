"""End-to-end round driver with native-shaped lifecycle mocks.
Actual shared/server round state, driver, results and MapVote modules.
No live map change, DB, player or game server effects.
"""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]/"gamemode"/"rounds"
FILES=("sh_round_state.lua","sv_round_state.lua","sv_map_vote.lua","sv_round_results.lua","sv_round_roster.lua","sv_round_driver.lua","sv_round_metrics.lua")
COMMON=r'''
SERVER=true CLIENT=false
TEAM_UNASSIGNED=0;TEAM_SPECTATOR=1002;MOVETYPE_NONE=0;OBS_MODE_FIXED=3;OBS_MODE_CHASE=5;OBS_MODE_ROAMING=6;MOVETYPE_OBSERVER=10
IN_ATTACK=1;IN_ATTACK2=2048;IN_JUMP=2;IN_FORWARD=8;IN_USE=32
bit={band=function(a,b)local r,p=0,1;while a>0 and b>0 do if a%2==1 and b%2==1 then r=r+p end;a=math.floor(a/2);b=math.floor(b/2);p=p*2 end;return r end}
now=100;wire='';map='current';maps={current=true,nextmap=true};maplist={'current.lua','nextmap.lua'}
function CurTime()return now end
function math.Clamp(n,a,b)return math.max(a,math.min(b,n))end
function Color(r,g,b)return {r=r,g=g,b=b}end
function IsValid(p)return type(p)=='table' and p.valid~=false end
function SetGlobalString(k,value)assert(k=='HVM.Round.State');wire=value end
function GetGlobalString(k)return wire end
local world={IsPlayer=function()return false end}
game={GetMap=function()return map end,GetWorld=function()return world end}
file={Exists=function(path,realm)assert(realm=='GAME');return maps[path:match('maps/(.+)%.bsp')]==true end,
 Find=function(path,realm)assert(realm=='LUA');return maplist end}
function include(path)return {Round={Title='Next Map',Population={Min=1,Max=128,Recommended=4}}}end
local classes={human={ID='human',Team=1},monster={ID='monster',Team=2}}
warnings,changes,pickerBroadcasts,propClears,teamSetups=0,0,0,0,0
HVM={LuaRoot='hvm/',Constants={Team={HUMANS=1,MONSTERS=2}},Config={
 Rounds={Enabled=true,Automatic=true,MinPlayers=2,CountBots=true,RoundsPerMap=1,
 PhaseSeconds={warmup=2,preparation=3,active=60,finished=3},SpawnTimeout=2,MonsterRespawnSeconds=3,
 Vote={Seconds=30,AllVotedSeconds=5,SubmitCooldown=.2,MaxChoices=3}},
 Maps={ByName={current={Round={Duration=20,Grace=3,RoundsPerMap=1}}}}},
 Teams={IsAdministrativeTeam=function(t)return t==3 end,IsPlayableTeam=function(t)return t==1 or t==2 end,
 CanJoin=function(p,t)return p.canJoin~=false end,CloseForDuty=function(p)p.picker=false end,
 OpenPicker=function(p)p.picker=true end,BroadcastPickerState=function()pickerBroadcasts=pickerBroadcasts+1 end,
 AssignBot=function(p)p.assignedBot=true end},
 Classes={Get=function(id)return classes[id]end,IsAvailable=function(c)return c~=nil end,
 PublishSelection=function(p,c)p.published=c end,ValidateLoadout=function(c,l)return l or {}end},
 AdminDuty={IsNonCombatant=function(p)return p.duty==true end},
 Monsters={Cleanup=function(p)p.cleanup=(p.cleanup or 0)+1 end,AdminPhysical=function(p)return p end},
 Building={ClearRoundProps=function()propClears=propClears+1 end},
 Log={Warn=function()warnings=warnings+1 end},Events={}}
hook={events={}}
function hook.Add(n,k,f)hook.events[n]=hook.events[n] or {};hook.events[n][k]=f end
function hook.Remove(n,k)if hook.events[n] then hook.events[n][k]=nil end end
function hook.Run(n,...)for _,f in pairs(hook.events[n] or {}) do f(...) end end
function HVM.Events.Add(n,k,f)hook.Add('HVM.'..n,k,f)end
function HVM.Events.Emit(n,...)hook.Run('HVM.'..n,...)end
timer={later={}}
function timer.Simple(t,f)timer.later[#timer.later+1]=f end
function timers()local list=timer.later;timer.later={};for _,f in ipairs(list)do f()end end
team={SetUp=function(id,name,color,join)assert(id==TEAM_SPECTATOR and join==false);teamSetups=teamSetups+1 end}
function RunConsoleCommand(cmd,arg)assert(cmd=='changelevel' and maps[arg]);changes=changes+1;changedMap=arg end
players={}
player={GetAll=function()return players end,Iterator=function()return ipairs(players) end}
function make(uid,side,bot)
 local p={uid=uid,team=side,bot=bot,alive=true,valid=true,health=100,HVM_SpawnSerial=1,nw={},
 HVM_HasChosenTeam=(side==1 or side==2),HVM_ClassID=side==1 and 'human' or side==2 and 'monster' or nil,
 HVM_AbilityLoadout={}}
 function p:IsPlayer()return true end
 function p:IsBot()return self.bot==true end
 function p:UserID()return self.uid end
 function p:SteamID64()return string.format('765611979%08d',self.uid)end
 function p:Nick()return 'Player '..self.uid end
 function p:Team()return self.team end
 function p:SetTeam(t)local old=self.team;self.team=t;hook.Run('OnPlayerChangedTeam',self,old,t)end
 function p:Alive()return self.alive end
 function p:Health()return self.health end
 function p:EyeAngles()return self.eye or {p=0,y=0,r=0} end
 function p:SetNW2Bool(k,v)self.nw[k]=v end
 function p:SetNW2String(k,v)self.nw[k]=v end
 function p:StripWeapons()self.stripped=true end
 function p:RemoveAllAmmo()self.ammoCleared=true end
 function p:SetNoDraw(v)self.nodraw=v end
 function p:DrawShadow(v)self.shadow=v end
 function p:SetNotSolid(v)self.notsolid=v end
 function p:SetMoveType(v)self.movetype=v end
 function p:GodEnable()self.god=true end
 function p:ChatPrint(s)self.notice=s end
 function p:Spectate(mode)self.obs=mode end
 function p:SpectateEntity(target)self.target=target end
 function p:GetObserverMode()return self.obs end
 function p:GetObserverTarget()return self.target end
 function p:UnSpectate()self.obs=nil;self.target=nil end
 function p:KillSilent()self.alive=false;hook.Run('PlayerSilentDeath',self)end
 function p:Kill()self.alive=false;HVM.Round.HandleDeath(self,world)end
 function p:Spawn()
   if self.spawnFail then error('scripted spawn failure') end
   self.alive=true;self.health=100
   -- Actual GM:PlayerSpawn invokes this guard before incrementing serial.
   if HVM.Round.BeforePlayerSpawn(self) then return end
   self.HVM_SpawnSerial=self.HVM_SpawnSerial+1
   self.pendingSerial=self.HVM_SpawnSerial
   self.nodraw=false;self.notsolid=false;self.god=false
 end
 function p:Commit()
   if not self.pendingSerial then return end
   self.pendingSerial=nil
   self.HVM_ActiveAbilities=HVM.Classes.ValidateLoadout(HVM.Classes.Get(self.HVM_ClassID),self.HVM_AbilityLoadout)
   HVM.Events.Emit('PlayerSpawned',self,self.team)
 end
 players[#players+1]=p
 return p
end
HVM.KillCredit={Resolve=function(p)return p end,ForceSilent=function(v,credit)
 v:KillSilent();HVM.Round.HandleDeath(v,credit)
end}
util={AddNetworkString=function()end}
net={receivers={},sent={},read={},writes={}}
function net.Start(k)net.writes={k}end
function net.WriteUInt(v,b)assert(type(v)=='number' and v>=0 and v<2^b and v==math.floor(v));net.writes[#net.writes+1]=v end
function net.WriteBool(v)assert(type(v)=='boolean');net.writes[#net.writes+1]=v end
function net.WriteFloat(v)net.writes[#net.writes+1]=v end
function net.WriteString(v)net.writes[#net.writes+1]=v end
function net.Send(p)if type(p)=='table' and p[1]~=nil then for _,recipient in ipairs(p) do net.sent[#net.sent+1]={p=recipient,values=net.writes} end else net.sent[#net.sent+1]={p=p,values=net.writes} end end
function net.Broadcast()error('must target recipients')end
function net.Receive(k,f)net.receivers[k]=f end
function net.ReadUInt(b)return table.remove(net.read,1)end
function choose(p,id,index)
 net.read={id,index,128,128};net.receivers['HVM.Round.VoteChoose'](50,p)
end
function last(p,key)
 for i=#net.sent,1,-1 do local e=net.sent[i]
  if e.p==p and (e.values[1]==key or key=="HVM.Round.ResultsV5" and e.values[1]=="HVM.Round.MatchResultsV5") then return e.values end
 end
end
function tick(t)now=t;HVM.Round.Driver.Tick(now)end
function snapshot(phase,n,endAt,h,m)
 local s=HVM.Round.GetState()
 assert(s.Phase==phase and s.Round==n and s.EndsAt==endAt and s.HumanScore==h and s.MonsterScore==m,
   ('snapshot %s/%d/%s/%d/%d; wanted %s/%d/%s/%d/%d'):format(s.Phase,s.Round,s.EndsAt,s.HumanScore,s.MonsterScore,phase,n,endAt,h,m))
 local decoded=HVM.Round.Decode(wire)
 assert(decoded and decoded.Phase==s.Phase and decoded.Round==s.Round and decoded.EndsAt==s.EndsAt and (not HVM.Config.Rounds.Enabled or decoded.Revision==s.Revision))
 return s
end
function die(p,attacker)assert(p:Alive());p.alive=false;HVM.Round.HandleDeath(p,attacker)end
function command(p)
 local cmd={ClearButtons=function(self)self.buttons=true end,ClearMovement=function(self)self.move=true end,
 GetButtons=function()return IN_ATTACK+IN_ATTACK2+IN_FORWARD+IN_JUMP+IN_USE end,SetButtons=function(self,n)self.kept=n end,
 SetImpulse=function(self,n)self.impulse=n end,SetViewAngles=function(self,a)self.angles=a end}
 hook.Run('StartCommand',p,cmd);return cmd
end
'''
DEPENDENCIES=r'''
local round=HVM.Round
local holds={}
round.Space={Unlock=function(p)holds[p]=nil end,Prepare=function(p,rec,mapcfg)
  if p.failPrepare then return false end;holds[p]={Black=true,Angles={}};return true end,
 Release=function(p,rec,mapcfg)if p.failRelease then return false end;holds[p]=nil;return true end,
 SpawnOutside=function(p)return not p.failOutside end,EnsureHuman=function(p)return not p.failHuman end,
 Clear=function()holds={}end,WarnReset=function()end,Tick=function()end,
 Lock=function(p,value,hard)holds[p]={Black=value,HardLook=hard,Angles=p:EyeAngles(),Serial=p.HVM_SpawnSerial};return true end,GetHold=function(p)return holds[p]end}
local down={}
round.Downed={IsDowned=function(p)return down[p]==true end,IsReviving=function(p)return p.reviving==true end,
 Clear=function(p)down[p]=nil end,ClearAll=function()down={}end,Tick=function(at)lastDownTick=at end,
 Begin=function(p,a)if round.SetDowned(p,a) then down[p]=true;p.health=1;return true end return false end}
'''
def runtime(config=""):
    r=LuaRuntime(unpack_returned_tuples=True)
    r.execute(COMMON)
    if config:r.execute(config)
    for name in FILES:
        r.execute((ROOT/name).read_text("utf-8-sig"))
    r.execute(DEPENDENCIES)
    return r

for setting in ("Enabled=false","Automatic=false"):
    field,value=setting.split("=")
    r=runtime("HVM.Config.Rounds."+setting)
    r.execute(r'''
local round=HVM.Round
h=make(1,1);m=make(2,2)
assert(not round.IsDriving() and not round.IsActive() and round.CanChoose(h) and round.CanCombat(h))
hook.Run('InitPostEntity');tick(100);tick(200)
snapshot('idle',0,0,0,0)
assert(teamSetups==0 and propClears==0 and not round.BlockDamage(h,m) and not round.QueueJoin(h))
''')
print("PASS: disabled/automatic-off passive contract and no gameplay changes")

r=runtime("HVM.Config.Rounds.MinPlayers=3;HVM.Config.Rounds.CountBots=false")
r.execute(r'''
local round=HVM.Round
local driver=round.Driver
h1=make(1,1);h2=make(2,1);bot=make(3,2,true)
assert(not round.IsDriving());hook.Run('InitPostEntity');assert(teamSetups==1 and round.IsDriving())
tick(100);snapshot('idle',0,0,0,0) -- bots excluded from min population
HVM.Config.Rounds.CountBots=true
tick(101);snapshot('warmup',1,103,0,0)
bot.valid=false;tick(102);snapshot('idle',0,0,0,0) -- no monster -> cancel
bot.valid=true
m=make(4,2);h3=make(5,1)
tick(103);snapshot('warmup',1,105,0,0)
assert(round.CanChoose(h1) and round.BlockDamage(h1,m) and not round.CanCombat(m))
tick(105);snapshot('preparation',1,0,0,0)
assert(propClears==1 and not round.CanChoose(h1))
for _,p in ipairs({h1,h2,h3,m,bot})do assert(round.GetParticipant(p).Status=='spawning')end
-- Wrong team or spawn serial cannot commit a real body.
HVM.Events.Emit('PlayerSpawned',m,1);assert(round.GetParticipant(m).Status=='spawning')
local serial=m.HVM_SpawnSerial;m.HVM_SpawnSerial=serial-1
HVM.Events.Emit('PlayerSpawned',m,2);assert(round.GetParticipant(m).Status=='spawning')
m.HVM_SpawnSerial=serial
for _,p in ipairs({h1,h2,h3,m,bot})do p:Commit() end
tick(105);snapshot('preparation',1,108,0,0)
assert(round.CanInteract(h1) and not round.CanInteract(m) and not round.CanCombat(h1))
assert(command(m).buttons and not command(h1).buttons and round.BlockDamage(h1,m))
tick(108);snapshot('active',1,128,0,0)
assert(round.IsHuntOpen() and round.CanCombat(m) and round.CanInteract(h1) and not round.BlockDamage(h1,m))
assert(not command(m).buttons and not round.CanChoose(m))
-- Human survival excludes time downed; helper credited exactly once.
now=111;assert(round.DirectAction(m,h1));assert(round.GetParticipant(h1).Status=='downed')
assert(round.GetParticipant(h1).Stats.Survival==3 and not round.CanCombat(h1))
assert(round.DirectAction(m,h1) and round.GetParticipant(m).Stats.Damage==99)
now=115;assert(round.SetRevived(h1,h2,35));assert(not round.SetRevived(h1,h2,35))
assert(round.GetParticipant(h2).Stats.Revives==1 and round.GetParticipant(h2).Stats.Healing==35)
-- Monster native death and duplicate synthetic death cannot add two kills.
now=116;die(m,h2);round.HandleDeath(m,h2)
assert(round.GetParticipant(m).Status=='respawning' and round.GetParticipant(m).Stats.Deaths==1
  and round.GetParticipant(h2).Stats.Kills==1 and round.HandleDeathThink(m))
local serial=m.HVM_SpawnSerial;m:Spawn()
assert(not m:Alive() and m.HVM_SpawnSerial==serial and round.GetParticipant(m).Status=='respawning')
tick(118);assert(not m:Alive())
tick(119);assert(round.GetParticipant(m).Status=='spawning' and m.HVM_SpawnSerial==serial+1)
m:Commit();assert(round.GetParticipant(m).Status=='alive')
-- Real bleedout emits silent and explicit death; duplicate callbacks idempotent.
now=120;assert(round.Downed.Begin(h2,m));assert(round.Bleedout(h2,m));timers()
assert(round.GetParticipant(h2).Status=='dead' and h2.team==TEAM_SPECTATOR and h2.obs==OBS_MODE_ROAMING and not IsValid(h2.target))
assert(round.GetParticipant(h2).Stats.Deaths==1 and round.GetParticipant(m).Stats.Kills==1)
local serial=h2.HVM_SpawnSerial;h2:Spawn()
assert(h2.team==TEAM_SPECTATOR and not h2:Alive() and h2.HVM_SpawnSerial==serial)
-- Duty transition withdraws the participant, leaves no votes/results.
now=121;h3.duty=true;h3:SetTeam(3)
assert(driver.Records[h3].Status=='withdrawn' and round.GetParticipant(h3)==nil)
h3.duty=false;assert(round.QueueDutyReturn(h3,{teamID=1,classID='human',loadout={}}))
assert(h3.team==TEAM_SPECTATOR and h3.obs==OBS_MODE_ROAMING and h3.HVM_RoundQueuedJoin and not round.IsVoteEligible(h3))
late=make(6,1);assert(round.QueueJoin(late) and late.HVM_RoundQueuedJoin and late.team==TEAM_SPECTATOR and late.obs==OBS_MODE_ROAMING)
-- The last standing human is knocked: no remaining rescuer, so the next
-- driver tick records a real final death and monster victory, not timeout.
-- Personal standing survival still freezes at 3 + (123-115) = 11 s.
now=123;assert(round.Downed.Begin(h1,m));assert(round.GetParticipant(h1).Stats.Survival==11)
tick(127);snapshot('finished',1,130,0,1)
tick(128);snapshot('finished',1,130,0,1)
assert(lastDownTick==127 and driver.Completed==1 and propClears==2 and not round.CanCombat(m))
assert(command(m).buttons and command(h2).buttons) -- observer native controls consumed
assert(round.GetParticipant(h1).Status=="dead" and round.Space.GetHold(m).HardLook)
assert(command(h1).angles and command(m).angles and command(h2).angles) -- spectators also hard-lock during results
assert(command(h3).angles and h3.HVM_RoundQueuedJoin)
local packet=last(h1,'HVM.Round.ResultsV5')
assert(packet[2]==1 and packet[3]==2 and packet[4]==130 and packet[5]==0 and packet[6]==1 and packet[8]==1 and packet[13]==11)
assert(last(h2,'HVM.Round.ResultsV5')[8]==1 and last(m,'HVM.Round.ResultsV5')[7]==2)
assert(last(bot,'HVM.Round.ResultsV5') and not last(h3,'HVM.Round.ResultsV5') and not last(late,'HVM.Round.ResultsV5'))
tick(130);snapshot('mapvote',1,160,0,1)
local voteID=driver.VoteID
assert(last(h2,'HVM.Round.VoteState') and not last(bot,'HVM.Round.VoteState')
  and not last(h3,'HVM.Round.VoteState') and not last(late,'HVM.Round.VoteState'))
choose(h1,voteID,1);choose(h2,voteID,1);choose(m,voteID,1)
tick(130);snapshot('mapvote',1,135,0,1)
tick(134);assert(changes==0)
tick(135);assert(changes==1 and changedMap=='nextmap')
tick(136);assert(changes==1)
-- Mock changelevel doesn't change map; 15s fail-safe keeps current map and resets.
tick(150);snapshot('idle',0,0,0,0)
assert(changes==1 and driver.Completed==0 and not next(driver.Records))
assert(h2.team==1 and h2.HVM_ClassID=='human' and h3.team==1 and h3.HVM_ClassID=='human')
assert(late.picker==true and late.team==TEAM_UNASSIGNED and not late.HVM_RoundQueuedJoin)
''')
print("PASS: actual warmup/grace/hunt/results/map vote, bot count, spawn permits, direct action/down/revive, death/respawn, spectator, late and duty, scores, exact timer, ranked results, one changelevel and timeout recovery")
for scenario in ("single","all","standing","bot","disconnect","deadline"):
    r=runtime()
    r.globals().scenario=scenario
    r.execute(r"""
local round=HVM.Round;local a,m=make(1,1),make(2,2)
local b=scenario~="single" and make(3,1,scenario=="bot") or nil
HVM.Progression={Record=function(rec,event,n,key)rec.Award=rec.Award or {};rec.Award[event]=(rec.Award[event] or 0)+n end}
hook.Run("InitPostEntity");tick(100);tick(102);a:Commit();m:Commit();if b then b:Commit() end;tick(102);tick(105)
local A,M=round.GetParticipant(a),round.GetParticipant(m)
local B=b and round.GetParticipant(b)
now=106
assert(round.Downed.Begin(a,m) and A.Status=="downed" and a:Alive())
if scenario=="all" then assert(round.Downed.Begin(b,m)) end
if scenario=="disconnect" or scenario=="deadline" then
 if scenario=="deadline" then now=125.1 end
 hook.Run("PlayerDisconnected",b);b.valid=false
end
if scenario=="standing" then b.reviving=true end
tick(scenario=="deadline" and 125.1 or 106.1)
if scenario=="standing" or scenario=="bot" then
 assert(round.GetState().Phase=="active" and a:Alive() and A.Status=="downed" and M.Stats.Kills==0)
 assert(round.SetRevived(a,b,35) and A.Status=="alive")
elseif scenario=="deadline" then
 -- At cutoff the healthy rescuer still existed; post-cutoff disconnect
 -- cannot retroactively kill the injured teammate or reverse the win.
 assert(round.GetState().Phase=="finished" and round.GetState().HumanScore==1 and a:Alive() and A.Stats.Deaths==0)
else
 local deaths=scenario=="all" and 2 or 1
 assert(round.GetState().Phase=="finished" and round.GetState().MonsterScore==1 and round.Driver.Completed==1)
 assert(A.Status=="dead" and not a:Alive() and A.Stats.Deaths==1 and A.Award.Death==1)
 assert(M.Stats.Kills==deaths and M.Award.KillHuman==deaths)
 if scenario=="all" then assert(B.Status=="dead" and not b:Alive() and B.Stats.Deaths==1 and B.Award.Death==1) end
 local count=#net.sent;tick(now+.1);assert(round.Driver.Completed==1 and M.Stats.Kills==deaths and #net.sent==count)
end
""")
print("PASS: last/no standing human auto-bleedout; all downed, actual rescuer incl bot and revive, disconnect, cutoff, kill/XP/finish once")


for failure in ("throw","timeout","prepare","release"):
    r=runtime()
    r.globals().failure=failure
    r.execute(r'''
local round=HVM.Round
h=make(1,1);m=make(2,2)
hook.Run('InitPostEntity');tick(100)
if failure=='throw' then m.spawnFail=true end
if failure=='prepare' then m.failPrepare=true end
if failure=='release' then m.failRelease=true end
tick(102);snapshot('preparation',1,0,0,0)
h:Commit()
if failure~='timeout' and failure~='throw' then m:Commit() end
tick(102)
if failure=='timeout' then tick(104)
elseif failure=='release' then tick(105) end
snapshot('idle',0,0,0,0)
assert(not next(round.Driver.Records) and not next(round.Driver.Permits))
assert(warnings>0 and propClears>=2 and not last(h,'HVM.Round.ResultsV5') and changes==0)
m.spawnFail=false;m:Commit();assert(not round.GetParticipant(m))
''')
print("PASS: transactional spawn exception/timeout/failure, unsafe den and exit cancel without extra life or results")

r=runtime()
r.execute(r'''
local round=HVM.Round
h=make(1,1);h2=make(2,1);m=make(3,2)
hook.Run('InitPostEntity');tick(100);tick(102);h:Commit();h2:Commit();m:Commit()
tick(102);tick(105);snapshot('active',1,125,0,0)
-- Unauthorized direct Spawn on living participant withdraws and queues instead
-- of resetting a combat life or entering results.
local serial=h.HVM_SpawnSerial;h:Spawn()
assert(h.HVM_SpawnSerial==serial and h.HVM_RoundQueuedJoin and round.Driver.Records[h].Status=='withdrawn')
assert(round.GetParticipant(h)==nil and not round.CanCombat(h))
now=106;die(h2,m);tick(106);snapshot('finished',1,109,0,1)
assert(not last(h,'HVM.Round.ResultsV5') and last(h2,'HVM.Round.ResultsV5')[3]==2)
maplist={'current.lua'};tick(109);snapshot('idle',0,0,0,0)
assert(round.Driver.Completed==0 and changes==0 and h.team==1 and h2.team==1)
-- Driver disable while active clears published state, props, participants.
tick(110);tick(112);h:Commit();h2:Commit();m:Commit();tick(112);tick(115)
snapshot('active',1,135,0,0)
local oldClears=propClears;HVM.Config.Rounds.Enabled=false;tick(116)
snapshot('idle',0,0,0,0)
assert(not round.IsDriving() and not next(round.Driver.Records) and propClears==oldClears+1)
''')
print("PASS: living direct spawn, monster victory, no-map reset, disable clears state/props")


# The driver may tick just after expiry (scheduler delay). Withdrawal must not
# accrue survival after the published hunt deadline.
r=runtime()
r.execute(r'''
local round=HVM.Round
h=make(1,1);h2=make(2,1);m=make(3,2)
hook.Run('InitPostEntity');tick(100);tick(102);h:Commit();h2:Commit();m:Commit()
tick(102);tick(105);snapshot('active',1,125,0,0)
now=127;h.duty=true;h:SetTeam(3)
assert(round.Driver.Records[h].Stats.Survival==20)
tick(127);snapshot('finished',1,130,1,0)
assert(last(h2,'HVM.Round.ResultsV5')[13]==20 and not last(h,'HVM.Round.ResultsV5'))
''')
print("PASS: delayed driver tick caps survival at the published hunt deadline")

# Team outcome is evaluated at the hunt cutoff, not at a delayed Think tick.
# Current authority still excludes a withdrawn/disconnected player from result
# recipients; a post-cutoff death must not increase personal or killer stats.
for event in ("duty","disconnect","death"):
    r=runtime()
    r.globals().event=event
    r.execute(r'''
local round=HVM.Round
h=make(1,1);m=make(2,2)
hook.Run('InitPostEntity');tick(100);tick(102);h:Commit();m:Commit()
tick(102);tick(105);snapshot('active',1,125,0,0)
now=127
local rec=round.GetParticipant(h)
if event=='duty' then h.duty=true;h:SetTeam(3)
elseif event=='disconnect' then hook.Run('PlayerDisconnected',h);h.valid=false
else die(h,m);round.HandleDeath(h,m);timers() end
assert(rec.Stats.Survival==20 and rec.Stats.Deaths==0 and round.GetParticipant(m).Stats.Kills==0)
tick(127);snapshot('finished',1,130,1,0)
local mp=last(m,'HVM.Round.ResultsV5')
assert(mp and mp[3]==1 and mp[7]==0)
if event=='death' then
 local hp=last(h,'HVM.Round.ResultsV5')
 assert(hp and hp[3]==1 and hp[8]==0 and hp[13]==20)
else assert(not last(h,'HVM.Round.ResultsV5')) end
''')
print("PASS: last-human duty/disconnect/external death after cutoff cannot change team outcome or personal deaths/kills")

r=runtime()
r.execute(r'''
local round=HVM.Round
h=make(1,1);m=make(2,2);admin=make(3,3);admin.duty=true
hook.Run('InitPostEntity');tick(100);tick(102);h:Commit();m:Commit()
tick(102);tick(105);snapshot('active',1,125,0,0)
-- Mock the real attached NPC body and make native Cleanup detach it.
local nativeCleanup=HVM.Monsters.Cleanup
HVM.Monsters.Cleanup=function(p)nativeCleanup(p);p.body=nil end
m.body={valid=true}
local serial=m.HVM_SpawnSerial;local adminSerial=admin.HVM_SpawnSerial
local clean=m.cleanup or 0
now=106;hook.Run('PreCleanupMap')
snapshot('idle',1,0,0,0)
assert(round.Driver.Cleaning and not m.body and m.cleanup==clean+1
 and m.HVM_SpawnSerial==serial+1 and not next(round.Driver.Records) and not next(round.Driver.Permits))
assert(h.HVM_RoundQueuedJoin and m.HVM_RoundQueuedJoin and m.HVM_RoundQueuedSelection.ClassID=='monster')
assert(admin.team==3 and admin.HVM_SpawnSerial==adminSerial and not admin.HVM_RoundQueuedJoin and not admin.cleanup)
-- Old deferred provider event during cleanup cannot re-create a participant.
HVM.Events.Emit('PlayerSpawned',m,2);assert(not round.GetParticipant(m))
tick(107);snapshot('idle',1,0,0,0)
hook.Run('PostCleanupMap');tick(108)
snapshot('warmup',2,110,0,0)
assert(not round.Driver.Cleaning and not h.HVM_RoundQueuedJoin and not m.HVM_RoundQueuedJoin
 and h.HVM_HasChosenTeam and m.HVM_HasChosenTeam and m.HVM_SpawnSerial==serial+2)
assert(admin.team==3 and admin.HVM_SpawnSerial==adminSerial and not admin.cleanup)
''')
print("PASS: external cleanup detaches body before removal, invalidates provider serial, pauses driver, restores next warmup and never mutates admin")

for completes in (True,False):
    r=runtime()
    r.globals().completes=completes
    r.execute(r'''
local round=HVM.Round
h=make(1,1);m=make(2,2)
hook.Run('InitPostEntity');tick(100);snapshot('warmup',1,102,0,0)
m.HVM_PendingSelection={}
tick(102);snapshot('warmup',1,102,0,0)
assert(round.Driver.WarmupWaitUntil==104 and not next(round.Driver.Records))
if completes then
 m.HVM_PendingSelection=nil;tick(103);snapshot('preparation',1,0,0,0)
 assert(round.GetParticipant(m).Status=='spawning')
else
 tick(104);snapshot('idle',0,0,0,0)
 assert(not next(round.Driver.Records) and not round.Driver.WarmupWaitUntil)
end
''')
print("PASS: warmup waits for pending class transaction only until the configured bounded timeout")

# Real physical NPC death is timestamped before the deferred player proxy.
# A terminal driver cannot publish once before receiving that native credit.
for transfer in (True,False):
    r=runtime()
    r.globals().transfer=transfer
    r.execute(r'''
local round=HVM.Round
h=make(1,1);m=make(2,2)
hook.Run('InitPostEntity');tick(100);tick(102);h:Commit();m:Commit()
tick(102);tick(105);snapshot('active',1,125,0,0)
now=124.9
local session={deathCredit={attacker=h}}
round.NoteBodyFatal(m,session)
assert(round.GetParticipant(m).PendingBodyFatal.At==124.9 and not round.IsFinalizing(m))
tick(125);snapshot('active',1,125,0,0)
assert(round.Driver.FatalWaitUntil==125.5 and not round.IsHuntOpen() and not last(h,'HVM.Round.ResultsV5'))
if transfer then
 now=125.25;m.HVM_RoundBodyDeathTransfer=true
 assert(round.IsFinalizing(m));die(m,nil);round.HandleDeath(m,h)
 m.HVM_RoundBodyDeathTransfer=nil;tick(125.25);snapshot('finished',1,128.25,1,0)
else
 tick(125.25);snapshot('active',1,125,0,0)
 tick(125.5);snapshot('finished',1,128.5,1,0)
end
assert(round.GetParticipant(h).Stats.Kills==1 and round.GetParticipant(m).Stats.Deaths==1
 and round.GetParticipant(m).DeathAt==124.9 and not m:Alive())
assert(last(h,'HVM.Round.ResultsV5')[7]==1 and last(m,'HVM.Round.ResultsV5')[8]==1)
''')
print("PASS: physical body fatal before cutoff, bounded native transfer wait, actual kill credit once and timeout fallback")

for final_death in (True,False):
    r=runtime("HVM.Config.Rounds.MonsterRespawnSeconds=0")
    r.globals().final_death=final_death
    r.execute(r'''
local round=HVM.Round
h=make(1,1);m=make(2,2)
hook.Run('InitPostEntity');tick(100);tick(102);h:Commit();m:Commit()
tick(102);tick(105);snapshot('active',1,125,0,0)
now=107
if final_death then die(m,h) else hook.Run('PlayerDisconnected',m);m.valid=false end
tick(107)
if final_death then
 snapshot('finished',1,110,1,0);assert(round.Driver.Completed==1 and last(h,'HVM.Round.ResultsV5')[3]==1)
else
 snapshot('finished',1,110,0,0);assert(round.Driver.Completed==0 and last(h,'HVM.Round.ResultsV5')[3]==0)
end
''')
print("PASS: elimination of last nonrespawning monster wins early; all-monster withdrawal is draw")

r=runtime()
r.execute(r'''
local round=HVM.Round
dead=make(1,1);ally1=make(2,1);ally2=make(3,1);enemy=make(4,2)
hook.Run('InitPostEntity');tick(100);tick(102)
for _,p in ipairs({dead,ally1,ally2,enemy}) do p:Commit() end
tick(102);tick(105);snapshot('active',1,125,0,0)
now=106;die(dead,enemy)
assert(dead.obs==OBS_MODE_ROAMING and not IsValid(dead.target) and dead.nw["HVM.Round.FreeObserver"])
dead.obs=OBS_MODE_CHASE;dead.target=enemy
local cmd=command(dead);assert(not cmd.move and cmd.kept==IN_FORWARD+IN_JUMP and cmd.impulse==0)
assert(dead.obs==OBS_MODE_ROAMING and not IsValid(dead.target))
assert(round.IsVoteEligible(dead) and round.GetParticipant(dead).Team==1 and not round.CanInteract(dead) and not round.CanCombat(dead))
local late=make(5,1);assert(round.QueueJoin(late) and round.CanFreeObserve(late))
assert(late.obs==OBS_MODE_ROAMING and not round.GetParticipant(late) and not round.IsVoteEligible(late) and not round.CanCombat(late))
-- Server receives only direction, never client coordinates or target. A
-- living actor or a restricted observer cannot trigger any trace or move.
local vm={};vm.__index=vm
function Vector(x,y,z)return setmetatable({x=x,y=y,z=z},vm)end
function vm.__add(a,b)return Vector(a.x+b.x,a.y+b.y,a.z+b.z)end
function vm.__sub(a,b)return Vector(a.x-b.x,a.y-b.y,a.z-b.z)end
function vm:Angle()return {direction=self}end
for _,q in ipairs({dead,ally1,ally2,enemy,late}) do
    function q:GetPos()return self.pos or Vector(self.uid*1000,0,0)end
    function q:SetPos(v)self.pos=v;self.relocations=(self.relocations or 0)+1 end
    function q:SetEyeAngles(v)self.eye=v end
end
local traceCount,blocked=0,false
MASK_SOLID=123
util.IsInWorld=function()return true end
util.TraceHull=function(t)
    traceCount=traceCount+1
    assert(t.mask==123 and t.mins.x==-6 and t.maxs.x==6 and t.filter[1]==dead)
    return {Hit=blocked or traceCount==1,StartSolid=false,AllSolid=false}
end
function net.ReadBool()return table.remove(net.read,1)end
local function cycle(p,dir,length)
    net.read={dir};net.receivers["HVM.Round.ObserverCycleV2"](length or 1,p)
end
ally2.sam_get_nwvar=function()return true end -- cloaked actor, never selected
function net.WriteEntity(v)net.writes[#net.writes+1]=v end
HVM.PublicProfile={Level=function(q)if q==ally1 then return 28 end end}
enemy.bot=true
cycle(ally1,true);cycle(dead,true,2);assert(traceCount==0 and not dead.relocations)
cycle(dead,true);assert(dead.relocations==1 and dead.pos.x==1900 and traceCount==2)
assert(dead.obs==OBS_MODE_ROAMING and not IsValid(dead.target))
local packet=last(dead,"HVM.Round.ObserverCycleV2")
assert(#packet==9 and packet[2]==round.GetState().Round and packet[3]==round.GetState().Revision
    and packet[4]==ally1 and packet[5]==ally1:UserID() and packet[6]==1 and packet[7]==28 and packet[8]=="human" and packet[9]==ally1:Nick())
assert(not last(ally1,"HVM.Round.ObserverCycleV2"))
cycle(dead,true);assert(dead.relocations==1) -- server-side throttle
now=106.4;cycle(dead,true);assert(dead.relocations==2 and dead.pos.x==4100)
local monsterPacket=last(dead,"HVM.Round.ObserverCycleV2")
assert(monsterPacket[4]==enemy and monsterPacket[6]==2 and monsterPacket[7]==0 and monsterPacket[8]=="monster" and monsterPacket[9]==enemy:Nick())
enemy.bot=false
now=106.8;cycle(dead,false);assert(dead.relocations==3 and dead.pos.x==2100)
blocked=true;now=107.2;cycle(dead,true);assert(dead.relocations==3)
dead.restricted=true;HVM.AdminDuty.IsRestricted=function(p)return p.restricted==true end
blocked=false;now=107.6;cycle(dead,true);assert(dead.relocations==3)
dead.restricted=false;ally2.sam_get_nwvar=nil;now=106

HVM.AdminDuty.IsRestricted=function(p)return p.restricted==true end
dead.restricted=true;late.restricted=true
assert(not round.CanFreeObserve(dead) and not round.CanFreeObserve(late))
tick(106.1)
assert(not dead.nw["HVM.Round.FreeObserver"] and not late.nw["HVM.Round.FreeObserver"]) -- SAM owns camera/position while restricted
dead.restricted=false;late.restricted=false;tick(106.2)
assert(dead.obs==OBS_MODE_ROAMING and late.obs==OBS_MODE_ROAMING and round.CanFreeObserve(dead) and round.CanFreeObserve(late))
assert(round.BlockDamage(enemy,late));local serial=late.HVM_SpawnSerial;late:Spawn();assert(not late:Alive() and late.HVM_SpawnSerial==serial)
tick(125);assert(round.GetState().Phase=='finished' and not dead.nw["HVM.Round.FreeObserver"] and not late.nw["HVM.Round.FreeObserver"])
assert(dead.obs==OBS_MODE_FIXED and late.obs==OBS_MODE_FIXED and command(dead).move)
''')
print("PASS: authorized neutral/dead free flight, no combat/rejoin, historic vote, fixed results")

for stale in ("class","ability"):
    r=runtime()
    r.globals().stale=stale
    r.execute(r'''
local round=HVM.Round
h=make(1,1);m=make(2,2)
m.HVM_ClassID='human' -- stale class from wrong team cannot start a roster
hook.Run('InitPostEntity');tick(100);snapshot('idle',0,0,0,0)
m.HVM_ClassID='monster';m.HVM_AbilityLoadout={'abilityA'}
tick(101);snapshot('warmup',1,103,0,0)
tick(103);snapshot('preparation',1,0,0,0)
h:Commit()
if stale=='class' then m.HVM_ClassID='human'
else m.HVM_AbilityLoadout={'abilityB'} end
m:Commit()
assert(not round.GetParticipant(m) and round.Driver.Records[m].Status=='withdrawn'
 and m.HVM_RoundQueuedJoin and not round.CanCombat(m))
tick(103);snapshot('idle',0,0,0,0)
assert(not last(m,'HVM.Round.ResultsV5') and not next(round.Driver.Records))
''')
print("PASS: stale cross-team class excluded, mismatched committed class/loadout withdraw and cancel")

r=runtime("HVM.Config.Maps.ByName.current.Round.RoundsPerMap=2")
r.execute(r'''
local round=HVM.Round
h=make(1,1);m=make(2,2)
-- AutoRefresh remnants must not be able to stall the round driver.
round.Queue={ApplyBoundary=function()error("obsolete queue must never run")end}
hook.Run("InitPostEntity")
tick(100);snapshot("warmup",1,102,0,0)
tick(102);snapshot("preparation",1,0,0,0)
h:Commit();m:Commit();tick(102);snapshot("preparation",1,105,0,0)
tick(105);snapshot("active",1,125,0,0)
tick(125);snapshot("finished",1,128,1,0)
tick(128);snapshot("idle",1,0,1,0)
''')
print("PASS: retired queue cannot stall round phase boundaries")


# Actual SAM shared registration, invoked through its native command registry.
SAM_ROOT=ROOT.parents[2].parent/"addons"/"[admin-system] sam"/"lua"/"sam"
# ROOT = gamemode/rounds; parents[2] = gamemodes, parent = garrysmod.
r=runtime("HVM.Config.Maps.ByName.current.Round.RoundsPerMap=3")
r.execute(r"""
function isfunction(v)return type(v)=="function"end
function isbool(v)return type(v)=="boolean"end
hook.Call=function()end
permissions={}
sam={istable=function(v)return type(v)=="table"end,isstring=function(v)return type(v)=="string"end,
 language={get=function(v)return v end},permissions={add=function(name,category,rank) permissions[name]={category,rank} end},
 print=function(...)error("SAM registration failed")end}
""")
r.execute((SAM_ROOT/"command/sh_command.lua").read_text("utf-8-sig"))
r.execute((SAM_ROOT/"modules/hvm_rounds.lua").read_text("utf-8-sig"))
r.execute(r"""
local round=HVM.Round
local er,em=sam.command.get_command("endround"),sam.command.get_command("endmatch")
assert(er.category=="Utility" and em.category=="Utility" and not er.menu_hide and not em.menu_hide)
assert(er.permission=="hvm_end_round" and em.permission=="hvm_end_match")
assert(permissions[er.permission][1]=="Commands - Utility" and permissions[em.permission][2]=="admin")
assert(#er.args==0 and #em.args==0)
h=make(1,1);m=make(2,2);admin=make(3,3)
er.on_execute(admin);assert(admin.notice and not round.IsDriving())
hook.Run("InitPostEntity");tick(100);snapshot("warmup",1,102,0,0)
em.on_execute(admin);snapshot("warmup",1,102,0,0) -- do not award an unplayed round
tick(102);h:Commit();m:Commit();tick(102);tick(105);snapshot("active",1,125,0,0)
now=110;er.on_execute(admin);assert(round.GetState().EndsAt==110)
er.on_execute(admin);tick(110);snapshot("finished",1,113,1,0)
assert(round.Driver.Completed==1 and last(h,"HVM.Round.ResultsV5")[1]=="HVM.Round.ResultsV5")
tick(113);snapshot("idle",1,0,1,0) -- endround is not endmatch
tick(114);tick(116);h:Commit();m:Commit();tick(116);tick(119)
snapshot("active",2,139,1,0)
now=121;em.on_execute(admin);assert(round.GetState().EndsAt==121)
em.on_execute(admin);tick(121);snapshot("finished",2,124,2,0)
assert(round.Driver.Completed==2 and last(h,"HVM.Round.MatchResultsV5"))
assert(not last(admin,"HVM.Round.MatchResultsV5"))
em.on_execute(admin);snapshot("finished",2,124,2,0)
tick(124);snapshot("mapvote",2,154,2,0)
assert(last(h,"HVM.Round.VoteState") and last(m,"HVM.Round.VoteState") and not last(admin,"HVM.Round.VoteState"))
er.on_execute(admin);em.on_execute(admin);snapshot("mapvote",2,154,2,0)
""")
print("PASS: native SAM Utility commands, distinct rank permissions, endround continues series, endmatch publishes final results then map vote")

r=runtime("HVM.Config.Maps.ByName.current.Round.RoundsPerMap=3")
r.execute(r"""
local round=HVM.Round
h=make(1,1);m=make(2,2)
hook.Run("InitPostEntity");tick(100);tick(102);h:Commit();m:Commit();tick(102);tick(105)
tick(125);snapshot("finished",1,128,1,0)
now=126;assert(round.AdminEndMatch());snapshot("finished",1,129,1,0)
assert(round.Driver.Completed==1 and last(h,"HVM.Round.MatchResultsV5"))
assert(not round.AdminEndMatch())
-- If there is no other valid map, the match still resets safely.
maplist={"current.lua"}
tick(129);snapshot("idle",0,0,0,0)
assert(not round.Driver.ForceMatchEnd and not round.Driver.LastFinal)
""")
print("PASS: promote displayed results without duplicate score, safe reset when no alternative map")

r=runtime("HVM.Config.Maps.ByName.current.Round.RoundsPerMap=3")
r.execute(r"""
local round=HVM.Round
local rounds,match,forced={},{},{}
local resets=0
HVM.Stats={RoundFinished=function(records,winner,options)rounds[#rounds+1]=options.Competitive;forced[#forced+1]=options.Forced end,
 MatchFinished=function(competitive)match[#match+1]=competitive end,
 ResetMatch=function()resets=resets+1 end}
local h,m=make(1,1),make(2,2)
hook.Run("InitPostEntity")
local function start(at)
 tick(at);tick(at+2);h:Commit();m:Commit();tick(at+2);tick(at+5)
 assert(round.GetState().Phase=="active")
end
start(100);tick(125);assert(rounds[1] and #match==0)
tick(128);start(129);now=135
assert(round.AdminEndRound());tick(135)
assert(rounds[2]==true and forced[2]==true and #match==0)
tick(138);start(139);tick(164)
assert(rounds[3] and not forced[3] and #rounds==3 and #match==1 and match[1]==true)
assert(round.Driver.LastFinal)
maplist={"current.lua"};tick(167)
assert(resets==1 and not round.Driver.CompetitiveTainted)
""")
print("PASS: active admin endround records played round with Forced flag and preserves valid match credit; real reset once")

r=runtime("HVM.Config.Maps.ByName.current.Round.RoundsPerMap=3")
r.execute(r"""
local round=HVM.Round
local h,m=make(1,1),make(2,2)
hook.Run("InitPostEntity");tick(100);tick(102);h:Commit();m:Commit();tick(102);tick(105)
local prior=round.GetState();local events={}
local set=SetGlobalString
SetGlobalString=function(k,v)
 local state=round.Decode(v)
 if state.Phase=="finished" then events[#events+1]="snapshot" end
 set(k,v)
end
HVM.Stats={RoundFinished=function(records,winner,options)
 events[#events+1]="stats";assert(options.Competitive and options.Cutoff==125)
 records[h].XPAward=42
end}
local pub=round.Results.Publish
round.Results.Publish=function(records,state,winner,final)
 assert(records[h].XPAward==42)
 assert(state.Revision==prior.Revision+1 and state.HumanScore==1 and state.Phase=="finished")
 assert(not round.CanCombat(h) and not round.CanInteract(h) and winner=="humans")
 events[#events+1]="results"
 return pub(records,state,winner,final)
end
local lock=round.Space.Lock
round.Space.Lock=function(...)events[#events+1]="lock";return lock(...) end
local clear=HVM.Building.ClearRoundProps
HVM.Building.ClearRoundProps=function()events[#events+1]="clear";return clear() end
tick(125);assert(round.GetState().Revision==prior.Revision+1)
assert(events[1]=="snapshot" and events[2]=="stats" and events[3]=="results" and events[4]=="lock" and events[#events]=="clear")
local n=#events;tick(125.1);assert(#events==n)
""")
print("PASS: FINISHED atomic snapshot then authoritative XP settlement before matching result and physical locks/props; duplicate tick cannot republish")

r=runtime("HVM.Config.Maps.ByName.current.Round.RoundsPerMap=3")
r.execute(r"""
local round=HVM.Round;local a,b,m=make(1,1),make(2,1),make(3,2)
HVM.Progression={Record=function(rec,event,n,key)
    rec.ObservedXP=rec.ObservedXP or {};rec.ObservedXP[event]=(rec.ObservedXP[event] or 0)+n
    rec.ObservedXPKeys=rec.ObservedXPKeys or {};rec.ObservedXPKeys[event]=key
end}
hook.Run("InitPostEntity");tick(100);tick(102);a:Commit();b:Commit();m:Commit();tick(102);tick(105)
local A,B,M=round.GetParticipant(a),round.GetParticipant(b),round.GetParticipant(m)
A.Identity="a";B.Identity="b";M.Identity="m"
command(a);for i=1,20 do command(a) end
assert(A.ObservedXP.ActivitySample==1)
now=106;command(a);assert(A.ObservedXP.ActivitySample==2)
round.HandleDeath(a,m) -- fake live callback before knock
assert(a:Alive() and A.Status=="alive" and A.DeathSerial~=a.HVM_SpawnSerial and A.Stats.Deaths==0 and M.Stats.Kills==0)
assert(round.DirectAction(m,a))
assert(M.ObservedXP.EnemyDamage==99 and A.ObservedXP.DamageTaken==99 and M.ObservedXP.DownEnemy==1 and A.ObservedXP.Downed==1)
round.HandleDeath(a,m);round.HandleDeath(a,m) -- fake addon deaths after successful knock
assert(a:Alive() and A.Status=="downed" and A.DeathSerial~=a.HVM_SpawnSerial)
assert(A.Stats.Deaths==0 and M.Stats.Kills==0 and not A.ObservedXP.Death and not M.ObservedXP.KillHuman)
assert(round.DirectAction(m,a) and M.ObservedXP.EnemyDamage==99)
assert(round.SetRevived(a,b,35) and not round.SetRevived(a,b,35))
assert(B.ObservedXP.Revive==1 and B.ObservedXP.AllyHeal==35)
round.RecordDamage(a,b,20);round.RecordDamage(a,a,20);round.RecordDamage(game.GetWorld(),a,20)
assert(not A.ObservedXP.EnemyDamage and not B.ObservedXP.DamageTaken)
die(m,a);assert(A.ObservedXP.KillMonster==1 and A.ObservedXPKeys.KillMonster=="m" and M.ObservedXP.Death==1)
round.HandleDeath(m,a);assert(A.ObservedXP.KillMonster==1 and not A.ObservedXP.EnemyKill and not A.ObservedXP.KillHuman)
tick(now+3);assert(not M.ObservedXP.MonsterRespawn);m:Commit()
assert(M.ObservedXP.MonsterRespawn==1)
m:Commit();assert(M.ObservedXP.MonsterRespawn==1)
die(a,m);assert(M.ObservedXP.KillHuman==1 and M.ObservedXPKeys.KillHuman=="a" and A.ObservedXP.Death==1)
round.HandleDeath(a,m);assert(M.ObservedXP.KillHuman==1 and not M.ObservedXP.KillMonster and not M.ObservedXP.EnemyKill)
""")
print("PASS: verified direct down/damage/revive/death/respawn events, stable no duplicate, voluntary activity throttled")
r=runtime()
r.execute(r"""
local round=HVM.Round;local a,b,m=make(1,1),make(2,1),make(3,2)
hook.Run("InitPostEntity");tick(100);tick(102);a:Commit();b:Commit();m:Commit();tick(102);tick(105)
local A,M=round.GetParticipant(a),round.GetParticipant(m)
-- Lost native death hook on bleedout still finalizes exactly once.
assert(round.Downed.Begin(a,m))
HVM.KillCredit.ForceSilent=function()end
assert(round.Bleedout(a,m) and not a:Alive() and A.Status=="dead")
assert(A.Stats.Deaths==1 and M.Stats.Kills==1)
round.HandleDeath(a,m);assert(A.Stats.Deaths==1 and M.Stats.Kills==1)
-- A stale fatal record from a former spawn cannot authorize a live kill.
M.PendingBodyFatal={Session={},Serial=m.HVM_SpawnSerial-1,At=now,Cutoff=125}
round.HandleDeath(m,b)
assert(m:Alive() and M.Status=="alive" and M.Stats.Deaths==0)
M.PendingBodyFatal=nil
-- The known current managed body may die while its hidden proxy is alive.
local session={deathCredit={attacker=b}}
round.NoteBodyFatal(m,session)
round.CompleteBodyTransfer(m,session)
assert(not m:Alive() and M.Stats.Deaths==1 and round.GetParticipant(b).Stats.Kills==1)
""")
print("PASS: fake alive/death events cannot consume life, real bleedout and managed transfer fallbacks remain authoritative")


for cause in ("ally","self","world","admin"):
    r=runtime()
    r.globals().cause=cause
    r.execute(r"""
local round=HVM.Round;local a,b,m,admin=make(1,1),make(2,1),make(3,2),make(4,3)
HVM.Progression={Record=function(rec,event,n,key)
    if event=="KillMonster" or event=="KillHuman" or event=="EnemyKill" or event=="Death" then error("invalid kill XP "..cause) end
end}
hook.Run("InitPostEntity");tick(100);tick(102);a:Commit();b:Commit();m:Commit();tick(102);tick(105)
die(a,cause=="ally" and b or cause=="self" and a or cause=="admin" and admin or game.GetWorld())
assert(round.GetParticipant(a).Status=="dead")
""")
print("PASS: role-specific XP kill keys with stable victim ID, no old duplicate or ally/self/world/admin reward")

# Actual damage, native death and stats hooks: grace hazards are independent
# of hunt/ranking, only verified native death settles lifetime statistics.
r=runtime()
r.execute(r"""
a,b,m,admin=make(1,1),make(2,1),make(3,2),make(4,3);admin.duty=true
HVM.AdminDuty.IsNonCombatant=function(p)return IsValid(p) and p.duty==true end
HVM.AdminDuty.IsRestricted=function(p)return IsValid(p) and p.restricted==true end
HVM.AdminDuty.HandleDeath=function()return false end
function isfunction(v)return type(v)=='function' end
function isstring(v)return type(v)=='string' end
function Vector(x,y,z)return {x=x,y=y,z=z} end
DMG_FALL=32;DMG_DROWN=16384;DMG_BULLET=2
local world=game.GetWorld()
function world:IsNPC()return false end;function world:IsNextBot()return false end
function world:GetOwner()return nil end;function world:GetClass()return 'worldspawn' end
for _,p in ipairs(players) do
 function p:IsNPC()return false end;function p:IsNextBot()return false end
 function p:GetOwner()return nil end
 function p:Name()return self:Nick()end
 function p:AddDeaths(n)self.lifetimeBase=(self.lifetimeBase or 0)+n end
 function p:AddFrags(n)self.frags=(self.frags or 0)+n end
end
body={HVM_BodyOwner=m};function body:IsPlayer()return false end;function body:IsNPC()return true end
function body:IsNextBot()return true end;function body:GetOwner()return m end
function body:GetCreator()return m end
m.HVM_BodySession={body=body,linked=true}
HVM.Round.Downed.HandleDamage=function()return false end
function HVM.Monsters.ResolvePlayer(ent)
 if not IsValid(ent) then return end
 if ent:IsPlayer() then return ent end
 if ent==body and not body.stale then return m end
end
HVM.Monsters.IsFriendlyFire=function()return false end
function hazard(owner)
 local ent={owner=owner}
 function ent:IsPlayer()return false end;function ent:IsNPC()return false end
 function ent:IsNextBot()return false end;function ent:GetOwner()return self.owner end
 return ent
end
mapProp=hazard(nil);ownedProp=hazard(b)
staleNPC=hazard(nil);staleNPC.HVM_BodyOwner=m
function make_damage(source,inflictor,kind)
 local d={amount=80,kind=kind,source=source,inflictor=inflictor}
 function d:GetAttacker()return self.source end;function d:GetInflictor()return self.inflictor end
 function d:GetDamageType()return self.kind end;function d:GetDamage()return self.amount end
 function d:SetDamage(v)self.amount=v end;function d:SetDamageForce(v)self.force=v end
 return d
end
GM={BaseClass={DoPlayerDeath=function(_,p,owner)assert(owner==world);p:AddDeaths(1)end,
 PlayerDeath=function(_,p,inflictor,owner)assert(owner==world and inflictor==world);p.notices=(p.notices or 0)+1 end,
 SendDeathNotice=function()end}}
HVM.Storage={ValidIdentity=function()return true end}
timer.Create=function()end;SysTime=CurTime
""")
for module in ("players/sv_damage.lua","players/sv_killcredit.lua","players/sv_stats.lua"):
    r.execute((ROOT.parent/module).read_text("utf-8-sig"))
r.execute(r"""
local round=HVM.Round
HVM.Stats.Add=function(p,key) p.lifeStats=p.lifeStats or {};p.lifeStats[key]=(p.lifeStats[key] or 0)+1 end
local hit=hook.events.EntityTakeDamage['HVM.Combat.MonsterFriendlyFire']
local world=game.GetWorld()
local function denied(p,source,inflictor,kind)
 local d=make_damage(source,inflictor,kind);assert(hit(p,d)==true and d.amount==0)
end
local function admitted(p,source,inflictor,kind)
 local d=make_damage(source,inflictor,kind);assert(hit(p,d)~=true and d.amount==80);return d
end
hook.Run('InitPostEntity');tick(100)
denied(a,world,world,DMG_FALL) -- training protection unchanged
tick(102)
denied(a,world,world,DMG_FALL) -- uncommitted setup
a:Commit();b:Commit();m:Commit();tick(102)
assert(round.GetPreparationStage(round.GetState())=='grace')
local A,M=round.GetParticipant(a),round.GetParticipant(m)
admitted(a,world,world,DMG_FALL)
admitted(a,a,a,DMG_DROWN)
admitted(a,mapProp,mapProp,DMG_BULLET)
denied(a,a,a,DMG_BULLET);denied(a,b,b,DMG_BULLET)
denied(a,m,m,DMG_BULLET);denied(a,body,body,DMG_BULLET)
denied(a,staleNPC,staleNPC,DMG_BULLET);denied(a,ownedProp,ownedProp,DMG_BULLET)
denied(m,world,world,DMG_FALL);denied(admin,world,world,DMG_FALL)
a.restricted=true;denied(a,world,world,DMG_FALL);a.restricted=false
assert(not round.CanCombat(a) and not round.CanCombat(m) and round.DirectAction(m,a))
local d=admitted(a,a,a,DMG_FALL)
-- Different/unadmitted damage and a fake live death cannot count.
assert(not round.ConfirmGraceEnvironmentalDeath(a,make_damage(m,m,DMG_BULLET)))
GM:PlayerDeath(a,a,a);assert(not a.lifeStats and not a.notices)
a.alive=false;a.health=0
GM:DoPlayerDeath(a,a,d)
assert(round.IsGraceEnvironmentalDeath(a) and a.lifetimeBase==1)
hook.Run('PlayerDeath',a,a,a)
GM:PlayerDeath(a,a,a)
assert(a.lifeStats.deaths==1 and not a.lifeStats.kills and a.notices==1 and not a.frags)
assert(A.Status=='withdrawn' and A.Stats.Deaths==0 and M.Stats.Kills==0)
assert(round.GetState().HumanScore==0 and round.GetState().MonsterScore==0)
hook.Run('PlayerDeath',a,a,a);GM:PlayerDeath(a,a,a)
assert(a.lifeStats.deaths==1 and a.notices==1)
-- A remaining committed human still takes active environmental damage.
tick(105);assert(round.GetState().Phase=='active')
admitted(b,world,world,DMG_FALL)
""")
print("PASS: real grace environment damage, typed self fall/drown, world props, locked PvP/monsters/restrictions, native lifetime death once without round kill/XP/score")
