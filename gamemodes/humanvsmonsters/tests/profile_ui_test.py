"""F4 static DHTML modal, real Lua loader and strict local bridge mocks."""
from pathlib import Path
import re, zlib
from lupa.lua51 import LuaRuntime
ROOT=Path(__file__).resolve().parents[1]/"gamemode"
markup=(ROOT/"ui/cl_profile_markup.lua").read_text("utf-8-sig")
assert len(markup.encode())<65536 and len(zlib.compress(markup.encode()))<65536
assert "Личное дело" not in markup and 'id="sound"' not in markup and 'id="closed"' not in markup
assert 'Статистика' in markup and 'МАКЕТ · ДЕМО-ДАННЫЕ' not in markup and 'NIGHTFALL' not in markup
assert markup.count('__HVM_RUSSO_FONT__')==1 and markup.count('__HVM_PT_FONT__')==1
assert '<audio' not in markup and '<script src=' not in markup and 'fetch(' not in markup
assert "connect-src 'none'" in markup and "object-src 'none'" in markup and "base-uri 'none'" in markup
assert all(f'id="view-{name}"' in markup for name in ('overview','human','monster'))
r=LuaRuntime(unpack_returned_tuples=True)
def include_markup(name):
    assert name=='hvm/ui/cl_profile_markup.lua'
    return r.execute(markup)
r.globals().py_include=include_markup
r.execute(r"""
CLIENT=true
KEY_F4=115 KEY_ESCAPE=27
now=100;sw=2048;sh=864
function RealTime()return now end
function ScrW()return sw end
function ScrH()return sh end
function IsValid(p)return type(p)=='table' and not p.invalid end
function noop()end
hooks={};hook={Add=function(e,k,f)hooks[e]=hooks[e] or {};hooks[e][k]=f end}
function run(e,...)for _,f in pairs(hooks[e] or {}) do f(...) end end
local player={}
function player:GetNW2Bool(k,d)return blackout==true end
function player:GetNW2String(k,d)return selecting and 'selecting_monster' or d end
function LocalPlayer()return player end
function player:SteamID()return "STEAM_0:1:42" end
function player:SteamID64()return "76561198000000085" end
function player:Alive()return true end
clipboardWrites=0;function SetClipboardText(v)clipboard=v;clipboardWrites=clipboardWrites+1 end
function include(path)includes=(includes or 0)+1;return py_include(path)end
function Color(...)return {...}end
local panels={};created=0;destroyed=0;adds=0;htmlSets=0;reads=0;sounds={};warnings=0
local methods={}
function methods:SetPos(x,y)self.x,self.y=x,y;self.positionCalls=(self.positionCalls or 0)+1 end
function methods:SetSize(w,h)self.w,self.h=w,h;self.sizeCalls=(self.sizeCalls or 0)+1 end
function methods:SetMouseInputEnabled(v)self.mouse=v end
function methods:SetKeyboardInputEnabled(v)self.keyboard=v end
function methods:SetAllowLua(v)assert(v==false);self.noLua=true end
function methods:SetHTML(s)assert(self.kind=='DHTML' and self.noLua and not s:find('__HVM_RUSSO_FONT__',1,true));htmlSets=htmlSets+1;self.source=s;if failHTML then error('fixture browser error')end end
function methods:AddFunction(lib,name,fn)assert(self.ready and lib=='hvmProfile');self.bridge=self.bridge or {};self.bridge[name]=fn;adds=adds+1 end
function methods:QueueJavascript(js)
 if js:find("HVMProfileReady",1,true) then if self.actual then self.bridge.ready()end
 elseif js:find("HVMProfileShow",1,true) then self.epoch=tonumber(js:match("Show%((%d+),"))
 elseif js:find("HVMProfilePrimeXP",1,true) then self.primeUpdates=(rawget(self,'primeUpdates') or 0)+1;self.lastPrime=js
 elseif js:find("HVMProfileSetData",1,true) then self.dataUpdates=(self.dataUpdates or 0)+1;self.lastData=js
 elseif js:find("HVMProfileCopied",1,true) then self.copyAcks=(rawget(self,'copyAcks') or 0)+1;self.copyEpoch=tonumber(js:match("Copied%((%d+)%)"))
 elseif js:find("HVMProfileRefreshAvatar",1,true) then self.avatarRefreshes=(self.avatarRefreshes or 0)+1
 else error('unexpected JS')end
end
function methods:SetPlayer(p,size)assert(self.kind=="AvatarImage" and p==LocalPlayer() and size==184)end
function methods:MakePopup()self.popup=true end
function methods:RequestFocus()self.focus=true end
function methods:IsVisible()return not self.invalid and self.visible~=false end
function methods:SetVisible(v)self.visible=v end
function methods:Remove()
 if self.invalid then return end
 self.invalid=true;destroyed=destroyed+1
 for _,p in ipairs(panels)do if p.parent==self then p:Remove()end end
 if self.OnRemove then self:OnRemove()end
end
vgui={Create=function(kind,parent)
 local p=setmetatable({kind=kind,parent=parent,visible=true},{__index=function(_,k)
   if k=='OnRemove' or k=='OnDocumentReady' or k=='OnBeginLoadingDocument' or k=='OnChildViewCreated' or k=='invalid' or k=='bridge' or k=='dataUpdates' or k=='avatarRefreshes' or k=='positionCalls' or k=='sizeCalls' or k=='HVMAvatarRect' then return nil end
   return methods[k] or noop
 end})
 created=created+1;panels[#panels+1]=p;return p
end,GetKeyboardFocus=function()return textFocus end}
input={IsKeyDown=function(key)return keys and keys[key]==true or false end}
gui={IsGameUIVisible=function()return menu==true end,IsConsoleVisible=function()return console==true end,
 EnableScreenClicker=function()error('profile must not change global screen clicker')end}
file={Read=function(path,mount)
 assert(mount=='GAME' and (path=='resource/fonts/RussoOne-Regular.ttf' or path=='resource/fonts/PT_Sans-Web-Regular.ttf'))
 reads=reads+1;return 'fixture font'
end}
util={Base64Encode=function(bytes,inline)assert(inline);if bytes:find('fixture json:',1,true)==1 then return 'snapshot'..bytes:match(':(%d+)$') end;return 'Zm9udA=='end,
 JSONToTable=function()return snapshotFixture end,TableToJSON=function(value)lastEncoded=value;return 'fixture json:'..value.revision end}
function snapshot(revision)
 local result={won=1,lost=0,drawn=0};local role={starts=1,won=1,lost=0,drawn=0,kills=2,deaths=1,damage=12,points=4,bestPoints=4,propsBuilt=1,repairs=0,revives=0,healed=0,survived=1,propsDestroyed=2}
 return {v=1,revision=revision,ready=true,profile={nickname='Test',rank='user',team='Human',className='Builder',steamID=player:SteamID(),steamID64=player:SteamID64(),playSeconds=10,xp=50,level=0,maxLevel=100,levelXP=50,nextLevelXP=100},chance={state='estimate',percent=34.25,waitRounds=1},overall={kills=2,deaths=1,damage=12,points=4,bestPoints=4,rounds=result,matches=result},human=role,monster=role}
end
HVM={LuaRoot='hvm/',UI={PlaySound=function(key)sounds[#sounds+1]=key end},Log={Warn=function()warnings=warnings+1 end},
 Round={GetState=function()return {Phase=phase or 'active'}end},Chat={},TeamPicker={},Scoreboard={},Onboarding={}}
requests=0;net={receivers={},Receive=function(name,f)assert(name=='HVM.Profile.SnapshotV1');net.receivers[name]=f end,
 Start=function(name)assert(name=='HVM.Profile.RequestV1')end,SendToServer=function()requests=requests+1 end,
 ReadUInt=function(bits)assert(bits==16);return packetSize or 3 end,ReadData=function(size)return 'raw'end}
function deliver(value) snapshotFixture=value;net.receivers['HVM.Profile.SnapshotV1']()end
sql=setmetatable({},{__index=function()error('F4 SQL access forbidden')end})
function ready()
 local b=HVM.Profile.Browser;assert(b and not b.bridge);b.ready=true;b.actual=false;b:OnDocumentReady();assert(not HVM.Profile.Frame.HVMDocumentReady);b.actual=true;b:OnDocumentReady();assert(HVM.Profile.Frame.HVMDocumentReady);return b
end
function advance(s)now=now+s;run('Think')end
function bind(press)return hooks.PlayerBindPress['HVM.Profile.F4'](LocalPlayer(),'gm_showspare2',press)end
""")
module=(ROOT/'ui/cl_profile.lua').read_text('utf-8-sig')
r.execute(module)
r.execute(r"""
local p=HVM.Profile
assert(not p.IsOpen() and includes==nil and reads==0)
assert(bind(false)==true and not p.IsOpen())
assert(bind(true)==true and p.IsOpen() and created==3 and htmlSets==1 and includes==1 and reads==2)
local f=p.Frame;assert(f.x<0 and not f.mouse and not f.keyboard and p.Pending and not p.Opened);local b=ready()
assert(f.popup and f.keyboard and f.mouse and b.keyboard and b.mouse and b.focus and b.noLua)
assert(adds==10 and b.source:find('data:font/ttf;base64,Zm9udA==',1,true))
assert(not b.source:find('Личное дело',1,true) and not b.source:find('id="sound"',1,true))
deliver(snapshot(1));assert(b.dataUpdates==1 and lastEncoded.profile.xp==50 and lastEncoded.profile.level==0 and lastEncoded.profile.nextLevelXP==100 and requests==1)
deliver(snapshot(1));assert(b.dataUpdates==1)
local wrong=snapshot(2);wrong.profile.steamID64='76561199999999999';deliver(wrong);assert(b.dataUpdates==1)
packetSize=8193;deliver(snapshot(3));packetSize=nil;assert(b.dataUpdates==1)
local invalid=snapshot(2);invalid.profile.level=101;deliver(invalid);assert(b.dataUpdates==1)
invalid=snapshot(2);invalid.profile.nextLevelXP=50;deliver(invalid);assert(b.dataUpdates==1)
invalid=snapshot(2);invalid.profile.maxLevel=nil;deliver(invalid);assert(b.dataUpdates==1)
invalid=snapshot(2);invalid.profile.level=1.5;deliver(invalid);assert(b.dataUpdates==1)
b.bridge.avatarRect(b.epoch,50,80,84,84,2048,864);assert(f.HVMAvatar.visible and f.HVMAvatar.w==80 and f.HVMAvatar.h==80)
local moves,sizes=f.HVMAvatar.positionCalls,f.HVMAvatar.sizeCalls
for i=1,20 do b.bridge.avatarRect(b.epoch,50,80,84,84,2048,864) end
assert(f.HVMAvatar.positionCalls==moves and f.HVMAvatar.sizeCalls==sizes and f.HVMAvatar.visible)
b.bridge.avatarRect(b.epoch,55,80,84,84,2048,864);assert(f.HVMAvatar.positionCalls==moves+1 and f.HVMAvatar.visible)
b.bridge.avatarRect(b.epoch,-3,20,84,84,2048,864);assert(not f.HVMAvatar.visible)
b.bridge.copySteamID(b.epoch-1);assert(clipboardWrites==0)
local copy=b.bridge.copySteamID;copy(b.epoch);assert(clipboard=='STEAM_0:1:42' and clipboardWrites==1 and b.copyAcks==1 and b.copyEpoch==b.epoch)
copy(b.epoch);assert(clipboardWrites==1 and b.copyAcks==1)
now=now+.26;local oldID=LocalPlayer().SteamID;LocalPlayer().SteamID=function()return 'STEAM_0:0:999' end
copy(b.epoch);assert(clipboardWrites==1 and b.copyAcks==1);LocalPlayer().SteamID=oldID
local oldClipboard=SetClipboardText;SetClipboardText=function()error('fixture clipboard failure')end
copy(b.epoch);assert(clipboardWrites==1 and b.copyAcks==1);SetClipboardText=oldClipboard
copy(b.epoch);assert(clipboardWrites==2 and b.copyAcks==2)
local count=#sounds;b.bridge.sound('hover',b.epoch);b.bridge.sound('hover',b.epoch);b.bridge.sound('evil',b.epoch)
assert(#sounds==count+1 and sounds[#sounds]=='TeamPickerHover')
b.bridge.sound('click',b.epoch);b.bridge.sound('click',b.epoch);assert(#sounds==count+2 and sounds[#sounds]=='TeamPickerSelect')
local cachedClose=b.bridge.close;local oldEpoch=b.epoch;b.bridge.close(oldEpoch);assert(not p.IsOpen() and destroyed==0 and not f.visible)
cachedClose(oldEpoch);copy(oldEpoch);assert(destroyed==0 and clipboardWrites==2 and b.copyAcks==2)
advance(.2)
for i=1,20 do
 assert(bind(true)==true and p.IsOpen());local browser=p.Browser
 assert(browser==b and p.Frame==f and p.Opened and f.visible);cachedClose(oldEpoch);assert(p.IsOpen())
 sw,sh=2560,1080;run('OnScreenSizeChanged');assert(p.Frame.w==2560 and browser.h==1080 and not p.Frame.HVMAvatar.visible and browser.avatarRefreshes>0)
 sw,sh=960,540;run('OnScreenSizeChanged');assert(p.Frame.w==960 and browser.h==540)
 browser.bridge.close(browser.epoch);assert(not p.IsOpen() and not f.visible);advance(.2)
end
assert(reads==2 and includes==1 and created==3 and destroyed==0 and htmlSets==1 and requests<=3 and b.dataUpdates==1)
assert(p.Open());local high=snapshot(2);high.profile.xp=100000000000;high.profile.level=42;high.profile.levelXP=4294967296;high.profile.nextLevelXP=8589934592;deliver(high)
assert(b.dataUpdates==2 and lastEncoded.profile.xp==100000000000 and lastEncoded.profile.levelXP==4294967296 and lastEncoded.profile.nextLevelXP==8589934592)
local over=snapshot(3);over.profile.xp=9007199254740992;deliver(over);assert(b.dataUpdates==2)
local known=snapshot(3);known.profile.xp=9007199254740991;known.profile.level=nil;known.profile.maxLevel=nil;known.profile.levelXP=nil;known.profile.nextLevelXP=nil;deliver(known)
assert(b.dataUpdates==3 and lastEncoded.profile.xp==9007199254740991 and lastEncoded.profile.level==nil and lastEncoded.ready)
local unknown=snapshot(4);unknown.profile.xp=nil;unknown.profile.level=nil;unknown.profile.maxLevel=nil;unknown.profile.levelXP=nil;unknown.profile.nextLevelXP=nil;deliver(unknown)
assert(b.dataUpdates==4 and lastEncoded.profile.xp==nil and lastEncoded.profile.level==nil and lastEncoded.ready)
b.bridge.close(b.epoch);advance(.2)
""")
print("PASS: lazy local fonts/markup, exact small payload, whitelisted sound bridge, 20 open/close cycles and ultrawide resizing")
r.execute(r"""
local p=HVM.Profile
local cases={
 function(v)HVM.Chat.IsOpen=v end,
 function(v)HVM.TeamPicker.IsOpen=v end,
 function(v)HVM.Scoreboard.Frame=v and {} or nil end,
 function(v)HVM.Onboarding.ManualOpen=v;HVM.Onboarding.Frame=v and {} or nil end,
 function(v)menu=v end,function(v)console=v end,
 function(v)phase=v and 'finished' or 'active' end,
 function(v)phase=v and 'mapvote' or 'active' end,
 function(v)blackout=v end,function(v)selecting=v end,
 function(v)sam=v and {menu={get=function()return {}end}} or nil end}
for _,set in ipairs(cases) do
 set(true);assert(not p.Open());set(false)
 assert(p.Open());set(true);run('Think');assert(not p.IsOpen());set(false);advance(.2)
end
textFocus={IsTextEntry=function()return true end};assert(not p.Open());textFocus=nil
assert(p.Open());p.Frame:OnKeyCodePressed(KEY_ESCAPE);assert(not p.IsOpen());advance(.2)
assert(p.Open());p.Frame:OnKeyCodePressed(KEY_F4);assert(not p.IsOpen());advance(.2)
-- Native edge fallback when DHTML consumes keys before the bridge arrives.
keys={[KEY_F4]=true};assert(p.Open());run('Think');assert(p.IsOpen());keys={};run('Think');keys={[KEY_F4]=true};run('Think');assert(not p.IsOpen());keys={};advance(.2)
assert(p.Open());keys={[KEY_ESCAPE]=true};run('Think');assert(not p.IsOpen());keys={};advance(.2)
-- Browser load deadline and unexpected navigation fail closed.
assert(p.Open());p.Browser:OnBeginLoadingDocument("https://example.invalid");assert(not p.IsOpen());advance(.2)
assert(p.Open());advance(5.1);assert(not p.IsOpen() and warnings>0);advance(.2)
assert(p.Open());p.Browser:OnBeginLoadingDocument('https://example.invalid');assert(not p.IsOpen());advance(.2)
failHTML=true;assert(not p.Open() and not p.IsOpen());failHTML=false;advance(.2)
assert(p.Open());ready()
""")
r.execute(module) # AutoRefresh while modal is open must remove the old frame.
r.execute(r"""
assert(not HVM.Profile.IsOpen());assert(HVM.Profile.Open());ready();run('ShutDown');assert(not HVM.Profile.IsOpen())
""")
print("PASS: modal conflict priority, F4/ESC, loading watchdog, external navigation, failure, AutoRefresh and shutdown cleanup")

# Horizontal shortcut strip, persistent F3 toggle and animated clipping.
r.execute(r"""
local p=HVM.Profile;sw,sh=2048,864;phase='active';menu=false;console=false;blackout=false;selecting=false
local key='y';local binds,measure,fonts=0,0,0
input.LookupBinding=function(name)assert(name=='messagemode' or name=='gm_showspare1');binds=binds+1;return name=='gm_showspare1' and 'f3' or key end
math.Clamp=function(v,a,b)return math.max(a,math.min(b,v))end
local rects,labels,clips={}, {},{}
surface={CreateFont=function()fonts=fonts+1 end,SetFont=function()end,GetTextSize=function(v)measure=measure+1;return #v*6,14 end,SetDrawColor=function()end,DrawRect=function()end}
draw={RoundedBox=function(radius,x,y,w,h,tint)rects[#rects+1]={radius=radius,x=x,y=y,w=w,h=h}end,
 SimpleText=function(v,x,y,z,...)labels[#labels+1]=v end,SimpleTextOutlined=function(v,...)labels[#labels+1]=v end}
render={SetScissorRect=function(x,y,w,h,enabled)clips[#clips+1]={x=x,w=w,enabled=enabled}end}
local paint=hooks.HUDPaint['HVM.Profile.Shortcuts']
local function has(v)for _,label in ipairs(labels)do if label==v then return true end end return false end
paint();assert(#rects==10 and has('Y') and has('Чат') and has('F1') and has('F2 / M') and has('F4') and has('F3'))
assert(rects[1].radius==4 and rects[2].radius==3 and rects[2].w==rects[1].w-2)
assert(rects[3].y==rects[5].y and rects[5].y==rects[7].y and rects[7].y==rects[9].y)
assert(rects[3].x<rects[5].x and rects[5].x<rects[7].x and rects[7].x<rects[9].x)
local before=measure;for i=1,300 do paint() end;assert(measure==before and binds==2 and fonts==2)
HVM.Chat.IsOpen=true;HVM.Chat.Frame={GetPos=function()return 16,400 end,GetWide=function()return 570 end,GetTall=function()return 410 end}
rects,labels={},{};paint();assert(#rects==10 and has('Чат'))
for _,r in ipairs(rects)do assert(r.y+r.h<=400 or r.x>=586 or r.y>=810)end
key='enter';now=now+2.1;rects,labels={},{};paint();assert(has('ENTER') and binds==4 and measure>before)
HVM.Chat.IsOpen=false;HVM.Chat.Frame=nil
key=nil;now=now+2.1;rects,labels={},{};paint();assert(has('—') and not has('Y'))
cookie={Set=function(k,v)assert(k=='hvm_hints_visible');pref=v end,GetString=function(k,d)return pref or d end}
local toggle=hooks.PlayerBindPress['HVM.Profile.HintsToggle']
assert(toggle(LocalPlayer(),'gm_showspare1',true)==true and pref=='0')
now=now+.10;rects,clips={},{};paint();assert(#rects==10 and clips[1].enabled and not clips[2].enabled and clips[1].w-clips[1].x>0)
local mid=clips[1].w-clips[1].x
now=now+.10;rects,clips={},{};paint();assert(clips[1].w-clips[1].x<mid)
now=now+.10;rects,labels={},{};paint();assert(#rects==2 and not has('F1') and has('F3'))
-- Cursor click toggles only the always-visible left control, without focus.
MOUSE_LEFT=1;local pressed=false;input.IsMouseDown=function()return pressed end;vgui.CursorVisible=function()return true end;gui.MousePos=function()return rects[1].x+3,rects[1].y+3 end
hooks.Think['HVM.Profile.HintsClick']();pressed=true;hooks.Think['HVM.Profile.HintsClick']();assert(pref=='1')
pressed=false;hooks.Think['HVM.Profile.HintsClick']();for i=1,3 do now=now+.10;paint()end
HVM.TeamPicker.IsOpen=true;rects={};paint();assert(#rects==0);HVM.TeamPicker.IsOpen=false
phase='finished';rects={};paint();assert(#rects==0);phase='active';blackout=true;rects={};paint();assert(#rects==0);blackout=false
sw,sh=960,540;rects={};paint();assert(#rects==10);for _,r in ipairs(rects)do assert(r.x>=0 and r.y>=0 and r.x+r.w<=sw and r.y+r.h<=sh)end
""")
print("PASS: horizontal F4-style keycaps, cached chat bind, chat-open visibility, F3/cursor persistent toggle and clipped slide")

# Preference survives an AutoRefresh; collapsed strip never allocates a panel.
r.execute(r"""pref='0'""")
r.execute(module)
r.execute(r"""
local count=created;run('HUDPaint');assert(created==count and not HVM.Profile.IsOpen())
-- Opening/closing the F4 page does not alter the shortcut preference.
assert(cookie.GetString('hvm_hints_visible','1')=='0')
""")

# Private HUD gain notices consume only validated, newer, self-only snapshots.
r.execute(module)
r.execute(r"""
local p=HVM.Profile;sw,sh=2048,864;phase='active';menu=false;console=false;blackout=false;selecting=false
HVM.Config={UI={ReducedMotion=false}}
math.Clamp=function(v,a,b)return math.max(a,math.min(b,v))end
local labels,rects,fonts={}, {},0
surface={CreateFont=function()fonts=fonts+1 end,SetFont=function()end,GetTextSize=function(v)return #v*7,16 end,SetDrawColor=function()end,DrawRect=function()end}
draw={RoundedBox=function(radius,x,y,w,h,tint)rects[#rects+1]={x=x,y=y,w=w,h=h}end,
 SimpleText=function(v,...)labels[#labels+1]=v end}
local paint=hooks.HUDPaint['HVM.Profile.XPGain']
local function render()labels,rects={},{};paint()end
local function has(v)for _,label in ipairs(labels)do if label==v then return true end end return false end
local function newer(revision,xp,level,within,cost)
 local s=snapshot(revision);s.profile.xp=xp;s.profile.level=level;s.profile.levelXP=within;s.profile.nextLevelXP=cost
 return s
end
local beforeSounds=#sounds
deliver(snapshot(1));render();assert(#labels==0,"first ready baseline is silent")
phase='finished';deliver(newer(2,80,0,80,100));render();assert(#labels==0,"result overlay holds toast")
now=now+15;phase='active';render();now=now+.3;render();assert(has('ПОЛУЧЕН ОПЫТ') and has('+30 XP') and #sounds==beforeSounds)
deliver(newer(3,160,1,60,200));render();assert(has('УРОВЕНЬ ПОВЫШЕН') and has('+110 XP') and has('Уровень 0 → 1') and #sounds==beforeSounds)
deliver(newer(3,160,1,60,200));render();assert(has('+110 XP') and #sounds==beforeSounds)
for i=1,120 do render() end;assert(fonts==4 and #sounds==beforeSounds)
assert(p.Open());local b=ready();render();assert(#labels==0)
assert(b.lastPrime:find('snapshot1',1,true) and b.lastData:find('snapshot3',1,true),"prime real earlier snapshot before first F4 show")
local count=#sounds
b.bridge.sound('level',b.epoch,1,160);assert(#sounds==count,"progression audio removed from native bridge")
p.Close();advance(.2);render();assert(has('+110 XP') and #sounds==count,"F4 adds no gain/audio")
now=now+9;render();assert(#labels==0)
deliver(newer(4,50,0,50,100));render();assert(#labels==0,"decrease is never a reward")
local unknown=snapshot(5);unknown.ready=false;unknown.profile.xp=nil;unknown.profile.level=nil;unknown.profile.maxLevel=nil;unknown.profile.levelXP=nil;unknown.profile.nextLevelXP=nil;deliver(unknown)
deliver(newer(6,200,1,100,200));render();assert(#labels==0,"new baseline after unknown is silent")
local wrong=newer(7,220,1,120,200);wrong.profile.steamID64='76561199999999999';deliver(wrong);render();assert(#labels==0)
HVM.Config.UI.ReducedMotion=true;deliver(newer(7,250,1,150,200));render();assert(has('+50 XP') and has('ПОЛУЧЕН ОПЫТ'))
sw,sh=960,540;render();assert(fonts==8 and has('+50 XP'));for _,b in ipairs(rects)do assert(b.x>=0 and b.y>=0 and b.x+b.w<=sw and b.y+b.h<=sh)end
-- A new level arrives while the modal is open. HUD waits, both remain silent.
now=now+9;render();assert(p.Open());local b=p.Browser
local count=#sounds;deliver(newer(8,400,2,100,300));render();assert(#labels==0 and #sounds==count)
b.bridge.sound('level',b.epoch,2,400);assert(#sounds==count)
p.Close();advance(.2);render();assert(has('УРОВЕНЬ ПОВЫШЕН') and #sounds==count)
""")
print("PASS: self-only XP toast baseline, coalesced gain/level, delayed overlays, F4 earlier seed, no progression audio or duplicate HUD reward")
