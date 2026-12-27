"""Run with Python 3 and lupa installed. Uses Lua 5.1 and an in-memory SQLite DB."""
from pathlib import Path
import sqlite3
import re
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
lua = LuaRuntime(unpack_returned_tuples=True)
g = lua.globals()
g.py_utf8_len = len
g.py_utf8_sub = lambda text, start, end: text[int(start)-1:int(end)]
db = sqlite3.connect(":memory:", isolation_level=None)
last_error = ""
def query(statement):
    global last_error
    try:
        cursor = db.execute(statement)
        rows = cursor.fetchall()
        if not rows:
            return None
        return lua.table_from([lua.table_from(dict(zip([x[0] for x in cursor.description], row))) for row in rows])
    except sqlite3.Error as error:
        last_error = str(error)
        return False

g.py_query = query
g.py_error = lambda: last_error
sent, loaded = set(), set()
include_stack = []

def resolve_lua(name):
    prefix = "humanvsmonsters/gamemode/"
    if name.startswith(prefix):
        return name[len(prefix):]
    return str((Path(include_stack[-1]).parent / name) if include_stack else Path(name)).replace('\\', '/')
def include(name):
    name = resolve_lua(name)
    assert name not in loaded, name
    loaded.add(name)
    include_stack.append(name)
    try:
        if name == "config/server/progression.local.lua":
            assert g.SERVER
            return lua.execute((ROOT.parent/"tests/fixtures/progression.lua").read_text("utf-8-sig"), name="synthetic progression fixture")
        return lua.execute((ROOT / name).read_text("utf-8-sig"), name=name)
    finally:
        include_stack.pop()
g.include = include
g.AddCSLuaFile = lambda name: sent.add(resolve_lua(name))
def find_lua(pattern, mount):
    assert g.SERVER and mount == "LUA" and pattern.startswith("humanvsmonsters/gamemode/config/classes/")
    return lua.table_from(sorted((p.name for p in ROOT.glob(resolve_lua(pattern))), reverse=True))
g.file = lua.table(Find=find_lua,Exists=lambda path,mount: resolve_lua(path)=="config/server/progression.local.lua" or (resolve_lua(path)!="config/server/storage.local.lua" and (ROOT/resolve_lua(path)).is_file()),
                  Read=lambda path,mount: (ROOT.parents[2]/path).read_text('utf-8-sig'))
def keyvalues_spawnlist(text):
    # Only the native KeyValues parser is mocked; use real shipped model paths.
    names = re.findall(r'^\s*"name"[ \t]+"([^"\r\n]+)"', text, re.M)
    models = re.findall(r'^\s*"model"[ \t]+"([^"\r\n]+)"', text, re.M)
    return lua.table(name=names[-1], contents=lua.table_from([
        lua.table(type='model',model=model) for model in models]))
g.py_keyvalues = keyvalues_spawnlist
lua.execute("""
SERVER=true CLIENT=false TEAM_UNASSIGNED=0 TEAM_SPECTATOR=1002
MOVETYPE_WALK=2 MOVETYPE_NOCLIP=8 COLLISION_GROUP_PLAYER=5 COLLISION_GROUP_IN_VEHICLE=10
utf8={len=function(s) return py_utf8_len(s) end,sub=function(s,a,b) return py_utf8_sub(s,a,b) end}
now=0
function noop() end
function isstring(x) return type(x)=='string' end
function string.Trim(s) return (s:gsub('^%s+',''):gsub('%s+$','')) end
function isnumber(x) return type(x)=='number' end
function istable(x) return type(x)=='table' end
function isfunction(x) return type(x)=='function' end
function IsValid(x) return type(x)=='table' and not rawget(x,'invalid') end
function Color(r,g,b,a) return {r=r,g=g,b=b,a=a or 255} end
local vec={};vec.__index=vec
function Vector(x,y,z) return setmetatable({x=x,y=y,z=z},vec) end
function vec.__add(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
function vec.__sub(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
function vec.__unm(a) return Vector(-a.x,-a.y,-a.z) end
function CurTime() return now end
globalStrings={}
function SetGlobalString(k,v) globalStrings[k]=v end
function GetGlobalString(k,d) return globalStrings[k] or d end
function math.Clamp(x,a,b) return math.min(b,math.max(a,x)) end
SysTime=CurTime
RealTime=CurTime
MsgC=noop
ErrorNoHalt=noop
permissionDefaults={}
GM={BaseClass={PlayerSpawn=noop,PlayerInitialSpawn=noop}}
function DeriveGamemode(s) assert(s=='sandbox') end
hooks={}
hook={}
function hook.Add(e,id,f) hooks[e]=hooks[e] or {}; hooks[e][id]=f end
function hook.Remove(e,id) if hooks[e] then hooks[e][id]=nil end end
function hook.Run(e,...)
  for _,f in pairs(hooks[e] or {}) do
    local result=f(...)
    if result~=nil then return result end
  end
end
net={receivers={},sent={}}
function net.Receive(name,fn) net.receivers[name]=fn end
function net.Start(name) net.name=name end
function net.Send(ply) net.sent[#net.sent+1]={name=net.name,ply=ply} end
net.WriteUInt=noop;net.WriteBool=noop;net.WriteVector=noop;net.WriteString=noop;net.WriteFloat=noop
team={SetUp=noop,GetName=function() return 'team' end}
util={AddNetworkString=noop,IsValidModel=function() return true end,PrecacheModel=noop,
 KeyValuesToTable=function(text) return py_keyvalues(text) end}
list={GetEntry=function() return nil end}
resource={AddFile=noop}
scripted_ents={GetStored=function() return nil end}
commands={};concommand={Add=function(name,fn) commands[name]=fn end}
function CloseDermaMenus() end
timers={}
timer={Create=function(id,_,_,f) timers[id]=f end,Remove=function(id) timers[id]=nil end,Simple=function(_,f) f() end}
game={GetMap=function() return 'test' end,GetAmmoID=function(name)
 return ({Pistol=1,Buckshot=7})[name] or -1
end}
ents={FindByClass=function() return {} end}
function isvector(v) return getmetatable(v)==vec end
weapons={GetStored=function() return nil end}
players={}
player={GetAll=function() return players end,Iterator=function() return ipairs(players) end}
sql={Query=function(s) return py_query(s) end,LastError=function() return py_error() end}
function sql.SQLStr(s) return "'"..s:gsub("'","''").."'" end
function NewPlayer(id,bot)
 local p={id=id,side=0,nw='',network={},globalNetwork={},spawns=0,bot=bot,given={},ammo={}}
 function p:IsBot() return self.bot==true end
 function p:IsPlayer() return true end
 function p:IsAdmin() return false end
 function p:HasPermission(perm) return rawget(self,'granted')==true or permissionDefaults[perm]=='user' end
 function p:SteamID64() return self.id end
 function p:Team() return self.side end
 function p:SetTeam(t) self.side=t end
 function p:SetNW2String(key,v) self.network=self.network or {}; self.network[key]=v; if key=='HVM.Class' then self.nw=v end end
 function p:GetNW2String(key,default) return self.network and self.network[key] or default or '' end
 function p:SetNWString(key,v) self.globalNetwork=self.globalNetwork or {};self.globalNetwork[key]=v end
 function p:GetNWString(key,default) return self.globalNetwork and self.globalNetwork[key] or default or '' end
 function p:GetNW2Entity() return nil end
 function p:Nick() return 'test' end
 function p:Alive() return true end
 function p:Spawn() self.spawns=self.spawns+1; GM:PlayerSpawn(self) end
 function p:StripWeapons() self.given={} end
 function p:Give(w) self.lastWeapon=w;self.given[w]=true;return {} end
 function p:RemoveAllAmmo() self.ammo={} end
 function p:GiveAmmo(count,id) self.ammo[id]=(self.ammo[id] or 0)+count end
 return setmetatable(p,{__index=function(_,key) if key:sub(1,4)~='HVM_' then return noop end end})
end
""")
lua.execute("""
sam={permissions={}}
local permissions={}
function sam.permissions.add(name,category,rank)
 assert(category=='QMenu' or ((name=='hvm_suicide' or name=='hvm_contextmenu' or name=='admin_mode'
    or name=='can_noclip' or name=='hvm_noclip_outside_duty' or name=='hvm_admin_activity'
    or name=='hvm_admin_base' or name=='hvm_admin_spectate') and category=='Other')
    or (name=='hvm_chat_announce' and category=='HumanVsMonsters'))
 permissionDefaults[name]=rank
 permissions[name]=true
end
function sam.permissions.exists(name) return permissions[name]==true end
sam.permissions.add('admin_mode','Other','admin')
sam.permissions.add('can_noclip','Other','admin')
""")
lua.execute((ROOT.parents[2] / "addons/[admin-system] sam/lua/sam/modules/hvm_spawnmenu.lua").read_text("utf-8-sig"))
include("init.lua")
assert {"config/server/progression.lua", "config/server/progression.local.lua"} <= loaded
assert not any("progression" in path for path in sent)
assert g.HVM.Config.Progression.Enabled
assert not any("cl_" in p for p in loaded)
assert not any(p.endswith("categories.lua") for p in loaded | sent)
lua.execute("""
assert(sam.permissions.exists('hvm_qmenu_spawnlists') and sam.permissions.exists('hvm_suicide') and sam.permissions.exists('hvm_chat_announce') and sam.permissions.exists('hvm_contextmenu'))
for _,side in ipairs(HVM.Teams.List()) do
 local category=HVM.Classes.Categories[side.Key]
 if side.IsAdministrative then assert(not category and not HVM.Teams.IsPlayableTeam(side.ID))
 else assert(category and category.Team==side.ID and category.Name==side.Name) end
end
local write=net.WriteString
net.WriteString=function(value) manifest=value end
HVM.Classes.WriteManifest()
net.WriteString=write
local classes=HVM.Classes
local road=classes.Get('country_road_creature')
assert(road.EntityClass=='drg_country_road_creature' and road.Adapter=='generic')
assert(classes.PreviewModel(road)=='models/trevor_henderson/road_creature/road_creature.mdl')
assert(not classes.IsAvailable(road))
classes.Register('mock_player',{Team=2,Name='Fixture',Backend='player',Order=-100,Weapons={'weapon_fists'},Abilities={}})
local fallback=classes.Get('mock_player')
fallback.Enabled=false
assert(classes.Default(2)==nil)
local found=false
for _,class in ipairs(classes.List(2)) do if class==road then found=true end end
assert(found==(road.Enabled~=false)) -- respect the server owner's local class toggle
fallback.Enabled=true
local original=scripted_ents
scripted_ents={GetStored=function() return {} end,GetMember=function(_,key)
 if key=='Models' then return {'mock.mdl'} end
end}
assert(classes.PreviewModel({EntityClass='mock'})=='mock.mdl')
scripted_ents=original
""")
class_paths = sorted(p.relative_to(ROOT / "config/classes").as_posix()
                     for p in (ROOT / "config/classes").glob("*/*.lua")
                     if re.search(r'^return\s*\{', p.read_text('utf-8-sig'), re.M))
assert g.manifest.splitlines() == class_paths
assert all("config/classes/" + path in sent for path in class_paths)
# Partial module AutoRefresh: do not erase other modules' APIs or class
# state, and a bad config file must not discard the live working config.
lua.execute("priorConfig=HVM.Config;priorTeams=HVM.Teams;priorClasses=HVM.Classes;priorFighter=HVM.Classes.Get('fighter');priorExtension=HVM.Classes.Get('mock_player');priorLoadout=HVM.Classes.ValidateLoadout;priorPicker=HVM.Teams.OpenPicker")
def reload_include(name):
    name = resolve_lua(name)
    return lua.execute((ROOT / name).read_text("utf-8-sig"), name=name)
g.include = lambda path: None if path.endswith("gameplay/rounds.lua") else reload_include(path)
lua.execute("local ok=pcall(assert(loadstring(...)));assert(not ok and HVM.Config==priorConfig)", (ROOT/"core/sh_settings.lua").read_text("utf-8-sig"))
# An invalid identity in a valid table also cannot replace working config.
def duplicate_team_include(path):
    value=reload_include(path)
    if path.endswith("gameplay/teams.lua"):
        value.Duplicate=lua.eval("{ID=1,Key='duplicate',Name='Duplicate',Color=Color(1,2,3)}")
    return value
g.include=duplicate_team_include
lua.execute("local ok=pcall(assert(loadstring(...)));assert(not ok and HVM.Config==priorConfig)", (ROOT/"core/sh_settings.lua").read_text("utf-8-sig"))
# Canonical side IDs/keys/roles cannot drift from the shared round constants.
for row,field,bad in (("Humans","ID",4),("Monsters","ID",5),("Humans","Key","civilans"),
                      ("Monsters","Key","creatures"),("Humans","IsAdministrative",True),
                      ("Monsters","IsAdministrative",True),("Humans","IsAdministrative",None)):
    def invalid_canonical_include(path):
        value=reload_include(path)
        if path.endswith("gameplay/teams.lua"):
            value[row][field]=bad
        return value
    g.include=invalid_canonical_include
    lua.execute("local ok,err=pcall(assert(loadstring(...)));assert(not ok and HVM.Config==priorConfig and tostring(err):find('HVM ',1,true))", (ROOT/"core/sh_settings.lua").read_text("utf-8-sig"))
for missing in ("Humans","Monsters"):
    def missing_canonical_include(path):
        value=reload_include(path)
        if path.endswith("gameplay/teams.lua"):
            value[missing]=None
        return value
    g.include=missing_canonical_include
    lua.execute("local ok,err=pcall(assert(loadstring(...)));assert(not ok and HVM.Config==priorConfig and tostring(err):find('Required HVM team',1,true))", (ROOT/"core/sh_settings.lua").read_text("utf-8-sig"))
# Administration remains configurable, with the same reserved-ID collision checks.
def custom_admin_include(path):
    value=reload_include(path)
    if path.endswith("gameplay/teams.lua"):
        value.Administration.ID=7
    return value
g.include=custom_admin_include
lua.execute("local ok=pcall(assert(loadstring(...)));assert(ok and HVM.Config~=priorConfig and HVM.Config.Teams.Administration.ID==7);local byID=HVM.TeamConfig.Build(HVM.Config.Teams);assert(byID[1].Key=='humans' and byID[2].Key=='monsters' and byID[7].IsAdministrative);HVM.Config=priorConfig", (ROOT/"core/sh_settings.lua").read_text("utf-8-sig"))
# Invalid positive/finite slot ratios cannot replace the last usable config.
for invalid in (0,-1,None,float("inf"),float("nan"),"invalid"):
    def invalid_slot_include(path):
        value=reload_include(path)
        if path.endswith("gameplay/monster_slots.lua"):
            value.PlayersPerMonster=invalid
        return value
    g.include=invalid_slot_include
    lua.execute("local ok=pcall(assert(loadstring(...)));assert(not ok and HVM.Config==priorConfig)", (ROOT/"core/sh_settings.lua").read_text("utf-8-sig"))
g.include = reload_include
try:
    lua.execute("priorTeamDefinition=HVM.Teams.GetConfig(1);HVM.Config.Teams.Duplicate={ID=1,Key='duplicate',Name='Duplicate',Color=Color(1,2,3)};local ok=pcall(assert(loadstring(...)));HVM.Config.Teams.Duplicate=nil;assert(not ok and HVM.Teams.GetConfig(1)==priorTeamDefinition and HVM.Teams.GetConfig(2))", (ROOT/"teams/sh_teams.lua").read_text("utf-8-sig"))
    lua.execute((ROOT/"teams/sh_teams.lua").read_text("utf-8-sig"))
    lua.execute((ROOT/"classes/sh_classes.lua").read_text("utf-8-sig"))
    lua.execute("assert(HVM.Teams==priorTeams and HVM.Teams.OpenPicker==priorPicker and HVM.Classes==priorClasses and HVM.Classes.Get('fighter')==priorFighter and HVM.Classes.ValidateLoadout==priorLoadout)")
    lua.execute((ROOT/"classes/sh_definitions.lua").read_text("utf-8-sig"))
    lua.execute("""
local c=HVM.Classes;local fighter=c.Get('fighter')
assert(fighter and fighter~=priorFighter and c.Get('mock_player')==priorExtension and c.Get('country_road_creature'))
local before=c.Get('builder')
local duplicate={ID='fighter',Team=1,Backend='player'}
assert(not pcall(c.ReplaceConfigDefinitions,{duplicate,duplicate}))
assert(not pcall(c.ReplaceConfigDefinitions,{{ID='badorder',Team=1,Backend='player',Order='bad'}}))
assert(not pcall(c.ReplaceConfigDefinitions,{{ID='badorder',Team=1,Backend='player',Order=0/0}}))
assert(c.Get('builder')==before and c.Get('fighter')==fighter and c.Get('mock_player')==priorExtension and #c.List(1)==3)
""")
finally:
    g.include = include
print("PASS: atomic config failure, stable team/class APIs and manifest replacement; duplicate reload preserves live registry")
lua.execute("""
local t=HVM.Teams
local slots=HVM.Config.MonsterSlots
assert(slots.PlayersPerMonster==5)
local expected={ [0]=0,[1]=0,[2]=1,[5]=1,[6]=1,[7]=1,[8]=2,[12]=2,[13]=3,[17]=3,[18]=4,[32]=6 }
for n,k in pairs(expected) do assert(t.GetMonsterSlotLimit(n)==k) end
for n=2,128 do local k=t.GetMonsterSlotLimit(n);assert(k>=1 and k<n and k==math.max(1,math.min(n-1,math.floor(n/5+.5)))) end
local ratio=slots.PlayersPerMonster;slots.PlayersPerMonster=3
assert(t.GetMonsterSlotLimit(4)==1 and t.GetMonsterSlotLimit(5)==2 and t.GetMonsterSlotLimit(8)==3)
slots.PlayersPerMonster=0.25;assert(t.GetMonsterSlotLimit(2)==1 and t.GetMonsterSlotLimit(8)==7)
slots.PlayersPerMonster=ratio
assert(#HVM.Classes.List(1)==3 and HVM.Classes.Get('medic').Team==1)
-- Independent validation fixture: the user may remove Siren from the catalog.
local siren={Backend='drgbase',EntityClass='npc_test_missing',Abilities={
 {ID='slash',Options={{ID='stomp'},{ID='uppercut',Locked=true}}},
 {ID='heavy',Options={{ID='grab',Locked=true}}},
 {ID='soundwave',Options={{ID='echolocation',Locked=true}}}
}}
assert(not HVM.Classes.IsAvailable(siren)) -- dependencies absent
assert(HVM.Classes.ValidateLoadout(siren,{'stomp','heavy','soundwave'})[1]=='stomp')
assert(HVM.Classes.ValidateLoadout(siren,{'uppercut','heavy','soundwave'})==nil)
assert(HVM.Classes.ValidateLoadout(siren,{'slash','grab','soundwave'})==nil)
assert(HVM.Classes.ValidateLoadout(siren,{'slash','heavy','echolocation'})==nil)
local p=NewPlayer('76561198000000001')
do
    local calls=0
    local it=player.Iterator
    player.Iterator=function() calls=calls+1;return it() end
    local other=NewPlayer('76561198000000002')
    players={p,other}
    other:SetTeam(HVM.Config.Teams.Monsters.ID)
    local state=t.GetPickerState(p)
    assert(calls==1 and state.MonsterLimit==1 and state.MonsterOccupied==1 and not state.CanJoinMonsters)
    assert(t.GetPickerState(other).CanJoinMonsters and t.GetMonsterCount(other)==0)
    player.Iterator=it
end
players={p}
assert(hook.Run('PlayerInitialSpawn',p)==nil)
GM:PlayerInitialSpawn(p)
assert(p.HVM_TeamPickerOpen)
t.Choose(p,1,'mock_player')
assert(p:Team()==0)
now=1
t.Choose(p,1,'fighter')
assert(p:Team()==1 and p.nw=='fighter' and p.spawns==1)
local portrait,model,id=HVM.Classes.GetPortrait(p)
assert(portrait.ID=='fighter' and id=='fighter' and model==portrait.Model)
local profession,npcClass,roleID=HVM.Classes.GetNameplateRole(p)
assert(profession==portrait.Name and not npcClass and roleID=='fighter')
assert(p:GetNWString('HVM.NameplateRole','')=='1|fighter|0|'..portrait.Name)
HVM.Classes.PublishSelection(p,portrait,'models/actual_variant.mdl')
local _,actual,identity,authoritative=HVM.Classes.GetPortrait(p)
assert(actual=='models/actual_variant.mdl' and identity=='fighter' and authoritative)
HVM.Classes.PublishSelection(p,portrait)
for _,weapon in ipairs(HVM.Classes.Get('fighter').Weapons) do assert(p.given[weapon]) end
assert(p.given.weapon_shotgun and p.ammo[7]==32 and p.ammo[1]==48)
assert(hook.Run('PlayerSpawnProp',p)==false)
p.granted=true
assert(HVM.Access.HasSpawnMenuOverride(p))
assert(hook.Run('PlayerSpawnProp',p)==nil and hook.Run('PlayerSpawnNPC',p)==nil)
assert(hook.Run('CanProperty',p)==nil)
p.granted=false
assert(not HVM.Access.HasSpawnMenuOverride(p))
assert(hook.Run('PlayerSpawnNPC',p)==false)
-- Confirmed same-team changes immediately use the regular spawn/loadout path.
p.HVM_TeamPickerOpen=true
now=2
t.Choose(p,1,'medic')
assert(p.spawns==2 and p.nw=='medic' and p.HVM_ClassID=='medic')
assert(p.nw=='medic')
assert(HVM.Classes.GetNameplateRole(p)==HVM.Classes.Get('medic').Name)
local storedRole=p:GetNWString('HVM.NameplateRole','')
p:SetNWString('HVM.NameplateRole','')
hook.Run('OnReloaded')
assert(p:GetNWString('HVM.NameplateRole','')==storedRole)
for _,weapon in ipairs(HVM.Classes.Get('medic').Weapons) do assert(p.given[weapon]) end
-- Reapplying exactly the active class/loadout must not offer a free refill.
p.HVM_TeamPickerOpen=true
now=2.8
t.Choose(p,1,'medic')
assert(p.spawns==2)
p.HVM_TeamPickerOpen=true
now=4
t.Choose(p,2,'mock_player')
assert(p:Team()==1 and p.nw=='medic' and p.HVM_HumanPreference.ClassID=='medic')
local q=NewPlayer('76561198000000002')
players={p,q}
GM:PlayerInitialSpawn(q)
now=5
t.Choose(q,2,'mock_player')
assert(q:Team()==0 and not q.HVM_HumanPreference) -- client cannot choose monster
t.Register({ID=4,Key='test',Name='Test',Color=Color(1,2,3)})
HVM.Classes.Register('test',{Team=4,Name='Test',Weapons={}})
assert(HVM.Classes.Default(4).ID=='test')
local priorAlive=p.Alive
p.Alive=function()return false end -- completed native death, not a notification while alive
hook.Run('PlayerDeath',p,nil,q)
p.Alive=priorAlive
now=65
HVM.Stats.FlushAll()
local ok, snapshot
HVM.Storage.Load(p.id,function(a,b) ok,snapshot=a,b end)
assert(ok and snapshot.play_seconds==65 and snapshot.deaths==1)
assert(snapshot.human_selections==1 and snapshot.monster_selections==0)
-- Pending increments survive driver failure and cannot overlap an in-flight batch.
local driver=HVM.Storage.Driver
local original=driver.AddDelta
local callback
driver.AddDelta=function(_,_,done) callback=done end
HVM.Stats.Add(p,'kills')
HVM.Stats.FlushAll()
HVM.Stats.Add(p,'kills')
HVM.Stats.FlushAll()
callback(false,'test failure')
driver.AddDelta=original
HVM.Stats.FlushAll()
HVM.Storage.Load(p.id,function(a,b) ok,snapshot=a,b end)
assert(ok and snapshot.kills==2 and snapshot.play_seconds==65)
hook.Run('PlayerDisconnected',p)
now=90
HVM.Stats.FlushAll()
HVM.Storage.Load(p.id,function(a,b) snapshot=b end)
assert(snapshot.play_seconds==65) -- no offline time
""")
# Force SQL failure between INSERT and UPDATE to verify rollback, not partial increments.
lua.execute("""
local original=sql.Query
sql.Query=function(s) if s:find('UPDATE') then return false end return original(s) end
HVM.Storage.AddDelta('76561198000000003',{kills=7},function(ok) assert(not ok) end)
sql.Query=original
""")
assert db.execute("SELECT COUNT(*) FROM hvm_player_stats WHERE steam_id='76561198000000003'").fetchone()[0] == 0
# Bots choose varied eligible classes and keep the result until a spawn fails.
lua.execute("""
local oldPlayers=players
local teams,classes=HVM.Teams,HVM.Classes
-- Bot spawn is always a human preference; the server role draw owns monsters.
local oldChoose=teams.ChooseBotTeam
teams.ChooseBotTeam=function() return 2 end
players={};local b=NewPlayer('bot-preview',true);players={b};GM:PlayerInitialSpawn(b)
assert(b:Team()==1 and b.HVM_HumanPreference.ClassID==b.HVM_ClassID)
-- Explicitly simulate a trusted provider spawn selected by the server, not a
-- native picker/initial bot assignment. Keep the failed-provider fallback.
classes.Get('mock_player').Enabled=false
classes.Register('retry_fixture',{Team=2,Backend='drgbase',EntityClass='fixture',Weapons={},Model='fixture.mdl'})
local availability,spawnBody=classes.IsAvailable,HVM.Monsters.SpawnBody
classes.IsAvailable=function(c) return c.ID=='retry_fixture' or availability(c) end
HVM.Monsters.SpawnBody=function() return false,'no room' end
local bot=NewPlayer('bot-no-room',true);players={bot}
GM:PlayerInitialSpawn(bot);bot:SetTeam(2);bot.HVM_ClassID='retry_fixture';bot:Spawn()
assert(bot:Team()==1 and bot.HVM_HasChosenTeam and not bot.HVM_TeamPickerOpen and not bot.HVM_BotTriedClasses)
assert(classes.GetPortrait(bot).Team==1)
classes.Get('retry_fixture').Enabled=false;classes.Get('mock_player').Enabled=true
classes.IsAvailable=availability;HVM.Monsters.SpawnBody=spawnBody
-- Human bots choose all eligible professions before repeating; a disabled
-- profession must never be picked, and a valid respawn retains the role.
teams.ChooseBotTeam=function() return 1 end
players={};local humanRoles={}
for i=1,3 do
 local b=NewPlayer('human-bot-'..i,true);players[#players+1]=b;GM:PlayerInitialSpawn(b)
 assert(b:Team()==1 and classes.IsAvailable(classes.Get(b.HVM_ClassID)) and not humanRoles[b.HVM_ClassID])
 humanRoles[b.HVM_ClassID]=true
end
assert(humanRoles.builder and humanRoles.fighter and humanRoles.medic)
local humanBot=players[1];local humanRole=humanBot.HVM_ClassID
humanBot:Spawn();assert(humanBot.HVM_ClassID==humanRole)
classes.Get('medic').Enabled=false
players={}
for i=1,4 do
 local b=NewPlayer('eligible-bot-'..i,true);players[#players+1]=b;GM:PlayerInitialSpawn(b)
 assert(b.HVM_ClassID=='builder' or b.HVM_ClassID=='fighter')
 if i%2==0 then assert(players[i-1].HVM_ClassID~=b.HVM_ClassID) end
end
classes.Get('medic').Enabled=true
teams.ChooseBotTeam=oldChoose;players=oldPlayers
""")
# Real selection callbacks with asynchronous spawn fixture: reserve, reject,
# restore, complete, and never write selection statistics before possession.
lua.execute(r"""
local t,c=HVM.Teams,HVM.Classes
local oldPlayers,oldSimple=players,timer.Simple
local oldAvailability,oldSpawn,oldBody=c.IsAvailable,HVM.Monsters.SpawnBody,HVM.Monsters.GetBody
c.Register('transaction_npc',{Team=2,Backend='drgbase',EntityClass='fixture',Weapons={},Model='npc_fixture.mdl'})
c.Register('transaction_npc_other',{Team=2,Backend='drgbase',EntityClass='fixture2',Weapons={},Model='npc_fixture2.mdl'})
c.IsAvailable=function(class) return class and (class.ID=='transaction_npc' or class.ID=='transaction_npc_other' or oldAvailability(class)) end
local validClass='transaction_npc'
local fail=true
HVM.Monsters.SpawnBody=function(_,class) return not fail and class.ID==validClass,'blocked room' end
HVM.Monsters.GetBody=function() return {GetModel=function() return 'actual_fixture.mdl' end} end
local queue={}
timer.Simple=function(_,fn) queue[#queue+1]=fn end
local function run()
 local batch=queue;queue={}
 for _,callback in ipairs(batch) do callback() end
end
local selected={}
HVM.Events.Add('PlayerJoinedTeam','transaction/test',function(p,side,previous)
 selected[#selected+1]={p,side,previous}
end)
local function chosen(p)
 local n=0
 for _,entry in ipairs(net.sent) do if entry.ply==p and entry.name==t.Messages.CHOSEN then n=n+1 end end
 return n
end
local p=NewPlayer('76561198000000011')
function p:SetNoDraw(v) self.nodraw=v end
function p:DrawShadow(v) self.shadow=v end
function p:SetNotSolid(v) self.notSolid=v end
function p:GodEnable() self.god=true end
function p:GodDisable() self.god=false end
players={p}
GM:PlayerInitialSpawn(p);run()
now=120;t.Choose(p,1,'builder');run()
assert(#selected==1 and chosen(p)==1 and p.HVM_ClassID=='builder')
local record=HVM.Stats.Track(p)
-- The live selector now accepts only server-issued assignment nonce. Seed
-- one authoritative record and exercise real network-facing Choose path.
local round=HVM.Round
local priorState=round._State
local records=round.Driver.Records
local rec={Ply=p,UserID=p:UserID(),Round=91,Team=2,Status='selecting_monster',Nonce=781,SelectionEnds=140,EntryEnds=140,SelectionHardEnds=170,SelectionWindow=30}
round._State={Phase='preparation',PrepStage='selection',Round=91,EndsAt=140,HumanScore=0,MonsterScore=0}
records[p]=rec
local oldReadUInt,oldReadString=net.ReadUInt,net.ReadString
local function packet(p,nonce,class,choices,dropped)
 local values={nonce,class,#choices};for _,choice in ipairs(choices) do values[#values+1]=choice end
 local bits=32+8*(#class+1)+3
 for _,choice in ipairs(choices) do bits=bits+8*(#choice+1) end
 net.ReadUInt=function() local v=table.remove(values,1);assert(type(v)=='number');return v end
 net.ReadString=function() local v=table.remove(values,1);assert(type(v)=='string');return v end
 net.receivers[t.Messages.CHOOSE](bits,p);if not dropped then assert(#values==0) end
 net.ReadUInt,net.ReadString=oldReadUInt,oldReadString
end
now=121;t.OpenPicker(p)
assert(p.HVM_TeamPickerOpen)
local chooseBefore=#net.sent
net.ReadUInt=function()error("bad packet length decoded")end
for i=1,20 do net.receivers[t.Messages.CHOOSE](50,p);net.receivers[t.Messages.CHOOSE](1092,p) end
net.ReadUInt=oldReadUInt
for i=1,100 do packet(p,780,'transaction_npc',{},true) end
assert(rec.Status=='selecting_monster' and rec.ClassID==nil and p:Team()==1 and #net.sent==chooseBefore)
now=122;packet(p,781,'transaction_npc',{})
assert(rec.Status=='selecting_monster' and rec.ClassID==nil and not rec.SelectionReady)
local chooseRejected=#net.sent;assert(chooseRejected>chooseBefore)
for i=1,100 do packet(p,781,'transaction_npc',{},true) end
assert(#net.sent==chooseRejected and rec.Status=='selecting_monster')
local sentBefore=#net.sent
net.ReadUInt=function()error("malformed length should not decode")end
for i=1,20 do net.receivers[t.Messages.READY](31,p);net.receivers[t.Messages.READY](64,p) end
net.ReadUInt=function()return 780 end
for i=1,100 do net.receivers[t.Messages.READY](32,p) end
assert(not rec.SelectionReady and #net.sent==sentBefore)
net.ReadUInt=function()return 781 end;net.receivers[t.Messages.READY](32,p)
assert(rec.SelectionReady and rec.SelectionEnds==152 and #net.sent>sentBefore)
local afterAccept=#net.sent
for i=1,100 do net.receivers[t.Messages.READY](32,p) end
assert(rec.SelectionReady and rec.SelectionEnds==152 and #net.sent==afterAccept)
net.ReadUInt=oldReadUInt
now=123;packet(p,781,'transaction_npc',{})
assert(rec.Status=='waiting_monster' and rec.ClassID=='transaction_npc' and p:Team()==1)
assert(not p.HVM_TeamPickerOpen and p.HVM_HumanPreference.ClassID=='builder')
local chooseAccepted=#net.sent
now=124;for i=1,100 do packet(p,781,'transaction_npc_other',{},true) end
assert(#net.sent==chooseAccepted)
assert(rec.ClassID=='transaction_npc' and not t.OpenPicker(p))
assert(#selected==1 and chosen(p)==1 and not record.Pending.monster_selections)
records[p]=nil
-- During a live hunt, the same class-only wire saves a future preference,
-- not an extra spawn, role switch, or refill of the current participant.
local oldReady,oldEnabled,oldAutomatic=round.Driver.Ready,HVM.Config.Rounds.Enabled,HVM.Config.Rounds.Automatic
round.Driver.Ready=true;HVM.Config.Rounds.Enabled=true;HVM.Config.Rounds.Automatic=true
round._State={Phase='active',Round=91,EndsAt=140,HumanScore=0,MonsterScore=0}
local oldPref,spawnCount=p.HVM_HumanPreference,p.spawns
now=125;t.OpenPicker(p);packet(p,0,'medic',{})
assert(p.HVM_HumanPreference.ClassID=='medic' and p.HVM_ClassID=='builder' and p.spawns==spawnCount)
-- Restore the isolated mock for provider transaction checks.
p.HVM_HumanPreference=oldPref;round.Driver.Ready=oldReady;HVM.Config.Rounds.Enabled=oldEnabled;HVM.Config.Rounds.Automatic=oldAutomatic
round._State=priorState
-- Provider lifecycle transaction is independent of the picker role policy.
-- Stage the reservation a trusted server caller would own, then use real
-- GM:PlayerSpawn and completion/failure callbacks with async possession.
local function stage(p,classID)
 local previous=p.HVM_HasChosenTeam and p:Team() or nil
 p.HVM_PendingSelection={teamID=2,classID=classID,previousTeam=previous,
  previousClass=p.HVM_ClassID,previousLoadout=p.HVM_AbilityLoadout}
 p.HVM_ChoosingTeam=true;p.HVM_TeamPickerOpen=true
 p.HVM_ClassID=classID;p.HVM_AbilityLoadout={};p:SetTeam(2);p:Spawn()
end
stage(p,'transaction_npc')
assert(p:Team()==2 and p.HVM_PendingSelection and p.HVM_ChoosingTeam and p.HVM_TeamPickerOpen)
assert(p.nodraw and p.notSolid and not p.shadow and p.god)
local stockDeaths=0
local oldDeath=GM.BaseClass.DoPlayerDeath
GM.BaseClass.DoPlayerDeath=function() stockDeaths=stockDeaths+1 end
GM:DoPlayerDeath(p,p,{})
assert(stockDeaths==0)
GM.BaseClass.DoPlayerDeath=oldDeath
assert(#selected==1 and chosen(p)==1 and not record.Pending.monster_selections)
net.receivers[t.Messages.CLOSE_REQUEST](0,p);assert(p.HVM_TeamPickerOpen)
commands.hvm_open_team_picker(p,'',{});assert(p.HVM_PendingSelection)
run();run()
assert(p:Team()==1 and p.HVM_ClassID=='builder' and p.HVM_HasChosenTeam and p.HVM_TeamPickerOpen)
assert(not p.HVM_PendingSelection and #selected==1 and chosen(p)==1 and not record.Pending.monster_selections)
fail=false;stage(p,'transaction_npc');run()
assert(not p.HVM_PendingSelection and p.HVM_HasChosenTeam and not p.HVM_TeamPickerOpen and not p.god)
assert(#selected==2 and chosen(p)==2 and record.Pending.monster_selections==1)
local _,published=c.GetPortrait(p);assert(published=='actual_fixture.mdl')
-- A stale or failing provider transaction cannot commit another class.
stage(p,'transaction_npc_other');run();run()
assert(p.HVM_ClassID=='transaction_npc' and p:Team()==2 and p.HVM_TeamPickerOpen)
assert(#selected==2 and chosen(p)==2 and record.Pending.monster_selections==1)
local q=NewPlayer('76561198000000012')
players={q};GM:PlayerInitialSpawn(q);run();now=125;fail=true
function q:SetMoveType(value) self.moveType=value end
function q:DrawShadow(value) self.shadow=value end
function q:SetNotSolid(value) self.notSolid=value end
function q:GodEnable() self.god=true end
stage(q,'transaction_npc');run()
assert(q:Team()==TEAM_UNASSIGNED and not q.HVM_HasChosenTeam and q.HVM_TeamPickerOpen)
assert(q.shadow==false and q.notSolid==true and q.god and q.HVM_ClassID==nil)
assert(chosen(q)==0 and #selected==2 and not HVM.Stats.Track(q).Pending.monster_selections)
-- Both public entry points share a cooldown. Trusted OpenPicker remains
-- available for initial/admin calls independently.
local function openings(ply)
 local n=0
 for _,entry in ipairs(net.sent) do if entry.ply==ply and entry.name==t.Messages.OPEN then n=n+1 end end
 return n
end
local n=openings(q)
now=127;net.receivers[t.Messages.OPEN_REQUEST](0,q)
commands.hvm_open_team_picker(q,'',{});assert(openings(q)==n+1)
now=128;commands.hvm_open_team_picker(q,'',{});net.receivers[t.Messages.OPEN_REQUEST](0,q)
assert(openings(q)==n+2)
t.OpenPicker(q);assert(openings(q)==n+3)

-- Cache default camera anchor and all nine PVS origins. Only the first
-- picker/cleanup/config change may scan spawn classes.
local scans=0
local oldFind=ents.FindByClass
ents.FindByClass=function() scans=scans+1;return {} end
local origins={}
function AddOriginToPVS(point) origins[#origins+1]=point end
hook.Run('InitPostEntity');GM:SetupPlayerVisibility(q);assert(scans==5 and #origins==9)
local firstOrigin=origins[2]
origins={};GM:SetupPlayerVisibility(q);assert(scans==5 and #origins==9 and origins[2]==firstOrigin)
HVM.Config.UI.TeamPicker.Camera.Radius=432
GM:SetupPlayerVisibility(q);assert(scans==10)
hook.Run('PostCleanupMap');GM:SetupPlayerVisibility(q);assert(scans==15)
ents.FindByClass=oldFind
HVM.Events.Remove('PlayerJoinedTeam','transaction/test')
c.IsAvailable=oldAvailability;HVM.Monsters.SpawnBody=oldSpawn;HVM.Monsters.GetBody=oldBody
c.Get('transaction_npc').Enabled=false;c.Get('transaction_npc_other').Enabled=false
players=oldPlayers;timer.Simple=oldSimple
""")
print("PASS: deferred possession transaction, first/previous-class rollback, exact success/stat count, shared request cooldown and cached PVS")

# Exercise actual shared loader, SAM descriptors, duty lifecycle, team capacity,
# combat guards and NPC return transaction. No running GMod or real database.
lua.execute(r'''
local duty,t,c=HVM.AdminDuty,HVM.Teams,HVM.Classes
local oldPlayers,oldBase=players,GM.BaseClass.PlayerSpawn
local oldAvailability,oldSpawn,oldBody,oldCleanup=c.IsAvailable,HVM.Monsters.SpawnBody,HVM.Monsters.GetBody,HVM.Monsters.Cleanup
local function member(id,grants,isAdmin)
 local p=NewPlayer(id)
 p.grants=grants or {};p.staff=isAdmin==true;p.h=100;p.a=0;p.move=MOVETYPE_WALK;p.alive=true
 function p:IsAdmin() return self.staff end
 function p:HasPermission(key) return self.grants[key]==true end
 function p:InVehicle() return self.vehicle==true end
 function p:Alive() return self.alive==true end
 function p:Spawn() self.alive=true;self.spawns=self.spawns+1;GM:PlayerSpawn(self) end
 function p:SetMoveType(v) self.move=v end
 function p:GetMoveType() return self.move end
 function p:Lock() self.locked=true;self.move=0 end
 function p:UnLock() self.locked=false;self.move=MOVETYPE_WALK end
 function p:SetPos(v) self.pos=v end
 function p:GetVelocity() return Vector(0,0,0) end
 function p:SetVelocity(v) self.velocity=v end
 function p:GetHull() return Vector(-16,-16,0),Vector(16,16,72) end
 function p:SetEyeAngles(v) self.eyes=v end
 function p:GetActiveWeapon() return self.activeWeapon end
 function p:SetNW2Bool(k,v) self.network[k]=v end
 function p:GetNW2Bool(k,d) if self.network[k]==nil then return d end return self.network[k] end
 function p:SetNoDraw(v) self.nodraw=v end
 function p:DrawShadow(v) self.shadow=v end
 function p:SetNotSolid(v) self.notSolid=v end
 function p:SetNoTarget(v) self.notTarget=v end
 function p:SetCollisionGroup(v) self.collision=v end
 function p:SetModel(v) self.model=v end
 function p:GodEnable() self.god=true end
 function p:GodDisable() self.god=false end
 function p:HasGodMode() return self.god==true end
 function p:Health() return self.h end
 function p:SetHealth(v) self.h=v end
 function p:Armor() return self.a end
 function p:SetArmor(v) self.a=v end
 function p:GetAmmoCount(id) return self.ammo[id] or 0 end
 function p:SetAmmo(v,id) self.ammo[id]=v end
 local oldStrip,oldGive=p.StripWeapons,p.Give
 function p:StripWeapons()
  if self:Team()==3 then self.dutyStrips=(rawget(self,'dutyStrips') or 0)+1 end
  return oldStrip(self)
 end
 function p:Give(class)
  if self:Team()==3 then self.dutyGives=(rawget(self,'dutyGives') or 0)+1 end
  return oldGive(self,class)
 end
 function p:GetWeapons()
  local owned={}
  for class in pairs(self.given) do
   local id=class
   owned[#owned+1]={GetClass=function()return id end,GetOwner=function()return self end,
    Clip1=function()return -1 end,Clip2=function()return -1 end}
  end
  return owned
 end
 function p:GetAmmo()return self.ammo end
 function p:sam_get_nwvar(key,default) return self[key] or default end
 function p:sam_uncloak() self.cloaked=false;self.uncloaks=(rawget(self,'uncloaks') or 0)+1 end
 function p:ChatPrint(text) self.lastMessage=text end
 return p
end
GM.BaseClass.PlayerSpawn=function(_,ply) if ply.h then ply.h=100;ply.a=50 end end
assert(t.GetAdministrativeTeam().Key=='administration' and t.GetAdministrativeTeam().ID==3)
assert(not t.IsPlayableTeam(3) and not t.CanJoin(nil,3) and #c.List(3)==0)
assert(permissionDefaults.hvm_noclip_outside_duty=='superadmin' and permissionDefaults.hvm_admin_activity=='superadmin')
local staff=member('76561198000000020',{admin_mode=true,can_noclip=true},true)
local user=member('76561198000000021',{},false)
local super=member('76561198000000022',{admin_mode=true,can_noclip=true,hvm_noclip_outside_duty=true},true)
players={staff,user,super}
now=200;for _,p in ipairs(players) do GM:PlayerInitialSpawn(p);t.Choose(p,1,'fighter') end
assert(not duty.CanNoClip(staff) and not duty.CanNoClip(user) and duty.CanNoClip(super))
assert(hooks.PlayerNoClip['SAM.CanNoClip'](staff,true)==false)
assert(hooks.PlayerNoClip['SAM.CanNoClip'](super,true)==true)
-- Extra explicit checkbox alone must not grant the base SAM noclip permission.
user.grants.hvm_noclip_outside_duty=true
assert(not duty.CanNoClip(user))
user.grants.can_noclip=true;assert(duty.CanNoClip(user))
user:SetMoveType(MOVETYPE_NOCLIP);user.grants.hvm_noclip_outside_duty=false
timers['HVM.AdminDuty.Policy']();assert(user:GetMoveType()==MOVETYPE_WALK)
local called={}
local cmds={admin={on_execute=function() error('native auto-cloak must not execute') end},
 unadmin={on_execute=function() error('native unadmin must not execute') end},
 noclip={on_execute=function(_,targets) for _,v in ipairs(targets) do
    called[#called+1]=v;v:SetMoveType(v:GetMoveType()==MOVETYPE_WALK and MOVETYPE_NOCLIP or MOVETYPE_WALK)
 end end}}
for name,descriptor in pairs(cmds) do hook.Run('SAM.CommandAdded',name,descriptor) end
cmds.admin.on_execute(user);assert(user:Team()==1 and not user.HVM_AdminDuty)
cmds.noclip.on_execute(super,{staff,user,super})
assert(#called==1 and called[1]==super and super:GetMoveType()==MOVETYPE_NOCLIP)
cmds.noclip.on_execute(super,{super});assert(#called==2 and super:GetMoveType()==MOVETYPE_WALK)
staff.h=37;staff.a=13;staff.ammo[1]=7;staff.ammo[7]=2;staff.cloaked=true
local d=HVM.Stats.Track(staff);local humanSelections=d.Pending.human_selections
local pop=t.GetGameplayPopulation()
cmds.admin.on_execute(staff)
assert(staff:Team()==3 and duty.IsAuthorizedDuty(staff) and staff.model=='models/player/skeleton.mdl')
assert(staff.god and staff.notSolid and staff.notTarget and not staff.nodraw and staff.cloaked==false)
assert(staff:GetMoveType()==MOVETYPE_NOCLIP and not staff.HVM_ClassID and not staff.HVM_TeamPickerOpen)
assert(staff.given.weapon_physgun and staff.given.weapon_fists and staff.given.gmod_tool and not next(staff.ammo))
-- Immediate + deferred duty spawn gives exactly one three-item kit.
assert(staff.dutyGives==3 and staff.dutyStrips==1)
local serial=staff.HVM_SpawnSerial
assert(duty.ApplySpawn(staff,serial) and staff.dutyGives==3 and staff.dutyStrips==1)
-- A base/addon injection on the deferred tick still gets removed.
staff.given.weapon_shotgun=true;staff.ammo[2]=1
assert(duty.ApplySpawn(staff,serial) and staff.dutyGives==6 and staff.dutyStrips==2)
assert(not staff.given.weapon_shotgun and not next(staff.ammo))
-- Recovery cannot leak privileged kit flag on a thrown addon error.
local give=staff.Give
staff.given.weapon_shotgun=true
staff.Give=function()error('fixture addon error')end
assert(not duty.ApplySpawn(staff,serial) and not staff.HVM_GivingDutyKit)
staff.Give=give;assert(duty.ApplySpawn(staff,serial))
-- Nonthrowing native Give failure must not cache an incomplete kit as success.
staff.given.weapon_fists=nil
staff.Give=function(self,class) if class=='weapon_fists' then return nil end return give(self,class) end
assert(not duty.ApplySpawn(staff,serial) and not staff.HVM_GivingDutyKit and staff.god and staff.notSolid)
assert(not staff.given.weapon_fists)
staff.Give=give;assert(duty.ApplySpawn(staff,serial) and staff.given.weapon_fists)
assert(t.GetGameplayPopulation()==pop-1 and duty.CanNoClip(staff))
assert(not t.OpenPicker(staff))
staff.HVM_TeamPickerOpen=true;t.Choose(staff,1,'fighter');assert(staff:Team()==3);staff.HVM_TeamPickerOpen=false
assert(HVM.Access.CheckSandboxSpawn('PlayerSpawnProp',staff,'models/props_c17/oildrum001.mdl')==false)
assert(hooks.PlayerUse['HVM.AdminDuty.NonCombatant'](staff)==false)
local function owned_weapon(owner,class) return {GetOwner=function()return owner end,GetClass=function()return class end} end
local selectDuty=hooks.PlayerSwitchWeapon['HVM.AdminDuty.SelectWeapon']
local service=owned_weapon(staff,'gmod_tool')
local gun=owned_weapon(staff,'weapon_shotgun')
assert(duty.CanSelectWeapon(staff,service) and selectDuty(staff,nil,service)==nil)
assert(not duty.CanSelectWeapon(staff,gun) and selectDuty(staff,nil,gun)==true)
assert(selectDuty(staff,nil,owned_weapon(user,'gmod_tool'))==true)
assert(selectDuty(user,nil,service)==nil) -- preserve ordinary player path
-- A duty-only custom rank gets the three service tools but no new Q/C
-- grant. An explicitly authorized admin retains the same operations.
local access=HVM.Access
assert(not access.CanOpenMenu(staff))
staff.grants.hvm_spawnmenu=true;staff.grants.hvm_qmenu_weapons=true
staff.grants.hvm_qmenu_tools=true;staff.grants.hvm_qmenu_spawnlists=true;staff.grants.hvm_qmenu_all_spawnlists=true
staff.grants.hvm_contextmenu=true
assert(access.CanOpenMenu(staff))
assert(access.CheckSandboxSpawn('PlayerGiveSWEP',staff,'weapon_shotgun')==nil)
assert(duty.CanSelectWeapon(staff,gun) and selectDuty(staff,service,gun)==nil)
staff.frozen=true;assert(selectDuty(staff,nil,service)==true);staff.frozen=false
staff.grants.admin_mode=false;assert(selectDuty(staff,nil,service)==true);staff.grants.admin_mode=true
assert(access.CheckSandboxSpawn('PlayerSpawnProp',staff,'models/props_c17/oildrum001.mdl')==nil)
assert(hooks.CanTool['HVM.Classes.Tools'](staff,{Entity=nil},'weld')==nil)
assert(access.CanContextProperty(staff,'remover',nil))
local removed={}
local cmd={RemoveKey=function(_,key) removed[#removed+1]=key or 'button' end}
IN_ATTACK=1;IN_ATTACK2=2;IN_RELOAD=4;IN_USE=8
staff.activeWeapon={GetClass=function() return 'gmod_tool' end}
hooks.StartCommand['HVM.AdminDuty.NonCombatant'](staff,cmd);assert(#removed==0)
staff.activeWeapon={GetClass=function() return 'weapon_shotgun' end}
hooks.StartCommand['HVM.AdminDuty.NonCombatant'](staff,cmd);assert(#removed>0)
-- The exact same input policy is called in client prediction. Fists are
-- inert instead of playing rapid rejected attack animations.
removed={};staff.activeWeapon={GetClass=function()return "weapon_fists"end}
duty.FilterCommand(staff,cmd);assert(#removed>=3)
staff.grants.hvm_qmenu_drgbase=true
local possessor=owned_weapon(staff,"drgbase_possessor")
local possession=owned_weapon(staff,"drgbase_possession")
assert(duty.CanSelectWeapon(staff,possessor) and not duty.CanSelectWeapon(staff,possession))
removed={};staff.activeWeapon=possessor;duty.FilterCommand(staff,cmd);assert(#removed==0)
local manual
local rawActivations,moves=0,0
local originalBinds={[77]={{onbuttondown=function()rawActivations=rawActivations+1 end}}}
local testNPC={IsDrGNextbot=true,GetClass=function()return "npc_fixture"end,PossessionBinds=originalBinds,
 SetAIDisabled=function(self,v)self.aiDisabled=v end,
 SetCollisionGroup=function(self,v)self.collision=v end,
 SetCustomCollisionCheck=function(self,v)self.customCollision=v end,
 _HandlePossession=function()moves=moves+1 end}
COLLISION_GROUP_DEBRIS=1
function testNPC:GetPossessor()return manual==self and staff or nil end
function testNPC:CanPossess()return true end
function testNPC:CanDispossess()return true end
function testNPC:Dispossess()assert(self:CanDispossess(staff));manual=nil;self:OnDispossessed(staff);return "ok" end
function testNPC:OnContact()error("test body must not manipulate props") end
staff.DrG_GetPossessing=function()return manual end
duty.InstallPossessionGate(testNPC)
assert(testNPC:CanPossess(staff) and not testNPC:CanPossess(user))
manual=testNPC;testNPC:OnPossessed(staff)
assert(testNPC.HVM_AdminTestBody and staff.HVM_AdminManualBody==testNPC)
assert(testNPC.aiDisabled and testNPC.customCollision and testNPC.collision==COLLISION_GROUP_DEBRIS)
assert(hooks.ShouldCollide["HVM.AdminDuty.DrGTestCollision"](testNPC,user)==false)
assert(duty.CanSelectWeapon(staff,possession))
testNPC:OnContact({})
local oldRoundState=HVM.Round.GetState
HVM.Round.GetState=function()return {Phase="idle"}end
testNPC:_HandlePossession();assert(moves==1)
local rawBind=testNPC.PossessionBinds[77][1].onbuttondown
assert(rawBind~=originalBinds[77][1].onbuttondown)
rawBind(testNPC,staff);assert(rawActivations==1)
HVM.Round.GetState=function()return {Phase="active"}end
-- Even a previously captured raw callback cannot fire after the phase changes.
rawBind(testNPC,staff);assert(rawActivations==1)
testNPC:_HandlePossession();assert(moves==2 and next(testNPC.PossessionBinds)==nil)
removed={};staff.activeWeapon=possession;duty.FilterCommand(staff,cmd);assert(#removed>=3)
HVM.Round.GetState=function()return {Phase="idle"}end
testNPC:_HandlePossession();assert(moves==3 and testNPC.PossessionBinds[77])
removed={};duty.FilterCommand(staff,cmd);assert(#removed==0)
HVM.Round.GetState=oldRoundState
staff.grants.hvm_qmenu_drgbase=false;duty.RecheckManualPossession(staff)
assert(not manual and not staff.HVM_AdminManualBody and staff.notTarget and staff.notSolid and staff.god)
assert(not duty.CanSelectWeapon(staff,possessor) and not duty.CanSelectWeapon(staff,possession))
staff.DrG_GetPossessing=nil
local managed={IsDrGNextbot=true,HVM_BodyOwner=user,CanPossess=function()return true end}
duty.InstallPossessionGate(managed);assert(not managed.HVM_AdminPossessionGate)
staff.grants.hvm_spawnmenu=false
assert(selectDuty(staff,nil,gun)==true and selectDuty(staff,nil,service)==nil)
assert(not access.CanOpenMenu(staff) and access.CheckSandboxSpawn('PlayerGiveSWEP',staff,'weapon_shotgun')==false)
staff.grants.hvm_contextmenu=false
assert(not access.CanContextProperty(staff,'remover',nil))
staff.activeWeapon=nil
-- Adminbase is duty+permission only, requires a known configured safe pad.
staff.grants.hvm_admin_base=true
assert(not duty.HasConfiguredBase() and not duty.TeleportBase(staff))
local oldPoints=HVM.Spawns.GetConfiguredPoints
local oldLine,oldHull,oldWorld=util.TraceLine,util.TraceHull,util.IsInWorld
local point={Pos=Vector(100,50,24),Ang={p=0,y=90,r=0}}
HVM.Spawns.GetConfiguredPoints=function(key) assert(key=='administration');return {point} end
local blocked=true
util.IsInWorld=function()return true end
util.TraceLine=function()return {Hit=true,HitNormal=Vector(0,0,1),HitPos=Vector(100,50,24)} end
util.TraceHull=function()return {Hit=blocked,StartSolid=blocked} end
local oldIsAngle=isangle;isangle=function(x)return x==point.Ang end
assert(duty.HasConfiguredBase() and not duty.TeleportBase(staff))
blocked=false;assert(duty.TeleportBase(staff) and staff.pos.z==26 and staff.eyes==point.Ang)
assert(not duty.TeleportBase(user))
HVM.Spawns.GetConfiguredPoints=oldPoints
util.TraceLine,util.TraceHull,util.IsInWorld=oldLine,oldHull,oldWorld;isangle=oldIsAngle
-- Direct SAM target noclip can toggle the duty player, but a normal user
-- cannot acquire it indirectly. Revoking can_noclip forces WALK in duty.
cmds.noclip.on_execute(super,{staff,user});assert(staff:GetMoveType()==MOVETYPE_WALK and called[#called]==staff)
cmds.noclip.on_execute(super,{staff});assert(staff:GetMoveType()==MOVETYPE_NOCLIP)
staff.grants.can_noclip=false;timers['HVM.AdminDuty.Policy']();assert(staff:GetMoveType()==MOVETYPE_WALK)
staff.grants.can_noclip=true
local function damage(attacker)
 return {amount=80,GetAttacker=function() return attacker end,GetInflictor=function() return attacker end,
    SetDamage=function(self,n) self.amount=n end,SetDamageForce=function() end}
end
local take=hooks.EntityTakeDamage['HVM.Combat.MonsterFriendlyFire']
local hit=damage(user);assert(take(staff,hit)==true and hit.amount==0)
hit=damage(staff);assert(take(user,hit)==true and hit.amount==0)
local oldDeath=GM.BaseClass.DoPlayerDeath
GM.BaseClass.DoPlayerDeath=function() error('staff is outside gameplay death accounting') end
GM:DoPlayerDeath(staff,user,{})
GM.BaseClass.DoPlayerDeath=oldDeath
staff.god=false;timers['HVM.AdminDuty.Policy']();assert(staff.god)
staff.cloaked=true;staff:Spawn();assert(staff.nodraw and staff.cloaked)
cmds.unadmin.on_execute(staff)
assert(staff:Team()==1 and staff.HVM_ClassID=='fighter' and not staff.HVM_AdminDuty and not staff.god)
assert(not staff.notSolid and not staff.notTarget and not staff.cloaked and staff:GetMoveType()==MOVETYPE_WALK)
assert(staff.h==37 and staff.a==13 and staff.ammo[1]==7 and staff.ammo[7]==2)
assert(d.Pending.human_selections==humanSelections and not staff.HVM_DutyReturnSnapshot)
-- Duty entry, manual exit and noclip cannot bypass SAM freeze/jail.
staff.frozen=true;cmds.admin.on_execute(staff);assert(staff:Team()==1 and not duty.CanNoClip(staff))
staff.frozen=false;cmds.admin.on_execute(staff);assert(staff:Team()==3)
staff.frozen=true;timers['HVM.AdminDuty.Policy']();assert(staff.locked and not staff.notSolid and not duty.CanNoClip(staff))
cmds.unadmin.on_execute(staff);assert(staff:Team()==3)
staff.grants.admin_mode=false;staff.staff=false
timers['HVM.AdminDuty.Policy']()
assert(staff:Team()==TEAM_UNASSIGNED and staff.HVM_DutyRestrictedReturn and not staff.HVM_AdminDuty)
assert(staff.locked and not staff.god and staff:GetMoveType()~=MOVETYPE_NOCLIP and staff:GetNW2Bool('HVM.DutySuspended',false))
assert(duty.IsNonCombatant(staff) and not t.OpenPicker(staff))
staff.frozen=false;staff:UnLock();timers['HVM.AdminDuty.Policy']()
assert(staff:Team()==1 and staff.HVM_ClassID=='fighter' and not staff.HVM_DutyRestrictedReturn and not staff:GetNW2Bool('HVM.DutySuspended',true))
staff.grants.admin_mode=true;staff.staff=true;cmds.admin.on_execute(staff)
staff.jailed=true;staff.sam_jail_pos=Vector(100,200,300);timers['HVM.AdminDuty.Policy']()
assert(not staff.notSolid and not duty.CanNoClip(staff))
cmds.unadmin.on_execute(staff);assert(staff:Team()==3)
HVM.Config.Administration.Enabled=false;timers['HVM.AdminDuty.Policy']()
assert(staff:Team()==TEAM_UNASSIGNED and staff.HVM_DutyRestrictedReturn and staff.pos==staff.sam_jail_pos and not staff.god)
staff.jailed=false;HVM.Config.Administration.Enabled=true;timers['HVM.AdminDuty.Policy']()
assert(staff:Team()==1 and not staff.HVM_DutyRestrictedReturn)
-- Rank revoke and subsequent rejoin cannot retain duty, godmode or noclip.
cmds.admin.on_execute(staff);assert(staff:Team()==3)
staff.grants.admin_mode=false;staff.staff=false
timers['HVM.AdminDuty.Policy']()
assert(staff:Team()==1 and not staff.HVM_AdminDuty and not staff.god and staff:GetMoveType()==MOVETYPE_WALK)
staff.grants.admin_mode=true;staff.staff=true
-- Duty return always uses the persistent human preference, not a previous
-- assigned temporary monster role; clients cannot claim that role themselves.
now=201;t.OpenPicker(staff);t.Choose(staff,2,'mock_player')
assert(staff:Team()==1 and staff.HVM_HumanPreference.ClassID=='fighter')
local humanPreference=staff.HVM_HumanPreference
c.Register('duty_npc_fixture',{Team=2,Backend='drgbase',EntityClass='fixture',Weapons={},Model='fixture.mdl'})
c.IsAvailable=function(class) return class and (class.ID=='duty_npc_fixture' or oldAvailability(class)) end
local npcBody
HVM.Monsters.GetBody=function(p) if p==staff then return npcBody end return oldBody(p) end
HVM.Monsters.Cleanup=function(p) if p==staff then npcBody=nil else oldCleanup(p) end end
HVM.Monsters.SpawnBody=function(p,class)
 npcBody={h=300,GetModel=function() return 'actual_fixture.mdl' end,
     Health=function(self) return self.h end,SetHealth=function(self,v) self.h=v end}
 return true
end
players={staff,super}
-- Emulate the server body assignment; the provider actually executes.
staff:SetTeam(2);staff.HVM_ClassID='duty_npc_fixture';staff.HVM_AbilityLoadout={};staff:Spawn()
assert(staff:Team()==2 and npcBody and staff.HVM_HumanPreference==humanPreference)
npcBody.h=127;local before=d.Pending.monster_selections
cmds.admin.on_execute(staff);assert(staff:Team()==3 and not npcBody)
cmds.unadmin.on_execute(staff);assert(staff:Team()==1 and not npcBody and staff.HVM_ClassID==humanPreference.ClassID)
assert(not staff.HVM_PendingSelection and not staff.HVM_DutyReturnSnapshot and d.Pending.monster_selections==before)
-- A duty excursion does not erase the attempt-local stable-ID exclusion,
-- but refusing a monster assignment no longer requires a new human pick.
HVM.Round.Roles.MarkDeclined(staff)
cmds.admin.on_execute(staff);assert(staff:Team()==3)
cmds.unadmin.on_execute(staff)
assert(staff:Team()==1 and staff.HVM_HasChosenTeam and not staff.HVM_TeamPickerOpen and HVM.Round.Roles.IsDeclined(staff))
HVM.Round.Roles.ClearDeclined();assert(not HVM.Round.Roles.IsDeclined(staff))
-- No previous role: staff from initial picker may enter; on leave it is reopened.
local newcomer=member('76561198000000023',{admin_mode=true,can_noclip=true},true)
players={newcomer};GM:PlayerInitialSpawn(newcomer)
cmds.admin.on_execute(newcomer);assert(newcomer:Team()==3 and not newcomer.HVM_TeamPickerOpen)
cmds.unadmin.on_execute(newcomer);assert(newcomer:Team()==TEAM_UNASSIGNED and newcomer.HVM_TeamPickerOpen)
GM.BaseClass.PlayerSpawn=oldBase
c.IsAvailable=oldAvailability;c.Get('duty_npc_fixture').Enabled=false
HVM.Monsters.SpawnBody=oldSpawn;HVM.Monsters.GetBody=oldBody;HVM.Monsters.Cleanup=oldCleanup
players=oldPlayers
''')
print("PASS: administrative team, SAM descriptor/permissions, noclip bypass and revoke, noncombatant protection, saved role/vitals, balance and deferred body rollback")
lua.execute(r"""
local round,t,c=HVM.Round,HVM.Teams,HVM.Classes
local oldPlayers,oldState,oldEnabled,oldAutomatic=players,round._State,HVM.Config.Rounds.Enabled,HVM.Config.Rounds.Automatic
HVM.Config.Rounds.Enabled=false
assert(not round.UsesRoleLottery())
local p,q=NewPlayer('76561198000000911'),NewPlayer('76561198000000912')
players={p,q}
GM:PlayerInitialSpawn(p);GM:PlayerInitialSpawn(q)
local function choose(p,nonce,id)
 local values={nonce,id,0}
 local oldUInt,oldString=net.ReadUInt,net.ReadString
 net.ReadUInt=function()return table.remove(values,1)end;net.ReadString=net.ReadUInt
 net.receivers[t.Messages.CHOOSE](35+8*(#id+1),p)
 net.ReadUInt,net.ReadString=oldUInt,oldString
end
now=500;t.OpenPicker(p);choose(p,0,'mock_player')
assert(p:Team()==2 and p.HVM_ClassID=='mock_player' and not p.HVM_TeamPickerOpen)
now=501;t.OpenPicker(q);choose(q,0,'mock_player')
assert(q:Team()==TEAM_UNASSIGNED and q.HVM_TeamPickerOpen) -- slot exhausted
now=502;choose(q,0,'test')
assert(q:Team()==TEAM_UNASSIGNED) -- nonplayable registered class
now=503;choose(q,44,'fighter');assert(q:Team()==TEAM_UNASSIGNED)
now=504;choose(q,0,'fighter')
assert(q:Team()==1 and q.HVM_HumanPreference.ClassID=='fighter')
assert(t.ChooseBotTeam()==1)
p:SetTeam(1);assert(t.ChooseBotTeam()==2)
HVM.Config.Rounds.Enabled=true;HVM.Config.Rounds.Automatic=false
round._State={Phase='active',Round=1,EndsAt=600,HumanScore=0,MonsterScore=0,Revision=1}
assert(not round.UsesRoleLottery() and not t.OpenPicker(q))
round._State={Phase='idle',Round=0,EndsAt=0,HumanScore=0,MonsterScore=0,Revision=2}
now=505;assert(t.OpenPicker(q));choose(q,0,'mock_player');assert(q:Team()==2)
local oldRestrict=HVM.AdminDuty.IsRestricted
HVM.AdminDuty.IsRestricted=function(x)return x==q end
now=506;assert(not t.OpenPicker(q))
q.HVM_TeamPickerOpen=true;choose(q,0,'fighter');assert(q:Team()==2)
HVM.AdminDuty.IsRestricted=oldRestrict
players=oldPlayers;round._State=oldState;HVM.Config.Rounds.Enabled=oldEnabled;HVM.Config.Rounds.Automatic=oldAutomatic
""")
print("PASS: disabled/free class-only nonce0 permits both playable groups with server slots, rejects invalid side/nonce; manual phase and SAM restriction gate")

for path in ROOT.rglob("*.lua"):
    if path.name.endswith(".local.lua"):
        continue # never read deployment secrets, even for syntax checks
    lua.execute("assert(loadstring(...))", path.read_text("utf-8-sig"))
print("PASS: realm loading, classes, server selection, equipment, slot limits, statistics and SQL rollback")

# Exercise the client screen construction and selection path with mock VGUI panels.
# This checks Lua callbacks and networking, not actual rendering or font metrics.
loaded.clear()
lua.execute("""
SERVER=false CLIENT=true
HVM=nil -- real server and client have independent Lua global namespaces
hooks={} -- client realm has no server hooks or server-only storage settings
TOP=1 BOTTOM=2 LEFT=3 FILL=4 NODOCK=0 TEXT_ALIGN_LEFT=0 TEXT_ALIGN_CENTER=1
KEY_M=1 KEY_ESCAPE=2
createdFonts={}
sound={Play=noop}
function EyePos() return Vector(0,0,0) end
surface={CreateFont=function(id,data) createdFonts[id]=data end,PlaySound=noop,SetDrawColor=noop,DrawRect=noop,DrawOutlinedRect=noop,
 SetFont=noop,GetTextSize=function(text) return py_utf8_len(text)*8,16 end}
draw={RoundedBox=noop,SimpleText=noop}
gui={EnableScreenClicker=noop}
function Material() return {IsError=function() return true end} end
function ScrW() return screenW or 1280 end
function ScrH() return screenH or 720 end
function FrameTime() return 1/60 end
function Lerp(t,a,b) return a+(b-a)*t end
function math.Clamp(x,a,b) return math.min(b,math.max(a,x)) end
controls={}
local methods={}
function methods:SetSize(w,h) self.w,self.h=w,h end
function methods:SetWide(w) self.w=w end
function methods:SetTall(h) self.h=h end
function methods:GetWide() return self.w or 400 end
function methods:GetTall() return self.h or 400 end
function methods:SetText(s) self.text=s end
function methods:SetVisible(visible) self.visible=visible end
function methods:SetPos(x,y) self.x,self.y=x,y end
function methods:Remove() self.invalid=true end
function methods:Clear() end
function methods:IsHovered() return false end
vgui={}
function vgui.Create(kind,parent)
 local panel=setmetatable({kind=kind,parent=parent},{__index=function(_,k)
   if k:sub(1,3)=='HVM' then return nil end
   return methods[k] or noop
 end})
 controls[#controls+1]=panel
 return panel
end
chat={AddText=noop}
net={receivers={},Receive=function(name,f) net.receivers[name]=f end,
 Start=function(name) sentName=name end,
 WriteUInt=function(n,bits) if bits==32 then sentNonce=n; sentStrings={} elseif bits==8 then sentTeam=n else sentAbilityCount=n end end,
 WriteString=function(s) sentStrings[#sentStrings+1]=s; sentClass=sentStrings[1] end,
 SendToServer=noop}
local reads={}
function QueueRead(...) reads={...} end
local function read() local x=reads[1]; table.remove(reads,1); return x end
net.ReadBool=read net.ReadUInt=read net.ReadVector=read net.ReadFloat=read net.ReadString=read
local p=NewPlayer('76561198000000001')
function LocalPlayer() return p end
""")
include("cl_init.lua")
assert g.HVM.Config.Progression is None and not any("progression" in path for path in loaded)
assert loaded <= sent, loaded - sent
lua.execute("""
assert(#HVM.Classes.List(1)==0)
for _,resolution in ipairs({{640,480},{1280,720},{1920,1080}}) do
 controls={}
 screenW,screenH=resolution[1],resolution[2]
 QueueRead(manifest,false,false,Vector(0,0,0),1,0,true,1,0,0)
 net.receivers[HVM.Teams.Messages.OPEN]()
 now=now+1
 HVM.TeamPicker.Frame:Think() -- complete the first-connection entrance
 assert(HVM.TeamPicker.IsOpen)
 assert(HVM.TeamPicker.Stage=='classes' and HVM.TeamPicker.AllowedSide==1)
 for _,panel in ipairs(controls) do assert(not rawget(panel,'HVMSideID')) end
 -- Side cards recenter a class first, then the center card opens details.
 local function click_class(id)
   for step=1,5 do
     local wanted
     for i=#controls,1,-1 do if rawget(controls[i],'HVMClassID')==id then wanted=controls[i];break end end
     assert(wanted,'missing class '..id)
     if wanted.HVMLayout.open>=0.99 then wanted:DoClick();return end
     local direction=wanted.HVMLayout.x>ScrW()/2-wanted.HVMLayout.w/2 and 1 or -1
     for i=#controls,1,-1 do
       local arrow=controls[i]
       if rawget(arrow,'HVMCarouselArrow') and arrow.HVMDirection==direction and arrow.visible~=false then arrow:DoClick();break end
     end
     now=now+0.31
     for _,panel in ipairs(controls) do if rawget(panel,'HVMLayout') then panel:Think() end end
   end
   error('carousel failed to reach '..id)
 end
 click_class('medic')
 now=now+0.3 -- let the carousel finish recentering before opening details
 if HVM.TeamPicker.Stage=='classes' then click_class('medic') end
 assert(HVM.TeamPicker.Stage=='details' and HVM.TeamPicker.SelectedClass=='medic')
 local deploy
 for _,panel in ipairs(controls) do if rawget(panel,'HVMDeploy') then deploy=panel end end
 assert(deploy)
 deploy:DoClick()
 assert(sentNonce==0 and sentClass=='medic')
 assert(sentAbilityCount==3 and #sentStrings==4 and sentStrings[2]=='heal_other' and sentStrings[3]=='heal_self')
 net.receivers[HVM.Teams.Messages.CHOSEN]()
 assert(not HVM.TeamPicker.IsOpen)
end
""")
assert all("config/classes/" + path in loaded for path in class_paths)
assert loaded <= sent, loaded - sent
# Client reloading just registry/manifest loaders keeps current definitions
# and old manifest registration valid without loading the same files twice.
lua.execute("priorClientClasses=HVM.Classes;priorClientMedic=HVM.Classes.Get('medic');priorManifest=HVM.Classes.LoadedManifest")
lua.execute((ROOT/"classes/sh_classes.lua").read_text("utf-8-sig"))
lua.execute((ROOT/"classes/sh_definitions.lua").read_text("utf-8-sig"))
lua.execute("assert(HVM.Classes==priorClientClasses and HVM.Classes.Get('medic')==priorClientMedic and priorManifest);QueueRead(priorManifest);HVM.Classes.ReadManifest();assert(HVM.Classes.Get('medic')==priorClientMedic)")
print("PASS: server class discovery, repeated/AutoRefresh-safe client manifest, picker at three resolutions and request format")
lua.execute("""
local original=Material;local calls={}
Material=function(path)
 calls[#calls+1]=path;return {IsError=function()return false end}
end
-- Use an uncached custom portrait to verify aliases and actual renderer paths.
local custom=HVM.UI.Artwork('custom/fixture')
assert(custom and HVM.UI.Artwork('hvm/art/custom/fixture.png')==custom)
assert(#calls==1 and calls[1]=='hvm/art/custom/fixture.png')
local customJPEG=HVM.UI.Artwork('custom/fixture.jpg')
assert(customJPEG and customJPEG~=custom and #calls==2 and calls[2]=='hvm/art/custom/fixture.jpg')
Material=original
""")
lua.execute("""
local u0,v0,u1,v1=HVM.UI.ArtUV(544,374,1024,1536,1)
assert(v0==0 and v1<1 and u0==0 and u1==1) -- keep the top/heads in a wide crop
assert(HVM.UI.Accent(1).b>HVM.UI.Accent(1).r)
HVM.Classes.Get('builder').Enabled=false
HVM.Classes.Get('fighter').Enabled=false
QueueRead(manifest,false,false,Vector(0,0,0),1,0,true,1,0,0)
local start=#controls
net.receivers[HVM.Teams.Messages.OPEN]()
local cards,arrows,center=0,0
for i=start+1,#controls do
 local panel=controls[i]
 if rawget(panel,'HVMClassID') then cards=cards+1;center=panel end
 if rawget(panel,'HVMCarouselArrow') then arrows=arrows+1 end
end
assert(cards==1 and arrows==0 and center.HVMClassID=='medic')
center:DoClick()
local model,back
for i=#controls,1,-1 do
 local panel=controls[i]
 if not model and panel.kind=='DModelPanel' and rawget(panel,'OnMousePressed') then model=panel end
 if not back and rawget(panel,'HVMBack') then back=panel end
end
assert(model and back)
MOUSE_LEFT=107
local mouse=100
gui.MouseX=function() return mouse end
model:OnMousePressed(MOUSE_LEFT)
mouse=150;model:Think()
assert(model.HVMYaw>12)
model:OnMouseReleased()
local angle=model.HVMYaw
mouse=180;model:Think();assert(model.HVMYaw==angle)
-- Preview may be unavailable on its first frame and appear before spawning.
local oldVector=Vector
local V={}
local function vec(x,y,z) return setmetatable({x=x,y=y,z=z},V) end
function V.__add(a,b) return vec(a.x+b.x,a.y+b.y,a.z+b.z) end
function V.__mul(a,n) return vec(a.x*n,a.y*n,a.z*n) end
Vector=vec
local ready=false
model.GetEntity=function() return {
 GetModel=function() return ready and HVM.Classes.Get('medic').Model or 'models/error.mdl' end,
 GetRenderBounds=function() return vec(-16,-16,0),vec(16,16,72) end
} end
model:Think();assert(model.HVMModelPending)
ready=true;model:Think();assert(not model.HVMModelPending)
Vector=oldVector
local selected=HVM.TeamPicker.SelectedClass
local ability=HVM.TeamPicker.SelectedAbilities[1]
hooks.OnScreenSizeChanged['HVM.TeamPicker.Resize']()
assert(HVM.TeamPicker.Stage=='details' and HVM.TeamPicker.SelectedClass==selected)
assert(HVM.TeamPicker.SelectedAbilities[1]==ability)
back:DoClick();assert(HVM.TeamPicker.Stage=='classes')
HVM.Classes.Get('medic').Enabled=false
local start=#controls
HVM.TeamPicker.ShowSides()
local empty
for i=start+1,#controls do if rawget(controls[i],'HVMEmptyState') then empty=controls[i] end end
assert(empty and empty.x==40 and empty.y==(ScrH()-100)/2 and empty.w==ScrW()-80)
net.receivers[HVM.Teams.Messages.CHOSEN]()
HVM.Classes.Get('builder').Enabled=nil
HVM.Classes.Get('fighter').Enabled=nil
HVM.Classes.Get('medic').Enabled=nil
""")
print("PASS: top-aligned art, blue human accent, one-class carousel and model dragging/back")

# Class-only picker regression: stable rendering must not rebuild the
# carousel or query providers every frame. Reopening for an assigned monster
# must display only server-authorized classes and repeat nonce once.
lua.execute(r"""
local picker=HVM.TeamPicker
local oldMeasure,oldAvailable=surface.GetTextSize,HVM.Classes.IsAvailable
local measures,probes=0,0
surface.GetTextSize=function(...) measures=measures+1;return oldMeasure(...) end
HVM.Classes.IsAvailable=function(...) probes=probes+1;return oldAvailable(...) end
local start=#controls
QueueRead(manifest,true,false,Vector(0,0,0),1,0,true,1,0,0)
net.receivers[HVM.Teams.Messages.OPEN]()
local cards={}
for i=start+1,#controls do local panel=controls[i];if rawget(panel,'HVMClassID') then cards[#cards+1]=panel end end
assert(#cards==3 and picker.Stage=='classes')
local count=#controls
local warmMeasures,warmProbes=measures,probes
for i=1,300 do for _,card in ipairs(cards) do card:Think() end end
assert(#controls==count and measures==warmMeasures and probes==warmProbes)
net.receivers[HVM.Teams.Messages.CLOSED]()
local start=#controls
QueueRead(manifest,false,false,Vector(0,0,0),1,0,true,2,127,now+16)
net.receivers[HVM.Teams.Messages.OPEN]()
assert(picker.AllowedSide==2 and picker.Nonce==127 and picker.Stage=='classes')
for i=start+1,#controls do local panel=controls[i];if rawget(panel,'HVMClassID') then assert(HVM.Classes.Get(panel.HVMClassID).Team==2) end end
net.receivers[HVM.Teams.Messages.CLOSED]()
surface.GetTextSize,HVM.Classes.IsAvailable=oldMeasure,oldAvailable
""")
print("PASS: stable class-only carousel, server-authorized role and nonce context")
lua.execute("""
local p=LocalPlayer()
assert(hook.Run('SpawnMenuOpen')==false)
p.granted=true
assert(hook.Run('SpawnMenuOpen')==nil)
p.granted=false
assert(hook.Run('SpawnMenuOpen')==false)
""")

g.py_utf8_len = len
g.py_utf8_sub = lambda text, start, end: text[int(start)-1:int(end)]
lua.execute("""
utf8={len=function(s) return py_utf8_len(s) end,sub=function(s,a,b) return py_utf8_sub(s,a,b) end}
function GetConVar(name)
 return {GetFloat=function() return 6 end,GetBool=function() return true end,GetInt=function() return 13 end}
end
surface.SetFont=noop
surface.GetTextSize=function(text) return py_utf8_len(text)*8,16 end
surface.DrawPoly=function() claws=(claws or 0)+1 end
draw.NoTexture=noop
killicon={
 Exists=function(name) return name=='weapon_pistol' or name=='weapon_crowbar' end,
 GetSize=function() return 120,80 end,
 Render=function(_,_,icon) drawnIcon=icon end
}
function Matrix() return {Translate=noop,Scale=function(_,v) iconScale=v.x end} end
cam={PushModelMatrix=noop,PopModelMatrix=noop}
now=100
assert(hook.Run('AddDeathNotice','Монстр',2,'weapon_fists','Человек',1)==true)
local feed=HVM.Killfeed.Entries
assert(#feed==1 and feed[1].Monster and feed[1].AttackerColor.r==HVM.Config.Teams.Monsters.Color.r)
QueueRead('Монстр','Человек','weapon_fists','Хагги Ваги (Монстр)','Человек')
net.receivers['HVM.KillFeedLabels']()
hook.Run('AddDeathNotice','Монстр',2,'weapon_fists','Человек',1)
assert(#feed==2 and feed[2].Attacker=='Хагги Ваги (Монстр)')
QueueRead('Боец','Монстр','weapon_pistol','Боец','Фредди Фасбер (Монстр)')
net.receivers['HVM.KillFeedLabels']()
hook.Run('AddDeathNotice','Боец',1,'weapon_pistol','Монстр',2)
assert(#feed==3 and feed[3].Victim=='Фредди Фасбер (Монстр)')
now=100.3
GM:DrawDeathNotice()
assert(claws>3)
hook.Run('AddDeathNotice','Боец',1,'weapon_pistol','Монстр',2)
GM:DrawDeathNotice()
assert(drawnIcon=='weapon_pistol')
assert(iconScale<1) -- stock large font icons must be scaled instead of rejected
hook.Run('AddDeathNotice','Боец',1,'crowbar','Монстр',2)
GM:DrawDeathNotice()
assert(drawnIcon=='weapon_crowbar')
for i=1,8 do hook.Run('AddDeathNotice',string.rep('Ж',100),1,'unknown','Victim',2) end
GM:DrawDeathNotice()
assert(#feed==5 and #feed[1].Layout.Attacker<#feed[1].Attacker)
-- Steady-state paint must not measure text or probe native icon sizes again.
local oldMeasure,oldSize=surface.GetTextSize,killicon.GetSize
local measurements,sizes=0,0
surface.GetTextSize=function(...)measurements=measurements+1;return oldMeasure(...)end
killicon.GetSize=function(...)sizes=sizes+1;return oldSize(...)end
for i=1,120 do GM:DrawDeathNotice()end
assert(measurements==0 and sizes==0)
surface.GetTextSize,killicon.GetSize=oldMeasure,oldSize
now=107
GM:DrawDeathNotice()
assert(#feed==0)
""")
print("PASS: killfeed team colors, claws, native icons, UTF-8 clipping, row cap and expiry")

# Exercise HUD callbacks and rapid weapon selection, including possession guards.
lua.execute("""
local p=LocalPlayer()
function math.Round(x) return math.floor(x+0.5) end
surface.DrawCircle=noop
draw.SimpleText=function(text) lastTexts[tostring(text)]=true end
draw.SimpleTextOutlined=draw.SimpleText
language={GetPhrase=function(text) return text end}
input={SelectWeapon=function(weapon) selectedWeapon=weapon end}
input.GetKeyName=function() return 'c' end
vgui.CursorVisible=function() return false end
local function weapon(class,slot,clip,ammo)
 return {GetClass=function() return class end,GetSlot=function() return slot end,
   GetSlotPos=function() return 0 end,GetPrintName=function() return class end,
   Clip1=function() return clip end,GetPrimaryAmmoType=function() return ammo end,
   GetSecondaryAmmoType=function() return -1 end}
end
weaponSounds={}
oldUIPlaySound=HVM.UI.PlaySound
HVM.UI.PlaySound=function(key) weaponSounds[#weaponSounds+1]=key end
surface.PlaySound=function(path) assert(not path:find('common/wpn_',1,true)) end
local pistol=weapon('weapon_pistol',1,12,1)
local crowbar=weapon('weapon_crowbar',0,-1,-1)
local physgun=weapon('weapon_physgun',2,-1,-1)
IN_ATTACK=1
local holding=false
p.KeyDown=function(_,key) return key==IN_ATTACK and holding end
p.side=1
p:SetNW2String('HVM.Class','fighter')
p.GetActiveWeapon=function() return pistol end
p.GetWeapons=function() return {pistol,crowbar} end
p.GetAmmoCount=function() return 48 end
p.Health=function() return 80 end
p.GetMaxHealth=function() return 100 end
p.Armor=function() return 30 end
lastTexts={}
hooks.HUDPaint['HVM.CombatHUD.Paint']()
assert(lastTexts['12'] and lastTexts['/ 48'])
assert(hook.Run('PlayerBindPress',p,'invnext',true)==true and selectedWeapon==crowbar)
assert(hook.Run('PlayerBindPress',p,'invnext',true)==true and selectedWeapon==pistol)
assert(weaponSounds[#weaponSounds-1]=='WeaponSelectorSelect' and weaponSounds[#weaponSounds]=='WeaponSelectorSelect')
hooks.HUDPaint['HVM.CombatHUD.WeaponList']()
assert(hook.Run('HUDShouldDraw','CHudAmmo')==false)
p.GetActiveWeapon=function() return physgun end
p.GetWeapons=function() return {crowbar,pistol,physgun} end
holding=true;selectedWeapon=nil
local quietCount=#weaponSounds
assert(hook.Run('PlayerBindPress',p,'invnext',true)==nil and not selectedWeapon)
assert(hook.Run('PlayerBindPress',p,'invprev',true)==nil and not selectedWeapon)
assert(#weaponSounds==quietCount)
lastTexts={};hooks.HUDPaint['HVM.CombatHUD.WeaponList']();assert(next(lastTexts)==nil)
holding=false
assert(hook.Run('PlayerBindPress',p,'invnext',true)==true and selectedWeapon==crowbar)
-- Duty gets the same selector, but combat HUD remains hidden.
local fists=weapon('weapon_fists',0,-1,-1)
local tool=weapon('gmod_tool',3,-1,-1)
local oldGrant,oldExists=p.HasPermission,sam.permissions.exists
sam.permissions.exists=function()return true end
local qgrant,allowSpectate=false,false
p.HasPermission=function(_,perm) return perm=='admin_mode' or allowSpectate and perm=='hvm_admin_spectate'
  or qgrant and (perm=='hvm_spawnmenu' or perm=='hvm_qmenu_weapons') end
p.side=3;p.GetWeapons=function() return {fists,pistol,physgun,tool} end
p.GetActiveWeapon=function() return physgun end
assert(hook.Run('PlayerBindPress',p,'slot2',true)==true and weaponSounds[#weaponSounds]=='WeaponSelectorDeny')
assert(hook.Run('PlayerBindPress',p,'slot1',true)==true and selectedWeapon==fists)
assert(hook.Run('PlayerBindPress',p,'slot4',true)==true and selectedWeapon==tool)
qgrant=true
assert(hook.Run('PlayerBindPress',p,'slot2',true)==true and selectedWeapon==pistol)
lastTexts={};hooks.HUDPaint['HVM.CombatHUD.Paint']();assert(next(lastTexts)==nil)
local oldSpectate=HVM.AdminSpectate.IsActive
HVM.AdminSpectate.IsActive=function()return true end
hooks.HUDPaint['HVM.AdminDuty.Indicator']()
local found=false;for key in pairs(lastTexts) do if key:find('!unspectate',1,true) then found=true end end
assert(found)
assert(lastTexts["ВЫ ВИДИМЫ · КЛОК ВЫКЛ."])
local oldNW=p.sam_get_nwvar
p.sam_get_nwvar=function(_,key) return key=='cloaked' end
lastTexts={};hooks.HUDPaint['HVM.AdminDuty.Indicator']()
assert(lastTexts["СКРЫТЫ · КЛОК ВКЛ."] and not lastTexts["ВЫ ВИДИМЫ · КЛОК ВЫКЛ."])
p.sam_get_nwvar=oldNW
HVM.AdminSpectate.IsActive=function()return false end
allowSpectate=true;lastTexts={}
hooks.HUDPaint['HVM.AdminDuty.Indicator']()
found=false;for key in pairs(lastTexts) do if key:find('!spectate',1,true) then found=true end end
assert(found)
allowSpectate=false;lastTexts={}
hooks.HUDPaint['HVM.AdminDuty.Indicator']()
for key in pairs(lastTexts) do assert(not key:find('!spectate',1,true)) end
HVM.AdminSpectate.IsActive=oldSpectate
-- Round-aware selector placement: no text may overlap the reserved strip.
local oldBottom=HVM.RoundHUD.GetBottomY
local oldText=draw.SimpleTextOutlined
local minY=math.huge
HVM.RoundHUD.GetBottomY=function()return 100 end
draw.SimpleTextOutlined=function(value,font,x,y,...) minY=math.min(minY,y);return oldText(value,font,x,y,...) end
hooks.HUDPaint['HVM.CombatHUD.WeaponList']();assert(minY<math.huge and minY>100)
HVM.RoundHUD.GetBottomY=oldBottom;draw.SimpleTextOutlined=oldText
p.HasPermission=oldGrant;sam.permissions.exists=oldExists
p.side=1
p.GetActiveWeapon=function() return pistol end;p.GetWeapons=function() return {pistol,crowbar} end
local body={Health=function() return 9000 end,GetMaxHealth=function() return 12500 end,GetNW2Bool=function() return true end,
 GetCooldown=function() return 1.5 end}
p.GetNW2Entity=function() return body end
p.side=2
HVM.Classes.Register('test_body_hud',{Team=2,Backend='drgbase',Adapter='siren_head',
 Abilities={{ID='slash',Name='Взмах',Key='ЛКМ',Cooldown='HVM.Primary'}},
 Controls={{ID='fixed',Name='Кнопка аддона',Key='R'}}})
p:SetNW2String('HVM.Class','test_body_hud')
lastTexts={}
hooks.HUDPaint['HVM.StatusHUD.Paint']()
assert(createdFonts['HVM.StatusHUD.Label'].font=='Russo One' and createdFonts['HVM.StatusHUD.Label'].size==14)
assert(createdFonts['HVM.StatusHUD.Value'].font=='Russo One' and createdFonts['HVM.StatusHUD.Value'].size==22)
assert(createdFonts['HVM.UI.AbilityTitle'].font=='Russo One' and createdFonts['HVM.UI.AbilityTitle'].size==18)
assert(createdFonts['HVM.UI.AbilityTitleCompact'].size==16 and createdFonts['HVM.UI.AbilityKey'].font=='Russo One' and createdFonts['HVM.UI.AbilityKey'].size==16)
hooks.HUDPaint['HVM.CombatHUD.Paint']()
assert(lastTexts['9000'] and lastTexts['1.5'] and not lastTexts['12'])
assert(lastTexts['Кнопка аддона'] and lastTexts['R'])
-- If stock HUD is toggled or a foreign HUDPaint hook returns early, custom
-- controls remain alongside the custom HP/armor.
local getConVar=GetConVar
GetConVar=function(name)
 if name=='cl_drawhud' then return {GetBool=function() return false end} end
 return getConVar(name)
end
local frameNumber=5
function FrameNumber() return frameNumber end
lastTexts={}
hooks.HUDPaint['HVM.CombatHUD.Paint']()
assert(lastTexts['Кнопка аддона'])
lastTexts={}
hooks.PostDrawHUD['HVM.CombatHUD.Fallback']()
assert(next(lastTexts)==nil) -- already painted that frame
frameNumber=frameNumber+1
p:SetNW2String('HVM.Class','')
hooks.PostDrawHUD['HVM.CombatHUD.Fallback']()
assert(lastTexts['Кнопка аддона'] and lastTexts['R']) -- temporary NW2 gap
p:SetNW2String('HVM.Class','test_body_hud')
GetConVar=getConVar
local freddy=HVM.Classes.Get('fnaf1_freddy')
local hints=HVM.Classes.ActionHints(freddy)
assert(#hints==5 and hints[3].Slot==3 and hints[4].Slot==nil and hints[5].Slot==nil)
selectedWeapon=nil
assert(hook.Run('PlayerBindPress',p,'invnext',true)==nil and not selectedWeapon)
local previous=claws
hooks.HUDPaint['HVM.CustomCrosshair.Paint']()
assert(claws>previous)
""")
print("PASS: ammo HUD, rapid weapon cycling, possessed HP/cooldowns and monster reticle")
lua.execute("""
local p=LocalPlayer()
p.GetNW2Entity=function() return nil end
p.side=1;p:SetNW2String('HVM.Class','fighter')
local original=GetConVar
GetConVar=function(name)
 if name=='hud_fastswitch' then return {GetBool=function() return false end} end
 return original(name)
end
selectedWeapon=nil
assert(hook.Run('PlayerBindPress',p,'invnext',true)==true and not selectedWeapon)
assert(weaponSounds[#weaponSounds]=='WeaponSelectorMove')
assert(hook.Run('PlayerBindPress',p,'+attack',true)==true and selectedWeapon)
assert(weaponSounds[#weaponSounds]=='WeaponSelectorSelect')
local beforeDeny=selectedWeapon
assert(hook.Run('PlayerBindPress',p,'slot9',true)==true and selectedWeapon==beforeDeny)
assert(weaponSounds[#weaponSounds]=='WeaponSelectorDeny')
local oldWeapons=p.GetWeapons;p.GetWeapons=function() return {} end
assert(hook.Run('PlayerBindPress',p,'invnext',true)==true and weaponSounds[#weaponSounds]=='WeaponSelectorDeny')
p.GetWeapons=oldWeapons
selectedWeapon=nil
hook.Run('PlayerBindPress',p,'invnext',true)
assert(hook.Run('PlayerBindPress',p,'+attack2',true)==true and not selectedWeapon)
-- Opening/closing any modal while selection is staged must cancel it;
-- the next click fires, instead of unexpectedly confirming an old choice.
local cursor=vgui.CursorVisible
hook.Run('PlayerBindPress',p,'invnext',true);vgui.CursorVisible=function()return true end
hook.Run('Think');vgui.CursorVisible=cursor
assert(hook.Run('PlayerBindPress',p,'+attack',true)==nil and not selectedWeapon)
local priorChat=HVM.Chat.IsOpen
hook.Run('PlayerBindPress',p,'invnext',true);HVM.Chat.IsOpen=true
hook.Run('Think');HVM.Chat.IsOpen=priorChat
assert(hook.Run('PlayerBindPress',p,'+attack',true)==nil and not selectedWeapon)
GetConVar=original
hook.Run('PlayerBindPress',p,'invnext',true)
assert(hook.Run('PlayerBindPress',p,'+attack',true)==nil) -- fast switch must not swallow a shot
assert(hook.Run('HUDShouldDraw','CHudHistory')==false)
HVM.UI.PlaySound=oldUIPlaySound
GM:HUDWeaponPickedUp(p:GetActiveWeapon());GM:HUDAmmoPickedUp('Pistol',12)
assert(#GM.PickupHistory==0)
""")
print("PASS: staged weapon confirmation/cancel, fast-switch shooting and hidden pickups")
lua.execute("""
local rect
surface.GetTextureSize=function() return 128,256 end
surface.SetTexture=noop
surface.DrawTexturedRect=function(x,y,w,h) rect={w,h} end
HVM.UI.DrawWeaponIcon({GetClass=function() return 'custom_test' end,WepSelectIcon=91},0,0,180,60,255)
assert(rect and rect[1]==30 and rect[2]==60) -- preserve 1:2 texture aspect, never stretch to 180:60
assert(HVM.Classes.Get('country_road_creature').Abilities~=HVM.Classes.Get('medic').Abilities)
""")
print("PASS: texture aspect ratio and independent class definitions")
