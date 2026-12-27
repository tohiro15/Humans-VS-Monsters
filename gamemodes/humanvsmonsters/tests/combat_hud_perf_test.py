"""Live HVM CombatHUD code, with engine API counters (not an FPS benchmark)."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

lua=LuaRuntime(unpack_returned_tuples=True)
lua.execute(r"""
function noop()end
function IsValid(v)return type(v)=='table' and not v.invalid end
function isfunction(v)return type(v)=='function' end
function Color(r,g,b,a)return {r=r,g=g,b=b,a=a}end
function math.Clamp(x,a,b)return math.max(a,math.min(b,x))end
function Lerp(t,a,b)return a+(b-a)*t end
function string.Trim(s)return (s:gsub('^%s+',''):gsub('%s+$',''))end
function FrameTime()return .016 end
now=0;function RealTime()return now end
w,h=1920,1080;function ScrW()return w end;function ScrH()return h end
TEXT_ALIGN_LEFT=0 TEXT_ALIGN_CENTER=1 TEXT_ALIGN_RIGHT=2 IN_ATTACK=1
GM={}
hooks={};hook={Add=function(ev,id,f)hooks[id]=f end}
gui={IsGameUIVisible=function()return false end}
vgui={CursorVisible=function()return false end}
language={GetPhrase=function(v)return v end}
input={SelectWeapon=function(weapon)selected=weapon end}
function GetConVar()return {GetBool=function()return false end}end
fitCalls,measureCalls,sortCalls=0,0,0
local oldsort=table.sort
table.sort=function(...)sortCalls=sortCalls+1;return oldsort(...)end
surface={CreateFont=noop,SetFont=noop,SetDrawColor=noop,DrawRect=noop,
GetTextSize=function(v)measureCalls=measureCalls+1;return #v*10,20 end}
texts={}
draw={SimpleTextOutlined=function(v)texts[tostring(v)]=true end}
function weapon(class,slot)
 local e={class=class,slot=slot,clip=12}
 function e:GetClass()return self.class end
 function e:GetPrintName()return self.class end
 function e:GetSlot()return self.slot end
 function e:GetSlotPos()return 0 end
 function e:Clip1()return self.clip end
 function e:GetPrimaryAmmoType()return 1 end
 function e:GetSecondaryAmmoType()return -1 end
 return e
end
pistol=weapon('pistol',1);crowbar=weapon('crowbar',0)
class={Team=1,Abilities={{ID='one',Name='One',Key='Q',
 Options={{ID='other',Name='Other'}}}}}
hints={{Ability=class.Abilities[1],Slot=1}}
p={option='one',inventory={pistol,crowbar},reserve=48}
function p:Alive()return true end
function p:Team()return 1 end
function p:GetNW2String(key,default)if key=='HVM.Class' then return 'class' end return self.option or default end
function p:GetActiveWeapon()return pistol end
function p:GetWeapons()local t={}for i,v in ipairs(self.inventory)do t[i]=v end return t end
function p:GetAmmoCount()return self.reserve end
function p:KeyDown()return false end
function LocalPlayer()return p end
local tint=Color(80,140,200,255)
HVM={Config={UI={Fonts={},StatusHUD={}}},UI={Theme={Muted=tint,Text=tint},
Accent=function()return tint end,AngularPanel=noop,DrawWeaponIcon=noop,FitText=function(v)fitCalls=fitCalls+1;return v end},
Classes={Get=function()return class end,ActionHints=function()return hints end,ForPlayer=function()return class end},
Monsters={GetBody=function()return nil end}}
""")
root=Path(__file__).resolve().parents[1]/"gamemode"
lua.execute((root/"ui/cl_combat_hud.lua").read_text("utf-8-sig"))
lua.execute(r"""
local paint=hooks['HVM.CombatHUD.Paint']
paint()
assert(fitCalls==2 and measureCalls==2 and texts['One'] and texts['12'] and texts['/ 48'])
fitCalls=0;measureCalls=0;texts={}
for i=1,120 do paint() end
assert(fitCalls==0 and measureCalls==0)
p.option='other';pistol.clip=7;p.reserve=33;texts={}
paint()
assert(fitCalls==1 and measureCalls==1 and texts['Other'] and texts['7'] and texts['/ 33'])
local f=fitCalls;w=1366;paint();assert(fitCalls==f+2)
local bind=hooks['HVM.CombatHUD.WeaponSwitch'];local list=hooks['HVM.CombatHUD.WeaponList']
assert(bind(p,'invnext',true)==true)
list()
local sorts,fits=sortCalls,fitCalls
for i=1,120 do list() end
assert(sortCalls==sorts and fitCalls==fits)
crowbar.slot=3;list();assert(sortCalls==sorts+1)
local newer=weapon('new',4);p.inventory[#p.inventory+1]=newer;list();assert(sortCalls==sorts+2)
p.inventory={pistol,newer};texts={};list();assert(next(texts)==nil)
-- Exercise the actual R tile, not a separately mocked renderer.
class={Team=1,EntityClass='npc_drg_huggy_wuggy',Backend='drgbase'}
hints={{Ability={ID='echo',Name='Echo',Key='R'}}}
local body={};HVM.Monsters.GetBody=function()return body end
texts={};paint();assert(texts['Echo'] and texts['—'] and not texts['60.0'])
local cd=60;HVMHuggyCompat={Cooldown=function()return cd end}
texts={};paint();assert(texts['60.0'] and not texts['—'])
fitCalls=0;measureCalls=0;cd=0.1;texts={};paint();assert(texts['0.1'] and fitCalls==0 and measureCalls==0)
cd=0;texts={};paint();assert(not texts['0.0'] and not texts['—'])
cd=nil;texts={};paint();assert(texts['—'])
HVMHuggyCompat=nil;texts={};paint();assert(texts['—'])
HVM.RoundUI={IsOverlayActive=function()return true end};texts={};paint();assert(next(texts)==nil)
HVM.RoundUI=nil;class={Team=1,Backend='player'};hints={{Ability={ID='one',Name='One',Key='Q'}}}
texts={};paint();assert(texts['One'] and not texts['—'])
print('PASS: cached static HUD: 120 unchanged frames, 0 text measurements/fits or list sorts; option, ammo, resize, slot, pickup and removal remain live')
""")
