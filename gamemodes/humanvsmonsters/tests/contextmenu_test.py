"""Sandbox C-menu policy and raw properties receiver; mock realms, not live VGUI."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]/"gamemode"
lua=LuaRuntime(unpack_returned_tuples=True)
def load(path): lua.execute((ROOT/path).read_text("utf-8-sig"))
lua.execute(r'''
SERVER=true;CLIENT=false
function IsValid(x) return type(x)=='table' and not x.removed end
now=0;function RealTime() return now end
hook={events={}}
function hook.Add(event,id,fn) hook.events[event]=hook.events[event] or {};hook.events[event][id]=fn end
function hook.Run(event,...) for _,f in pairs(hook.events[event] or {}) do local v=f(...);if v~=nil then return v end end end
HVM={Config={QMenu={ContextOwnPropRemove=true}},Classes={ForPlayer=function(p) return p.class end},Access={}}
function HVM.Access.HasSpawnMenuOverride(p) return p.override==true end
function HVM.Access.HasContextMenu(p) return p.context==true end
function HVM.Access.HasQMenuUtilities(p) return p.override==true and p.utilities==true end
p={class={CanBuild=true},override=false,context=false}
function p:Alive() return not self.dead end
function p:IsPlayer() return true end
function LocalPlayer() return p end
other={}
local e={}
function e:IsPlayer() return false end
function e:Remove() self.removed=true end
function e:GetNW2Entity(k) assert(k=='HVM.PropOwner');return self.nwowner end
function e:GetNW2Bool(k,d) assert(k=='HVM.PropRemovalLocked');return self.nwlocked or d end
function prop(owner,locked)
 return setmetatable({registryOwner=owner,locked=locked,nwowner=owner,nwlocked=locked},{__index=e})
end
HVM.Building={
 IsOwnedProp=function(owner,ent) return IsValid(ent) and ent.registryOwner==owner end,
 IsRemovalLocked=function(ent) return ent.locked==true end,
}
net={Receivers={}};local queue={};reads=0;originalCalls=0;nativeActions=0
function net.Receive(name,func) net.Receivers[name]=func end
local function read() reads=reads+1;return table.remove(queue,1) end
net.ReadString=read;net.ReadEntity=read
local function nativeReceiver(_,ply) originalCalls=originalCalls+1;assert(reads==0);lastNative=read();lastEnt=read() end
net.Receive('properties',nativeReceiver)
jail=false
properties={List={remove={MenuLabel='#remove',MenuIcon='icon16/delete.png'}},
 CanBeTargeted=function(ent,ply) return IsValid(ent) and not ent.far and not ent:IsPlayer() end}
properties.List.remove.Filter=function(_,ent,ply) return not jail and hook.Run('CanProperty',ply,'remover',ent)~=false end
properties.List.remove.Action=function(_,ent) nativeActions=nativeActions+1 end
properties.List.remove.Receive=function() error('ordinary remove must not use delayed native handler') end
properties.List.keepupright_stop={Receive=function() error('native filter bypass reached') end}
properties.List.bone_manipulate_end={Receive=function() error('native filter bypass reached') end}
properties.List.addon={Receive=function() error('unknown property reached') end}
function packet(name,ent)
 reads=0;queue={name,ent};net.Receivers.properties(32,p)
end
''')
load("classes/sh_permissions.lua")
load("access/sv_contextmenu.lua")
lua.execute(r'''
local own=prop(p,false)
assert(HVM.Access.CanContextProperty(p,'remover',own))
assert(hook.Run('CanProperty',p,'remover',own)==nil)
for _,name in ipairs({'keepupright_stop','bone_manipulate_end','addon','collision_on','freeze','remover'}) do
 packet(name,own);assert(reads==1 and not own.removed and originalCalls==0)
end
local stolen=prop(other,false);stolen.nwowner=p;packet('remove',stolen);assert(not stolen.removed)
local damaged=prop(p,true);damaged.nwlocked=false;packet('remove',damaged);assert(not damaged.removed)
own.far=true;packet('remove',own);assert(not own.removed);own.far=false
jail=true;packet('remove',own);assert(not own.removed);jail=false
p.class.CanBuild=false;packet('remove',own);assert(not own.removed);p.class.CanBuild=true
p.HVM_ChoosingTeam=true;packet('remove',own);assert(not own.removed);p.HVM_ChoosingTeam=false
p.dead=true;packet('remove',own);assert(not own.removed);p.dead=false
HVM.Config.QMenu.ContextOwnPropRemove=false;packet('remove',own);assert(not own.removed)
HVM.Config.QMenu.ContextOwnPropRemove=true;packet('remove',own);assert(own.removed)
assert(hook.Run('CanEditVariable',own,p)==false)
-- Q override alone may not bypass the independently configurable C gate.
p.override=true;packet('bone_manipulate_end',damaged);assert(originalCalls==0)
p.context=true;assert(hook.Run('CanEditVariable',own,p)==nil)
packet('bone_manipulate_end',damaged)
assert(originalCalls==1 and lastNative=='bone_manipulate_end' and lastEnt==damaged and reads==2)
-- C permission cannot bypass lock through the native raw descriptor path.
HVM.Round={CanInteract=function()return false end}
for _,name in ipairs({'keepupright_stop','bone_manipulate_end','remove'}) do
 packet(name,damaged);assert(originalCalls==1 and reads==0 and not damaged.removed)
end
assert(hook.Run('CanEditVariable',own,p)==false)
HVM.Round=nil
HVM.AdminDuty={IsSuspended=function()return false end,IsAdministrative=function()return true end,
 IsRestricted=function()return jail end,IsAuthorizedDuty=function()return not revoke end}
jail=true;packet('bone_manipulate_end',damaged);assert(originalCalls==1 and reads==0)
jail=false;revoke=true;packet('bone_manipulate_end',damaged);assert(originalCalls==1 and reads==0)
revoke=false;HVM.AdminDuty=nil
''')
load("access/sv_contextmenu.lua") # AutoRefresh keeps original native receiver, not stale wrapper.
lua.execute(r'''
hook.Run('OnReloaded');packet('keepupright_stop',nil);assert(originalCalls==2)
p.context=false;packet('keepupright_stop',nil);assert(originalCalls==2)
SERVER=false;CLIENT=true
local met={}
function met:IsVisible() return self.visible end
function met:SetVisible(v) self.visible=v end
function met:SetMouseInputEnabled(v) self.mouse=v end
function met:SetKeyboardInputEnabled(v) self.keyboard=v end
function met:SetHangOpen(v) self.hang=v end
function met:SetPos(x,y) self.x,self.y=x,y end
function met:SetSize(w,h) self.w,self.h=w,h end
function met:GetWide() return self.w end
function met:GetTall() return self.h end
function met:SetWorldClicker(v) self.world=v end
function met:MakePopup() self.popup=true end
function met:GetChildren() return self.children end
function met:GetParent() return self.parent end
function met:Remove() self.removed=true;for _,p in ipairs(self.children) do p:Remove() end end
function met:RestoreControlPanel() self.OldParent=nil;self.restored=true end
function met:Close() self.visible=false;self:RestoreControlPanel() end
function panel() return setmetatable({visible=true,children={}}, {__index=met}) end
g_ContextMenu=panel()
oldNative=g_ContextMenu;oldEditor=panel();oldNative.children={oldEditor}
oldNative.OldParent=panel();oldNative.keyboard=true;oldNative.hang=true
g_SpawnMenu=panel()
menubar={Control=panel()};bar=menubar.Control;bar.parent=g_SpawnMenu;bar.Menus={one=panel()}
function menubar.ParentTo(p) bar.parent=p;bar.visible=true end
function CreateContextMenu()
 if hook.Run('ContextMenuEnabled')==false then return end
 g_ContextMenu=panel();g_ContextMenu.visible=false
end
vgui={Create=function(kind) assert(kind=='EditablePanel');return panel() end}
function ScrW() return 1920 end
function ScrH() return 1080 end
toggle=false
function GetConVar() return {GetBool=function() return toggle end} end
gui={ScreenToVector=function(x,y) return x+y end}
input={GetCursorPos=function() return 2,3 end}
pressed,released=0,0
hook.Add('GUIMousePressed','test',function(key,vec) assert(key==9 and vec==5);pressed=pressed+1 end)
hook.Add('GUIMouseReleased','test',function(key,vec) assert(key==9 and vec==5);released=released+1 end)
concommand={Add=function() end}
closed=0;function CloseDermaMenus() closed=closed+1 end
nativeMenus=0;properties.OpenEntityMenu=function() nativeMenus=nativeMenus+1 end
optionCount=0;function DermaMenu()
 local menu={}
 function menu:AddOption(label,click)
  optionCount=optionCount+1;lastClick=click;assert(label=='#remove');return {SetImage=function() end}
 end
 function menu:Open() end
 return menu
end
''')
load("classes/sh_permissions.lua")
load("access/cl_contextmenu.lua")
lua.execute(r'''
assert(hook.Run('ContextMenuShowTool')==false and hook.Run('ContextMenuEnabled')==false)
assert(not g_ContextMenu and oldNative.removed and oldEditor.removed and oldNative.restored)
assert(not bar.visible and not bar.mouse and not bar.Menus.one.visible)
assert(hook.Run('ContextMenuOpen')==false)
local interaction=HVM.ContextMenu.Interaction
assert(interaction and interaction.world and interaction.popup and interaction.mouse and not interaction.keyboard)
assert(interaction.w==1920 and interaction.h==1080 and #interaction.children==0 and not g_ContextMenu)
interaction:OnMousePressed(9);interaction:OnMouseReleased(9);assert(pressed==1 and released==1)
hook.Run('ContextMenuClosed');assert(interaction.removed and not HVM.ContextMenu.Interaction)
toggle=true;hook.Run('ContextMenuOpen');interaction=HVM.ContextMenu.Interaction
hook.Run('ContextMenuOpen');assert(interaction.removed and not HVM.ContextMenu.Interaction);toggle=false
local own=prop(p,false);local otherProp=prop(other,false);local damaged=prop(p,true)
properties.OpenEntityMenu(otherProp);properties.OpenEntityMenu(damaged)
assert(optionCount==0 and nativeMenus==0)
properties.OpenEntityMenu(own);assert(optionCount==1)
own.nwlocked=true;lastClick();assert(nativeActions==0);own.nwlocked=false
lastClick();assert(nativeActions==1)
-- Permission C independently grants native C even without Q override.
p.context=true;p.override=false;p.utilities=false;now=1;hook.Run('Think')
assert(g_ContextMenu and hook.Run('ContextMenuShowTool')==nil and hook.Run('ContextMenuOpen')==nil)
g_ContextMenu.visible=true;menubar.ParentTo(g_ContextMenu)
assert(bar.visible and bar.mouse)
properties.OpenEntityMenu(otherProp);assert(nativeMenus==1)
local revokedNative=g_ContextMenu;local editor=panel();revokedNative.children={editor}
p.context=false;now=2;hook.Run('Think')
assert(not g_ContextMenu and revokedNative.removed and editor.removed and closed>=2)
g_SpawnMenu.visible=true;menubar.ParentTo(g_SpawnMenu);assert(not bar.visible)
p.override=true;p.utilities=true;now=3;hook.Run('Think');assert(bar.visible and not g_ContextMenu)
p.context=true;now=4;hook.Run('Think');assert(g_ContextMenu)
''')
load("access/cl_contextmenu.lua")
lua.execute(r'''
properties.OpenEntityMenu(prop(other,false));assert(nativeMenus==2)
-- reconnect: new panel and local ordinary rank, menus restored only for admins.
p.context=false;p.override=false;p.utilities=false;g_ContextMenu=panel()
local reconnectNative=g_ContextMenu;hook.Run('ContextMenuOpened')
assert(not g_ContextMenu and reconnectNative.removed)
assert(hook.Run('ContextMenuOpen')==false and IsValid(HVM.ContextMenu.Interaction))
hook.Run('ContextMenuClosed');assert(not HVM.ContextMenu.Interaction)
''')
print("PASS: C-menu/panels/rank/reconnect, own healthy prop only, authoritative direct property packets, native SAM/admin path, reload")
