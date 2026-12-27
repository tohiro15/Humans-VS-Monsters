"""Actual DrG provider entrypoint: hidden bot proxy, native autonomous NPC, eligibility and attribution."""
from pathlib import Path
from lupa.lua51 import LuaRuntime
ROOT=Path(__file__).resolve().parents[1]/'gamemode'
lua=LuaRuntime()
lua.execute(r"""
function IsValid(x)return type(x)=='table' and not x.invalid end
function isfunction(x)return type(x)=='function'end function isnumber(x)return type(x)=='number'end
local vm={};vm.__mul=function(a,n)return Vector(a.x*n,a.y*n,a.z*n)end;vm.__unm=function(a)return Vector(-a.x,-a.y,-a.z)end
function Vector(x,y,z)return setmetatable({x=x,y=y,z=z,DistToSqr=function(a,b)return (a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2 end},vm)end
NULL=false;FL_NOTARGET=1;SOLID_NONE=0;MOVETYPE_NONE=0;COLLISION_GROUP_IN_VEHICLE=10;D_NU=1;D_HT=2
phase='preparation';hold=false;ignore=false;activeEnabled=0
function GetConVar()return {GetBool=function()return ignore end}end
local function actor(id,team,bot)
 local p={id=id,team=team,bot=bot,move=2,solid=3,collision=5,draw=false,notarget=false,position=Vector(id,0,0)}
 function p:IsPlayer()return true end function p:IsNPC()return false end function p:IsNextBot()return false end
 function p:Alive()return not self.dead end function p:IsBot()return self.bot end function p:Team()return self.team end
 function p:GetPos()return self.position end function p:GetVelocity()return Vector(0,0,0)end function p:SetVelocity()end
 function p:GetMoveType()return self.move end function p:SetMoveType(v)self.move=v end
 function p:GetSolid()return self.solid end function p:SetSolid(v)self.solid=v end function p:IsSolid()return self.solid~=0 end function p:SetNotSolid(v)self.notSolid=v end
 function p:GetCollisionGroup()return self.collision end function p:SetCollisionGroup(v)self.collision=v end
 function p:GetNoDraw()return self.draw end function p:SetNoDraw(v)self.draw=v end function p:SetNoTarget(v)self.notarget=v end function p:IsFlagSet()return self.notarget end
 function p:StripWeapons()self.stripped=true end function p:DrG_IsPossessing()return false end
 p.rec={Ply=p,Team=team,Status='alive'};return p
end
bot=actor(1,2,true);human=actor(2,1,false);far=actor(8,1,false);admin=actor(3,1,false);admin.duty=true
friend=actor(4,2,true);down=actor(5,1,false);down.rec.Status='downed';observer=actor(6,3,false)
function body_for(owner)
 local b={HVM_BodyOwner=owner,IsDrGNextbot=true,CollisionBounds=Vector(9,9,140),ModelScale=1,relationships={},pos=Vector(0,0,0)}
 function b:IsMarkedForDeletion()return false end function b:IsPlayer()return false end function b:IsNPC()return false end function b:IsNextBot()return true end
 function b:SetAIDisabled(v)self.disabled=v;if not v then activeEnabled=activeEnabled+1;self:SetEnemy(self:OnUpdateEnemy())end end
 function b:GetNW2Bool()return self.disabled end function b:SetDefaultRelationship(v)self.default=v end
 function b:SetEntityRelationship(t,v)self.relationships[t]=v end function b:SetEnemy(e)self.enemy=e;self.nemesis=false end
 function b:SetNemesis(e)self.enemy=e;self.nemesis=true end function b:GetEnemy()return self.enemy end
 function b:SetPos(v)self.pos=v end function b:GetPos()return self.pos end function b:Spawn()self.spawned=true end function b:Activate()end
 function b:Possess(p)self.possessed=true;return 'ok'end function b:Dispossess()self.possessed=false end function b:IsPossessor()return self.possessed end
 function b:Grab(t)self.grabbed=t end
 return b
end
body=body_for(bot);session={body=body};bot.HVM_BodySession=session
player={Iterator=function()return ipairs({bot,human,far,admin,friend,down,observer})end}
HVM={Config={Rounds={AutonomousBotMonsters=true}},Constants={Team={HUMANS=1,MONSTERS=2}},Monsters={FindSpawn=function()return Vector(0,0,0)end,
 ResolvePlayer=function(e)if e and e.HVM_BodyOwner then return e.HVM_BodyOwner elseif IsValid(e) and e:IsPlayer()then return e end end,
 IsFriendlyFire=function(a,b)return false end,IsRestrictedOwner=function(p)return p and p.restricted or false end},
 AdminDuty={IsNonCombatant=function(p)return p and p.duty end},Round={IsDriving=function()return true end,IsHuntOpen=function()return phase=='active'end,
 CanCombat=function(p)return phase=='active' and p.rec.Status=='alive' and not p.reviving end,GetParticipant=function(p)return p.rec end,Space={GetHold=function()return hold end}}}
hooks={};hook={Add=function(ev,id,f)hooks[id]=f end};timer={Create=function(name,_,_,f)tick=f end}
function damage(source) return {GetAttacker=function()return source end,GetInflictor=function()return source end,SetAttacker=function(self,p)self.attacker=p end,SetDamage=function(self,v)self.damage=v end,SetDamageForce=function()end} end
""")
lua.execute((ROOT/'monsters/sv_drg.lua').read_text('utf8'))
lua.execute(r"""
local drg=HVM.Monsters.DrG
assert(drg.Spawn(bot,{EntityClass='npc_test'},session));assert(session.AutonomousBot and body.spawned and not body.possessed and body.disabled and bot.draw and bot.notarget and bot.move==0 and bot.solid==0 and bot.stripped)
assert(not drg.AutonomousCanAct(bot,session));session.linked=true
local cmd={ClearMovement=function(self)self.m=true end,ClearButtons=function(self)self.b=true end};hooks['HVM.DrG.InertBotProxy'](bot,cmd);assert(cmd.m and cmd.b)
body:SetEnemy(human);assert(not body:GetEnemy());tick();assert(activeEnabled==0 and body.disabled)
phase='active';hold=true;tick();assert(activeEnabled==0);hold=false;tick();assert(activeEnabled==1 and not body.disabled and body:GetEnemy()==human and body.relationships[human]==D_HT and body.relationships[far]==D_HT)
assert(not body.relationships[admin] and not body.relationships[friend] and not body.relationships[down] and not body.relationships[observer]);assert(body:ShouldIgnore(admin) and not body:ShouldIgnore(human))
body:SetNemesis(admin);assert(not body:GetEnemy());body:SetEnemy(friend);assert(not body:GetEnemy())
local d={SetAttacker=function(self,p)self.attacker=p end};assert(body:OnDealtDamage(admin,d)==true and not d.attacker);body:OnDealtDamage(human,d);assert(d.attacker==bot)
human.reviving=true;assert(not HVM.Round.CanCombat(human) and drg.AutonomousTarget(human) and not body:ShouldIgnore(human))
body:SetEnemy(human);assert(body:GetEnemy()==human);d.attacker=nil;body:OnDealtDamage(human,d);assert(d.attacker==bot)
human.reviving=false
human.restricted=true;body:SetEnemy(human);assert(not body:GetEnemy());tick();assert(body.relationships[human]==D_NU and body:OnUpdateEnemy()==far)
phase='finished';tick();assert(body.disabled and not body:GetEnemy());assert(body:OnDealtDamage(far,d)==true)
phase='active';bot.restricted=true;tick();assert(body.disabled and activeEnabled==1);bot.restricted=false;tick();assert(activeEnabled==2)
""")
lua.execute((ROOT/'players/sv_damage.lua').read_text('utf8'))
lua.execute(r"""
local attack=hooks['HVM.Combat.MonsterFriendlyFire'];human.restricted=false
local d=damage(human);assert(attack(bot,d)==true and d.damage==0)
d=damage(body);assert(attack(admin,d)==true and d.damage==0)
human.reviving=true;d=damage(body);assert(attack(human,d)~=true and d.damage~=0);human.reviving=false
HVM.Monsters.ProtectTargetActions(body);body:Grab(admin);assert(not body.grabbed);body:Grab(human);assert(body.grabbed==human)
-- Once both bodies are active, a timer tick scans players only once.
-- Direct action callbacks still reject targets before the next timer tick.
local drg=HVM.Monsters.DrG
local second=body_for(friend)
local other={body=second}
friend.HVM_BodySession=other
assert(drg.Spawn(friend,{EntityClass='npc_test'},other))
other.linked=true
tick()
local scans,iterator=0,player.Iterator
player.Iterator=function() scans=scans+1;return iterator() end
tick()
assert(scans==1 and body.relationships[human]==D_HT and second.relationships[human]==D_HT)
human.restricted=true
assert(body:ShouldIgnore(human) and second:ShouldIgnore(human))
tick()
assert(body.relationships[human]==D_NU and second.relationships[human]==D_NU)
friend.restricted=true;human.restricted=false;tick()
assert(second.disabled and not body.disabled and body.relationships[human]==D_HT)
friend.restricted=false;tick()
assert(not second.disabled and second.relationships[human]==D_HT)
drg.Release(friend,other)
player.Iterator=iterator
local drg=HVM.Monsters.DrG;drg.Release(bot,session);assert(not bot.draw and not bot.notarget and bot.move==2 and bot.solid==3 and bot.collision==5 and not bot.notSolid and body.disabled)
""")
print('PASS: autonomous DrG bot proxy/phase/target/death-safe attribution/restore')
