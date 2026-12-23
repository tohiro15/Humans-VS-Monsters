"""Lua 5.1 integration mocks: real SAM spawning handlers, HVM gates and tab views.

No actual GMod VGUI rendering or connected SAM database is exercised.
"""
from pathlib import Path
import re
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
WORKSPACE = ROOT.parents[2]
lua = LuaRuntime(unpack_returned_tuples=True)
g = lua.globals()
g.py_read = lambda path: (WORKSPACE / path).read_text("utf-8-sig")
def keyvalues(text):
    models = re.findall(r'"model"\s+"([^"\n]+)"', text)
    name = re.findall(r'"name"\s+"([^"\n]+)"', text)[-1]
    return lua.table(name=name, contents=lua.table_from([
        lua.table(type="model",model=model) for model in models]))
g.py_keyvalues = keyvalues
lua.execute(r'''
SERVER=true CLIENT=false
function noop() end
function IsValid(x) return type(x)=='table' and not x.invalid end
function istable(x) return type(x)=='table' end
function isstring(x) return type(x)=='string' end
function isfunction(x) return type(x)=='function' end
ErrorNoHalt=function(s) error(s) end
now=0
function RealTime() return now end
file={Read=function(path,mount) assert(mount=='GAME');return py_read(path) end}
util={KeyValuesToTable=function(s) return py_keyvalues(s) end}
hook={events={}}
function hook.Add(event,id,fn) hook.events[event]=hook.events[event] or {};hook.events[event][id]=fn end
function hook.Remove(event,id) if hook.events[event] then hook.events[event][id]=nil end end
function hook.GetTable() return hook.events end
hook.Call=noop
function hook.Run(event,...)
 -- Deliberately run SAM first, even where an installation has no hook priorities.
 for _,samFirst in ipairs({true,false}) do
  for id,fn in pairs(hook.events[event] or {}) do
   if (id:sub(1,13)=='SAM.Spawning.')==samFirst then
    local result=fn(...)
    if result~=nil then return result end
   end
  end
 end
end
function SortedPairs(t)
 local keys={};for k in pairs(t) do keys[#keys+1]=k end;table.sort(keys)
 local i=0;return function() i=i+1;if keys[i] then return keys[i],t[keys[i]] end end
end
permissionDefaults={}
sam={permissions={},istable=istable,config={get=function(key)
 return key=='Restrictions.Spawning'
end,hook=function(_,fn) fn() end}}
function sam.permissions.add(name,category,rank) permissionDefaults[name]=rank end
function sam.permissions.exists(name) return permissionDefaults[name]~=nil end
sam.permissions.remove=function(name) permissionDefaults[name]=nil end
sam.hook_first=hook.Add sam.hook_last=hook.Add
local playerMeta={}
function FindMetaTable() return playerMeta end
timer={Simple=function(_,fn) fn() end}
local weapon={AdminOnly=true}
weapons={GetStored=function() return nil end}
list={GetForEdit=function() return {fixture=weapon} end,
 GetEntry=function(group,name) if group=='DrGBaseNextbots' and name=='drg_fixture' then return {} end end}
HVM={Config={},Classes={ForPlayer=function(p) return p.class end}}
p={class={CanBuild=true,Tools={weld=true,duplicator=true}},permissions={},limits=true}
function p:IsPlayer() return true end
function p:Alive() return true end
function p:IsAdmin() return self.admin==true end
function p:HasPermission(key)
 if self.permissions[key]~=nil then return self.permissions[key] end
 return permissionDefaults[key]=='user' or (self.admin and permissionDefaults[key]=='admin') or false
end
function p:CheckLimit() self.limitChecks=(self.limitChecks or 0)+1;return self.limits end
function p:sam_play_sound() error('HVM spawning rejection must use its gate before SAM messages') end
function p:sam_send_message() error('Unexpected SAM rejection') end
GAMEMODE={IsSandboxDerived=true}
for event,limit in pairs({PlayerSpawnProp='props',PlayerSpawnNPC='npcs',PlayerSpawnVehicle='vehicles',
 PlayerSpawnRagdoll='ragdolls',PlayerSpawnSWEP='sents'}) do
 GAMEMODE[event]=function(_,ply) return ply:CheckLimit(limit) end
end
GAMEMODE.PlayerGiveSWEP=function() return true end
function spawn(event,...)
 local result=hook.Run(event,p,...)
 if result~=nil then return result end
 if GAMEMODE[event] then return GAMEMODE[event](GAMEMODE,p,...) end
end
''')
sam_root = WORKSPACE / "addons/[admin-system] sam/lua/sam"
lua.execute((sam_root / "modules/hvm_spawnmenu.lua").read_text("utf-8-sig"))
g.HVM.Config.QMenu = lua.execute((ROOT / "config/gameplay/qmenu.lua").read_text("utf-8-sig"))
for path in ("access/sh_access.lua", "classes/sh_permissions.lua"):
    lua.execute((ROOT / path).read_text("utf-8-sig"))
lua.execute((sam_root / "sh_restrictions.lua").read_text("utf-8-sig"))
lua.execute(r'''
local access=HVM.Access
assert(permissionDefaults.hvm_qmenu_spawnlists=='user' and permissionDefaults.hvm_qmenu_weapons=='admin')
assert(permissionDefaults.hvm_suicide=='admin')
local model=access.Spawnlists[1].contents[1].model
assert(access.CanOpenMenu(p) and access.CanSpawnModel(p,model:upper()))
assert(spawn('PlayerSpawnProp',model)==true and p.limitChecks>0)
assert(spawn('PlayerSpawnProp','models/forbidden.mdl')==false)
assert(spawn('PlayerSpawnObject','models/forbidden.mdl')==false)
assert(spawn('PlayerSpawnRagdoll','models/forbidden.mdl')==false)
for _,event in ipairs({'PlayerSpawnNPC','PlayerSpawnSENT','PlayerSpawnVehicle','PlayerSpawnSWEP','PlayerGiveSWEP'}) do
 assert(spawn(event,'fixture',{})==false,event)
end
assert(hook.Run('CanPlayerSuicide',p)==false)
p.permissions.hvm_suicide=true;assert(hook.Run('CanPlayerSuicide',p)==nil)
p.permissions.hvm_suicide=false;assert(hook.Run('CanPlayerSuicide',p)==false)
assert(hook.Run('CanArmDupe',p)==false)
local ent={IsWorld=function() return false end,GetCreator=function() return p end}
assert(hook.Run('CanTool',p,{Entity=ent},'weld')==nil)
ent.GetCreator=function() return {} end
assert(hook.Run('CanTool',p,{Entity=ent},'weld')==false)
p.permissions.hvm_qmenu_npcs=true
assert(spawn('PlayerSpawnNPC','fixture')==true)
assert(spawn('PlayerSpawnNPC','drg_fixture')==false)
p.permissions.hvm_qmenu_drgbase=true;assert(spawn('PlayerSpawnNPC','drg_fixture')==true)
p.permissions.hvm_qmenu_npcs=nil;p.permissions.hvm_qmenu_drgbase=nil
p.class.CanBuild=false
assert(not access.CanOpenMenu(p) and spawn('PlayerSpawnProp',model)==false)
p.permissions.hvm_spawnmenu=true
assert(access.CanOpenMenu(p) and spawn('PlayerSpawnProp',model)==true)
assert(spawn('PlayerSpawnNPC','fixture')==false) -- override does not grant sections
p.permissions.hvm_spawnmenu=nil;p.class.CanBuild=true
p.admin=true
assert(spawn('PlayerSpawnProp','models/any.mdl')==true and spawn('PlayerSpawnNPC','fixture')==true)
p.limits=false
assert(spawn('PlayerSpawnProp',model)==false and spawn('PlayerSpawnNPC','fixture')==false)
p.limits=true
-- The original SAM admin-only weapon gate is still active.
p.permissions.admin_weapons=true
assert(spawn('PlayerSpawnSWEP','fixture',{sam_AdminOnly=true})==true)
p.permissions.admin_weapons=nil
assert(hook.Run('CanPlayerSuicide',p)==false) -- explicit denial survives admin status
p.permissions.hvm_suicide=nil
assert(hook.Run('CanPlayerSuicide',p)==nil)
p.admin=false
''')
print("PASS: server model allowlist, direct-spawn denial, independent sections, SAM ordering/limits and silent suicide gate")

lua.execute(r'''
SERVER=false CLIENT=true
function LocalPlayer() return p end
local nodeMethods={}
function nodeMethods:AddNode(name)
 local node=setmetatable({name=name,children={}},{__index=nodeMethods})
 self.children[#self.children+1]=node
 return node
end
nodeMethods.SetExpanded=noop
local function tree() return setmetatable({children={}},{__index=nodeMethods}) end
local panelMethods={SetVisible=noop,SetReadOnly=noop}
function panelMethods:SwitchPanel(other) self.selected=other end
vgui={Create=function(kind,parent)
 return setmetatable({kind=kind,parent=parent,ContentNavBar={Tree=tree()},IconList={SetReadOnly=noop}},
  {__index=panelMethods})
end}
local originalTabs={}
for name in pairs(HVM.Config.QMenu.CreationTabs) do
 originalTabs[name]={Function=function() return {original=true} end,Order=10}
end
originalTabs.NewAddon={Function=function() return {} end}
local originalTools={{Name='AAAAAAA_Main'},{Name='DrGBase'},{Name='Utilities'},{Name='NewAddon'}}
createdModels={}
spawnmenu={GetCreationTabs=function() return originalTabs end,GetTools=function() return originalTools end,
 GetContentType=function() return function(_,item) createdModels[#createdModels+1]=item.model end end}
g_SpawnMenu={}
reloads=0
function RunConsoleCommand(command) assert(command=='spawnmenu_reload');reloads=reloads+1 end
''')
lua.execute((ROOT / "access/cl_qmenu.lua").read_text("utf-8-sig"))
lua.execute(r'''
local tabs=spawnmenu.GetCreationTabs()
local count=0;for _ in pairs(tabs) do count=count+1 end
assert(count==1 and tabs['#spawnmenu.content_tab'])
local content=tabs['#spawnmenu.content_tab'].Function()
assert(not content.OldSpawnlists and #content.ContentNavBar.Tree.children==1)
local root=content.ContentNavBar.Tree.children[1]
assert(#root.children==2 and #createdModels>50 and content.selected)
assert(#spawnmenu.GetTools()==1 and spawnmenu.GetTools()[1].Name=='AAAAAAA_Main')
p.admin=true
local full=spawnmenu.GetCreationTabs()
assert(full.DrGBase and full.NewAddon and #spawnmenu.GetTools()==4)
assert(full['#spawnmenu.content_tab'].Function().original)
p.admin=false
assert(not spawnmenu.GetCreationTabs().DrGBase and #spawnmenu.GetTools()==1)
hook.events.SpawnMenuCreated['HVM.QMenu.Signature']()
p.permissions.hvm_qmenu_weapons=true
now=1;hook.events.Think['HVM.QMenu.RankChanges']()
assert(reloads==1 and spawnmenu.GetCreationTabs()['#spawnmenu.category.weapons'])
now=2;hook.events.Think['HVM.QMenu.RankChanges']();assert(reloads==1)
p.permissions.hvm_qmenu_weapons=false
now=3;hook.events.Think['HVM.QMenu.RankChanges']();assert(reloads==2)
assert(not spawnmenu.GetCreationTabs()['#spawnmenu.category.weapons'])
''')
print("PASS: user-only tree and tabs, untouched admin views, live rank refresh without reload loop")
