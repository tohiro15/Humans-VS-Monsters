"""Lua 5.1 mocks for read-only model discovery; no game/client assets loaded."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
CLIENT=true SERVER=false
function isstring(x) return type(x)=='string' end
function istable(x) return type(x)=='table' end
function isfunction(x) return type(x)=='function' end
function IsValid(x) return type(x)=='table' and not x.invalid end
HVM={Teams={GetConfig=function() return {} end}}
local entities={
 npc_test={Models={'models/test.mdl','models/variant.mdl'}},
 npc_child={Base='npc_test'},
 npc_vj={Model={'models/vj.mdl'}},
 npc_dynamic={},
}
scripted_ents={GetStored=function(name) return entities[name] end}
function scripted_ents.GetMember(name,key)
 local ent=entities[name]
 if not ent then return end
 if ent[key] then return ent[key] end
 if ent.Base then return scripted_ents.GetMember(ent.Base,key) end
end
commands={} hooks={} clipboard=nil
concommand={Add=function(name,fn) commands[name]=fn end}
hook={Add=function(name,id,fn) hooks[name]=fn end}
function SetClipboardText(value) clipboard=value end
local target
function LocalPlayer() return {GetEyeTrace=function() return {Entity=target} end} end
function target_model(model,world)
 target={GetModel=function() return model end,GetClass=function() return 'npc_dynamic' end,
 IsWorld=function() return world or false end}
end
''')
lua.execute((ROOT / "classes/sh_classes.lua").read_text("utf-8-sig"))
lua.execute((ROOT / "classes/cl_model_lookup.lua").read_text("utf-8-sig"))
lua.execute(r'''
HVM.Classes.Register('explicit',{Team=2,Backend='drgbase',EntityClass='npc_test',Model='models/override.mdl'})
commands.hvm_model(nil,nil,{'npc_test'})
assert(clipboard=='models/test.mdl')
commands.hvm_model(nil,nil,{'npc_child'})
assert(clipboard=='models/test.mdl') -- inherited ENT.Models
commands.hvm_model(nil,nil,{'npc_vj'})
assert(clipboard=='models/vj.mdl')
commands.hvm_model(nil,nil,{'explicit'})
assert(clipboard=='models/override.mdl')
target_model('models/actual_variant.mdl')
commands.hvm_model(nil,nil,{})
assert(clipboard=='models/actual_variant.mdl') -- actual instance beats registry
commands.hvm_model(nil,nil,{'missing'})
assert(clipboard=='models/actual_variant.mdl')
target_model('models/world.mdl',true)
commands.hvm_model(nil,nil,{})
assert(clipboard=='models/actual_variant.mdl') -- world doesn't overwrite clipboard
local option, iconPath
local context={AddOption=function(_,label,callback)
 assert(label=='Скопировать путь модели HVM');option=callback
 return {SetIcon=function(_,path) iconPath=path end}
end}
local icon={GetSpawnName=function() return 'npc_child' end}
hooks.SpawnmenuIconMenuOpen(context,icon,'npc')
assert(option and iconPath=='icon16/page_copy.png')
option();assert(clipboard=='models/test.mdl')
option=nil
hooks.SpawnmenuIconMenuOpen(context,icon,'model')
assert(option==nil)
hooks.SpawnmenuIconMenuOpen(context,{GetSpawnName=function() return 'missing' end},'npc')
assert(option==nil)
''')
print("PASS: entity/inherited models, explicit class model, aimed instance, missing/world guards and NPC clipboard menu")
