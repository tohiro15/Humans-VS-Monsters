"""Extend the Siren lifetime fixture with generic DrG and VJ controller mocks."""
from pathlib import Path
from runpy import run_path

lua = run_path(str(Path(__file__).with_name("drg_adapter_test.py")))["lua"]
lua.execute("""
local m = HVM.Monsters
local function noop() end
local drg = {Backend="drgbase", EntityClass="npc_test_drg"}
local vj = {Backend="vjbase", EntityClass="npc_test_vj", Adapter="generic"}
local registry = {
    npc_test_drg="drgbase_nextbot", npc_test_vj="npc_vj_creature_base",
    npc_drg_siren_head="drgbase_nextbot", obj_vj_controller="base_anim", obj_vj_bullseye="base_anim"
}
scripted_ents.GetStored = function(name) return registry[name] end
scripted_ents.IsBasedOn = function(name, base) return registry[name] == base end
assert(m.IsAvailable({}) and m.IsAvailable({Backend="player"}))
assert(not m.IsAvailable({Backend="player", EntityClass="npc_test_vj"}))
assert(not m.IsAvailable({Backend="unknown"}))
assert(not m.IsAvailable({Backend="drgbase", EntityClass="npc_drg_siren_head"}))
assert(not m.IsAvailable({Backend="drgbase", EntityClass="npc_test_drg",Adapter="siren_head"}))
assert(not m.IsAvailable({Backend="drgbase", EntityClass="npc_test_vj"}))
assert(not m.IsAvailable(vj))
VJ = {}
assert(m.IsAvailable(vj))
registry.obj_vj_controller=nil
assert(not m.IsAvailable(vj))
registry.obj_vj_controller="base_anim"
local baseCreate = ents.Create
local oldBinds = { original=true }
local allow = false
local function createBody()
    local b = baseCreate("npc_drg_siren_head")
    b.PossessionBinds = oldBinds
    b.CanPossess = function() return allow end
    b.OnDealtDamage = function() return 0.25 end
    return b
end
ents.Create = createBody
ply.alive=true
ply.class=drg
assert(not m.SpawnBody(ply, vj))
assert(not m.SpawnBody(ply, drg) and last.removed)
allow=true
assert(m.SpawnBody(ply, drg))
local b = m.GetBody(ply)
m.InstallBodyView(b)
assert(not b.HVM_ViewInstalled and b.PossessionBinds==oldBinds and #b.PossessionViews==2)
assert(not b.SlashFunction and not b:CanPossess(killer) and not b:CanDispossess(ply))
local dmg=DamageInfo()
dmg:SetAttacker(b)
assert(b:OnDealtDamage(killer,dmg)==0.25 and dmg.attacker==ply)
ply.class={Backend="player"}
assert(m.SpawnBody(ply,ply.class) and b.removed and not m.GetBody(ply))
local c
local broken = false
local function newController()
    c = {
        SetPlayer=function(self,p) self.p=p end, GetPlayer=function(self) return self.p end,
        SetControlledNPC=function(self,npc) self.npc=npc npc.VJ_Controller=self end,
        GetNPC=function(self) return self.npc end, Spawn=noop, VJC_Bullseye_RefreshPos=true,
        StartControlling=function(self)
            self.p.VJ_Controller=self self.p.VJ_Controlling=true self.p.hidden=true
            if broken then error("failed while linking") end
            self.cam={} self.target={SetPos=function(t,x) t.pos=x end}
        end,
        GetCamera=function(self) return self.cam end, GetBullseye=function(self) return self.target end,
        Think=function(self) self.ran=true end,
        StopControlling=function() error("would force a second death") end,
        IsMarkedForDeletion=function(self) return self.removed end,
        Remove=function(self) self:StopControlling() self.removed=true end
    }
    return c
end
ents.Create=function(name)
    if name=="obj_vj_controller" then return newController() end
    assert(name=="npc_test_vj")
    local npc=createBody()
    npc.IsDrGNextbot=nil npc.IsVJBaseSNPC=true npc.Controller_Initialize=noop
    npc.BeginDeath=function() error("would issue a duplicate NPC frag") end
    npc.GetCollisionBounds=function() return Vector(-52,-52,0),Vector(52,52,805) end
    npc.Health=function() return 100 end npc.GetMaxHealth=function() return 200 end
    npc.EyePos=function() return Vector(0,0,50) end
    return npc
end
HVM.Log={Warn=function(msg) assert(msg:find("failed while linking")) end}
ply.UnSpectate=noop ply.DrawShadow=noop ply.DrawViewModel=noop ply.DrawWorldModel=noop
ply.SetMoveType=noop ply.SetNotSolid=noop ply.SetSaveValue=noop
ply.GetAimVector=function() return Vector(1,0,0) end
ply.SetNW2Int=function(self,k,n) self[k]=n end
ply.class=vj
broken=true
assert(not m.SpawnBody(ply,vj) and last.removed and c.removed and not ply.VJ_Controlling and not ply.hidden)
broken=false
assert(m.SpawnBody(ply,vj) and m.ResolvePlayer(last)==ply)
assert(not c.VJC_Player_CanExit and not c.VJC_Bullseye_RefreshPos)
c:Think()
assert(c.ran and c.target.pos and ply["HVM.BodyHealth"]==100 and ply["HVM.BodyMaxHealth"]==200)
dmg:SetAttacker(last)
events.EntityTakeDamage(killer,dmg)
assert(dmg.attacker==ply)
local deaths=ply.deaths
dmg:SetAttacker(killer)
last:BeginDeath(dmg) c:StopControlling() flush()
assert(ply.deaths==deaths+1 and ply.killer==killer and last.removed and c.removed and not ply.hidden)
ply.alive=true
assert(m.SpawnBody(ply,vj))
c:Remove()
assert(m.SpawnBody(ply,vj))
flush()
assert(ply.alive and m.GetBody(ply)==last)
events.PlayerDisconnected(ply)
assert(c.removed and last.removed and not ply.hidden and not ply.VJ_Controlling)
""")
print("Player, generic DrG and VJ provider mocks passed")
