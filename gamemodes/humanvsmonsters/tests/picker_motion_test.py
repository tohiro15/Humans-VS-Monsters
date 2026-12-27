"""Lua 5.1 mock: panel identity, bounded movement, model retry and clipping state.

This does not validate GMod's renderer or actual model resources.
"""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
lua = LuaRuntime(unpack_returned_tuples=True)
lua.globals().py_utf8_len = len
lua.globals().py_utf8_sub = lambda text, start, end: text[int(start)-1:int(end)]
lua.execute(r'''
CLIENT=true
function noop() end
function Color(r,g,b,a) return {r=r,g=g,b=b,a=a or 255} end
color_white=Color(255,255,255)
utf8={len=function(s) return py_utf8_len(s) end,sub=function(s,a,b) return py_utf8_sub(s,a,b) end}
function IsValid(x) return type(x)=='table' and not x.invalid end
function isstring(x) return type(x)=='string' end
function istable(x) return type(x)=='table' end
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
function ScrW() return screenW or 1280 end
function ScrH() return screenH or 720 end
TOP=1 BOTTOM=2 FILL=3 NODOCK=0
TEXT_ALIGN_CENTER=1 TEXT_ALIGN_LEFT=0 TEXT_ALIGN_RIGHT=2 BOX_FRONT=0
KEY_F2=51 KEY_M=50 KEY_ESCAPE=70 KEY_LEFT=71 KEY_RIGHT=72
local fontSizes,currentFont={},16
surface={CreateFont=function(name,data) fontSizes[name]=data.size end,PlaySound=noop,
 SetFont=function(name) currentFont=fontSizes[name] or 16 end,
 GetTextSize=function(s) return py_utf8_len(s)*currentFont*0.52,currentFont+4 end}
gui={EnableScreenClicker=noop}
draw={}
hook={events={}}
function hook.Add(event,key,fn)hook.events[event]=hook.events[event] or {};hook.events[event][key]=fn end
function hook.Remove(event,key)if hook.events[event] then hook.events[event][key]=nil end end
concommand={Add=noop}
function Material(path) return {path=path,IsError=function() return path~='vgui/gradient-d' end} end
net={receivers={},Receive=function(n,f) net.receivers[n]=f end,
 ReadBool=function() return canCloseRead~=false end,ReadVector=function() return Vector(0,0,0) end,
 ReadFloat=function() return 75 end}
sentChoices=0
net.Start=function(name) sentMessage=name;writtenStrings={} end net.WriteUInt=function(n,bits) if bits==32 then sentNonce=n end end net.WriteString=function(v)writtenStrings[#writtenStrings+1]=v end
sentReady=0
net.SendToServer=function() if sentMessage=="ready" then sentReady=sentReady+1 else sentChoices=sentChoices+1 end end
function LocalPlayer() return {Team=function() return 1 end,
 GetNW2String=function(_,key,default)
  if key=='HVM.Class' then return 'class4' end
  if key=='HVM.Ability.1' then return 'strike' end
  return default
 end} end
controls={}
local methods={}
function methods:SetSize(w,h) self.w,self.h=w,h end
function methods:SetTall(h) self.h=h end
function methods:SetPos(x,y) self.x,self.y=x,y;self.posChanges=(rawget(self,'posChanges') or 0)+1 end
function methods:SetMouseInputEnabled(v) self.mouseEnabled=v end
function methods:SetEnabled(v) self.enabled=v end
function methods:IsEnabled() return rawget(self,'enabled')~=false end
function methods:SetDoubleClickingEnabled(v) self.doubleClicking=v end
function methods:SetZPos(v) self.z=v end
function methods:PhysicalClick()
 -- Model the stock DLabel's default double-click interception.
 if self.mouseEnabled==false or self.invalid then return end
 local last=rawget(self,'lastClick')
 if self.doubleClicking~=false and last and now-last<0.2 then self:DoDoubleClick();return end
 self.lastClick=now
 self:DoClick()
end
function methods:GetWide() return self.w or 400 end
function methods:GetTall() return self.h or 400 end
function methods:SetText(s) self.text=s end
function methods:Dock(dock) self.dock=dock end
function methods:SetVisible(v) self.visible=v end
function methods:SetAlpha(v) self.alpha=v end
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
classes[2].Name='Существо с просёлочной дороги'
classes[4].Abilities={{ID='strike',Name='Удар',Description='Ближняя атака.',Options={
 {ID='strike',Name='Удар'},{ID='heavy',Name='Тяжёлый удар'},{ID='locked',Name='Закрыто',Locked=true}}}}
classes[4].Controls={{ID='fixed',Name='Фиксированная кнопка',Key='R',Description='Кнопка аддона.'}}
HVM={Config={Rounds={Roles={RevealSeconds=3,ReadyGraceSeconds=8}},UI={Sounds={},TeamPicker={},Theme={Text=color_white,Muted=color_white},Fonts={}}},
 UI={},Constants={Team={HUMANS=1,MONSTERS=2}},Teams={Messages={OPEN='open',UPDATE='update',
 REJECTED='reject',CHOSEN='chosen',CLOSED='closed',CHOOSE='choose',READY='ready',DECLINE='decline',ASSIGN_ACCEPTED='accepted',CLOSE_REQUEST='close'},List=function() return {side} end,
 GetConfig=function(id) return id==2 and {ID=2,Name="Monsters",Color=Color(200,40,40)} or side end,ReadPickerState=function(p) p.AllowedSide=allowedSide or 1;p.Nonce=nonceRead or 0;p.SelectionEnds=p.AllowedSide==2 and now+(readyRead and 30 or 11) or 0;p.SelectionReady=readyRead==true;p.CanJoinMonsters=freeMonsterAllowed==true end},Classes={
 ReadManifest=noop,List=function(id) return id==2 and {{ID="assigned",Name="Assigned monster",Description="Assigned",Model="models/player/kleiner.mdl",Abilities={}}} or classes end,
 PreviewModel=function(c) return c.Model end}}
function HVM.Classes.Get(id) for _,team in ipairs({1,2}) do for _,class in ipairs(HVM.Classes.List(team)) do if class.ID==id then return class end end end end
function HVM.Classes.ActionHints(c)
 local result={}
 for slot,a in ipairs(c.Abilities or {}) do result[#result+1]={Slot=slot,Ability=a} end
 for _,a in ipairs(c.Controls or {}) do result[#result+1]={Ability=a} end
 return result
end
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
theme_config = lua.execute((ROOT / "config/ui/theme.lua").read_text("utf-8-sig"))
lua.globals().HVM.Config.UI.Fonts = theme_config.Fonts
for key in ("Background", "Surface", "Raised", "Border", "Danger"):
    lua.globals().HVM.Config.UI.Theme[key] = theme_config.Theme[key]
for path in (ROOT / "core/sh_assets.lua", ROOT / "ui/cl_theme.lua", ROOT / "ui/cl_components.lua", ROOT / "ui/cl_icons.lua", ROOT / "ui/cl_team_picker.lua"):
    text = path.read_text("utf-8-sig")
    lua.execute("assert(loadstring(...))", text)
    lua.execute(text)
lua.execute(r'''
net.receivers.open()
-- The class-only picker must not reproduce decorative vertical grids or stepped
-- horizontal shading. Assert its actual Paint callbacks emit one base tint
-- and one native continuous gradient quad (stencil itself tested below).
do
 local oldBrand,oldSteps,oldRounded=HVM.UI.DrawBrand,HVM.UI.DrawPickerSteps,HVM.UI.RoundedImage
 local rects,quads={},{}
 surface.SetDrawColor=noop
 surface.DrawRect=function(...) rects[#rects+1]={...} end
 surface.SetMaterial=function(m) currentMaterial=m end
 surface.DrawTexturedRect=function(...) quads[#quads+1]={material=currentMaterial,coords={...}} end
 draw.SimpleText=noop;draw.RoundedBox=noop
 HVM.UI.DrawBrand=noop;HVM.UI.DrawPickerSteps=noop
 HVM.UI.RoundedImage=function(_,_,_,_,_,fn)fn()end
 HVM.TeamPicker.Frame:Paint(2048,864)
 assert(#rects==1 and rects[1][3]==2048 and rects[1][4]==864 and #quads==0)
 -- No client-side team controls or role-switch cards are constructed.
 for _,panel in ipairs(controls) do assert(not rawget(panel,"HVMSideID")) end
 assert(HVM.TeamPicker.Stage=="classes" and HVM.TeamPicker.SelectedTeam==1)
 HVM.UI.DrawBrand,HVM.UI.DrawPickerSteps,HVM.UI.RoundedImage=oldBrand,oldSteps,oldRounded
end
local first,second,third=find('HVMClassID','class1'),find('HVMClassID','class2'),find('HVMClassID','class3')
local left,right=find('HVMDirection',-1),find('HVMDirection',1)
assert(left.visible and right.visible and second.HVMLayout.open==1) -- middle of four is #2
assert(first.HVMHitbox.mouseEnabled and second.HVMHitbox.mouseEnabled and second.HVMHitbox.doubleClicking==false)
assert(second.HVMHitbox.w==second.w and second.HVMHitbox.h==second.h and second.HVMHitbox.z==30)
assert(not find('HVMClassID','class4').HVMHitbox.mouseEnabled) -- hidden peripheral cards cannot eat input
local oldPos=second.posChanges;tick(0.01);assert(second.posChanges==oldPos) -- settled geometry stays stable
for _,p in ipairs(controls) do
 assert(not (not p.invalid and type(p.text)=='string' and p.text:match('^%d+ / %d+$')))
end
HVM.TeamPicker.Frame:OnKeyCodePressed(KEY_LEFT);tick(0.31)
assert(not left.visible and right.visible)
assert(first.HVMLayout.open==1 and second.HVMLayout.open==0)
assert(first.HVMTitleFont=='HVM.UI.CardTitle.18' and second.HVMTitleFont=='HVM.UI.CardTitle.20')
assert(second.HVMTitleHeight>25) -- long side title reserves multiple lines
local name=find('HVMClassTitle',true)
for _,p in ipairs(controls) do
 if p.parent==second and rawget(p,'HVMClassTitle') then name=p end
end
assert(name.y>=second.HVMArtHeight+12 and name.y+name.h<=second.h)
surface.SetFont(second.HVMTitleFont)
for line in name.text:gmatch('[^\n]+') do assert(surface.GetTextSize(line)<=second.HVMTitleWidth) end
local x1,x2=first.x,second.x
HVM.TeamPicker.Frame:OnKeyCodePressed(KEY_RIGHT)
tick(0.15)
assert(first.x<x1 and second.x<x2)
assert(first.HVMLayout.open>0 and first.HVMLayout.open<1)
assert(second.HVMLayout.open>0 and second.HVMLayout.open<1)
assert(third.HVMEdgeAlpha>0 and third.HVMEdgeAlpha<255)
for _,p in ipairs(controls) do
 if p.parent==third and p.kind=='DModelPanel' then assert(p.alpha==third.HVMEdgeAlpha) end
end
tick(0.16)
assert(find('HVMClassID','class1')==first and find('HVMClassID','class2')==second)
assert(first.HVMLayout.open==0 and second.HVMLayout.open==1)
assert(first.HVMTitleFont=='HVM.UI.CardTitle.20' and second.HVMTitleFont=='HVM.UI.CardTitle.18')
assert(left.visible and right.visible)
-- Previous moves the actual existing panels right, without rebuilding them.
x1,x2=first.x,second.x
left:DoClick();tick(0.15)
assert(first.x>x1 and second.x>x2)
assert(third.visible and third.HVMEdgeAlpha>0 and third.HVMEdgeAlpha<255)
tick(0.16)
assert(not left.visible and first.HVMLayout.open==1)
assert(third.HVMEdgeAlpha==0 and not third.visible)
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
-- Real configured alternatives are visible and update the submitted selection.
find('HVMAbilityOption','heavy'):DoClick()
assert(HVM.TeamPicker.SelectedAbilities[1]=='heavy')
-- Narrow cards retain their glyph, key, selected option and cached text.
local slot,option=find('HVMAbilitySlot',1),find('HVMAbilityOption','heavy')
local oldFit,oldIcon,oldAngular,oldText,oldRect=HVM.UI.FitText,HVM.UI.DrawAbilityIcon,HVM.UI.AngularPanel,draw.SimpleText,surface.DrawRect
local fits,icons=0,0
HVM.UI.FitText=function(...)fits=fits+1;return oldFit(...)end
HVM.UI.DrawAbilityIcon=function(id,x,y,sz)assert(id=='heavy' and sz==28);icons=icons+1 end
HVM.UI.AngularPanel=noop;surface.DrawRect=noop;draw.SimpleText=noop
slot:Paint(250,54);option:Paint(250,68)
local initialFits=fits
assert(initialFits>0 and icons==2)
for i=1,120 do slot:Paint(250,54);option:Paint(250,68) end
assert(fits==initialFits and icons==242)
slot:Paint(330,54);assert(fits>initialFits)
HVM.UI.FitText,HVM.UI.DrawAbilityIcon,HVM.UI.AngularPanel,draw.SimpleText,surface.DrawRect=oldFit,oldIcon,oldAngular,oldText,oldRect
find('HVMAbilityOption','locked'):DoClick()
assert(HVM.TeamPicker.SelectedAbilities[1]=='heavy')
-- A changed loadout requires an explicit confirmation; cancel sends nothing.
find('HVMDeploy',true):DoClick()
assert(sentChoices==0 and find('HVMConfirmation',true))
local modal=find('HVMConfirmation',true)
assert(modal.x==0 and modal.y==0 and modal.w==ScrW() and modal.h==ScrH())
assert(rawget(modal,'dock')==nil) -- ignore the owner's DFrame title/border docking padding
find('HVMConfirmCancel',true):DoClick()
assert(sentChoices==0 and HVM.TeamPicker.Stage=='details')
find('HVMDeploy',true):DoClick()
find('HVMConfirmAccept',true):DoClick()
assert(sentChoices==1)
-- Fixed controls get descriptions, but never become selectable network slots.
find('HVMAbilitySlot',2):DoClick()
assert(HVM.TeamPicker.OpenAbilitySlot==2 and HVM.TeamPicker.SelectedAbilities[2]==nil)
find('HVMBack',true):DoClick()
assert(find('HVMClassID','class4').HVMLayout.open==1) -- preserve cursor on return
HVM.Classes.List()[4]=nil
net.receivers.open()
assert(find('HVMClassID','class2').HVMLayout.open==1) -- three classes start at #2 too
-- Reproduce the user's quick Builder/Fighter-style selection: click a side
-- card, then the same card again within the stock 0.2s double-click window
-- and before its 0.30s animation completes. The second opens its details.
local quick=find('HVMClassHitbox','class1')
quick:PhysicalClick();assert(HVM.TeamPicker.Stage=='classes')
tick(0.08);quick:PhysicalClick()
assert(HVM.TeamPicker.Stage=='details' and HVM.TeamPicker.SelectedClass=='class1' and sentChoices==1)
find('HVMBack',true):DoClick()
local other=find('HVMClassHitbox','class2')
other:PhysicalClick();tick(0.08);other:PhysicalClick()
assert(HVM.TeamPicker.Stage=='details' and HVM.TeamPicker.SelectedClass=='class2')
find('HVMBack',true):DoClick()
local quickAgain=find('HVMClassHitbox','class1')
quickAgain:PhysicalClick();tick(0.08);quickAgain:PhysicalClick()
assert(HVM.TeamPicker.Stage=='details' and HVM.TeamPicker.SelectedClass=='class1')
-- Obsolete callbacks from the destroyed card cannot reopen or change detail.
other:DoClick()
assert(HVM.TeamPicker.SelectedClass=='class1' and sentChoices==1)

screenW,screenH=640,480
net.receivers.open()
local narrow=find('HVMClassID','class2')
for _,p in ipairs(controls) do
 if p.parent==narrow and rawget(p,'HVMClassTitle') then
  assert(p.y>=narrow.HVMArtHeight+12 and p.y+p.h<=narrow.h)
 end
end

-- Entrance appears once and is complete before a repeat open.
-- before a repeat open. Resize does not restart this connection's animation.
HVM.TeamPicker.HasSeenIntro=nil
canCloseRead=false
net.receivers.open()
assert(find('HVMIntroContent',true).alpha==0)
assert(HVM.TeamPicker.Stage=='classes')
tick(0.25)
assert(find('HVMIntroContent',true).alpha==0)
tick(0.4)
assert(find('HVMIntroContent',true).alpha>0 and find('HVMIntroContent',true).alpha<255)
tick(0.5)
assert(find('HVMIntroContent',true).alpha==255)
assert(HVM.TeamPicker.Stage=='classes')
net.receivers.open()
assert(find('HVMIntroContent',true).alpha==255)
assert(HVM.UI.CarouselAlpha(-2,1.02,1.9)==0 and HVM.UI.CarouselAlpha(1,1.02,1.9)==255)
-- Logo uses one static large font and a balanced matrix stack, not one font per size.
local drawn,stack=0,0
local clippingDisabled=false
function DisableClipping(value)
 local old=clippingDisabled;clippingDisabled=value;return old
end
draw.SimpleText=function()
 assert(clippingDisabled) -- VGUI clips negative local text coordinates before the matrix
 drawn=drawn+1
end
function Matrix() return {Translate=noop,Scale=noop} end
cam={PushModelMatrix=function(_,multiply) assert(multiply);stack=stack+1 end,
 PopModelMatrix=function() stack=stack-1 end}
assert(HVM.UI.BrandScale(0)==1 and HVM.UI.BrandScale(1)<1)
HVM.UI.DrawBrand(320,120,'HVM.UI.IntroBrand',HVM.UI.BrandScale(1))
assert(drawn==6 and stack==0 and not clippingDisabled)
clippingDisabled=true
HVM.UI.DrawBrand(320,120,'HVM.UI.IntroBrand',HVM.UI.BrandScale(0.5))
assert(drawn==12 and stack==0 and clippingDisabled)
clippingDisabled=false
HVM.UI.DrawBrand(320,120,'HVM.UI.IntroBrand',1)
assert(drawn==18 and stack==0 and not clippingDisabled)
assert(HVM.UI.EdgeVeil==nil) -- no striped darkening layer; only card alpha remains
-- Geometric stencil has cut-out corners, unlike textured RoundedBox masks.
local polygon
draw.NoTexture=function() noTexture=true end
draw.RoundedBox=function() error('textured mask must not be used') end
surface.SetDrawColor=noop
surface.DrawPoly=function(points) assert(noTexture);polygon=points end
STENCIL_ALWAYS=1 STENCIL_EQUAL=2 STENCIL_REPLACE=3 STENCIL_KEEP=4
render={ClearStencil=noop,SetStencilEnable=function(v) stencilEnabled=v end,
 SetStencilWriteMask=noop,SetStencilTestMask=noop,SetStencilReferenceValue=noop,
 SetStencilCompareFunction=function(v) compare=v end,SetStencilPassOperation=noop,
 SetStencilFailOperation=noop,SetStencilZFailOperation=noop,
 OverrideColorWriteEnable=function(v) colorOverride=v end}
HVM.UI.RoundedImage(10,0,0,100,80,function()
 assert(stencilEnabled and compare==STENCIL_EQUAL and not colorOverride)
end)
assert(not stencilEnabled and #polygon==36)
local function inside(x,y)
 for i,a in ipairs(polygon) do
  local b=polygon[i%#polygon+1]
  if (b.x-a.x)*(y-a.y)-(b.y-a.y)*(x-a.x)<-0.0001 then return false end
 end
 return true
end
assert(inside(50,40) and inside(50,1))
assert(not inside(1,1) and not inside(99,1) and not inside(99,79) and not inside(1,79))
''')
print("PASS: Lua 5.1 bounded carousel, wrapped animated titles, model retry, ability options and geometric stencil")
lua.execute(r'''
-- Text helpers measure full paragraphs, but summaries reserve complete lines.
local long=string.rep('Очень длинное описание монстра. ',30)
local flow=HVM.UI.FlowLabel(nil,long,'Body',color_white,18)
flow:PerformLayout(160)
assert(flow.h>68 and flow.text:find('\n'))
local summary=HVM.UI.BoundedText(long,'HVM.UI.Body',160,40)
local _,height=HVM.UI.WrapText(summary,'HVM.UI.Body',160)
assert(height<=40 and summary:sub(-#'…')=='…')
assert(HVM.UI.BoundedText(long,'HVM.UI.Body',160,1)=='')
-- Poses select the addon idle after model creation and continue advancing it.
ACT_IDLE=1
local resetCount,frames=0,0
local ent={GetModel=function() return 'model.mdl' end,
 GetSequence=function(self) return self.sequence end,
 LookupSequence=function(_,name) return name=='idle2' and 0 or -1 end,
 ResetSequence=function(self,seq) assert(seq==0);self.sequence=seq;resetCount=resetCount+1 end,
 SetCycle=function(_,n) assert(n==0) end,SetPlaybackRate=function(_,rate) assert(rate==1) end,
 SetAngles=function(_,angle) lastYaw=angle.y end}
local preview={RunAnimation=function() frames=frames+1 end}
HVM.UI.ModelPose(preview,{Preview={Sequence='idle2',Yaw=-78}},12)
preview:LayoutEntity(ent);preview:LayoutEntity(ent)
assert(resetCount==1 and frames==2 and lastYaw==-78) -- valid sequence zero is retained
scripted_ents={GetMember=function(_,key) if key=='IdleAnimation' then return 'idle2' end end}
HVM.UI.ModelPose(preview,{EntityClass='fixture'},38)
preview.HVMPoseEntity=nil
preview:LayoutEntity(ent)
assert(resetCount==2 and lastYaw==38)
local other={GetModel=function() return 'other.mdl' end,GetSequence=function(self) return self.sequence end,
 LookupSequence=function() return -1 end,SelectWeightedSequence=function() return 7 end,
 ResetSequence=function(self,seq) assert(seq==7);self.sequence=seq end,SetCycle=noop,SetPlaybackRate=noop,SetAngles=noop}
preview:LayoutEntity(other) -- changed entity and activity fallback
local delayed={GetModel=function() return 'delayed.mdl' end,GetSequence=function(self) return self.sequence end,
 LookupSequence=function(self,name) return self.loaded and name=='idle2' and 4 or -1 end,
 SelectWeightedSequence=function() return -1 end,
 ResetSequence=function(self,seq) assert(seq==4);self.sequence=seq end,
 SetCycle=noop,SetPlaybackRate=noop,SetAngles=noop}
HVM.UI.ModelPose(preview,{Preview={Sequence='idle2'}},12)
preview:LayoutEntity(delayed);assert(not delayed.sequence)
delayed.loaded=true;now=now+0.11;preview:LayoutEntity(delayed)
assert(delayed.sequence==4);preview:LayoutEntity(delayed);assert(preview.HVMPoseState.ready)
-- Small portraits advance cycle/bones independently of the DModelPanel's
-- automatic animation, so a sequence-zero reference pose is not cached.
local tiny={GetModel=function() return 'huggy.mdl' end,GetSequence=function(self) return self.sequence end,
 LookupSequence=function(_,name) return name=='idle2' and 4 or -1 end,
 SequenceDuration=function() return 2 end,
 ResetSequence=function(self,seq) self.sequence=seq;self.resets=(self.resets or 0)+1 end,
 SetCycle=function(self,n) self.cycle=n end,SetPlaybackRate=function(self,n) self.rate=n end,
 SetAngles=noop,InvalidateBoneCache=function(self) self.invalidations=(self.invalidations or 0)+1 end,
 SetupBones=function(self) self.bones=(self.bones or 0)+1 end}
HVM.UI.ModelPose(preview,{Preview={Sequence='idle2'}},12,function() end)
preview:LayoutEntity(tiny)
assert(tiny.sequence==4 and tiny.cycle>0 and tiny.bones==1 and tiny.rate==0)
preview:LayoutEntity(tiny);assert(tiny.resets==1 and tiny.bones==1)
local cycle=tiny.cycle
now=now+0.12;preview:LayoutEntity(tiny)
assert(tiny.bones==2 and tiny.cycle>cycle and tiny.resets==1)
local live={GetModel=function() return 'huggy.mdl' end,GetSequence=function() return 7 end,
 GetSequenceName=function() return 'live_idle' end,GetCycle=function() return 0.41 end}
tiny.LookupSequence=function(_,name) return name=='live_idle' and 7 or name=='idle2' and 4 or -1 end
HVM.UI.ModelPose(preview,{Preview={Sequence='idle2',PortraitLive=true}},12,function() return live end)
preview:LayoutEntity(tiny)
assert(tiny.sequence==7 and math.abs(tiny.cycle-0.41)<0.0001)
''')
print("PASS: full flowing descriptions, bounded UTF-8 summaries, explicit/addon idle poses and sequence-zero handling")
lua.globals().HVM.Config.UI.Sounds=lua.execute((ROOT/"config/ui/sounds.lua").read_text("utf-8-sig"))
lua.execute(r'''
played={}
function EyePos() return {} end
function math.Clamp(x,a,b) return math.max(a,math.min(b,x)) end
sound={Play=function(path,_,level,pitch,volume) played[#played+1]={path=path,volume=volume} end}
screenW,screenH=1280,720;canCloseRead=true
net.receivers.open()
local function audible(button)
 tick(0.31)
 local n=#played
 button:OnCursorEntered();button:OnCursorEntered()
 assert(#played==n+1 and played[n+1].path=='hvm/ui/kenney_hover.wav')
 button:DoClick()
 assert(#played==n+2 and played[n+2].path=='hvm/ui/tactile_click.wav')
end
assert(HVM.TeamPicker.Stage=='classes')
audible(find('HVMDirection',1));tick(0.31)
audible(find('HVMClassHitbox','class3'));assert(HVM.TeamPicker.Stage=='details')
audible(find('HVMBack',true));assert(HVM.TeamPicker.Stage=='classes')
audible(find('HVMClassHitbox','class3'));assert(HVM.TeamPicker.Stage=='details')
local topBack
for _,p in ipairs(controls) do if IsValid(p) and rawget(p,'HVMBack') and rawget(p.parent,'HVMIntroContent') then topBack=p end end
assert(topBack);audible(topBack);assert(HVM.TeamPicker.Stage=='classes')
audible(find('HVMClassHitbox','class3'))
audible(find('HVMDeploy',true));assert(find('HVMConfirmation',true))
audible(find('HVMConfirmCancel',true));assert(HVM.TeamPicker.Stage=='details')
audible(find('HVMDeploy',true))
audible(find('HVMConfirmAccept',true))
-- Separate weapon audio lanes: no rapid scroll spam, no loss of confirm/deny.
tick(0.31)
local n=#played
HVM.UI.PlaySound('WeaponSelectorMove');HVM.UI.PlaySound('WeaponSelectorMove')
HVM.UI.PlaySound('WeaponSelectorSelect');HVM.UI.PlaySound('WeaponSelectorDeny');HVM.UI.PlaySound('WeaponSelectorDeny')
assert(#played==n+3)
assert(played[n+1].path=='hvm/ui/weapon_scroll.wav' and played[n+2].path=='hvm/ui/weapon_select.wav'
 and played[n+3].path=='hvm/ui/weapon_reject.wav')
assert(played[n+1].volume==0.08 and played[n+2].volume==0.135 and played[n+3].volume==0.13)
''')
print("PASS: class-only picker hover/click on arrows, cards, backs and confirmation; weapon sound paths and separate throttles")


lua.execute(r"""
allowedSide,nonceRead=2,98765;canCloseRead=false
local before=sentChoices
net.receivers.open()
assert(HVM.TeamPicker.AllowedSide==2 and HVM.TeamPicker.Nonce==98765 and HVM.TeamPicker.Stage=='classes')
assert(find('HVMIntroContent',true).visible==false)
tick(2.9);assert(find('HVMIntroContent',true).visible==false and sentReady==0)
tick(.2);find('HVMRevealAccept',true):DoClick();assert(not find('HVMIntroContent',true).visible and sentReady==1);readyRead=true;net.receivers.update();tick(.1);assert(find('HVMIntroContent',true).visible)
assert(HVM.TeamPicker.IsAssignedOpen())
local fills={}
local oldColor,oldRect,oldBrand,oldText,oldBox,oldAngular=surface.SetDrawColor,surface.DrawRect,HVM.UI.DrawBrand,draw.SimpleText,draw.RoundedBox,HVM.UI.AngularPanel
surface.SetDrawColor=function(r,g,b,a)fills[#fills+1]=a end
surface.DrawRect=function()end;HVM.UI.DrawBrand=function()end;local timer={};draw.SimpleText=function(text,font,x,y)if font=='HVM.UI.Heading' and text:match('^%d+ с$') then timer={x=x,y=y}end end;HVM.UI.AngularPanel=noop
-- RoundedBox here is the legitimate tab strip, not the earlier tested stencil mask.
draw.RoundedBox=function()end
HVM.TeamPicker.Frame:Paint(2048,864)
assert(fills[1]==255,"assigned picker must hide the game and any lower HUD layers")
assert(timer.y==864-56 and timer.x>2048/2,"assigned deadline is visible in the bottom footer")
surface.SetDrawColor,surface.DrawRect,HVM.UI.DrawBrand,draw.SimpleText,draw.RoundedBox,HVM.UI.AngularPanel=oldColor,oldRect,oldBrand,oldText,oldBox,oldAngular
find('HVMClassID','assigned'):DoClick();find('HVMDeploy',true):DoClick()
assert(sentChoices==before+1 and sentNonce==98765)
find('HVMDeploy',true):DoClick();assert(sentChoices==before+1,"pending submission suppresses duplicate confirmation")
HVM.TeamPicker.Frame:OnKeyCodePressed(KEY_ESCAPE);assert(HVM.TeamPicker.Stage=="details","pending confirmation cannot navigate back")
net.receivers.closed();assert(not HVM.TeamPicker.IsAssignedOpen())
net.receivers.open();assert(find('HVMIntroContent',true).visible==true) -- same nonce does not replay reveal
tick(.1);assert(sentReady==1)
readyRead=false;nonceRead=98766;net.receivers.open();assert(find('HVMIntroContent',true).visible==false)
local oldIcon=HVM.UI.DrawMonsterRevealIcon
local sizes={}
HVM.UI.DrawMonsterRevealIcon=function(x,y,size,tint)sizes[#sizes+1]=size;assert(tint.r>tint.g)end
local oldC,oldR,oldD=surface.SetDrawColor,surface.DrawRect,draw.SimpleText
surface.SetDrawColor=noop;surface.DrawRect=noop;draw.SimpleText=noop
HVM.TeamPicker.Frame:Paint(2048,864);tick(.8);HVM.TeamPicker.Frame:Paint(2048,864)
assert(sizes[2]>sizes[1],"monster icon springs from center")
HVM.UI.DrawMonsterRevealIcon=oldIcon
local polys=0
local oldPoly,oldTexture=surface.DrawPoly,draw.NoTexture
surface.DrawPoly=function(points)polys=polys+1;for _,p in ipairs(points) do assert(p.x>=0 and p.x<=100 and p.y>=0 and p.y<=100) end end
draw.NoTexture=noop
oldIcon(0,0,100,Color(230,59,65,255));assert(polys>=18)
polys=0;oldIcon(0,0,24,Color(230,59,65,255));assert(polys==6,"compact marker uses six inexpensive pieces")
surface.DrawPoly,draw.NoTexture=oldPoly,oldTexture
surface.SetDrawColor,surface.DrawRect,draw.SimpleText=oldC,oldR,oldD
 -- Reveal copy is deliberately minimal: monster title once, human brief cue retained.
 local revealTexts={}
 local oldM,oldH,oldC2,oldR2,oldD2=HVM.UI.DrawMonsterRevealIcon,HVM.UI.DrawHumanRevealIcon,surface.SetDrawColor,surface.DrawRect,draw.SimpleText
 HVM.UI.DrawMonsterRevealIcon=noop;HVM.UI.DrawHumanRevealIcon=noop;surface.SetDrawColor=noop;surface.DrawRect=noop
 draw.SimpleText=function(text)revealTexts[#revealTexts+1]=text end
 HVM.UI.DrawRoleReveal(true,2048,864,3,3);assert(#revealTexts==1 and revealTexts[1]=='ТЬМА ВЫБРАЛА ТЕБЯ')
 revealTexts={};HVM.UI.DrawRoleReveal(false,2048,864,3,3);assert(#revealTexts==2 and revealTexts[1]=='ТВОЯ РОЛЬ: ЧЕЛОВЕК' and revealTexts[2]=='ПОСТАРАЙТЕСЬ ВЫЖИТЬ')
 HVM.UI.DrawMonsterRevealIcon,HVM.UI.DrawHumanRevealIcon,surface.SetDrawColor,surface.DrawRect,draw.SimpleText=oldM,oldH,oldC2,oldR2,oldD2
-- OPEN may beat the replicated phase; a missed CLOSED must not survive ACTIVE.
local phase='warmup'
HVM.Round={GetState=function()return {Phase=phase}end}
local closeOnPhase=hook.events.Think['HVM.TeamPicker.PhaseClose']
closeOnPhase();assert(HVM.TeamPicker.IsAssignedOpen())
phase='preparation';closeOnPhase();assert(HVM.TeamPicker.IsAssignedOpen())
phase='active';closeOnPhase();assert(not HVM.TeamPicker.IsAssignedOpen() and not HVM.TeamPicker.IsOpen)
phase='preparation';nonceRead=98770;net.receivers.open();assert(HVM.TeamPicker.IsAssignedOpen())
HVM.UI.HumanRevealVisible=function()return true end;closeOnPhase();assert(not HVM.TeamPicker.IsAssignedOpen(),"final human reveal closes stale assigned modal")
HVM.UI.HumanRevealVisible=nil
phase='warmup';nonceRead=98767;net.receivers.open();assert(HVM.TeamPicker.IsAssignedOpen())
-- A stale OPEN with neither PREP replication nor CLOSED cannot trap the player.
tick(2.1);closeOnPhase();assert(HVM.TeamPicker.IsAssignedOpen())
HVM.TeamPicker.SelectionEnds=now+.1;tick(.4);closeOnPhase();assert(HVM.TeamPicker.IsAssignedOpen());tick(3);closeOnPhase();assert(not HVM.TeamPicker.IsAssignedOpen())
phase='preparation';nonceRead=98768;net.receivers.open();assert(HVM.TeamPicker.IsAssignedOpen())
HVM.TeamPicker.SelectionEnds=now+.1;tick(.4);closeOnPhase();assert(HVM.TeamPicker.IsAssignedOpen());tick(3);closeOnPhase();assert(not HVM.TeamPicker.IsAssignedOpen())
""")
print("PASS: server-assigned monster-only picker, nonce wire and per-assignment reveal")

lua.execute(r"""
local calls=0
function RunConsoleCommand(name)assert(name=='hvm_team');calls=calls+1 end
local f2=hook.events.PlayerBindPress['HVM.TeamPicker.F2']
assert(f2(LocalPlayer(),'gm_showteam',true)==true and calls==1)
HVM.Chat={IsOpen=true};assert(f2(LocalPlayer(),'gm_showteam',true)==true and calls==1)
HVM.Chat.IsOpen=false
vgui.GetKeyboardFocus=function()return {IsTextEntry=function()return true end}end
assert(f2(LocalPlayer(),'gm_showteam',true)==true and calls==1)
vgui.GetKeyboardFocus=nil
assert(f2(LocalPlayer(),'gm_showteam',false)==true and calls==1)
assert(f2(LocalPlayer(),'gm_showteam',true)==true and calls==2)
allowedSide=1;nonceRead=0;canCloseRead=true;net.receivers.open()
local before=sentChoices;HVM.TeamPicker.Frame:OnKeyCodePressed(KEY_F2)
assert(sentChoices==before+1 and sentMessage=='close')
net.receivers.closed();allowedSide=2;nonceRead=98769;canCloseRead=false;net.receivers.open()
before=sentChoices;HVM.TeamPicker.Frame:OnKeyCodePressed(KEY_F2)
assert(sentChoices==before,"mandatory assignment cannot escape by focused F2")
""")
print("PASS: F2 native bind, open chat/text focus guard, one request per press")

lua.execute(r"""
local owner={S=1}
local oldFit=HVM.UI.FitText
local calls=0
HVM.UI.FitText=function(...)calls=calls+1;return oldFit(...)end
for i=1,300 do HVM.UI.CachedFitText(owner,'notice','Тестовый заголовок','HVM.UI.Small',180)end
assert(calls==1)
HVM.UI.CachedFitText(owner,'notice','Тестовый заголовок','HVM.UI.Small',200);assert(calls==2)
owner.S=1.2;HVM.UI.CachedFitText(owner,'notice','Тестовый заголовок','HVM.UI.Small',200);assert(calls==3)
HVM.UI.FitText=oldFit
""")
print("PASS: width/scale-keyed UI text cache avoids all repeated measurement")


lua.execute(r"""
 -- Real revealed accept button stays red even while the old time gate disables
 -- input; the spring is centered, bounded and never changes the consent clock.
 net.receivers.closed();allowedSide=2;nonceRead=90000;canCloseRead=false;readyRead=false
 local savedW,savedH=screenW,screenH
 screenW,screenH=2048,864
 local ready,before=sentReady,sentChoices
 local oldAngular,oldText=HVM.UI.AngularPanel,draw.SimpleText
 local painted
 HVM.UI.AngularPanel=function(x,y,w,h,color)painted=color end
 draw.SimpleText=noop
 net.receivers.open()
 local accept=find('HVMRevealAccept',true)
 assert(not accept.visible and not accept:IsEnabled())
 accept:DoClick();assert(sentReady==ready)
 tick(2.40);assert(not accept.visible)
 tick(.07);assert(accept.visible and not accept:IsEnabled() and accept.alpha==255)
 local start=accept.w
 assert(start>=238 and start<260)
 accept:Paint(accept.w,accept.h);assert(painted.r>150 and painted.r>painted.g*3 and painted.r>painted.b*2)
 assert(math.abs(accept.x+accept.w/2-ScrW()/2)<=.5)
 local centered=accept.y+accept.h/2
 tick(.26);assert(accept.w>290 and accept.w<=305)
 assert(math.abs(accept.x+accept.w/2-ScrW()/2)<=.5 and math.abs(accept.y+accept.h/2-centered)<=1)
 local peak=accept.w;accept:DoClick();assert(sentReady==ready)
 -- Same assignment snapshot / OPEN keeps the existing clock, not a new intro.
 net.receivers.update();tick(0);assert(find('HVMRevealAccept',true)==accept and accept.w==peak)
 net.receivers.open();accept=find('HVMRevealAccept',true);assert(accept.visible and accept.w==peak and not accept:IsEnabled())
 tick(.28);assert(accept.w==290 and accept:IsEnabled())
 accept:Paint(accept.w,accept.h);assert(painted.r==159 and painted.g==39 and painted.b==51)
 local pos=accept.posChanges
 for i=1,60 do tick(1/60) end
 assert(accept.w==290 and accept.posChanges==pos)
 for _,size in ipairs({{960,540},{2560,1080},{2048,864}}) do
  screenW,screenH=size[1],size[2]
  hook.events.OnScreenSizeChanged['HVM.TeamPicker.Resize']();tick(0)
  local decline=find('HVMRevealDecline',true)
  assert(accept.w==290 and accept.x>=0 and accept.y>=0 and accept.x+accept.w<=ScrW() and accept.y+accept.h<decline.y and decline.y+decline.h<=ScrH())
  local timerY
  local oldA,oldD,oldC,oldR,oldI=HVM.UI.AngularPanel,draw.SimpleText,surface.SetDrawColor,surface.DrawRect,HVM.UI.DrawRoleReveal
  HVM.UI.AngularPanel=noop;surface.SetDrawColor=noop;surface.DrawRect=noop;HVM.UI.DrawRoleReveal=noop
  draw.SimpleText=function(text,font,x,y)assert(not text:find('Выбери класс →',1,true));if font=='HVM.UI.Heading' and text:match('^%d+ с$') then timerY=y end end
  HVM.TeamPicker.Frame:Paint(ScrW(),ScrH());assert(timerY and timerY-17>=decline.y+decline.h-1 and timerY+17<=ScrH()-36+1)
  HVM.UI.AngularPanel,draw.SimpleText,surface.SetDrawColor,surface.DrawRect,HVM.UI.DrawRoleReveal=oldA,oldD,oldC,oldR,oldI
 end
 net.receivers.open();accept=find('HVMRevealAccept',true);assert(accept.visible and accept:IsEnabled() and accept.w==290)
 accept:DoClick();accept:DoClick();assert(sentReady==ready+1 and sentChoices==before)
 tick(0);accept:Paint(accept.w,accept.h);assert(not accept:IsEnabled() and painted.r>painted.g*3 and painted.r<159)
 -- Reduced motion skips the entire spring rather than changing the time gate.
 net.receivers.closed();nonceRead=90010;HVM.Config.UI.ReducedMotion=true
 net.receivers.open();accept=find('HVMRevealAccept',true)
 tick(2.9);assert(not accept.visible and not accept:IsEnabled())
 tick(.2);assert(accept.visible and accept:IsEnabled() and accept.w==290)
 HVM.Config.UI.ReducedMotion=nil
 HVM.UI.AngularPanel,draw.SimpleText=oldAngular,oldText
 screenW,screenH=savedW,savedH
 net.receivers.closed()
 """)
print("PASS: red consent button from first frame, bounded centered spring, stable layout/nonce, deadline, reduced motion and responsive bounds")

lua.execute(r"""
net.receivers.closed();allowedSide=2;nonceRead=90001;canCloseRead=false
local ready=sentReady;local before=sentChoices
net.receivers.open();tick(2.9);assert(sentReady==ready)
tick(.2);find('HVMRevealDecline',true):DoClick();assert(sentChoices==before+1 and sentMessage=='decline' and sentNonce==90001)
find('HVMRevealDecline',true):DoClick();assert(sentChoices==before+1)
net.receivers.closed();nonceRead=90002;net.receivers.open()
tick(10.9);assert(sentReady==ready and not find('HVMIntroContent',true).visible)
tick(.2);assert(sentReady==ready and not find('HVMIntroContent',true).visible)
net.receivers.closed();nonceRead=90003;net.receivers.open();tick(3.1);find('HVMRevealAccept',true):DoClick();assert(sentReady==ready+1 and not find('HVMIntroContent',true).visible);readyRead=true;net.receivers.update();tick(.1);assert(find('HVMIntroContent',true).visible)
find('HVMClassID','assigned'):DoClick();find('HVMDeploy',true):DoClick()
HVM.TeamPicker.SelectedClass='wrong-class'
net.ReadUInt=function()return 90001 end;net.ReadString=function()return 'stale' end
net.receivers.accepted();assert(HVM.TeamPicker.IsAssignedOpen())
net.ReadUInt=function()return 90003 end;net.ReadString=function()return 'assigned' end
net.receivers.accepted();assert(not HVM.TeamPicker.IsAssignedOpen() and HVM.TeamPicker.AcceptedClass=='assigned')
""")
print("PASS: decline nonce, expiry without acceptance (no automatic class stage), and authoritative stale/valid assignment acknowledgements")

lua.execute(r"""
local function exists(k,v) for _,p in ipairs(controls) do if not p.invalid and rawget(p,k)==v then return true end end return false end
net.receivers.closed();allowedSide=1;nonceRead=0;canCloseRead=false;readyRead=false
net.receivers.open();assert(not exists('HVMFreeHumans',true) and not exists('HVMFreeMonsters',true));net.receivers.closed()
HVM.Config.Rounds.Enabled=false;allowedSide=0;nonceRead=0;freeMonsterAllowed=true
local before,ready=sentChoices,sentReady
net.receivers.open();tick(.1);assert(HVM.TeamPicker.Frame.HVMFreeMode and not HVM.TeamPicker.IsAssignedOpen() and HVM.TeamPicker.SelectedTeam==1)
assert(exists('HVMFreeHumans',true) and exists('HVMFreeMonsters',true))
find('HVMFreeMonsters',true):DoClick();assert(HVM.TeamPicker.SelectedTeam==2 and exists('HVMClassID','assigned'))
find('HVMFreeHumans',true):DoClick();assert(HVM.TeamPicker.SelectedTeam==1 and exists('HVMClassID','class1'))
find('HVMFreeMonsters',true):DoClick();find('HVMClassID','assigned'):DoClick();assert(HVM.TeamPicker.Stage=='details')
find('HVMDeploy',true):DoClick();assert(sentChoices==before+1 and sentMessage=='choose' and sentNonce==0 and writtenStrings[1]=='assigned' and sentReady==ready)
find('HVMDeploy',true):DoClick();assert(sentChoices==before+1,"free pending choice must be single-submit")
net.receivers.chosen();assert(not HVM.TeamPicker.IsOpen)
-- A lost role slot redirects to humans without trapping a detail screen.
net.receivers.open();find('HVMFreeMonsters',true):DoClick();find('HVMClassID','assigned'):DoClick();freeMonsterAllowed=false;net.receivers.update()
assert(HVM.TeamPicker.SelectedTeam==1 and HVM.TeamPicker.Stage=='classes');tick(.1);assert(not find('HVMFreeMonsters',true):IsEnabled())
-- Runtime mode change cannot leave a free panel presenting stale options.
allowedSide=1;net.receivers.update();assert(not HVM.TeamPicker.IsOpen)
allowedSide=0;freeMonsterAllowed=true;net.receivers.open();find('HVMClassID','class2'):DoClick();find('HVMDeploy',true):DoClick();assert(sentMessage=='choose' and sentNonce==0 and writtenStrings[1]=='class2');net.receivers.chosen()
assert(not HVM.TeamPicker.IsOpen and sentReady==ready)
HVM.Round.GetState=function()return {Phase='active'}end;HVM.Config.Rounds.Enabled=false;net.receivers.open();hook.events.Think['HVM.TeamPicker.PhaseClose']();assert(HVM.TeamPicker.IsOpen, 'disabled driver stale phase must not hide free picker')
HVM.Config.Rounds.Enabled=true;HVM.Config.Rounds.Automatic=false;hook.events.Think['HVM.TeamPicker.PhaseClose']();assert(not HVM.TeamPicker.IsOpen, 'locked manual phase closes free picker')
""")
print("PASS: free-mode human/monster group toggle, zero-nonce class submission, slot revocation, stale context, unchanged assigned flow")

lua.execute(r"""
-- Only usable monster becomes the centered card, even when locked previews crowd the list.
net.receivers.closed();allowedSide=2;nonceRead=90011;canCloseRead=false;readyRead=true
HVM.Config.Rounds.Enabled=true;HVM.Config.Rounds.Automatic=true
HVM.Round.GetState=function()return {Phase='preparation'}end
local oldList=HVM.Classes.List
local available=oldList(2)[1]
HVM.Classes.List=function(id)
 if id==2 then return {available,{ID='locked1',Name='Locked',Locked=true,Description='Unavailable'},
 {ID='locked2',Name='Locked',Locked=true,Description='Unavailable'}} end
 return oldList(id)
end
local before,ready=sentChoices,sentReady
net.receivers.open()
assert(find('HVMClassID','assigned').HVMLayout.open==1)
assert(HVM.TeamPicker.Stage=='classes' and sentChoices==before and sentReady==ready)
local activeCTA,lockedCTA=find('HVMClassCTA','assigned'),find('HVMClassCTA','locked1')
local oldBox,oldText=draw.RoundedBox,draw.SimpleText
local painted,caption
draw.RoundedBox=function(_,_,_,_,_,c)painted=c end
draw.SimpleText=function(text,font,x,y,_,ha,va)caption={text=text,font=font,x=x,y=y,ha=ha,va=va}end
for _,width in ipairs({160,200,320}) do
 activeCTA:Paint(width,30)
 local accent=HVM.UI.Accent(2)
 local base=HVM.UI.Theme.Surface
 assert(math.abs(painted.r-Lerp(.36,base.r,accent.r))<1
 and math.abs(painted.g-Lerp(.36,base.g,accent.g))<1
 and math.abs(painted.b-Lerp(.36,base.b,accent.b))<1)
 assert(caption.font=='HVM.UI.PickerCTA' and caption.x==width/2 and caption.y==15 and caption.ha==TEXT_ALIGN_CENTER and caption.va==TEXT_ALIGN_CENTER)
 surface.SetFont(caption.font)
 assert(surface.GetTextSize(caption.text)<=width-24)
end
lockedCTA:Paint(200,30);assert(painted==HVM.UI.Theme.Raised and caption.x==100 and caption.y==15)
draw.RoundedBox,draw.SimpleText=oldBox,oldText
find('HVMClassID','assigned'):DoClick()
assert(HVM.TeamPicker.Stage=='details' and sentChoices==before)
net.receivers.closed();HVM.Classes.List=oldList
""")
print("PASS: only available monster preselected without an automatic consent or class submission")

lua.execute(r"""
-- Cyrillic Р has UTF-8 continuation 0xA0, locale-sensitive whitespace in
-- some Windows Lua builds. Wrapping must never split or corrupt a codepoint.
local text,height=HVM.UI.WrapText("Рядом\tс\nранеными РАНЕН","HVM.UI.PickerSummary",100)
assert(utf8.len(text) and height>0)
assert(text:gsub("\n"," ")=="Рядом с ранеными РАНЕН")
local clipped=HVM.UI.BoundedText("Рядом с ранеными РАНЕН","HVM.UI.PickerSummary",42,20)
assert(utf8.len(clipped))
""")
print("PASS: locale-independent Cyrillic whitespace and bounded UTF-8 text")
