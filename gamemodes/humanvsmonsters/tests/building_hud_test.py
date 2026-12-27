"""Construction HUD snapshot/delta, layout and steady-state render checks."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

lua=LuaRuntime()
lua.execute(r"""
function noop()end
function Color(r,g,b,a)return {r=r,g=g,b=b,a=a}end
function math.Clamp(x,a,b)return math.max(a,math.min(b,x))end
function IsValid(v)return type(v)=='table' and not v.invalid end
w,h,t=2560,1080,100
function ScrW()return w end function ScrH()return h end
function RealTime()return t end function CurTime()return t end
TEXT_ALIGN_LEFT=0 TEXT_ALIGN_RIGHT=2 TEXT_ALIGN_TOP=3 TEXT_ALIGN_CENTER=1 MASK_SHOT=1
hooks={};hook={Add=function(_,id,f)hooks[id]=f end}
receivers={};queue={};pos=1
function pop()local v=queue[pos];pos=pos+1;return v end
net={Receive=function(n,f)receivers[n]=f end,ReadBool=pop,ReadUInt=pop,ReadEntity=pop,
 ReadString=pop,ReadFloat=pop,Start=noop,SendToServer=noop}
function receive(q)queue=q;pos=1;receivers['HVM.BuildingSlots']();assert(pos==#q+1)end
p={flags={},builder=true,alive=true}
function p:Alive()return self.alive end function p:Team()return 1 end
function p:GetNW2Bool(k,d)return self.flags[k] or d end
function p:GetEyeTrace()return {Entity=target} end function p:GetActiveWeapon()return weapon end function LocalPlayer()return p end
gui={IsGameUIVisible=function()return gameui end}
function GetConVar()return {GetBool=function()return not hidden end}end
local tint=Color(80,140,200,255)
fit,measures=0,0
HVM={Config={Building={Enabled=true,MaxProps=10},UI={}},
 UI={Theme={Muted=tint,Text=tint,Danger=tint},Accent=function()return tint end,
 FitText=function(v,_,width)fit=fit+1;return v end,HumanRevealVisible=function()return revealing end},
 Classes={ForPlayer=function()return {CanBuild=p.builder}end},Monsters={GetBody=function()return nil end},
 RoundUI={IsOverlayActive=function()return overlay end}}
surface={SetFont=noop,GetTextSize=function(v)measures=measures+1;return #v*7,13 end,
 SetDrawColor=function(a,b,c,d)lastAlpha=d end,DrawRect=function()if lastAlpha then pulses=pulses+1 end end}
texts,boxes,pulses={},{},0
draw={SimpleText=function(v,f,x,y,c,a,b)
 assert(x>=0 and x<=w and y>=0 and y<=h)
 texts[v]=true
end,RoundedBox=function(rad,x,y,bw,bh,c)
 assert(x>=0 and y>=0 and x+bw<=w+.01 and y+bh<=h+.01 and bw>=0 and bh>=0)
 boxes[#boxes+1]={w=bw,h=bh}
end}
halo={Add=function(ents)haloCount=#ents end}
function paint()texts={};boxes={};pulses=0;hooks['HVM.Building.HUD']()end
function initial()
 local q={true,10}
 for i=1,10 do q[#q+1]=i;q[#q+1]=0 end
 receive(q)
end
""")
root=Path(__file__).resolve().parents[1]/"gamemode"
lua.execute((root/"building/cl_props.lua").read_text("utf-8-sig"))
lua.execute(r"""
initial()
paint();assert(texts['0 / 10'] and texts['ПОСТРОЙКИ'] and not texts['01'] and not texts['10'] and pulses==0)
assert(boxes[1].w<=210 and boxes[1].h<=55 and #boxes==11,"one compact header + ten microcells")
local oldFit,oldMeasures=fit,measures
for i=1,120 do paint()end
assert(fit==oldFit and measures==oldMeasures)
ent={hp=50,maximum=100,locked=true}
function ent:GetNW2Int(key,default)return key=='HVM.PropHP' and self.hp or key=='HVM.PropMaxHP' and self.maximum or default end
function ent:GetNW2Bool(key,default)return key=='HVM.PropRemovalLocked' and self.locked or default end
receive({false,1,1,1,ent,'models/props/foo_bar.mdl',50,100,t+1})
paint();assert(texts['1 / 10'] and not texts['foo bar'] and not texts['50 / 100 HP'] and pulses==1)
-- Exact HP and removal rule still appear for the real aimed-at prop, even
-- without the tools or expanded slot list. Health fill is kept in its cell.
target=ent;paint();assert(texts['50 / 100 HP'] and texts['Повреждена · удалить нельзя'] and boxes[1].h<=55)
local healthCell=boxes[3];assert(healthCell.w>0 and healthCell.w<boxes[2].w)
ent.hp=80;ent.locked=false;paint();assert(texts['80 / 100 HP'] and not texts['Повреждена · удалить нельзя'])
target=nil;t=t+.1
paint();assert(texts['1 / 10'] and pulses==1)
receive({false,1,1,2,t+3})
paint();assert(texts['1 / 10'] and not texts['Свободно: 9 · Возврат: 3 с'] and boxes[1].h<=55 and pulses==1)
weapon={GetClass=function()return 'gmod_tool'end};paint();assert(texts['Свободно: 9 · Возврат: 3 с'] and boxes[1].h<=80)
oldFit,oldMeasures=fit,measures;for i=1,120 do paint()end;assert(fit==oldFit and measures==oldMeasures)
t=t+.5;paint();assert(pulses==0);t=t+.6;paint();assert(texts['Свободно: 9 · Возврат: 2 с'])
weapon=nil;paint();assert(boxes[1].h<=55 and not texts['Свободно: 9 · Возврат: 2 с'])
receive({false,1,1,0});paint();assert(texts['0 / 10'] and pulses==1)
t=t+1;initial();paint();assert(pulses==0)
receive({false,1,10,1,ent,'models/long_name.mdl',65535,65535,t+1})
ent.hp=65535;ent.maximum=65535;target=ent;paint();assert(texts['65535 / 65535 HP']);hooks['HVM.Building.DamageHighlight']();assert(haloCount==1)
for _,size in ipairs({{2048,864},{960,540},{2560,1080}})do
 w,h=size[1],size[2];paint();assert(texts['1 / 10'] and boxes[1].w<=210 and boxes[1].h<=55)
 local before=fit;paint();assert(fit==before)
end
-- No duplicated scan or lost HP when a different role aims at the same prop.
p.builder=false;paint();assert(texts['65535 / 65535 HP'] and not texts['ПОСТРОЙКИ']);p.builder=true;target=nil
p.flags['HVM.Round.Downed']=true;paint();assert(not next(texts));p.flags={}
p.flags['HVM.Round.Reviving']=true;paint();assert(not next(texts));p.flags={}
revealing=true;paint();assert(not next(texts));revealing=false
overlay=true;paint();assert(not next(texts));overlay=false
hidden=true;paint();assert(not next(texts));hidden=false
HVM.Config.UI.ReducedMotion=true
receive({false,1,10,0});paint();assert(pulses==0 and texts['0 / 10'])
HVM.Config.Building.MaxProps=63;paint();assert(texts['0 / 63'] and #boxes==64 and boxes[1].w<=210 and boxes[1].h<140)
print('PASS: compact 10-cell geometry 210×55, 63-slot fallback, active tool recovery, exact aimed HP/lock, cached paints, halo and overlay gates')
""")
