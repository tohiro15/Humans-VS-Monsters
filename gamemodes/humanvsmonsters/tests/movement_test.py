"""Shared predicted cap only on self-propelled horizontal jumps."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]/"gamemode"
lua=LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
MOVETYPE_WALK=2 MOVETYPE_NOCLIP=8 IN_JUMP=2
function IsValid(x) return type(x)=='table' and not x.invalid end
function isnumber(x) return type(x)=='number' end
now=0;function CurTime() return now end
function math.Clamp(x,a,b) return math.max(a,math.min(b,x)) end
function Vector(x,y,z) return {x=x,y=y,z=z} end
p={class={Backend='player'},side=1,ground=true,move=MOVETYPE_WALK}
function p:Alive() return not self.dead end
function p:Team() return self.side end
function p:GetMoveType() return self.move end
function p:InVehicle() return self.vehicle==true end
function p:WaterLevel() return self.water or 0 end
function p:OnGround() return self.ground end
function p:GetRunSpeed() return 400 end
HVM={Config={},Teams={IsPlayableTeam=function(t)return t==1 or t==2 end},
 Classes={ForPlayer=function(p)return p.class end},Monsters={GetBody=function(p)return p.body end}}
hooks={};hook={Add=function(event,id,f) hooks[event]=f end}
mv={}
function mv:GetVelocity() return self.vel end
function mv:SetVelocity(v) self.vel=v end
function mv:KeyDown(key) assert(key==IN_JUMP);return self.jump==true end
function mv:GetForwardSpeed() return self.forward or 0 end
function mv:GetSideSpeed() return self.side or 0 end
function mv:GetMoveAngles() return {y=0} end
function sample(before,after,ground,jump,forward,side)
 p.ground=ground;mv.jump=jump;mv.vel=before
 mv.forward=forward==nil and 400 or forward;mv.side=side or 0
 hooks.SetupMove(p,mv);setupVelocity=mv.vel
 mv.vel=after;hooks.FinishMove(p,mv);return mv.vel
end
function speed(v) return math.sqrt(v.x*v.x+v.y*v.y) end
''')
lua.globals().HVM.Config.Movement=lua.execute((ROOT/"config/gameplay/movement.lua").read_text("utf-8-sig"))
lua.execute((ROOT/"players/sh_movement.lua").read_text("utf-8-sig"))
lua.execute(r'''
local v=sample(Vector(350,0,0),Vector(400,0,0),true,false)
assert(v.x==400 and v.z==0)
v=sample(Vector(400,0,0),Vector(500,0,220),true,true)
assert(math.abs(speed(v)-424)<0.001 and v.z==220)
for i=1,5 do
 v=sample(v,Vector(424,140,100),false,false,0,-400)
 assert(math.abs(speed(v)-424)<0.001 and v.z==100)
 v=sample(v,Vector(500,0,220),true,true)
 assert(math.abs(speed(v)-424)<0.001)
end
-- Jump command may occur while the engine still reports airborne; startup
-- overspeed must be clamped before AND after the move.
now=1
v=sample(Vector(800,0,120),Vector(850,0,120),false,true,400,0)
assert(math.abs(setupVelocity.x-424)<0.001 and math.abs(v.x-424)<0.001 and v.z==120)
now=1.05
v=sample(Vector(650,0,120),Vector(900,0,120),true,false,400,0)
assert(math.abs(setupVelocity.x-424)<0.001 and math.abs(v.x-424)<0.001) -- ground grace
v=sample(Vector(400,0,0),Vector(850,0,120),false,false,0,0)
assert(v.x==850 and v.z==120) -- scripted impulse without movement input
HVM.Movement.AllowImpulse(p,0.2)
v=sample(Vector(800,0,0),Vector(850,0,120),true,true,400,0)
assert(setupVelocity.x==800 and v.x==850) -- explicitly designated impulse
now=2
v=sample(Vector(800,0,120),Vector(850,0,120),false,false)
assert(math.abs(setupVelocity.x-424)<0.001 and math.abs(v.x-424)<0.001 and v.z==120)
v=sample(Vector(400,0,0),Vector(500,0,0),true,false)
assert(v.x==500) -- unarmed movement untouched
p.class.Backend='drgbase';p.body={}
v=sample(Vector(400,0,0),Vector(800,0,200),true,true);assert(v.x==800 and v.z==200)
p.class.Backend='player';p.body=nil;p.move=MOVETYPE_NOCLIP
v=sample(Vector(400,0,0),Vector(800,0,200),true,true);assert(v.x==800)
p.move=MOVETYPE_WALK;p.vehicle=true
v=sample(Vector(400,0,0),Vector(800,0,200),true,true);assert(v.x==800)
p.vehicle=false;p.water=2
v=sample(Vector(400,0,0),Vector(800,0,200),true,true);assert(v.x==800)
p.water=0;p.side=0
v=sample(Vector(400,0,0),Vector(800,0,200),true,true);assert(v.x==800)
p.side=1;HVM.Config.Movement.LimitBunnyhop=false
v=sample(Vector(400,0,0),Vector(800,0,200),true,true);assert(v.x==800)
''')
print("PASS: hard +6% pre/post movement cap, repeated overspeed and scroll jumps, grounded grace, normal movement and explicit impulse exceptions")
