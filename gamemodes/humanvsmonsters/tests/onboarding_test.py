"""Lua 5.1 mocks for first-spawn help lifetime, keyboard routing and no input lock."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]/"gamemode"
lua=LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
now=0
function RealTime() return now end
CurTime=RealTime
function IsValid(p) return type(p)=='table' and not rawget(p,'invalid') end
function isstring(x) return type(x)=='string' end
function istable(x) return type(x)=='table' end
function Color(r,g,b,a) return {r=r,g=g,b=b,a=a or 255} end
function math.Clamp(x,a,b) return math.max(a,math.min(b,x)) end
function ScrW() return 1280 end
function ScrH() return 720 end
NODOCK=0
hooks={} commands={} receivers={}
hook={Add=function(_,id,fn) hooks[id]=fn end}
concommand={Add=function(name,fn) commands[name]=fn end}
net={Receive=function(name,fn) receivers[name]=fn end}
local mouse,keyboard
local methods={}
function methods:SetPos(x,y) self.x,self.y=x,y end
function methods:SetSize(w,h) self.w,self.h=w,h end
function methods:SetMouseInputEnabled(value) self.mouse=value end
function methods:SetKeyboardInputEnabled(value) self.keyboard=value end
function methods:MakePopup() error('onboarding must not capture input') end
function methods:SetAlpha(a) self.alpha=a end
function methods:SetVisible(v) self.visible=v end
function methods:Remove() self.invalid=true end
local function noop() end
panels={}
vgui={Create=function(kind,parent)
 local p=setmetatable({kind=kind,parent=parent,visible=true},{__index=function(_,key)
  return methods[key] or noop
 end})
 panels[#panels+1]=p
 return p
end}
surface={SetFont=noop,GetTextSize=function(text) return #text*7,18 end}
input={LookupBinding=function() return 'f1' end}
draw={}
drawHUD=true
function GetConVar() return {GetBool=function() return drawHUD end} end
p={alive=false,classID='',state=0,IsPlayer=function() return true end}
function p:Alive() return self.alive end
function p:GetNW2String() return self.classID end
function p:GetNW2Int() return self.state end
function LocalPlayer() return p end
local class={ID='builder',Team=1,Name='Строитель',StartHint='Подготовь первое укрытие.'}
HVM={Config={UI={}},UI={Theme={Text=Color(235,240,245),Muted=Color(160,170,180)}},
 TeamPicker={IsOpen=false},Scoreboard={},Classes={},Teams={GetConfig=function() return {} end}}
HVM.Classes.Get=function(id) if id=='builder' then return class end end
HVM.Classes.ActionHints=function() return {
 {Ability={Name='Строить',Key='Q'}},{Ability={Name='Ремонт',Key='—',Locked=true}}
} end
HVM.UI.Label=function(parent,text)
 local panel=vgui.Create('DLabel',parent);panel.text=text;return panel
end
HVM.UI.FitText=function(text) return text end
HVM.UI.WrapText=function(text) return text,36 end
HVM.UI.Accent=function() return Color(80,140,230) end
HVM.UI.Ease=function(t) return math.Clamp(t,0,1) end
HVM.UI.EntranceProgress=function(t) return math.Clamp(t/0.3,0,1) end
sounds=0;HVM.UI.PlaySound=function(key) assert(key=='OnboardingOpen');sounds=sounds+1 end
function RunConsoleCommand(name) assert(name=='hvm_help');commands[name]() end
''')
lua.globals().HVM.Config.UI.Onboarding=lua.execute((ROOT/"config/ui/onboarding.lua").read_text("utf-8-sig"))
lua.execute((ROOT/"ui/cl_onboarding.lua").read_text("utf-8-sig"))
lua.execute(r'''
local guide=HVM.Onboarding
local tick=hooks['HVM.Onboarding.FirstSpawn']
guide.Show('missing');assert(not guide.Pending)
guide.Show('builder');tick();assert(guide.Pending and not guide.Frame and not guide.Seen)
p.alive=true;p.classID='builder';tick();assert(guide.Pending and not guide.Frame) -- server checking
p.state=1;tick()
local first=guide.Frame
assert(first and guide.Seen and first.alpha==255 and first.x<0 and first.mouse==false and first.keyboard==false)
assert(sounds==0)
now=0.1;tick();assert(first.x>-first.w-12 and first.x<16 and sounds==1)
now=0.4;tick();assert(first.x==16 and sounds==1)
local rows=0
for _,panel in ipairs(panels) do if panel.parent==first and panel.kind=='DPanel' then
 rows=rows+1;assert(panel.mouse==false and panel.keyboard==false)
end end
assert(rows==1) -- locked placeholders do not appear in the first-spawn guide
now=1;tick();assert(first.visible and first.alpha==255)
local footer
for _,panel in ipairs(panels) do if panel.parent==first and type(rawget(panel,'text'))=='string' and panel.text:find('Нажмите F1',1,true) then footer=panel end end
assert(footer)
HVM.Scoreboard.Frame={};tick();assert(not first.visible)
now=60;tick();assert(not first.visible and not rawget(first,'invalid'))
HVM.Scoreboard.Frame=nil;now=90;tick();assert(first.visible and not rawget(first,'invalid') and sounds==1) -- pause while hidden
HVM.TeamPicker.IsOpen=true;tick();assert(not first.visible)
HVM.TeamPicker.IsOpen=false;drawHUD=false;tick();assert(not first.visible)
drawHUD=true;tick();assert(first.visible)
p.classID='other';tick();assert(first.invalid and not guide.Frame)
p.classID='builder';guide.Show('builder');assert(not guide.Pending) -- once per connection
guide.Seen=nil;p.state=2;guide.Show('builder');assert(not guide.Pending and not guide.Frame) -- returning SteamID
receivers['HVM.Onboarding.Help']();tick();assert(guide.Frame) -- F1/manual help can reopen
now=now+0.4;tick();assert(guide.Frame.x==16 and sounds==2)
receivers['HVM.Onboarding.Help']();assert(not guide.Frame and not guide.Pending)
guide.Show('builder',true);now=now+9;tick();assert(not guide.Pending) -- bounded spawn wait
guide.Show('builder',true);tick();assert(guide.Frame)
hooks['HVM.Onboarding.Resize']();assert(not guide.Frame)
guide.Show('builder',true);tick();local last=guide.Frame
now=now+25;tick();assert(last.invalid and not guide.Frame)
''')
lua.execute(r'''
helpSent=0;baseCalled=0
util={AddNetworkString=function(name) assert(name=='HVM.Onboarding.Help') end}
net.Start=function(name) assert(name=='HVM.Onboarding.Help') end
net.Send=function(target) assert(target==p);helpSent=helpSent+1 end
GM={BaseClass={ShowHelp=function() baseCalled=baseCalled+1 end}}
persisted={};records={};loads=0
HVM.Storage={Fields={'play_seconds','kills'},Load=function(id,done)
 loads=loads+1
 if records[id]=='failure' then done(false,'database error')
 else done(true,records[id] or {play_seconds=0,kills=0}) end
end}
function visitor(id)
 local v={id=id,state=0}
 function v:IsPlayer() return true end
 function v:IsBot() return self.bot==true end
 function v:SteamID64() return self.id end
 function v:GetPData(key,default) return (persisted[self.id] or {})[key] or default end
 function v:SetPData(key,value)
  if self.failWrite then return false end
  persisted[self.id]=persisted[self.id] or {};persisted[self.id][key]=value;return true
 end
 function v:SetNW2Int(key,value) assert(key=='HVM.OnboardingState');self.state=value end
 return v
end
''')
lua.execute((ROOT/"players/sv_help.lua").read_text("utf-8-sig"))
lua.execute(r'''
local visit=hooks['HVM.Onboarding.FirstVisit']
local fresh=visitor('76561198000000001');visit(fresh);assert(fresh.state==1 and loads==1)
visit(fresh);assert(fresh.state==1 and loads==1) -- same live session
local reconnect=visitor(fresh.id);visit(reconnect);assert(reconnect.state==2 and loads==1)
local returning=visitor('76561198000000002');records[returning.id]={play_seconds=100}
visit(returning);assert(returning.state==2 and persisted[returning.id])
local failure=visitor('76561198000000003');records[failure.id]='failure'
visit(failure);assert(failure.state==2 and not persisted[failure.id])
local writeFail=visitor('76561198000000004');writeFail.failWrite=true
visit(writeFail);assert(writeFail.state==2 and not persisted[writeFail.id])
local bot=visitor('BOT');bot.bot=true;local count=loads;visit(bot);assert(loads==count and bot.state==0)
GM:ShowHelp(p);GM:ShowHelp(p);assert(helpSent==1)
now=now+1;GM:ShowHelp(p);assert(helpSent==2)
GM:ShowHelp(nil);assert(helpSent==2)
HVM.Config.UI.Onboarding.Enabled=false
GM:ShowHelp(p);assert(helpSent==2 and baseCalled==1)
''')
print("PASS: persistent first visit/legacy stats, no repeat on reconnect, whoosh & slide, visible-only timer, manual F1 and input safety")
