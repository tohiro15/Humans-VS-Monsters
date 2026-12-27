"""Status meters: real HUD drawing and bar motion, native API fixture."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

GM=Path(__file__).resolve().parents[1]/"gamemode"
r=LuaRuntime(unpack_returned_tuples=True)
r.execute(r"""
CLIENT=true
now=0;sw=1920;sh=1080;colors=0
function RealTime()return now end
function ScrW()return sw end
function ScrH()return sh end
function math.Clamp(x,a,b)return math.max(a,math.min(b,x))end
function math.Round(x)return math.floor(x+.5)end
function Lerp(t,a,b)return a+(b-a)*t end
function Color(r,g,b,a)colors=colors+1;return {r=r,g=g,b=b,a=a or 255}end
function IsValid(x)return type(x)=='table' and not x.invalid end
TEXT_ALIGN_LEFT=0;TEXT_ALIGN_CENTER=1;TEXT_ALIGN_RIGHT=2
local p={armor=0,hp=100}
function p:Armor()return self.armor end
function p:Health()return self.hp end
function p:GetMaxHealth()return 100 end
function p:Alive()return not self.dead end
function p:GetNW2Int(k,d)return self[k] or d end
ply=p
function LocalPlayer()return p end
HVM={Client={},Config={UI={}},Monsters={GetBody=function()return body end},Classes={ForPlayer=function()return class end}}
hooks={};hook={Add=function(_,id,f)hooks[id]=f end}
surface={CreateFont=function()end,SetDrawColor=function(r,g,b,a)lastR,lastG,lastB,lastA=r,g,b,a end}
local seen={}
function surface.DrawPoly(points)
    seen[points]=true
    assert(#points==6)
    polys[#polys+1]={x=points[1].x,width=points[4].x-points[1].x,alpha=lastA,r=lastR}
end
function distinct()local n=0;for _ in pairs(seen)do n=n+1 end;return n end
draw={NoTexture=function()end}
function draw.SimpleTextOutlined(label,font,x,y,tint)
    if font=="HVM.StatusHUD.Label" then
        texts[#texts+1]={label=label,x=x,alpha=tint.a}
    end
end
function step(dt)
    now=now+(dt or .04);polys,texts={},{}
    hooks["HVM.StatusHUD.Paint"]()
end
""")
r.globals().HVM.Config.UI.StatusHUD=r.execute((GM/"config/ui/status_hud.lua").read_text("utf-8-sig"))
r.execute((GM/"ui/cl_bar_motion.lua").read_text("utf-8-sig"))
r.execute((GM/"ui/cl_status_hud.lua").read_text("utf-8-sig"))
r.execute(r"""
step()
local center=850
assert(#texts==1 and math.abs(polys[1].x-center)<=1 and polys[1].width==220)
local colorCount=colors
ply.armor=80;step()
assert(#texts==1 and polys[1].x==center) -- never jump on the detection frame
step()
assert(#texts==2 and polys[1].x>center and polys[3].x<center)
assert(texts[1].alpha>0 and texts[1].alpha<240)
local previous=center
for i=1,10 do
    step()
    local x=polys[#polys-1].x
    assert(x<=previous and x>=730);previous=x
end
assert(polys[1].x==970 and polys[#polys-1].x==730 and texts[1].alpha==240)
-- Reversal while the tray is still moving. Damage shake is independent,
-- so check the unchanged health meter rather than armor's shake.
ply.armor=0;step()
assert(polys[#polys-1].x==730)
step(.08);local closing=polys[#polys-1].x
assert(closing>730 and closing<center)
ply.armor=40;step(.02)
local reversed=polys[#polys-1].x
assert(reversed>=closing and reversed-closing<25)
step(.04)
assert(polys[#polys-1].x<reversed)
ply.armor=0;step()
for i=1,10 do step() end
assert(#texts==1 and polys[1].x==center)
assert(colors==colorCount and distinct()==2,"HUD should not allocate colors or geometry per paint")
-- A hidden HUD or new possession source starts from its true current armor.
HVM.RoundUI={IsOverlayActive=function()return true end};step()
assert(#texts==0)
HVM.RoundUI=nil;ply.armor=50;step()
assert(#texts==2 and polys[1].x==970 and polys[#polys-1].x==730)
body={Health=function()return 120 end,GetMaxHealth=function()return 120 end}
step()
assert(#texts==1 and polys[1].x==center)
ply["HVM.BodyArmor"]=30;step();for i=1,10 do step() end
assert(#texts==2)
sw=2560;step();assert(polys[1].x==1290)
""")
print("PASS: centered health; reversible, smoothly faded armor tray; body/overlay reset; bounded cached geometry")
