"""Duty and extended-permission observation: private GLua halo/HUD state.

No game camera/observer/PVS mutations, no live dedicated server.
"""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]/"gamemode"/"admin"
common=r'''
now=0
function RealTime()return now end
function IsValid(e)return type(e)=='table' and e.valid~=false end
local vm={};vm.__index=vm
function Vector(x,y,z)return setmetatable({x=x,y=y,z=z},vm)end
function isvector(v)return getmetatable(v)==vm end
function vm.__add(a,b)return Vector(a.x+b.x,a.y+b.y,a.z+b.z)end
function vm.__mul(a,b)return Vector(a.x*b,a.y*b,a.z*b)end
function vm:LengthSqr()return self.x^2+self.y^2+self.z^2 end
function vm:GetNormalized()local l=math.sqrt(self:LengthSqr());if l==0 then return Vector(0,0,0)end;return Vector(self.x/l,self.y/l,self.z/l)end
function vm:DistToSqr(b)return (self.x-b.x)^2+(self.y-b.y)^2+(self.z-b.z)^2 end
function vm:ToScreen()return {x=self.x,y=self.y,visible=self.z>=0}end
function Color(r,g,b,a)return {r=r,g=g,b=b,a=a or 255}end
local teams={[1]={ID=1,Name='Humans',Color=Color(40,100,220)},
 [2]={ID=2,Name='Monsters',Color=Color(220,70,70)},[3]={ID=3,Name='Staff',Color=Color(220,170,70)}}
HVM={Config={Administration={Spectate={Enabled=true,UpdateSeconds=.25,MaxTargets=3,MaxDistance=10000,ShowGaze=true}}},
 Teams={GetConfig=function(id)return teams[id]end,IsAdministrativeTeam=function(id)return id==3 end,IsPlayableTeam=function(id)return id==1 or id==2 end},
 Classes={Get=function(id)return ({human={Team=1,Name='Fighter',Backend='player'},npc={Team=2,Name='Huggy',Backend='drgbase',EntityClass='npc_test'}})[id]end},
 Monsters={GetBody=function(ply)return ply.body end,
 AdminPhysical=function(ply)if ply.missingBody then return nil,true end return ply.body or ply,ply.body~=nil end,
 GetManagedArmor=function(p,body)return p.HVM_BodySession.Armor or 0 end},
 AdminDuty={},Round={CanFreeObserve=function(p)return p.free==true end,IsClientFreeObserver=function(p)return p.free==true end},
 UI={Accent=function(id)return teams[id].Color end,FitText=function(text)return text end},
 Events={},Log={Warn=function()end}}
HVM.AdminDuty.IsAuthorizedDuty=function(p)return p.team==3 and p.duty==true end
HVM.AdminDuty.IsAdministrative=function(p)return p.team==3 end
-- Load the shared real policy after setting up the minimal GMod/SAM API.
TEAM_SPECTATOR=10
HVM.Teams.GetAdministrativeTeam=function()return 3 end
HVM.Round.GetParticipant=function(p)return p.rec end
function isfunction(f)return type(f)=='function' end
entities={};players={}
function make(index,uid,team,x,isplayer)
 local e={index=index,uid=uid,team=team,pos=Vector(x,150,10),player=isplayer~=false,alive=true,valid=true,hp=100}
 function e:IsPlayer()return self.player end
 function e:IsBot()return self.bot==true end
 function e:Alive()return self.alive end
 function e:Health()return self.hp end
 function e:Armor()return self.armor or 0 end
 function e:IsAdmin()return self.admin==true end
 function e:sam_getrank()return self.rank or 'user' end
 function e:GetUserGroup()return self.rank or 'user' end
 function e:Team()return self.team end
 function e:GetNW2Bool(k,d)return self[k]~=nil and self[k] or d end
 function e:GetNW2String(k,d)return self[k] or d end
 function e:HasPermission(k)
  return k=='admin_mode' and (self.mode==true or self.duty==true)
   or k=='hvm_admin_spectate' and self.perm==true
   or k=='hvm_noclip_outside_duty' and self.extended==true
 end
 function e:EntIndex()return self.index end
 function e:UserID()return self.uid end
 function e:GetPos()return self.pos end
 function e:GetNoDraw()return self.nodraw==true end
 function e:IsMarkedForDeletion()return self.deleted==true end
 function e:IsDormant()return self.dormant==true end
 function e:WorldSpaceAABB()return self.pos+Vector(-10,-10,0),self.pos+Vector(10,10,60)end
 function e:EyePos()return self.pos+Vector(0,0,50)end
 function e:GetAimVector()return Vector(1,0,0)end
 function e:GetForward()return Vector(0,1,0)end
 function e:Nick()return 'Player '..self.uid end
 function e:SteamID()return self.bot and 'BOT' or 'STEAM_0:1:'..self.uid end
 function e:sam_get_nwvar(k,d)if k=='cloaked' then return self.cloak==true end if k=='jailed' then return self.restricted==true end return d end
 function e:ChatPrint(s)self.lastMessage=s end
 entities[index]=e
 if e.player then players[#players+1]=e end
 return e
end
function Entity(id)return entities[id]end
player={GetAll=function()return players end}
hook={events={}}
function hook.Add(n,id,f)hook.events[n]=hook.events[n] or {};hook.events[n][id]=f end
function hook.Run(n,...)for _,f in pairs(hook.events[n] or {}) do f(...) end end
function HVM.Events.Add(n,id,f)hook.Add('HVM.'..n,id,f)end
function HVM.Events.Emit(n,...)hook.Run('HVM.'..n,...)end
timer={entries={}}
function timer.Create(n,d,r,f)timer.entries[n]=f end
util={AddNetworkString=function(n)assert(n=='HVM.AdminSpectate.SnapshotV2')end}
net={writes={},sent={},read={},receivers={}}
function net.Start(n)net.writes={n}end
function net.WriteBool(v)net.writes[#net.writes+1]=v end
function net.WriteUInt(v,b)assert(type(v)=='number'and v>=0 and v<2^b);net.writes[#net.writes+1]=v end
function net.WriteString(v)net.writes[#net.writes+1]=v end
function net.WriteVector(v)net.writes[#net.writes+1]=v end
function net.Send(p)net.sent[#net.sent+1]={p=p,values=net.writes}end
function net.Broadcast()error('broadcast forbidden')end
function net.Receive(n,f)net.receivers[n]=f end
function net.ReadBool()return table.remove(net.read,1)end
function net.ReadUInt(b)return table.remove(net.read,1)end
function net.ReadString()return table.remove(net.read,1)end
function net.ReadVector()return table.remove(net.read,1)end
commands={};permissions={admin_mode={}}
sam={permissions={exists=function(p)return permissions[p]~=nil end,add=function(p,c,r)permissions[p]={category=c,rank=r}end},command={}}
function sam.command.get_command(n)return commands[n]end
function sam.command.new(n)
 local c={name=n,args={}}
 function c:SetCategory(s)self.category=s;return self end
 function c:SetPermission(p,r)self.permission=p;self.default_rank=r;return self end
 function c:DisallowConsole()self.can_console_run=false;return self end
 function c:Help(h)self.help=h;return self end
 function c:OnExecute(f)self.on_execute=f;return self end
 function c:End()commands[self.name]=self;sam.permissions.add(self.permission,'Commands - '..self.category,self.default_rank)end
 return c
end
viewer=make(1,1,3,0);viewer.duty=true;viewer.perm=true
'''
server=LuaRuntime(unpack_returned_tuples=True)
server.execute("SERVER=true CLIENT=false")
server.execute(common)
server.execute((ROOT/"sh_duty.lua").read_text("utf-8-sig"))
server.execute((ROOT/"sh_spectate.lua").read_text("utf-8-sig"))
server.execute(r'''
ordinaryAdmin=make(2,2,1,50);ordinaryAdmin.perm=true;ordinaryAdmin.duty=false;ordinaryAdmin.HVM_ClassID='human'
human=make(3,3,1,80);human.HVM_ClassID='human'
npc=make(4,4,2,1);npc.nodraw=true;npc.HVM_ClassID='npc'
body=make(100,0,2,100,false);body.HVM_BodyOwner=npc
npc.body=body;npc.HVM_BodySession={body=body,linked=true};npc.hp=999;npc.armor=80;body.hp=350
human.hp=75;human.armor=25;human.rank='vip';ordinaryAdmin.admin=true;ordinaryAdmin.rank='admin'
pending=make(5,5,2,20);pending.HVM_ClassID='npc';pending.HVM_PendingSelection=true
cloak=make(6,6,3,30);cloak.duty=true;cloak.cloak=true
far=make(7,7,1,20000);far.HVM_ClassID='human'
otherDuty=make(8,8,3,200);otherDuty.duty=true
dead=make(9,9,1,10);dead.alive=false;dead.HVM_ClassID='human'
hiddenNpc=make(10,10,2,10);hiddenNpc.HVM_ClassID='npc';hiddenNpc.cloak=true
hiddenBody=make(101,0,2,10,false);hiddenBody.HVM_BodyOwner=hiddenNpc
hiddenNpc.body=hiddenBody;hiddenNpc.HVM_BodySession={body=hiddenBody,linked=true}
unlinked=make(11,11,2,5);unlinked.HVM_ClassID='npc'
''')
server.execute((ROOT/"sv_spectate.lua").read_text("utf-8-sig"))
server.execute(r'''
local o=HVM.AdminSpectate
assert(permissions.hvm_admin_spectate.category=='Other'and permissions.hvm_admin_spectate.rank=='admin')
assert(commands.spectate and commands.unspectate and #commands.spectate.args==0 and commands.spectate.can_console_run==false)
assert(not o.Enable(ordinaryAdmin) and not o.Enable(otherDuty) and #net.sent==0)
hook.Run('PlayerDeath',human);hook.Run('PlayerSpawn',human);assert(#net.sent==0)
commands.spectate.on_execute(viewer)
assert(#net.sent==1 and net.sent[1].p==viewer and net.sent[1].values[2]==true)
local p=net.sent[1].values
assert(p[3]==true and p[4]==3)
-- Closest 3: ordinary player, human, and actual NPC body; never its proxy.
assert(p[5]==2 and p[6]==2 and p[7]==2 and p[8]==false and p[9]==1)
local second=5+16
assert(p[second+9]=='vip' and p[second+10]==false and p[second+11]==75 and p[second+12]==25)
assert(p[14]=='admin' and p[15]==true)
local third=5+2*16
assert(p[third]==4 and p[third+1]==100 and p[third+2]==4 and p[third+3]==true and p[third+4]==2)
assert(p[third+6]=='Huggy' and p[third+8]=='STEAM_0:1:4')
assert(p[third+11]==350 and p[third+12]==0)
npc.HVM_BodySession.Armor=17.5;o.Tick()
p=net.sent[#net.sent].values;assert(p[third+12]==18)
npc.HVM_BodySession.Armor=0;p=net.sent[1].values
assert(p[third+14].x==100 and p[third+15].x==260)
HVM.Config.Administration.Spectate.MaxTargets=64
o.Tick();p=net.sent[#net.sent].values
assert(p[4]==4) -- other duty included; hidden/dead/far/pending/unlinked excluded
HVM.Config.Administration.Spectate.ShowGaze=false
o.Tick();p=net.sent[#net.sent].values;assert(p[3]==false and #p==4+4*14)
viewer.perm=false;o.Tick();assert(net.sent[#net.sent].values[2]==false and not o.Viewers[viewer])
local sent=#net.sent;o.Tick();assert(#net.sent==sent)
viewer.perm=true;assert(o.Enable(viewer))
viewer.team=1;HVM.Events.Emit('AdminDutyChanged',viewer,false)
assert(not o.Viewers[viewer] and net.sent[#net.sent].values[2]==false)
viewer.team=3;assert(o.Enable(viewer));hook.Run('PlayerDeath',viewer)
assert(not o.Viewers[viewer])
assert(o.Enable(viewer));viewer.perm=false;hook.Run('SAM.ChangedPlayerRank',viewer)
assert(not o.Viewers[viewer])
viewer.perm=true;assert(o.Enable(viewer));viewer.uid=99;o.Tick();assert(not o.Viewers[viewer])
viewer.uid=1;assert(o.Enable(viewer));commands.unspectate.on_execute(viewer);assert(not o.Viewers[viewer])
assert(o.Enable(viewer));hook.Run('PlayerDisconnected',viewer);assert(not o.Viewers[viewer])
local count=#net.sent;o.Disable(viewer);assert(#net.sent==count+1 and net.sent[#net.sent].values[2]==false)
-- Only explicit extended+spectate+mode permission authorizes outside duty.
ordinaryAdmin.mode=true;ordinaryAdmin.extended=false
assert(not o.Enable(ordinaryAdmin))
ordinaryAdmin.extended=true;assert(o.Enable(ordinaryAdmin))
assert(ordinaryAdmin.team==1 and ordinaryAdmin.alive and net.sent[#net.sent].p==ordinaryAdmin)
ordinaryAdmin.extended=false;o.Tick();assert(not o.Viewers[ordinaryAdmin])
ordinaryAdmin.extended=true;ordinaryAdmin.perm=false;assert(not o.Enable(ordinaryAdmin))
ordinaryAdmin.perm=true;ordinaryAdmin.rec={Status="selecting_monster"};assert(not o.Enable(ordinaryAdmin))
ordinaryAdmin.rec=nil;ordinaryAdmin.team=TEAM_SPECTATOR;ordinaryAdmin.alive=false
assert(not o.Enable(ordinaryAdmin));ordinaryAdmin.free=true;ordinaryAdmin.missingBody=true;assert(o.Enable(ordinaryAdmin))
ordinaryAdmin["HVM.Round.Blackout"]=true;assert(not o.Enable(ordinaryAdmin));ordinaryAdmin["HVM.Round.Blackout"]=false;ordinaryAdmin.missingBody=false;assert(o.Enable(ordinaryAdmin))
ordinaryAdmin.free=false;o.Tick();assert(not o.Viewers[ordinaryAdmin])
ordinaryAdmin.team=1;ordinaryAdmin.alive=true;ordinaryAdmin.restricted=true;assert(not o.Enable(ordinaryAdmin))
ordinaryAdmin.restricted=false;ordinaryAdmin.HVM_DutyRestrictedReturn={};assert(not o.Enable(ordinaryAdmin))
ordinaryAdmin.HVM_DutyRestrictedReturn=nil;ordinaryAdmin.mode=false;assert(not o.Enable(ordinaryAdmin))
assert(not hook.events.SetupPlayerVisibility and not next(net.receivers))
''')
print("PASS: duty + permission gate, SAM command descriptors, private bounded snapshots, actual NPC identity/gaze, cloak/pending/dead/far exclusion, duty exit/death/revoke/reconnect")

client=LuaRuntime(unpack_returned_tuples=True)
client.execute("SERVER=false CLIENT=true")
client.execute(common)
client.execute((ROOT/"sh_duty.lua").read_text("utf-8-sig"))
client.execute((ROOT/"sh_spectate.lua").read_text("utf-8-sig"))
client.execute(r'''
function LocalPlayer()return viewer end
screenW=1920
function ScrW()return screenW end
function ScrH()return 1080 end
TEXT_ALIGN_TOP=0;TEXT_ALIGN_CENTER=1
gui={IsGameUIVisible=function()return false end}
haloCalls={}
halo={Add=function(entities,col,bx,by,passes,additive,ignoreZ)
 assert(ignoreZ==true and passes==1);haloCalls[#haloCalls+1]=entities
end}
labels={};lineCount=0;lastHumanLine=nil;markers={};sizeReads=0
surface={CreateFont=function()end,SetFont=function()end,GetTextSize=function(s)sizeReads=sizeReads+1;return #s*6,14 end,
 SetDrawColor=function()end,DrawRect=function()end,DrawOutlinedRect=function(x,y,w,h)if w==6 and h==6 then markers[#markers+1]=x+3 end end,
 DrawLine=function(x,y,bx,by)lineCount=lineCount+1;if x>=140 and x<=160 or x>=600 and x<=610 then lastHumanLine={x=x,y=y,bx=bx,by=by} end end}
draw={RoundedBox=function()end,SimpleText=function(s)labels[#labels+1]=s end,SimpleTextOutlined=function()end}
human=make(3,3,1,150)
npc=make(4,4,2,1);npc.nodraw=true
body=make(100,0,2,250,false);npc.body=body
cloak=make(6,6,3,350);cloak.cloak=true
stale=make(12,99,1,400)
local humanX,aimX,aimY=150,160,0
function packet(gaze,newX,dx,dy)
 humanX=newX or humanX;aimX=dx or aimX;aimY=dy or aimY
 net.read={true,gaze,5}
 local function add(owner,body,uid,managed,team,name,x)
  local r={owner,body,uid,managed,team,name,'class','team','STEAM_0:1:'..uid,uid==3 and 'vip' or 'user',false,uid==3 and 75 or 350,uid==3 and 25 or 0,Vector(x,300,10)}
  if gaze then r[#r+1]=Vector(x,320,10);r[#r+1]=Vector(x+(uid==3 and aimX or 160),320+(uid==3 and aimY or 0),10)end
  for _,v in ipairs(r)do net.read[#net.read+1]=v end
 end
 add(3,3,3,false,1,'human',humanX)
 add(4,100,4,true,2,'npc',250)
 add(7,7,7,false,1,'far projected',350)
 add(6,6,6,false,3,'cloaked',450)
 add(12,12,12,false,1,'stale reused index',550)
 net.receivers['HVM.AdminSpectate.SnapshotV2']()
end
function has(s)for _,v in ipairs(labels)do if v==s then return true end end return false end
''')
client.execute((ROOT/"cl_spectate.lua").read_text("utf-8-sig"))
client.execute(r'''
local o=HVM.AdminSpectate
assert(commands.spectate and commands.unspectate and permissions.hvm_admin_spectate.category=='Other')
packet(true);assert(o.IsActive())
hook.Run('PreDrawHalos');assert(#haloCalls==2)
local found={}
for _,group in ipairs(haloCalls)do for _,body in ipairs(group)do found[body:EntIndex()]=true end end
assert(found[3] and found[100] and not found[4] and not found[7] and not found[6] and not found[12])
hook.Run('HUDPaint')
assert(has('human') and has('npc')and has('far projected')and not has('cloaked')and not has('stale reused index'))
assert(lineCount==3 and has('vip') and has('HP 75  |  Броня 25'))
assert(sizeReads==15) -- 3 visible labels, 5 measurements each
hook.Run('HUDPaint');assert(sizeReads==15) -- repeated frame reuses snapshot layout
screenW=250;hook.Run('HUDPaint');assert(sizeReads>15) -- max width change invalidates visible cache
screenW=1920;hook.Run('HUDPaint')
assert(lastHumanLine.bx==310 and lastHumanLine.by==320)
now=.1;packet(true,150,0,160);hook.Run('HUDPaint');assert(lastHumanLine.bx==310)
now=.225;hook.Run('HUDPaint');assert(lastHumanLine.bx>220 and lastHumanLine.bx<300 and lastHumanLine.by>390)
now=.36;hook.Run('HUDPaint');assert(lastHumanLine.bx==150 and lastHumanLine.by==480)
now=.4;packet(true,605,160,0);hook.Run('HUDPaint');assert(lastHumanLine.x==605 and lastHumanLine.bx==765) -- teleport snaps
now=.45;human.cloak=true;packet(true,150,0,160);labels={};hook.Run('HUDPaint');assert(not has('human'))
now=.5;human.cloak=false;packet(true,150,0,160);hook.Run('HUDPaint');assert(lastHumanLine.bx==150 and lastHumanLine.by==480) -- no interpolation across hidden
-- Label anchors are independently smoothed with gaze disabled, in world space.
local function marker_at(x)
 for _,v in ipairs(markers)do if math.abs(v-x)<.01 then return true end end
 return false
end
now=.55;packet(false,190);markers={};hook.Run('HUDPaint');assert(marker_at(150) and not marker_at(190))
now=.675;markers={};hook.Run('HUDPaint');assert(marker_at(170))
now=.81;markers={};hook.Run('HUDPaint');assert(marker_at(190))
now=.85;packet(false,605);markers={};hook.Run('HUDPaint');assert(marker_at(605) and not marker_at(190))
body.dormant=true;haloCalls={};hook.Run('PreDrawHalos')
assert(#haloCalls==1 and haloCalls[1][1]==human)
now=2;labels={};haloCalls={};hook.Run('Think');hook.Run('HUDPaint');hook.Run('PreDrawHalos')
assert(not o.IsActive() and #labels==0 and #haloCalls==0)
packet(false);labels={};lineCount=0;lastHumanLine=nil;hook.Run('HUDPaint')
assert(has('far projected') and lineCount==0)
viewer.perm=false;hook.Run('Think');packet(true);labels={};haloCalls={};hook.Run('HUDPaint');hook.Run('PreDrawHalos')
assert(not o.IsActive() and #labels==0 and #haloCalls==0)
viewer.perm=true;packet(true);viewer.team=1;hook.Run('Think');assert(not o.IsActive())
packet(true);assert(not o.IsActive())
viewer.team=3;packet(true);viewer.alive=false;hook.Run('Think');assert(not o.IsActive())
viewer.alive=true;packet(true);net.read={false};net.receivers['HVM.AdminSpectate.SnapshotV2']();assert(not o.IsActive())
viewer.team=1;viewer.mode=true;viewer.extended=true;packet(true);assert(o.IsActive())
viewer.extended=false;hook.Run('Think');assert(not o.IsActive())
viewer.extended=true;viewer["HVM.Round.Status"]="waiting_monster";packet(true);assert(not o.IsActive())
viewer["HVM.Round.Status"]="";viewer.team=TEAM_SPECTATOR;viewer.alive=false;viewer.free=true
packet(true);assert(o.IsActive());viewer.free=false;hook.Run('Think');assert(not o.IsActive())
assert(not hook.events.CalcView and not hook.events.SetupPlayerVisibility)
''')
print("PASS: official halo batches for matching transmitted identities, projected dormant targets, 2D gaze, stale/cloaked hidden, no camera/PVS override, timeout and local permission/duty/death clear")

