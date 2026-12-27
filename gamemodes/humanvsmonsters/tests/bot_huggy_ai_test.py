"""AI-specific Huggy swing/LOS, native attack suppression and crouch/repath. Human provider untouched."""
from pathlib import Path
from lupa.lua51 import LuaRuntime
ROOT=Path(__file__).resolve().parents[1]/'gamemode'
lua=LuaRuntime()
lua.execute(r"""
function IsValid(x)return type(x)=='table' and not x.invalid end
function isfunction(x)return type(x)=='function'end function isnumber(x)return type(x)=='number'end function isvector(x)return type(x)=='table' and x.x~=nil end
function math.Clamp(x,lo,hi)return math.min(hi,math.max(lo,x))end
local vm={};vm.__mul=function(a,n)return Vector(a.x*n,a.y*n,a.z*n)end;vm.__add=function(a,b)return Vector(a.x+b.x,a.y+b.y,a.z+b.z)end
function Vector(x,y,z)return setmetatable({x=x,y=y,z=z,Length2DSqr=function(a)return a.x*a.x+a.y*a.y end,GetNormalized=function(a)local n=math.sqrt(a.x*a.x+a.y*a.y+a.z*a.z);return n>0 and Vector(a.x/n,a.y/n,a.z/n) or Vector(0,0,0)end,DistToSqr=function(a,b)return (a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2 end},vm)end
NULL=false;FL_NOTARGET=1;MASK_SHOT=1;MASK_NPCSOLID=2;DMG_CLUB=3;now=0;phase='active';hold=false;los=true;lowBlocked=false;standBlocked=false
function CurTime()return now end
function GetConVar()return {GetBool=function()return false end}end
local function actor(team,x,bot)
 local p={team=team,bot=bot,position=Vector(x,0,0),hp=100}
 function p:IsPlayer()return true end function p:IsNPC()return false end function p:IsNextBot()return false end function p:GetOwner()return NULL end function p:Alive()return self.hp>0 end
 function p:IsBot()return self.bot end function p:Team()return self.team end function p:GetNoDraw()return false end function p:IsFlagSet()return false end
 function p:GetPos()return self.position end function p:WorldSpaceCenter()return self.position+Vector(0,0,30) end
 function p:TakeDamageInfo(d) if hooks['HVM.Combat.MonsterFriendlyFire'](self,d)~=true then self.hp=self.hp-d.damage;self.hits=(self.hits or 0)+1;self.credit=d.attacker end end
 p.rec={Ply=p,Team=team,Status='alive'};return p
end
owner=actor(2,0,true);target=actor(1,60,false);admin=actor(1,20,false);admin.duty=true
body={HVM_BodyOwner=owner,CollisionBounds=Vector(9,9,140),CrouchCollisionBounds=Vector(9,9,50),ModelScale=1,position=Vector(0,0,0),enemy=target,replans=0,audio=0}
function body:IsPlayer()return false end function body:IsNPC()return false end function body:IsNextBot()return true end
function body:IsMarkedForDeletion()return false end function body:GetPos()return self.position end function body:WorldSpaceCenter()return self.position+Vector(0,0,70)end
function body:GetEnemy()return self.enemy end function body:GetForward()return Vector(1,0,0)end velocity=15;function body:GetVelocity()return Vector(velocity,0,0)end
function body:IsOnGround()return true end function body:IsClimbing()return false end function body:IsPlayingAnimation()return false end
function body:IsCrouching()return self.crouch end function body:ToCrouch()self.crouch=true end function body:UnCrouch()self.crouch=false end
function body:FaceTowards(v)self.face=v end function body:LookupSequence()return 1 end
function body:PlaySequenceAndWait(name,rate,fn)
 assert(name=='attack1' and rate==.8);self.animations=(self.animations or 0)+1;local start=now;local hp=target.hp
 now=start+.15;fn(self,.25);assert(target.hp==hp)
 now=start+.35;fn(self,.55);assert(target.hp==hp) -- cycle reached but minimum windup not yet
 now=start+.42;if beforeStrike then beforeStrike()end;fn(self,.55);fn(self,.7);fn(self,1);now=start+.83
end
function body:EmitSound()self.audio=self.audio+1 end
function body:GetPath()return {Invalidate=function()body.replans=body.replans+1 end}end
body.loco={ClearStuck=function()end};function body:SetPos()error('must not teleport')end
session={body=body,linked=true,AutonomousBot=true};owner.HVM_BodySession=session
HVM={Constants={Team={MONSTERS=2,HUMANS=1}},Monsters={ResolvePlayer=function(e)if e==body then return owner elseif IsValid(e) and e:IsPlayer() then return e end end,IsFriendlyFire=function()return false end},
 Round={IsHuntOpen=function()return phase=='active'end,CanCombat=function()return phase=='active'end,GetParticipant=function(p)return p.rec end,Space={GetHold=function()return hold end}},AdminDuty={IsNonCombatant=function(p)return p and p.duty end}}
util={TraceLine=function()return {Hit=not los,StartSolid=false}end,TraceHull=function(q)lastProbe=math.max(lastProbe or 0,math.abs(q.endpos.x-q.start.x));return {Hit=q.maxs.z>100 and standBlocked or lowBlocked,StartSolid=false,AllSolid=false}end}
ents={FindInSphere=function()return {}end};file={Exists=function()return true end};hooks={};hook={Add=function(_,id,f)hooks[id]=f end}
function ErrorNoHalt(s)print(s)end
function DamageInfo() local d={};function d:SetAttacker(v)self.attacker=v end function d:GetAttacker()return self.attacker end function d:SetInflictor(v)self.inflictor=v end function d:GetInflictor()return self.inflictor end function d:SetDamage(v)self.damage=v end function d:SetDamageForce()end function d:SetDamageType()end return d end
""")
lua.execute((ROOT/'monsters/sv_drg.lua').read_text('utf8'))
lua.execute((ROOT/'players/sv_damage.lua').read_text('utf8'))
lua.execute(r"""
local drg=HVM.Monsters.DrG;drg.FixAutonomousHuggy(body,owner,session,{Huggy={BotAI={Damage=35}}})
assert(session.AutonomousHuggy and body.MeleeAttackRange==115)
body:OnMeleeAttack(admin);assert(not body.animations)
phase='preparation';body:OnMeleeAttack(target);assert(not body.animations);phase='active'
body:OnMeleeAttack(target);assert(target.hp==65 and target.hits==1 and target.credit==owner and body.audio==1)
body:OnMeleeAttack(target);assert(target.hp==65 and body.animations==1) -- cooldown
now=2;body:OnMeleeAttack(target);assert(target.hp==30 and target.hits==2)
now=4;body:OnMeleeAttack(target);assert(target.hp==-5 and target.hits==3)
-- Restore a living target; native damage outside the exact strike token is denied.
target.hp=100;local d=DamageInfo();d:SetAttacker(owner);d:SetInflictor(body);d:SetDamage(420);target:TakeDamageInfo(d);assert(target.hp==100)
body:Grab(target);body:AttackFunction();body:OnContact(target);body:OnLandOnGround();assert(target.hp==100)
now=6;los=false;body:OnMeleeAttack(target);assert(target.hp==100);los=true
now=8;beforeStrike=function()los=false end;body:OnMeleeAttack(target);assert(target.hp==100);beforeStrike=nil;los=true
now=10;beforeStrike=function()phase='finished'end;body:OnMeleeAttack(target);assert(target.hp==100);beforeStrike=nil;phase='active'
now=12;beforeStrike=function()target.position=Vector(500,0,0)end;body:OnMeleeAttack(target);assert(target.hp==100);beforeStrike=nil;target.position=Vector(60,0,0)
-- Both hulls blocked: never force through a wall; low fits under an overhang.
now=20;velocity=550;standBlocked=true;lowBlocked=true;body:CustomThink();assert(not body:IsCrouching() and lastProbe>=98 and lastProbe<=128);velocity=15
now=20.2;lowBlocked=false;body:CustomThink();assert(body:IsCrouching() and body.replans==1)
now=20.4;body:CustomThink();assert(body:IsCrouching());standBlocked=false
now=20.6;body:CustomThink();assert(body:IsCrouching());now=21;body:CustomThink();assert(not body:IsCrouching() and body.replans>=2)
local replans=body.replans;now=23;body:OnStuck();body:OnStuck();assert(body.replans==replans+1)
""")
print('PASS: AI Huggy exact 3 hits, windup/cooldown, native bypass denied, LOS/range/phase, crouch and bounded replan')
