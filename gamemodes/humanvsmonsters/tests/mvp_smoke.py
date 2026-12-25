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
        return lua.execute((ROOT / name).read_text("utf-8-sig"), name=name)
    finally:
        include_stack.pop()
g.include = include
g.AddCSLuaFile = lambda name: sent.add(resolve_lua(name))
def find_lua(pattern, mount):
    assert g.SERVER and mount == "LUA" and pattern.startswith("humanvsmonsters/gamemode/config/classes/")
    return lua.table_from(sorted((p.name for p in ROOT.glob(resolve_lua(pattern))), reverse=True))
g.file = lua.table(Find=find_lua,Exists=lambda path,mount: (ROOT/resolve_lua(path)).is_file(),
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
timer={Create=noop,Remove=noop,Simple=function(_,f) f() end}
game={GetMap=function() return 'test' end,GetAmmoID=function(name)
 return ({Pistol=1,Buckshot=7})[name] or -1
end}
ents={FindByClass=function() return {} end}
function isvector(v) return getmetatable(v)==vec end
weapons={GetStored=function() return nil end}
players={}
player={GetAll=function() return players end}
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
 assert(category=='QMenu' or ((name=='hvm_suicide' or name=='hvm_contextmenu') and category=='Other') or (name=='hvm_chat_announce' and category=='HumanVsMonsters'))
 permissionDefaults[name]=rank
 permissions[name]=true
end
function sam.permissions.exists(name) return permissions[name]==true end
""")
lua.execute((ROOT.parents[2] / "addons/[admin-system] sam/lua/sam/modules/hvm_spawnmenu.lua").read_text("utf-8-sig"))
include("init.lua")
assert not any("cl_" in p for p in loaded)
assert not any(p.endswith("categories.lua") for p in loaded | sent)
lua.execute("""
assert(sam.permissions.exists('hvm_qmenu_spawnlists') and sam.permissions.exists('hvm_suicide') and sam.permissions.exists('hvm_chat_announce') and sam.permissions.exists('hvm_contextmenu'))
for _,side in ipairs(HVM.Teams.List()) do
 local category=HVM.Classes.Categories[side.Key]
 assert(category and category.Team==side.ID and category.Name==side.Name)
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
lua.execute("""
local t=HVM.Teams
local slots=HVM.Config.MonsterSlots
local threshold=slots.PlayersPerMonster+2
assert(t.GetMonsterSlotLimit(threshold-1)==slots.Initial and t.GetMonsterSlotLimit(threshold)==slots.Initial+1)
assert(t.GetMonsterSlotLimit(threshold+slots.PlayersPerMonster-1)==slots.Initial+1)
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
assert(p.nw=='mock_player')
local q=NewPlayer('76561198000000002')
players={p,q}
GM:PlayerInitialSpawn(q)
now=5
t.Choose(q,2,'mock_player')
assert(q:Team()==0) -- last monster slot is occupied
t.Register({ID=3,Key='test',Name='Test',Color=Color(1,2,3)})
HVM.Classes.Register('test',{Team=3,Name='Test',Weapons={}})
assert(HVM.Classes.Default(3).ID=='test')
hook.Run('PlayerDeath',p,nil,q)
now=65
HVM.Stats.FlushAll()
local ok, snapshot
HVM.Storage.Load(p.id,function(a,b) ok,snapshot=a,b end)
assert(ok and snapshot.play_seconds==65 and snapshot.deaths==1)
assert(snapshot.human_selections==1 and snapshot.monster_selections==1)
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
local oldChoose=teams.ChooseBotTeam
teams.ChooseBotTeam=function() return 2 end
classes.Register('bot_fixture_2',{Team=2,Backend='player',Model='fixture2.mdl',Weapons={}})
classes.Register('bot_fixture_3',{Team=2,Backend='player',Model='fixture3.mdl',Weapons={}})
classes.Register('bot_fixture_locked',{Team=2,Backend='player',Locked=true,Weapons={}})
players={}
local selected={}
for i=1,3 do
 local bot=NewPlayer('bot'..i,true);players[#players+1]=bot
 GM:PlayerInitialSpawn(bot)
 assert(bot:Team()==2 and classes.IsAvailable(classes.Get(bot.HVM_ClassID)))
 assert(not selected[bot.HVM_ClassID]);selected[bot.HVM_ClassID]=true
 assert(classes.GetPortrait(bot).ID==bot.HVM_ClassID)
end
assert(selected.mock_player and selected.bot_fixture_2 and selected.bot_fixture_3)
local first=players[1];local id=first.HVM_ClassID
first:Spawn();assert(first.HVM_ClassID==id and classes.GetPortrait(first).ID==id)
classes.Get('bot_fixture_2').Enabled=false;classes.Get('bot_fixture_3').Enabled=false
classes.Get('mock_player').Enabled=false
classes.Register('retry_fixture',{Team=2,Backend='drgbase',EntityClass='fixture',Weapons={},Model='fixture.mdl'})
local availability,spawnBody=classes.IsAvailable,HVM.Monsters.SpawnBody
classes.IsAvailable=function(c) return c.ID=='retry_fixture' or availability(c) end
HVM.Monsters.SpawnBody=function() return false,'no room' end
local bot=NewPlayer('bot-no-room',true);players={bot}
GM:PlayerInitialSpawn(bot)
assert(bot:Team()==1 and bot.HVM_HasChosenTeam and not bot.HVM_TeamPickerOpen and not bot.HVM_BotTriedClasses)
assert(classes.GetPortrait(bot).Team==1)
classes.Get('retry_fixture').Enabled=false;classes.Get('mock_player').Enabled=true
classes.IsAvailable=availability;HVM.Monsters.SpawnBody=spawnBody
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
now=121;t.OpenPicker(p);t.Choose(p,2,'transaction_npc')
assert(p:Team()==2 and p.HVM_PendingSelection and p.HVM_ChoosingTeam and p.HVM_TeamPickerOpen)
assert(p.nodraw and p.notSolid and not p.shadow and p.god)
local stockDeaths=0
local oldDeath=GM.BaseClass.DoPlayerDeath
GM.BaseClass.DoPlayerDeath=function() stockDeaths=stockDeaths+1 end
GM:DoPlayerDeath(p,p,{})
assert(stockDeaths==0)
GM.BaseClass.DoPlayerDeath=oldDeath
assert(#selected==1 and chosen(p)==1 and not record.Pending.monster_selections)
now=122;t.Choose(p,1,'fighter');assert(p.HVM_ClassID=='transaction_npc')
net.receivers[t.Messages.CLOSE_REQUEST](0,p);assert(p.HVM_TeamPickerOpen)
commands.hvm_open_team_picker(p,'',{});assert(p.HVM_PendingSelection)
run();run()
assert(p:Team()==1 and p.HVM_ClassID=='builder' and p.HVM_HasChosenTeam and p.HVM_TeamPickerOpen)
assert(not p.HVM_PendingSelection and #selected==1 and chosen(p)==1 and not record.Pending.monster_selections)
fail=false;now=123;t.Choose(p,2,'transaction_npc')
assert(p.HVM_PendingSelection and #selected==1 and not record.Pending.monster_selections)
run()
assert(not p.HVM_PendingSelection and p.HVM_HasChosenTeam and not p.HVM_TeamPickerOpen and not p.god)
assert(#selected==2 and chosen(p)==2 and record.Pending.monster_selections==1)
local _,published=c.GetPortrait(p);assert(published=='actual_fixture.mdl')
-- Failed same-side class change restores the prior NPC and never records
-- another selection. Its stale callbacks cannot commit the rejected class.
now=124;t.OpenPicker(p);t.Choose(p,2,'transaction_npc_other')
run();run()
assert(p.HVM_ClassID=='transaction_npc' and p:Team()==2 and p.HVM_TeamPickerOpen)
assert(#selected==2 and chosen(p)==2 and record.Pending.monster_selections==1)
-- No previous team: failed first join uses ordinary unassigned spawn.
local q=NewPlayer('76561198000000012')
players={q};GM:PlayerInitialSpawn(q);run();now=125;fail=true
function q:SetMoveType(value) self.moveType=value end
function q:DrawShadow(value) self.shadow=value end
function q:SetNotSolid(value) self.notSolid=value end
function q:GodEnable() self.god=true end
t.Choose(q,2,'transaction_npc');run()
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
for path in ROOT.rglob("*.lua"):
    lua.execute("assert(loadstring(...))", path.read_text("utf-8-sig"))
print("PASS: realm loading, classes, server selection, equipment, slot limits, statistics and SQL rollback")

# Exercise the client screen construction and selection path with mock VGUI panels.
# This checks Lua callbacks and networking, not actual rendering or font metrics.
loaded.clear()
lua.execute("""
SERVER=false CLIENT=true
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
 WriteUInt=function(n,bits) if bits==8 then sentTeam=n; sentStrings={} else sentAbilityCount=n end end,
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
assert loaded <= sent, loaded - sent
lua.execute("""
assert(#HVM.Classes.List(1)==0)
for _,resolution in ipairs({{640,480},{1280,720},{1920,1080}}) do
 controls={}
 screenW,screenH=resolution[1],resolution[2]
 QueueRead(manifest,false,false,Vector(0,0,0),1,0,true)
 net.receivers[HVM.Teams.Messages.OPEN]()
 now=now+1
 HVM.TeamPicker.Frame:Think() -- complete the first-connection entrance
 assert(HVM.TeamPicker.IsOpen)
 assert(HVM.TeamPicker.Stage=='sides')
 for _,panel in ipairs(controls) do
   if rawget(panel,'HVMSideID')==1 then panel:Think(); panel:DoClick(); break end
 end
 assert(HVM.TeamPicker.Stage=='classes')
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
 assert(sentTeam==1 and sentClass=='medic')
 assert(sentAbilityCount==3 and #sentStrings==4 and sentStrings[2]=='heal_other' and sentStrings[3]=='heal_self')
 net.receivers[HVM.Teams.Messages.CHOSEN]()
 assert(not HVM.TeamPicker.IsOpen)
end
""")
assert all("config/classes/" + path in loaded for path in class_paths)
assert loaded <= sent, loaded - sent
print("PASS: server class discovery, repeated client manifest, picker at three resolutions and request format")
lua.execute("""
local u0,v0,u1,v1=HVM.UI.ArtUV(544,374,1024,1536,1)
assert(v0==0 and v1<1 and u0==0 and u1==1) -- keep the top/heads in a wide crop
assert(HVM.UI.Accent(1).b>HVM.UI.Accent(1).r)
HVM.Classes.Get('builder').Enabled=false
HVM.Classes.Get('fighter').Enabled=false
QueueRead(manifest,false,false,Vector(0,0,0),1,0,true)
net.receivers[HVM.Teams.Messages.OPEN]()
local start=#controls
for i=start,1,-1 do
 if rawget(controls[i],'HVMSideID')==1 then controls[i]:DoClick(); break end
end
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
HVM.TeamPicker.ShowSides()
local start=#controls
for i=start,1,-1 do if rawget(controls[i],'HVMSideID')==1 then controls[i]:DoClick();break end end
local empty
for i=start+1,#controls do if rawget(controls[i],'HVMEmptyState') then empty=controls[i] end end
assert(empty and empty.x==40 and empty.y==(ScrH()-100)/2 and empty.w==ScrW()-80)
net.receivers[HVM.Teams.Messages.CHOSEN]()
HVM.Classes.Get('builder').Enabled=nil
HVM.Classes.Get('fighter').Enabled=nil
HVM.Classes.Get('medic').Enabled=nil
""")
print("PASS: top-aligned art, blue human accent, one-class carousel and model dragging/back")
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
assert(#feed==5 and #feed[1].LeftName<#feed[1].Attacker)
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
