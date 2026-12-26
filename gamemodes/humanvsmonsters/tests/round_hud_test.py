"""Mock the client-only round HUD; run with Python 3 and lupa (Lua 5.1)."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute("""
CLIENT=true
HVM={Config={Rounds={Enabled=false, Preview=true, PreviewState={
    Phase="active", Remaining=278, HumanScore=2, MonsterScore=1
}}}}
localPlayer={valid=true, Alive=function(self) return self.alive end, alive=true}
function LocalPlayer() return localPlayer end
function IsValid(v) return type(v)=="table" and v.valid==true end
function istable(v) return type(v)=="table" end
function Color(r,g,b,a) return {r=r,g=g,b=b,a=a or 255} end
function math.Clamp(x,min,max) return math.max(min,math.min(max,x)) end
gui={IsGameUIVisible=function() return menuOpen end}
screenW=2560 screenH=1080 frame=1 menuOpen=false
function ScrW() return screenW end
function ScrH() return screenH end
function FrameNumber() return frame end
TEXT_ALIGN_CENTER=1
hooks={} labels={} lines={} fontCount=0;fonts={};measureCount=0;local selectedFont
hook={Add=function(event,id,fn) hooks[event]=fn end}
surface={
    CreateFont=function(name,spec) fontCount=fontCount+1;fonts[name]=spec end,
    SetFont=function(name)selectedFont=name end,
    GetTextSize=function(value)measureCount=measureCount+1;local chars=0;for i=1,#value do local b=value:byte(i);if b<128 or b>=192 then chars=chars+1 end end;return chars*(fonts[selectedFont] and fonts[selectedFont].size or 13)*.62 end,
    SetDrawColor=function(...) end,
    DrawRect=function(...) lines[#lines+1]={...} end
}
draw={SimpleTextOutlined=function(value,font,x,y,tint,...)
    labels[#labels+1]={value=value,font=font,x=x,y=y,tint=tint}
end}
function clear()
    labels={} lines={} frame=frame+1
end
function paint_expected(count)
    clear()
    hooks.HUDPaint()
    assert(#labels==count and #lines==(count==0 and 0 or 2))
    hooks.PostDrawHUD()
    assert(#labels==count and #lines==(count==0 and 0 or 2), "double paint")
end
""")
lua.execute((ROOT / "ui" / "cl_round_hud.lua").read_text("utf-8-sig"))
lua.execute("""
assert(fontCount==4 and fonts["HVM.RoundHUD.Phase"].font=="Russo One" and fonts["HVM.RoundHUD.PhaseCompact"].font=="Russo One")
assert(HVM.RoundHUD.GetBottomY()>90)
paint_expected(6)
assert(labels[1].value=="02" and labels[3].value=="04:38" and labels[5].value=="01")
assert(labels[4].value=="Охота · ТЕСТ")
assert(labels[3].x==1280 and lines[1][1]==1199 and lines[2][1]==1361)
assert(lines[1][3]==1 and lines[1][4]==35, "panel/background instead of thin separators")
assert(fontCount==4)
clear()
hooks.PostDrawHUD()
assert(#labels==6 and #lines==2, "fallback must paint when regular hook did not run")
hooks.PostDrawHUD()
assert(#labels==6 and #lines==2)
screenW=1920
paint_expected(6)
assert(labels[3].x==960 and labels[1].x==815 and fontCount==4)
screenW=1280 screenH=720
hooks.OnScreenSizeChanged()
paint_expected(6)
assert(labels[3].x==640 and fontCount==8)
assert(lines[1][3]==1 and lines[1][4]<35)
paint_expected(6)
assert(fontCount==8)
HVM.TeamPicker={IsOpen=true}
paint_expected(0)
HVM.TeamPicker.IsOpen=false
HVM.Scoreboard={Frame={valid=true}}
paint_expected(0)
HVM.Scoreboard.Frame=nil
localPlayer.alive=false
paint_expected(0)
localPlayer.alive=true
menuOpen=true
paint_expected(0)
menuOpen=false
HVM.Config.Rounds.Preview=false
paint_expected(0)
HVM.Config.Rounds.Enabled=true
paint_expected(0)
HVM.Round={
    GetState=function() return {Phase="active", HumanScore=7, MonsterScore=123} end,
    GetRemaining=function(state) assert(state and state.HumanScore==7);return 18.4 end
}
HVM.Config.Rounds.Preview=true
paint_expected(6)
assert(labels[1].value=="07" and labels[3].value=="00:18" and labels[5].value=="123")
assert(labels[4].value=="Охота" and labels[3].tint.r==255 and labels[3].tint.g==208)
HVM.Round.GetState=function() return {Phase="finished", HumanScore=-1, MonsterScore=0/0} end
HVM.Round.GetRemaining=function() return math.huge end
paint_expected(6)
assert(labels[1].value=="00" and labels[3].value=="00:00" and labels[5].value=="00")
assert(labels[4].value=="Итоги")
-- Duty is a viewer of the same authoritative round, not a participant.
HVM.AdminDuty={IsAdministrative=function()return true end,IsSuspended=function()return false end}
HVM.Round.GetState=function() return {Phase="active",Round=3,HumanScore=7,MonsterScore=5} end
HVM.Round.GetRemaining=function() return 75 end
paint_expected(7)
assert(labels[3].value=="РАУНД 3" and labels[4].value=="01:15" and labels[5].value=="Охота")
HVM.Constants={Team={HUMANS=1,MONSTERS=2}};localPlayer.Team=function() return 1 end
HVM.AdminDuty.IsAdministrative=function()return false end
HVM.Round.GetState=function() return {Phase="preparation",PrepStage="selection",Round=3,HumanScore=7,MonsterScore=5} end
paint_expected(8)
assert(labels[5].value=="Выбор монстров" and labels[6].value=="Тренировочные постройки исчезнут перед форой")
local stageLabels={setup="Подготовка",reveal="Распределение",grace="Фора",release="Выход монстров"}
for stage,label in pairs(stageLabels) do
 HVM.Round.GetState=function()return {Phase="preparation",PrepStage=stage,Round=3,HumanScore=7,MonsterScore=5} end
 paint_expected(7);assert(labels[5].value==label)
 local old=measureCount;paint_expected(7);assert(measureCount==old,"phase text size must be cached")
end
screenW,screenH=960,540;hooks.OnScreenSizeChanged()
for stage,label in pairs(stageLabels) do
 HVM.Round.GetState=function()return {Phase="preparation",PrepStage=stage,Round=3,HumanScore=7,MonsterScore=5} end
 paint_expected(7);assert(labels[5].value==label);surface.SetFont(labels[5].font);assert(surface.GetTextSize(label)<=150*.60)
end
HVM.Config.Rounds.Enabled=false;HVM.Config.Rounds.Preview=false
assert(HVM.RoundHUD.GetBottomY()==nil)
paint_expected(0)
HVM.Config.Rounds.Preview=true;HVM.Config.Rounds.PreviewState.Round=1
paint_expected(7)
assert(labels[3].value=="РАУНД 1" and labels[5].value=="Охота · ТЕСТ")
HVM.AdminDuty.IsSuspended=function()return true end
paint_expected(0)
""")
print("Round HUD mock: preview, authoritative state, disabled, layouts, visibility and single paint passed.")
