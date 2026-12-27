"""Real SAM fun descriptors and HVM managed-body bridge/armor mock test."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]
G=ROOT/"gamemode"
lua=LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
SERVER=true CLIENT=false
function IsValid(e)return type(e)=="table" and not e.removed and not e.console end
function isfunction(f)return type(f)=="function"end
function Vector(x,y,z)return {x=x,y=y,z=z} end
function Angle(x,y,z)return {x=x,y=y,z=z} end
NULL={removed=true}
HVM={Monsters={},Classes={ForPlayer=function(p)return p.class end},Constants={Team={MONSTERS=2}}}
hooks={}
hook={Add=function(_,id,f)hooks[id]=f end}
timer={Simple=function(_,f)f()end}
local E={}
function E:IsPlayer()return self.player==true end
function E:IsNPC()return self.npc==true end
function E:IsNextBot()return self.nextbot==true end
function E:Alive()return not self.dead end
function E:IsMarkedForDeletion()return self.removing end
function E:Team()return self.team end
function E:Health()return self.hp end
function E:GetMaxHealth()return self.maxhp end
function E:SetHealth(n)self.hp=n end
function E:Armor()return self.armor end
function E:SetArmor(n)self.armor=n end
function E:SetNW2Int(k,v)self[k]=v end
function E:SetNW2Entity(k,v)self[k]=v end
function E:GetNW2Entity(k)return self[k]end
function E:GetOwner()return self.owner end
function E:IsOnFire()return self.fire~=nil end
function E:Ignite(n)self.fire=n end
function E:Extinguish()self.fire=nil end
function E:sam_send_message(msg)self.message=msg end
function E:Remove()self.removed=true end
function ent(t)return setmetatable(t,{__index=E})end
admin=ent{player=true,team=3};console={console=true}
human=ent{player=true,team=1,hp=100,armor=25}
owner=ent{player=true,team=2,hp=111,armor=77,class={Backend="drgbase"}}
body=ent{nextbot=true,team=2,hp=350,maxhp=400,HVM_BodyOwner=owner}
owner.HVM_BodySession={body=body,linked=true,provider={Release=function()end}}
owner["HVM.Body"]=body
other=ent{player=true,team=2,hp=100}
pending=ent{player=true,team=2,hp=200,armor=5,class={Backend="drgbase"}}
commands={};msgs={}
sam={command={},language={get=function(k)return k end},hook_first=function()end,player={send_message=function(p,n,t)msgs[#msgs+1]={p=p,n=n,t=t}end}}
function sam.command.set_category()end
function sam.command.get_command(n)return commands[n]end
function sam.command.new(n)
 local c={name=n,aliases={}}
 function c:Aliases(...)self.aliases={...};return self end
 function c:SetPermission(p,r)self.permission=p;self.rank=r;return self end
 function c:AddArg(kind,data)self.args=self.args or {};self.args[#self.args+1]={kind=kind,data=data};return self end
 function c:Help(...)return self end
 function c:GetRestArgs(...)return self end
 function c:OnExecute(f)self.on_execute=f;return self end
 function c:End()commands[self.name]=self;for _,a in ipairs(self.aliases)do commands[a]=self end end
 return c
end
function damage(source,amount)
 return {amount=amount,force=Vector(1,2,3),GetAttacker=function()return source end,
 GetInflictor=function()return source end,GetDamage=function(d)return d.amount end,
 SetDamage=function(d,n)d.amount=n end,SetDamageForce=function(d,v)d.force=v end}
end
''')
sam=(ROOT.parents[1]/"addons/[admin-system] sam/lua/sam/modules/fun.lua")
lua.execute(sam.read_text("utf-8-sig"))
# Run the actual SAM numeric parser (the single GLua block comment is
# normalized for Lua 5.1), not just its post-validation command callback.
lua.execute(r'''
function isnumber(n)return type(n)=="number" end
function math.Round(n)return math.floor(n+.5) end
function sam.command.new_argument(n)
 assert(n=="number")
 local a={}
 function a:OnExecute(fn)number_parser=fn;return self end
 function a:Menu(fn)return self end
 function a:End()end
 return a
end
''')
lua.execute((sam.parent.parent/"command/arguments/number.lua").read_text("utf-8-sig").replace("/*gsub returns two args*/",""))

for path in ("monsters/sh_providers.lua","monsters/sv_providers.lua","monsters/sv_admin_movement.lua","monsters/sv_admin_sam.lua","players/sv_damage.lua"):
    lua.execute((G/path).read_text("utf-8-sig"))
lua.execute((G/"monsters/sv_admin_sam.lua").read_text("utf-8-sig")) # Reload idempotent
lua.execute(r'''
local m=HVM.Monsters
assert(commands.health==commands.hp and commands.hp.permission=="hp" and commands.armor.permission=="armor")
local targets={owner,human,pending,input="*",admin=admin,extra="metadata"}
commands.sethp.on_execute(admin,targets,1)
assert(body.hp==1 and body.maxhp==400 and owner.hp==111 and human.hp==1 and pending.hp==200)
assert(pending.armor==5 and admin.message)
assert(#msgs==2 and #msgs[1].t.T==1 and msgs[1].t.T[1]==human and msgs[1].t.T.extra=="metadata")
assert(#msgs[2].t.T==1 and msgs[2].t.T[1]==owner and msgs[2].t.V==1)
commands.setarmor.on_execute(admin,targets,10)
assert(owner.armor==77 and human.armor==10 and m.GetManagedArmor(owner)==10 and owner["HVM.BodyArmor"]==10)
commands.ignite.on_execute(admin,targets,7)
assert(body.fire==7 and human.fire==7 and not owner.fire and not pending.fire)
commands.extinguish.on_execute(admin,{human,owner})
assert(not body.fire and not human.fire)
commands.hp.on_execute(console,{pending},20);assert(msgs[#msgs].p==console and pending.hp==200)
owner.HVM_BodySession.dying=true;commands.hp.on_execute(admin,{owner},42)
assert(body.hp==1 and owner.hp==111)
owner.HVM_BodySession.dying=nil;body.IsVJBaseSNPC=true
commands.hp.on_execute(admin,{owner},19)
assert(body.hp==19 and owner["HVM.BodyHealth"]==19 and owner["HVM.BodyMaxHealth"]==400)
body.IsVJBaseSNPC=nil
local gate=hooks["HVM.Combat.MonsterFriendlyFire"]
local seen
HVM.Round={BlockDamage=function()return false end,CaptureDamage=function(_,_,_,d)seen=d.amount end}
local d=damage(human,4.5);assert(gate(body,d)==true and d.amount==0 and d.force.x==0 and not seen)
assert(m.GetManagedArmor(owner)==5.5 and owner["HVM.BodyArmor"]==6)
d=damage(other,7);assert(gate(body,d)==true and m.GetManagedArmor(owner)==5.5)
HVM.Round.BlockDamage=function()return true end
d=damage(human,7);assert(gate(body,d)==true and m.GetManagedArmor(owner)==5.5)
HVM.Round.BlockDamage=function()return false end
d=damage(human,7);assert(gate(body,d)==nil and d.amount==1.5 and seen==1.5 and m.GetManagedArmor(owner)==0)
assert(owner["HVM.BodyArmor"]==0 and owner.armor==77)
assert(m.SetManagedArmor(owner,10))
local stale=ent{nextbot=true,HVM_BodyOwner=owner};d=damage(human,7)
gate(stale,d);assert(m.GetManagedArmor(owner)==10)
d=damage(human,7);gate(owner,d);assert(m.GetManagedArmor(owner)==10)
commands.armor.on_execute(admin,{owner},2147483647)
assert(m.GetManagedArmor(owner)==65535 and msgs[#msgs].t.V==65535)
local schema=commands.armor.args[2].data
assert(schema.min==0 and schema.max==2147483647 and schema.default==100)
local function parsed(value)
 local result={}
 assert(number_parser(schema,value,admin,nil,result,1)~=false)
 return result[1]
end
assert(parsed("0")==0 and parsed("-1")==0 and parsed("12.6")==13 and parsed(nil)==100)
commands.setarmor.on_execute(admin,{human,owner},parsed("0"))
assert(human.armor==0 and owner.armor==77 and owner["HVM.BodyArmor"]==0 and m.GetManagedArmor(owner)==0)
-- The display of a legitimate fractional armor residual is rounded up only
-- until the next sufficient admitted hit, never an immortal one-point shield.
commands.armor.on_execute(admin,{owner},parsed("1"))
d=damage(human,.5);assert(gate(body,d)==true and m.GetManagedArmor(owner)==.5 and owner["HVM.BodyArmor"]==1)
d=damage(human,1);assert(gate(body,d)==nil and d.amount==.5 and m.GetManagedArmor(owner)==0 and owner["HVM.BodyArmor"]==0)

m.Cleanup(owner);assert(owner["HVM.BodyArmor"]==0 and m.GetManagedArmor(owner)==0 and body.removed)
''')
print("PASS: actual SAM fun aliases, mixed body/proxy routing and error notification, managed armor full/partial/gates/cleanup")
