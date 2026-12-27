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
screenW,screenH=1280,720
function ScrW() return screenW end
function ScrH() return screenH end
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
ruleRects,guideFonts={},{}
surface={CreateFont=function(name,spec)guideFonts[name]=spec end,SetFont=noop,GetTextSize=function(text) return #text*7,18 end,SetDrawColor=noop,DrawRect=function(x,y,w,h)ruleRects[#ruleRects+1]={x=x,y=y,w=w,h=h}end}
input={LookupBinding=function() return 'f1' end}
drawn={};draw={RoundedBox=noop,SimpleText=function(text)drawn[#drawn+1]=text end}
drawHUD=true
function GetConVar() return {GetBool=function() return drawHUD end} end
p={alive=false,classID='',state=0,IsPlayer=function() return true end}
function p:Alive() return self.alive end
function p:GetNW2String() return self.classID end
function p:GetNW2Int() return self.state end
function LocalPlayer() return p end
local class={ID='builder',Team=1,Name='Строитель',StartHint='Подготовь первое укрытие.'}
HVM={Config={UI={}},UI={Theme={Text=Color(235,240,245),Muted=Color(160,170,180),Border=Color(103,125,146),Surface=Color(31,46,61),Background=Color(18,30,42)}},
 TeamPicker={IsOpen=false},Scoreboard={},Classes={},Teams={GetConfig=function() return {} end}}
HVM.Classes.Get=function(id) if id=='builder' then return class end end
HVM.Classes.ActionHints=function() return {
 {Ability={Name='Строить',Key='Q'}},{Ability={Name='Ремонт',Key='—',Locked=true}}
} end
HVM.UI.Label=function(parent,text,font,color)
 local panel=vgui.Create('DLabel',parent);panel.text=text;panel.font=font;panel.color=color;return panel
end
HVM.UI.FitText=function(text) return text end
HVM.UI.WrapText=function(text) return text,36 end
HVM.UI.Accent=function() return Color(80,140,230) end
HVM.UI.Ease=function(t) return math.Clamp(t,0,1) end
HVM.UI.EntranceProgress=function(t) return math.Clamp(t/0.3,0,1) end
sounds=0;pageSounds=0
function EyePos() return {} end
missingClick=false
file={Exists=function(path,realm)
 if path=='sound/hvm/ui/tactile_click.wav' then return not missingClick and realm=='GAME' end
 return path=='sound/hvm/ui/onboarding_whoosh.wav' and realm=='GAME'
end}
sound={Play=function(path,_,level,pitch,volume)
 assert(level==0 and pitch==100)
 if path=='hvm/ui/onboarding_whoosh.wav' then assert(volume<=.12);sounds=sounds+1
 elseif path=='hvm/ui/tactile_click.wav' then assert(volume==.11);pageSounds=pageSounds+1;lastPagePath=path;lastPageVolume=volume
 else error('unapproved page effect: '..tostring(path)) end
end}
surface.PlaySound=function()error('page must use shared configured volume, no alternate playback')end
function RunConsoleCommand(name) assert(name=='hvm_help');commands[name]() end
''')
lua.globals().HVM.Config.UI.Onboarding=lua.execute((ROOT/"config/ui/onboarding.lua").read_text("utf-8-sig"))
lua.globals().HVM.Config.UI.Sounds=lua.execute((ROOT/"config/ui/sounds.lua").read_text("utf-8-sig"))
# Exercise the exact shared F2/F4 helper, preserving the smoke fixture's labels.
lua.execute('fixtureLabel=HVM.UI.Label')
lua.execute((ROOT/"ui/cl_components.lua").read_text("utf-8-sig"))
lua.execute("HVM.UI.Label=fixtureLabel;sharedCalls=0;local shared=HVM.UI.PlaySound;HVM.UI.PlaySound=function(key) assert(key=='TeamPickerSelect');sharedCalls=sharedCalls+1;return shared(key)end")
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
first:Paint(first.w,first.h);local footer=false;for _,text in ipairs(drawn)do if text:find("F1",1,true) then footer=true end end;assert(footer)
HVM.Scoreboard.Frame={};tick();assert(not first.visible)
now=60;tick();assert(not first.visible and not rawget(first,'invalid'))
HVM.Scoreboard.Frame=nil;now=90;tick();assert(first.visible and not rawget(first,'invalid') and sounds==1) -- pause while hidden
HVM.TeamPicker.IsOpen=true;tick();assert(not first.visible)
HVM.TeamPicker.IsOpen=false;drawHUD=false;tick();assert(not first.visible)
drawHUD=true;tick();assert(first.visible)
now=now+11;tick();assert(first.invalid and not guide.Frame) -- ten visible seconds + exit slide
p.classID='builder';guide.Show('builder');assert(not guide.Pending) -- once per connection
guide.Seen=nil;p.state=2;guide.Show('builder');assert(not guide.Pending and not guide.Frame) -- returning SteamID
receivers['HVM.Onboarding.Help']();tick();assert(guide.Frame) -- F1/manual help can reopen
now=now+0.4;tick();assert(guide.Frame.x==16 and sounds==2)
local moving=guide.Frame
receivers['HVM.Onboarding.Help']();assert(guide.Frame==moving and not guide.Pending)
now=now+0.16;tick();local midway=moving.x
assert(IsValid(moving) and midway<16 and midway>-moving.w-12 and sounds==2)
-- A rapid second F1 reopens in place; only opening has a sound.
receivers['HVM.Onboarding.Help']();assert(guide.Frame==moving and moving.x==midway)
now=now+0.08;tick();assert(moving.x>midway and moving.x<16 and sounds==3)
local reversed=moving.x
receivers['HVM.Onboarding.Help']();assert(moving.x==reversed)
now=now+0.4;tick();assert(moving.invalid and not guide.Frame and sounds==3)
guide.Show('builder',true);now=now+9;tick();assert(not guide.Pending) -- bounded spawn wait
guide.Show('builder',true);tick();assert(guide.Frame)
hooks['HVM.Onboarding.Resize']();assert(not guide.Frame)
guide.Show('builder',true);tick();local last=guide.Frame
now=now+25;tick();assert(IsValid(last) and guide.Frame==last and last.x==16) -- F1 help is indefinite
local beforeClose=sounds
receivers['HVM.Onboarding.Help']();assert(IsValid(last) and guide.Frame==last)
now=now+0.17;tick();assert(last.x<16 and IsValid(last) and sounds==beforeClose)
now=now+0.2;tick();assert(last.invalid and not guide.Frame and sounds==beforeClose)
-- Closing while a different UI hides the guide removes it without waiting.
guide.Show('builder',true);tick();now=now+0.4;tick()
HVM.Scoreboard.Frame={};tick();assert(not guide.Frame.visible)
receivers['HVM.Onboarding.Help']();assert(not guide.Frame)
HVM.Scoreboard.Frame=nil
-- Resize/death during a closing animation are immediate safe cleanup.
guide.Show('builder',true);tick();now=now+0.4;tick()
receivers['HVM.Onboarding.Help']();assert(guide.Frame)
hooks['HVM.Onboarding.Resize']();assert(not guide.Frame and not guide.Toggle)
guide.Show('builder',true);tick();now=now+0.4;tick()
receivers['HVM.Onboarding.Help']();p.alive=false;tick()
assert(not guide.Frame and not guide.Toggle);p.alive=true
-- Automatic first-visit exit reverses into an indefinite manual guide.
guide.Seen=nil;p.state=1
guide.Show('builder');tick();now=now+0.4;tick()
now=now+10;tick();local auto=guide.Frame;assert(auto and auto.x<16)
receivers['HVM.Onboarding.Help']()
now=now+0.4;tick();assert(guide.Frame==auto and auto.x==16)
now=now+25;tick();assert(guide.Frame==auto and auto.x==16)
receivers['HVM.Onboarding.Help']();now=now+0.4;tick();assert(not guide.Frame)
-- With real rounds, reversing an auto exit must build the full rule guide.
HVM.Config.Rounds={Enabled=true}
guide.Seen=nil;p.state=1
guide.Show('builder');tick();now=now+0.4;tick()
local autoRole=guide.Frame;drawn={};autoRole:Paint(autoRole.w,autoRole.h)
local function has_text(wanted)for _,text in ipairs(drawn)do if text==wanted then return true end end return false end
assert(has_text("Закрыть памятку") and not has_text("Следующая: правила раунда"))
receivers['HVM.Onboarding.Help']();now=now+0.4;tick();assert(not guide.Frame)
guide.Seen=nil;p.state=1;guide.Show('builder');tick();now=now+0.4;tick()
now=now+10;tick();local oldAuto=guide.Frame;assert(oldAuto and oldAuto.x<16)
receivers['HVM.Onboarding.Help']();tick()
assert(oldAuto.invalid and guide.Frame~=oldAuto and guide.ManualOpen)
local hasRules=false
for _,panel in ipairs(panels) do
 if type(rawget(panel,"parent"))=="table" and panel.parent.parent==guide.Frame and rawget(panel,"text")=="Правила раунда" then hasRules=true end
end
assert(hasRules and guide.Page=='class' and guide.Frame.w<=340)
local roleFrame=guide.Frame;local h1=roleFrame.h
drawn={};roleFrame:Paint(roleFrame.w,roleFrame.h)
assert(has_text("Следующая: правила раунда") and not has_text("Закрыть памятку"))
local beforePageSounds,beforeShared=pageSounds,sharedCalls
commands.hvm_help_page();assert(guide.Page=='rules' and guide.Frame==roleFrame and roleFrame.w<=340 and pageSounds==beforePageSounds+1 and sharedCalls==beforeShared+1 and lastPagePath=='hvm/ui/tactile_click.wav' and lastPageVolume==HVM.Config.UI.Sounds.TeamPickerSelectVolume)
local visiblePage
for _,panel in ipairs(panels) do if panel.parent==roleFrame and panel.kind=='DPanel' and panel.visible then visiblePage=panel end end
assert(visiblePage and visiblePage.alpha==154 and visiblePage.x~=0 and not visiblePage.mouse and not visiblePage.keyboard)
local practice,grace,aid,cleanup=false,false,false,false
local keys={}
for _,panel in ipairs(panels) do if panel.parent==visiblePage then
 local text=rawget(panel,'text');local key=rawget(panel,'HVMGuideKey')
 if key then
  keys[key]=true;assert(panel.x>=0 and panel.x+panel.w<=roleFrame.w and not panel.mouse and not panel.keyboard)
  drawn={};panel:Paint(panel.w,panel.h);assert(has_text(key))
 elseif type(text)=='string' then
  practice=practice or text=='Строитель: попробуй стройку' and panel.font=='Body' and panel.color==HVM.UI.Theme.Text
  cleanup=cleanup or text=='Пробные постройки исчезнут перед форой.' and panel.font=='Small' and panel.color==HVM.UI.Theme.Muted
  grace=grace or text=='Найди и укрепи укрытие'
  aid=aid or text=='Удерживай: подними раненого'
  assert(panel.x+panel.w<=roleFrame.w and panel.y+panel.h<=visiblePage.h)
 end
end end
assert(practice and cleanup and grace and aid and keys.Q and keys.E and keys['F2 / M'])
guide.ChangePage('rules');assert(pageSounds==beforePageSounds+1 and sharedCalls==beforeShared+1)
now=now+.21;tick();assert(visiblePage.alpha==255 and visiblePage.x==0)
commands.hvm_help_page();assert(guide.Page=='class' and roleFrame.h==h1 and pageSounds==beforePageSounds+2 and sharedCalls==beforeShared+2)
-- Arrow/mouse polling is gone; normal engine movement/look keys are untouched.
KEY_LEFT=1;KEY_RIGHT=2;input.IsKeyDown=function()error("guide must not poll gameplay arrows")end
input.IsMouseDown=function()error("guide must not poll gameplay clicks")end
tick();assert(guide.Page=='class');input.IsKeyDown=nil;input.IsMouseDown=nil
-- The actual native Help packet now cycles class -> rules -> close.
now=now+.10;receivers['HVM.Onboarding.Help']();assert(guide.Page=='rules' and guide.Frame==roleFrame and not roleFrame.mouse and not roleFrame.keyboard and pageSounds==beforePageSounds+3 and sharedCalls==beforeShared+3)
-- Both pages are present exactly once but only one is visible.
local visiblePages=0;for _,panel in ipairs(panels) do if panel.parent==roleFrame and panel.kind=='DPanel' and panel.visible then visiblePages=visiblePages+1 end end
assert(visiblePages==1)
receivers['HVM.Onboarding.Help']();now=now+.4;tick();assert(not guide.Frame and pageSounds==beforePageSounds+3 and sharedCalls==beforeShared+3)
HVM.Config.Rounds=nil
guide.Seen=nil;p.state=0
guide.Show('builder');tick();assert(guide.Pending and not guide.Pending.Manual)
receivers['HVM.Onboarding.Help']();tick();assert(guide.Frame) -- F1 promotes stalled auto guide, not cancel
receivers['HVM.Onboarding.Help']();assert(not guide.Frame)
p.classID='';receivers['HVM.Onboarding.Help']();tick();assert(guide.Pending and guide.Pending.Manual)
p.classID='builder';tick();assert(guide.Frame) -- wait for class replication
receivers['HVM.Onboarding.Help']();assert(not guide.Frame)
-- Separate five section groups on a real-sized UI fixture and in the short
-- viewport, using a glyph-aware approximation of native text measurements.
local originalMeasure,originalWrap=surface.GetTextSize,HVM.UI.WrapText
local function chars(value)local n=0;for i=1,#value do local b=value:byte(i);if b<128 or b>=192 then n=n+1 end end;return n end
surface.GetTextSize=function(v)return chars(v)*7,17 end
HVM.UI.WrapText=function(text,font,width)
 local glyph=font=='HVM.UI.Small' and 6.5 or 8
 local line=font=='HVM.UI.Small' and 16 or 20
 return text,math.max(1,math.ceil(chars(text)*glyph/math.max(1,width)))*line
end
HVM.Config.Rounds={Enabled=true};p.classID='builder';p.alive=true
for i,size in ipairs({{2048,864},{960,540},{640,480}}) do
 screenW,screenH=size[1],size[2]
 local prev,sharedBefore=pageSounds,sharedCalls;local oldVolume=HVM.Config.UI.Sounds.TeamPickerSelectVolume
 missingClick=i==1
 if i==3 then HVM.Config.UI.Sounds.TeamPickerSelectVolume=0 end
 guide.Show('builder',true);tick();now=now+.4;tick();assert(pageSounds==prev and sharedCalls==sharedBefore)
 receivers['HVM.Onboarding.Help']();assert(guide.Page=='rules');now=now+.21;tick()
 assert(sharedCalls==sharedBefore+1);if i==1 or i==3 then assert(pageSounds==prev,'missing/disabled normal click has no alternate fallback') else assert(pageSounds==prev+1 and lastPagePath=='hvm/ui/tactile_click.wav' and lastPageVolume==.11) end
 local f=guide.Frame;assert(f.h<=screenH-32 and f.y>=16 and f.y+f.h<=screenH-16+1)
 local visible
 for _,panel in ipairs(panels) do if panel.parent==f and panel.kind=='DPanel' and panel.visible then visible=panel end end
 assert(visible);local heads={}
 for _,panel in ipairs(panels) do if panel.parent==visible and (rawget(panel,'font')=='GuideSection' or rawget(panel,'font')=='GuideSectionCompact') then heads[#heads+1]=panel end end
 assert(#heads==5 and guideFonts['HVM.UI.GuideSection'].size==16 and guideFonts['HVM.UI.GuideSectionCompact'].size==14)
 table.sort(heads,function(a,b)return a.y<b.y end)
 ruleRects={};visible:Paint(visible.w,visible.h);assert(#ruleRects==4)
 for j,rect in ipairs(ruleRects) do
  local previousEnd=0
  for _,panel in ipairs(panels) do if panel.parent==visible and panel.y>=heads[j].y and panel.y<heads[j+1].y then previousEnd=math.max(previousEnd,panel.y+panel.h) end end
  assert(rect.h==1 and rect.w==visible.w-32 and rect.y>=previousEnd+2 and heads[j+1].y>=rect.y+2,"section divider needs visual breathing room")
  if i==1 then assert(heads[j+1].y-previousEnd>=15,"normal-height guide keeps 15px+ section gaps") end
 end
 local before,sharedAtClose=pageSounds,sharedCalls;receivers['HVM.Onboarding.Help']();now=now+.4;tick();assert(not guide.Frame and pageSounds==before and sharedCalls==sharedAtClose)
 HVM.Config.UI.Sounds.TeamPickerSelectVolume=oldVolume;missingClick=false
end
surface.GetTextSize,HVM.UI.WrapText=originalMeasure,originalWrap
screenW,screenH=1280,720;HVM.Config.Rounds=nil

''')
lua.execute(r'''
helpSent=0;baseCalled=0
util={AddNetworkString=function(name) assert(name=='HVM.Onboarding.Help') end}
net.Start=function(name) assert(name=='HVM.Onboarding.Help') end
net.Send=function(target)
 assert(target==p);helpSent=helpSent+1
 if forwardHelp then receivers['HVM.Onboarding.Help']() end
end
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
now=now+0.12;GM:ShowHelp(p);assert(helpSent==2) -- less than slide duration
now=now+0.04;GM:ShowHelp(p);assert(helpSent==2) -- actual spam still denied
GM:ShowHelp(nil);assert(helpSent==2)
-- Exercise the complete native server ShowHelp -> net -> client F1 path.
forwardHelp=true
local tick=hooks['HVM.Onboarding.FirstSpawn']
now=now+1;GM:ShowHelp(p);tick()
now=now+0.4;tick()
local current=HVM.Onboarding.Frame
assert(IsValid(current) and current.x==16 and helpSent==3)
GM:ShowHelp(p);assert(helpSent==4)
now=now+0.15;tick();local midway=current.x
assert(IsValid(current) and midway<16)
GM:ShowHelp(p);assert(helpSent==5 and HVM.Onboarding.Frame==current)
now=now+0.1;tick();assert(current.x>midway)
HVM.Config.UI.Onboarding.Enabled=false
GM:ShowHelp(p);assert(helpSent==5 and baseCalled==1)
''')
print("PASS: persistent first visit/legacy stats, no repeat on reconnect, whoosh & slide, visible-only timer, manual F1 and input safety")
