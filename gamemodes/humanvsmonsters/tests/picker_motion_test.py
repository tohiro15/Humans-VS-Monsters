"""Lua 5.1 mock: panel identity, bounded movement, model retry and clipping state.

This does not validate GMod's renderer or actual model resources.
"""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
CLIENT=true
function noop() end
function Color(r,g,b,a) return {r=r,g=g,b=b,a=a or 255} end
color_white=Color(255,255,255)
function IsValid(x) return type(x)=='table' and not x.invalid end
function isstring(x) return type(x)=='string' end
local vm={}
vm.__add=function(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
vm.__mul=function(a,b) return Vector(a.x*b,a.y*b,a.z*b) end
function Vector(x,y,z) return setmetatable({x=x,y=y,z=z},vm) end
Angle=Vector
now=0
function RealTime() return now end
CurTime=RealTime
function FrameTime() return 1/60 end
function Lerp(t,a,b) return a+(b-a)*t end
function ScrW() return 1280 end
function ScrH() return 720 end
TOP=1 BOTTOM=2 FILL=3 NODOCK=0
TEXT_ALIGN_CENTER=1 TEXT_ALIGN_LEFT=0 TEXT_ALIGN_RIGHT=2 BOX_FRONT=0
KEY_M=50 KEY_ESCAPE=70
surface={CreateFont=noop,PlaySound=noop,SetFont=noop,GetTextSize=function(s) return #s*7 end}
gui={EnableScreenClicker=noop}
draw={}
hook={Add=noop,Remove=noop}
concommand={Add=noop}
function Material() return {IsError=function() return true end} end
net={receivers={},Receive=function(n,f) net.receivers[n]=f end,
 ReadBool=function() return true end,ReadVector=function() return Vector(0,0,0) end,
 ReadFloat=function() return 75 end}
controls={}
local methods={}
function methods:SetSize(w,h) self.w,self.h=w,h end
function methods:SetTall(h) self.h=h end
function methods:SetPos(x,y) self.x,self.y=x,y end
function methods:GetWide() return self.w or 400 end
function methods:GetTall() return self.h or 400 end
function methods:SetText(s) self.text=s end
function methods:SetVisible(v) self.visible=v end
function methods:SetModel(s) self.model=s;self.modelCalls=(self.modelCalls or 0)+1 end
function methods:GetEntity() return self.entity end
function methods:IsHovered() return false end
function methods:Remove()
 self.invalid=true
 for _,p in ipairs(controls) do if p.parent==self then p:Remove() end end
end
function methods:Clear()
 for _,p in ipairs(controls) do if p.parent==self then p:Remove() end end
end
vgui={Create=function(kind,parent)
 local p=setmetatable({kind=kind,parent=parent,visible=true,invalid=false,modelCalls=0},{__index=function(_,k)
  if k:sub(1,3)=='HVM' or k=='entity' then return nil end
  return methods[k] or noop
 end})
 controls[#controls+1]=p
 return p
end}
local side={ID=1,Name='Humans',Model='models/player/kleiner.mdl',Color=Color(80,140,200)}
local classes={}
for i=1,4 do classes[i]={ID='class'..i,Name='Class '..i,Description='Description '..i,
 Model='models/player/kleiner.mdl',Abilities={}} end
HVM={Config={UI={Sounds={},TeamPicker={},Theme={Text=color_white,Muted=color_white},Fonts={}}},
 UI={},Constants={Team={MONSTERS=2}},Teams={Messages={OPEN='open',UPDATE='update',
 REJECTED='reject',CHOSEN='chosen',CLOSED='closed'},List=function() return {side} end,
 GetConfig=function() return side end,ReadPickerState=noop},Classes={
 ReadManifest=noop,List=function() return classes end,
 PreviewModel=function(c) return c.Model end}}
function tick(dt)
 now=now+dt
 for _,p in ipairs(controls) do
  if not p.invalid and p.visible and rawget(p,'Think') then p:Think() end
 end
end
function find(key,value)
 for i=#controls,1,-1 do
  local p=controls[i]
  if not p.invalid and rawget(p,key)==value then return p end
 end
 error('missing '..key..' '..tostring(value))
end
''')
for path in (ROOT / "ui/cl_theme.lua", ROOT / "ui/cl_team_picker.lua"):
    text = path.read_text("utf-8-sig")
    lua.execute("assert(loadstring(...))", text)
    lua.execute(text)
lua.execute(r'''
net.receivers.open()
find('HVMSideID',1):DoClick()
local first,second,third=find('HVMClassID','class1'),find('HVMClassID','class2'),find('HVMClassID','class3')
local left,right=find('HVMDirection',-1),find('HVMDirection',1)
assert(not left.visible and right.visible)
assert(first.HVMLayout.open==1 and second.HVMLayout.open==0)
local x1,x2=first.x,second.x
right:DoClick()
tick(0.15)
assert(first.x<x1 and second.x<x2)
assert(first.HVMLayout.open>0 and first.HVMLayout.open<1)
assert(second.HVMLayout.open>0 and second.HVMLayout.open<1)
tick(0.16)
assert(find('HVMClassID','class1')==first and find('HVMClassID','class2')==second)
assert(first.HVMLayout.open==0 and second.HVMLayout.open==1)
assert(left.visible and right.visible)
-- Previous moves the actual existing panels right, without rebuilding them.
x1,x2=first.x,second.x
left:DoClick();tick(0.15)
assert(first.x>x1 and second.x>x2)
tick(0.16)
assert(not left.visible and first.HVMLayout.open==1)
left:DoClick();tick(0.31)
assert(first.HVMLayout.open==1) -- no wrap even if hidden callback is invoked
for i=1,3 do right:DoClick();tick(0.31) end
assert(not right.visible and left.visible)
right:DoClick();tick(0.31)
assert(find('HVMClassID','class4').HVMLayout.open==1)
-- Actual PreviewModel path is retained; missing model retries are bounded.
local preview
for _,p in ipairs(controls) do
 if p.parent==first and p.kind=='DModelPanel' then preview=p end
end
assert(preview.model=='models/player/kleiner.mdl')
for i=1,12 do now=now+1;preview:Think() end
assert(preview.modelCalls==9 and preview.HVMModelTries==8)
preview.entity={GetModel=function() return preview.model end,
 GetRenderBounds=function() return Vector(-10,-10,0),Vector(10,10,70) end}
preview:Think()
assert(not preview.HVMModelPending)
find('HVMClassID','class4'):DoClick()
assert(HVM.TeamPicker.Stage=='details')
assert(find('HVMAbilityDescription',true))
assert(find('HVMDeploy',true) and find('HVMBack',true))
''')
print("PASS: Lua 5.1 stable bounded carousel, both motion directions, model retry and details markers")

