"""Lua 5.1 mocks for the player/body lifetime. No game or addon required."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

root = Path(__file__).resolve().parents[1] / "gamemode" / "monsters"
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute("""
local function noop() end
function IsValid(x) return type(x) == 'table' and not x.removed end
function isnumber(x) return type(x) == 'number' end
function isfunction(x) return type(x) == 'function' end
local V = {}
function Vector(x,y,z) return setmetatable({x=x,y=y,z=z}, V) end
function V.__add(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
function V.__sub(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
function V.__mul(a,n) return Vector(a.x*n,a.y*n,a.z*n) end
function Angle(_,y) return {y=y, Forward=function() return Vector(1,0,0) end} end
NULL = {removed=true}
DrGBase = {}
IN_ATTACK, IN_ATTACK2, IN_DUCK, IN_JUMP, IN_RELOAD = 1,2,3,4,5
class = {EntityClass='npc_drg_siren_head', Model='siren.mdl',Backend='drgbase',Adapter='siren_head'}
scripted_ents={GetStored=function() return {} end,IsBasedOn=function() return true end}
HVM = {Constants={Team={MONSTERS=2}},Classes={ForPlayer=function(p) return p.class end}}
local pending
timer = {Simple=function(_,fn) assert(not pending) pending=fn end}
function flush() local f=pending pending=nil if f then f() end end
events = {}
hook = {Add=function(event,_,fn) events[event]=fn end}
util = {
    IsValidModel=function() return true end, IsInWorld=function() return true end,
    TraceLine=function(t) return {Hit=true, HitNormal=Vector(0,0,1), HitPos=Vector(0,0,0)} end,
    TraceHull=function(t)
        assert(t.maxs.z >= 804 and t.mins.x < -51)
        return {Hit=blocked}
    end
}
local entity = {}
function entity:SetNW2Entity(k,v) self[k]=v end
function entity:SetNW2Int(k,v) self[k]=v end
function entity:GetNW2Entity(k) return self[k] or NULL end
function entity:IsPlayer() return self.player end
function entity:Team() return self.side or 1 end
function entity:SetPos(pos) self.pos=pos end
function entity:GetPos() return self.pos end
local function new(t) return setmetatable(t, {__index=entity}) end
local world = new({})
game = {GetWorld=function() return world end}
function DamageInfo()
    return {
        SetAttacker=function(d,a) d.attacker=a end, GetAttacker=function(d) return d.attacker end,
        SetInflictor=function(d,i) d.inflictor=i end, GetInflictor=function(d) return d.inflictor end,
        SetDamageType=noop, GetDamageType=function() return 2 end,
        SetDamage=function(d,n) d.amount=n end
    }
end
ply = new({
    class=class, player=true, pos=Vector(4,5,6), alive=true, deaths=0,
    HVM_ActiveAbilities={'stomp'}, HVM_SpawnSerial=1,
    EyeAngles=function() return Angle(0,45,0) end, SetEyeAngles=noop,
    SetNoDraw=function(p,x) p.hidden=x end, SetCollisionGroup=noop,
    SetNoTarget=noop, AllowFlashlight=noop, StripWeapon=noop,
    ChatPrint=function(p) p.messages=(p.messages or 0)+1 end,
    DrG_IsPossessing=function(p) return IsValid(p.body) end,
    DrG_Possessing=function(p) return p.body end,
    Health=function() return 100 end, Armor=function() return 50 end,
    Alive=function(p) return p.alive end,
    TakeDamageInfo=function(p,d)
        assert(not p.hidden and not p:DrG_IsPossessing() and d.amount>150)
        p.alive=false p.deaths=p.deaths+1 p.killer=d.attacker
        events.PlayerDeath(p)
    end
})
killer = new({player=true})
local views = {{distance=400}, {eyepos=true}}
ents = {Create=function(name)
    assert(name==class.EntityClass and #views==2)
    last = new({
        IsDrGNextbot=true, CollisionBounds=Vector(22.5,22.5,350), ModelScale=2.3,
        PossessionViews=views, PossessionBinds={}, SetAngles=noop, Activate=noop,
        IsCrouching=function(b) return b.crouching==true end,
        ToCrouch=function(b) b.crouching=true end,
        UnCrouch=function(b) b.crouching=false end,
        GetModelScale=function() return 2.3 end,
        WorldSpaceCenter=function() return Vector(0,0,400) end,
        PossessorView=function() return Vector(999,999,999),Angle(0,0,0) end,
        PossessorForward=function() return Vector(1,0,0) end,
        PossessorRight=function() return Vector(0,1,0) end,
        PossessorUp=function() return Vector(0,0,1) end,
        PossessorNormal=function() return Vector(1,0,0) end,
        CallOnRemove=function(b,_,fn) b.onremove=fn end,
        Remove=function(b) if b.onremove then b.onremove() end b.removed=true end,
        IsMarkedForDeletion=function(b) return b.removed or b.marked end,
        IsInFaction=function(b,faction) return b._DrGBaseFactions[string.upper(faction)] or false end,
        UpdateRelationshipWith=function(b,ent)
            b.relationshipUpdates=(b.relationshipUpdates or 0)+1
            if ent.IsDrGNextbot then b.factionResult=ent:IsInFaction("test_faction") end
        end,
        DrG_DeathNotice=function(b,attacker,inflictor)
            npcNotices=(npcNotices or 0)+1
            if events.OnNPCKilled then events.OnNPCKilled(b,attacker,inflictor) end
        end,
        DrG_RagdollDeath=function(b,dmg)
            b:Remove()
            b:DrG_DeathNotice(dmg:GetAttacker(),dmg:GetInflictor())
            return {}
        end,
        SetAIDisabled=function(b,disabled) b.disabled=disabled end,
        GetPossessor=function(b) return b.owner or NULL end,
        IsPossessor=function(b,p) return b.owner==p end,
        Possess=function(b,p)
            if refuse or p:DrG_IsPossessing() or not b:CanPossess(p) then return 'not allowed' end
            b.owner=p p.body=b p.hidden=true return 'ok'
        end,
        Dispossess=function(b)
            if not b:CanDispossess(b.owner) then return 'not allowed' end
            b.owner:SetPos(Vector(999,999,999))
            b.owner.hidden=false b.owner.body=nil b.owner=nil return 'ok'
        end,
        Spawn=function(b)
            -- Exact DrG initialization contract: real faction state replaces
            -- any placeholder created before Spawn.
            if b.IsDrGNextbot then
                assert(type(b._DrGBaseFactions)=="table")
                b._DrGBaseFactions={TEST_FACTION=true}
            end
            b.events={attack1=b.SlashFunction,attack6=b.StompFunction,attack7=b.PunchGroundFunction}
        end,
        GetCooldown=function(b,k) return b[k] or 0 end,
        SetCooldown=function(b,k,v) b[k]=v end,
        PlaySequenceAndMove=function(b,seq) b.sequence=seq b.events[seq](b) end,
        Attack=function(b,a) b.attack=a end
    })
    return last
end}
""")
for name in ("sh_drg.lua", "sh_providers.lua", "sv_drg.lua", "sv_vj.lua", "sv_providers.lua"):
    lua.execute((root / name).read_text(encoding="utf-8-sig"), name=name)
    if name == "sh_providers.lua":
        lua.execute((root.parent / "players/sv_damage.lua").read_text(encoding="utf-8-sig"))

lua.execute("""
local m=HVM.Monsters
assert(not m.SpawnBody(ply,{}))
blocked=true assert(not m.SpawnBody(ply,class) and last.removed)
-- DrG's deferred callback can still query a pending-removal engine entity
-- when the placement attempt failed *before* Spawn/Initialize.
local pending=last
pending.removed=false;pending.marked=true
assert(IsValid(pending) and pending:IsMarkedForDeletion() and not pending:IsInFaction("TEST_FACTION"))
assert(not ply.HVM_BodySession and not m.GetBody(ply))
blocked=false refuse=true assert(not m.SpawnBody(ply,class) and last.removed)
refuse=false assert(m.SpawnBody(ply,class))
local b=m.GetBody(ply)
assert(b.disabled and #b.PossessionViews==1 and not b:CanPossess(killer))
assert(b:IsInFaction("test_faction")) -- true DrG membership preserved
-- A managed source must not call IsInFaction on a foreign unspawned
-- NextBot, or cache a target already marked for removal.
local notReady={IsDrGNextbot=true,IsMarkedForDeletion=function() return false end,
    IsInFaction=function() error("uninitialized faction query") end}
b:UpdateRelationshipWith(notReady)
b:UpdateRelationshipWith(pending)
assert(not b.relationshipUpdates)
notReady._DrGBaseFactions={TEST_FACTION=true}
notReady.IsInFaction=function(self,f) return self._DrGBaseFactions[string.upper(f)] or false end
b:UpdateRelationshipWith(notReady)
assert(b.relationshipUpdates==1 and b.factionResult==true)
notReady._DrGBaseFactions={}
b:UpdateRelationshipWith(notReady)
assert(b.relationshipUpdates==2 and b.factionResult==false)
assert(b:Dispossess()=='not allowed' and m.ResolvePlayer(b)==ply)
b.PossessionBinds[IN_ATTACK][1].onkeydown(b)
assert(b.sequence=='attack6' and b.attack.angle==360)
b.PossessionBinds[IN_ATTACK2][1].onkeydown(b)
assert(b.sequence=='attack7' and b.attack.damage<100 and b:GetCooldown('HVM.Heavy')==2)
local duck=b.PossessionBinds[IN_DUCK][1]
assert(not duck.coroutine)
duck.onkeydown(b);assert(b:IsCrouching())
duck.onkeydown(b);assert(b:IsCrouching()) -- holding does not keep toggling
duck.onkeyup(b);blocked=true;duck.onkeydown(b)
assert(b:IsCrouching() and ply.messages==1) -- ceiling blocks standing, not the input
duck.onkeyup(b);blocked=false;duck.onkeydown(b);assert(not b:IsCrouching())
local trace=util.TraceHull
local wall=false
util.TraceHull=function(t)
 assert(t.mins.x==-18 and t.maxs.x==18)
 if wall and t.endpos.x<t.start.x then
  return {Hit=true,HitPos=Vector(-100,0,400),HitNormal=Vector(1,0,0)}
 end
 return {Hit=false}
end
local position=b:PossessorView()
assert(math.abs(position.x+920)<0.00001) -- preserve normal third-person distance
wall=true;position=b:PossessorView();assert(position.x==-98) -- stay in front of wall
local view=b.PossessorView;m.InstallBodyView(b);assert(view==b.PossessorView)
util.TraceHull=trace
local dmg=DamageInfo()
dmg:SetAttacker(b)
b:OnDealtDamage(killer,dmg)
assert(dmg.attacker==ply)
dmg:SetAttacker(killer)
b:OnFatalDamage(dmg) b:OnKilled(dmg) flush()
assert(ply.deaths==1 and ply.killer==killer and b.removed and not m.GetBody(ply))
assert(ply.pos.x==4)

ply.alive=true ply.HVM_ActiveAbilities={'slash'}
assert(m.SpawnBody(ply,class))
last.PossessionBinds[IN_ATTACK][1].onkeydown(last)
assert(last.sequence=='attack1')
last:OnKilled(dmg)
assert(m.SpawnBody(ply,class))
flush()
assert(ply.alive and m.GetBody(ply)==last)
last:Remove() flush()
assert(ply.deaths==2 and ply.killer==game.GetWorld() and not ply.hidden)
for _,event in ipairs({'PlayerDeath','PlayerSilentDeath','PlayerDisconnected'}) do
    ply.alive=true
    assert(m.SpawnBody(ply,class))
    events[event](ply) flush()
    assert(last.removed and not ply.hidden and ply.deaths==2)
end
-- Ordinary addon NPC grabs our controlled body: actual DrG Remove -> notice.
local ordinary={IsPlayer=function() return false end}
ply.alive=true
assert(m.SpawnBody(ply,class))
local grab=DamageInfo();grab:SetAttacker(ordinary);grab:SetInflictor(ordinary)
last:DrG_RagdollDeath(grab)
flush()
assert(ply.deaths==3 and ply.killer==ordinary and not npcNotices)
-- Also accept explicit OnNPCKilled coming after a generic removal in same tick.
ply.alive=true;assert(m.SpawnBody(ply,class))
last:Remove()
assert(events.OnNPCKilled(last,ordinary,ordinary)==true)
flush()
assert(ply.deaths==4 and ply.killer==ordinary)
assert(events.OnNPCKilled(ordinary,killer,killer)==nil) -- don't affect ordinary NPC notices
""")
print("DrG adapter mocks passed, including pending faction state and relationship lifecycle")

# Provider-only and adapter-only reinclude must preserve live ownership/credit.
lua.execute(r"""
ply.alive=true;assert(HVM.Monsters.SpawnBody(ply,class))
assert(HVM.Monsters.SetManagedArmor(ply,17))
oldSession=ply.HVM_BodySession; oldBody=oldSession.body; oldProvider=oldSession.provider
player={GetAll=function() return {ply} end}
HVM.Monsters.ManagedBodies=nil -- simulate upgrade from the previous local registry
""")
lua.execute((root / "sv_providers.lua").read_text(encoding="utf-8"))
lua.execute((root / "sv_drg.lua").read_text(encoding="utf-8"))
lua.execute(r"""
local m=HVM.Monsters
assert(ply.HVM_BodySession==oldSession and oldSession.provider==oldProvider and oldProvider~=m.DrG)
assert(m.GetManagedArmor(ply)==17 and m.ManagedBodies[oldBody].session==oldSession)
oldBody:Remove()
assert(events.OnNPCKilled(oldBody,killer,killer)==true)
flush()
assert(ply.deaths==5 and ply.killer==killer and not ply.HVM_BodySession)
ply.alive=true;assert(m.SpawnBody(ply,class))
assert(ply.HVM_BodySession.provider==m.DrG and m.GetManagedArmor(ply)==0)
m.Cleanup(ply)
""")
print("Provider reload preserved live armor/session and exactly one death; new sessions use refreshed adapter")
