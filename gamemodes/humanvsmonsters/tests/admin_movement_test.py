"""Mock actual HVM teleport helper; SAM's permission/target parser is untouched."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
function IsValid(v) return type(v)=='table' and not v.invalid end
function isfunction(v) return type(v)=='function' end
local V={}
V.__index=V
function Vector(x,y,z) return setmetatable({x=x,y=y,z=z},V) end
function V:__unm() return Vector(-self.x,-self.y,-self.z) end
function V:__add(o) return Vector(self.x+o.x,self.y+o.y,self.z+o.z) end
function V:__sub(o) return Vector(self.x-o.x,self.y-o.y,self.z-o.z) end
function isvector(v) return getmetatable(v)==V end
local E={}
function E:IsPlayer() return self.isplayer end
function E:Alive() return not self.dead end
function E:GetHull() return Vector(-16,-16,0),Vector(16,16,72) end
function E:GetCollisionBounds() return Vector(-55,-55,0),Vector(55,55,180) end
function E:GetVelocity() return Vector(10,0,0) end
function E:GetPos() return self.pos end
function E:EyePos() return self.pos end
function E:EyeAngles() return self.ang or {} end
function E:SetEyeAngles(v) self.ang=v end
function E:IsMarkedForDeletion() return self.removing end
function E:InVehicle() return false end
function E:sam_get_exclusive() return self.exclusive end
function E:sam_send_message(msg) self.message=msg end
function E:Name() return 'tester' end
function V:Angle() return {} end
function V:__mul(n) return Vector(self.x*n,self.y*n,self.z*n) end
function E:SetVelocity(v) self.velocity=v end
function E:SetPos(v) self.pos=v end
function E:ExitVehicle() self.exited=true end
function E:Team() return self.team or 1 end
function E:GetObserverMode() return self.obs or 0 end
function E:GetObserverTarget() return self.follow end
function E:Spectate(mode) self.obs=mode end
function E:SpectateEntity(target) self.follow=target end
function E:GetMoveType() return self.move or 2 end
function E:SetMoveType(mode) self.move=mode end
function E:Spawn() self.spawnCalls=(self.spawnCalls or 0)+1;self.dead=false;self.move=2 end
TEAM_SPECTATOR=1002 OBS_MODE_ROAMING=6 MOVETYPE_OBSERVER=10 MOVETYPE_NOCLIP=8 MASK_SOLID=123
NULL={invalid=true}
function entity(player,x) return setmetatable({isplayer=player,pos=Vector(x,0,0)}, {__index=E}) end
monster=entity(true,9000);body=entity(false,90)
monster.body=body;monster.HVM_BodySession={body=body,linked=true}
body.HVM_BodyOwner=monster
body.loco={SetVelocity=function(self,v) self.velocity=v end,ClearStuck=function(self) self.cleared=true end}
admin=entity(true,1000)
HVM={Monsters={GetBody=function(ply) return nil end},Classes={ForPlayer=function(ply)
 return {Backend=ply==monster and 'drgbase' or 'player'} end}}
function HVM.Monsters.FindSpawn(ent,ply,mins,maxs,destination,target)
  checked={ent=ent,player=ply,mins=mins,maxs=maxs,destination=destination,target=target}
  if blocked then return nil end
  return Vector(destination.x+125,destination.y,destination.z)
end
''')
lua.execute((ROOT / "gamemode/monsters/sv_admin_movement.lua").read_text("utf-8-sig"))
lua.execute(r'''
assert(HVM.Monsters.TeleportPhysical(admin,body.pos))
assert(admin.pos.x==215 and checked.destination.x==90 and checked.maxs.z==72 and admin.exited)
assert(HVM.Monsters.TeleportPhysical(monster,admin.pos))
assert(body.pos.x==340 and monster.pos.x==9000 and checked.ent==body and checked.maxs.z==180)
assert(body.loco.cleared and body.loco.velocity.x==0)
blocked=true
assert(not HVM.Monsters.TeleportPhysical(monster,Vector(200,0,0)) and body.pos.x==340)
blocked=false;monster.HVM_BodySession.dying=true
assert(not HVM.Monsters.TeleportPhysical(monster,Vector(400,0,0)) and body.pos.x==340)
monster.HVM_BodySession.dying=nil
local commands={}
nativeCalls={}
for _,n in ipairs({'goto','bring','return'}) do commands[n]={on_execute=function() nativeCalls[n]=(nativeCalls[n] or 0)+1 end,permission=n} end
sam={command={get_command=function(n) return commands[n] end},player={send_message=function(_,name) lastMessage=name end}}
commandRegistry=commands
hooks={}
hook={Add=function(name,_,f) hooks[name]=f end}
timer={Simple=function(_,f) f() end}
SAM_LOADED=true -- existing registered commands on server; the addon's module won't reload
''')
bridge=(ROOT / "gamemode/monsters/sv_admin_sam.lua").read_text("utf-8-sig")
lua.execute(bridge)
lua.execute(bridge) # simulate HVM AutoRefresh, existing SAM descriptor remains
lua.execute(r'''
local commands=commandRegistry
assert(commands["goto"].permission=="goto")
local old=admin.pos
commands["goto"].on_execute(admin,{monster})
assert(checked.target==body and checked.destination==body.pos and admin.pos.x==body.pos.x+125)
assert(admin.sam_tele_pos==old and lastMessage=='goto' and not nativeCalls["goto"])
monster.HVM_BodySession.dying=true;old=admin.pos
commands["goto"].on_execute(admin,{monster})
assert(admin.pos==old and not nativeCalls["goto"] and admin.message)
monster.HVM_BodySession.dying=nil
local saved=monster.HVM_BodySession;monster.HVM_BodySession=nil
commands["goto"].on_execute(admin,{monster})
assert(admin.pos==old and not nativeCalls["goto"]) -- missing body may never target proxy
monster.HVM_BodySession=saved
local human=entity(true,55)
commands["goto"].on_execute(admin,{human});assert(nativeCalls["goto"]==1)
local oldBody=body.pos
commands.bring.on_execute(admin,{monster})
assert(checked.target==admin and body.pos.x==admin.pos.x+125 and monster.pos.x==9000 and monster.sam_tele_pos==oldBody)
commands["return"].on_execute(admin,{monster})
assert(body.pos.x==oldBody.x+125 and monster.sam_tele_pos==nil and lastMessage=='returned')
-- Authorized existing round observer never goes through native Spawn(),
-- even when teleporting to a managed monster. Check camera hull and mode.
HVM.Round={CanFreeObserve=function(p)return p.freeAllowed==true end}
HVM.AdminDuty={CanNoClip=function(p)return p.noclipAllowed==true end}
util={IsInWorld=function()return true end,TraceHull=function(q)
 assert(q.mask==MASK_SOLID and q.mins.z==-6 and q.maxs.z==6)
 return {Hit=observerBlocked==true,StartSolid=false,AllSolid=false}
end}
local observer=entity(true,500)
observer.dead=true;observer.team=TEAM_SPECTATOR;observer.obs=OBS_MODE_ROAMING;observer.move=MOVETYPE_OBSERVER
observer.HVM_RoundFreeObserver=true;observer.freeAllowed=true
local oldObserver=observer.pos
-- Simulate engine relocation disturbing movement while keeping observer status.
observer.SetPos=function(self,pos)self.pos=pos;self.move=2 end
commands["goto"].on_execute(observer,{human})
assert(observer.dead and observer.spawnCalls==nil and observer.move==MOVETYPE_OBSERVER
 and observer.obs==OBS_MODE_ROAMING and observer.pos.x==human.pos.x+64 and observer.sam_tele_pos==oldObserver)
assert(nativeCalls["goto"]==1 and lastMessage=='goto')
commands["return"].on_execute(admin,{observer})
assert(observer.dead and observer.pos.x==oldObserver.x and observer.move==MOVETYPE_OBSERVER and observer.sam_tele_pos==nil)
commands["goto"].on_execute(observer,{monster})
assert(observer.dead and observer.pos.x==body.pos.x+64 and observer.spawnCalls==nil and observer.move==MOVETYPE_OBSERVER)
local beforeBring=observer.pos
commands.bring.on_execute(admin,{observer})
assert(observer.dead and observer.pos.x==admin.pos.x+64 and observer.sam_tele_pos==beforeBring and observer.move==MOVETYPE_OBSERVER and not observer.spawnCalls)
-- No safe camera destination means no relocation or saved return overwrite.
observerBlocked=true;local beforeBlocked,returnPos=observer.pos,observer.sam_tele_pos
commands["goto"].on_execute(observer,{human})
assert(observer.pos==beforeBlocked and observer.sam_tele_pos==returnPos and observer.dead)
observerBlocked=false
-- Unauthorized / restricted dead actors cannot use the observer helper.
observer.freeAllowed=false;observer.move=2;observer.exclusive='frozen'
assert(not HVM.Monsters.TeleportPhysical(observer,human.pos,human) and observer.move==2)
commands["goto"].on_execute(observer,{monster});assert(observer.pos==beforeBlocked and observer.move==2)
-- Native ordinary living path is preserved; only previously authorized
-- noclip can be restored if the real executor disturbed its move type.
local new={permission="goto",on_execute=function(ply) recreatedFallback=true;ply.move=2 end}
commands["goto"]=new;hooks["SAM.CommandModified"]("goto",new)
commands["goto"].on_execute(admin,{monster});assert(checked.target==body and not recreatedFallback)
commands["goto"].on_execute(admin,{human});assert(recreatedFallback)
admin.move=MOVETYPE_NOCLIP;admin.noclipAllowed=true
commands["goto"].on_execute(admin,{human});assert(admin.move==MOVETYPE_NOCLIP)
admin.noclipAllowed=false
commands["goto"].on_execute(admin,{human});assert(admin.move==2)
''')
lua.execute(r'''
MASK_PLAYERSOLID=101 MASK_NPCSOLID=202 MASK_SOLID_BRUSHONLY=303
hook={Add=function() end}
util={IsInWorld=function() return true end,
 TraceHull=function(q)
  lastHullMask=q.mask
  return {Hit=playerclip and q.mask==MASK_PLAYERSOLID,StartSolid=false,AllSolid=false}
 end,
 TraceLine=function(q)
  lastFloorMask=q.mask
  if q.mask==MASK_SOLID_BRUSHONLY then return {Hit=false} end
  lastFloorFilter=q.filter
  return {Hit=true,StartSolid=false,HitNormal={z=1},HitPos=Vector(q.start.x,q.start.y,0)}
 end}
function Angle() return {Forward=function() return Vector(1,0,0) end} end
''')
lua.execute((ROOT / "gamemode/monsters/sv_providers.lua").read_text("utf-8-sig"))
lua.execute(r'''
local m=HVM.Monsters
playerclip=true
assert(not m.HasRoom(admin,admin,admin.pos,admin:GetHull()) and lastHullMask==MASK_PLAYERSOLID)
assert(m.HasRoom(body,monster,body.pos,body:GetCollisionBounds()) and lastHullMask==MASK_NPCSOLID)
playerclip=false
local pmin,pmax=admin:GetHull()
assert(m.FindSpawn(admin,admin,pmin,pmax,body.pos))
assert(lastHullMask==MASK_PLAYERSOLID and lastFloorMask==MASK_PLAYERSOLID)
local bmin,bmax=body:GetCollisionBounds()
assert(m.FindSpawn(body,monster,bmin,bmax,admin.pos))
assert(lastHullMask==MASK_NPCSOLID and lastFloorMask==MASK_NPCSOLID)
local near=m.FindSpawn(admin,admin,pmin,pmax,body.pos,body)
assert(near and near.x==body.pos.x+128 and lastFloorFilter[3]==body)
''')
sam=(ROOT.parents[1] / "addons/[admin-system] sam/lua/sam/modules/teleport.lua").read_text("utf-8-sig")
assert 'SetPermission("goto", "admin")' in sam and 'SetPermission("bring", "admin")' in sam
assert 'server("monsters/sv_admin_sam.lua")' in (ROOT/"gamemode/shared.lua").read_text("utf-8-sig")
print("PASS: actual SAM executor bridge (registered and reloaded), authoritative NPC session, no proxy fallback, ordinary commands, bring/return, safe masks and floor")
