"""Native round UI test; Lupa Lua 5.1 mocks. No GMod engine/restart required."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode" / "ui"
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(r"""
CLIENT=true
now=100
function RealTime() return now end
function CurTime() return now end
function FrameNumber() return math.floor(now*1000) end
function math.Clamp(x,min,max) return math.max(min,math.min(max,x)) end
function Color(r,g,b,a) return {r=r,g=g,b=b,a=a or 255} end
function istable(x) return type(x)=="table" end
function IsValid(x) return type(x)=="table" and x.valid==true end
screenW,screenH=1280,720
function ScrW() return screenW end
function ScrH() return screenH end
TEXT_ALIGN_LEFT=0 TEXT_ALIGN_CENTER=1 TEXT_ALIGN_RIGHT=2 TEXT_ALIGN_TOP=0
TEAM_SPECTATOR=1002
gui={IsGameUIVisible=function() return menuOpen==true end}
game={GetMap=function() return "current_map" end}
local function makeply(id,name,team)
    return {valid=true,id=id,name=name,team=team,alive=true,
        SteamID64=function(self) return self.id end,Nick=function(self)return self.name end,
        Team=function(self)teamCalls=(teamCalls or 0)+1;return self.team end,Alive=function(self)return self.alive end,
        GetNW2Bool=function(self,k,default) if k=="HVM.Round.Participant" then return self.participant==true end return default end,
        GetNW2String=function(self,k,default) if k=="HVM.Round.Status" then return self.status or default end return default end}
end
ply=makeply("76561198000000001","Люмен",1)
other=makeply("76561198000000002","Разлом",2)
function LocalPlayer() return ply end
player={GetAll=function() return {ply,other} end}
HVM={Config={Rounds={Enabled=true,HUD={WarnSeconds=10,ScoreAnimation=true,TimerPulse=true,FutureTickSound=false},Vote={SubmitCooldown=.2}}},
    Constants={Team={HUMANS=1,MONSTERS=2}},
    Round={},UI={},Classes={},AdminDuty={},TeamPicker={},Scoreboard={},Chat={}}
HVM.AdminDuty.IsAdministrative=function() return administrative==true end
HVM.AdminDuty.IsSuspended=function() return suspended==true end
fitCalls=0;HVM.UI.FitText=function(v) fitCalls=fitCalls+1;return v end
HVM.UI.Artwork=function() return {IsError=function()return false end,Width=function()return 64 end,Height=function()return 64 end} end
HVM.UI.PlayerModel=function()error("round portraits must not load a player model")end
uvCalls=0;HVM.UI.ArtUV=function()uvCalls=uvCalls+1;return 0,0,1,1 end
HVM.Classes.GetPortrait=function()error("round portraits must not load class art")end
state={Phase="active",Round=3,HumanScore=1,MonsterScore=0,EndsAt=109}
HVM.Round.GetState=function()return state end
HVM.Round.GetRemaining=function(s)return math.max(0,s.EndsAt-now) end
HVM.Round.Results={GetState=function()return result end}
sends={}
HVM.Round.MapVote={GetState=function()return vote end,Choose=function(index,x,y)
    sends[#sends+1]={index=index,x=x,y=y};return true end}

hooks={}
hook={Add=function(event,id,fn) hooks[event]=hooks[event] or {};hooks[event][id]=fn end,
    Run=function(name,...) if name=="HVM.RoundHUD.FutureTick" then tickCalls=(tickCalls or 0)+1 end end}
function run(event) for _,fn in pairs(hooks[event] or {}) do fn() end end
function step(amount) now=now+amount;run("Think") end
labels,rects,fonts,panels,created={}, {}, {}, {},0
local function checkcolor(c) assert(type(c)=="table" and type(c.r)=="number","invalid color") end
surface={CreateFont=function(name,spec) fonts[name]=spec end,
    SetFont=function()end,GetTextSize=function(text)return #text*4,15 end,
    SetDrawColor=function(a,...) if type(a)=="table" then checkcolor(a) elseif type(a)~="number" then error("bad color") end end,
    DrawRect=function(...) rects[#rects+1]={...} end,DrawOutlinedRect=function()end,DrawPoly=function(poly)assert(#poly>=3)end,
    SetMaterial=function()end,DrawTexturedRect=function()end,DrawTexturedRectUV=function()end}
draw={NoTexture=function()end,RoundedBox=function(_,x,y,w,h,c)checkcolor(c);assert(w>0 and h>0);rects[#rects+1]={x,y,w,h}end,SimpleText=function(v,f,x,y,c,...)checkcolor(c);labels[#labels+1]={v=v,c=c,x=x,y=y,font=f}end,
    SimpleTextOutlined=function(v,f,x,y,c,...)checkcolor(c);labels[#labels+1]={v=v,c=c,x=x,y=y,font=f}end}
function Material(path) return {IsError=function()return path:find("maps/thumb")~=nil and not path:find("gm_a",1,true) end,Width=function()return 64 end,Height=function()return 64 end} end
-- Native AvatarImage, stencil and panel lifecycle are observed independently.
local avatarBinds,avatarPaints,rectangleClears=0,0,0
local stencilEnabled=false
local compare,pass,ref
STENCIL_ALWAYS=1;STENCIL_EQUAL=2;STENCIL_REPLACE=3;STENCIL_KEEP=4
render={ClearStencilBufferRectangle=function(x1,y1,x2,y2,value)
        assert(x1>=0 and y1>=0 and x2<=ScrW() and y2<=ScrH() and x2>x1 and y2>y1 and value==0)
        rectangleClears=rectangleClears+1
    end,ClearStencil=function()error("full-screen stencil clear for one avatar")end,
    SetStencilEnable=function(v)stencilEnabled=v end,
    SetStencilWriteMask=function(v)assert(v==255)end,SetStencilTestMask=function(v)assert(v==255)end,
    SetStencilReferenceValue=function(v)ref=v end,
    SetStencilCompareFunction=function(v)compare=v end,
    SetStencilPassOperation=function(v)pass=v end,
    SetStencilFailOperation=function(v)assert(v==STENCIL_KEEP)end,
    SetStencilZFailOperation=function(v)assert(v==STENCIL_KEEP)end}
local oldPoly=surface.DrawPoly
surface.DrawPoly=function(poly)
    oldPoly(poly)
    if stencilEnabled then assert(compare==STENCIL_ALWAYS and pass==STENCIL_REPLACE and ref==1 and #poly==28) end
end
function AvatarCounts() return avatarBinds,avatarPaints,rectangleClears end
function StencilClean() return not stencilEnabled end
local methods={}
function methods:SetPaintedManually(v)self.manual=v end
function methods:SetSteamID(id,size)
    assert(self.kind=="AvatarImage" and (size==64 or size==184) and #id==17 and id:match("^%d+$"))
    self.steam=id;self.resolution=size;avatarBinds=avatarBinds+1
end
function methods:SetPlayer() error("must use SteamID snapshot, not mutable entity") end
function methods:SetAlpha(a)self.alpha=a end
function methods:LocalToScreen(x,y)
    local p=self
    while p do x,y=x+p.x,y+p.y;p=p.parent end
    return x,y
end
function methods:PaintManual()
    assert(self.manual and self.steam and not self.mouse and not self.keyboard)
    assert(stencilEnabled and compare==STENCIL_EQUAL and pass==STENCIL_KEEP and ref==1)
    assert(self.w==self.h and self.alpha>=0 and self.alpha<=255)
    avatarPaints=avatarPaints+1
end
for _,name in ipairs({"SetTitle","ShowCloseButton","SetDraggable","SetSizable","SetDeleteOnClose","SetText","SetZPos"}) do
    methods[name]=function()end
end
function methods:SetPos(x,y) self.x,self.y=x,y end
function methods:GetPos() return self.x,self.y end
function methods:SetSize(w,h) self.w,self.h=w,h end
function methods:GetWide() return self.w end
function methods:GetTall() return self.h end
function methods:SetVisible(v) self.visible=v end
function methods:IsVisible() return self.visible end
function methods:SetDoubleClickingEnabled(v) self.doubleClicking=v end
function methods:SetMouseInputEnabled(v) self.mouse=v end
function methods:SetKeyboardInputEnabled(v) self.keyboard=v end
function methods:MakePopup() self.popup=(self.popup or 0)+1;self.mouse=true;self.keyboard=true end
function methods:IsHovered() return false end
function methods:LocalCursorPos() return self.cursorX or self.w/2,self.cursorY or self.h/2 end
function methods:Remove()
    self.valid=false
    for _,p in ipairs(self.children) do if p.valid then p:Remove()end end
end
vgui={Create=function(kind,parent)
    created=created+1
    local p=setmetatable({kind=kind,valid=true,parent=parent,children={},x=0,y=0,w=20,h=20,visible=true},{__index=methods})
    panels[#panels+1]=p;if parent then parent.children[#parent.children+1]=p end
    return p
end}
function paint(p)
    if not p.valid or not p.visible or p.manual then return end
    if p.Paint then p:Paint(p.w,p.h) end
    for _,child in ipairs(p.children) do paint(child) end
end
function has(label)
    for _,r in ipairs(labels) do if r.v==label then return true end end
    return false
end
function drawhud()
    labels={};run("HUDPaint")
end
function render_frame(p) labels={};rects={};paint(p);assert(StencilClean())end
function label(text) for _,r in ipairs(labels) do if r.v==text then return r end end end
function mark(card,id) return card.Stamps[id] end
function active_stamps(f)
    local n=0
    for _,card in ipairs(f.Cards)do for _,p in pairs(card.Stamps)do if IsValid(p) then n=n+1 end end end
    return n
end
""")
for module in ("cl_round_hud.lua", "cl_round_results.lua", "cl_round_vote.lua"):
    lua.execute((ROOT / module).read_text("utf-8-sig"))
lua.execute(r"""
-- Real HUD score and timer, no fake counters; pulse uses red only in final seconds.
state.PlannedRounds=5
drawhud();assert(has("01") and has("00:09") and has("РАУНД 3 / 5"));local c1=label("00:09").c
assert(c1.r>230 and c1.g<180 and tickCalls==nil)
now=100.25;drawhud();local c2=label("00:08").c;assert(c2.r~=c1.r or c2.g~=c1.g)
state.HumanScore=2;drawhud();assert(label("02"),"new actual score must display immediately")
state.HumanScore=0;drawhud();assert(label("00"),"decrease displays authoritative value")
HVM.Config.Rounds.HUD.ReducedMotion=true;drawhud();local cr=label("00:08").c
now=100.5;drawhud();assert(label("00:08").c.g==cr.g)
HVM.Config.Rounds.HUD.FutureTickSound=true;drawhud();drawhud();assert(tickCalls==1)
HVM.Config.Rounds.HUD.FutureTickSound=false;HVM.Config.Rounds.HUD.ReducedMotion=false
ply.alive=false;ply.team=TEAM_SPECTATOR;ply.participant=false;ply.status="dead"
drawhud();assert(#labels==0,"unrelated spectator must not get active HUD")
ply.participant=true;drawhud();assert(has("Охота") and HVM.RoundHUD.GetBottomY())
ply.status="withdrawn";drawhud();assert(#labels==0)
ply.alive=true;ply.team=1;ply.participant=nil;ply.status=nil
state.Phase="preparation";ply.team=2;drawhud();assert(has("Логово"))
ply.team=1;drawhud();assert(has("Фора"))
state.Phase="finished";state.EndsAt=now+15;ply.participant=true
step(.11);assert(not HVM.RoundUI.ResultFrame)
labels={};run("PostDrawHUD");assert(has("Раунд завершён") and not has("Победа людей") and HVM.RoundUI.IsOverlayActive())
ply.participant=false;now=now+.001;labels={};run("PostDrawHUD");assert(not has("Раунд завершён") and not HVM.RoundUI.IsOverlayActive());ply.participant=true
result={Round=3,EndsAt=state.EndsAt,Winner="humans",HumanScore=1,MonsterScore=0,PersonalTeam="humans",Personal={
    Survival=240,Points=125,Kills=2,Damage=77,Healing=35,Revives=4,Repairs=8,Deaths=1},XP={Amount=90,LevelBefore=1,LevelAfter=3},
    MVP={Name="Люмен",Team="humans",SteamID64=ply.id,Points=125,Survival=240,Kills=2},
    Top={{Name="Люмен",Team="humans",SteamID64=ply.id,Points=125,Survival=240,Kills=2},
    {Name="Разлом",Team="monsters",SteamID64=other.id,Points=110,Survival=220,Kills=3},
    {Name="Offline",Team="humans",SteamID64="76561198000000003",Points=90},
    {Name="Bot1",Team="monsters",SteamID64="",Points=70},
    {Name="Bot2",Team="monsters",SteamID64="0",Points=60}},
    -- Exact minimal V2 wire award shape: no Points, Kills or Survival.
    Awards={{Kind="survival",Name="Люмен",Team="humans",SteamID64=ply.id,Value=240},
        {Kind="damage",Name="Разлом",Team="monsters",SteamID64=other.id,Value=77},
        {Kind="revives",Name="Offline",Team="humans",SteamID64="76561198000000003",Value=4},
        {Kind="kills",Name="Bot1",Team="monsters",SteamID64="",Value=3},
        {Kind="healing",Name="Bot2",Team="humans",SteamID64="0",Value=15}}}
ply.team=2 -- received human role must win over the current monster team
ply.alive=false -- participant may be already in spectator mode
step(.11);local f=HVM.RoundUI.ResultFrame
assert(IsValid(f) and f.visible and f.mouse and not f.keyboard)
local binds,painted=AvatarCounts()
assert(binds==7 and painted==0 and f.PersonalTeam=="humans" and #f.Awards==5)
local ownMVP=f.SteamAvatars.mvp;local ownLeader=f.SteamAvatars.humans1;local offline=f.SteamAvatars.humans2
assert(ownMVP.steam==ply.id and ownMVP.resolution==184 and ownLeader.steam==ply.id)
assert(offline.steam=="76561198000000003" and f.SteamAvatars.monsters1.steam==other.id)
assert(not f.SteamAvatars.monsters2 and not f.SteamAvatars.monsters3)
assert(f.TeamRows.monsters[2].Face.Avatar==nil and f.TeamRows.monsters[3].Face.Avatar==nil)
local awardAvatar=f.SteamAvatars["award:survival"]
assert(awardAvatar.steam==ply.id and f.SteamAvatars["award:damage"].steam==other.id)
assert(f.SteamAvatars["award:revives"].steam=="76561198000000003")
assert(not f.SteamAvatars["award:kills"] and not f.SteamAvatars["award:healing"])
for i,r in ipairs(f.Awards) do
 local left=f.Left+(i-1)*f.ContentW/5;local right=left+f.ContentW/5
 assert(r.Face.X>=left and r.Face.X+r.Face.Size<r.TextX and r.TextX<right)
 assert(r.Face.Y>f.AwardsY and r.Face.Y+r.Face.Size<f.LeadersY)
end
render_frame(f);assert(has("Победа людей"),"winner title immediately visible, no blank fade")
local made=created;step(.11);assert(HVM.RoundUI.ResultFrame==f and created==made)
step(.5);render_frame(f);assert(has("Победа людей") and not has("ТВОИ РЕЗУЛЬТАТЫ"))
step(1.3);render_frame(f);assert(has("ТВОИ РЕЗУЛЬТАТЫ"))
f.SkipButton:DoClick();render_frame(f);assert(has("ТВОИ РЕЗУЛЬТАТЫ") and has("125") and has("04:00") and has("ИГРОК РАУНДА") and has("Лидеры команд") and has("Это ты!") and has("Люмен (ты)"))
assert(has("Номинации раунда") and has("Стойкий выживший") and has("77 HP"))
assert(label("СЛЕДУЮЩИЙ ЭТАП").x>f.Left+f.ContentW*.5 and f.ClassButton.x==f.Left, "timer right, action left")
local human,monster=label("01"),label("00");assert(human.font==HVM.RoundUI.Font("Heading") and monster.font==HVM.RoundUI.Font("Heading") and human.c.b>human.c.r and monster.c.r>monster.c.b and human.y<f.PersonalY and monster.y<f.PersonalY)
assert(#sends==0 and state.Phase=="finished","skip must be purely visual")
local initialBinds,initialPaints,initialClears=AvatarCounts()
assert(initialBinds==7 and initialPaints>=7 and initialClears==initialPaints*2)
local timeCalls=0;local oldTime=HVM.RoundUI.Time
HVM.RoundUI.Time=function(value)timeCalls=timeCalls+1;return oldTime(value)end
local cachedFit=fitCalls
for i=1,300 do render_frame(f) end
assert(timeCalls==0 and fitCalls==cachedFit,"settled results paint reuses prepared texts and cached countdown")
HVM.RoundUI.Time=oldTime
local afterBinds,afterPaints=AvatarCounts()
assert(afterBinds==initialBinds and afterPaints==initialPaints+7*300,"cached panels paint once per visible portrait")
assert(f.SteamAvatars.mvp==ownMVP and f.SteamAvatars.humans2==offline)

assert(has("+90 XP за раунд") and has("Уровень 1 → 3"))
result.Personal=nil;step(.12);assert(f.SteamAvatars.mvp==ownMVP and f.SteamAvatars.humans1==ownLeader and AvatarCounts()==7);render_frame(f);assert(has("Личные данные раунда недоступны."))
result.Personal={Survival=240,Points=125,Kills=2,Damage=77};step(.12);render_frame(f)
-- The monster gets real combat metrics, not human-specific time/heal/revive;
-- even if the player now has a human live team and the wire includes survival.
local priorMVP=f.SteamAvatars.mvp
result.PersonalTeam="monsters";result.Personal={Survival=987,Points=125,Kills=7,Damage=77,Deaths=2,Healing=35,Revives=4,Repairs=8}
result.MVP.Team="monsters";result.MVP.Survival=987;ply.team=1
step(.12);render_frame(f)
assert(f.PersonalTeam=="monsters" and #f.PersonalExtra==0 and f.PersonalMetrics[1][1]=="Kills" and f.PersonalMetrics[4][1]=="Deaths")
assert(not has("Время выживания") and not has("16:27") and has("Смерти") and not has("Лечение: 35"))
assert(f.SteamAvatars.mvp==priorMVP and f.SteamAvatars["award:survival"]==awardAvatar and AvatarCounts()==7)
-- Legacy snapshots derive the role from snapshot identity, not current team.
result.PersonalTeam=nil;result.MVP.Team="humans";result.MVP.Survival=240;ply.team=2
result.Personal={Survival=240,Points=125,Kills=2,Damage=77}
step(.12);render_frame(f);assert(f.PersonalTeam=="humans" and has("Время выживания") and has("04:00"))
result.PersonalTeam="humans";step(.12)
assert(has("Номинации раунда"))
local previousOpened=f.Opened
result.MatchFinal=true;result.HumanScore=1;result.MonsterScore=2;result.MatchXP={Amount=30,LevelBefore=3,LevelAfter=4}
state.EndsAt=state.EndsAt+1;result.EndsAt=state.EndsAt
step(.12);render_frame(f)
assert(HVM.RoundUI.ResultFrame==f and f.Opened==previousOpened and has("+90 XP за раунд   ·   +30 XP за матч") and has("Уровень 1 → 4"))
assert(math.abs(f.CountdownDuration-(result.EndsAt-now))<.001,"promotion renews genuine deadline fraction, not animation")
assert(has("МАТЧ · ЗАВЕРШЁН") and has("Монстры победили в матче") and has("ИТОГОВЫЙ СЧЁТ") and has("Последний раунд: Победа людей") and has("01") and has("02"))
assert(not f.ClassButton.visible and f.SideButton==nil)
assert(has("ГОЛОСОВАНИЕ ЗА КАРТУ") and has("Начнётся через"))
result.MatchFinal=false;step(.12)
screenW,screenH=960,540;step(.12);assert(f.w==960 and f.h==540 and f.SkipVisual and HVM.RoundUI.ResultFrame==f)
assert(f.SteamAvatars.mvp==ownMVP and f.SteamAvatars.humans2==offline and AvatarCounts()==7)
assert(ownMVP.w==ownMVP.h and ownMVP.w==f.MVP.Face.Size and f.SteamAvatars["award:survival"]==awardAvatar)
for i,r in ipairs(f.Awards) do
 local left=f.Left+(i-1)*f.ContentW/5;local right=left+f.ContentW/5
 assert(r.Face.X>=left and r.Face.X+r.Face.Size<r.TextX and r.TextX<right)
 assert(r.Face.Y+r.Face.Size<f.LeadersY)
end

render_frame(f);assert(has("+90 XP за раунд") and label("+90 XP за раунд").y<f.MVPY and f.FooterY<f.h)
HVM.Chat.IsOpen=true;step(.12);assert(f.visible==false and f.mouse==false)
HVM.Chat.IsOpen=false;step(.12);assert(f.visible==true and f.mouse==true and f.keyboard==false)
samPanel=vgui.Create("SAM.Frame");sam={menu={get=function()return samPanel end}};step(.12);assert(not f.visible and not f.mouse);drawhud();assert(#labels==0)
samPanel:SetVisible(false);step(.12);assert(f.visible and not f.keyboard and HVM.RoundUI.ResultFrame==f)
administrative=true;step(.12);assert(not IsValid(f) and not HVM.RoundUI.ResultFrame)
administrative=false;step(.12);f=HVM.RoundUI.ResultFrame;assert(IsValid(f))
state.Phase="mapvote";state.EndsAt=now+30
step(.12);assert(not IsValid(f) and not HVM.RoundUI.ResultFrame and not IsValid(ownMVP) and not IsValid(offline) and not IsValid(awardAvatar))
vote={VoteID=42,EndsAt=state.EndsAt,AllVoted=false,Eligible=3,OwnChoice=0,
    Options={{Map="gm_a",Title="Карта A",Votes=1,Stamps={{SteamID64=other.id,Name="Разлом",Team="monsters",X=.31,Y=.45}}},
    {Map="gm_b",Title="Карта B",Votes=0,Stamps={}}}}
step(.12);f=HVM.RoundUI.VoteFrame
assert(IsValid(f) and f.visible and not f.keyboard and f.Total==1 and #f.Cards==2)
local c,d=f.Cards[1],f.Cards[2]
assert(c.doubleClicking==false and d.doubleClicking==false and c.ArtU1==0 and c.ArtU2==1 and not d.Art)
render_frame(f);assert(has("Выберите карту") and has("Карта A") and has("Карта B") and has("Нет превью"))
local measured,uvMeasured=fitCalls,uvCalls;for i=1,300 do render_frame(f) end;assert(fitCalls==measured and uvCalls==uvMeasured,"stable vote Paint must not measure text or recompute UV")
local originalOther=mark(c,other.id);assert(IsValid(originalOther) and IsValid(originalOther.Avatar))
local otherAvatar=originalOther.Avatar
assert(otherAvatar.steam==other.id and otherAvatar.manual and not otherAvatar.mouse)
local stableBinds=AvatarCounts();for i=1,300 do render_frame(f) end
assert(AvatarCounts()==stableBinds and originalOther.Avatar==otherAvatar)

c.cursorX,c.cursorY=c.w*.25,c.h*.65;c:DoClick()
assert(#sends==1 and sends[1].index==1 and math.abs(sends[1].x-.25)<.001 and math.abs(sends[1].y-.65)<.001)
assert(active_stamps(f)==2 and IsValid(mark(c,ply.id)) and f.Total==1 and not c.Selected)
local selfPanel=mark(c,ply.id);local selfAvatar=selfPanel.Avatar;assert(selfAvatar.steam==ply.id);local ownBinds=AvatarCounts();c.cursorX,c.cursorY=c.w*.38,c.h*.50;c:DoClick()
assert(#sends==1 and mark(c,ply.id)==selfPanel and selfPanel.Avatar==selfAvatar and AvatarCounts()==ownBinds and active_stamps(f)==2)
d.cursorX,d.cursorY=d.w*.8,d.h*.4;d:DoClick()
assert(#sends==1 and not IsValid(mark(c,ply.id)) and not IsValid(selfAvatar) and IsValid(mark(d,ply.id)) and f.Total==1)
step(.25);assert(#sends==2 and sends[2].index==2 and math.abs(sends[2].x-.8)<.001)
vote.OwnChoice=2;vote.OwnX=.8;vote.OwnY=.4;vote.Options[2].Votes=1
vote.Options[2].Stamps={{SteamID64=ply.id,Name="Люмен",Team="humans",X=.8,Y=.4}}
step(.12);assert(f.Total==2 and d.Selected and active_stamps(f)==2 and mark(c,other.id)==originalOther)
local oldTeamCalls=teamCalls;for i=1,300 do render_frame(f) end;assert(teamCalls==oldTeamCalls,"selected card Paint does not query player's current role")
local own=mark(d,ply.id);assert(IsValid(own))
d.cursorX,d.cursorY=d.w*.01,d.h*.99;d:DoClick()
local x,y=own:GetPos();assert(x>=0 and y>=88*f.S-1 and x+own.w<=d.w+1 and y+own.h<=d.h-50*f.S+1)
assert(mark(d,ply.id)==own and f.Total==2)
step(.25);step(1.1);x,y=own:GetPos();assert(x>0 and y<d.h-own.h,"unaccepted optimistic marker must revert")
vote.AllVoted=true;vote.EndsAt=now+5;vote.Eligible=2;state.EndsAt=vote.EndsAt
step(.12);render_frame(f);assert(has("Все проголосовали · смена карты через 5 с"))
local deadline=vote.EndsAt;c.cursorX,c.cursorY=c.w*.66,c.h*.5;c:DoClick();assert(vote.EndsAt==deadline and f.Total==2)
local beforeResize=AvatarCounts()
screenW,screenH=2560,1080;step(.12);assert(f.w==2560 and f.h==1080 and #f.Cards==2)
assert(mark(c,other.id).Avatar==otherAvatar and AvatarCounts()==beforeResize)

render_frame(f);assert(has("Выберите карту"))
HVM.Scoreboard.Frame={valid=true};step(.12);assert(not f.visible and not f.mouse)
HVM.Scoreboard.Frame=nil;step(.12);assert(f.visible and not f.keyboard)
samPanel:SetVisible(true);step(.12);assert(not f.visible and not f.mouse);local before=#sends;c:DoClick();assert(#sends==before)
samPanel:SetVisible(false);step(.12);assert(f.visible and not f.keyboard and HVM.RoundUI.VoteFrame==f)
step(5.2);assert(not IsValid(f) and not HVM.RoundUI.VoteFrame and not IsValid(otherAvatar))
state.Phase="active";step(.12);assert(not HVM.RoundUI.VoteFrame)
-- No modal shown for staff and never for current-map or missing snapshots.
state.Phase="mapvote";vote.EndsAt=now+10;vote.Options[1].Map="current_map"
step(.12);assert(not HVM.RoundUI.VoteFrame)
vote.Options[1].Map="gm_a";suspended=true;step(.12);assert(not HVM.RoundUI.VoteFrame)
""")
print("Round native overlays mock: real timer/score pulse, results reveal/skip, spectator/staff, resize, one spatial optimistic marker, authoritative counts/deadline, vote throttle, expiry and focus cleanup passed.")