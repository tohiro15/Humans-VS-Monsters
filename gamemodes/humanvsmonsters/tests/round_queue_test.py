"""Deterministic server queue tests using real queue and slot policy; no live game effects."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
SERVER=true; CLIENT=false; now=100; phase="idle"; driving=true
function CurTime() return now end
function IsValid(p) return type(p)=="table" and p.valid~=false end
local function nop() end
local hooks,events={},{}
hook={Add=function(e,id,f) hooks[e]=f end}
timer={Create=nop}
util={AddNetworkString=nop}
local receivers={}
net={Receive=function(n,f) receivers[n]=f end,Start=nop,WriteBool=nop,WriteUInt=nop,WriteString=nop,Send=nop}
local sides={[1]={ID=1},[2]={ID=2},[3]={ID=3,IsAdministrative=true}}
local classes={human={ID="human",Team=1},medic={ID="medic",Team=1},monster={ID="monster",Team=2},monster2={ID="monster2",Team=2}}
local roster={}
player={GetAll=function()local copy={} for i,p in ipairs(roster) do copy[i]=p end return copy end}
HVM={Constants={Team={HUMANS=1,MONSTERS=2}},Config={Teams={Humans={ID=1},Monsters={ID=2}},MonsterSlots={Initial=1,PlayersPerMonster=3},Rounds={SpawnTimeout=2}},
Round={IsDriving=function()return driving end,GetState=function()return {Phase=phase} end,CanChoose=function(p)return (phase=="idle" or phase=="warmup") and p:Team()~=3 end},
Teams={GetConfig=function(id)return sides[id] end,IsAdministrativeTeam=function(id)return id==3 end},
Classes={Get=function(id)return classes[id] end,IsAvailable=function(c)return c and not c.disabled end,
ValidateLoadout=function(c,choices) if #choices>0 and choices[1]~="ability" then return nil end return choices end,
Default=function(t)return classes[t==1 and "human" or "monster"] end,WriteManifest=nop},
AdminDuty={IsNonCombatant=function(p)return p.duty==true end},Events={Add=function(e,id,f) events[e]=f end},
Log={Warn=nop}}
local function make(id,side,bot)
 local p={uid=id,side=side,bot=bot==true,HVM_HasChosenTeam=true,HVM_ClassID=side==1 and "human" or "monster",HVM_AbilityLoadout={},HVM_ActiveAbilities={}}
 function p:UserID()return self.uid end
 function p:IsPlayer()return true end
 function p:IsBot()return self.bot end
 function p:Team()return self.side end
 function p:ChatPrint()end
 roster[#roster+1]=p;return p
end
function reset()
 roster={};phase="idle";driving=true;now=100
 for k in pairs(HVM.Round.Queue._State) do HVM.Round.Queue._State[k]=nil end
 local s=HVM.Round.Queue._State
 s.intents={};s.viewers={};s.status={};s.cooldown={};s.played={};s.humanRoles={};s.seq=0
 h1=make(1,1);h2=make(2,1);h3=make(3,1);m=make(4,2)
end
function disconnect(p)
 p.valid=false
 for i,v in ipairs(roster) do if v==p then table.remove(roster,i);break end end
 hooks.PlayerDisconnected(p)
end
function HVM.Teams.ApplyQueuedSelection(p,t,c,l,ticket)
 assert(HVM.Teams.CanJoin(p,t));p.HVM_PendingSelection={queueTicket=ticket}
 return true
end
function settle(p,ok)
 local pending=assert(p.HVM_PendingSelection)
 p.HVM_PendingSelection=nil
 local ticket=pending.queueTicket
 if ok then
  local old=p.side;p.side=ticket.desired.team;p.HVM_ClassID=ticket.desired.class
  p.HVM_AbilityLoadout=ticket.desired.loadout;p.HVM_ActiveAbilities=ticket.desired.loadout
  if old~=p.side then hooks.OnPlayerChangedTeam(p,old,p.side);events.PlayerJoinedTeam(p,p.side,old) end
 end
 HVM.Round.Queue.OnSelectionSettled(p,ticket,ok)
end
function HVM.Teams.FailPendingSelection(p,pending) assert(p.HVM_PendingSelection==pending);settle(p,false);return true end
''')
for path in ("teams/sv_rules.lua", "rounds/sv_round_queue.lua"):
    lua.execute((ROOT/path).read_text(encoding="utf-8-sig"))
lua.execute(r'''
local q=HVM.Round.Queue
reset()
assert(q.SetIntent(h1,2,"monster",{}));assert(q.SetIntent(h2,2,"monster2",{}))
assert(q.GetState(h1).Position==1 and q.GetState(h2).Position==2)
assert(q.SetIntent(h1,2,"monster2",{"ability"}) and q.GetState(h1).Position==1)
assert(q.HasWaitingMonster() and HVM.Teams.ChooseBotTeam()==1)
phase="active";assert(not q.ApplyBoundary(0,true));assert(m:Team()==2)
assert(q.SetIntent(h3,1,"medic",{}));assert(h3.HVM_ClassID=="human")
phase="finished";assert(not q.ApplyBoundary(0,true))
phase="idle"
-- First boundary: ordinary class change, but no forced rotation before a played round.
assert(q.ApplyBoundary(0,false));assert(h3.HVM_PendingSelection)
assert(q.ApplyBoundary(0,false)) -- still waiting exact deferred transaction
settle(h3,true)
assert(h3.HVM_ClassID=="medic");assert(not q.ApplyBoundary(0,false))
-- Completed hunt opens exactly one rotation for the FIFO waiter.
assert(q.ApplyBoundary(1,true));assert(m.HVM_PendingSelection);settle(m,true)
assert(m:Team()==1);assert(q.ApplyBoundary(1,true));assert(h1.HVM_PendingSelection)
settle(h1,true)
assert(h1:Team()==2 and h1.HVM_ClassID=="monster2")
assert(q.GetState(h1).Position==0 and q.GetState(h2).Position==1)
assert(not q.ApplyBoundary(1,true)) -- cannot evict this boundary's new monster
assert(q.ApplyBoundary(2,true));assert(h1.HVM_PendingSelection);settle(h1,true)
assert(q.ApplyBoundary(2,true));assert(h2.HVM_PendingSelection);settle(h2,true)
assert(h2:Team()==2 and h1:Team()==1 and not q.ApplyBoundary(2,true))
-- A failed incoming monster cannot erase the last monster forever.
reset()
assert(q.SetIntent(h1,2,"monster",{}));assert(q.ApplyBoundary(1,true));settle(m,true)
assert(q.ApplyBoundary(1,true));settle(h1,false)
assert(not q.HasWaitingMonster()) -- failed reservations cannot block native picker
assert(q.CancelIntent(h1) and q.SetIntent(h1,2,"monster",{}))
assert(not q.HasWaitingMonster()) -- cancel/rejoin cannot resurrect current-boundary reservation
assert(q.ApplyBoundary(1,true));assert(m.HVM_PendingSelection);settle(m,true)
assert(m:Team()==2 and h1:Team()==1 and not q.ApplyBoundary(1,true))
assert(q.GetState(h1).Position==1)
-- Cancellation loses position, re-request goes to tail; disconnect and duty purge.
reset()
assert(q.SetIntent(h1,2,"monster",{}));assert(q.SetIntent(h2,2,"monster",{}))
assert(q.CancelIntent(h1));assert(q.SetIntent(h1,2,"monster",{}))
assert(q.GetState(h2).Position==1 and q.GetState(h1).Position==2)
disconnect(h2);assert(q.GetState(h1).Position==1)
h1.duty=true;q.Broadcast();assert(not q.HasWaitingMonster() and q.GetState(h1).Position==0)
assert(not q.SetIntent(h1,2,"monster",{}))
-- Explicit human request frees the slot before forced eviction.
reset();assert(q.SetIntent(h1,2,"monster",{}));assert(q.SetIntent(m,1,"medic",{}))
assert(q.ApplyBoundary(1,true));assert(m.HVM_PendingSelection);settle(m,true)
assert(m.HVM_ClassID=="medic");assert(q.ApplyBoundary(1,true));settle(h1,true)
assert(h1:Team()==2 and not q.ApplyBoundary(1,true))
-- Failure/timeout does not retry in a loop; next boundary retries.
reset();assert(q.SetIntent(h1,1,"medic",{}));assert(q.ApplyBoundary(1,false))
now=now+3;assert(not q.ApplyBoundary(1,false));assert(not q.IsApplying())
assert(q.GetState(h1).ClassID=="medic")
assert(q.ApplyBoundary(2,false));settle(h1,true);assert(h1.HVM_ClassID=="medic")
assert(not q.ApplyBoundary(2,false));assert(q.GetState(h1).ClassID=="")
-- Changing to map vote prohibits new/edit/cancel operations server-side.
reset()
assert(q.SetIntent(h1,2,"monster",{}));phase="mapvote"
assert(not q.Open(h1) and not q.SetIntent(h1,1,"medic",{}) and not q.CancelIntent(h1))
assert(q.GetState(h1).ClassID=="monster")
-- Disable during an exact deferred transaction must unwind the pending role.
reset();assert(q.SetIntent(h1,1,"medic",{}));assert(q.ApplyBoundary(1,false))
assert(h1.HVM_PendingSelection);driving=false
assert(not q.ApplyBoundary(1,false) and not q.IsApplying())
assert(not h1.HVM_PendingSelection and h1.HVM_ClassID=="human")
assert(q.GetState(h1).ClassID=="" and q.GetState(h1).Status=="")
-- Invalid class/loadout and disable cannot reserve a slot or move players.
reset();assert(not q.SetIntent(h1,1,"monster",{}));assert(not q.SetIntent(h1,2,"monster",{"invalid"}))
assert(q.SetIntent(h1,2,"monster",{}));driving=false;assert(not q.ApplyBoundary(1,true))
assert(not q.HasWaitingMonster() and q.GetState(h1).ClassID=="")
''')
print("PASS: real queue FIFO, class changes only at boundary, reservation, rotation, cancel/duty/disconnect, timeout/retry and disabled cleanup")
