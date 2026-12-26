"""Lua 5.1 mocks for team-specific damage and NPC direct-action protection."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]/"gamemode"
lua=LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
SERVER=true CLIENT=false
function IsValid(e) return type(e)=='table' and not e.invalid end
function isfunction(f) return type(f)=='function' end
function Vector(x,y,z) return {x=x,y=y,z=z} end
HVM={Constants={Team={MONSTERS=2}},Monsters={}}
hooks={}
hook={Add=function(_,id,fn) hooks[id]=fn end}
local methods={}
function methods:IsPlayer() return self.player==true end
function methods:IsNPC() return self.npc==true end
function methods:IsNextBot() return self.nextbot==true end
function methods:GetOwner() return self.owner end
function methods:GetNW2Entity() return self.body end
function methods:Team() return self.side end
function entity(data) return setmetatable(data or {},{__index=methods}) end
m1=entity{player=true,side=2};m2=entity{player=true,side=2}
h1=entity{player=true,side=1};h2=entity{player=true,side=1}
other=entity{player=true,side=3};world=entity{}
b1=entity{nextbot=true,HVM_BodyOwner=m1};m1.body=b1
b2=entity{npc=true,HVM_BodyOwner=m2};m2.body=b2
function damage(source,inflictor)
 return {amount=80,force=Vector(1,2,3),GetAttacker=function() return source end,
 GetInflictor=function() return inflictor or source end,
 SetDamage=function(self,n) self.amount=n end,SetDamageForce=function(self,v) self.force=v end}
end
''')
for path in ["monsters/sh_providers.lua","players/sv_damage.lua"]:
    lua.execute((ROOT/path).read_text("utf-8-sig"))
lua.execute(r'''
local gate=hooks['HVM.Combat.MonsterFriendlyFire']
local function blocked(victim,source,inflictor)
 local d=damage(source,inflictor)
 assert(gate(victim,d)==true and d.amount==0 and d.force.x==0)
end
local function allowed(victim,source,inflictor)
 local d=damage(source,inflictor)
 assert(gate(victim,d)==nil and d.amount==80 and d.force.x==1)
end
for _,source in ipairs({m1,b1}) do
 for _,victim in ipairs({m2,b2}) do blocked(victim,source) end
end
local projectile=entity{owner=b1}
blocked(b2,projectile)
blocked(m2,world,projectile) -- explosions carrying their source on the inflictor
allowed(h2,h1);allowed(m2,h1);allowed(h1,b1);allowed(other,b1)
allowed(m1,m1);allowed(b1,b1);allowed(m1,world) -- self and environmental damage
m1.HVM_PendingSelection={}
blocked(m1,h1);blocked(m1,world);blocked(h1,m1)
allowed(b1,h1) -- the real NPC body is not made immune during provider start
m1.HVM_PendingSelection=nil
allowed(m1,h1);allowed(b1,h1)
local npc=entity{npc=true,owner=m1}
allowed(npc,b2);allowed(b2,npc) -- ordinary NPCs remain independent of spawn owner
local stale=entity{nextbot=true,HVM_BodyOwner=m1}
allowed(b2,stale) -- obsolete body is not its owner's current combatant
local cycle=entity{};cycle.owner=cycle
allowed(b2,cycle)
m1.body=nil;m1.HVM_BodySession={body=b1}
blocked(b2,b1) -- synchronous addon Spawn callback before NW2 body publication
m1.body=b1;m1.HVM_BodySession=nil
local called=0
b1.Grab=function(_,target) called=called+1;return target end
b1.JumpscareEntity=b1.Grab
HVM.Monsters.ProtectTargetActions(b1)
assert(b1:Grab(b2)==nil and b1:JumpscareEntity(m2)==nil and called==0)
assert(b1:Grab(h1)==h1 and b1:JumpscareEntity(npc)==npc and called==2)
m1.side=1
assert(b1:Grab(m2)==m2 and called==3) -- team/class changes are checked at use time
HVM.AdminDuty={IsNonCombatant=function(p)return p==other end}
local testNPC=entity{nextbot=true,HVM_AdminTestBody=true,GetPossessor=function()return other end}
blocked(h1,testNPC);blocked(testNPC,h1)
local testProjectile=entity{owner=testNPC}
blocked(h1,testProjectile)
testNPC.GetPossessor=function()return nil end
blocked(h1,testNPC);blocked(h1,world,testProjectile) -- even delayed after release
testNPC.Grab=function()error("test body must never run direct action")end
HVM.Monsters.ProtectTargetActions(testNPC);assert(testNPC:Grab(h1)==nil)
allowed(h1,npc) -- ordinary NPC remains unaffected
''')
print("PASS: monster players/bodies/projectiles protected; human, enemy, NPC, self/world damage retained; grabs/skrimers guarded")
