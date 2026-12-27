"""Exercise public level publishing, profile request and actual native TAB modal."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
SERVER=true CLIENT=false
now=0;function SysTime()return now end;function RealTime()return now end
function IsValid(p)return type(p)=="table" and not p.invalid end
function Color(r,g,b,a)return {r=r,g=g,b=b,a=a or 255}end
local pm={};pm.__index=pm
entities={}
function person(i,team,bot)
 local p=setmetatable({i=i,uid=i+100,side=team,bot=bot,id=string.format("7656119800000%04d",i),nw={},sets=0},pm)
 entities[i]=p;return p
end
function pm:IsPlayer()return true end
function pm:IsBot()return self.bot==true end
function pm:Team()return self.side end
function pm:SteamID64()return self.id end
function pm:UserID()return self.uid end
function pm:EntIndex()return self.i end
function pm:Nick()return self.nickname or "User "..self.i end
function pm:GetNWInt(k,d)return self.nw[k] or d end
function pm:SetNWInt(k,v)self.nw[k]=v;self.sets=self.sets+1 end
function pm:sam_get_nwvar(k,d)if k=="cloaked" then return self.cloaked==true end;return d end
function Entity(i)return entities[i]end
viewer=person(1,1);target=person(2,2);bot=person(3,1,true);staff=person(4,3);observer=person(5,1002)
local storage={Normalize=function(v)return math.max(0,math.floor(tonumber(v) or 0))end,
 Combine=function(_,a,b)return (a or 0)+(b or 0)end,ValidIdentity=function(id)return type(id)=="string" and #id==17 and id:match("^%d+$")~=nil end}
local stats={Records={}}
function stats.Identity(p)if IsValid(p) and not p:IsBot() then return p.id end end
function stats.EffectiveXP(b)return math.max(0,(b.xp or 0)-(b.xp_debited or 0))end
local function track(p,xp)
 stats.Records[p.id]={Player=p,Base={xp=xp,xp_debited=0},Pending={},InFlight={}}
end
track(viewer,0);track(target,200);track(staff,500);track(observer,400)
snapshots=0
function stats.ProfileSnapshot(p)
 snapshots=snapshots+1
 if not stats.Records[p.id].Base then return {ready=false}end
 return {ready=true,profile={steamID64="PRIVATE_ID",xp=99999,levelXP=998,rank="PRIVATE_RANK",playSeconds=4455},chance={percent=98,waitRounds=45},
 overall={kills=11,deaths=3,damage=456,points=789,bestPoints=123,rounds={won=4,lost=2,drawn=1},matches={won=2,lost=1,drawn=0},secret=9999},
 human={starts=5,won=3,lost=1,drawn=1,kills=2,deaths=1,damage=300,points=345,bestPoints=111,propsBuilt=8,repairs=10,revives=2,healed=22,survived=3,secret=333},
 monster={starts=2,won=1,lost=1,drawn=0,kills=9,deaths=2,damage=156,points=444,bestPoints=123,propsDestroyed=4}}
end
HVM={Constants={Team={HUMANS=1,MONSTERS=2}},Config={UI={PlayerNames={TestBotLevel=0}}},Stats=stats,Storage=storage,Progression={DescribeXP=function(x)return {level=math.min(100,math.floor(x/100))}end},
 AdminDuty={IsAdministrative=function(p)return p.side==3 end,IsNonCombatant=function(p)return p.staff==true end}}
timers={};timer={Create=function(name,interval,_,fn)assert(interval==1);timers[name]=fn end}
hook={Add=function()end};registered={};util={AddNetworkString=function(n)registered[n]=true end}
packets={};local current,request,receiver,cursor
net={Receive=function(_,fn)receiver=fn end,Start=function(n)assert(registered[n]);current={}end,
 WriteUInt=function(v,bits)assert(type(v)=="number" and v>=0 and v<2^bits);current[#current+1]=v end,
 WriteBool=function(v)current[#current+1]=v end,Send=function(to)packets[#packets+1]={to=to,data=current}end}
local function read()local v=request[cursor];cursor=cursor+1;return v end
net.ReadUInt=read;net.ReadString=read
function send_req(p,uid,id,length,index,token)
 request={token or 1,index or target.i,uid or target.uid,id or target.id};cursor=1
 receiver(length or 208,p)
end
''')
for path in ('players/sh_public_profile.lua','players/sv_public_profile.lua'):
    lua.execute((ROOT/path).read_text(encoding='utf-8-sig'))
lua.execute(r'''
local tick=timers["HVM.PublicProfile.Level"]
local public=HVM.PublicProfile
local rec=HVM.Stats.Records[target.id]
rec.Pending={xp=50};rec.InFlight={xp=100,xp_debited=50};tick()
assert(public.Level(target)==3 and public.Level(viewer)==0 and public.Level(bot)==nil and public.Level(staff)==nil and public.Level(observer)==nil)
assert(public.DisplayLevel(bot)==0 and not public.IsTarget(bot) and bot.sets==0 and not HVM.Stats.Records[bot.id])
HVM.Config.UI.PlayerNames.TestBotLevel=false;assert(public.DisplayLevel(bot)==nil)
HVM.Config.UI.PlayerNames.TestBotLevel=0
bot.side=3;assert(public.DisplayLevel(bot)==nil);bot.side=1
bot.cloaked=true;assert(public.DisplayLevel(bot)==nil);bot.cloaked=false
local sets=target.sets;tick();assert(target.sets==sets and snapshots==0,"unchanged scalar only, no profile cache reads")
rec.Pending.xp_debited=250;tick();assert(public.Level(target)==0,"admin XP decrease reflected")
target.side=3;tick();assert(target:GetNWInt(public.LevelKey,-1)==-1);target.side=2;rec.Pending.xp_debited=0;tick()
send_req(viewer);assert(#packets==1 and packets[1].to==viewer and snapshots==1)
local packet=packets[1].data
assert(packet[1]==1 and packet[2]==target.i and packet[3]==target.uid and packet[4]==3 and packet[5]==true)
assert(#packet==5+#public.Fields and packet[6]==11 and packet[7]==3)
for _,v in ipairs(packet)do assert(type(v)=="number" or type(v)=="boolean")end -- no private strings / identity
for i,field in ipairs(public.Fields)do
 assert(not field:find("xp",1,true) and not field:find("chance",1,true) and not field:find("secret",1,true))
 if field=="human.revives" then assert(packet[i+5]==2)end
 if field=="monster.propsDestroyed" then assert(packet[i+5]==4)end
end
send_req(viewer);assert(#packets==1,"rate limit valid repeated requests")
now=2;send_req(viewer,target.uid+1);assert(#packets==1)
now=4;send_req(viewer,target.uid,"76561198000099999");assert(#packets==1)
now=6;send_req(viewer,bot.uid,bot.id,208,bot.i);assert(#packets==1)
now=8;send_req(viewer,staff.uid,staff.id,208,staff.i);assert(#packets==1)
now=10;send_req(bot);assert(#packets==1)
now=12;send_req(viewer,target.uid,target.id,207);assert(#packets==1)
now=14;target.cloaked=true;send_req(viewer);assert(#packets==1);target.cloaked=false
now=16;rec.Player=viewer;send_req(viewer);assert(#packets==1);rec.Player=target
now=18;rec.Base=nil;send_req(viewer);assert(#packets==2 and #packets[2].data==5 and not packets[2].data[5] and packets[2].data[4]==127)
serverPacket=packet
''')
print("PASS: public scalar level (including XP debit), stable live request, rate/auth, strict aggregate whitelist, missing baseline")

lua.execute(r'''
SERVER=false CLIENT=true
local panel={};panel.__index=panel
function panel:SetPos(x,y)self.x,self.y=x,y end;function panel:SetSize(w,h)self.w,self.h=w,h end
function panel:GetWide()return self.w or 700 end;function panel:GetTall()return self.h or 460 end
function panel:SetTall(h)self.h=h end;function panel:Dock()end;function panel:SetText()end;function panel:SetCursor()end
function panel:SetZPos()end;function panel:SetMouseInputEnabled()end;function panel:SetKeyboardInputEnabled()end;function panel:SetPlayer()end
function panel:SetTooltip(text)self.tooltip=text end
function panel:IsVisible()return self.visible~=false end
function panel:SetAlpha(value)self.alpha=value end
function panel:AlphaTo(value,time)self.alpha=value;self.transitions=(self.transitions or 0)+1;assert(time>0)end
function panel:IsHovered()return false end;function panel:Remove()self.invalid=true;for _,p in ipairs(self.children)do p:Remove()end end
function new_panel(kind,parent)
 local p=setmetatable({kind=kind,parent=parent,children={}},panel);if parent then parent.children[#parent.children+1]=p end;return p
end
vgui={Create=new_panel};HVM.Scoreboard={Frame=new_panel("DPanel")};HVM.Scoreboard.Frame:SetSize(800,520)
local theme={Background=Color(0,0,0),Border=Color(1,1,1),Surface=Color(2,2,2),Raised=Color(3,3,3),Text=Color(4,4,4),Muted=Color(5,5,5)}
fits=0;HVM.UI={Theme=theme,FitText=function(v)fits=fits+1;return v end,PlaySound=function()end}
local no=function()end
surface={CreateFont=no,SetDrawColor=no,DrawLine=no}
guiVisible=false;gui={IsGameUIVisible=function()return guiVisible end}
escapeDown=false;KEY_ESCAPE=70;input={IsKeyDown=function(key)assert(key==KEY_ESCAPE);return escapeDown end}
HVM.UI.DrawArtwork=function() error("approved black banner must not use artwork") end
closeGlyphs=0;HVM.UI.DrawIcon=function(name,_,_,size,tint)
 assert(name=="close" and size==25 and tint.r>tint.g and tint.r>tint.b);closeGlyphs=closeGlyphs+1
end
texts={};draw={RoundedBox=function()end,SimpleText=function(s)texts[#texts+1]=s end}
TEXT_ALIGN_CENTER=1 TEXT_ALIGN_LEFT=0 TOP=1
local recv,cursor,input,writing
requests={}
net.Receive=function(_,fn)recv=fn end;net.Start=function()writing={}end
net.WriteUInt=function(v)writing[#writing+1]=v end;net.WriteString=function(v)writing[#writing+1]=v end
net.SendToServer=function()requests[#requests+1]=writing end
local function read()local v=input[cursor];cursor=cursor+1;return v end
net.ReadUInt=read;net.ReadBool=read
function deliver(packet)input=packet;cursor=1;recv(72+(packet[5] and #HVM.PublicProfile.Fields*32 or 0))end
function paint_children(p)
 if p.Paint then p:Paint(p:GetWide(),p:GetTall())end
 for _,c in ipairs(p.children)do if IsValid(c) then paint_children(c)end end
end
function has(v)for _,s in ipairs(texts)do if s==v then return true end end;return false end
''')
lua.execute((ROOT/'ui/cl_public_profile.lua').read_text(encoding='utf-8-sig'))
lua.execute(r'''
local public=HVM.PublicProfile
assert(not public.Open(bot) and not public.Open(staff))
assert(public.Open(target) and #requests==1)
serverPacket[1]=requests[1][1];deliver(serverPacket)
local layer=public.Frame;local card=layer.children[1]
assert(layer.transitions==1,"one opening fade")
texts={};paint_children(layer);assert(has("УБИЙСТВА") and has("11") and has("ПОБЕДЫ В МАТЧАХ") and has("УРОВЕНЬ"))
assert(not has("Обновляется автоматически") and closeGlyphs==1)
local fitsBefore=fits;paint_children(layer);assert(fits==fitsBefore,"card values/layout cached on stable paint")
target.nickname="Другой ник";layer:Think();texts={};paint_children(layer)
assert(has(target.nickname) and fits==fitsBefore+1,"only the name needs fitting")
HVM.UI.TextLayoutRevision=2;layer:Think();paint_children(layer)
assert(fits>fitsBefore+2,"text measurements refreshed with fonts")
fitsBefore=fits;layer:Think();paint_children(layer);assert(fits==fitsBefore)
-- Three native tab controls, no new network requests on page changes.
local buttons={};for _,p in ipairs(card.children)do if p.kind=="DButton" then buttons[#buttons+1]=p end end
assert(#buttons==4 and buttons[1].tooltip=="Закрыть" and buttons[1].w==36 and buttons[1].h==36)
assert(buttons[1].y+buttons[1].h<52,"red X must be outside the neutral banner")
assert(buttons[2].x+buttons[2].w+9<=buttons[3].x and buttons[3].x+buttons[3].w+9<=buttons[4].x)
buttons[3].DoClick();texts={};paint_children(layer);assert(has("ПОДНЯТО СОЮЗНИКОВ") and has("ВЫЖИВАНИЯ") and #requests==1)
buttons[4].DoClick();texts={};paint_children(layer);assert(has("ПОСТРОЕК УНИЧТОЖЕНО") and #requests==1)
-- Garry's Mod may invoke old child callbacks during the closing frame, even
-- after panel removal. Reproduce the actual nil tabs[tab] Paint at line 127
-- and the equivalent grid/tab callbacks, bypassing our mock IsValid filter.
local oldGrid
for _,child in ipairs(card.children)do if child.kind=="DScrollPanel" then oldGrid=child.children[1]end end
assert(oldGrid and oldGrid.Paint)
assert(oldGrid.transitions==2)
buttons[4].DoClick();assert(oldGrid.transitions==2,"selected tab does not replay animation")
-- Two real auto-refresh windows: unchanged data preserves the existing
-- formatted cards, then a changed value updates in place without fades.
local unchangedFits=fits
now=now+7.9;layer:Think();assert(#requests==1)
now=now+.2;layer:Think();assert(#requests==2)
for _=1,120 do layer:Think()end;assert(#requests==2,"one in-flight request")
serverPacket[1]=requests[2][1];deliver(serverPacket);paint_children(layer)
assert(fits==unchangedFits and layer.transitions==1 and oldGrid.transitions==2)
now=now+8.1;layer:Think();assert(#requests==3)
serverPacket[1]=requests[3][1];serverPacket[#serverPacket]=13;deliver(serverPacket)
texts={};paint_children(layer);assert(has("ПОСТРОЕК УНИЧТОЖЕНО") and has("13"))
assert(oldGrid.transitions==2 and layer.transitions==1,"data refresh is not a transition")
public.Close();assert(not IsValid(layer) and not public.Frame)
texts={};card:Paint(card.w,card.h);oldGrid:Paint(oldGrid:GetWide(),oldGrid:GetTall());layer:Think()
buttons[4]:Paint(buttons[4].w,buttons[4].h);buttons[4].DoClick();buttons[2].DoClick();buttons[1].DoClick()
assert(not next(texts) and not public.Frame and #requests==3,"removed callbacks are inert")
assert(public.Open(target) and #requests==3,"short cache reuses public data")
local reopened=public.Frame
-- Stale controls must not close/repaint/change the newly opened view.
texts={};card:Paint(card.w,card.h);oldGrid:Paint(oldGrid:GetWide(),oldGrid:GetTall());layer:Think()
buttons[4].DoClick();buttons[2].DoClick();buttons[1].DoClick()
assert(public.Frame==reopened and not next(texts) and #requests==3)
paint_children(reopened);assert(has("ПОБЕДЫ В МАТЧАХ"),"new view retains its own selected tab")
-- An invisible panel or engine menu never sends refresh requests.
now=now+8.1;reopened.visible=false;reopened:Think();assert(#requests==3)
reopened.visible=true;guiVisible=true;reopened:Think();assert(#requests==3)
guiVisible=false;reopened:Think();assert(#requests==4)
deliver({requests[4][1],target.i,target.uid,3,false})
texts={};paint_children(reopened);assert(has("11") and has("Данные временно не обновляются"),"retain last good data")
now=now+8.1;reopened:Think();assert(#requests==5)
now=now+4.1;reopened:Think();texts={};paint_children(reopened)
assert(has("11") and #requests==5,"timeout retains cache and backs off")
now=now+7.9;reopened:Think();assert(#requests==5)
now=now+.2;reopened:Think();assert(#requests==6)
escapeDown=true;reopened:Think();assert(not public.Frame,"Escape closes without keyboard capture")
escapeDown=false;now=now+20;reopened:Think();assert(#requests==6,"closed panels do not poll")
serverPacket[1]=requests[6][1];deliver(serverPacket);assert(not public.Frame,"closed panels ignore outstanding replies")
assert(public.Open(target) and #requests==7)
target.uid=999;public.Frame.Think();assert(not public.Frame,"reused row closes")
target.uid=102;now=now+15;assert(public.Open(target) and #requests==8)
local stale=serverPacket;stale[1]=requests[1][1];deliver(stale);texts={};paint_children(public.Frame);assert(not has("11"),"stale token not displayed")
-- Real X hit area and tabs remain separated at the smallest common viewport.
public.Close();HVM.Scoreboard.Frame:SetSize(600,440);now=now+2
assert(public.Open(target) and #requests==9)
local small=public.Frame.children[1];local controls={}
for _,p in ipairs(small.children)do if p.kind=="DButton" then controls[#controls+1]=p end end
assert(#controls==4 and controls[1].x+controls[1].w<=small.w and controls[2].y>controls[1].y+controls[1].h)
assert(controls[4].x+controls[4].w<=small.w-15)
controls[1].DoClick();assert(not public.Frame)
now=now+2;assert(public.Open(target) and #requests==10)
local parent=HVM.Scoreboard.Frame;local obsolete=public.Frame
parent:Remove();obsolete:Think();assert(not public.Frame,"parent TAB removal retires child view")
deliver(serverPacket);assert(not public.Frame,"closed TAB ignores delayed reply")
''')
loader=(ROOT/'shared.lua').read_text(encoding='utf-8-sig')
assert loader.index('server("players/sv_profile.lua")') < loader.index('server("players/sv_public_profile.lua")')
assert loader.index('client("ui/cl_public_profile.lua")') < loader.index('client("ui/cl_scoreboard.lua")')
print("PASS: native modal tabs and X, separated small layout, bounded automatic refresh/pause/timeout, cached paints, stable identity/close/stale cleanup and loader order")
