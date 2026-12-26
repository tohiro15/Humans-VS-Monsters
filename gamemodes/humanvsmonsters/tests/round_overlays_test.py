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
        Team=function(self)return self.team end,Alive=function(self)return self.alive end,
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
HVM.UI.PlayerModel=function(p)return "models/player/sample.mdl" end
HVM.UI.ArtUV=function()return 0,0,1,1 end
HVM.Classes.GetPortrait=function()return {Art="faction_humans"} end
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
function Material(path) return {IsError=function()return path:find("maps/thumb")~=nil end,Width=function()return 64 end,Height=function()return 64 end} end
local methods={}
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
    if not p.valid or not p.visible then return end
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
function render(p) labels={};rects={};paint(p)end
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
result={Round=3,EndsAt=state.EndsAt,Winner="humans",HumanScore=1,MonsterScore=0,Personal={
    Survival=240,Points=125,Kills=2,Damage=77,Healing=35,Revives=4,Repairs=8,Deaths=1},
    MVP={Name="Люмен",Team="humans",SteamID64=ply.id,Points=125,Survival=240,Kills=2},
    Top={{Name="Люмен",Team="humans",SteamID64=ply.id,Points=125,Survival=240,Kills=2},
    {Name="Разлом",Team="monsters",SteamID64=other.id,Points=110,Survival=220,Kills=3}},
    -- Exact minimal V2 wire award shape: no Points, Kills or Survival.
    Awards={{Kind="survival",Name="Люмен",Team="humans",SteamID64=ply.id,Value=240},
        {Kind="damage",Name="Разлом",Team="monsters",SteamID64=other.id,Value=77}}}
ply.alive=false -- participant may be already in spectator mode
step(.11);local f=HVM.RoundUI.ResultFrame
assert(IsValid(f) and f.visible and f.mouse and not f.keyboard)
render(f);assert(has("Победа людей"),"winner title immediately visible, no blank fade")
local made=created;step(.11);assert(HVM.RoundUI.ResultFrame==f and created==made)
step(.5);render(f);assert(has("Победа людей") and not has("ТВОИ РЕЗУЛЬТАТЫ"))
step(1.3);render(f);assert(has("ТВОИ РЕЗУЛЬТАТЫ"))
f.SkipButton:DoClick();render(f);assert(has("ТВОИ РЕЗУЛЬТАТЫ") and has("125") and has("04:00") and has("ИГРОК РАУНДА") and has("Лидеры команд") and has("Это ты!") and has("Люмен (ты)"))
assert(has("Номинации раунда") and has("Стойкий выживший") and has("77 HP"))
assert(label("СЛЕДУЮЩИЙ ЭТАП").x>f.Left+f.ContentW*.5 and f.ClassButton.x==f.Left, "timer right, action left")
local human,monster=label("01"),label("00");assert(human.font==HVM.RoundUI.Font("Heading") and monster.font==HVM.RoundUI.Font("Heading") and human.c.b>human.c.r and monster.c.r>monster.c.b and human.y<f.PersonalY and monster.y<f.PersonalY)
assert(#sends==0 and state.Phase=="finished","skip must be purely visual")
result.Personal=nil;step(.12);render(f);assert(has("Личные данные раунда недоступны."))
result.Personal={Survival=240,Points=125,Kills=2,Damage=77};step(.12);render(f)
assert(has("Номинации раунда"))
result.MatchFinal=true;result.HumanScore=1;result.MonsterScore=2
step(.12);render(f)
assert(has("МАТЧ · ЗАВЕРШЁН") and has("Монстры победили в матче") and has("ИТОГОВЫЙ СЧЁТ") and has("Последний раунд: Победа людей") and has("01") and has("02"))
assert(not f.ClassButton.visible and f.SideButton==nil)
assert(has("ГОЛОСОВАНИЕ ЗА КАРТУ") and has("Начнётся через"))
result.MatchFinal=false;step(.12)
screenW,screenH=960,540;step(.12);assert(f.w==960 and f.h==540 and f.SkipVisual and HVM.RoundUI.ResultFrame==f)
HVM.Chat.IsOpen=true;step(.12);assert(f.visible==false and f.mouse==false)
HVM.Chat.IsOpen=false;step(.12);assert(f.visible==true and f.mouse==true and f.keyboard==false)
samPanel=vgui.Create("SAM.Frame");sam={menu={get=function()return samPanel end}};step(.12);assert(not f.visible and not f.mouse);drawhud();assert(#labels==0)
samPanel:SetVisible(false);step(.12);assert(f.visible and not f.keyboard and HVM.RoundUI.ResultFrame==f)
administrative=true;step(.12);assert(not IsValid(f) and not HVM.RoundUI.ResultFrame)
administrative=false;step(.12);f=HVM.RoundUI.ResultFrame;assert(IsValid(f))
state.Phase="mapvote";state.EndsAt=now+30
step(.12);assert(not IsValid(f) and not HVM.RoundUI.ResultFrame)
vote={VoteID=42,EndsAt=state.EndsAt,AllVoted=false,Eligible=3,OwnChoice=0,
    Options={{Map="gm_a",Title="Карта A",Votes=1,Stamps={{SteamID64=other.id,Name="Разлом",Team="monsters",X=.31,Y=.45}}},
    {Map="gm_b",Title="Карта B",Votes=0,Stamps={}}}}
step(.12);f=HVM.RoundUI.VoteFrame
assert(IsValid(f) and f.visible and not f.keyboard and f.Total==1 and #f.Cards==2)
local c,d=f.Cards[1],f.Cards[2]
render(f);assert(has("Выберите карту") and has("Карта A") and has("Карта B"))
local measured=fitCalls;for i=1,300 do render(f) end;assert(fitCalls==measured,"stable vote Paint must not measure text")
local originalOther=mark(c,other.id);assert(IsValid(originalOther))
c.cursorX,c.cursorY=c.w*.25,c.h*.65;c:DoClick()
assert(#sends==1 and sends[1].index==1 and math.abs(sends[1].x-.25)<.001 and math.abs(sends[1].y-.65)<.001)
assert(active_stamps(f)==2 and IsValid(mark(c,ply.id)) and f.Total==1 and not c.Selected)
local selfPanel=mark(c,ply.id);c.cursorX,c.cursorY=c.w*.38,c.h*.50;c:DoClick()
assert(#sends==1 and mark(c,ply.id)==selfPanel and active_stamps(f)==2)
d.cursorX,d.cursorY=d.w*.8,d.h*.4;d:DoClick()
assert(#sends==1 and not IsValid(mark(c,ply.id)) and IsValid(mark(d,ply.id)) and f.Total==1)
step(.25);assert(#sends==2 and sends[2].index==2 and math.abs(sends[2].x-.8)<.001)
vote.OwnChoice=2;vote.OwnX=.8;vote.OwnY=.4;vote.Options[2].Votes=1
vote.Options[2].Stamps={{SteamID64=ply.id,Name="Люмен",Team="humans",X=.8,Y=.4}}
step(.12);assert(f.Total==2 and d.Selected and active_stamps(f)==2 and mark(c,other.id)==originalOther)
local own=mark(d,ply.id);assert(IsValid(own))
d.cursorX,d.cursorY=d.w*.01,d.h*.99;d:DoClick()
local x,y=own:GetPos();assert(x>=0 and y>=88*f.S-1 and x+own.w<=d.w+1 and y+own.h<=d.h-50*f.S+1)
assert(mark(d,ply.id)==own and f.Total==2)
step(.25);step(1.1);x,y=own:GetPos();assert(x>0 and y<d.h-own.h,"unaccepted optimistic marker must revert")
vote.AllVoted=true;vote.EndsAt=now+5;vote.Eligible=2;state.EndsAt=vote.EndsAt
step(.12);render(f);assert(has("Все проголосовали · смена карты через 5 с"))
local deadline=vote.EndsAt;c.cursorX,c.cursorY=c.w*.66,c.h*.5;c:DoClick();assert(vote.EndsAt==deadline and f.Total==2)
screenW,screenH=2560,1080;step(.12);assert(f.w==2560 and f.h==1080 and #f.Cards==2)
render(f);assert(has("Выберите карту"))
HVM.Scoreboard.Frame={valid=true};step(.12);assert(not f.visible and not f.mouse)
HVM.Scoreboard.Frame=nil;step(.12);assert(f.visible and not f.keyboard)
samPanel:SetVisible(true);step(.12);assert(not f.visible and not f.mouse);local before=#sends;c:DoClick();assert(#sends==before)
samPanel:SetVisible(false);step(.12);assert(f.visible and not f.keyboard and HVM.RoundUI.VoteFrame==f)
step(5.2);assert(not IsValid(f) and not HVM.RoundUI.VoteFrame)
state.Phase="active";step(.12);assert(not HVM.RoundUI.VoteFrame)
-- No modal shown for staff and never for current-map or missing snapshots.
state.Phase="mapvote";vote.EndsAt=now+10;vote.Options[1].Map="current_map"
step(.12);assert(not HVM.RoundUI.VoteFrame)
vote.Options[1].Map="gm_a";suspended=true;step(.12);assert(not HVM.RoundUI.VoteFrame)
""")
print("Round native overlays mock: real timer/score pulse, results reveal/skip, spectator/staff, resize, one spatial optimistic marker, authoritative counts/deadline, vote throttle, expiry and focus cleanup passed.")