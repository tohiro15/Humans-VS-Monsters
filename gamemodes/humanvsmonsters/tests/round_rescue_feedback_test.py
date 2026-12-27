"""Actual rescue feedback server module; mock net and authoritative participant states."""
from pathlib import Path
from lupa.lua51 import LuaRuntime
ROOT=Path(__file__).resolve().parents[1]/"gamemode"
lua=LuaRuntime(unpack_returned_tuples=True)
lua.execute(r"""
SERVER=true;CLIENT=false
local vm={};vm.__index=vm
function Vector(x,y,z)return setmetatable({x=x,y=y,z=z},vm)end
function vm:DistToSqr(v)return (self.x-v.x)^2+(self.y-v.y)^2+(self.z-v.z)^2 end
function vm.__add(a,b)return Vector(a.x+b.x,a.y+b.y,a.z+b.z)end
function math.Clamp(x,a,b)return math.max(a,math.min(b,x))end
function IsValid(p)return type(p)=="table" and not p.invalid end
now=10;function CurTime()return now end
players={};records={};wounds={}
function mk(id,team,status,x)
 local p={id=id,team=team,pos=Vector(x,0,0),HVM_SpawnSerial=1,model="models/player/barney.mdl"}
 function p:IsPlayer()return true end;function p:Alive()return not self.dead end
 function p:Team()return self.team end;function p:IsBot()return self.bot==true end
 function p:GetNoDraw()return self.hidden==true end;function p:GetPos()return self.pos end
 function p:UserID()return self.uid or self.id end;function p:EntIndex()return self.id end
 function p:GetModel()return self.model end;function p:sam_get_nwvar()return self.cloaked==true end
 local rec={Team=team,Status=status,Round=1};records[p]=rec
 players[#players+1]=p
 if status=="downed" then wounds[p]={deadline=40}end
 return p,rec
end
player={Iterator=function()return ipairs(players)end}
state={Phase="active",Round=1,EndsAt=100}
HVM={Config={Rounds={Enabled=true,Downed={Enabled=true}},
 UI={PlayerNames={Wounded={DistanceMeters=35,MaxMarkers=2,Enabled=true}}}},Constants={Team={HUMANS=1}},
 Round={GetState=function()return state end,GetParticipant=function(p)return records[p]end,
  IsRestricted=function(p)return p.restricted==true end,MetersToUnits=function(m)return m/.0254 end,
  IsFinalizing=function(p)return records[p] and records[p].Finalizing==true end,
  Downed={_States=wounds,IsDowned=function(p)return wounds[p]~=nil and not p.stale end}},
 AdminDuty={IsNonCombatant=function(p)return p.staff==true end,IsAdministrative=function(p)return p.admin==true end}}
local timerf;timer={Create=function(name,interval,repeatCount,f)assert(name=="HVM.Round.WoundedSample" and interval==.25 and repeatCount==0);timerf=f end}
function sample()timerf()end
-- Simulate a hot-reloaded provisional build: even its stale engine hook
-- and function must be removed so native death audio remains unchanged.
hooks={PlayerDeathSound=function()return true end}
HVM.Round.PlayHumanDeathSound=function()error("stale cue")end
hook={Add=function(event,id,f)hooks[event]=f end,Remove=function(event,id)
 assert(event=="PlayerDeathSound" and id=="HVM.Round.HumanDeathSound");hooks[event]=nil end}
util={AddNetworkString=function(name)assert(name=="HVM.Round.WoundedV1")end}
local packet;packets={};net={Start=function(name)assert(name=="HVM.Round.WoundedV1");packet={}end,Send=function(p)packets[#packets+1]={p=p,values=packet}end}
local function put(v)packet[#packet+1]=v end
net.WriteBool=put;net.WriteUInt=put;net.WriteFloat=put;net.WriteVector=put
-- No net.Receive server API: clients cannot request/create these snapshots.
viewer=mk(1,1,"alive",0);other=mk(2,1,"alive",10000)
monster=mk(3,2,"alive",0);spectator=mk(4,1002,"dead",0)
staff=mk(5,1,"alive",0);staff.staff=true
restricted=mk(6,1,"alive",0);restricted.restricted=true
bot=mk(7,1,"alive",0);bot.bot=true
hiddenViewer=mk(8,1,"alive",0);hiddenViewer.hidden=true
p1,r1=mk(11,1,"downed",200);p2,r2=mk(12,1,"downed",600);p3,r3=mk(13,1,"downed",900)
far=mk(14,1,"downed",1800);hidden=mk(15,1,"downed",100);hidden.cloaked=true
bad=mk(16,2,"downed",100);stale=mk(17,1,"downed",100);stale.stale=true
wrongRound,wrongRec=mk(18,1,"downed",100);wrongRec.Round=2
""")
lua.execute((ROOT/"rounds/sv_round_rescue_feedback.lua").read_text("utf-8-sig"))
lua.execute(r"""
sample();assert(#packets==1 and packets[1].p==viewer,"only nearby eligible human recipient")
local values=packets[1].values
assert(values[1]==true and values[2]==1 and values[3]==2 and values[4]==11 and values[5]==11 and values[6].x==200 and values[7]==40 and values[8]==-1 and values[9]==12 and #values==13)
-- Unchanged scene refreshes just once per .75s; movement and bleed state
-- immediately invalidate on the next .25s sample, no client requests.
now=10.25;sample();now=10.5;sample();assert(#packets==1)
now=10.75;sample();assert(#packets==2)
wounds[p1].pausedRemaining=29;now=11;sample();assert(#packets==3 and packets[3].values[8]==29)
p1.pos=Vector(300,0,0);now=11.25;sample();assert(#packets==4 and packets[4].values[6].x==300)
-- Revive/disconnect/hidden patients disappear, the third closest takes slot.
r1.Status="alive";p1.dead=true;wounds[p1]=nil
now=11.5;sample();assert(#packets==5 and packets[5].values[4]==12 and packets[5].values[9]==13)
p2.invalid=true;now=11.75;sample();assert(#packets==6 and packets[6].values[3]==1 and packets[6].values[4]==13)
-- Losing admission actively clears this recipient. Reconnect/spawn serial
-- does not reuse an old send timestamp; no monster/admin/spectator gets data.
viewer.restricted=true;now=12;sample();assert(#packets==7 and packets[7].values[1]==false)
viewer.restricted=false;viewer.HVM_SpawnSerial=2;now=12.25;sample();assert(#packets==8 and packets[8].values[1]==true)
viewer.pos=Vector(-5000,0,0);now=12.5;sample();assert(#packets==9 and packets[9].values[1]==false)
viewer.pos=Vector(0,0,0);now=12.75;sample();assert(#packets==10)
state.Phase="finished";sample();assert(#packets==11 and packets[11].values[1]==false);sample();assert(#packets==11)
state.Phase="active";state.Round=2;sample();assert(#packets==11)
state.Round=1
-- No extra audio path exists until user approval. Existing native death
-- behavior must remain untouched. Deliberately no sound API in this fixture.
assert(hooks.PlayerDeathSound==nil and HVM.Round.PlayHumanDeathSound==nil)
""")
assert "PlayHumanDeathSound" not in (ROOT/"rounds/sv_round_driver.lua").read_text("utf-8-sig")
assert "HumanDeathSound=" not in (ROOT/"config/gameplay/rounds.lua").read_text("utf-8-sig")
print("PASS: private bounded wound snapshots, revive/disconnect/range/phase revocation, stable identity, no requests or unapproved death audio")
