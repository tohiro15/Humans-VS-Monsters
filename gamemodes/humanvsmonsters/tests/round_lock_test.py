"""Shared round input prediction and per-instance DrG possession lock."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]/"gamemode"
lua=LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
CLIENT=true SERVER=false
TEAM_SPECTATOR=1002 TEAM_UNASSIGNED=0
IN_ATTACK=1 IN_ATTACK2=2048 IN_JUMP=2 IN_USE=32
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
function state(phase,team,status,held,blackout,stage)
 p.team=team
 p.nw["HVM.Round.Participant"]=status~=nil
 p.nw["HVM.Round.Status"]=status
 p.nw["HVM.Round.HuntLocked"]=held==true
 p.nw["HVM.Round.Blackout"]=blackout==true
 wire=HVM.Round.Encode({Phase=phase,Round=1,Revision=1,EndsAt=130,HumanScore=0,MonsterScore=0,PrepStage=stage})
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
state("preparation",1,"alive",false,false,"selection")
c=cmd();hook.Run("CreateMove",c);assert(c.move==100 and round.CanClientInteract(p))
for _,stage in ipairs({"setup","reveal"}) do
 state("preparation",1,"alive",false,false,stage)
 c=cmd();hook.Run("CreateMove",c);assert(c.move==0 and c.buttons==0 and not round.CanClientInteract(p))
end
state("preparation",1,"alive",false,false,"release")
c=cmd();hook.Run("CreateMove",c);assert(c.move==100 and c.buttons==IN_JUMP and c.impulse==0 and not round.CanClientInteract(p))
local flight=movedata();hook.Run("SetupMove",p,flight);hook.Run("FinishMove",p,flight)
assert(flight.velocity.z==100 and flight.forward==10 and hook.Run("InputMouseApply",c)==nil)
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
c=cmd();hook.Run("CreateMove",c);assert(c.move==0 and c.buttons==0)
p.nw["HVM.Round.FreeObserver"]=true
c=cmd();hook.Run("CreateMove",c);assert(c.move==100 and c.buttons==IN_JUMP and c.impulse==0 and c.ang.id==9)
assert(hook.Run("InputMouseApply",c)==nil and not round.CanClientInteract(p))
p.nw["HVM.Round.FreeObserver"]=false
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
# The blackout remains opaque during class selection but waiting text appears
# only once the assigned picker has actually closed; no overlay during a hunt.
lua.execute(r'''
HVM.Config.Rounds.Enabled=true
local rects,texts=0,{}
local alpha
surface={SetDrawColor=function(_,_,_,a)alpha=a end,DrawRect=function()assert(alpha==255);rects=rects+1 end}
local positions={}
draw={SimpleText=function(label,font,x,y)texts[#texts+1]=label;positions[#positions+1]={x=x,y=y} end}
local SW,SH=2048,864
function ScrW()return SW end
function ScrH()return SH end
HVM.TeamPicker={IsAssignedOpen=function()return pickerOpen==true end}
local function render()
 rects,texts,positions=0,{},{}
 hook.Run("PostDrawHUD")
 return rects,#texts
end
local function expect(r,t)local a,b=render();assert(a==r and b==t)end
state("preparation",TEAM_SPECTATOR,"selecting_monster",true,true)
pickerOpen=true;expect(1,0)
pickerOpen=false;expect(1,0) -- OPEN packet is late: never reveal the map or the waiting caption
state("preparation",TEAM_SPECTATOR,"waiting_monster",true,true)
pickerOpen=true;expect(1,0) -- chosen acknowledgement has not closed the VGUI yet
pickerOpen=false;expect(1,3)
assert(texts[1]=="ОХОТА СКОРО НАЧНЁТСЯ" and texts[2]=="30")
state("active",2,"alive",false,false);expect(0,0)
state("finished",2,"alive",false,false);expect(0,0)
state("preparation",TEAM_UNASSIGNED,nil,false,false);expect(1,3)
assert(texts[1]=="РАУНД УЖЕ ИДЁТ")
-- Free observer only: public phase deadline, no target/position feed or
-- input changes. The neutral late joiner gets no promise of participation XP.
local cards=0
local shortcuts={}
draw.RoundedBox=function(_,x,y,w,h,tint)
 assert(w<=628 and x>=0 and y>=0 and x+w<=SW and y+h<=SH and h<=131);cards=cards+1
 if h==34 then shortcuts[#shortcuts+1]={x=x,y=y,w=w} end
end
local function separated_controls()
 assert(#shortcuts==3)
 for i=2,3 do
    local prev,current=shortcuts[i-1],shortcuts[i]
    assert(math.abs(current.x-(prev.x+prev.w)-10)<.01 and current.y==prev.y and current.w==prev.w)
 end
 shortcuts={}
end
local function has(term)
 for i,label in ipairs(texts)do if string.find(label,term,1,true) then return positions[i] end end
end
p.nw["HVM.Round.FreeObserver"]=true
state("active",TEAM_SPECTATOR,"dead",false,false)
expect(0,11);separated_controls()
assert(cards>5 and has("00:30") and has("ДО КОНЦА ОХОТЫ") and not has("раньше") and not has("XP") and has("WASD") and has("ЛКМ / ПКМ") and has("КЛАСС"))
assert(has("00:30").x>has("Свободный полёт").x and has("00:30").y<has("WASD").y and has("WASD").x<has("ЛКМ / ПКМ").x)
SW,SH=960,540;expect(0,11);separated_controls()
for _,pos in ipairs(positions) do assert(pos.x>=0 and pos.y>=0 and pos.x<=SW and pos.y<=SH) end
SW,SH=2048,864
now=101;expect(0,11);assert(has("00:29"))
state("active",TEAM_SPECTATOR,nil,false,false);expect(0,11)
assert(not has("XP"))
HVM.TeamPicker.IsOpen=true;expect(0,0);HVM.TeamPicker.IsOpen=false
HVM.Scoreboard={Frame={}};expect(0,0);HVM.Scoreboard=nil
HVM.Profile={IsOpen=function()return true end};expect(0,0);HVM.Profile=nil
HVM.Chat={IsOpen=true};expect(0,0);HVM.Chat=nil
gui={IsGameUIVisible=function()return true end};expect(0,0);gui=nil
state("active",1,"alive",false,false);expect(0,0)
state("active",TEAM_SPECTATOR,"waiting_monster",false,false);expect(0,0)
state("active",TEAM_SPECTATOR,"dead",false,false)
HVM.AdminDuty.IsRestricted=function()return true end;expect(0,0);HVM.AdminDuty.IsRestricted=nil
-- Early finish changes to the real results phase deadline instantly and drops
-- free-movement controls; mapvote is the next actual deadline, not a summed
-- predicted start. Actual panels suppress the auxiliary card.
state("finished",TEAM_SPECTATOR,"dead",false,false);expect(0,5)
assert(has("Итоги раунда") and has("00:29") and not has("WASD"))
HVM.RoundUI={IsOverlayActive=function()return true end};expect(0,0);HVM.RoundUI=nil
state("mapvote",TEAM_SPECTATOR,"dead",false,false);expect(0,5)
assert(has("Голосование за карту") and has("00:29") and not has("WASD"))
state("warmup",TEAM_SPECTATOR,nil,false,false);expect(0,0)
p.nw["HVM.Round.FreeObserver"]=false;now=100
''')
print("PASS: assigned picker and waiting blackout never layer competing captions; active clears overlay")
# Ground markers: trace only when the snapshot arrives; actual 3D2D ring
# honors normal depth, bounded geometry, and Source-unit distance conversion.
lua.execute(r'''
local vmt={};vmt.__index=vmt
function Vector(x,y,z)return setmetatable({x=x,y=y,z=z},vmt)end
function vmt.__add(a,b)return Vector(a.x+b.x,a.y+b.y,a.z+b.z)end
function vmt.__sub(a,b)return Vector(a.x-b.x,a.y-b.y,a.z-b.z)end
function vmt:DistToSqr(o)return (self.x-o.x)^2+(self.y-o.y)^2+(self.z-o.z)^2 end
function vmt:ToScreen()return {x=200+self.x,y=200,visible=true}end
function Angle(...)return {...}end
function Color(r,g,b,a)return {r=r,g=g,b=b,a=a or 255}end
RealTime=CurTime
function p:GetPos()return Vector(0,0,0)end
local points={Vector(100,0,0),Vector(200,0,0)}
traceCalls=0;ringStarts=0;ringEnds=0;polys=0;icons=0;markerTexts={}
MASK_SOLID_BRUSHONLY=77
util={TraceLine=function(info)
 assert(info.mask==77);traceCalls=traceCalls+1
 return {Hit=true,HitNormal=Vector(0,0,1),HitPos=Vector(info.start.x,info.start.y,0)}
end}
net={receivers={},Receive=function(name,f)net.receivers[name]=f end,ReadUInt=function()return #points end}
function net.ReadVector()local value=points[1];table.remove(points,1);return value end
function send_empty()points={};net.receivers['HVM.Round.MonsterMarkersV1']()end
function send_points(values)points=values;net.receivers['HVM.Round.MonsterMarkersV1']()end
local activeScale=0
ringPositions={}
cam={Start3D2D=function(pos,angle,scale)assert(pos.z==2 and scale>=.45 and scale<=.59);ringStarts=ringStarts+1;activeScale=scale;ringPositions[#ringPositions+1]=pos.x end,
 End3D2D=function()ringEnds=ringEnds+1 end}
HVM.UI={DrawMonsterRevealIcon=function(x,y,size,tint)assert(size==30 and tint.r>tint.g);icons=icons+1 end}
draw={NoTexture=function()end,SimpleText=function(s)markerTexts[#markerTexts+1]=s end}
surface.SetDrawColor=function()end
surface.DrawPoly=function(points)assert(#points==4 or #points==24);local v=points[1];local worldRadius=math.sqrt(v.x*v.x+v.y*v.y)*activeScale;local r=#points==24 and worldRadius/.87 or worldRadius;assert(r>=44.99 and r<=59.01);polys=polys+1 end
''')
load("ui/cl_round_den.lua")
lua.execute(r'''
-- LMB/RMB intercepted only in free observer mode; spectator command mask
-- remains unchanged and modal/living clicks never send requests.
local requests={}
function net.Start(name)assert(name=="HVM.Round.ObserverCycleV2")end
function net.WriteBool(v)requests[#requests+1]=v end
function net.SendToServer()end
function string.Trim(s)return s:match("^%s*(.-)%s*$")end
state("active",TEAM_SPECTATOR,"dead",false,false)
p.nw["HVM.Round.FreeObserver"]=true
local bind=hook.events.PlayerBindPress["HVM.Round.ObserverCycle"]
assert(bind(p,"+attack",true) and #requests==1 and requests[1]==true)
assert(bind(p,"+attack2",true) and #requests==1)
now=100.4;assert(bind(p,"+attack2",true) and #requests==2 and requests[2]==false)
HVM.TeamPicker.IsOpen=true;now=101;assert(not bind(p,"+attack",true) and #requests==2);HVM.TeamPicker.IsOpen=false
state("active",1,"alive",false,false);assert(not bind(p,"+attack",true) and #requests==2)
-- Owner-only response attaches public level/class/team to a currently
-- admitted target. A stale round or cloak/death removes the card.
state("active",TEAM_SPECTATOR,"dead",false,false)
local actor={team=2,alive=true,nw={["HVM.Round.Participant"]=true,["HVM.Round.Status"]="alive"}}
function actor:IsPlayer()return true end
function actor:UserID()return 9 end
function actor:Alive()return self.alive end
function actor:Team()return self.team end
function actor:GetNW2Bool(k,d)if self.nw[k]==nil then return d end;return self.nw[k]end
function actor:GetNW2String(k,d)return self.nw[k] or d end
HVM.Classes={Get=function(id)if id=="monster" then return {ID=id,Team=2,Name="Хаги Ваги"} end end}
local read={}
local oldUInt=net.ReadUInt
function net.ReadUInt()return table.remove(read,1)end
function net.ReadEntity()return table.remove(read,1)end
function net.ReadString()return table.remove(read,1)end
draw.RoundedBox=function()end
local function response(round,revision)
 read={round,revision,actor,9,2,0,"monster","Bot 9"}
 net.receivers["HVM.Round.ObserverCycleV2"]()
 markerTexts={};hook.Run("PostDrawHUD")
end
local function hasLabel(term)
 for _,label in ipairs(markerTexts)do if label:find(term,1,true) then return true end end
end
response(1,1);assert(hasLabel("Bot 9") and hasLabel("МОНСТР") and hasLabel("Хаги Ваги") and hasLabel("0"))
actor.alive=false;markerTexts={};hook.Run("PostDrawHUD");assert(not hasLabel("Bot 9"))
actor.alive=true;response(1,0);assert(not hasLabel("Bot 9"))
response(1,1);assert(hasLabel("Bot 9"))
now=105;markerTexts={};hook.Run("PostDrawHUD");assert(not hasLabel("Bot 9"))
net.ReadUInt=oldUInt;HVM.Classes=nil;markerTexts={}
p.nw["HVM.Round.FreeObserver"]=false;now=100
net.receivers['HVM.Round.MonsterMarkersV1']();assert(traceCalls==2)
state('preparation',1,'alive',false,false)
local world=hook.events.PostDrawTranslucentRenderables['HVM.Round.MonsterGroundMarkers']
local hud=hook.events.HUDPaint['HVM.Round.MonsterMarkers']
for _,stage in ipairs({'selection','setup','reveal'}) do
 state('preparation',1,'alive',false,false,stage);world(false,false,false);hud();assert(ringStarts==0 and icons==0)
end
state('preparation',1,'alive',false,false,'grace')
world(true,false,false);world(false,true,false);assert(ringStarts==0)
world(false,false,false);assert(ringStarts==2 and ringEnds==2 and polys==50)
hud();assert(icons==2 and markerTexts[1]=='Монстр' and markerTexts[2]=='3 м' and markerTexts[4]=='5 м')
for i=1,120 do world(false,false,false);hud()end
assert(traceCalls==2 and ringStarts==ringEnds)
local preRelease=ringStarts;state('preparation',1,'alive',false,false,'release');world(false,false,false);hud();assert(ringStarts==preRelease+2)
local old=ringStarts;state('active',1,'alive',false,false);world(false,false,false);assert(ringStarts==old)
state('preparation',1,'alive',false,false);send_empty();world(false,false,false);assert(ringStarts==old)
local many={};for i=15,1,-1 do many[#many+1]=Vector(i*50,0,0)end
send_points(many);ringPositions={};world(false,false,false)
assert(#ringPositions==12 and ringPositions[1]==50 and ringPositions[12]==600 and traceCalls==17)

''')
print("PASS: pulsing depth-tested marker geometry, cached floor traces, monster icons, real meter labels, phase clear")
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
