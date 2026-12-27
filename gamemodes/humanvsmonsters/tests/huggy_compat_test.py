"""HVM-only Huggy adapter, native R bind, private snapshots and cleanup."""
from pathlib import Path
from lupa.lua51 import LuaRuntime
ROOT=Path(__file__).resolve().parents[3]
source=(ROOT/'addons/hvm_huggy_compat/lua/autorun/hvm_huggy_compat.lua').read_text(encoding='utf8')
lua=LuaRuntime()
lua.execute(r"""
SERVER=true CLIENT=false
function AddCSLuaFile()end
function IsValid(x)return type(x)=='table' and not x.invalid end
function isfunction(x)return type(x)=='function'end
function math.Clamp(x,lo,hi)return math.min(hi,math.max(lo,x))end
function table.Copy(x)local out={}for k,v in pairs(x)do out[k]=v end return out end
now=100 state={Phase='preparation',Round=2,EndsAt=500}
function CurTime()return now end
engine={ActiveGamemode=function()return 'humanvsmonsters'end}
function Vector(x,y,z)return {x=x,y=y,z=z,DistToSqr=function(a,b)return (a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2 end}end
local function actor(id,team)
 local p={id=id,team=team,position=Vector(id,0,0)}
 function p:IsPlayer()return true end function p:Alive()return not self.dead end
 function p:Team()return self.team end function p:IsBot()return self.bot or false end
 function p:UserID()return self.id end function p:GetPos()return self.position end
 function p:GetNoDraw()return self.hidden or false end
 function p:GetModel()return 'models/player/odessa.mdl' end function p:GetAngles()return {y=45}end
 function p:GetSequence()return 3 end function p:GetCycle()return .5 end function p:GetSkin()return 0 end
 p.rec={Ply=p,Team=team,Status='alive'};return p
end
owner=actor(1,2) human=actor(2,1) admin=actor(3,1) admin.restricted=true
other=actor(4,2) dead=actor(5,1)dead.dead=true
function body_for(p)
 local b={PossessionBinds={},audio={},IsCrouching=function(self)return self.crouch end}
 function b:GetClass()return 'npc_drg_huggy_wuggy'end
 function b:IsMarkedForDeletion()return false end
 function b:IsRunning()return true end function b:OnUpdateSpeed()return 123 end
 function b:GetPos()return Vector(0,0,0)end
 function b:ToCrouch()self.crouch=true;self.RunAnimation='charge'end
 function b:SetSpeed(v)self.desiredSpeed=v end
 function b:UnCrouch()self.crouch=false end
 function b:EmitSound(name,level,pitch,volume)table.insert(self.audio,{name,level,pitch,volume})end
 function b:StopSound(name)self.stopped=(self.stopped or 0)+1 end
 p.body=b;p.HVM_BodySession={linked=true};return b
end
body=body_for(owner)
HVM={Classes={ForPlayer=function()return {Team=1,Model='models/player/odessa.mdl'}end},Constants={Team={HUMANS=1,MONSTERS=2}},Monsters={GetBody=function(p)return p.body end,HasRoom=function()return true end},AdminDuty={IsRestricted=function(p)return p.restricted end},Round={GetState=function()stateReads=(stateReads or 0)+1;return state end,CanCombat=function(p)return state.Phase=='active' and not p.restricted end,GetParticipant=function(p)return p.rec end}}
player={Iterator=function()return ipairs({owner,human,admin,other,dead})end}
util={AddNetworkString=function()end};packets={};local wire
net={Start=function(name)wire={name}end,Send=function(p)table.insert(packets,{target=p,wire=wire})end}
for _,name in ipairs({'Bool','UInt','Float','Entity','Vector','String'})do net['Write'..name]=function(v)table.insert(wire,v)end end
hooks={};hook={Add=function(_,id,f)hooks[id]=f end}
tick=nil;timer={Create=function(_,_,_,f)tick=f end}
file={Exists=function()return true end};IN_RELOAD=16;POSSESSION_MOVE_ANALOG=2;POSSESSION_MOVE_1DIR=1;POSSESSION_MOVE_CUSTOM=3
registries={NPC={},DrGBaseNextbots={}}
for _,r in pairs(registries)do for _,c in ipairs({'npc_drg_huggy_wuggy','npc_drg_huggy_cwoody','npc_drg_huggy_elmo','npc_drg_huggy_squid','other'})do r[c]={Class=c,Category='native'}end end
list={GetForEdit=function(n)return registries[n]end}
""")
lua.execute(source)
lua.execute(r"""
local c=HVMHuggyCompat;local cls={EntityClass='npc_drg_huggy_wuggy',Huggy={EchoCooldown=60,EchoDuration=5,EchoRange=0}}
hooks['HVM.Huggy.CompatMenu']()
for _,r in pairs(registries)do assert(r.npc_drg_huggy_wuggy.Category=='HVM' and not r.npc_drg_huggy_elmo and not r.npc_drg_huggy_cwoody and not r.npc_drg_huggy_squid and r.other)end
c.Configure(body,owner,cls,owner.HVM_BodySession)
assert(body.PossessionMovement==1 and body.MaxYawRate==420 and body.WalkSpeed==190 and body.SpawnHealth==2000 and body.Acceleration==2200 and body.Deceleration==2600 and body.HVMFootstepsEnabled==false)
body:ToCrouch();assert(not body:IsRunning() and body.RunAnimation=='crawl' and body:OnUpdateSpeed()==100 and body.desiredSpeed==100)
body:OnSpawn();body:OnNewEnemy();assert(#body.audio==0)
body:EmitSound('player/footsteps/metalgrate1.wav',400,75);assert(body.audio[1][1]=='physics/body/body_medium_impact_hard1.wav' and body.audio[1][2]==75)
body.audio={};local bind=body.PossessionBinds[IN_RELOAD][1].onkeypressed
bind(body);assert(#packets==0);tick();assert(#body.audio==0)
state.Phase='active';tick();assert(#body.audio==1 and body.audio[1][2]==75)
assert(#packets==1 and packets[1].target==owner and packets[1].wire[6]==0)
bind(body);assert(#packets==2 and packets[2].target==owner and packets[2].wire[6]==1 and packets[2].wire[7]==human and packets[2].wire[8]==human.id and packets[2].wire[11]=='models/player/odessa.mdl' and packets[2].wire[12]==3)
for i=1,10 do bind(body) end assert(#packets==2)
now=101;stateReads=0;tick();assert(stateReads==1);assert(#packets==3 and #body.audio==1)
human.rec.Status='downed';tick();assert(packets[#packets].wire[6]==0)
now=106;tick();assert(packets[#packets].wire[5]==0 and packets[#packets].wire[6]==0)
state.Phase='finished';tick();assert(packets[#packets].wire[2]==false and body.stopped==1);tick();assert(body.stopped==1)
state.Phase='active';state.Round=3;now=200;owner.restricted=true;bind(body);assert(packets[#packets].wire[2]==false)
owner.restricted=false;tick();bind(body);assert(packets[#packets].wire[3]==3)
owner.HVM_BodySession={linked=true};tick();assert(packets[#packets].wire[2]==false)
-- Explicit local choice exposes only the selected HVM NPC and uses its sound namespace.
local selected="npc_drg_hvm_huggy_wuggy"
HVM.Classes.Get=function()return {EntityClass=selected}end;scripted_ents={GetStored=function()return {}end}
hooks['HVM.Huggy.CompatMenu']()
for _,r in pairs(registries)do assert(r[selected] and r[selected].Category=='HVM' and not r.npc_drg_huggy_wuggy and r.other) end
selected="npc_drg_huggy_wuggy";hooks['HVM.Huggy.CompatMenu']()
for _,r in pairs(registries)do assert(r[selected] and not r.npc_drg_hvm_huggy_wuggy)end
selected="npc_drg_hvm_huggy_wuggy";state.Round=4;state.Phase='active';now=250;human.rec.Status='alive'
body=body_for(owner);function body:GetClass()return selected end
body.HVMStablePossession=true;body.PossessionControls=function()end
HVMHuggyCompat.Configure(body,owner,{EntityClass=selected,Huggy={}},owner.HVM_BodySession)
assert(body.PossessionMovement==POSSESSION_MOVE_CUSTOM and body.HVMApproachDistance==128 and not body.HVMFootstepsEnabled)
tick();assert(#body.audio==1 and body.audio[1][1]=='hvm/huggy/intro_mono.wav')
body.PossessionBinds[IN_RELOAD][1].onkeypressed(body);assert(packets[#packets].target==owner and packets[#packets].wire[7]==human)
state.Phase='mapvote';tick();assert(body.stopped==1 and packets[#packets].wire[2]==false)
-- A bot-owned autonomous physical body emits the same one-shot intro at hunt start;
-- echo remains unavailable to bots and subsequent ticks cannot re-trigger it.
owner.bot=true;state.Round=5;state.Phase='preparation';now=300
body=body_for(owner);function body:GetClass()return selected end
HVMHuggyCompat.Configure(body,owner,{EntityClass=selected,Huggy={IntroSoundLevel=80,IntroVolume=.65}},owner.HVM_BodySession)
local sent=#packets;tick();assert(#body.audio==0)
state.Phase='active';file.Exists=function()return false end;tick();assert(#body.audio==0)
file.Exists=function()return true end;tick();assert(#body.audio==1 and body.audio[1][1]=='hvm/huggy/intro_mono.wav' and body.audio[1][2]==80 and body.audio[1][4]==.65)
now=301;tick();assert(#body.audio==1 and #packets==sent)
state.Phase='finished';tick();assert(body.stopped==1)

""")
# Mock client 3D rendering/PVS: real halo for transmitted players and bounded
# temporary model only for distant targets, not a 2D screen-space marker.
client=LuaRuntime()
client.execute(r"""
SERVER=false CLIENT=true
function IsValid(x)return type(x)=='table' and not x.invalid end
function Color(...)return {...}end function Angle(p,y,r)return {p=p,y=y,r=r}end
function CreateMaterial(n,shader,params)assert(shader=='UnlitGeneric' and params['$basetexture']=='color/white' and params['$model']=='1');return n end function math.Clamp(v,a,b)return math.max(a,math.min(b,v))end
function math.AngleDifference(a,b)return (a-b+180)%360-180 end
function Vector(x,y,z)return {x=x,y=y,z=z,DistToSqr=function(a,b)return (a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2 end}end
function LerpVector(t,a,b)return Vector(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t,a.z+(b.z-a.z)*t)end
now=100;rt=100;state={Round=2,Phase='active',EndsAt=300};function CurTime()return now end function RealTime()return rt end
engine={ActiveGamemode=function()return 'humanvsmonsters'end}
body={GetClass=function()return 'npc_drg_huggy_wuggy'end}
owner={team=2,alive=true};function owner:IsPlayer()return true end function owner:Alive()return self.alive end function owner:Team()return self.team end
function owner:GetNW2String()return 'alive'end function LocalPlayer()return owner end
human={team=1,uid=2};function human:IsPlayer()return true end function human:IsDormant()return self.dormant end function human:Alive()return true end function human:Team()return self.team end function human:UserID()return self.uid end function human:GetNoDraw()return false end
HVM={Classes={List=function()return {{Team=1,Model='models/player/odessa.mdl'}}end},Constants={Team={HUMANS=1,MONSTERS=2}},Monsters={GetBody=function()return body end},Round={GetState=function()stateReads=(stateReads or 0)+1;return state end},AdminDuty={IsRestricted=function(p)return p.restricted end}}
local receiver;wire={};at=1;function pop()local v=wire[at];at=at+1;return v end
net={Receive=function(_,fn)receiver=fn end,ReadBool=pop,ReadUInt=pop,ReadFloat=pop,ReadEntity=pop,ReadVector=pop,ReadString=pop}
function packet(round,farModel,pos)wire={true,round,160,105,2,human,2,Vector(0,0,0),8192,'models/player/odessa.mdl',3,128,0,false,3,Vector(pos or 1,1,1),8192,farModel or 'models/player/odessa.mdl',3,128,0};at=1;receiver();assert(at==#wire+1)end
function clear()wire={false};at=1;receiver()end
hooks={HUDPaint=function()error('legacy 2D')end};hook={Add=function(event,id,f)hooks[event]=f end,Remove=function(event)hooks[event]=nil end}
gui={IsGameUIVisible=function()return false end};haloCount,models,drawn,removed=0,0,0,0
halo={Add=function(targets)haloCount=haloCount+#targets end};util={IsValidModel=function(n)return n=='models/player/odessa.mdl'end}
RENDERGROUP_OPAQUE=1;local ignored=false
cam={IgnoreZ=function(v)ignored=v end};local color={1,1,1};local blend=1;local override=nil;local light=false;render={SuppressEngineLighting=function(v)light=v end,MaterialOverride=function(v)override=v end,SetColorModulation=function(r,g,b)color={r,g,b}end,SetBlend=function(v)blend=v end}
function render_restored()return not ignored and not light and not override and blend==1 and color[1]==1 and color[2]==1 and color[3]==1 end
function ClientsideModel(model,group)
 assert(model=='models/player/odessa.mdl');models=models+1
 local e={};function e:SetNoDraw(v)assert(v)end function e:SetPos(p)self.pos=p end function e:SetAngles(a)self.angle=a end
 function e:SetSkin()end function e:SkinCount()return 1 end function e:GetSequenceCount()return 10 end
 function e:SetSequence(v)self.seq=v end function e:SetCycle(v)self.cycle=v end function e:SetPlaybackRate(v)assert(v==0)end
 function e:DrawModel()assert(ignored and not self.invalid and override=='HVM_Echo_Silhouette_V2' and color[1]>.8 and color[2]<.3 and color[3]<.4 and blend>.5 and light);drawn=drawn+1;lastModel=self end
 function e:Remove()self.invalid=true;removed=removed+1 end return e
end
""")
client.execute(source)
client.execute(r"""
local function render_frame()hooks.PreDrawHalos();hooks.PostDrawTranslucentRenderables(false,false)end
assert(not hooks.HUDPaint and HVMHuggyCompat.Cooldown()==nil and HVMHuggyCompat.GetEchoTargets()==nil)
assert(not stateReads,"no round copy for idle rendering")
packet(2);local cached,expires=HVMHuggyCompat.GetEchoTargets();assert(expires==105 and #cached==2 and cached==HVMHuggyCompat.GetEchoTargets() and cached[1].pos.x==0);render_frame();assert(haloCount==1 and drawn==1 and models==1 and lastModel.seq==3 and render_restored())
local remaining,active=HVMHuggyCompat.Cooldown();assert(remaining==60 and active)
render_frame();assert(models==1 and drawn==2) -- no new models each frame
rt=100.25;packet(2,nil,20);rt=100.375;render_frame();assert(models==1 and lastModel.pos.x>1 and lastModel.pos.x<20)
human.dormant=true;render_frame();assert(models==2) -- now actual dormant target gets 3D copy
human.dormant=false;human.restricted=true;render_frame();assert(removed==1)
packet(2,'models/unknown.mdl');render_frame();assert(removed==2 and models==2) -- unknown model not drawn
rt=101.2;hooks.Think();assert(not next(HVMHuggyCompat.EchoGhosts) and HVMHuggyCompat.GetEchoTargets()==nil);local _,a=HVMHuggyCompat.Cooldown();assert(not a)
rt=104;assert(HVMHuggyCompat.Cooldown()==nil)
rt=100;state.Round=3;packet(2);render_frame();assert(not next(HVMHuggyCompat.EchoGhosts))
packet(3);render_frame();assert(next(HVMHuggyCompat.EchoGhosts));owner.team=1;hooks.Think();assert(not next(HVMHuggyCompat.EchoGhosts) and HVMHuggyCompat.Cooldown()==nil)
owner.team=2;packet(3);render_frame();clear();assert(not next(HVMHuggyCompat.EchoGhosts))
packet(3);render_frame();state.Phase='mapvote';hooks.Think();assert(not next(HVMHuggyCompat.EchoGhosts))
state.Phase='active';state.Round=4;body.GetClass=function()return 'npc_drg_hvm_huggy_wuggy'end
packet(4);local remain,active=HVMHuggyCompat.Cooldown();assert(remain==60 and active);render_frame();assert(next(HVMHuggyCompat.EchoGhosts))
""")
# Shared config defaults to the original class; enable only in an explicit local run.
config=(ROOT/'gamemodes/humanvsmonsters/gamemode/config/classes/monsters/huggy_wuggy.lua').read_text('utf8')
import re
old=lua.execute(re.sub(r'local UseLocalHuggy = (?:true|false)', 'local UseLocalHuggy = false', config))
local=lua.execute(re.sub(r'local UseLocalHuggy = (?:true|false)', 'local UseLocalHuggy = true', config))
assert old['EntityClass']=='npc_drg_huggy_wuggy'
assert local['EntityClass']=='npc_drg_hvm_huggy_wuggy' and local['Model']=='models/hvm/huggy/hvm_huggy.mdl'
# Local candidate readiness must not rely on the removed original Workshop item.
lu=LuaRuntime();lu.execute(r"""
HVM={Monsters={}};DrGBase={};scripted_ents={GetStored=function(n)if n=='npc_drg_hvm_huggy_wuggy' then return {} end end,IsBasedOn=function(n,b)return n=='npc_drg_hvm_huggy_wuggy' and b=='drgbase_nextbot'end,GetMember=function()return true end}
util={IsValidModel=function(n)return n=='models/hvm/huggy/hvm_huggy.mdl'end}
""")
lu.execute((ROOT/'gamemodes/humanvsmonsters/gamemode/monsters/sh_providers.lua').read_text('utf8'))
lu.execute(r"""assert(HVM.Monsters.IsAvailable({Backend='drgbase',Adapter='generic',EntityClass='npc_drg_hvm_huggy_wuggy',Model='models/hvm/huggy/hvm_huggy.mdl'}));assert(not HVM.Monsters.IsAvailable({Backend='drgbase',Adapter='generic',EntityClass='npc_drg_huggy_wuggy',Model='models/mentrillum/poppyplaytime/gmod_port/huggywuggy.mdl'}))""")
print('Huggy compatibility server, movement, audio, private echo and native bind PASS')
