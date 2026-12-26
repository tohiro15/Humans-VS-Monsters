"""Role history recovery through the real Storage and Stats cache, async driver mock."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

root=Path(__file__).resolve().parents[1]/"gamemode"
lua=LuaRuntime(unpack_returned_tuples=True)
lua.execute(r"""
now=0
function CurTime()return now end
SysTime=CurTime
function IsValid(p)return type(p)=='table' and not p.invalid end
HVM={Config={Storage={Backend='mock'},Rounds={},Progression={}},Round={},
 Constants={Team={HUMANS=1,MONSTERS=2}},Teams={GetMonsterSlotLimit=function(n)return math.max(0,math.floor(n/5+.5))end},
 Classes={},Events={},Log={Warn=function()end,Error=function(e)error(e)end}}
hooks={};timers={};events={}
hook={Add=function(event,id,f)hooks[event]=hooks[event] or {};hooks[event][id]=f end}
function hook.Run(event,...)for _,f in pairs(hooks[event] or {}) do f(...) end end
timer={Create=function(name,interval,_,f)timers[name]=f end}
function HVM.Events.Add(n,_,f)events[n]=f end
net={Receive=function()end};util={AddNetworkString=function()end}
concommand={Add=function()end}
players={};player={GetAll=function()return players end}
local E={}
function E:IsPlayer()return true end
function E:IsBot()return self.bot==true end
function E:SteamID64()return self.id end
function E:UserID()return self.uid end
function make(n,bot,id)
 local p=setmetatable({id=id or ('765611980000000'..string.format('%02d',n)),uid=n,bot=bot},{__index=E})
 players[#players+1]=p;return p
end
db={};loads={};writes={};autoWrite=true
driver={}
function driver.Init(done)done(true)end
function driver.Load(id,done)loads[#loads+1]={id=id,done=done}end
function commitWrite(w)
 local row=db[w.id] or {};db[w.id]=row
 for field,value in pairs(w.delta) do row[field]=HVM.Storage.Combine(field,row[field],value) end
 w.done(true)
end
function driver.AddDelta(id,delta,done)
 local w={id=id,delta=delta,done=done}
 writes[#writes+1]=w
 if autoWrite then commitWrite(w) end
end
""")
lua.execute((root/"storage/sv_storage.lua").read_text("utf-8-sig"))
lua.execute("HVM.Storage.RegisterDriver('mock',driver)")
lua.execute((root/"players/sv_stats.lua").read_text("utf-8-sig"))
roles_source=(root/"rounds/sv_round_roles.lua").read_text("utf-8-sig")
lua.execute(roles_source)
lua.execute(r"""
events.CoreInitialized()
local roles,stats=HVM.Round.Roles,HVM.Stats
p=make(1)
db[p.id]={role_opportunities=20,role_wait_reset_total=13,role_monster_hunts=4}
hook.Run('PlayerInitialSpawn',p)
rec=roles.Get(p);assert(#loads==1 and not rec.Ready and stats.Records[p.id].NeedRoleBaseline)
loads[1].done(false,'temporary outage')
now=5.1
assert(roles.Get(p)==rec and rec.Ready and not rec.PersistenceReady)
local human={Team=1,Status='alive'}
roles.Commit({[p]=human});roles.Commit({[p]=human})
roles.Commit({[p]={Team=2,Status='alive'}})
roles.Commit({[p]={Team=1,Status='alive',RefusedMonster=true}})
roles.Commit({[p]={Team=1,Status='alive'}})
assert(rec.Pending.Opp==4 and rec.Pending.Reset==3 and rec.Pending.Hunts==1 and rec.Pending.Wait==1 and rec.Pending.FirstMonster)
assert(rec.Wait==1 and rec.Hunts==1 and not stats.Records[p.id].Pending.role_opportunities)
roles.Reset();assert(roles.History[p.id]==rec and rec.Pending.Opp==4)
hook.Run('PlayerDisconnected',p);p.invalid=true
stats.FlushAll()
assert(db[p.id].role_opportunities==20 and stats.Records[p.id].NeedRoleBaseline)
now=36;timers['HVM.Stats.Prefetch']()
assert(#loads==2 and loads[2].id==p.id)
loads[1].done(true,{role_opportunities=999,role_monster_hunts=999})
assert(not stats.Cached(p.id))
loads[2].done(true,db[p.id])
timers['HVM.Round.RoleHistory.Reconcile']()
local snap=stats.Cached(p.id)
assert(rec.PersistenceReady and not rec.Pending and not stats.Records[p.id].NeedRoleBaseline)
assert(rec.Wait==1 and rec.Hunts==5)
assert(snap.role_opportunities==24 and snap.role_wait_reset_total==23 and snap.role_monster_hunts==5)
-- Cache sees the same deltas when they move to the async in-flight batch.
autoWrite=false
stats.Flush(p.id,stats.Records[p.id]);local inflight=writes[#writes]
snap=stats.Cached(p.id)
assert(snap.role_opportunities==24 and snap.role_wait_reset_total==23)
reconnected=make(1);hook.Run('PlayerInitialSpawn',reconnected)
assert(roles.Get(reconnected)==rec and #loads==2)
roles.Commit({[reconnected]={Team=1,Status='alive'}})
assert(stats.Cached(p.id).role_opportunities==25 and rec.Wait==2)
commitWrite(inflight);autoWrite=true;stats.Flush(p.id,stats.Records[p.id])
assert(db[p.id].role_opportunities==25 and db[p.id].role_wait_reset_total==23 and db[p.id].role_monster_hunts==5)
-- Rejected handoff is retried by field only, never replays accepted starts.
local original=stats.AddByID
stats.AddByID=function(id,field,amount)
 if field=='role_monster_hunts' then return false end
 return original(id,field,amount)
end
roles.Commit({[reconnected]={Team=2,Status='alive'}})
assert(rec.Outbox.role_monster_hunts==1 and stats.Cached(p.id).role_opportunities==26)
stats.AddByID=original
timers['HVM.Round.RoleHistory.Reconcile']()
assert(not next(rec.Outbox) and stats.Cached(p.id).role_opportunities==26 and stats.Cached(p.id).role_monster_hunts==6)
-- Second player has only human/refused starts; preserve historical wait.
q=make(2);db[q.id]={role_opportunities=10,role_wait_reset_total=5,role_monster_hunts=2}
hook.Run('PlayerInitialSpawn',q)
local qrec=roles.Get(q);local firstLoad=loads[#loads]
now=42;assert(roles.Get(q).Ready)
roles.Commit({[q]={Team=1,Status='alive'}})
roles.Commit({[q]={Team=1,Status='alive',RefusedMonster=true}})
now=47;timers['HVM.Stats.Prefetch']()
firstLoad.done(true,{role_opportunities=999}) -- invalid expired token
assert(not stats.Cached(q.id))
now=58;timers['HVM.Stats.Prefetch']()
local retry=loads[#loads];assert(retry~=firstLoad and retry.id==q.id)
retry.done(true,db[q.id])
assert(roles.Get(q)==qrec and qrec.Wait==6 and qrec.Hunts==2)
local actual=stats.Cached(q.id)
assert(actual.role_opportunities==12 and actual.role_wait_reset_total==6 and actual.role_monster_hunts==2)
-- Bots/non-authenticated session IDs never schedule persistence or SQL.
local old=#loads;local bot=make(3,true);local guest=make(4,false,'00000000000000000')
roles.Commit({[bot]={Team=2,Status='alive'},[guest]={Team=1,Status='alive'}})
assert(roles.Get(bot).Hunts==1 and roles.Get(guest).Wait==1)
assert(#loads==old and not stats.Records[bot.id] and not stats.Records[guest.id])
local random=math.random
math.random=function()error('forecast must be pure')end
roles.ComputeProbabilities({q,reconnected},1)
math.random=random
assert(#loads==old)
""")
# Re-executing the role module must not re-adopt an already frozen baseline.
lua.execute(roles_source)
lua.execute(r"""
local roles=HVM.Round.Roles
assert(roles.Get(reconnected)==rec and rec.Hunts==6 and rec.Wait==0)
assert(HVM.Stats.Cached(p.id).role_opportunities==26 and HVM.Stats.Cached(p.id).role_monster_hunts==6)
""")
print("PASS: failed, expired and late async baseline, exact human/monster/refused starts, disconnection, replay, pending/in-flight, partial handoff and reload")
