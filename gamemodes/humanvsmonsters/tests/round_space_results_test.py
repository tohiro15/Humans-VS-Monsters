"""Round spatial contract, private results, verified damage and native medkit delta."""
from pathlib import Path
import re
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
lua = LuaRuntime(unpack_returned_tuples=True)
lua.globals().py_utf8_len=len
lua.globals().py_utf8_sub=lambda text, start, end:text[int(start)-1:int(end)]
lua.execute(r'''
now=100
function CurTime() return now end
function IsValid(p) return type(p)=="table" and p.valid~=false end
function math.Clamp(n,a,b) return math.max(a,math.min(b,n)) end
utf8={len=function(s)return py_utf8_len(s) end,sub=function(s,a,b)return py_utf8_sub(s,a,b)end}
MOVETYPE_NONE=0 MOVETYPE_WALK=2 MOVETYPE_STEP=3
local vec={}
vec.__index=vec
function Vector(x,y,z) return setmetatable({x=x,y=y,z=z},vec) end
function vec:DistToSqr(v) return (self.x-v.x)^2+(self.y-v.y)^2+(self.z-v.z)^2 end
function vec.__unm(v) return Vector(-v.x,-v.y,-v.z) end
function vec.__add(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
function isvector(v) return getmetatable(v)==vec end
function Angle(x,y,z)return {angle=true,x=x,y=y,z=z} end
function isangle(v)return type(v)=="table" and v.angle==true end
local mt={}
mt.__index=mt
function make_player(id,team,x)
 return setmetatable({player=true,id=id,team=team,pos=Vector(x,0,0),vel=Vector(9,8,7),
  move=MOVETYPE_WALK,nw={},alive=true,serial=1,HVM_SpawnSerial=1,health=100,
  mins=Vector(-16,-16,0),maxs=Vector(16,16,72),weapons={}},mt)
end
function make_npc(id,x)
 local ent=make_player(id,2,x);ent.player=false;ent.move=MOVETYPE_STEP
 ent.mins=Vector(-48,-48,0);ent.maxs=Vector(48,48,140)
 ent.loco={vel=Vector(10,9,8),SetVelocity=function(s,v)s.vel=v end,ClearStuck=function(s)s.cleared=true end}
 return ent
end
function mt:IsPlayer()return self.player end
function mt:Alive()return self.alive end
function mt:Team()return self.team end
function mt:UserID()return self.id end
function mt:Nick()return self.name or ("Player "..self.id)end
function mt:IsBot()return self.bot==true end
function mt:SteamID64()return "76561197960265"..string.format("%03d",self.id)end
function mt:GetPos()return self.pos end
function mt:SetPos(v) self.pos=v;self.moves=(self.moves or 0)+1 end
function mt:EyeAngles()return self.angle or Angle(0,0,0)end
function mt:SetEyeAngles(v)self.angle=v end
function mt:SetAngles(v)self.angle=v end
function mt:GetVelocity()return self.vel end
function mt:SetVelocity(v)self.vel=self.vel+v end
function mt:SetLocalVelocity(v)self.vel=v end
function mt:GetMoveType()return self.move end
function mt:SetMoveType(v)self.move=v end
function mt:GetCollisionBounds()return self.mins,self.maxs end
function mt:GetHull()return self.mins,self.maxs end
function mt:InVehicle()return self.vehicle==true end
function mt:ExitVehicle()self.vehicle=false end
function mt:GetNW2Bool(k,d)if self.nw[k]==nil then return d end return self.nw[k] end
function mt:SetNW2Bool(k,v)self.nw[k]=v end
function mt:Health()return self.health end
function mt:SetHealth(v)self.health=v end
function mt:GetMaxHealth()return 100 end
function mt:GetWeapons()return self.weapons end
humans,monsters,all,records={},{},{},{}
function roster(...) all={...} end
player={GetAll=function()return all end}
warnings={}
game={GetMap=function()return "test" end}
util={IsInWorld=function(p)return isvector(p) and math.abs(p.x)<10000 end,AddNetworkString=function()end}
blocked={};farOffset={}
local function same(a,b) return a.x==b.x and a.y==b.y and a.z==b.z end
checks={}
HVM={
 Config={Rounds={SpawnSearchRadius=100,Points={Kill=100,Damage=.3,Healing=.5,Revive=60,Repair=.2,SurvivalSecond=.2}}},
 Constants={Team={HUMANS=1,MONSTERS=2}},
 Round={Phase={FINISHED="finished"}},
 Monsters={},
 Spawns={GetConfiguredPoints=function(team)return team=="humans" and humans or monsters end},
 Log={Warn=function(s)warnings[#warnings+1]=s end},
 Teams={IsAdministrativeTeam=function(t)return t==3 end},
 AdminDuty={IsNonCombatant=function(p)return p.duty==true end}
}
r=HVM.Round
function r.GetParticipant(p)return records[p] end
function point(x)return {Pos=Vector(x,0,0),Ang=Angle(0,x,0)}end
function HVM.Monsters.AdminPhysical(p)
 if p.invalidBody then return nil end
 return p.body or p
end
function HVM.Monsters.HasRoom(ent,ply,pos,mins,maxs)
 assert(same(mins,ent.mins) and same(maxs,ent.maxs),"wrong collision hull")
 checks[#checks+1]={ent=ent,ply=ply,x=pos.x}
 return not blocked[pos.x]
end
function HVM.Monsters.FindSpawn(ent,ply,mins,maxs,pos)
 assert(same(mins,ent.mins) and same(maxs,ent.maxs),"wrong FindSpawn hull")
 if blocked[pos.x] then return end
 if farOffset[pos.x] then return Vector(pos.x+farOffset[pos.x],0,0) end
 return pos
end
function reset_world()
 r.Space.Clear();humans,monsters,all,records={},{},{},{};warnings={};checks={};blocked={};farOffset={}
 r.Space.WarnReset()
end
function state(p,status,side,round)
 local rec={Ply=p,UserID=p:UserID(),Team=side or p:Team(),Status=status or "alive",Round=round or 1,
 Stats={Kills=0,Deaths=0,Damage=0,Healing=0,Revives=0,Repairs=0,Survival=0}}
 records[p]=rec
 return rec
end
''')
def load(path):
    lua.execute((ROOT/path).read_text("utf-8-sig"), name=path)
load("rounds/sh_round_state.lua")
load("rounds/sv_round_space.lua")
lua.execute(r'''
local sp=r.Space
-- The actual NPC collision hull, not the player proxy, is used throughout.
local h=make_player(10,1,0);state(h)
local p=make_player(11,2,20);local rec=state(p)
local npc=make_npc(100,30);p.body=npc
roster(h,p)
assert(sp.Prepare(p,rec,{Den={point(100),point(200)}}))
assert(rec.InDen and npc.pos.x==200 and p.pos.x==20)
assert(npc.move==MOVETYPE_NONE and npc.loco.vel:DistToSqr(Vector(0,0,0))==0)
assert(p.nw["HVM.Round.HuntLocked"] and not p.nw["HVM.Round.Blackout"])
npc.pos=Vector(205,0,0);npc.move=MOVETYPE_STEP;npc.loco.vel=Vector(80,0,0)
sp.Tick()
assert(npc.pos.x==200 and npc.move==MOVETYPE_NONE and npc.loco.vel.x==0)
-- Occupied/too-distant candidate is rejected; choose farthest currently safe.
blocked[900]=true;farOffset[800]=300
assert(sp.Release(p,rec,{MonsterExits={point(350),point(600),point(800),point(900)}}))
assert(npc.pos.x==600 and npc.move==MOVETYPE_STEP)
assert(not sp.GetHold(p) and not p.nw["HVM.Round.HuntLocked"] and not p.nw["HVM.Round.Blackout"])
-- Vanilla player uses its own hull and cancels velocity.
reset_world();h=make_player(20,1,0);state(h)
p=make_player(21,2,65);rec=state(p);roster(h,p)
monsters={point(120),point(300)}
assert(sp.Prepare(p,rec,{}))
assert(not rec.InDen and p.pos.x==300 and p.nw["HVM.Round.Blackout"])
assert(p.vel:DistToSqr(Vector(0,0,0))==0 and p.move==MOVETYPE_NONE)
assert(#warnings==1)
assert(sp.Release(p,rec,{}))
assert(p.move==MOVETYPE_WALK and not p.nw["HVM.Round.Blackout"])
-- A malformed or out-of-world den goes to ordinary safe spawns.
assert(sp.Prepare(p,rec,{Den={point(30000),{Pos="bad"}}}))
assert(not rec.InDen and p.nw["HVM.Round.Blackout"])
assert(#warnings==2) -- exit warning and den warning once each in same round
sp.Clear()
-- No arbitrary placement when all authored/current candidates fail.
reset_world();p=make_player(30,2,20);rec=state(p);roster(p)
blocked[20]=true;blocked[50]=true;monsters={point(50)}
local before=p.moves
assert(not sp.Prepare(p,rec,{Den={point(50)}}) and not sp.GetHold(p) and p.moves==before)
-- Human base spawn fallback and exact human hull; no proxy or arbitrary pos.
h=make_player(31,1,20);state(h);roster(h)
h.HVM_RoundBaseSpawn=point(40);humans={point(60)}
blocked[40]=true
assert(sp.EnsureHuman(h) and h.pos.x==60)
h.body=make_npc(101,65);assert(not sp.EnsureHuman(h))
h.body=nil;blocked[60]=true
assert(not sp.EnsureHuman(h) and h.pos.x==60)
-- Replacement body does not receive stale movement restoration.
reset_world();p=make_player(40,2,20);rec=state(p);roster(p)
npc=make_npc(102,20);p.body=npc
assert(sp.Lock(p,true));local replacement=make_npc(103,21);replacement.move=MOVETYPE_NONE;p.body=replacement
sp.Tick()
assert(not sp.GetHold(p) and replacement.move==MOVETYPE_NONE and not p.nw["HVM.Round.Blackout"])
-- Same player entity but new spawn serial may intentionally be frozen.
reset_world();p=make_player(41,2,20);rec=state(p);roster(p)
assert(sp.Lock(p,true));p.HVM_SpawnSerial=2;p.move=MOVETYPE_NONE
sp.Tick()
assert(not sp.GetHold(p) and p.move==MOVETYPE_NONE,"stale hold must not mutate new life")
-- Missing outside exit + blocked ordinary spawn must not unlock within den.
reset_world();p=make_player(42,2,20);rec=state(p);roster(p)
assert(sp.Prepare(p,rec,{Den=point(500)}));assert(rec.InDen)
blocked[20]=true;monsters={point(80)};blocked[80]=true;blocked[600]=true
assert(not sp.Release(p,rec,{MonsterExits={point(600)}}),"den is not an outside spawn")
assert(sp.GetHold(p) and p.pos.x==500 and p.move==MOVETYPE_NONE)
sp.Clear()
''')
# Current role lottery: actual hull and risk zone use only advertised points.
lua.execute(r'''
local sp=r.Space
reset_world();r.Roles={}
local h=make_player(80,1,0);state(h)
local p=make_player(81,2,20);local rec=state(p)
local npc=make_npc(180,20);p.body=npc;roster(h,p)
local primary,reserve=point(100),point(600);reserve.Reserve=true
sp.Markers={primary,reserve}
assert(sp.SpawnOutside(p,rec,{}) and npc.pos.x==100)
blocked[100]=true;assert(sp.SpawnOutside(p,rec,{}) and npc.pos.x==600)
blocked[600]=true;assert(not sp.SpawnOutside(p,rec,{}) and npc.pos.x==600)
blocked[600]=nil;h.pos=Vector(605,0,0)
sp.RecordRisk(p,records);assert(records[h].Risk)
records[h].Risk=nil
local radius=r.MetersToUnits(20)
assert(math.abs(r.UnitsToMeters(radius)-20)<1e-8)
h.pos=Vector(npc.pos.x+radius-.01,0,0);sp.RecordRisk(p,records);assert(records[h].Risk)
records[h].Risk=nil;h.pos=Vector(npc.pos.x+radius+.01,0,0)
sp.RecordRisk(p,records);assert(not records[h].Risk)
h.pos=Vector(605,0,0);p.bot=true
sp.RecordRisk(p,records);assert(not records[h].Risk)
r.Roles=nil;sp.Markers=nil
''')
print("PASS: advertised primary/reserve hull checks, actual proximity and no bot risk farming")
lua.execute(r"""
local sp=r.Space
reset_world();r.Roles={}
local h=make_player(80,1,0);state(h)
local p=make_player(81,2,20);local rec=state(p)
local npc=make_npc(180,20);p.body=npc;roster(h,p)
local native={point(0),point(100),point(200),point(900)}
HVM.Spawns.GetMonsterPoints=function()return native,false end
local plan=sp.PlanSpawns({},1)
assert(#plan.MonsterPoints==2 and plan.MonsterPoints[1].Pos.x==900 and not plan.Shared)
h.pos=Vector(900,0,0)
assert(sp.EnsureHuman(h) and h.pos.x~=900 and h.pos.x~=200)
blocked[900]=true
assert(sp.SpawnOutside(p,rec,{}) and npc.pos.x==200)
blocked[200]=true;assert(not sp.SpawnOutside(p,rec,{}))
reset_world();h=make_player(80,1,0);state(h);roster(h)
native={point(0)}
plan=sp.PlanSpawns({},1)
assert(plan.Shared and #plan.MonsterPoints==1 and #plan.HumanPoints==1 and sp.EnsureHuman(h))
reset_world();h=make_player(80,1,0);state(h);p=make_player(81,2,20);rec=state(p);p.body=npc;roster(h,p)
humans={point(0)}
local authored=point(100);local reserve=point(900);reserve.Reserve=true
native={authored,reserve}
HVM.Spawns.GetMonsterPoints=function()return native,true end
plan=sp.PlanSpawns({},1)
assert(#plan.MonsterPoints==2 and plan.MonsterPoints[1].Pos.x==100 and plan.MonsterPoints[2].Reserve)
assert(sp.SpawnOutside(p,rec,{}) and npc.pos.x==100)
blocked[100]=true;assert(sp.SpawnOutside(p,rec,{}) and npc.pos.x==900)
r.Roles=nil;sp.Clear();sp.Markers=nil
""")
print("PASS: distinct native human/monster spawn plan and ranked safe fallback, single native explicitly shared, authored primary before reserve")

# Results: capture the actual wire with typed checks and unicast target.
lua.execute(r'''
sent={};sentNames={};packet=nil;receivers={}
local function write(t,v,bits)packet[#packet+1]={t=t,v=v,bits=bits}end
net={
 Start=function(name)assert(name=="HVM.Round.ResultsV5" or name=="HVM.Round.MatchResultsV5");packet={};packetName=name end,
 WriteString=function(v)write("s",v)end,
 WriteBool=function(v)write("b",v)end,
 WriteUInt=function(v,bits)
  assert(type(v)=="number" and v>=0 and v<=2^bits-1 and v==math.floor(v))
  write("u",v,bits)
 end,
 WriteFloat=function(v)write("f",v)end,
 Send=function(p)sent[p]=packet;sentNames[p]=packetName end,
 Receive=function(name,fn)assert(name=="HVM.Round.Results" or name=="HVM.Round.ResultsV2" or name=="HVM.Round.MatchResultsV3" or name=="HVM.Round.ResultsV4" or name=="HVM.Round.MatchResultsV4" or name=="HVM.Round.ResultsV5" or name=="HVM.Round.MatchResultsV5");receivers[name]=fn end,
}
local index=0
local function read(t,bits)
 index=index+1;local e=packet[index];assert(e and e.t==t and e.bits==bits)
 return e.v
end
net.ReadString=function()return read("s")end
net.ReadBool=function()return read("b")end
net.ReadUInt=function(b)return read("u",b)end
net.ReadFloat=function()return read("f")end
function deliver(p)packet=sent[p];index=0;receivers[sentNames[p]]();assert(index==#packet)end
function deliver_legacy(p,v2)
 local v5=sent[p];packet={}
 -- Drop the V5 role and r1's five-field XP receipt; V1 also omits awards.
 for i=1,#v5-6-(v2 and 0 or 26) do packet[i]=v5[i] end
 index=0;receivers[v2 and "HVM.Round.ResultsV2" or "HVM.Round.Results"]();assert(index==#packet)
end
function deliver_v4(p,final)
 local v5=sent[p];packet={}
 for i=1,#v5-1 do packet[i]=v5[i] end
 index=0;receivers[final and "HVM.Round.MatchResultsV4" or "HVM.Round.ResultsV4"]();assert(index==#packet)
end
''')
load("rounds/sv_round_results.lua")
lua.execute(r'''
r1=make_player(51,1,0);r1.name="Человек первый"
r2=make_player(52,1,0);r2.name="Человек второй"
r3=make_player(53,1,0);r3.name="Человек третий"
r4=make_player(54,1,0);r4.name="Человек четвертый"
m1=make_player(61,2,0);m1.name="Монстр лучший"
m2=make_player(62,2,0);m2.name="Монстр второй";m2.bot=true
m3=make_player(63,2,0);m3.name="Монстр третий"
m4=make_player(64,2,0);m4.name="Монстр четвертый"
duty=make_player(71,3,0);duty.duty=true
withdrawn=make_player(72,1,0)
late=make_player(73,1,0)
wrongRound=make_player(74,1,0)
stale=make_player(75,1,0)
ordinaryAdmin=make_player(76,1,0);ordinaryAdmin.admin=true
for _,p in ipairs({r1,r2,r3,r4,m1,m2,m3,m4,duty,withdrawn,wrongRound,stale,ordinaryAdmin}) do state(p) end
records[withdrawn].Status="withdrawn";records[wrongRound].Round=0;records[stale].UserID=999
records[r1].Stats.Survival=100;records[r1].Stats.Healing=10;records[r1].Stats.Revives=1
records[r1].XPAward=90;records[r1].XPLevelBefore=1;records[r1].XPLevelAfter=3
records[r2].XPAward=17 -- baseline unknown, no level claim
records[r2].Stats.Survival=200;records[r2].Stats.Kills=1
records[r3].Stats.Survival=50;records[r3].Stats.Damage=100;records[r4].Stats.Survival=10
records[ordinaryAdmin].Stats.Survival=1
records[m1].Stats.Kills=4;records[m1].Stats.Damage=100
records[m2].Stats.Kills=2;records[m3].Stats.Kills=1;records[m4].Stats.Kills=0
snapshot={Phase="active",Round=1,EndsAt=200,HumanScore=2,MonsterScore=4}
assert(not r.Results.Publish(records,snapshot,"monsters") and next(sent)==nil)
-- A switched live team is intentionally inconsistent with the roster role.
m2.team=1
snapshot.Phase="finished";assert(r.Results.Publish(records,snapshot,"monsters"))
for _,p in ipairs({r1,r2,r3,r4,m1,m2,m3,m4,ordinaryAdmin}) do assert(sent[p]) end
for _,p in ipairs({duty,withdrawn,late,wrongRound,stale}) do assert(not sent[p]) end
localP=r1
function LocalPlayer()return localP end
function r.GetState()return snapshot end
localP.nw["HVM.Round.Participant"]=true
serverPublish=r.Results.Publish
r.Results={}
''')
load("rounds/cl_round_results_state.lua")
lua.execute(r'''
-- Payload can arrive before public phase, but private values are never shown
-- to late or administrative clients.
snapshot.Phase="active";deliver(r1)
assert(r.Results.GetState()==nil)
snapshot.Phase="finished"
local s=r.Results.GetState()
assert(s.Round==1 and s.Winner=="monsters" and s.HumanScore==2 and s.MonsterScore==4)
assert(s.Personal.Healing==10 and s.Personal.Revives==1 and s.Personal.Points==85 and s.PersonalTeam=="humans")
assert(s.XP.Amount==90 and s.XP.LevelBefore==1 and s.XP.LevelAfter==3 and s.MatchXP==nil)
-- Unicast excludes r1's progression from other recipients, including bots.
localP=r2;r2.nw["HVM.Round.Participant"]=true;deliver(r2);local r2xp=r.Results.GetState().XP
assert(r2xp.Amount==17 and r2xp.LevelBefore==nil)
localP=m2;m2.nw["HVM.Round.Participant"]=true;deliver(m2)
assert(r.Results.GetState().XP==nil and r.Results.GetState().PersonalTeam=="monsters" and m2:Team()==1)
localP=r1;deliver(r1)
assert(s.MVP.Name==m1:Nick() and s.MVP.Points==430 and s.MVP.SteamID64==m1:SteamID64())
assert(#s.Top==6 and s.Top[1].Name==r2:Nick() and s.Top[2].Name==r1:Nick() and s.Top[3].Name==r3:Nick())
assert(s.Top[4].Name==m1:Nick() and s.Top[5].Name==m2:Nick() and s.Top[6].Name==m3:Nick())
assert(s.Top[5].SteamID64=="" and s.Top[6].SteamID64==m3:SteamID64())
assert(#s.Awards==5 and s.Awards[1].Kind=="survival" and s.Awards[1].Name==r2:Nick() and s.Awards[1].Value==200)
assert(s.Awards[2].Kind=="revives" and s.Awards[2].Name==r1:Nick() and s.Awards[2].Value==1)
assert(s.Awards[3].Kind=="damage" and s.Awards[3].Name==m1:Nick() and s.Awards[3].Value==100) -- tied stat, points decide
assert(s.Awards[4].Kind=="kills" and s.Awards[4].Name==m1:Nick() and s.Awards[4].Value==4)
assert(s.Awards[5].Kind=="healing" and s.Awards[5].Name==r1:Nick() and s.Awards[5].Value==10)
s.Personal.Healing=999;s.Top[1].Name="corrupted";s.MVP.Points=0;s.Awards[1].Value=0
local fresh=r.Results.GetState()
assert(fresh.Personal.Healing==10 and fresh.Top[1].Name==r2:Nick() and fresh.MVP.Points==430 and fresh.Awards[1].Value==200)
-- A V1 server can still send the original result, with no fabricated awards.
deliver_legacy(r1)
assert(#r.Results.GetState().Awards==0 and r.Results.GetState().XP==nil)
deliver_legacy(r1,true);assert(#r.Results.GetState().Awards==5 and r.Results.GetState().XP==nil)
deliver_v4(r1);assert(r.Results.GetState().XP.Amount==90 and r.Results.GetState().PersonalTeam==nil)
deliver(r1);assert(not r.Results.GetState().MatchFinal and r.Results.GetState().PersonalTeam=="humans")
records[r1].MatchXPAward=30;records[r1].MatchXPLevelBefore=3;records[r1].MatchXPLevelAfter=4
assert(serverPublish(records,snapshot,"monsters",true));deliver(r1)
local final=r.Results.GetState()
assert(final.MatchFinal and final.HumanScore==2 and final.MonsterScore==4 and #final.Awards>0 and final.PersonalTeam=="humans")
deliver_v4(r1,true);assert(r.Results.GetState().MatchXP.Amount==30 and r.Results.GetState().PersonalTeam==nil)
deliver(r1)
assert(final.XP.Amount==90 and final.MatchXP.Amount==30 and final.MatchXP.LevelBefore==3 and final.MatchXP.LevelAfter==4)
-- Promotion/republication is a receipt only; XP metadata is identical.
assert(serverPublish(records,snapshot,"monsters",true));deliver(r1);assert(r.Results.GetState().XP.Amount==90 and r.Results.GetState().MatchXP.Amount==30)
''')
load("rounds/cl_round_results_state.lua")  # partial refresh retains one-shot result
lua.execute(r'''
assert(r.Results.GetState().MVP.Points==430)
snapshot.Phase="warmup";assert(not r.Results.GetState())
snapshot.Phase="finished";assert(not r.Results.GetState())
deliver(r1);now=200;assert(not r.Results.GetState())
now=100;deliver(r1);localP.team=3;assert(not r.Results.GetState())
localP.team=1;assert(not r.Results.GetState())
deliver(r1);localP.nw["HVM.Round.Participant"]=false;assert(not r.Results.GetState())
''')
# Actual metric hooks, and stock native medkit DoHeal body with engine methods mocked.
lua.execute(r'''
hooks={};events={}
hook={Add=function(event,id,fn)hooks[event]=hooks[event] or {};hooks[event][id]=fn end}
HVM.Events={Add=function(event,id,fn)events[id]=fn end}
function run(event,id,...)return hooks[event][id](...)end
on=true;open=true;driving=true
function r.IsHuntOpen()return open end
function r.IsDriving()return driving end
function r.IsActive()return on end
function r.CanInteract(p)return p.canInteract~=false end
function r.AddStat(p,k,n)records[p].Stats[k]=(records[p].Stats[k] or 0)+n end
medic=make_player(81,1,0);patient=make_player(82,1,0);enemy=make_player(83,2,0)
state(medic).ClassID="medic";state(patient);state(enemy)
roster(medic,patient,enemy)
SWEP={}
''')
native=(ROOT.parents[2]/"lua/weapons/weapon_medkit.lua").read_text("utf-8-sig")
native=native[native.index("function SWEP:DoHeal("):native.index("function SWEP:HealSuccess(")]
native=re.sub(r"!\s*self:", "not self:", native)
lua.execute(native)
lua.execute(r'''
function weapon(owner)
 local w={HealAmount=25,ammo=100,owner=owner,DoHeal=SWEP.DoHeal,valid=true}
 function w:GetClass()return "weapon_medkit"end
 function w:GetOwner()return self.owner end
 function w:CanHeal(p)return p and p.valid~=false end
 function w:HealFail()self.failed=true end
 function w:Regen()end
 function w:Clip1()return self.ammo end
 function w:SetClip1(n)self.ammo=n end
 function w:HealSuccess()self.healed=true end
 return w
end
kit=weapon(medic);medic.weapons={kit}
''')
load("rounds/sv_round_metrics.lua")
lua.execute(r'''
HVM.Progression={Record=function(rec,event,n,key)
 rec.ObservedXP=rec.ObservedXP or {};rec.ObservedXP[event]=(rec.ObservedXP[event] or 0)+n
end}
-- Health delta, not nominal damage and never ally/duplicate/failed hit.
local hit={}
enemy.health=80;r.CaptureDamage(enemy,enemy,medic,hit)
enemy.health=65
run("PostEntityTakeDamage","HVM.Round.ActualDamage",enemy,hit,true)
assert(records[medic].Stats.Damage==15)
run("PostEntityTakeDamage","HVM.Round.ActualDamage",enemy,hit,true)
assert(records[medic].Stats.Damage==15)
r.CaptureDamage(enemy,enemy,medic,hit);enemy.health=60
run("PostEntityTakeDamage","HVM.Round.ActualDamage",enemy,hit,false)
assert(records[medic].Stats.Damage==15)
r.CaptureDamage(patient,patient,medic,hit);patient.health=80
run("PostEntityTakeDamage","HVM.Round.ActualDamage",patient,hit,true)
assert(records[medic].Stats.Damage==15)
assert(records[medic].ObservedXP.EnemyDamage==15 and records[enemy].ObservedXP.DamageTaken==15 and not records[patient].ObservedXP)
-- Native DoHeal heals at most missing health, consumes exact ammo, and awards
-- only actual teammate gain. The wrapper must deny hostile/downed/late/self credit.
patient.health=92
assert(kit:DoHeal(patient) and patient.health==100 and kit.ammo==92)
assert(records[medic].Stats.Healing==8)
assert(not kit:DoHeal(patient) and records[medic].Stats.Healing==8)
medic.health=90;assert(kit:DoHeal(medic) and medic.health==100)
assert(records[medic].Stats.Healing==8)
enemy.health=50;assert(not kit:DoHeal(enemy) and enemy.health==50)
records[patient].Status="downed";patient.health=1
assert(not kit:DoHeal(patient) and patient.health==1)
records[patient].Status="alive";medic.canInteract=false
assert(not kit:DoHeal(patient))
medic.canInteract=true
driving=false;assert(kit:DoHeal(patient) and patient.health==26)
assert(records[medic].Stats.Healing==8 and records[medic].ObservedXP.AllyHeal==8) -- existing game behavior outside round
''')
load("rounds/sv_round_metrics.lua") # no nested wrappers/credit duplication
lua.execute(r'''
driving=true;patient.health=95
assert(kit:DoHeal(patient) and records[medic].Stats.Healing==13)
''')

# Managed NPC death can be notified before or after PostEntityTakeDamage.
# Execute the actual provider transfer function and combat hook, while keeping
# engine death notification deterministic in the fixture.
lua.execute(r'''
DMG_GENERIC=0
local world={valid=true}
function world:IsPlayer()return false end
function world:IsNPC()return false end
function world:IsNextBot()return false end
function world:GetOwner()return nil end
game.GetWorld=function()return world end
HVM.AdminDuty.IsNonCombatant=function(p)return p and p.duty==true end
function HVM.Monsters.ResolvePlayer(e)
 if IsValid(e) then
  if e:IsPlayer() then return e end
  return e.HVM_BodyOwner
 end
end
function HVM.Monsters.IsFriendlyFire(a,b)return a and b and a:Team()==b:Team() end
-- Load the whole actual provider below, including its lexical helpers and
-- Cleanup. Supply only the engine primitives needed by the synthetic body.
NULL={valid=false}
local methods=getmetatable(medic).__index
function methods:SetNW2Int(k,v)self.nw[k]=v end
function methods:SetNW2Entity(k,v)self.nw[k]=v end
function methods:IsMarkedForDeletion()return self.valid==false end
function methods:Remove()self.valid=false end
function methods:IsNPC()return not self.player end
function methods:IsNextBot()return false end
function methods:GetOwner()return self.owner end
function methods:Armor()return 0 end
function DamageInfo()
 local d={n=0,attacker=world,inflictor=world,kind=0}
 function d:SetDamage(n)self.n=n end
 function d:GetDamage()return self.n end
 function d:SetAttacker(v)self.attacker=v end
 function d:GetAttacker()return self.attacker end
 function d:SetInflictor(v)self.inflictor=v end
 function d:GetInflictor()return self.inflictor end
 function d:SetDamageType(v)self.kind=v end
 function d:GetDamageType()return self.kind end
 function d:SetDamageForce(v)self.force=v end
 return d
end
local function kill(p,a)
 if not p.alive then return end
 p.alive=false;p.health=0;p.deaths=(p.deaths or 0)+1
 records[p].Status="dead"
 if records[a] and records[a].Team~=records[p].Team then r.AddStat(a,"Kills",1)end
end
HVM.KillCredit={Resolve=function(a)return a end,ForceSilent=function(p,a)kill(p,a)end}
function methods:Kill()kill(self,world)end
function methods:TakeDamageInfo(d)
 if self.failTransfer then error("synthetic transfer failure") end
 local blocked=run("EntityTakeDamage","HVM.Combat.MonsterFriendlyFire",self,d)
 if blocked then return end
 self.health=self.health-d:GetDamage()
 if self.health<=0 then kill(self,d:GetAttacker()) end
 run("PostEntityTakeDamage","HVM.Round.ActualDamage",self,d,true)
end
queued={}
timer={Simple=function(delay,fn)assert(delay==0);queued[#queued+1]=fn end}
function flush()
 local todo=queued;queued={}
 for _,fn in ipairs(todo)do fn()end
end
function managed(id)
 local p=make_player(id,2,0);state(p)
 local body=make_npc(id+100,0);body.health=500
 body.HVM_BodyOwner=p
 local session={body=body,linked=true,Armor=0,provider={Release=function()end}}
 p.HVM_BodySession=session
 return p,body,session
end
function strike(attacker,amount)
 local d=DamageInfo();d:SetAttacker(attacker);d:SetInflictor(attacker);d:SetDamage(amount)
 return d
end
''')
load("monsters/sv_providers.lua")
load("players/sv_damage.lua")
lua.execute(r'''
local attacker=make_player(111,1,0);state(attacker)
local p,body,session=managed(112)
assert(HVM.Monsters.SetManagedArmor(p,30))
local absorbed=strike(attacker,10)
assert(run("EntityTakeDamage","HVM.Combat.MonsterFriendlyFire",body,absorbed)==true and absorbed:GetDamage()==0)
assert(HVM.Monsters.GetManagedArmor(p)==20 and records[attacker].Stats.Damage==0)
local d=strike(attacker,800)
assert(not run("EntityTakeDamage","HVM.Combat.MonsterFriendlyFire",body,d))
assert(d:GetDamage()==780 and p.nw["HVM.BodyArmor"]==0)
body.health=0
-- A provider callback first consumes real pre-hit health; removal before
-- Post means the engine can no longer read the original NPC entity.
HVM.Monsters.BodyDied(p,session,d)
assert(session.Armor==0 and p.nw["HVM.BodyArmor"]==0)
body.valid=false
run("PostEntityTakeDamage","HVM.Round.ActualDamage",body,d,true)
HVM.Monsters.BodyDied(p,session,d)
flush()
assert(records[attacker].Stats.Damage==500,"must count real lethal NPC HP once, not 100 HP player proxy")
assert(records[attacker].Stats.Kills==1 and p.deaths==1 and not p.HVM_RoundBodyDeathTransfer)
-- Reverse callback order: Post already verified loss; provider must not
-- credit again. An ordinary nonlethal hit remains the actual delta.
p,body,session=managed(113);assert(HVM.Monsters.SetManagedArmor(p,10));d=strike(attacker,70)
run("EntityTakeDamage","HVM.Combat.MonsterFriendlyFire",body,d)
assert(d:GetDamage()==60)
body.health=440
run("PostEntityTakeDamage","HVM.Round.ActualDamage",body,d,true)
assert(records[attacker].Stats.Damage==560)
d=strike(attacker,1000);run("EntityTakeDamage","HVM.Combat.MonsterFriendlyFire",body,d)
body.health=-200
run("PostEntityTakeDamage","HVM.Round.ActualDamage",body,d,true)
HVM.Monsters.BodyDied(p,session,d);flush()
assert(records[attacker].Stats.Damage==1000 and records[attacker].Stats.Kills==2 and p.deaths==1)
-- Removal without a qualifying real hit has no invented damage or kill.
p,body,session=managed(114);body.valid=false
HVM.Monsters.BodyDied(p,session,nil);flush()
assert(records[attacker].Stats.Damage==1000 and records[attacker].Stats.Kills==2 and p.deaths==1)
-- A script error inside proxy TakeDamageInfo must not leak the bypass flag.
p,body,session=managed(115);p.failTransfer=true;d=strike(attacker,1000)
run("EntityTakeDamage","HVM.Combat.MonsterFriendlyFire",body,d)
body.health=0;HVM.Monsters.BodyDied(p,session,d)
pcall(flush)
assert(not p.HVM_RoundBodyDeathTransfer,"synthetic transfer guard must clear on exception")
''')

print("Round space, private results, native medkit and real NPC damage PASS")
