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
p={alive=false,classID='',IsPlayer=function() return true end}
function p:Alive() return self.alive end
function p:GetNW2String() return self.classID end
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
function RunConsoleCommand(name) assert(name=='hvm_help');commands[name]() end
''')
lua.globals().HVM.Config.UI.Onboarding=lua.execute((ROOT/"config/ui/onboarding.lua").read_text("utf-8-sig"))
lua.execute((ROOT/"ui/cl_onboarding.lua").read_text("utf-8-sig"))
lua.execute(r'''
local guide=HVM.Onboarding
local tick=hooks['HVM.Onboarding.FirstSpawn']
guide.Show('missing');assert(not guide.Pending)
guide.Show('builder');tick();assert(guide.Pending and not guide.Frame and not guide.Seen)
p.alive=true;p.classID='builder';tick()
local first=guide.Frame
assert(first and guide.Seen and first.alpha==0 and first.mouse==false and first.keyboard==false)
local rows=0
for _,panel in ipairs(panels) do if panel.parent==first and panel.kind=='DPanel' then
 rows=rows+1;assert(panel.mouse==false and panel.keyboard==false)
end end
assert(rows==1) -- locked placeholders do not appear in the first-spawn guide
now=1;tick();assert(first.visible and first.alpha==255)
HVM.Scoreboard.Frame={};tick();assert(not first.visible)
HVM.Scoreboard.Frame=nil;tick();assert(first.visible) -- even when the panel was hidden
HVM.TeamPicker.IsOpen=true;tick();assert(not first.visible)
HVM.TeamPicker.IsOpen=false;drawHUD=false;tick();assert(not first.visible)
drawHUD=true;tick();assert(first.visible)
p.classID='other';tick();assert(first.invalid and not guide.Frame)
p.classID='builder';guide.Show('builder');assert(not guide.Pending) -- once per connection
receivers['HVM.Onboarding.Help']();tick();assert(guide.Frame) -- F1/manual help can reopen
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
''')
lua.execute((ROOT/"players/sv_help.lua").read_text("utf-8-sig"))
lua.execute(r'''
GM:ShowHelp(p);GM:ShowHelp(p);assert(helpSent==1)
now=now+1;GM:ShowHelp(p);assert(helpSent==2)
GM:ShowHelp(nil);assert(helpSent==2)
HVM.Config.UI.Onboarding.Enabled=false
GM:ShowHelp(p);assert(helpSent==2 and baseCalled==1)
''')
print("PASS: delayed first spawn, no input capture, locked hints hidden, TAB/HUD restore, one-shot/manual help, expiry and rate-limited F1 route")
