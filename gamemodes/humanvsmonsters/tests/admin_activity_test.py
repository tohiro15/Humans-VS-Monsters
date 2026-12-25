"""Client-only regression for the native SAM current-staff roster V3.

The installed SUI ColumnSheet and SAM.PlayerLine implementations execute
directly; only engine panels, drawing, clipboard and networking are mocked.
Server SQLite/SAM DB and authorization are exercised in admin_activity_server_test.py.
"""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
ADDONS = ROOT.parents[1] / "addons"
TAB = ADDONS / "[admin-system] sam/lua/sam/menu/tabs/hvm_admins.lua"
# The distributable original HVM module must agree with the live installed tab.
assert TAB.read_bytes() == (ROOT / "integrations/sam/hvm_admins.lua").read_bytes()
COLUMN = ADDONS / "[admin-system] sui/lua/sui/vgui/sui_zcolumn_sheet.lua"
PLAYERLINE = ADDONS / "[admin-system] sam/lua/sui/vgui/sam_player_line.lua"
client = LuaRuntime(unpack_returned_tuples=True)
client.execute(r'''
SERVER=false CLIENT=true
now=0;allow=true;rankAllow=true
function RealTime()return now end
function IsValid(p)return type(p)=='table' and p.valid~=false end
function noop()end
function Color(...)return setmetatable({...},{__index={Unpack=function(self)return unpack(self)end}}) end
engine={ActiveGamemode=function()return '' end}
HVM=nil
SAM_TAB_TITLE_FONT='title';SAM_TAB_DESC_FONT='desc'
TOP=1;FILL=2;RIGHT=3;LEFT=4;BOTTOM=5;MOUSE_LEFT=1
TEXT_ALIGN_LEFT=0;TEXT_ALIGN_CENTER=1;TEXT_ALIGN_TOP=0;TEXT_ALIGN_RIGHT=2;TEXT_ALIGN_BOTTOM=3
permissionCalls=0
local ply={HasPermission=function(_,p) permissionCalls=permissionCalls+1;return p=='hvm_admin_activity' and allow or p=='setrankid' and rankAllow end,
 CanTargetRank=function(_,rank)return rank~='superadmin' end}
function LocalPlayer()return ply end
local prototypes={}
function newpanel(kind,parent)
    local p={kind=kind,parent=parent,children={},valid=true,choices={},visible=true,alpha=255,w=800,h=30}
    local proto=prototypes[kind]
    function p:Add(k)local child=newpanel(k,self);self.children[#self.children+1]=child;return child end
    function p:GetChildren()return self.children end
    function p:GetParent()return self.parent end
    function p:SetText(t)self.text=t end
    function p:GetText()return self.text or '' end
    function p:SetTooltip(t)self.tooltip=t end
    function p:SetValue(t)self.value=t; self.text=t end
    function p:GetValue()return self.value or self.text or '' end
    function p:AddChoice(text,v,select)
      self.choices[#self.choices+1]={text,v or nil} -- native drops false values
      if select then self:SetValue(text) end
    end
    function p:Clear()self.children={};self.choices={} end
    function p:GetCanvas()return self end
    if kind:match("^SAM%.") then function p:On(k,f)self[k]=f end end
    function p:IsValid()return self.valid end
    function p:SetParent(value)self.parent=value end
    function p:SetVisible(value)self.visible=value end
    function p:IsVisible()return self.visible end
    function p:SetAlpha(value)self.alpha=value end
    function p:AlphaTo(value,_,_,callback)self.alpha=value;if callback then callback(nil,self)end end
    function p:SetFont(f)self.font=f end
    function p:GetFont()return self.font or 'mock' end
    function p:SetWide(w)self.w=w end
    function p:GetWide()return self.w end
    function p:SetTall(h)self.h=h end
    function p:GetTall()return self.h end
    function p:CursorPos()return self.cx or 0,self.cy or 0 end
    function p:SetSize(w,h)self.w=w;self.h=h or self.h end
    function p:GetSize()return self.w,self.h end
    function p:GetTextSize()return #self:GetText()*4,16 end
    function p:SizeToContents()local w,h=self:GetTextSize();self:SetSize(w,h)end
    function p:SizeToContentsY()self.h=16 end
    function p:Dock(v)self.dock=v end
    function p:SetEnabled(v)self.enabled=v end
    function p:IsEnabled()return self.enabled~=false end
    function p:Remove()
      if self.OnRemove then self:OnRemove() end
      self.valid=false
    end
    if kind=='SAM.ScrollPanel' then p.VBar={SetScroll=noop} end
    if kind=='SAM.Menu' then
      p.options={}
      function p:AddOption(label,fn) self.options[label]=fn end
      function p:AddSpacer()end
      function p:Open()self.open=true end
      function p:SetMinimumWidth(w)self.minimum=w end
    end
    if kind=='SAM.Image' then function p:SetImage(url)self.url=url end end
    local mt={__index=function(_,k)
      if proto and proto[k] then return proto[k] end
      if k=="On" or k=="OnRemove" then return nil end
      if k:match("^[A-Z]") then return noop end
    end}
    setmetatable(p,mt)
    if proto and proto.Init then proto.Init(p) end
    return p
end
root=newpanel('root')
frame=newpanel('frame');frame.children={root}
CURRENT_SUI={name='SAM',GetColor=function()return Color(1,1,1)end,Scale=function(x)return x end,
 ScaleEven=function(x)return x end,CreateFont=function(n)return n end}
sui={TDLib={LibClasses={On=function(self,k,f)self[k]=f end,CircleAvatar=function(p)p.SetSteamID=noop end,CircleClick2=noop},
 RoundedBox=noop},draw_material=noop,lerp_color=noop,
 register=function(name,panel,base)
   if name=='ColumnSheet' then nativeColumn=panel else prototypes['SAM.'..name]=panel end
 end}
util={SteamIDTo64=function(id)return id end}
vgui={Create=function(kind,parent)return newpanel(kind,parent)end}
sam={permissions={exists=function()return true end},SUI=CURRENT_SUI,
 language={ui=function(x)return x end},
 ranks={get_ranks=function()return {admin={immunity=50},vip={immunity=2},superadmin={immunity=100},user={immunity=0}} end},
 menu={get=function()return frame end,add_tab=function(icon,f,check,pos)
   tabIcon=icon;tab=f;tabcheck=check;assert(pos==2.5)
 end,create_querybox=function()
   local p=newpanel('SAM.Query');p.save=newpanel('SAM.Button',p)
   function p:SetCallback(fn)self.callback=fn end
   return p
 end}}
function SortedPairsByMemberValue(t)
 local keys={} for k in pairs(t) do keys[#keys+1]=k end table.sort(keys)
 local i=0 return function()i=i+1;local k=keys[i];if k then return k,t[k] end end
end
copied=nil;commands={};timers={}
function SetClipboardText(v)copied=v end
function RunConsoleCommand(...)commands[#commands+1]={...} end
timer={Simple=function(_,f)timers[#timers+1]=f end}
hook={handlers={}}
function hook.Add(n,id,f)hook.handlers[n]=f end
net={read={},writes={},receivers={},sent={}}
function net.Receive(k,f)net.receivers[k]=f end
function net.Start(k)net.writes={k} end
function net.WriteUInt(v,b)net.writes[#net.writes+1]=v end
function net.WriteBool(v)net.writes[#net.writes+1]=v end
function net.WriteString(v)net.writes[#net.writes+1]=v end
function net.SendToServer()net.sent[#net.sent+1]=net.writes end
function net.ReadUInt()return table.remove(net.read,1) end
function net.ReadBool()return table.remove(net.read,1) end
function net.ReadString()return table.remove(net.read,1) end
function response(...)net.read={...};net.receivers['HVM.AdminActivity.ResponseV3']()end
surface={SetDrawColor=function(c)lastColor=c end,DrawPoly=function(p)lastPoly=p end,
 DrawRect=noop,DrawOutlinedRect=noop,DrawLine=noop,SetFont=noop,GetTextSize=function(s)return #s*4,12 end}
draw={NoTexture=noop,RoundedBox=noop,SimpleText=noop}
''')
client.execute(COLUMN.read_text("utf-8-sig"))
client.execute(PLAYERLINE.read_text("utf-8-sig"))
client.execute(TAB.read_text("utf-8-sig"))
client.execute(r'''
assert(not tabcheck())
HVM={Config={Administration={Activity={Enabled=true}}}}
assert(tabcheck())
permissionCalls=0;for i=1,60 do hook.handlers.Think() end;assert(permissionCalls==0)
root.SetActiveTab=nativeColumn.SetActiveTab
root.GetActiveTab=nativeColumn.GetActiveTab
commandsTab={active=true,panel=root:Add('Panel')}
root.active_tab=commandsTab
local image=newpanel('SAM.Image');image.url=tabIcon
adminTab={load_func=tab,img=image}
root.tabs={commandsTab,adminTab}
root:SetActiveTab(adminTab)
panel=adminTab.panel
assert(panel and panel.kind=='Panel' and panel.On==nil and panel:IsVisible()
    and panel.tab==adminTab and not commandsTab.panel:IsVisible())
assert(type(image.Draw)=='function');image:Draw(48,48)
assert(lastColor[1]==232 and lastColor[2]==232 and lastColor[3]==232 and #lastPoly==13)
local children=#root.children
root:SetActiveTab(commandsTab);assert(not panel:IsVisible() and commandsTab.panel:IsVisible())
root:SetActiveTab(adminTab);assert(panel==adminTab.panel and panel:IsVisible() and #root.children==children)
panel:Think()
assert(#net.sent==1 and net.sent[1][1]=='HVM.AdminActivity.RequestV3')
assert(net.sent[1][3]==0 and net.sent[1][4]==1 and net.sent[1][5]==3 and net.sent[1][6]==true and net.sent[1][7]==1)
local first=net.sent[1][2]
local future=os.time()+7200
local function roster(token,page,total)
 response(token,0,true,2,total or 36,page or 1,25,1,31,1728000000,
  '76561198000000001','Первый','admin','STEAM_0:1:101',true,2,1728000000,6,0,3661,
  '76561198000000002','Другой','superadmin','STEAM_0:0:102',false,0,0,0,future,0)
end
roster(first)
assert(#panel.roster.children==2 and panel.rows[1].duty==3661 and panel.rows[2].online==false)
assert(panel.pageLabel.text=='1/2' and panel.next.enabled and not panel.previous.enabled)
permissionCalls=0;for i=1,60 do panel:Think() end;assert(permissionCalls==0)
hook.handlers.Think();assert(permissionCalls==1)
local line=panel.roster.children[1]
assert(line.kind=='SAM.PlayerLine' and line.container and line.name.text=='Первый' and line.rank.text=='admin')
assert(line.name:GetWide()==#line.name.text*4+1) -- rank immediately after actual nick
assert(line.statusLabel.text=='В сети' and line.statusLabel.tooltip:find('Без ввода 5 мин',1,true))
assert(line.dutyLabel.text=='1 ч 01 мин' and line.expiryLabel.text=='Бессрочно')
assert(panel.roster.children[2].statusLabel.text=='Не в сети')
assert(panel.roster.children[2].expiryLabel.text~='Бессрочно')
assert(not panel.detailOpen)
-- Search and sorting use native DComboBox data and reset page to one.
panel.next:DoClick();now=1;panel:Think()
assert(net.sent[2][4]==2)
panel.search:SetValue('STEAM_0:1');panel.fieldBox:OnSelect(1,'SteamID',1)
panel.orderBox:OnSelect(2,'По возрастанию','ASC')
panel.sortBox:OnSelect(2,'Имя',0)
-- Keep the newer search queued while the previous page is in flight.
now=2;panel:Think();assert(#net.sent==2)
roster(net.sent[2][2],2)
assert(panel.pageLabel.text=='1/2')
panel:Think()
local req=net.sent[3]
assert(req[4]==1 and req[5]==0 and req[6]==false and req[7]==1 and req[8]=='STEAM_0:1')
roster(req[2],1,2)
assert(panel.pageLabel.text=='1/1' and not panel.next.enabled)
line=panel.roster.children[1]
-- Actual native row plus right details pane. Compact layout preserves columns.
line.detailsButton:DoClick()
panel.content:PerformLayout(800)
assert(panel.detailOpen and panel.detailsPane:IsVisible() and panel.detailsPane:GetWide()==360)
line:PerformLayout(450,34)
assert(line.dutyCell:GetWide()+line.expiryCell:GetWide()+line.container:GetParent():GetWide()+68<=450)
assert(line.dutyLabel.text=='1ч 01м' and line.expiryLabel.text=='Бессрочно' and line.name.font=='HVMAdminCompactName')
local other=panel.roster.children[2];other:PerformLayout(450,34)
assert(other.rank.text=='superadmin' and other.rank.font=='HVMAdminCompactRank')
line:PerformLayout(800,34);assert(line.dutyLabel.text=='1 ч 01 мин' and line.name.font==line.originalNameFont)
now=3;panel:Think();local historyToken=net.sent[4][2]
assert(net.sent[4][3]==1 and net.sent[4][4]=='76561198000000001')
local month=1727740800
assert(net.sent[4][5]==month and panel.monthLabel.text=='Октябрь 2024 · UTC' and not panel.monthNext.enabled)
local payload={historyToken,1,true,'76561198000000001',month,month,4}
for i=1,4*24 do
 local measured=i<=24 or i>48
 payload[#payload+1]=measured and 1 or 0;payload[#payload+1]=measured and 2 or 0
 payload[#payload+1]=measured and 1 or 0;payload[#payload+1]=measured and 3 or 0
 payload[#payload+1]=measured;payload[#payload+1]=measured and i>48
end
response(unpack(payload));assert(panel.history.game==72 and panel.history.duty==144 and panel.day==4)
assert(panel.history.days[2].recorded==false and panel.history.days[1].outsideKnown==false
 and panel.history.days[4].outsideKnown and panel.history.outside==216 and not panel.history.outsideKnown)
assert(panel.notice.text:find('Найдено:',1,true) and #panel.roster.children==2)
local cal=panel.dailyChart;cal:SetSize(350,185);cal:Paint(350,185)
-- October 1 2024 is Tuesday (first slot Monday), date 2 is Wednesday.
cal:OnCursorMoved(125,27);assert(cal.tooltip:find('Нет записей',1,true))
cal.cx,cal.cy=75,27;cal:OnMousePressed(MOUSE_LEFT);assert(panel.day==1)
cal:OnCursorMoved(75,27);assert(cal.tooltip:find('неполные данные',1,true))
local hourly=panel.hourlyChart;hourly:SetSize(350,100);hourly:Paint(350,100)
hourly:OnCursorMoved(40,20);assert(hourly.tooltip:find('01 с',1,true) and hourly.tooltip:find('неполные данные',1,true))
hourly:OnCursorExited();assert(panel.hoverInfo.text:find('Дежурство',1,true))
-- Month navigation cannot enter future; old response doesn't replace new month.
panel.monthPrev:DoClick();assert(panel.monthLabel.text=='Сентябрь 2024 · UTC')
assert(not panel.totals.text:find('Данные',1,true) and not panel.history and not panel.selectedDate)
now=4;panel:Think();assert(net.sent[5][5]==1725148800)
response(unpack(payload));assert(not panel.history)
local lastMonth={net.sent[5][2],1,true,'76561198000000001',1725148800,1725148800,1}
for j=1,24 do for k=1,4 do lastMonth[#lastMonth+1]=0 end;lastMonth[#lastMonth+1]=true;lastMonth[#lastMonth+1]=true end
response(unpack(lastMonth));assert(panel.history.days[1].recorded and panel.history.days[1].outsideKnown)
assert(panel.monthNext.enabled and panel.totals.text:find('Данные',1,true))
panel.monthNext:DoClick()
now=5;panel:Think();local failedToken=net.sent[6][2]
response(failedToken,1,false)
assert(not panel.history and not panel.totals.text:find('Данные',1,true)
 and panel.detail.text:find('Не удалось',1,true))
-- Roster refresh hooks include rank policy changes, even for offline staff.
hook.handlers['SAM.RankPermissionTaken']();assert(panel.queued and panel.queued.mode==0)
-- Native three-dot action menu. Copy stays local; rank change uses exact
-- existing SAM command and is gated by independent permission/hierarchy.
line.actionButton:DoClick()
local context=panel.contextMenu
assert(context.minimum==260 and context.options['Копировать имя'] and context.options['Изменить ранг'])
context.options['Копировать SteamID']();assert(copied=='STEAM_0:1:101')
context.options['Изменить ранг']()
local dialog=panel.rankDialog;local combo=dialog.children[1]
combo:SetValue('vip');dialog.callback()
assert(#commands==1 and commands[1][1]=='sam' and commands[1][2]=='setrankid' and commands[1][3]=='STEAM_0:1:101' and commands[1][4]=='vip')
combo:SetValue('superadmin');dialog.callback();assert(#commands==1)
panel.roster.children[2].actionButton:DoClick()
assert(not panel.contextMenu.options['Изменить ранг']) -- target hierarchy
rankAllow=false;line.actionButton:DoClick();assert(not panel.contextMenu.options['Изменить ранг'])
rankAllow=true;line.actionButton:DoClick();panel.contextMenu.options['Изменить ранг']();local pending=panel.rankDialog
hook.handlers.Think()
allow=false;hook.handlers.Think()
assert(not tabcheck() and #panel.roster.children==0 and not panel.history and not panel.rows and not panel.detailOpen)
assert(not pending.valid);pending.callback();assert(#commands==1)
response(unpack(payload));assert(not panel.history)
root:SetActiveTab(commandsTab);assert(not panel:IsVisible() and commandsTab.panel:IsVisible())
local old=panel;old:Remove();response(unpack(payload));assert(not old.valid and not old.history)
allow=true;hook.handlers.Think();now=6
root:SetActiveTab(adminTab)
local replacement=adminTab.panel
assert(replacement~=old and replacement.valid and replacement:IsVisible())
old:Think();assert(#net.sent==6)
replacement:Think();assert(#net.sent==7)
response(unpack(payload));assert(not replacement.history)
root:SetActiveTab(commandsTab);assert(not replacement:IsVisible() and commandsTab.panel:IsVisible())
''')
print("PASS: native SAM.PlayerLine/ColumnSheet, rounded shield, rank next to nickname, V3 calendar with real UTC dates/hover/no-data, grouped activity, request queue, rank permissions and revoke purge")
