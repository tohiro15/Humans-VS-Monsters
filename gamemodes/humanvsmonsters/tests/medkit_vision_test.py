"""Exercise the actual private medkit snapshot and client health halos."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
SERVER=true CLIENT=false
now=0;function CurTime()return now end;function RealTime()return now end;function FrameTime()return 1/60 end
function IsValid(p)return type(p)=="table" and p.valid~=false end
function math.Clamp(n,a,b)return math.max(a,math.min(b,n))end
function Lerp(t,a,b)return a+(b-a)*t end
function Color(r,g,b,a)return {r=r,g=g,b=b,a=a or 255}end
local vm={};vm.__index=vm
function Vector(x,y,z)return setmetatable({x=x,y=y,z=z},vm)end
function vm:DistToSqr(v)return (self.x-v.x)^2+(self.y-v.y)^2+(self.z-v.z)^2 end
local pm={};pm.__index=pm
function person(uid,role,team,x,hp)
 return setmetatable({uid=uid,HVM_ClassID=role,side=team or 1,hp=hp or 100,maximum=100,pos=Vector(x or 0,0,0),
 rec={Team=team or 1,ClassID=role,Status="alive"}},pm)
end
function weapon(class)return {GetClass=function()return class end}end
function pm:IsPlayer()return true end
function pm:Alive()return not self.dead end
function pm:Team()return self.side end
function pm:GetNoDraw()return self.hidden==true end
function pm:IsDormant()return self.dormant==true end
function pm:UserID()return self.uid end
function pm:Health()self.reads=(self.reads or 0)+1;return self.hp end
function pm:GetMaxHealth()return self.maximum end
function pm:GetPos()return self.pos end
function pm:GetShootPos()return self.pos end
function pm:WorldSpaceCenter()return self.pos end
function pm:GetActiveWeapon()return self.weapon end
function pm:sam_get_nwvar(k,d)if k=="cloaked" then return self.cloaked==true end;return d end
function pm:GetNW2Bool(k,d)if k=="HVM.Round.Participant" then return self.rec~=nil elseif k=="HVM.Round.Downed" then return self.rec and self.rec.Status=="downed" end;return d end
function pm:GetNW2String(k,d)if k=="HVM.Class" then return self.HVM_ClassID or d elseif k=="HVM.Round.Status" then return self.rec and self.rec.Status or d end;return d end
holder=person(11,"fighter",1,0);holder.weapon=weapon("weapon_medkit")
full=person(12,"builder",1,50,100);mid=person(13,"medic",1,80,100);mid.maximum=200;low=person(14,"fighter",1,100,10)
mid2=person(15,"builder",1,120,50)
enemy=person(16,"medic",2,25);enemy.weapon=weapon("weapon_medkit")
staff=person(17,"medic",1,40);staff.staff=true;staff.weapon=weapon("weapon_medkit")
wounded=person(18,"fighter",1,60);wounded.rec.Status="downed"
wall=person(19,"fighter",1,75);wall.occluded=true
far=person(20,"medic",1,451)
players={holder,full,mid,low,mid2,enemy,staff,wounded,wall,far};scans=0
player={Iterator=function()scans=scans+1;return ipairs(players)end}
state={Phase="active",Round=7,EndsAt=100}
HVM={Constants={Team={HUMANS=1}},Config={UI={PlayerNames={MedkitVision={Enabled=true,Range=450,MaxTargets=12}}}},
 Round={GetState=function()return state end,GetParticipant=function(p)return p.rec end,CanInteract=function(p)return not p.locked end,
  GetClientInputLock=function(p)return p.locked end},
 AdminDuty={IsNonCombatant=function(p)return p.staff==true end,IsRestricted=function(p)return p.restricted==true end,IsAdministrative=function(p)return p.side==3 end}}
registered={};traceCalls=0;MASK_VISIBLE=123
util={AddNetworkString=function(n)registered[n]=true end,TraceLine=function(t)traceCalls=traceCalls+1;assert(t.mask==MASK_VISIBLE);return {Hit=t.filter[2].occluded==true}end}
timers={};timer={Create=function(n,delay,_,fn)assert(delay==.25);timers[n]=fn end,Remove=function(n)timers[n]=nil end}
hooks={};hook={Add=function(_,id,fn)hooks[id]=fn end,Remove=function(_,id)hooks[id]=nil end}
timers["HVM.MedicTarget.Sample"]=function()error("old sampler")end
hooks["HVM.MedicTarget.Paint"]=function()error("old panel")end
packets={};local current
net={Start=function(n)assert(registered[n]);current={}end,WriteBool=function(v)current[#current+1]=v end,
 WriteEntity=function(v)current[#current+1]=v end,WriteUInt=function(v,bits)assert(v>=0 and v<2^bits);current[#current+1]=v end,
 Send=function(to)packets[#packets+1]={to=to,data=current}end}
function sample_for(p)
 for i=#packets,1,-1 do if packets[i].to==p then return packets[i].data end end
end
function unpack_rows(packet)
 local result={}
 if not packet[1] then return result end
 assert(packet[2]==state.Round and packet[4]<=16)
 for i=1,packet[4] do local base=5+(i-1)*3;result[packet[base]]={uid=packet[base+1],q=packet[base+2]}end
 return result
end
''')
for path in ('players/sh_medkit_vision.lua','players/sv_medkit_vision.lua'):
    lua.execute((ROOT/path).read_text(encoding='utf-8-sig'))
lua.execute(r'''
assert(not timers["HVM.MedicTarget.Sample"])
tick=timers["HVM.MedkitVision.Sample"]
tick();assert(#packets==1 and packets[1].to==holder,"fighter holding medkit qualifies, staff/enemy do not")
local a=unpack_rows(sample_for(holder));assert(a[full].q==100 and a[mid].q==50 and a[low].q==10 and a[mid2].q==50)
assert(not a[holder] and not a[enemy] and not a[staff] and not a[wounded] and not a[wall] and not a[far])
assert(scans==1 and traceCalls==5,"one scan; bounded traces only nearby admitted allies")
-- No repetitive network traffic for unchanged positions and ratio.
for i=1,3 do now=i*.25;tick()end;assert(#packets==1)
now=1;tick();assert(#packets==2)
full.hp=20;now=1.25;tick();assert(#packets==3 and unpack_rows(sample_for(holder))[full].q==20)
full.hp=100;now=1.5;tick()
-- A medic with another weapon receives nothing, but anyone actually
-- holding a medkit receives an independent restricted snapshot.
mid.weapon=weapon("weapon_medkit");now=1.75;tick();assert(sample_for(mid)[1]);assert(not unpack_rows(sample_for(mid))[mid])
mid.weapon=weapon("weapon_fists");now=2;tick();assert(not sample_for(mid)[1])
-- Configurable nearest cap and bounded obstruction probes.
HVM.Config.UI.PlayerNames.MedkitVision.MaxTargets=1;now=2.25;local before=traceCalls;tick()
a=unpack_rows(sample_for(holder));assert(a[full] and not a[mid] and traceCalls-before<=2)
HVM.Config.UI.PlayerNames.MedkitVision.MaxTargets=12;now=2.5;tick()
local function no_holder(change,undo)
 change();now=now+.25;tick();assert(not sample_for(holder)[1])
 local n,reads=#packets,full.reads;local traces=traceCalls;now=now+.25;tick();assert(#packets==n and full.reads==reads and traceCalls==traces,"inactive has no HP reads or LOS")
 undo();now=now+.25;tick();assert(sample_for(holder)[1])
end
no_holder(function()holder.weapon=weapon("weapon_fists")end,function()holder.weapon=weapon("weapon_medkit")end)
no_holder(function()holder.rec.Status="downed"end,function()holder.rec.Status="alive"end)
no_holder(function()holder.restricted=true end,function()holder.restricted=false end)
no_holder(function()holder.side=2 end,function()holder.side=1 end)
no_holder(function()holder.dead=true end,function()holder.dead=false end)
no_holder(function()state.Phase="finished"end,function()state.Phase="active"end)
no_holder(function()state.EndsAt=now end,function()state.EndsAt=100 end)
no_holder(function()state.Phase="preparation";state.PrepStage="reveal"end,function()state.Phase="active"end)
no_holder(function()HVM.Config.UI.PlayerNames.MedkitVision.Enabled=false end,function()HVM.Config.UI.PlayerNames.MedkitVision.Enabled=true end)
-- Scope on target changes, without any health packets sent to those allies.
low.rec.Status="downed";now=now+.25;tick();assert(not unpack_rows(sample_for(holder))[low])
low.rec.Status="alive";full.occluded=true;now=now+.25;tick();assert(not unpack_rows(sample_for(holder))[full])
full.occluded=false;now=now+.25;tick();assert(unpack_rows(sample_for(holder))[full])
fullSnapshot=sample_for(holder)
full.hp=10;now=now+.25;tick();lowSnapshot=sample_for(holder)
''')
print("PASS: private medkit snapshots for any human class, range/LOS/role/phase/weapon privacy, bounded nearest and deduplicated heartbeat")

lua.execute(r'''
SERVER=false CLIENT=true
local incoming,cursor,receiver
net.Receive=function(_,fn)receiver=fn end
local function read()local v=incoming[cursor];cursor=cursor+1;return v end
net.ReadBool=read;net.ReadEntity=read;net.ReadUInt=read
function deliver(data)incoming=data;cursor=1;receiver()end
function LocalPlayer()return holder end
gui={IsGameUIVisible=function()return menuOpen end}
drawn={};batches=0
halo={Add=function(targets,color,bx,by,passes,additive,ignoreZ)
 assert(not ignoreZ and additive and passes==1 and bx==1 and by==1)
 batches=batches+1
 for _,target in ipairs(targets)do assert(not drawn[target]);drawn[target]=color end
end}
''')
lua.execute((ROOT/'ui/cl_medkit_vision.lua').read_text(encoding='utf-8-sig'))
lua.execute(r'''
assert(not hooks["HVM.MedicTarget.Paint"],"old numeric panel removed")
local paint=hooks["HVM.MedkitVision.Halos"]
local function draw_once()
 drawn={};batches=0;paint()
end
deliver(fullSnapshot);draw_once()
assert(drawn[full].g>drawn[full].r and drawn[mid].r>200 and drawn[mid].g>170 and drawn[low].r>drawn[low].g)
assert(drawn[mid]==drawn[mid2] and batches==3,"one batch per color")
local r=drawn[full].r
deliver(lowSnapshot);draw_once();assert(drawn[full].r>r and drawn[full].g>drawn[low].g,"smooth initial color transition")
for i=1,80 do draw_once()end;assert(drawn[full]==drawn[low],"settles at same health bucket")
low.rec.Status="downed";draw_once();assert(not drawn[low]);low.rec.Status="alive"
mid.dormant=true;draw_once();assert(not drawn[mid]);mid.dormant=false
mid.uid=99;draw_once();assert(not drawn[mid]);mid.uid=13
mid.pos=Vector(451,0,0);draw_once();assert(not drawn[mid]);mid.pos=Vector(80,0,0)
menuOpen=true;draw_once();assert(not next(drawn));menuOpen=false
holder.weapon=weapon("weapon_fists");draw_once();assert(not next(drawn));holder.weapon=weapon("weapon_medkit");draw_once();assert(not next(drawn),"swap clears stale sample")
deliver(fullSnapshot);draw_once();assert(drawn[full])
state.Round=8;draw_once();assert(not next(drawn));state.Round=7
deliver(fullSnapshot);now=now+1.31;draw_once();assert(not next(drawn))
deliver(fullSnapshot);draw_once();assert(drawn[full]);deliver({false});draw_once();assert(not next(drawn))
''')
loader = (ROOT / 'shared.lua').read_text(encoding='utf-8-sig')
assert loader.index('shared("admin/sh_duty.lua")') < loader.index('shared("players/sh_medkit_vision.lua")')
assert loader.index('server("rounds/sv_round_driver.lua")') < loader.index('server("players/sv_medkit_vision.lua")')
assert loader.index('shared("players/sh_medkit_vision.lua")') < loader.index('client("ui/cl_medkit_vision.lua")')
assert 'medic_target.lua' not in loader
print("PASS: real halo hook, full/mid/low smooth palette, bucket batching, depth/privacy, swap/UID/phase/TTL cleanup, no old panel")
