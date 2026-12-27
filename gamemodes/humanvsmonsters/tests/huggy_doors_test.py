"""Regression for Huggy's Workshop DestroyedDoor active submodel copy."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
function IsValid(e) return type(e)=='table' and not e.invalid end
function isfunction(f) return type(f)=='function' end
local V={}
function V:__mul(n) return Vector(self.x*n,self.y*n,self.z*n) end
function Vector(x,y,z) return setmetatable({x=x,y=y,z=z},{__index=V,__mul=V.__mul}) end
HVM={Monsters={}}
local function noop() end
local function modelDoor()
 return {
  class="prop_door_rotating",pos=Vector(100,50,5),ang={yaw=90},skin=3,
  groups={[0]=2,[1]=0,[2]=1},
  GetClass=function(self) return self.class end, IsMarkedForDeletion=function(self) return self.removed end,
  GetBodyGroups=function() error("descriptors are not active values") end,
  GetNumBodyGroups=function() return 3 end,GetBodygroup=function(self,id) return self.groups[id] end,
  GetSkin=function(self) return self.skin end,GetModel=function() return "models/door.mdl" end,
  GetPos=function(self) return self.pos end,GetAngles=function(self) return self.ang end,
  EmitSound=function(self) self.sounded=true end,Remove=function(self) self.removed=true end}
end
function fresh()
 door=modelDoor()
 brush={GetClass=function() return "func_door" end,IsMarkedForDeletion=function() return false end,
   Fire=function(self,v) self.command=v end}
 brush2={GetClass=function() return "func_door_rotating" end,IsMarkedForDeletion=function() return false end,
   Fire=function(self,v) self.command=v end}
 unrelated={GetClass=function() return "prop_physics" end,IsMarkedForDeletion=function() return false end}
 bot={DestroyedDoor=function() error("original broken callback was invoked") end,
   LocalToWorld=function(_,v) return v end,GetForward=function() return Vector(1,0,0) end,
   CustomThink=function(self) self:DestroyedDoor() end}
 created=nil
end
fresh()
ents={
 FindInSphere=function(point,radius)
  assert(point.z==5 and radius==50)
  return {door,brush,brush2,unrelated}
 end,
 Create=function(class)
  assert(class=="prop_physics")
  if creationFails then return nil end
  created={
   SetModel=function(self,v) self.model=v end,SetPos=function(self,v) self.pos=v end,
   SetAngles=function(self,v) self.ang=v end,SetCustomCollisionCheck=function(self,v) self.custom=v end,
   SetSkin=function(self,v) self.skin=v end,GetNumBodyGroups=function() return 3 end,
   GetBodygroupCount=function() return 3 end,groups={},
   SetBodyGroups=function() error("native SetBodyGroups expects string") end,
   SetBodygroup=function(self,id,v) assert(self.spawned);self.groups[id]=v end,
   IsMarkedForDeletion=function(self) return self.invalid end,Remove=function(self) self.invalid=true end,
   Spawn=function(self) assert(not door.removed);self.spawned=true;self.invalid=spawnFails end,
   GetPhysicsObject=function(self) return not noPhysics and self.physics or nil end,
   physics={GetMassCenter=function() return Vector(1,2,3) end,
     ApplyForceOffset=function() error("local center cannot be passed as world point") end,
     ApplyForceCenter=function(self,v) self.force=v end}
  }
  return created
 end}
''')
lua.execute((ROOT/"monsters/sv_drg.lua").read_text("utf-8-sig"))
lua.execute(r'''
local fix=HVM.Monsters.DrG.FixHuggyDoors
local originalThink=bot.CustomThink
fix(bot)
assert(bot.CustomThink==originalThink)
bot:CustomThink()
assert(door.removed and door.sounded)
assert(created.spawned and created.model=="models/door.mdl" and created.pos==door.pos and created.ang==door.ang)
assert(created.groups[0]==2 and created.groups[1]==0 and created.groups[2]==1 and created.skin==3 and created.custom)
assert(created.pos.x==100 and created.physics.force.x==30000 and created.physics.force.y==0)
assert(brush.command=="Open" and brush2.command=="Open")
local prior=created
bot:CustomThink()
assert(created==prior) -- removed map door must not produce another physics entity
fresh();creationFails=true;fix(bot);bot:CustomThink()
assert(not door.removed and not door.sounded and not created)
creationFails=false;spawnFails=true;fresh();fix(bot);bot:CustomThink()
assert(created.invalid and not door.removed and not door.sounded)
spawnFails=false;noPhysics=true;fresh();fix(bot);bot:CustomThink()
assert(created.spawned and created.invalid and not door.removed and not door.sounded)
''')
spawn=(ROOT/"monsters/sv_drg.lua").read_text("utf-8-sig")
# Exercise actual drg.Spawn dispatch for both aliases and an unrelated NPC.
lua.execute(r'''
function isnumber(v)return type(v)=='number'end
local drg=HVM.Monsters.DrG
HVM.Monsters.FindSpawn=function()return Vector(0,0,0)end
local melee,compat=0,0
drg.FixHuggyMelee=function()melee=melee+1 end
drg.InstallRoundInputGate=function()end
HVMHuggyCompat={Configure=function()compat=compat+1 end}
for _,row in ipairs({{"npc_drg_huggy_wuggy",true},{"npc_drg_hvm_huggy_wuggy",true},{"npc_other",false}})do
 fresh();noPhysics=false
 local ply={DrG_IsPossessing=function()return true end};local session={body=bot}
 local broken=bot.DestroyedDoor;bot.IsDrGNextbot=true;bot.CollisionBounds=Vector(9,9,140);bot.ModelScale=1
 function bot:Possess()return "ok"end function bot:Dispossess()end function bot:IsPossessor()return true end
 function bot:SetAIDisabled()end function bot:SetPos()end function bot:Activate()end
 function bot:IsMarkedForDeletion()return false end
 function bot:Spawn()assert((self.DestroyedDoor~=broken)==row[2]);if row[2] then self:CustomThink();assert(door.removed)end end
 assert(drg.Spawn(ply,{EntityClass=row[1]},session))
end
assert(melee==2 and compat==2)
''')
assert 'drg.FixHuggyDoors(body);drg.FixHuggyMelee(body,ply,session)' in spawn
assert spawn.index('drg.FixHuggyMelee(body,ply,session)') < spawn.index('body:Spawn()')
# Melee behavior is covered in depth by huggy_melee_test.py, including the
# real gesture callback and delayed native attack instead of a synchronous event.
print("PASS: Huggy copies active door submodels/skin and physical replacement, brush doors open, failed creation preserves original, no duplicate")
