"""SAM priority hook must defer non-player props to HVM ownership/round policy."""
from pathlib import Path
from lupa.lua51 import LuaRuntime
ROOT=Path(__file__).resolve().parents[1]/'gamemode'
r=LuaRuntime(unpack_returned_tuples=True)
r.execute(r"""
SERVER=true CLIENT=false
function IsValid(v)return type(v)=='table'end
function noop()end
hooks={}
hook={Add=function(event,key,fn)hooks[event]=hooks[event] or {};hooks[event][key]=fn end,GetTable=function()return hooks end}
local player={};player.__index=player
function player:IsPlayer()return true end
function player:Team()return self.side end
function player:IsBot()return false end
function player:Alive()return true end
function player:HasPermission()return true end
function make(side,builder)return setmetatable({side=side,builder=builder},player)end
builder,fighter,admin=make(1,true),make(1,false),make(3,false)
local prop={};prop.__index=prop
function prop:IsPlayer()return false end
function prop:GetCreator()return self.owner end
own=setmetatable({owner=builder},prop);foreign=setmetatable({owner=fighter},prop)
HVM={Config={Administration={},QMenu={}},Teams={IsAdministrativeTeam=function(t)return t==3 end,
 IsPlayableTeam=function(t)return t==1 or t==2 end,GetAdministrativeTeam=function()return {}end},
 Access={HasSpawnMenuOverride=function(p)return p==admin end},Classes={ForPlayer=function(p)return {CanBuild=p.builder}end},Round={}}
function HVM.Round.CanInteract(p)return p:IsPlayer() and (p==admin or (phase~='finished' and not p.blocked))end
sam={permissions={exists=function()return true end,add=noop},hook_first=function(e,k,f)hook.Add(e,k,f)end}
function native(p,target)if target:IsPlayer() then return true end end
hook.Add('PhysgunPickup','SAM.CanPhysgunPlayer',native)
function perform(p,ent)
 local priority=hooks.PhysgunPickup['SAM.CanPhysgunPlayer'](p,ent)
 if priority~=nil then return priority end
 local result=hooks.PhysgunPickup['HVM.Classes.Physgun'](p,ent)
 if result~=nil then return result end
 return true -- mock native Sandbox permission after both hooks defer
end
""")
for name in ('admin/sh_duty.lua','classes/sh_permissions.lua'):
    r.execute((ROOT/name).read_text('utf-8-sig'),name=name)
r.execute(r"""
for _,value in ipairs({'idle','warmup','preparation','active'}) do
 phase=value
 assert(perform(builder,own)==true and not perform(builder,foreign) and not perform(fighter,foreign))
 assert(perform(admin,foreign)==true)
 assert(perform(builder,fighter)==true) -- native SAM player target remains allowed
end
phase='finished';assert(not perform(builder,own) and not perform(builder,fighter) and perform(admin,own))
phase='active';builder.blocked=true;assert(not perform(builder,own));builder.blocked=false
builder.HVM_DutyRestrictedReturn={};assert(not perform(builder,own))
""")
print("PASS: SAM player-only priority, builder ownership, active/preparation/idle, lock and administrative override")
