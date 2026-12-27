"""Run the actual native chat module against a VGUI/engine fixture.
It checks focus, input, send/close/drag contract; pixel rendering remains live.
"""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
lua = LuaRuntime(unpack_returned_tuples=True)
g=lua.globals()
g.py_len=len
g.py_sub=lambda text, start, end: text[int(start)-1:int(end)]
lua.execute(r'''
CLIENT=true SERVER=false
function noop() end
function isstring(x) return type(x)=='string' end
function isnumber(x) return type(x)=='number' end
function isfunction(x) return type(x)=='function' end
function IsValid(x) return type(x)=='table' and not x.invalid end
function math.Clamp(x,a,b) return math.max(a,math.min(b,x)) end
function string.Trim(s) return (s:gsub('^%s+',''):gsub('%s+$','')) end
utf8={len=function(s) return py_len(s) end,sub=function(s,a,b) return py_sub(s,a,b) end}
function Color(r,g,b,a) return {r=r,g=g,b=b,a=a or 255} end
function ScrW() return 1280 end
function ScrH() return 720 end
now=0;RealTime=function() return now end
KEY_ENTER=1 KEY_PAD_ENTER=2 KEY_ESCAPE=3 KEY_UP=4 KEY_DOWN=5 KEY_TAB=6 MOUSE_RIGHT=7 TOP=8
MOUSE_LEFT=9 KEY_F2=10 KEY_LALT=11 KEY_RALT=12 KEY_A=13 KEY_M=14 KEY_R=15 KEY_LEFT=16 KEY_RIGHT=17
TEXT_ALIGN_LEFT=0 TEXT_ALIGN_CENTER=1 TEXT_ALIGN_RIGHT=2 TEXT_ALIGN_TOP=3
local theme={Text=Color(235,241,245),Muted=Color(180,195,207),Raised=Color(49,67,86),Surface=Color(39,53,70),
 Background=Color(31,43,58),Border=Color(108,132,155),Danger=Color(255,156,127)}
HVM={Config={UI={}},UI={Theme=theme},Constants={Team={MONSTERS=2,HUMANS=1}},TeamPicker={IsOpen=false}}
function HVM.UI.FitText(text) return text end
function HVM.UI.WrapText(text) return text,18 end
function HVM.UI.BoundedText(text,font,width,height)
 local chars=math.max(1,math.floor(width/7));return utf8.sub(text,1,chars).."…"
end
function HVM.UI.PingQuality(ping)
 if ping<=80 then return 3,Color(145,224,190) end
 if ping<=150 then return 2,Color(255,201,125) end
 return 1,Color(255,103,114)
end
function HVM.UI.Button(parent,text,callback)
 local b=vgui.Create('DButton',parent);b.label=text;b.DoClick=callback;return b
end
ply={IsPlayer=function() return true end,IsAdmin=function() return false end,HasPermission=function(_,name) return name=='pm' or allowed[name] end,
 Ping=function(self) return self.latency or 40 end,UserID=function() return 17 end}
allowed={}
function LocalPlayer() return ply end
sam={permissions={exists=function() return true end},command={get_commands=function()
 local list={{name='pm',permission='pm',args={{hint='игрок'},{hint='текст'}}},
   {name='ban',permission='ban',args={{name='player'},{name='length',optional=true},{hint='reason',optional=true}}}}
 for i=1,25 do list[#list+1]={name=string.format('zz%02d',i),permission='pm',args={}} end
 return list
 end,get_command=function(name) return (name=='pm' or name=='asay' or name=='ban') and {} or nil end}}
played={}
function EyePos() return {} end
sound={Play=function(path,_,level,pitch,volume) played[#played+1]={path=path,level=level,pitch=pitch,volume=volume} end}
createdFonts={}
polys={}
surface={CreateFont=function(id,data) createdFonts[id]=data end,PlaySound=noop,SetFont=noop,GetTextSize=function(text) return py_len(text)*7,16 end,SetDrawColor=noop,DrawRect=noop,
 DrawPoly=function(vertices) polys[#polys+1]=vertices end}
painted,boxes,paintedFonts={},{},{}
draw={NoTexture=noop,RoundedBox=function(_,x,y,w,h,c) boxes[#boxes+1]={x=x,y=y,w=w,h=h,color=c} end,
 SimpleText=function(s,font) painted[#painted+1]=s;paintedFonts[s]=font end,SimpleTextOutlined=noop,
 DrawText=function(s) painted[#painted+1]=s end}
gui={EnableScreenClicker=function(v) clicker=v end}
altHeld=false
input={IsKeyDown=function(key) return altHeld and key==KEY_LALT end}
localConVars={};convarWrites=0;directWrites=0
function CreateClientConVar(name,default,archive,userinfo)
 assert(archive==true and userinfo==false)
 -- Real API may silently fail for an already existing name on AutoRefresh.
 if localConVars[name] then return nil end
 localConVars[name]={value=default,GetString=function(self) return self.value end,
  SetString=function(self,value) convarWrites=convarWrites+1;directWrites=directWrites+1;self.value=value end}
 return localConVars[name]
end
function GetConVar(name) return localConVars[name] or {GetBool=function() return true end} end
function RunConsoleCommand(name,value)
 assert(localConVars[name]~=nil,'unexpected local preference write')
 convarWrites=convarWrites+1;localConVars[name].value=value
end
chat={AddText=noop,Close=function() nativeClose=(nativeClose or 0)+1;focus=nil end}
nativeAddText=chat.AddText
hooks={}
hook={}
function hook.Add(e,id,f) hooks[e]=hooks[e] or {};hooks[e][id]=f end
function hook.Remove(e,id) if hooks[e] then hooks[e][id]=nil end end
function hook.Run(e,...)
 for _,f in pairs(hooks[e] or {}) do local ret=f(...);if ret~=nil then return ret end end
end
timers={}
timer={Simple=function(_,f) f() end,Create=function(id,_,_,f) timers[id]=f end,Remove=function(id) timers[id]=nil end}
net={receivers={}}
sent={}
function net.Start(name) net.packet={name=name,values={}} end
local function write(v) net.packet.values[#net.packet.values+1]=v end
net.WriteBool=write net.WriteUInt=write net.WriteString=write
function net.SendToServer() sent[#sent+1]=net.packet;net.packet=nil end
function net.Receive(name,f) net.receivers[name]=f end
queue={}
local function read() return table.remove(queue,1) end
net.ReadString=read net.ReadUInt=read
local methods={}
function methods:SetPos(x,y) self.x,self.y=x,y end
function methods:GetPos() return self.x or 0,self.y or 0 end
function methods:LocalToScreen(x,y) return (self.x or 0)+x,(self.y or 0)+y end
function methods:SetSize(w,h) self.w,self.h=w,h end
function methods:SetWide(w) self.w=w end
function methods:SetSlideX(v) self.slideX=v end
function methods:GetSlideX() return rawget(self,'slideX') or .5 end
function methods:GetDragging() return self.Dragging==true end
function methods:SetKeyboardInputEnabled(v) self.keyboard=v end
function methods:SetMouseInputEnabled(v) self.mouseEnabled=v end
function methods:SetTall(h) self.h=h end
function methods:GetWide() return self.w or 100 end
function methods:GetTall() return self.h or 20 end
function methods:SetText(s) self.text=s;if self.kind=='DTextEntry' and rawget(self,'OnChange') then self:OnChange() end end
function methods:GetText() return self.text or '' end
function methods:SetVisible(v) self.visible=v end
function methods:SetAlpha(v) self.alpha=v end
function methods:SetPaintBackground(v) self.paintBackground=v end
function methods:SetTabbingDisabled(v) self.tabbingDisabled=v end
function methods:IsVisible() return self.visible end
function methods:SetTooltip(v) self.tooltip=v end
function methods:SetFont(v) self.font=v end
function methods:SetFontInternal(v) self.internalFont=v end
function methods:IsHovered() return false end
function methods:SetDraggable(v) self.draggable=v end
function methods:SetScreenLock(v) self.screenlock=v end
function methods:MakePopup() self.popup=true;focus=self end
function methods:RequestFocus() focus=self end
function methods:KillFocus() if focus==self then focus=nil end end
function methods:GetCanvas() return self end
function methods:GetVBar() return self.bar end
function methods:AppendText(s) self.body=s end
function methods:Clear()
 for _,p in ipairs(self.children) do if IsValid(p) then p:Remove() end end
 self.children={}
end
function methods:Remove()
 if self.invalid then return end
 self.invalid=true;self.visible=false
 if focus==self then focus=nil end
 for _,p in ipairs(self.children) do p:Remove() end
 if rawget(self,'OnRemove') then self:OnRemove() end
end
function methods:Think() if self.Dragging then self.x=self.x+10 end end
function methods:OnKeyCodeTyped(key) self.nativeKey=key end
function methods:OnMousePressed(key) self.mouse=key end
function methods:SetPlaceholderText(s) self.placeholder=s end
function methods:GetPlaceholderText() return self.placeholder or '' end
function methods:HasFocus() return focus==self end
function methods:GetCaretPos() return rawget(self,'caret') or 0 end
function methods:SetCaretPos(n) self.caret=n end
function methods:GetSelectedTextRange() return rawget(self,'selectedFrom') or 0,rawget(self,'selectedTo') or 0 end
function methods:GetScrollStartIndexes() return rawget(self,'scrollIndex') or 0,0 end
function methods:IsProportional() return false end
function methods:DrawTextEntryText(text,selection,cursor)
 nativeEntryDraws=(nativeEntryDraws or 0)+1
 lastNativeAlpha=text.a;lastCursorAlpha=cursor.a
end
motionDraws={}
render=render or {}
scissorWrites=0
render.SetScissorRect=function() scissorWrites=scissorWrites+1 end
surface.GetPanelPaintState=function()
 return {translate_x=0,translate_y=0,scissor_enabled=false}
end
function Vector(x,y,z) return {x=x,y=y,z=z} end
function Matrix() return {Identity=noop,Translate=noop,Scale=function(_,v) glyphScale=v.y end} end
local matrixDepth=0
cam={PushModelMatrix=function() matrixDepth=matrixDepth+1 end,PopModelMatrix=function() matrixDepth=matrixDepth-1 end}
surface.SetTextColor=noop;surface.SetTextPos=noop
surface.DrawText=function(s) if matrixDepth==1 then motionDraws[#motionDraws+1]={text=s,scale=glyphScale} end end
panels={}
vgui={Create=function(kind,parent)
 local p=setmetatable({kind=kind,parent=parent,children={},visible=true},{__index=function(_,k)
  if k=='invalid' or k=='lblTitle' or k=='Dragging' or k=='bar' then return nil end
  return methods[k] or noop
 end})
 if kind=='DScrollPanel' then
  p.bar={CanvasSize=100,scroll=0,SetScroll=function(self,v) self.scroll=v end,GetScroll=function(self) return self.scroll end,
    SetWide=noop,SetHideButtons=noop}
 elseif kind=='DSlider' then p.Knob=vgui.Create('DButton',p) end
 if parent then parent.children[#parent.children+1]=p end
 panels[#panels+1]=p
 return p
end}
function SetClipboardText(s) clipboard=s end
function DermaMenu()
 local menu=vgui.Create('Menu')
 menu.AddOption=function(self,name,fn) self.option=fn;self.optionName=name end
 latestMenu=menu
 return menu
end
function find(kind,parent,label)
 for i=#panels,1,-1 do
  local p=panels[i]
  if IsValid(p) and p.kind==kind and (not parent or p.parent==parent) and (not label or p.label==label) then return p end
 end
end
''')
g.HVM.Config.Chat=lua.execute((ROOT/"config/gameplay/chat.lua").read_text("utf-8-sig"))
g.HVM.Config.UI.Sounds=lua.execute((ROOT/"config/ui/sounds.lua").read_text("utf-8-sig"))
lua.execute((ROOT/"chat/sh_chat.lua").read_text("utf-8-sig"))
lua.execute((ROOT/"chat/cl_typing_motion.lua").read_text("utf-8-sig"))
lua.execute((ROOT/"chat/cl_preferences.lua").read_text("utf-8-sig"))
lua.execute((ROOT/"chat/cl_chat.lua").read_text("utf-8-sig"))
lua.execute(r'''
assert(hook.Run('PlayerBindPress',ply,'messagemode',true)==true)
local f=HVM.Chat.Frame
local e=find('DTextEntry',f)
assert(HVM.Chat.IsOpen and IsValid(f) and e==focus and e.tabbingDisabled)
assert(e.font=='HVM.UI.ChatOpenBody' and createdFonts['HVM.UI.ChatOpenBody'].font=='Roboto')
boxes={};e:Paint(e.w,e.h)
assert(boxes[1].color.b>boxes[1].color.g and boxes[1].color.g>boxes[1].color.r and boxes[1].color.a==235)
local focused=focus;focus=nil;boxes={};e:Paint(e.w,e.h)
assert(boxes[1].color.b>boxes[1].color.g and boxes[1].color.a==185)
focus=focused
assert(f.draggable and f.screenlock and rawget(f,'Think')==nil and not find('DHTML'))
local x=f.x;f.Dragging=true;f:Think();f.Dragging=nil;assert(f.x==x+10)
e:SetText('Привет')
local beforeSend=#played
e:OnKeyCodeTyped(KEY_ENTER)
local sentMessage=sent[#sent-1]
assert(sentMessage.name==HVM.Chat.SubmitNet and sentMessage.values[1]==0 and sentMessage.values[2]=='Привет')
assert(#played==beforeSend) -- submission is not an authoritative acceptance
assert(not HVM.Chat.IsOpen and not IsValid(f) and focus==nil and sent[#sent].values[1]==false)
assert(hook.Run('PlayerBindPress',ply,'messagemode',true)==true)
f=HVM.Chat.Frame;e=find('DTextEntry',f)
assert(e:GetText()=='' and focus==e)
-- Empty Enter closes only the UI and emits typing=false, not a chat message.
local n=#sent
local beforeEmpty=#played
e:OnKeyCodeTyped(KEY_ENTER)
assert(not HVM.Chat.IsOpen and not IsValid(f) and #sent==n+1 and #played==beforeEmpty)
assert(sent[#sent].name==HVM.Chat.TypingNet and sent[#sent].values[1]==false)
hook.Run('PlayerBindPress',ply,'messagemode',true)
f=HVM.Chat.Frame;e=find('DTextEntry',f)
e:SetText('   ');n=#sent;e:OnEnter()
assert(not HVM.Chat.IsOpen and not IsValid(f) and #sent==n+1 and sent[#sent].values[1]==false)
hook.Run('PlayerBindPress',ply,'messagemode',true)
f=HVM.Chat.Frame;e=find('DTextEntry',f)
assert(e:GetText()=='' and focus==e)
find('DButton',f,'Отправить'):DoClick()
assert(HVM.Chat.IsOpen and e:GetText()=='')
e:OnKeyCodeTyped(KEY_UP);assert(e:GetText()=='Привет')
e:OnKeyCodeTyped(KEY_DOWN);assert(e:GetText()=='')
e:SetText('!p');assert(e:OnKeyCodeTyped(KEY_TAB)==true and e:GetText()=='!pm ' and focus==e)
e:SetText('/p');assert(e:OnKeyCodeTyped(KEY_TAB)==true and e:GetText()=='/pm ' and focus==e)
e:SetText('!b');e:OnKeyCodeTyped(KEY_TAB);assert(e:GetText()=='!b') -- unavailable admin command
allowed.ban=true;allowed.hvm_chat_announce=true;timers['HVM.Chat.OpenTick']()
assert(not find('DButton',f,'Объявление')) -- only the announcement tab and command remain
local announceTab
for _,p in ipairs(f.children) do if rawget(p,'HVMChatChannel')=='announce' then announceTab=p end end
assert(announceTab and announceTab.visible)
announceTab:Paint(announceTab.w,announceTab.h)
local channelButtons={}
for _,p in ipairs(f.children) do if rawget(p,'HVMChatChannel') and p.visible then channelButtons[#channelButtons+1]=p end end
table.sort(channelButtons,function(a,b)return a.x<b.x end)
assert(#channelButtons>=4 and channelButtons[1].x==10 and channelButtons[#channelButtons].x+channelButtons[#channelButtons].w<=f.w-10)
for i=2,#channelButtons do assert(channelButtons[i].x-channelButtons[i-1].x-channelButtons[i-1].w>=6)end
assert(channelButtons[1].w<announceTab.w,"short All category doesn't steal width from long labels")
local fitBefore=HVM.UI.FitText;local tabFits=0;HVM.UI.FitText=function(...)tabFits=tabFits+1;return fitBefore(...)end
for i=1,120 do for _,tab in ipairs(channelButtons) do tab:Paint(tab.w,tab.h) end end
assert(tabFits==0,"category Paint must reuse fitted labels");HVM.UI.FitText=fitBefore
assert(paintedFonts['Объявления']=='HVM.UI.ChatChannelTab' and createdFonts['HVM.UI.ChatChannelTab'].font=='Russo One')
assert(e:OnKeyCodeTyped(KEY_TAB)==true and e:GetText()=='!ban ' and focus==e)
local hint
for _,p in ipairs(panels) do
 if IsValid(p) and p.tooltip=='<игрок> [срок] [причина]' then hint=p end
end
assert(hint and hint.kind=='DPanel')
assert(hint.paintBackground==false and hint.parent.paintBackground==false and hint.parent.parent.paintBackground==false)
boxes={};hint.parent:Paint(hint.parent.w,hint.parent.h);assert(#boxes==0) -- no default white list
boxes={};hint:Paint(hint.w,hint.h);assert(#boxes>=1 and boxes[1].color.r<100 and boxes[1].color.a==255)
e:SetText('!zz')
for i=1,24 do e:OnKeyCodeTyped(KEY_DOWN) end
e:OnKeyCodeTyped(KEY_TAB);assert(e:GetText()=='!zz25 ')
local scrolls=0
for _,p in ipairs(panels) do if IsValid(p) and p.kind=='DScrollPanel' then scrolls=scrolls+1 end end
assert(scrolls==1) -- only the actual message log is scrollable
queue={'1','Player',1,'local','<img src=x>','12:00'}
net.receivers[HVM.Chat.MessageNet]()
local body=find('RichText')
assert(body and body.body=='<img src=x>')
body.parent:SetSize(400,60) -- the real Dock layout supplies width
body.parent:Paint(400,60)
assert(paintedFonts['ЛОКАЛЬНЫЙ']=='HVM.UI.ChatChannelTag' and createdFonts['HVM.UI.ChatChannelTag'].font=='Russo One')
assert(paintedFonts['12:00']=='HVM.UI.ChatOpenTime' and createdFonts['HVM.UI.ChatOpenTime'].font=='Roboto')
-- An unchanged message row does no text-width/fit work on repeat paint;
-- resizing it invalidates only its header.
local oldMeasure,oldFit=surface.GetTextSize,HVM.UI.FitText
local measures=0
surface.GetTextSize=function(text) measures=measures+1;return oldMeasure(text) end
HVM.UI.FitText=function(...) measures=measures+1;return oldFit(...) end
body.parent:Paint(400,60);assert(measures==0)
body.parent:Paint(402,60);assert(measures==3)
surface.GetTextSize,HVM.UI.FitText=oldMeasure,oldFit
body:PerformLayout();assert(body.internalFont=='HVM.UI.ChatOpenBody')
body:OnMousePressed(MOUSE_RIGHT);assert(latestMenu.optionName=='Скопировать')
latestMenu.option();assert(clipboard:find('<img src=x>',1,true))
e:SetText('')
e:OnKeyCodeTyped(KEY_ESCAPE)
assert(not HVM.Chat.IsOpen and not HVM.Chat.Frame and not IsValid(f) and focus==nil)
queue={'2','Other',2,'global','Глобальное сообщение','12:01'};net.receivers[HVM.Chat.MessageNet]()
local beforeAnnounce=#played;now=now+1
queue={'3','Admin',1,'announce','Объявление','12:02'};net.receivers[HVM.Chat.MessageNet]()
assert(#played==beforeAnnounce+1 and played[#played].path=='hvm/ui/announcement_chime.wav')
queue={'3','Admin',1,'announce','Объявление','12:02'};net.receivers[HVM.Chat.MessageNet]()
assert(#played==beforeAnnounce+1) -- duplicate id never repeats sound, closed-chat recipient
queue={'4','OtherAdmin',1,'announce','Второе объявление','12:02'};net.receivers[HVM.Chat.MessageNet]()
queue={'4','OtherAdmin',1,'announce','Второе объявление','12:02'};net.receivers[HVM.Chat.MessageNet]()
assert(#played==beforeAnnounce+1) -- simultaneous accepted alert waits instead of being lost
now=now+0.46;hook.Run('Think')
assert(#played==beforeAnnounce+2 and played[#played].path=='hvm/ui/announcement_chime.wav')
now=now+0.46;hook.Run('Think');assert(#played==beforeAnnounce+2)
painted,boxes={},{};hook.Run('HUDPaint')
local labels={}
for _,s in ipairs(painted) do labels[s]=true end
assert(labels['ЛОКАЛЬНЫЙ'] and labels['ГЛОБАЛЬНЫЙ'] and labels['ОБЪЯВЛЕНИЕ'])
assert(paintedFonts['ЛОКАЛЬНЫЙ']=='HVM.UI.ChatChannelTag') -- channel badge uses the same face in both chat views
assert(labels['<img src=x>'] and labels['Глобальное сообщение'] and #boxes>=6)
assert(paintedFonts['Player']=='HVM.UI.ChatName' and paintedFonts['Other']=='HVM.UI.ChatName')
assert(createdFonts['HVM.UI.ChatName'].font=='Russo One' and createdFonts['HVM.UI.ChatBody'].font=='Roboto')
assert(createdFonts['HVM.UI.ChatName'].font~=createdFonts['HVM.UI.ChatOpenBody'].font)
assert(boxes[1].color.a>100 and boxes[1].w>100)
now=11;painted,boxes={},{};hook.Run('HUDPaint');assert(#boxes==0)
assert(sent[#sent].name==HVM.Chat.TypingNet and sent[#sent].values[1]==false)
assert(hook.Run('StartChat',true)==true and nativeClose==1)
f=HVM.Chat.Frame;e=find('DTextEntry',f)
assert(HVM.Chat.IsOpen and IsValid(f) and focus==e and f.x==x+10)
e:SetText('Всем');e:OnKeyCodeTyped(KEY_ENTER)
assert(sent[#sent-1].name==HVM.Chat.SubmitNet and sent[#sent-1].values[1]==1 and sent[#sent-1].values[2]=='Всем')
assert(not HVM.Chat.IsOpen)
hook.Run('PlayerBindPress',ply,'messagemode',true)
f=HVM.Chat.Frame;e=find('DTextEntry',f)
e:SetText('/announce');e:OnEnter();assert(HVM.Chat.IsOpen) -- incomplete prefix is not sent
e:SetText('Закрыть');find('DButton',f,'Отправить'):DoClick()
assert(not HVM.Chat.IsOpen and not IsValid(f) and focus==nil)
HVM.Config.Chat.CloseAfterSend=false
hook.Run('PlayerBindPress',ply,'messagemode',true)
f=HVM.Chat.Frame;e=find('DTextEntry',f)
e:SetText('Продолжить');e:OnEnter()
assert(HVM.Chat.IsOpen and IsValid(f) and e:GetText()=='')
HVM.Chat.CloseUI()
-- Private tab is hidden without the exact SAM grant; the server also checks
-- this, but old/forged private packets must never be shown in a normal client.
HVM.Config.Chat.CloseAfterSend=true
hook.Run('PlayerBindPress',ply,'messagemode',true)
f=HVM.Chat.Frame;e=find('DTextEntry',f)
local function tab(name)
 for _,p in ipairs(f.children) do if rawget(p,'HVMChatChannel')==name then return p end end
end
assert(not tab('admin').visible)
-- Header bars follow actual sampled latency: 3, 2, 1 active strokes.
for _,case in ipairs({{40,3},{95,2},{200,1}}) do
 ply.latency=case[1]; boxes={};f:Paint(f.w,f.h)
 local active=0
 for _,box in ipairs(boxes) do if box.x>=f.w-92 and box.x<=f.w-78 and box.w==4 and box.color.a==255 then active=active+1 end end
 assert(active==case[2])
end
local qualityFn=HVM.UI.PingQuality;HVM.UI.PingQuality=nil
boxes={};ply.latency=100;f:Paint(f.w,f.h)
local active=0
for _,box in ipairs(boxes) do if box.x>=f.w-92 and box.x<=f.w-78 and box.w==4 and box.color.a==255 then active=active+1 end end
assert(active==2) -- chat refreshed before shared UI
HVM.UI.PingQuality=qualityFn
-- Explicit announcements from their own tab, no silent fallback to local.
allowed.hvm_chat_announce=false;timers['HVM.Chat.OpenTick']()
tab('announce'):DoClick()
assert(e.placeholder:find('Только чтение',1,true))
e:SetText('Unauthorized notice');local attempts=#sent;e:OnEnter()
assert(#sent==attempts and HVM.Chat.IsOpen)
queue={'public-notice','Staff',1,'announce','Public notice','12:03'};net.receivers[HVM.Chat.MessageNet]()
assert(find('RichText').body=='Public notice')
allowed.hvm_chat_announce=true;timers['HVM.Chat.OpenTick']()
assert(e.placeholder:find('всему серверу',1,true))
now=now+1;e:SetText('Direct announcement');local beforeSubmit=#played;e:OnEnter()
assert(not HVM.Chat.IsOpen and sent[#sent-1].values[1]==3 and sent[#sent-1].values[2]=='Direct announcement')
assert(#played==beforeSubmit) -- no local send bubble/click before verified server echo
queue={'own-notice','Player',1,'announce','Direct announcement','12:04'};net.receivers[HVM.Chat.MessageNet]()
assert(#played==beforeSubmit+1 and played[#played].path=='hvm/ui/announcement_chime.wav')
hook.Run('PlayerBindPress',ply,'messagemode',true);f=HVM.Chat.Frame;e=find('DTextEntry',f)
e:OnKeyCodeTyped(KEY_UP);assert(e:GetText()=='Direct announcement')
tab('all'):DoClick();assert(e:GetText()=='')
e:OnKeyCodeTyped(KEY_UP);assert(e:GetText()~='Direct announcement')
tab('all'):DoClick()
queue={'unauthorized','Staff',1,'admin','PRIVATE UNAUTHORIZED','12:03'};net.receivers[HVM.Chat.MessageNet]()
for _,p in ipairs(panels) do assert(not (IsValid(p) and p.kind=='RichText' and p.body=='PRIVATE UNAUTHORIZED')) end
allowed.see_admin_chat=true;timers['HVM.Chat.OpenTick']()
assert(tab('admin').visible)
tab('all'):DoClick()
queue={'private','Staff',1,'admin','PRIVATE STAFF','12:03'};net.receivers[HVM.Chat.MessageNet]()
for _,p in ipairs(panels) do assert(not (IsValid(p) and p.kind=='RichText' and p.body=='PRIVATE STAFF')) end
tab('admin'):DoClick()
assert(e.placeholder=='Сообщение только администраторам…' and find('RichText').body=='PRIVATE STAFF')
e:SetText('/a');assert(e:OnKeyCodeTyped(KEY_TAB)==true and e:GetText()=='/a ' and focus==e)
e:SetText('Секрет');assert(e:OnKeyCodeTyped(KEY_ENTER)==true)
assert(not HVM.Chat.IsOpen and sent[#sent-1].values[1]==2 and sent[#sent-1].values[2]=='Секрет')
painted={};hook.Run('HUDPaint')
local found=false;for _,s in ipairs(painted) do if s=='PRIVATE STAFF' then found=true end end
assert(found)
hook.Run('PlayerBindPress',ply,'messagemode',true)
f=HVM.Chat.Frame;e=find('DTextEntry',f)
e:OnKeyCodeTyped(KEY_UP);assert(e:GetText()=='Секрет')
tab('all'):DoClick();assert(e:GetText()=='')
e:OnKeyCodeTyped(KEY_UP);assert(e:GetText()~='Секрет')
tab('admin'):DoClick();e:SetText('Private draft')
allowed.see_admin_chat=false;timers['HVM.Chat.OpenTick']()
assert(not tab('admin').visible and e:GetText()=='')
for _,p in ipairs(panels) do assert(not (IsValid(p) and p.kind=='RichText' and p.body=='PRIVATE STAFF')) end
-- Quiet sounds use a local zero-attenuation sound, only with configured volume.
now=now+1;tab('all'):OnCursorEntered()
local count=#played
tab('all'):OnCursorEntered();assert(#played==count)
now=now+1;e:SetText('/p');assert(#played>count)
-- User-adjustable volume must be tested against loaded config, not an
-- obsolete default. Keep the stable approved sound paths independently.
local expectedAudio={['hvm/ui/kenney_hover.wav']=0.065,['hvm/ui/tactile_click.wav']=0.11,
 ['hvm/ui/typing_tick.wav']=math.Clamp(HVM.Config.UI.Sounds.ChatKeyVolume,0,0.2),
 ['hvm/ui/chat_send_pop.wav']=0.18,['hvm/ui/chat_receive_pop.wav']=0.2,['hvm/ui/announcement_chime.wav']=0.17}
for _,s in ipairs(played) do assert(s.level==0 and s.volume==expectedAudio[s.path]) end
assert(e:OnKeyCodeTyped(KEY_TAB)==true and focus==e)
e:SetText('/pm Player test');assert(e:OnKeyCodeTyped(KEY_ENTER)==true and not HVM.Chat.IsOpen)
assert(sent[#sent-1].values[2]=='/pm Player test')
painted={};hook.Run('HUDPaint')
for _,s in ipairs(painted) do assert(s~='PRIVATE STAFF' and s~='PRIVATE UNAUTHORIZED') end
hook.Run('PlayerBindPress',ply,'messagemode',true)
oldFrame=HVM.Chat.Frame
assert(IsValid(oldFrame) and chat.AddText~=nativeAddText)
HVM.Config.Chat.Enabled=false
''')
lua.execute((ROOT/"chat/cl_chat.lua").read_text("utf-8-sig"))
lua.execute(r'''
assert(not IsValid(oldFrame) and not HVM.Chat.IsOpen and not HVM.Chat.Frame)
assert(chat.AddText==nativeAddText and not timers['HVM.Chat.OpenTick'])
assert(hook.Run('PlayerBindPress',ply,'messagemode',true)==nil)
assert(hook.Run('StartChat')==nil and hook.Run('HUDShouldDraw','CHudChat')==nil)
assert(not hooks.Think['HVM.Chat.AnnouncementAudio']) -- disabled/reloaded client has no stale queue
assert(hook.Run('ChatText',0,'Console','Muted native','chat')==nil)
assert(hook.Run('OnPlayerChat',nil,'Muted native')==nil)
HVM.Config.Chat.Enabled=true
''')
lua.execute((ROOT/"chat/cl_chat.lua").read_text("utf-8-sig"))
lua.execute(r'''
assert(hook.Run('PlayerBindPress',ply,'messagemode',true)==true and HVM.Chat.IsOpen)
HVM.Chat.CloseUI()
-- Accepted server echoes play on both open/closed HUD; the identity is
-- connection UserID, never a nickname or optimistic typing/submit.
local function incoming(id,nick,channel,text)
 queue={id,nick,1,channel,text or 'Message','12:10'}
 net.receivers[HVM.Chat.MessageNet]()
end
local n=#played
incoming('10:u17','Player','local')
assert(#played==n+1 and played[#played].path=='hvm/ui/chat_send_pop.wav' and played[#played].volume==0.18)
incoming('10:u17','Player','local')
assert(#played==n+1) -- duplicate
incoming('11:u33','Player','global')
assert(#played==n+2 and played[#played].path=='hvm/ui/chat_receive_pop.wav' and played[#played].volume==0.2)
incoming('12:u17','Different nick','global')
assert(#played==n+3 and played[#played].path=='hvm/ui/chat_send_pop.wav')
incoming('13:u0','Сервер','system','Rejected')
incoming('legacy','Player','global')
incoming('14:u33','Player','admin','Private unauthorized')
assert(#played==n+3)
allowed.see_admin_chat=true
incoming('15:u33','Player','admin')
assert(#played==n+4 and played[#played].path=='hvm/ui/chat_receive_pop.wav')
incoming('16:u17','Player','admin')
assert(#played==n+5 and played[#played].path=='hvm/ui/chat_send_pop.wav')
incoming('17:u17','Player','announce')
assert(#played==n+6 and played[#played].path=='hvm/ui/announcement_chime.wav')
-- No extra notification when submitting a muted/rejected message; command
-- and system response are not successful ordinary chat messages.
hook.Run('PlayerBindPress',ply,'messagemode',true)
local entry=find('DTextEntry',HVM.Chat.Frame)
entry:SetText('Rejected attempt');local before=#played;entry:OnEnter()
incoming('18:u0','Сервер','system','Текстовый чат ограничен администрацией.')
assert(#played==before)
hook.Run('PlayerBindPress',ply,'messagemode',true)
entry=find('DTextEntry',HVM.Chat.Frame)
entry:SetText('Successful attempt');before=#played;entry:OnEnter()
assert(#played==before)
incoming('19:u17','Player','local','Successful attempt')
assert(#played==before+1 and played[#played].path=='hvm/ui/chat_send_pop.wav')
-- Console say from server, not arbitrary system logs or SAM AddText output.
local n=#played
assert(hook.Run('ChatText',0,'Console','Dedicated server says hello','chat')==true)
assert(#played==n+1 and played[#played].path=='hvm/ui/chat_receive_pop.wav')
assert(hook.Run('OnPlayerChat',nil,'Dedicated server says hello')==true)
assert(#played==n+1) -- same engine event on other hook is deduplicated
assert(hook.Run('OnPlayerChat',nil,'Dedicated server says hello')==true)
assert(#played==n+2) -- the previous pair was consumed; this is a new message
assert(hook.Run('ChatText',0,'Console','Dedicated server says hello','chat')==true)
assert(#played==n+2) -- reverse-source pair consumed too
-- Interleaved order; A/B pairs must not overwrite one another.
assert(hook.Run('ChatText',0,'Console','Interleaved A','chat')==true)
assert(hook.Run('ChatText',0,'Console','Interleaved B','chat')==true)
assert(#played==n+4)
assert(hook.Run('OnPlayerChat',nil,'Interleaved A')==true)
assert(hook.Run('OnPlayerChat',nil,'Interleaved B')==true)
assert(#played==n+4)
-- Repeated same-source events are independent, and each pairs once.
assert(hook.Run('ChatText',0,'Console','Repeated','chat')==true)
assert(hook.Run('ChatText',0,'Console','Repeated','chat')==true)
assert(#played==n+6)
assert(hook.Run('OnPlayerChat',nil,'Repeated')==true)
assert(hook.Run('OnPlayerChat',nil,'Repeated')==true)
assert(#played==n+6)
now=now+0.2
assert(hook.Run('OnPlayerChat',nil,'Another real console say')==true)
assert(#played==n+7 and played[#played].path=='hvm/ui/chat_receive_pop.wav')
assert(hook.Run('ChatText',0,'Console','convar changed','servermsg')==nil)
assert(hook.Run('ChatText',0,'Console','player joined','joinleave')==nil)
assert(hook.Run('ChatText',4,'Real player','ordinary engine chat','chat')==nil)
assert(hook.Run('OnPlayerChat',ply,'not server speech')==nil)
chat.AddText('SAM command output')
assert(#played==n+7)
painted={};hook.Run('HUDPaint')
local found,system=false,false
for _,line in ipairs(painted) do
 if line=='Another real console say' then found=true elseif line=='СИСТЕМА' then system=true end
end
assert(found and system)
-- UserID 0 is an actual valid connection after engine wraparound.
ply.UserID=function() return 0 end
incoming('20:u0','Player','global')
assert(#played==n+8 and played[#played].path=='hvm/ui/chat_send_pop.wav')
ply.UserID=function() return 17 end
-- Real chat DTextEntry callbacks continue to paint native input and caret;
-- the overlay only follows a simple appended character.
hook.Run('PlayerBindPress',ply,'messagemode',true)
entry=find('DTextEntry',HVM.Chat.Frame)
motionDraws={};local nativeDrawCount=nativeEntryDraws or 0
entry:SetCaretPos(1);entry:SetText('Я');entry:Paint(entry.w,entry.h)
assert(#motionDraws==1 and motionDraws[1].text=='Я' and motionDraws[1].scale<.2)
assert(nativeEntryDraws==nativeDrawCount+1 and lastNativeAlpha==0 and lastCursorAlpha>0 and entry:GetCaretPos()==1 and entry:GetText()=='Я')
now=now+0.08;entry:SetCaretPos(2);entry:SetText('Я8')
motionDraws={};entry:Paint(entry.w,entry.h);assert(#motionDraws==2 and motionDraws[2].text=='8')
entry.selectedFrom=0;entry.selectedTo=2
motionDraws={};entry:Paint(entry.w,entry.h);assert(#motionDraws==0 and lastNativeAlpha>0 and entry:GetText()=='Я8')
entry.selectedFrom=0;entry.selectedTo=0
entry:SetText('pasted multi');entry:SetCaretPos(12)
motionDraws={};entry:Paint(entry.w,entry.h);assert(#motionDraws==0)
entry:SetText('');entry:SetCaretPos(0);entry:SetText('A');entry:SetCaretPos(1)
entry:OnMousePressed(MOUSE_RIGHT);motionDraws={};entry:Paint(entry.w,entry.h)
assert(#motionDraws==0 and entry.mouse==MOUSE_RIGHT)
-- Independently refreshing the renderer upgrades the existing entry on
-- Paint without changing its text or caret, and status identifies instance.
local originalFactory=HVM.Chat.CreateTypingMotion
local originalVersion=HVM.Chat.TypingMotionVersion
HVM.Chat.TypingMotionVersion='test-refresh'
HVM.Chat.CreateTypingMotion=function(font)
 local motion=originalFactory(font);motion.Version='test-refresh';return motion
end
entry:Paint(entry.w,entry.h)
local instance=HVM.Chat.GetTypingMotionStatus()
assert(instance=='test-refresh' and entry:GetText()=='A' and entry:GetCaretPos()==1)
HVM.Chat.CreateTypingMotion=originalFactory;HVM.Chat.TypingMotionVersion=originalVersion
entry:Paint(entry.w,entry.h);assert(HVM.Chat.GetTypingMotionStatus()==originalVersion)
HVM.Chat.CloseUI();assert(HVM.Chat.GetTypingMotionStatus()==nil)

-- Local preference menu: current defaults inherited, no write merely opening.
local base=HVM.Config.Chat
local baseDuration,baseEnabled,baseSounds,baseSoundPrefs=base.TypingAnimation.Duration,base.TypingAnimation.Enabled,base.MessageSounds,base.SoundPreferences
local function preference() return HVM.Chat.GetChatPreferences() end
local function setting(parent,id)
 for _,p in ipairs(parent.children) do if rawget(p,'HVMChatSetting')==id then return p end end
end
assert(preference().Duration==baseDuration and preference().Enabled and preference().MessageSounds)
hook.Run('PlayerBindPress',ply,'messagemode',true)
f=HVM.Chat.Frame;entry=find('DTextEntry',f)
entry:SetText('draft 123');entry:SetCaretPos(3)
local writes,packets=convarWrites,#sent
local gear=setting(f,'gear')
assert(gear and gear.x+gear.w<=f.w-30)
polys={};gear:Paint(gear.w,gear.h)
assert(#polys==24,'solid gear has eight teeth with three contiguous segments each')
for _,quad in ipairs(polys) do
 assert(#quad==4)
 for _,v in ipairs(quad) do
  local dx,dy=v.x-12.5,v.y-12.5
  assert(v.x>=3 and v.x<=22 and v.y>=3 and v.y<=22 and dx*dx+dy*dy>=3.09^2)
 end
end
gear:DoClick()
local settings=HVM.Chat.SettingsPanel
assert(IsValid(settings) and rawget(settings,'parent')~=f and settings.popup and not settings.keyboard)
assert(convarWrites==writes and #sent==packets and focus==entry and entry:GetText()=='draft 123' and entry:GetCaretPos()==3)
assert(settings.x==f.x+f.w+8)
-- Header ping stays left of the gear; the label and close button remain separate.
boxes={};f:Paint(f.w,f.h)
local bars=0
for _,box in ipairs(boxes) do if box.w==4 and box.x>=f.w-92 and box.x<=f.w-78 then bars=bars+1;assert(box.x+box.w<gear.x) end end
assert(bars==3)
-- Slider only writes on an actual user move, clamped/quantized.
local dismiss=setting(settings,'close');assert(IsValid(dismiss))
local focusBefore=focus;local soundBefore=#played
boxes={};dismiss:Paint(dismiss.w,dismiss.h);local idle=boxes[1].color.a
local originalHover=dismiss.IsHovered;dismiss.IsHovered=function()return true end
now=now+.16;boxes={};dismiss:Paint(dismiss.w,dismiss.h)
assert(boxes[1].color.r>230 and boxes[1].color.a>idle+80 and focus==focusBefore and #played==soundBefore)
dismiss.IsHovered=originalHover;settings:Think();assert(settings.alpha==255)
assert(setting(settings,'global').y-setting(settings,'local').y>=setting(settings,'local').h+4)
local slider=setting(settings,'duration');slider:TranslateValues(.6,.5)
assert(preference().Duration==.24 and base.TypingAnimation.Duration==baseDuration)
setting(settings,'slower'):DoClick();assert(preference().Duration==.25)
setting(settings,'faster'):DoClick();assert(preference().Duration==.24)
slider:TranslateValues(4,.5);assert(preference().Duration==.35)
slider:TranslateValues(-2,.5);assert(preference().Duration==.08)
setting(settings,'animation'):DoClick();assert(not preference().Enabled and base.TypingAnimation.Enabled==baseEnabled)
-- A local graphics toggle never changes the text or caret, and immediately
-- disables the motion layer while the native input remains usable.
entry:SetCaretPos(10);entry:SetText('draft 1234')
motionDraws={};entry:Paint(entry.w,entry.h);assert(#motionDraws==0 and lastNativeAlpha>0 and focus==entry)
setting(settings,'animation'):DoClick();assert(preference().Enabled and focus==entry)
entry:SetCaretPos(11);entry:SetText('draft 12345')
motionDraws={};local oldScissor=scissorWrites
entry:Paint(entry.w,entry.h);assert(#motionDraws==1 and lastNativeAlpha==0)
-- The adjacent popup must paint independently after each animated glyph.
boxes={};settings:Paint(settings.w,settings.h)
assert(scissorWrites==oldScissor and IsValid(settings) and settings:IsVisible() and #boxes>=3)
-- Disable while the currently animated glyph is still active, on the same
-- frame; a real archived ConVar must change synchronously and never leave glow.
local animation=setting(settings,'animation')
boxes={};animation:Paint(animation.w,animation.h)
assert(boxes[#boxes].color.g>boxes[#boxes].color.r and boxes[#boxes].color.g>boxes[#boxes].color.b)
local writesBefore=directWrites
animation:DoClick()
assert(directWrites==writesBefore+1 and not preference().Enabled)
motionDraws={};entry:Paint(entry.w,entry.h);assert(#motionDraws==0 and lastNativeAlpha>0 and scissorWrites==oldScissor)
boxes={};animation:Paint(animation.w,animation.h)
assert(boxes[#boxes].color.g<140 and boxes[#boxes].color.b<160)
animation:DoClick()
assert(preference().Enabled and focus==entry)

-- Mute only ordinary send/receive (including real server say); announcements,
-- typing and UI click remain independent.
now=now+3;hook.Run('Think')
setting(settings,'messages'):DoClick();assert(not preference().MessageSounds and base.MessageSounds==baseSounds)
local before=#played
incoming('settings-a:u17','Me','local')
incoming('settings-b:u33','Other','global')
incoming('settings-c:u33','Other','admin')
assert(hook.Run('ChatText',0,'Console','Muted settings server say','chat')==true)
assert(#played==before)
incoming('settings-ann:u17','Me','announce')
assert(#played==before+1 and played[#played].path=='hvm/ui/announcement_chime.wav')
now=now+1;entry:SetText('typing with muted notifications')
assert(played[#played].path=='hvm/ui/typing_tick.wav')
-- Individual category toggles override the aggregate ordinary setting.
setting(settings,'local'):DoClick()
assert(preference().LocalSounds and not preference().GlobalSounds and not preference().AdminSounds and not preference().SystemSounds)
before=#played
incoming('settings-local-send:u17','Me','local');incoming('settings-local-recv:u33','Other','local')
assert(#played==before+2 and played[before+1].path=='hvm/ui/chat_send_pop.wav' and played[before+2].path=='hvm/ui/chat_receive_pop.wav')
incoming('settings-no-global:u33','Other','global');assert(#played==before+2)
setting(settings,'local'):DoClick()
setting(settings,'global'):DoClick();before=#played
incoming('settings-only-global:u33','Other','global')
incoming('settings-no-local:u33','Other','local')
assert(#played==before+1 and played[#played].path=='hvm/ui/chat_receive_pop.wav')
setting(settings,'global'):DoClick()
setting(settings,'admin'):DoClick();before=#played
incoming('settings-only-admin:u33','Staff','admin');incoming('settings-no-local2:u33','Other','local')
assert(#played==before+1);setting(settings,'admin'):DoClick()
setting(settings,'system'):DoClick();before=#played
assert(hook.Run('ChatText',0,'Console','System speaker enabled','chat')==true)
incoming('settings-no-global2:u33','Other','global');chat.AddText('Silent generic log')
assert(#played==before+1 and played[#played].path=='hvm/ui/chat_receive_pop.wav')
setting(settings,'system'):DoClick()
-- Typing and announcement switches are independent of every ordinary one.
now=now+1;setting(settings,'typing'):DoClick();before=#played
now=now+1;entry:SetText('silent typing');assert(#played==before)
setting(settings,'typing'):DoClick();now=now+1;entry:SetText('audible typing')
assert(played[#played].path=='hvm/ui/typing_tick.wav')
now=now+1;incoming('settings-ann1:u17','Me','announce')
before=#played;incoming('settings-ann2:u33','Other','announce');assert(#played==before)
setting(settings,'announcements'):DoClick();before=#played
now=now+1;hook.Run('Think');incoming('settings-muted-ann:u17','Me','announce')
assert(#played==before)
setting(settings,'announcements'):DoClick();before=#played
hook.Run('Think');assert(#played==before,'muted announced queue must not replay')
incoming('settings-unmuted-ann:u17','Me','announce')
assert(#played==before+1 and played[#played].path=='hvm/ui/announcement_chime.wav')
-- Drag to a right screen edge, fallback to left, then 21:9 uses right.
f:SetPos(1280-f.w,10);settings:Think()
assert(settings.x+settings.w<=1280 and settings.x<f.x and settings.y>=0)
local oldW,oldH=ScrW,ScrH
function ScrW() return 2560 end
function ScrH() return 1080 end
f:SetPos(1400,800);settings:Think()
assert(settings.x==f.x+f.w+8 and settings.y+settings.h<=1080)
function ScrW() return 640 end
function ScrH() return 480 end
f:SetPos(20,25);settings:Think()
assert(settings.x>=0 and settings.x+settings.w<=640 and settings.y+settings.h<=480)
ScrW,ScrH=oldW,oldH
-- Key shortcuts preserve entry focus and escape dismisses settings, not chat.
altHeld=true;entry:OnKeyCodeTyped(KEY_RIGHT);altHeld=false
assert(preference().Duration==.09 and focus==entry)
entry:OnKeyCodeTyped(KEY_ESCAPE)
assert(HVM.Chat.IsOpen and not IsValid(settings) and focus==entry)
entry:OnKeyCodeTyped(KEY_F2);settings=HVM.Chat.SettingsPanel
assert(IsValid(settings) and not preference().MessageSounds and preference().Duration==.09)
-- Native frame/pause fallback must also close settings first, preserving chat.
assert(hook.Run('OnPauseMenuShow')==false and HVM.Chat.IsOpen and not IsValid(settings))
entry:OnKeyCodeTyped(KEY_F2);settings=HVM.Chat.SettingsPanel
f:OnKeyCodePressed(KEY_ESCAPE);assert(HVM.Chat.IsOpen and not IsValid(settings))
entry:OnKeyCodeTyped(KEY_F2);settings=HVM.Chat.SettingsPanel
HVM.Chat.CloseUI();assert(not IsValid(settings) and not HVM.Chat.SettingsPanel)
-- A closed HUD message is silent as well. New chat instance keeps the choice.
before=#played;incoming('settings-d:u33','Other','global');assert(#played==before)
hook.Run('PlayerBindPress',ply,'messagemode',true)
f=HVM.Chat.Frame;entry=find('DTextEntry',f);setting(f,'gear'):DoClick();settings=HVM.Chat.SettingsPanel
assert(not preference().MessageSounds and preference().Duration==.09)
-- Reset to the currently loaded server config, not the former fixed values.
base.TypingAnimation.Duration=.21;base.TypingAnimation.Enabled=false;base.MessageSounds=false
base.SoundPreferences={Local=false,Global=false,Admin=false,System=false,Typing=false,Announcement=false}
setting(settings,'reset'):DoClick()
assert(preference().Duration==.21 and not preference().Enabled and not preference().MessageSounds
 and not preference().TypingSounds and not preference().AnnouncementSounds)
for key,cv in pairs(localConVars) do if not key:find('hvm_chat_pos_',1,true) then assert(cv.value=='-1') end end
base.TypingAnimation.Duration=baseDuration;base.TypingAnimation.Enabled=baseEnabled;base.MessageSounds=baseSounds;base.SoundPreferences=baseSoundPrefs
assert(preference().Duration==baseDuration and preference().Enabled and preference().MessageSounds and preference().TypingSounds and preference().AnnouncementSounds)
before=#played;incoming('settings-e:u33','Other','global');assert(#played==before+1)
entry:SetText('resize draft');entry:SetCaretPos(4)
local oldPanel=settings
hook.Run('OnScreenSizeChanged')
assert(not IsValid(oldPanel) and IsValid(HVM.Chat.SettingsPanel))
entry=find('DTextEntry',HVM.Chat.Frame)
assert(entry:GetText()=='resize draft' and entry:GetCaretPos()==4 and focus==entry)
-- Persistent normalized CHAT positioning anchors the closed feed and never
-- renders a duplicate while the editable chat is open.
f=HVM.Chat.Frame;f:SetPos(310,70)
incoming('anchor-message:u33','Other','global','Anchor fixture')
boxes={};hook.Run('HUDPaint');assert(#boxes==0)
HVM.Chat.CloseUI();assert(not HVM.Chat.SettingsPanel)
boxes={};hook.Run('HUDPaint')
assert(#boxes>=1 and boxes[1].x==312 and boxes[1].y+boxes[1].h==70+410-67)
assert(localConVars.hvm_chat_pos_x.value~='-1' and localConVars.hvm_chat_pos_y.value~='-1')
hook.Run('PlayerBindPress',ply,'messagemode',true);f=HVM.Chat.Frame
assert(f.x==310 and f.y==70)
HVM.Chat.CloseUI()
-- Resolution change maps both the open chat and passive feed to the same
-- normalized location; every drawn card stays within the new viewport.
function ScrW() return 2560 end
function ScrH() return 1080 end
hook.Run('PlayerBindPress',ply,'messagemode',true);f=HVM.Chat.Frame
local anchorX,anchorY=f.x,f.y
assert(anchorX>310 and anchorY>70)
HVM.Chat.CloseUI();boxes={};hook.Run('HUDPaint')
assert(boxes[1].x==anchorX+2 and boxes[1].y+boxes[1].h==anchorY+410-67)
for _,b in ipairs(boxes) do assert(b.x>=0 and b.y>=0 and b.x+b.w<=2560 and b.y+b.h<=1080) end
ScrW,ScrH=oldW,oldH
-- Oversized newest preview is bounded to complete lines, not off-screen,
-- while its full message remains in history (normal WrapText mocked large).
local oldWrap=HVM.UI.WrapText
HVM.UI.WrapText=function(text,font,width)
 if text=="Long anchor fixture" then return text..string.rep("\nextra line",30),600 end
 return oldWrap(text,font,width)
end
incoming('anchor-long:u33','Other','global','Long anchor fixture')
boxes={};hook.Run('HUDPaint')
assert(#boxes>=1 and boxes[1].y>=22 and boxes[1].y+boxes[1].h<=720)
local oldMeasure,oldFit=surface.GetTextSize,HVM.UI.FitText
local measures=0
surface.GetTextSize=function(text) measures=measures+1;return oldMeasure(text) end
HVM.UI.FitText=function(...) measures=measures+1;return oldFit(...) end
hook.Run('HUDPaint');assert(measures==0)
HVM.UI.TextLayoutRevision=(HVM.UI.TextLayoutRevision or 0)+1
hook.Run('HUDPaint');assert(measures>0)
surface.GetTextSize,HVM.UI.FitText=oldMeasure,oldFit
HVM.UI.WrapText=oldWrap
-- Exercise old archived master migration and existing-name CreateClientConVar behavior.
localConVars.hvm_chat_message_sounds:SetString('0')
localConVars.hvm_chat_typing_animation:SetString('0')
assert(not preference().Enabled and not preference().LocalSounds and not preference().GlobalSounds
 and preference().TypingSounds and preference().AnnouncementSounds)
''')
lua.execute((ROOT/"chat/cl_chat.lua").read_text("utf-8-sig"))
lua.execute(r'''
assert(not HVM.Chat.GetChatPreferences().Enabled and not HVM.Chat.GetChatPreferences().LocalSounds)
assert(HVM.Chat.GetChatPreferences().TypingSounds and HVM.Chat.GetChatPreferences().AnnouncementSounds)
hook.Run('PlayerBindPress',ply,'messagemode',true)
local f=HVM.Chat.Frame
assert(f.x==310 and f.y==70,"position must survive module refresh and previously existing convars")
HVM.Chat.CloseUI()
''')
print("PASS: native VGUI focus, direct ConVar/refresh persistence, independent sound categories, green/gray animation switch, vector gear, passive HUD positioning and resize")

# The private server receipt uses the existing system channel intentionally;
# a nonstaff player can see THEIR authorized packet, and the admin tab shows
# it too. Existing history handles duplicate network IDs normally.
lua.execute(r"""
allowed.see_admin_chat=false;allowed.hvm_chat_announce=false
local text="Staff → Player: -7 XP. Saved."
local function receipt() queue={'xp-receipt:s','Server',0,'system',text,'12:06'};net.receivers[HVM.Chat.MessageNet]() end
local function rows()
 local count=0;for _,p in ipairs(panels) do if IsValid(p) and p.kind=='RichText' and p.body==text then count=count+1 end end
 return count
end
receipt();receipt();painted={};hook.Run('HUDPaint')
local found=false;for _,v in ipairs(painted) do if type(v)=='string' and v:find('-7 XP',1,true) then found=true end end
assert(found)
hook.Run('PlayerBindPress',ply,'messagemode',true);assert(rows()==1)
local function button(id)
 for _,child in ipairs(HVM.Chat.Frame.children) do if rawget(child,'HVMChatChannel')==id then return child end end
end
button('local'):DoClick();assert(rows()==1)
allowed.see_admin_chat=true;timers['HVM.Chat.OpenTick']()
button('admin'):DoClick();assert(rows()==1)
HVM.Chat.CloseUI()
""")
print("PASS XP private system receipt actual client receiver, closed HUD and every chat filter incl ordinary target/admin, duplicate ID suppressed")

# Native SAM's send_message ends in chat.AddText with colored fragments.
# HVM captures that exact path for the ordinary affected player.
lua.execute(r"""
allowed.see_admin_chat=false
chat.AddText(Color(13,130,223),"Staff",Color(236,240,241)," выдал вам ",Color(0,230,64),"7",Color(236,240,241)," XP.")
local receipt="Staff выдал вам 7 XP."
hook.Run('PlayerBindPress',ply,'messagemode',true)
local count=0;for _,p in ipairs(panels) do if IsValid(p) and p.kind=='RichText' and p.body==receipt then count=count+1 end end
assert(count==1);HVM.Chat.CloseUI()
""")
print("PASS XP native SAM colored AddText path appears once in ordinary player's HVM chat")
