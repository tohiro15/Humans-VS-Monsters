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
TEXT_ALIGN_LEFT=0 TEXT_ALIGN_CENTER=1 TEXT_ALIGN_RIGHT=2 TEXT_ALIGN_TOP=3
local theme={Text=Color(235,241,245),Muted=Color(180,195,207),Raised=Color(49,67,86),Surface=Color(39,53,70),
 Background=Color(31,43,58),Border=Color(108,132,155),Danger=Color(255,156,127)}
HVM={Config={UI={}},UI={Theme=theme},Constants={Team={MONSTERS=2,HUMANS=1}},TeamPicker={IsOpen=false}}
function HVM.UI.FitText(text) return text end
function HVM.UI.WrapText(text) return text,18 end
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
surface={CreateFont=function(id,data) createdFonts[id]=data end,PlaySound=noop,SetFont=noop,GetTextSize=function(text) return py_len(text)*7,16 end,SetDrawColor=noop,DrawRect=noop}
painted,boxes,paintedFonts={},{},{}
draw={RoundedBox=function(_,x,y,w,h,c) boxes[#boxes+1]={x=x,y=y,w=w,h=h,color=c} end,
 SimpleText=function(s,font) painted[#painted+1]=s;paintedFonts[s]=font end,SimpleTextOutlined=noop,
 DrawText=function(s) painted[#painted+1]=s end}
gui={EnableScreenClicker=function(v) clicker=v end}
input={}
function GetConVar() return {GetBool=function() return true end} end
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
function methods:SetSize(w,h) self.w,self.h=w,h end
function methods:SetWide(w) self.w=w end
function methods:SetTall(h) self.h=h end
function methods:GetWide() return self.w or 100 end
function methods:GetTall() return self.h or 20 end
function methods:SetText(s) self.text=s;if self.kind=='DTextEntry' and rawget(self,'OnChange') then self:OnChange() end end
function methods:GetText() return self.text or '' end
function methods:SetVisible(v) self.visible=v end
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
panels={}
vgui={Create=function(kind,parent)
 local p=setmetatable({kind=kind,parent=parent,children={},visible=true},{__index=function(_,k)
  if k=='invalid' or k=='lblTitle' or k=='Dragging' or k=='bar' then return nil end
  return methods[k] or noop
 end})
 if kind=='DScrollPanel' then
  p.bar={CanvasSize=100,scroll=0,SetScroll=function(self,v) self.scroll=v end,GetScroll=function(self) return self.scroll end,
    SetWide=noop,SetHideButtons=noop}
 end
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
 for _,box in ipairs(boxes) do if box.x>=f.w-60 and box.x<=f.w-46 and box.w==4 and box.color.a==255 then active=active+1 end end
 assert(active==case[2])
end
local qualityFn=HVM.UI.PingQuality;HVM.UI.PingQuality=nil
boxes={};ply.latency=100;f:Paint(f.w,f.h)
local active=0
for _,box in ipairs(boxes) do if box.x>=f.w-60 and box.x<=f.w-46 and box.w==4 and box.color.a==255 then active=active+1 end end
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
local expectedAudio={['hvm/ui/kenney_hover.wav']=0.065,['hvm/ui/tactile_click.wav']=0.11,
 ['hvm/ui/typing_tick.wav']=0.04,['hvm/ui/chat_send_pop.wav']=0.18,['hvm/ui/chat_receive_pop.wav']=0.2,['hvm/ui/announcement_chime.wav']=0.17}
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
''')
print("PASS: native VGUI focus/drag, direct announcement tab/read-only permission, 3/2/1 ping bars, private admin history/revocation, slash hints, accepted sender/recipient sounds, rejection silence and reload")
