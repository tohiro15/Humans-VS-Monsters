"""Shared round input prediction and per-instance DrG possession lock."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]/"gamemode"
lua=LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
CLIENT=true SERVER=false
TEAM_SPECTATOR=1002 TEAM_UNASSIGNED=0
IN_ATTACK=1 IN_ATTACK2=2048
now=100
hook={events={}}
function hook.Add(n,k,f)hook.events[n]=hook.events[n] or {};hook.events[n][k]=f end
function hook.Run(n,...)for _,f in pairs(hook.events[n] or {}) do local a=f(...);if a~=nil then return a end end end
function CurTime()return now end
function IsValid(p)return type(p)=="table" and p.valid~=false end
function isfunction(f)return type(f)=="function"end
function Vector(x,y,z)return {x=x,y=y,z=z} end
function Color(...)return {...}end
function math.Clamp(n,a,b)return math.max(a,math.min(b,n))end
bit={}
function bit.bor(a,b)return a+b end
function bit.band(a,b)
 local result,power=0,1
 while a>0 and b>0 do
  if a%2==1 and b%2==1 then result=result+power end
  a=math.floor(a/2);b=math.floor(b/2);power=power*2
 end
 return result
end
HVM={Config={Rounds={Enabled=true,Automatic=true}},Constants={Team={HUMANS=1,MONSTERS=2}},
 Teams={IsAdministrativeTeam=function(t)return t==3 end},AdminDuty={IsNonCombatant=function(p)return p.suspended==true end},Monsters={}}
wire=""
function GetGlobalString()return wire end
p={team=1,alive=true,nw={},eye={id=1}}
function p:Team()return self.team end
function p:Alive()return self.alive end
function p:EyeAngles()return self.eye end
function p:GetNW2Bool(k,d)if self.nw[k]==nil then return d end return self.nw[k]end
function p:GetNW2String(k,d)return self.nw[k] or d end
function p:GetNW2Angle(k,d)return self.nw[k] or d end
function LocalPlayer()return p end
function state(phase,team,status,held,blackout)
 p.team=team
 p.nw["HVM.Round.Participant"]=status~=nil
 p.nw["HVM.Round.Status"]=status
 p.nw["HVM.Round.HuntLocked"]=held==true
 p.nw["HVM.Round.Blackout"]=blackout==true
 wire=HVM.Round.Encode({Phase=phase,Round=1,Revision=1,EndsAt=130,HumanScore=0,MonsterScore=0})
end
function cmd()
 local c={buttons=1+2+2048+32,move=100,impulse=5,ang={id=9}}
 function c:GetButtons()return self.buttons end
 function c:SetButtons(v)self.buttons=v end
 function c:ClearButtons()self.buttons=0 end
 function c:ClearMovement()self.move=0 end
 function c:SetImpulse(v)self.impulse=v end
 function c:SetViewAngles(v)self.ang=v end
 return c
end
function movedata()
 local d={buttons=1,velocity=Vector(100,100,100),forward=10,side=10,up=10,max=200,clientmax=200}
 function d:SetButtons(v)self.buttons=v end
 function d:SetForwardSpeed(v)self.forward=v end
 function d:SetSideSpeed(v)self.side=v end
 function d:SetUpSpeed(v)self.up=v end
 function d:SetMaxSpeed(v)self.max=v end
 function d:SetMaxClientSpeed(v)self.clientmax=v end
 function d:SetVelocity(v)self.velocity=v end
 return d
end
''')
def load(path):
    lua.execute((ROOT/path).read_text("utf-8-sig"),name=path)
load("rounds/sh_round_state.lua")
load("ui/cl_round_den.lua")
lua.execute(r'''
local round=HVM.Round
state("preparation",1,"alive",false,false)
local c=cmd();hook.Run("CreateMove",c);assert(c.move==100 and c.buttons~=0)
state("preparation",2,"alive",true,true)
p.nw["HVM.Round.LockAngle"]={id=7}
c=cmd();hook.Run("CreateMove",c);assert(c.move==0 and c.buttons==0 and c.impulse==0 and c.ang.id==7)
assert(hook.Run("InputMouseApply",c)==true)
p.eye={id=8};c=cmd();hook.Run("StartCommand",p,c);assert(c.ang.id==7)
local d=movedata();hook.Run("SetupMove",p,d)
assert(d.forward==0 and d.side==0 and d.up==0 and d.max==0 and d.clientmax==0 and d.velocity.z==0)
d=movedata();hook.Run("FinishMove",p,d);assert(d.velocity.x==0 and d.buttons==0)
state("preparation",2,"alive",true,false) -- authored den, view allowed
c=cmd();hook.Run("CreateMove",c);assert(c.move==0 and c.buttons==0 and c.ang.id==9)
assert(hook.Run("InputMouseApply",c)==nil)
state("active",2,"alive",false,false)
c=cmd();hook.Run("CreateMove",c);assert(c.move==100 and c.buttons~=0)
d=movedata();hook.Run("SetupMove",p,d);assert(d.forward==10)
state("finished",1,"alive",true,false)
p.nw["HVM.Round.LockAngle"]={id=11}
c=cmd();hook.Run("CreateMove",c);assert(c.move==0 and c.ang.id==11)
state("mapvote",1,"downed",true,false)
c=cmd();hook.Run("StartCommand",p,c);assert(c.buttons==0 and c.ang.id==11)
state("finished",3,"alive",false,false)
c=cmd();hook.Run("CreateMove",c);assert(c.move==100 and c.ang.id==9)
state("finished",1,"alive",true,false);p.suspended=true
c=cmd();hook.Run("CreateMove",c);assert(c.move==100)
p.suspended=false
state("active",TEAM_SPECTATOR,"dead",false,false)
c=cmd();hook.Run("CreateMove",c);assert(c.move==0 and c.buttons==IN_ATTACK+IN_ATTACK2 and c.ang.id==9)
assert(hook.Run("InputMouseApply",c)==nil)
state("finished",TEAM_SPECTATOR,"dead",false,false)
c=cmd();hook.Run("CreateMove",c);assert(c.move==0 and c.buttons==0)
assert(hook.Run("InputMouseApply",c)==true)
d=movedata();hook.Run("SetupMove",p,d);assert(d.velocity.x==0 and d.buttons==0)
state("mapvote",TEAM_SPECTATOR,"dead",false,false)
c=cmd();hook.Run("StartCommand",p,c);assert(c.buttons==0)
state("warmup",1,nil,false,false)
c=cmd();hook.Run("StartCommand",p,c);assert(c.move==100)
state("finished",1,"alive",true,false);HVM.Config.Rounds.Enabled=false
c=cmd();hook.Run("CreateMove",c);assert(c.move==100)
''')
load("monsters/sv_drg.lua")
lua.execute(r'''
local blocked,look=false,false
HVM.Round.GetInputLock=function()return blocked,look end
body={moved=0,sequenceCallbacks=0}
function body:_HandlePossession(cor)self.moved=self.moved+1;return cor end
function body:PossessionThink()self.moved=self.moved+1 end
function body:Approach()self.moved=self.moved+1 end
function body:CycleViewPresets()self.cycled=true end
function body:PossessionLockOn(target)self.target=target end
function body:PossessionFetchLockOn()return {valid=true} end
function body:PlaySequenceAndWait(seq,rate,fn)
 self.resumeCallback=fn
 return fn(self,.1)
end
session={linked=true,body=body};p.HVM_BodySession=session
local drg=HVM.Monsters.DrG
drg.InstallRoundInputGate(body,p,session)
drg.InstallRoundInputGate(body,p,session) -- no duplicate wrapper
assert(body:_HandlePossession(true)==true and body.moved==1)
body:PlaySequenceAndWait("attack",1,function()body.sequenceCallbacks=body.sequenceCallbacks+1 end)
assert(body.sequenceCallbacks==1)
blocked=true;look=true
body._DrGBaseMoveDir=Vector(10,20,0)
body:_HandlePossession(true);body:PossessionThink();body:Approach()
assert(body.moved==1 and body._DrGBaseMoveDir.x==0)
assert(body.resumeCallback(body,.2)==true and body.sequenceCallbacks==1)
body:CycleViewPresets();body:PossessionLockOn({valid=true})
assert(not body.cycled and body.target==nil)
assert(body:PossessionFetchLockOn()==nil)
body._DrGBaseAutoLockOnID=7
drg.ClearRoundLockOn(body)
assert(body._DrGBaseAutoLockOnID==8 and body.target==nil)
body:PossessionLockOn(false);assert(body.target==false)
look=false;body:CycleViewPresets();assert(body.cycled and body:PossessionFetchLockOn().valid) -- configured den look allowed
blocked=false
body:Approach();assert(body.moved==2)
blocked=true;p.HVM_BodySession={}
body:Approach();assert(body.moved==3) -- stale session does not block unrelated life
''')
print("PASS: predicted movement and mouse lock, phase releases, duty, configured den, spectator input, managed DrG real control and in-flight sequence gate")
