"""Managed Huggy: actual HP loss from humans slows once, both control modes, no raw damage bypass."""
from pathlib import Path
from lupa.lua51 import LuaRuntime
ROOT=Path(__file__).resolve().parents[1]/'gamemode';lua=LuaRuntime()
lua.execute(r"""
function IsValid(x)return type(x)=='table' and not x.invalid end
function isnumber(x)return type(x)=='number'end function isfunction(x)return type(x)=='function'end
function math.Clamp(x,lo,hi)return math.min(hi,math.max(lo,x))end
function Vector(x,y,z)return {x=x,y=y,z=z}end
now=0;phase='active';blocked=false;armor=false;speed=550
function CurTime()return now end
NULL=false;FL_NOTARGET=1
local function actor(team,bot)
 local p={team=team,bot=bot,rec={Team=team,Status='alive'}}
 p.rec.Ply=p
 function p:IsPlayer()return true end function p:IsNPC()return false end function p:IsNextBot()return false end
 function p:Team()return self.team end function p:Alive()return not self.dead end function p:IsBot()return self.bot end
 function p:GetOwner()return NULL end function p:GetNoDraw()return false end
 return p
end
human=actor(1,false);monster=actor(2,false);world={IsPlayer=function()return false end,IsNPC=function()return false end,IsNextBot=function()return false end,GetOwner=function()return NULL end}
function fresh(bot)
 monster.bot=bot
 body={hp=2000,HVM_BodyOwner=monster};function body:IsPlayer()return false end function body:IsNPC()return false end function body:IsNextBot()return true end
 function body:IsMarkedForDeletion()return false end function body:Health()return self.hp end function body:OnUpdateSpeed()return speed end function body:IsClimbing()return false end
 session={body=body,linked=true,AutonomousBot=bot};monster.HVM_BodySession=session
end
fresh(false)
HVM={Constants={Team={HUMANS=1,MONSTERS=2}},Monsters={ResolvePlayer=function(e)if e==body then return monster elseif IsValid(e) and e:IsPlayer()then return e end end,IsFriendlyFire=function()return false end,
 IsRestrictedOwner=function(p)return p and p.restricted or false end,AbsorbManagedArmor=function()return armor end},
 Round={IsHuntOpen=function()return phase=='active'end,CanCombat=function(p)return phase=='active' and not p.restricted end,GetParticipant=function(p)return p.rec end,BlockDamage=function()return blocked or phase~='active'end},AdminDuty={IsNonCombatant=function(p)return p and p.duty end}}
hooks={};hook={Add=function(_,id,f)hooks[id]=f end}
function makeDamage(p,amount)local d={amount=amount,p=p};function d:GetAttacker()return self.p end function d:GetInflictor()return self.p end function d:GetDamage()return self.amount end function d:SetDamage(v)self.amount=v end function d:SetDamageForce()end return d end
function strike(p,amount,loss,took)
 local d=makeDamage(p,amount);local denied=hooks['HVM.Combat.MonsterFriendlyFire'](body,d)==true
 if not denied and took then body.hp=body.hp-loss end
 hooks['HVM.Huggy.ActualHitSlow'](body,d,not denied and took)
end
""")
lua.execute((ROOT/'monsters/sv_drg.lua').read_text('utf8'))
lua.execute((ROOT/'players/sv_damage.lua').read_text('utf8'))
lua.execute(r"""
local drg=HVM.Monsters.DrG
for _,bot in ipairs({false,true})do
 fresh(bot);now=0;speed=550;phase='active';drg.ConfigureHuggyHitSlow(body,monster,session,{Huggy={}})
 assert(body:OnUpdateSpeed()==550)
 strike(human,10,10,true);assert(math.abs(body:OnUpdateSpeed()-451)<.001 and session.HuggySlow.untilAt==.5)
 speed=100;assert(body:OnUpdateSpeed()==82);speed=550
 now=.2;strike(human,10,10,true);assert(session.HuggySlow.untilAt==.5 and session.HuggySlow.nextAt==.8)
 now=.51;assert(body:OnUpdateSpeed()==550);strike(human,10,10,true);assert(body:OnUpdateSpeed()==550)
 now=.81;strike(human,10,10,true);assert(body:OnUpdateSpeed()<550)
 phase='finished';assert(body:OnUpdateSpeed()==550);phase='active';now=2
 blocked=true;strike(human,20,20,true);blocked=false;assert(body:OnUpdateSpeed()==550)
 armor=true;strike(human,20,0,true);armor=false;assert(body:OnUpdateSpeed()==550)
 strike(human,0,0,true);strike(human,20,0,true);strike(human,20,0,false);assert(body:OnUpdateSpeed()==550)
 strike(world,10,10,true);assert(body:OnUpdateSpeed()==550)
 human.restricted=true;strike(human,10,10,true);human.restricted=false;assert(body:OnUpdateSpeed()==550)
 human.duty=true;strike(human,10,10,true);human.duty=false;assert(body:OnUpdateSpeed()==550)
 body.hp=10;strike(human,20,10,true);assert(body:OnUpdateSpeed()==550)
end
""")
print('PASS: actual nonlethal HP hit slow, no stacking, cooldown/recovery, both AI/player control, zero/armor/world/blocked/protected/phase')
