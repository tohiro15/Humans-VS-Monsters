"""Optional mounted animation sequences: both realms, native fallback and cache lifecycle."""
from pathlib import Path
from lupa.lua51 import LuaRuntime
ROOT=Path(__file__).resolve().parents[1]/"gamemode"
for server in (True,False):
    lua=LuaRuntime(unpack_returned_tuples=True)
    lua.globals().SERVER=server
    lua.globals().CLIENT=not server
    lua.execute(r'''
HVM={Constants={Team={HUMANS=1}},Config={Rounds={Enabled=true,Downed={Enabled=true,Animation={Enabled=true,IdleSequence="wos_l4d_idle_incap_pistol",CrawlSequence="wos_l4d_incap_crawl",ReviveSequence="wos_l4d_heal_incap_crouching"}}}},Round={},AdminDuty={}}
MOVETYPE_WALK=2 ACT_INVALID=-1 now=100; phase="active"
function CurTime() return now end
function IsValid(p) return type(p)=="table" and p.valid~=false end
function HVM.Round.IsActive() return phase=="active" end
function HVM.Round.GetState() return {Phase=phase} end
HVM.Round.Downed={IsDowned=function(p) return p.authoritative end,IsReviving=function(p) return p.authoritative end}
HVM.AdminDuty.IsNonCombatant=function(p) return p.duty end
HVM.AdminDuty.IsRestricted=function(p) return p.restricted end
hook={}; hooks={};function hook.Add(e,n,f) hooks[e]=f end
local pm={};pm.__index=pm
function player() return setmetatable({team=1,alive=true,participant=true,status="downed",downed=true,reviving=false,authoritative=true,model="human",ground=true,mt=2,lookups=0,writes=0,ready="",seq={wos_l4d_idle_incap_pistol=0,wos_l4d_incap_crawl=2,wos_l4d_heal_incap_crouching=3},durations={[0]=1,[2]=1,[3]=1}},pm) end
function pm:IsPlayer() return true end
function pm:Alive() return self.alive end
function pm:Team() return self.team end
function pm:GetNW2Bool(k) return ({["HVM.Round.Downed"]=self.downed,["HVM.Round.Reviving"]=self.reviving,["HVM.Round.Participant"]=self.participant})[k] end
function pm:GetNW2String(k) if k=="HVM.Round.DownedAnimationReady" then return self.ready end;return self.status end
function pm:SetNW2String(k,v) assert(k=="HVM.Round.DownedAnimationReady");self.ready=v;self.writes=self.writes+1 end
function pm:InVehicle() return self.vehicle end
function pm:GetMoveType() return self.mt end
function pm:OnGround() return self.ground end
function pm:GetVelocity() return {x=0,y=0} end
function pm:GetModel() return self.model end
function pm:LookupSequence(n) self.lookups=self.lookups+1;return self.seq[n] or -1 end
function pm:SequenceDuration(n) return self.durations[n] end
function pm:GetSequenceName(n) for name,id in pairs(self.seq) do if id==n then return name end end;return "unknown" end
function pose(p,speed,noAck)
 if CLIENT and not noAck then
  p.ready=p.model.."|wos_l4d_idle_incap_pistol|wos_l4d_incap_crawl|wos_l4d_heal_incap_crouching"
 end
 local a,b=hooks.CalcMainActivity(p,{x=speed or 0,y=0}); if b~=nil then assert(a==-1) end;return b
end
    ''')
    lua.execute((ROOT/"rounds/sh_round_downed_animation.lua").read_text(encoding="utf-8"))
    lua.execute(r'''
p=player(); if CLIENT then assert(pose(p,0,true)==nil and p.lookups==0) end
assert(pose(p)==0); local stable=p.ready; assert(pose(p,20,true)==2); assert(pose(p,5,true)==0);assert(p.ready==stable)
if SERVER then assert(p.ready=="human|wos_l4d_idle_incap_pistol|wos_l4d_incap_crawl|wos_l4d_heal_incap_crouching" and p.writes==1) end
for i=1,300 do assert(pose(p,20)==2) end; assert(p.lookups==(SERVER and 3 or 2))
if SERVER then assert(p.writes==1) end
p.downed=false;p.status="alive";p.reviving=true;assert(pose(p,0,true)==3);assert(p.lookups==3)
p.reviving=false;assert(pose(p)==nil);if SERVER then assert(p.ready=="") end;p.downed=true;p.status="downed"
for _,key in ipairs({"participant","alive","ground"}) do p[key]=false;assert(pose(p)==nil,key);p[key]=true end
for _,key in ipairs({"duty","restricted","vehicle"}) do p[key]=true;assert(pose(p)==nil,key);p[key]=false end
p.team=2;assert(pose(p)==nil);p.team=1;p.status="withdrawn";assert(pose(p)==nil);p.status="downed"
p.mt=8;assert(pose(p)==nil);p.mt=2;phase="finished";assert(pose(p)==nil);phase="active"
if SERVER then p.authoritative=false;assert(pose(p)==nil);p.authoritative=true end
HVM.Config.Rounds.Downed.Animation.Enabled=false;assert(pose(p)==nil);HVM.Config.Rounds.Downed.Animation.Enabled=true
-- missing or zero-length lookup never forces a sequence; late mounts recover.
p.model="missing";p.seq={};assert(pose(p)==nil);local count=p.lookups;for i=1,300 do assert(pose(p)==nil) end;assert(p.lookups==count)
p.seq.wos_l4d_idle_incap_pistol=9;p.durations[9]=0;now=101;assert(pose(p)==nil);p.durations[9]=0.5;now=102;assert(pose(p)==9)
-- DynaBase rebuild on the same player model: positive expiration revalidates.
p.seq.wos_l4d_idle_incap_pistol=10;p.seq.other=9;p.durations[10]=1;assert(pose(p)==10)
-- Old readiness for another model must not trigger the client pose.
if CLIENT then p.model="other";assert(pose(p,0,true)==nil);p.model="missing" end
p.HVM_SpawnSerial=1;p.seq.wos_l4d_idle_incap_pistol=11;p.durations[11]=1;assert(pose(p)==11)
hooks.EntityRemoved(p);p.seq.wos_l4d_idle_incap_pistol=12;p.durations[12]=1;assert(pose(p)==12)
p.downed=false;assert(pose(p)==nil)
if SERVER then assert(p.ready=="");p.downed=true;pose(p);hooks.PlayerDeath(p);assert(p.ready=="");pose(p);hooks.PlayerSpawn(p);assert(p.ready=="") end
    ''')
    if not server:
        lua.execute(r'''
local vmt={};vmt.__index=vmt;function Vector(x,y,z)return setmetatable({x=x,y=y,z=z},vmt)end
function vmt.__add(a,b)return Vector(a.x+b.x,a.y+b.y,a.z+b.z)end
local p=player();now=100;p.ready="human|wos_l4d_idle_incap_pistol|wos_l4d_incap_crawl|wos_l4d_heal_incap_crouching"
p.wave=0;p.activeSequence=0;p.boneWrites={};p.adds=0;p.removes=0
function p:GetVelocity()return Vector(self.wave,0,0)end
function p:GetSequence()return self.activeSequence end
function p:LookupBone(n)assert(n=="ValveBiped.Bip01_Spine2");return 2 end
function p:GetBoneCount()return 6 end
function p:GetBoneParent(i)return ({[0]=-1,[1]=0,[2]=1,[3]=2,[4]=0,[5]=2})[i]end
function p:GetBoneName(i)return i==5 and "__INVALIDBONE__" or "bone"..i end
function p:GetBoneMatrix(i)
 local m={t=Vector(0,0,i)};function m:GetTranslation()return self.t end;function m:SetTranslation(t)self.t=t end;return m
end
function p:SetBoneMatrix(i,m)assert(i==2 or i==3);self.boneWrites[i]=m.t.z end
function p:AddCallback(event,fn)assert(event=="BuildBonePositions" and not self.breath);self.breath=fn;self.adds=self.adds+1;return 7 end
function p:RemoveCallback(event,id)assert(event=="BuildBonePositions" and id==7);self.breath=nil;self.removes=self.removes+1 end
assert(pose(p,0,true)==0 and p.adds==1 and p.breath)
for i=1,300 do assert(pose(p,0,true)==0) end;assert(p.adds==1)
local old=p.breath;old(p,6);local a=p.boneWrites[2];assert(a>=2 and a<=2.42 and p.boneWrites[3]>3 and not p.boneWrites[5])
now=100.8;p.boneWrites={};old(p,6);local b=p.boneWrites[2];assert(a~=b and b>=2 and b<=2.42 and math.abs(p.boneWrites[3]-b-1)<.00001)
-- Fresh skeleton rebuild: no additive drift between invocations.
old(p,6);assert(p.boneWrites[2]==b)
p.wave=20;p.activeSequence=2;assert(pose(p,20,true)==2 and p.removes==1 and not p.breath);p.boneWrites={};old(p,6);assert(next(p.boneWrites)==nil)
p.wave=0;p.activeSequence=0;assert(pose(p,0,true)==0 and p.adds==2);p.downed=false;hooks.Think();assert(p.removes==2 and not p.breath)
p.downed=true;pose(p,0,true);assert(p.breath);phase="finished";hooks.Think();assert(not p.breath and p.removes==3);phase="active"
-- Missing local or server sequence never applies breathing to a fallback.
p.ready="";assert(pose(p,0,true)==nil and not p.breath);p.ready="human|wos_l4d_idle_incap_pistol|wos_l4d_incap_crawl|wos_l4d_heal_incap_crouching";p.seq.wos_l4d_idle_incap_pistol=nil;assert(pose(p,0,true)==nil and not p.breath)
        ''')
        print("PASS: client render-only breathing, bounded torso movement, invalid-bone skip, no drift and cleanup on crawl/revive/phase/fallback")
    print("PASS: " + ("server" if server else "client") + " loop pose, native fallback, flags, model and late-mount cache")
