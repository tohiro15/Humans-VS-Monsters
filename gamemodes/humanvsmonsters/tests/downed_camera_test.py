"""Downed camera stays local, reversible and inside current traced hull."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]/"gamemode"
lua=LuaRuntime(unpack_returned_tuples=True)
lua.execute(r"""
CLIENT=true
now=0
function RealTime()return now end
function IsValid(x)return type(x)=="table" and not x.invalid end
function Color(...)return {...}end
function math.Clamp(n,a,b)return math.max(a,math.min(b,n))end
local vmt={};vmt.__index=vmt
function Vector(x,y,z)return setmetatable({x=x,y=y,z=z},vmt)end
function vmt.__add(a,b)return Vector(a.x+b.x,a.y+b.y,a.z+b.z)end
function vmt.__sub(a,b)return Vector(a.x-b.x,a.y-b.y,a.z-b.z)end
function vmt.__unm(a)return Vector(-a.x,-a.y,-a.z)end
function vmt.__mul(a,b)return Vector(a.x*b,a.y*b,a.z*b)end
function vmt:Length()return math.sqrt(self.x^2+self.y^2+self.z^2)end
origin=Vector(0,0,50);angles={Forward=function()return Vector(1,0,0)end}
p={team=1,alive=true,nw={["HVM.Round.Participant"]=true,["HVM.Round.Downed"]=false}}
function p:Team()return self.team end
function p:IsPlayer()return true end
function p:Alive()return self.alive end
function p:InVehicle()return self.vehicle end
function p:GetNW2Bool(k,d)if self.nw[k]==nil then return d end;return self.nw[k]end
function LocalPlayer()return p end
phase="active";body=nil
HVM={Config={Rounds={Enabled=true,Downed={Enabled=true}}},Constants={Team={HUMANS=1,MONSTERS=2}},Monsters={
 GetBody=function(owner)if owner==p then return body elseif owner==monsterOwner then return monsterBody end end,
 ResolvePlayer=function(ent)if ent==monsterBody then return monsterOwner end end},
 Round={GetState=function()return {Phase=phase}end,IsRestricted=function()return p.restricted end}}
hooks={};hook={Add=function(_,id,f)hooks[id]=f end}
MASK_SOLID=123;fraction=1;traces=0
local function actor(player,npc,nextbot)
 return {IsPlayer=function()return player end,IsNPC=function()return npc end,IsNextBot=function()return nextbot end}
end
ally=actor(true,false,false);monsterBody=actor(false,false,true)
monsterOwner={Team=function()return 2 end}
otherNPC=actor(false,true,false);prop=actor(false,false,false);door=actor(false,false,false)
local traceTable
util={TraceHull=function(info)
    traces=traces+1;last=info
    assert(info.start==origin and info.mask==MASK_SOLID and info.mins.x==-6 and info.maxs.z==6)
    assert(not traceTable or traceTable==info);traceTable=info
    assert(not info.filter(p) and not info.filter(ally) and not info.filter(monsterBody))
    assert(info.filter(otherNPC) and info.filter(prop) and info.filter(door))
    local actual=obstacle and info.filter(obstacle) and .12 or fraction
    return {Fraction=actual,Hit=actual<1,StartSolid=startsolid}
end}
function camera(dt)
 now=now+(dt or .05)
 return hooks["HVM.Round.DownedCamera"](p,origin,angles,90,4,10000)
end
""")
lua.execute((ROOT/"ui/cl_round_downed.lua").read_text("utf-8-sig"))
lua.execute(r"""
assert(not camera() and traces==0)
p.nw["HVM.Round.Downed"]=true
assert(camera()) -- already-active player blends out
local prior=0
for i=1,8 do
    local view=camera();local distance=(view.origin-origin):Length()
    assert(distance>=prior and distance<=108 and view.fov==90 and view.znear==4 and view.zfar==10000)
    prior=distance
end
assert(prior>100)
obstacle=ally;assert((camera().origin-origin):Length()>100)
obstacle=monsterBody;assert((camera().origin-origin):Length()>100)
obstacle=prop;assert((camera().origin-origin):Length()<14)
obstacle=nil;for i=1,10 do camera() end
-- New wall cuts the path immediately, even after a huge render delta.
fraction=.2;local v=camera(10)
assert((v.origin-origin):Length()<=22 and v.origin.x>=last.endpos.x*.2-.0001)
fraction=1;local expanded=camera()
assert((expanded.origin-origin):Length()>22 and (expanded.origin-origin):Length()<60)
-- Current eye origin moves; never interpolate old world positions.
origin=Vector(500,500,40);fraction=.1
v=camera();assert(last.start==origin and (v.origin-origin):Length()<=10.8 and not v.drawviewer)
startsolid=true;assert(not camera());startsolid=false;fraction=1
for i=1,10 do camera() end
-- Successful revive reverses downed presentation smoothly, then releases
-- CalcView completely. It never keeps a stale override in another life.
p.nw["HVM.Round.Downed"]=false;v=camera()
assert(v and (v.origin-origin):Length()<108)
for i=1,8 do v=camera() end
assert(not v)
p.nw["HVM.Round.Downed"]=true;camera();camera()
p.alive=false;assert(not camera());p.alive=true;assert(not camera())
p.team=1002;assert(not camera());p.team=1
body={};assert(not camera());body=nil
p.restricted=true;assert(not camera());p.restricted=false
HVM.TeamPicker={IsOpen=true};assert(not camera());HVM.TeamPicker=nil
phase="finished";assert(not camera());phase="active"
assert(not camera())
""")
print("PASS: traced downed third-person camera, smooth return, obstruction clamp and role/body resets")
