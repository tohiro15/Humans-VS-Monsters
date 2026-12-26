"""Round downed authority, stock armor arithmetic, continuous rescue and client HUD."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
SERVER=true CLIENT=false
now=100
function CurTime() return now end
function IsValid(p) return type(p)=="table" and p.valid~=false end
function math.Clamp(n,a,b) return math.max(a,math.min(b,n)) end
local function band(a,b)
    local p,r=1,0
    while a>0 and b>0 do
        if a%2==1 and b%2==1 then r=r+p end
        a=math.floor(a/2);b=math.floor(b/2);p=p*2
    end
    return r
end
bit={band=band,bor=function(a,b) return a+b-band(a,b) end,bnot=function(a) return 65535-a end}
IN_ATTACK=1 IN_ATTACK2=2 IN_RELOAD=4 IN_USE=8 IN_JUMP=16 IN_SPEED=32 IN_DUCK=64
DMG_FALL=128 DMG_DROWN=256 DMG_POISON=512 DMG_RADIATION=1024
MOVETYPE_WALK=2 MOVETYPE_NOCLIP=8
local vec={}
vec.__index=vec
function Vector(x,y,z) return setmetatable({x=x,y=y,z=z},vec) end
function vec:DistToSqr(v) return (self.x-v.x)^2+(self.y-v.y)^2+(self.z-v.z)^2 end
hooks={}
hook={Add=function(event,id,fn) hooks[event]=hooks[event] or {};hooks[event][id]=fn end}
function run(event,id,...) return hooks[event][id](...) end
oldArmor=false
function GetConVar(name) assert(name=="player_old_armor");return {GetBool=function() return oldArmor end} end
HVM={Constants={Team={HUMANS=1,MONSTERS=2}},Config={Rounds={Enabled=true,Downed={
 Enabled=true,BleedoutSeconds=30,ReviveSeconds=5,MedicReviveSeconds=3,
 ReviveHealth=35,MedicReviveHealth=65,Range=80,CrawlSpeed=35}}},Round={}}
r=HVM.Round; on=true; records={}; transitions={down=0,revive=0,bleed=0}
function r.IsActive() return on and HVM.Config.Rounds.Enabled end
function r.GetParticipant(p) return records[p] end
function r.SetDowned(p,a)
 local v=records[p];if v.Status~="alive" then return false end
 v.Status="downed";transitions.down=transitions.down+1;return true
end
function r.SetRevived(p,h,amount)
 local v=records[p];if v.Status~="downed" or records[h].Status~="alive" then return false end
 v.Status="alive";transitions.revive=transitions.revive+1;lastHelper=h;lastHealed=amount;return true
end
function r.Bleedout(p,a)
 local v=records[p];if v.Status~="downed" then return false end
 v.Status="dead";p.alive=false;transitions.bleed=transitions.bleed+1;lastAttacker=a;return true
end
HVM.AdminDuty={IsNonCombatant=function(p) return p.staff==true end}
local pm={}
pm.__index=pm
function make_player(id,team,status,class)
 local p=setmetatable({id=id,team=team,alive=true,health=100,armor=0,maxhealth=100,
  pos=Vector(0,0,0),nw={},class=class or "fighter",mt=MOVETYPE_WALK},pm)
 if status then records[p]={Team=team,Status=status,Round=1} end
 return p
end
function pm:IsPlayer() return true end
function pm:Alive() return self.alive end
function pm:Team() return self.team end
function pm:EntIndex() return self.id end
function pm:Armor() return self.armor end
function pm:SetArmor(v) self.armor=v end
function pm:Health() return self.health end
function pm:SetHealth(v) self.health=v end
function pm:GetMaxHealth() return self.maxhealth end
function pm:GetPos() return self.pos end
function pm:GetEyeTrace() return {Entity=self.aim} end
function pm:InVehicle() return self.vehicle==true end
function pm:ExitVehicle() self.vehicle=false end
function pm:GetMoveType() return self.mt end
function pm:SetMoveType(v) self.mt=v end
function pm:HasGodMode() return self.god==true end
function pm:IsFrozen() return self.frozen==true end
function pm:Extinguish() self.extinguished=true end
function pm:SetNW2Bool(k,v) self.nw[k]=v end
function pm:SetNW2Float(k,v) self.nw[k]=v end
function pm:GetNW2Bool(k,def) if self.nw[k]==nil then return def end return self.nw[k] end
function pm:GetNW2Float(k,def) return self.nw[k] or def end
function pm:GetNW2String(k,def) return k=="HVM.Class" and self.class or def end
function hit(n,type)
 local dm={n=n,kind=type or 0}
 function dm:GetDamage() return self.n end
 function dm:GetDamageType() return self.kind end
 function dm:SetDamage(n) self.n=n end
 return dm
end
function cmd(keys)
 local c={keys=keys,impulse=1}
 function c:KeyDown(k) return bit.band(self.keys,k)~=0 end
 function c:RemoveKey(k) self.keys=self.keys-bit.band(self.keys,k) end
 function c:AddKey(k) self.keys=bit.bor(self.keys,k) end
 function c:SetImpulse(n) self.impulse=n end
 return c
end
function move(v)
 local m={v=v,keys=IN_JUMP+IN_SPEED}
 function m:GetVelocity() return self.v end
 function m:SetVelocity(v) self.v=v end
 function m:SetMaxSpeed(v) self.max=v end
 function m:SetMaxClientSpeed(v) self.clientmax=v end
 function m:GetButtons() return self.keys end
 function m:SetButtons(v) self.keys=v end
 return m
end
function input(p,keys)
 local c=cmd(keys)
 run("StartCommand","HVM.Round.DownedInput",p,c)
 return c
end
function step(t,...)
 now=t
 for _,p in ipairs({...}) do input(p,IN_USE) end
 r.Downed.Tick(now)
end
''')
source=(ROOT/"rounds/sv_round_downed.lua").read_text("utf-8-sig")
lua.execute(source)
lua.execute(r'''
local d=r.Downed
victim=make_player(10,1,"alive")
monster=make_player(90,2,"alive")
helper=make_player(12,1,"alive")
medic=make_player(11,1,"alive","medic")
late=make_player(13,1,nil)
staff=make_player(14,1,"alive");staff.staff=true
helper.aim=victim;medic.aim=victim;late.aim=victim;monster.aim=victim;staff.aim=victim
-- Stock armor: 60 raw costs 48 armour and 12 HP; HP50 isn't lethal.
victim.health=50;victim.armor=100
local dmg=hit(60)
local effective,armor=d.ForecastDamage(victim,dmg)
assert(effective==12 and armor==52 and d.HandleDamage(victim,monster,dmg)==nil)
assert(victim.health==50 and victim.armor==100 and dmg.n==60 and transitions.down==0)
-- Depleted armor is consumed only if damage is intercepted.
victim.armor=5;dmg=hit(60)
assert(d.HandleDamage(victim,monster,dmg)==true and victim.armor==0 and dmg.n==0 and victim.health==1)
assert(d.IsDowned(victim) and records[victim].Status=="downed" and transitions.down==1)
assert(victim.nw["HVM.Round.Downed"] and victim.nw["HVM.Round.BleedEnd"]==130)
assert(d.HandleDamage(victim,monster,hit(100)) and transitions.down==1)
-- No hostile/late/staff rescuer, no tool/weapon/suicide actions.
input(monster,IN_USE);input(late,IN_USE);input(staff,IN_USE);d.Tick(now)
assert(not d.IsReviving(monster) and not d.IsReviving(late) and not d.IsReviving(staff))
assert(run("CanTool","HVM.Round.DownedActions",victim)==false)
assert(run("PlayerSwitchWeapon","HVM.Round.DownedActions",victim)==true)
assert(run("CanPlayerSuicide","HVM.Round.DownedActions",victim)==false)
local c=input(victim,IN_ATTACK+IN_ATTACK2+IN_RELOAD+IN_USE+IN_JUMP+IN_SPEED)
assert(c.keys==IN_DUCK and c.impulse==0)
local m=move(Vector(100,0,20));run("SetupMove","HVM.Round.DownedCrawl",victim,m)
assert(m.max==35 and m.clientmax==35 and m.v.x==35 and m.v.z==20 and m.keys==IN_DUCK)
-- Holding E; helper keeps the slot when a medic arrives later.
step(101,helper);assert(d.IsReviving(helper))
step(101.2,helper,medic);assert(d.IsReviving(helper) and not d.IsReviving(medic))
-- Release/LOS interruption resets progress; never persist stale commands.
now=101.3;input(helper,0);medic.aim=nil;d.Tick(now)
assert(not d.IsReviving(helper) and not d.IsReviving(medic) and victim.nw["HVM.Round.ReviveProgress"]==0)
-- With all valid simultaneous, deterministic lower EntIndex medic is chosen.
medic.aim=victim;step(102,helper,medic);assert(d.IsReviving(medic))
for i=1,14 do step(102+i*.2,medic,helper) end
assert(d.IsDowned(victim) and transitions.revive==0)
step(105,medic,helper)
assert(not d.IsDowned(victim) and records[victim].Status=="alive")
assert(victim.health==65 and lastHelper==medic and lastHealed==64 and transitions.revive==1)
assert(victim.nw["HVM.Round.Downed"]==false and not medic.nw["HVM.Round.Reviving"])
step(105.1,medic,helper);assert(transitions.revive==1)
-- New patient, ordinary ally heals 35. Distance/out-of-line breaks channel.
victim.health=50;victim.armor=100
assert(d.HandleDamage(victim,monster,hit(60,DMG_FALL)) and victim.armor==100)
medic.aim=nil;helper.pos=Vector(100,0,0)
step(106,helper);assert(not d.IsReviving(helper))
helper.pos=Vector(0,0,0)
step(107,helper)
for i=1,24 do step(107+i*.2,helper) end
assert(d.IsDowned(victim))
step(112,helper)
assert(victim.health==35 and lastHealed==34 and transitions.revive==2)
-- Old armor exchange and bypass damage; no premature down.
oldArmor=true;victim.health=50;victim.armor=10
local effective,armor=d.ForecastDamage(victim,hit(60))
assert(effective==40 and armor==0 and not d.HandleDamage(victim,monster,hit(60)))
oldArmor=false
-- Deadline wins exact ties. No rescue can complete at deadline.
victim.health=20;victim.armor=0;now=120
assert(d.HandleDamage(victim,monster,hit(20)))
now=145;step(now,helper)
for i=1,24 do step(145+i*.2,helper) end
step(150,helper)
assert(records[victim].Status=="dead" and not d.IsDowned(victim) and transitions.bleed==1)
assert(lastAttacker==monster and transitions.revive==2)
d.Tick(151);assert(transitions.bleed==1)
-- Round identity, phase boundaries, disabled fallback.
victim=make_player(15,1,"alive");helper.aim=victim
now=160;assert(d.Begin(victim,monster));records[victim].Round=2
assert(not d.IsDowned(victim));d.Tick(now);assert(not victim.nw["HVM.Round.Downed"])
records[victim].Status="alive";assert(d.Begin(victim,monster))
on=false;d.Tick(now)
assert(not d.IsDowned(victim) and not victim.nw["HVM.Round.Downed"])
assert(not d.Begin(victim,monster) and not d.HandleDamage(victim,monster,hit(100)))
on=true;HVM.Config.Rounds.Downed.Enabled=false
assert(not d.HandleDamage(victim,monster,hit(100)))
''')
# AutoRefresh must not finish a valid injury or reset its deadline/progress.
lua.execute(r'''
HVM.Config.Rounds.Downed.Enabled=true;on=true;now=200
victim=make_player(31,1,"alive");helper=make_player(32,1,"alive")
victim.HVM_SpawnSerial=7;helper.aim=victim
assert(r.Downed.Begin(victim,monster))
step(201,helper);step(201.2,helper)
assert(r.Downed.IsReviving(helper) and victim.nw["HVM.Round.BleedEnd"]==230)
''')
lua.execute(source)
lua.execute(r'''
assert(r.Downed.IsDowned(victim) and r.Downed.IsReviving(helper))
assert(victim.nw["HVM.Round.BleedEnd"]==230 and transitions.bleed==1)
for i=1,24 do step(201.2+i*.2,helper) end
assert(records[victim].Status=="alive" and transitions.revive==3)
assert(r.Downed.Begin(victim,monster));victim.HVM_SpawnSerial=8
r.Downed.Tick(now)
assert(not r.Downed.IsDowned(victim) and not victim.nw["HVM.Round.Downed"])
assert(transitions.bleed==1)
''')
# Exact cutoff evidence: input after the hunt deadline cannot start a rescue
# or retroactively erase a continuously held and already traced rescue.
lua.execute(r'''
local d=r.Downed;on=true;HVM.Config.Rounds.Downed.Enabled=true
local cutoff=305
function r.IsHuntOpen() return on and now<cutoff end
victim=make_player(41,1,"alive");helper=make_player(42,1,"alive")
helper.aim=victim;now=300;assert(d.Begin(victim,monster))
step(300,helper)
for i=1,24 do step(300+i*.2,helper) end
now=305.1;helper.aim=nil;input(helper,0)
d.Tick(305)
assert(records[victim].Status=="alive" and transitions.revive==4 and victim.health==35)
cutoff=405;now=400
victim=make_player(43,1,"alive");helper=make_player(44,1,"alive");helper.aim=victim
assert(d.Begin(victim,monster));step(400,helper)
for i=1,23 do step(400+i*.2,helper) end
now=404.8;input(helper,0)
now=405.1;input(helper,IN_USE);d.Tick(405)
assert(d.IsDowned(victim) and transitions.revive==4)
d.ClearAll()
r.IsHuntOpen=nil
''')
# Client verifies HUD availability, own downed display and aimed ally (no remote
# or non-participant prompt). No real rendering; stock GMod smoke is separate.
lua.execute(r'''
SERVER=false CLIENT=true
on=true;HVM.Config.Rounds.Downed.Enabled=true
HVM.Round.GetState=function() return {Phase=on and "active" or "idle"} end
localP=make_player(21,1,"alive")
ally=make_player(22,1,"alive")
function LocalPlayer() return localP end
function ScrW() return 1920 end
function ScrH() return 1080 end
function Color(...) return {...} end
surface={CreateFont=function() end}
TEXT_ALIGN_CENTER=1
texts={}
draw={RoundedBox=function() end,SimpleText=function(t) texts[#texts+1]=t end}
gui={IsGameUIVisible=function() return false end}
input={LookupBinding=function() return "e" end}
''')
lua.execute((ROOT/"ui/cl_round_downed.lua").read_text("utf-8-sig"))
lua.execute(r'''
local function paint()
 texts={};run("HUDPaint","HVM.Round.DownedHUD");return #texts
end
assert(paint()==0)
ally.nw["HVM.Round.Downed"]=true;localP.aim=ally
assert(paint()==0) -- late/nonparticipant
localP.nw["HVM.Round.ReviveEligible"]=true
assert(paint()==2 and texts[1]=="Раненый союзник")
ally.pos=Vector(300,0,0);assert(paint()==0)
ally.pos=Vector(0,0,0);localP.team=2;assert(paint()==0)
localP.team=1;localP.nw["HVM.Round.Downed"]=true;localP.nw["HVM.Round.BleedEnd"]=CurTime()+15
assert(paint()==2 and texts[1]=="Вы ранены")
localP.nw["HVM.Round.ReviveProgress"]=.5
assert(paint()==2 and texts[1]=="Вас поднимают")
on=false;assert(paint()==0)
''')
print("Round downed: armor, deadlines, held-use, roles, cleanup, crawl and HUD PASS")
