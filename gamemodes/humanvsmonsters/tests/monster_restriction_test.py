"""Actual provider/control modules with mock native SAM state and round contract."""
from pathlib import Path
from runpy import run_path
lua=run_path(str(Path(__file__).with_name("provider_test.py")))["lua"]
root=Path(__file__).resolve().parents[1]/"gamemode"
lua.execute(r"""
local function noop() end
local vec=Vector(0,0,0);getmetatable(vec).__index={DistToSqr=function(a,b) return (a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2 end}
function isvector(v) return type(v)=="table" and v.x~=nil end
MOVETYPE_NONE=0;MOVETYPE_WALK=2;COLLISION_GROUP_PLAYER=5
local create=ents.Create
ents.Create=function(name)
 local ent=create(name)
 ent.GetMoveType=function(e) return e.move or 2 end
 ent.SetMoveType=function(e,n) e.move=n end
 ent.GetCollisionBounds=ent.GetCollisionBounds or function() return Vector(-52,-52,0),Vector(52,52,805) end
 return ent
end
ply.Lock=function(p) p.locked=true end
ply.StripWeapons=noop;ply.RemoveAllAmmo=noop;ply.GodDisable=noop
ply.SetNotSolid=noop;ply.DrawShadow=noop;ply.SetMoveType=noop
ply.GetMoveType=function() return MOVETYPE_WALK end
HVM.AdminDuty={IsJailed=function(p) return p and p.jailed==true end,IsFrozen=function(p) return p and p.frozen==true end,
 IsRestricted=function(p) return p and (p.jailed or p.frozen) or false end,
 IsAdministrative=function() return false end,IsSuspended=function() return false end}
local oldAdd=hook.Add
hook.Add=function(ev,id,f) if id=="HVM.Round.Restriction" or id=="HVM.Monsters.RestrictedHold" then events[id..ev]=f else oldAdd(ev,id,f) end end
timer.Create=function(_,_,_,f) pollRestriction=f end
player.GetAll=function() return {ply} end
HVM.Round={OnRestrictionChanged=function(p,restricted,jail,frozen)
 changes=(changes or 0)+1
 if jail then HVM.AdminDuty.SuspendRoundRestricted(p) end
 end, Space={GetHold=function() return testHold end}}
""")
lua.execute((root/"admin/sv_round_restriction.lua").read_text(encoding="utf-8"))
lua.execute(r"""
local m=HVM.Monsters
-- VJ active freeze: refuse original Think and damage, protect layered round hold.
ply.alive=true;assert(m.SpawnBody(ply,ply.class))
local b=m.GetBody(ply);local c=ply.HVM_BodySession.controller
local prior=ply.deaths
ply.frozen=true;events["HVM.Round.RestrictionSAM.RanCommand"](nil,"freeze",nil,nil,{{ply}})
assert(changes==1 and b:GetMoveType()==MOVETYPE_NONE and m.GetBody(ply)==b)
c.ran=false;c:Think();assert(not c.ran)
local damage=DamageInfo();damage:SetAttacker(b)
assert(events.EntityTakeDamage(killer,damage)==true)
assert(not m.SpawnBody(ply,ply.class) and m.GetBody(ply)==b)
testHold={Entity=b,Serial=ply.HVM_SpawnSerial,MoveType=0}
ply.frozen=false;events["HVM.Round.RestrictionSAM.RanCommand"](nil,"unfreeze",nil,nil,{{ply}})
assert(changes==2 and testHold.MoveType==MOVETYPE_WALK and b:GetMoveType()==MOVETYPE_NONE)
b:SetMoveType(testHold.MoveType);testHold=nil
assert(b:GetMoveType()==MOVETYPE_WALK)
-- Jail removes the linked real body, leaves SAM position/flag intact without any synthetic death.
ply.jailed=true;ply.sam_jail_pos=Vector(10,20,30)
events["HVM.Round.RestrictionSAM.RanCommand"](nil,"jail",nil,nil,{{ply}})
assert(changes==3 and b.removed and c.removed and not m.GetBody(ply) and ply.deaths==prior)
assert(ply:GetPos()==ply.sam_jail_pos and ply.jailed and not m.SpawnBody(ply,ply.class))
ply.jailed=false;pollRestriction();assert(changes==4 and not m.GetBody(ply))
-- DrG raw attack/movement possession gate; old session stays active during freeze.
ply.class={EntityClass="npc_drg_siren_head",Model="siren.mdl",Backend="drgbase",Adapter="siren_head"}
-- Restore the actual Siren factory from the original DrG fixture is not possible
-- after provider_test replaced its class registry; use separate fixture below.
""")
# Exercise raw DrG bind callbacks with the real DrG fixture.
lua2=run_path(str(Path(__file__).with_name("drg_adapter_test.py")))["lua"]
lua2.execute(r"""
HVM.AdminDuty={IsRestricted=function(p) return p and p.frozen or false end}
ply.alive=true;assert(HVM.Monsters.SpawnBody(ply,class));local b=HVM.Monsters.GetBody(ply)
ply.frozen=true;local prev=b.sequence
b.PossessionBinds[IN_ATTACK][1].onkeydown(b)
assert(b.sequence==prev and not b:CanPossess(ply))
local damage=DamageInfo();damage:SetAttacker(b)
assert(b:OnDealtDamage(killer,damage)==true and damage.attacker==b)
ply.frozen=false;b.PossessionBinds[IN_ATTACK][1].onkeydown(b)
assert(b.sequence~=prev)
HVM.Monsters.Cleanup(ply)
""")
print("PASS: native SAM freeze/unfreeze actual VJ, layered hold, jail cleanup no death, timed unjail and raw DrG attack denial")
