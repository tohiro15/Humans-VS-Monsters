"""Actual HUDPaint hook: private echo bearings, distance and cleanup.

The compat addon's own tests cover server admission and its cached getter;
here the getter supplies only admitted rows, as it does in the game.
"""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
CLIENT=true
function Color(r,g,b,a)return {r=r,g=g,b=b,a=a or 255}end
color_white=Color(255,255,255);color_black=Color(0,0,0)
function IsValid(p)return type(p)=="table" and not p.invalid end
function math.Clamp(n,a,b)return math.max(a,math.min(b,n))end
function Vector(x,y,z)return {x=x,y=y,z=z}end
function isvector(v)return type(v)=="table" and type(v.x)=="number" and type(v.y)=="number" and type(v.z)=="number" end
now=100;expiry=105;function CurTime()return now end
yaw=0;function EyeAngles()return {y=yaw}end
sw,sh=1920,1080;function ScrW()return sw end;function ScrH()return sh end
drawHUD=true;function GetConVar()return {GetBool=function()return drawHUD end}end
hooks={};hook={Add=function(event,key,fn)hooks[event..key]=fn end}
local methods={}
function methods:IsPlayer()return true end
function methods:UserID()return self.uid end
function methods:Alive()return not self.dead end
function methods:Team()return self.side end
function methods:IsDormant()return self.dormant==true end
function methods:GetNoDraw()return self.hidden==true end
function methods:GetNW2String()return self.status or ""end
function methods:sam_get_nwvar(k,d)if k=="cloaked" then return self.cloak==true end;return d end
function person(uid,side)return setmetatable({uid=uid,side=side,status="alive"},{__index=methods})end
viewer=person(9,2);function LocalPlayer()return viewer end
body={class="npc_drg_hvm_huggy_wuggy",pos=Vector(0,0,0)}
function body:GetClass()return self.class end
function body:GetPos()return self.pos end
HVM={Config={UI={}},Constants={Team={HUMANS=1,MONSTERS=2}},
 Monsters={GetBody=function(p)assert(p==viewer);return body end},
 AdminDuty={IsAdministrative=function(p)return p.staff==true end,
 IsNonCombatant=function(p)return p.staff==true end,IsRestricted=function(p)return p.restricted==true end},
 UI={DrawClaw=function(x,y,size)claws=claws+1;clawCenter={x=x+size/2,y=y+size/2}end}}
guiVisible=false;gui={IsGameUIVisible=function()return guiVisible end}
active=true;rows={};reads=0
HVMHuggyCompat={GetEchoTargets=function()reads=reads+1;if active then return rows,expiry end end}
player={Iterator=function()error("compass may never scan the player list")end,
 GetAll=function()error("compass may never scan the player list")end}
draw={NoTexture=function()end}
circles,polys,refs,rects,claws={},{},{},{},0
local tint
surface={
 SetDrawColor=function(c)tint=c end,
 DrawCircle=function(x,y,r,c)circles[#circles+1]={x=x,y=y,r=r,a=c.a}end,
 DrawRect=function(...)rects[#rects+1]={...}end,
 DrawPoly=function(vertices)
  refs[#refs+1]=vertices
  local copy={alpha=tint.a,r=tint.r,g=tint.g,b=tint.b};for i,v in ipairs(vertices)do copy[i]={x=v.x,y=v.y}end
  polys[#polys+1]=copy
 end,
}
function step()
 circles,polys,refs,rects,claws={},{},{},{},0
 hooks["HUDPaintHVM.CustomCrosshair.Paint"]()
end
function row(uid,x,y,z,ent)return {uid=uid,pos=Vector(x,y,z or 0),ent=ent}end
function tip(i)return polys[i*2][8]end -- narrow end of the organic streak
function distance(point)
 local c=circles[1];return math.sqrt((point.x-c.x)^2+(point.y-c.y)^2)
end
function near(a,b)return math.abs(a-b)<.00001 end
function area(poly)
 local n=0;for i,p in ipairs(poly)do local q=poly[i%#poly+1];n=n+p.x*q.y-q.x*p.y end
 return n/2
end
''')
lua.globals().HVM.Config.UI.Crosshair = lua.execute((ROOT / "config/ui/crosshair.lua").read_text("utf-8-sig"))
lua.execute((ROOT / "ui/cl_crosshair.lua").read_text("utf-8-sig"))
lua.execute(r'''
-- Same camera-relative compass center as the actual claw graphic. Forward
-- is above, behind below, and right/left use view yaw, not map projection.
rows={row(1,500,0),row(2,0,-1600),row(3,-3000,0),row(4,0,900)}
step();assert(claws==1 and #circles==1 and #polys==8)
local c=circles[1];assert(c.x==clawCenter.x and c.y==clawCenter.y and c.a==40)
local front,back,left,right
for i=1,4 do
 local t=tip(i)
 if near(t.x,c.x) and t.y<c.y then front=t
 elseif near(t.x,c.x) and t.y>c.y then back=t
 elseif near(t.y,c.y) and t.x<c.x then left=t
 elseif near(t.y,c.y) and t.x>c.x then right=t end
end
assert(front and back and left and right)
assert(distance(front)<distance(left) and distance(left)<distance(right) and distance(right)<distance(back))
for _,shape in ipairs(polys)do assert(area(shape)>0)end
for _,shape in ipairs(polys)do assert(#shape==15,"organic closed convex streak, never an arrowhead")end
assert(polys[1].r<polys[2].r and polys[2].r>polys[2].g and polys[2].r>polys[2].b)
assert(math.abs(distance(polys[2][1])-c.r)<2,"rounded root touches the ring")
local fullAlpha=polys[2].alpha
assert(refs[1]==refs[3] and refs[2]==refs[4],"no per-arrow geometry table allocation")
local savedShaft,savedHead=refs[1],refs[2]
step();assert(refs[1]==savedShaft and refs[2]==savedHead,"reuse vertices across frames")

-- Ultrawide uses the same center/radius, and yaw wraps continuously.
sw=2560;rows={row(5,1000,0)};yaw=90;step()
assert(circles[1].x==1281 and circles[1].y==540 and near(tip(1).y,540) and tip(1).x>1281)
yaw=181;step();local old=tip(1);yaw=-179;step()
assert(near(tip(1).x,old.x) and near(tip(1).y,old.y))
sw=1920;yaw=0

-- Real 2048x864 user viewport: breath-like stretching is subtle, does
-- not rotate the bearing and never reverses the distance ordering.
local saveNow,saveExpiry=now,expiry
sw,sh=2048,864;rows={row(1,350,0),row(2,-2500,0)}
now=100+.25/.85;expiry=now+5;step()
assert(circles[1].x==1025 and circles[1].y==432 and #polys==4)
local longA,longB=distance(tip(1)),distance(tip(2))
now=100+.75/.85;expiry=now+5;step()
local shortA,shortB=distance(tip(1)),distance(tip(2))
assert(longA>shortA and longB>shortB and (longA>longB)==(shortA>shortB))
assert(longA-shortA<4 and longB-shortB<4,"restrained pulse")
now,expiry=saveNow,saveExpiry;sw,sh=1920,1080

-- Nearest representative per bearing, including adjacent cells whose
-- heads would overlap just across a quantisation boundary.
rows={row(10,5000,0),row(11,150,0),row(12,600,0)}
step();assert(#polys==2);local short=distance(tip(1))
rows={rows[2]};step();assert(near(distance(tip(1)),short))
rows={row(1,1000,-1000*math.tan(math.rad(11))),row(2,2000,-2000*math.tan(math.rad(12)))}
step();assert(#polys==2)
rows={};for i=1,128 do local a=i*math.pi/64;rows[i]=row(i,math.cos(a)*1500,math.sin(a)*1500)end
step();assert(#polys<=32 and #polys>0 and #rows==128)
rows={row(3,0,0,1000)};step();assert(#circles==1 and #polys==0,"vertical only has no horizontal bearing")

-- The visible entity's fresh state can veto a stale admitted row; do not
-- lose authorized distant humans merely because their entity is dormant.
local p=person(15,1);rows={row(15,1000,0,0,p)}
step();assert(#polys==2)
p.uid=16;step();assert(#polys==0);p.uid=15
p.dead=true;step();assert(#polys==0);p.dead=false
p.side=2;step();assert(#polys==0);p.side=1
p.hidden=true;step();assert(#polys==0);p.hidden=false
p.cloak=true;step();assert(#polys==0);p.cloak=false
p.staff=true;step();assert(#polys==0);p.staff=false
p.restricted=true;step();assert(#polys==0);p.restricted=false
p.status="downed";step();assert(#polys==0);p.status="alive"
p.dormant=true;p.dead=true;p.side=2;step();assert(#polys==2,"server-private PVS row remains authoritative")
p.uid=17;step();assert(#polys==0);p.uid=15
p.invalid=true;step();assert(#polys==2)

-- The active cue fades out and vanishes on expiry; fresh empty sample only
-- shows the subtle ring. No extra local/network target discovery exists.
rows={};step();assert(#circles==1 and #polys==0)
rows={row(20,300,0)};expiry=now+.10;step();assert(circles[1].a>0 and circles[1].a<40 and polys[2].alpha<fullAlpha and polys[1].alpha<polys[2].alpha)
expiry=now;step();assert(#circles==0 and #polys==0)
expiry=now+5;active=false;step();assert(#circles==0 and #polys==0);active=true
local getter=HVMHuggyCompat.GetEchoTargets
HVMHuggyCompat.GetEchoTargets=nil;step();assert(#circles==0 and claws==1)
HVMHuggyCompat.GetEchoTargets=getter
-- Local eligibility and competing overlays fail closed.
body.class="npc_other";step();assert(#circles==0);body.class="npc_drg_huggy_wuggy"
viewer.status="dead";step();assert(#circles==0);viewer.status="alive"
viewer.restricted=true;step();assert(#circles==0);viewer.restricted=false
viewer.staff=true;step();assert(#circles==0);viewer.staff=false
HVM.Profile={IsOpen=function()return true end};step();assert(#circles==0);HVM.Profile=nil
HVM.Scoreboard={Frame={}};step();assert(#circles==0);HVM.Scoreboard=nil
HVM.Chat={IsOpen=true};step();assert(#circles==0);HVM.Chat=nil
guiVisible=true;step();assert(#circles==0);guiVisible=false
HVM.TeamPicker={IsOpen=true};step();assert(#circles==0 and claws==0);HVM.TeamPicker=nil
HVM.RoundUI={IsOverlayActive=function()return true end};step();assert(#circles==0 and claws==0);HVM.RoundUI=nil
local before=reads;viewer.side=1;step();assert(#circles==0 and #rects>0 and reads==before and claws==0)
viewer.side=2;drawHUD=false;step();assert(#circles==0 and claws==0);drawHUD=true
HVM.Config.UI.Crosshair.EchoCompass.Enabled=false;step();assert(#circles==0 and claws==1)
''')
print("PASS: actual organic echo compass HUD, yaw/behind/2048x864, monotonic pulsing distance, overlap cap, private authorization, expiry and reusable vertices")
