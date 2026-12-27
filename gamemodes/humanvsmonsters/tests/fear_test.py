"""Server-local threat routing and client heartbeat/vignette API fixtures."""
from pathlib import Path
from lupa.lua51 import LuaRuntime
import wave
import hashlib
import struct
import zlib

ROOT=Path(__file__).resolve().parents[1]
GM=ROOT/"gamemode"
CONTENT=ROOT/"content"
for filename,seconds in [("heartbeat_single.wav",0.764),("ui/onboarding_whoosh.wav",0.320),
                         ("ui/kenney_hover.wav",0.018866),("ui/tactile_click.wav",0.090),
                         ("ui/bubble_send.wav",0.160),("ui/typing_tick.wav",0.100),
                         ("ui/announcement_chime.wav",0.420),("ui/message_knock.wav",0.170),
                         ("ui/weapon_scroll.wav",0.018866),("ui/weapon_select.wav",0.160),("ui/weapon_deny.wav",0.220),
                         ("ui/message_pop.wav",0.220),("ui/weapon_reject.wav",0.104),
                         ("ui/chat_receive_pop.wav",0.111814),("ui/chat_send_pop.wav",0.117800)]:
    with wave.open(str(CONTENT/"sound/hvm"/filename),"rb") as wav:
        assert wav.getnchannels()==1 and wav.getsampwidth()==2 and wav.getframerate()==44100
        assert abs(wav.getnframes()/wav.getframerate()-seconds)<0.002
    assert (CONTENT/"sound/hvm"/filename).stat().st_size>44
# Verify the published credit hashes against the actual downloaded/converted files.
credits=(CONTENT/"licenses/ui-sfx.txt").read_text("utf-8-sig")
for filename in ("kenney_hover.wav","tactile_click.wav","typing_tick.wav","bubble_send.wav","announcement_chime.wav","message_knock.wav","weapon_scroll.wav","weapon_select.wav","weapon_deny.wav","message_pop.wav","weapon_reject.wav","chat_receive_pop.wav","chat_send_pop.wav"):
    data=(CONTENT/"sound/hvm/ui"/filename).read_bytes()
    line=next(line for line in credits.splitlines() if line.startswith(filename+" "))
    assert hashlib.sha256(data).hexdigest()==line.split(" | ")[-1]
for filename,sha in [
    ("resource/fonts/Oswald-SemiBold.ttf","242aff7abe692ac637ec2fde70efe395f2a07c5b990f47741730f9230087ad02"),
    ("resource/fonts/Roboto-Medium.ttf","2879a5ecb7fbfa13a7fc3e2cdd7fecbf73aa45e91b541dfdfa2c442eed0aac21"),
    ("licenses/Oswald-OFL.txt","fac1ddc0a0264245b37fe869ffcd92befc93129633525c545dab06ae8e22aa99"),
    ("licenses/Roboto-Apache.txt","c71d239df91726fc519c6eb72d318ec65820627232b2f796219e87dcf35d0ab4")]:
    assert hashlib.sha256((CONTENT/filename).read_bytes()).hexdigest()==sha
png=(CONTENT/"materials/hvm/ui/fear_vignette_round.png").read_bytes()
assert png.startswith(b"\x89PNG\r\n\x1a\n")
p=8
parts=[]
while p<len(png):
    n=struct.unpack_from(">I",png,p)[0]
    kind=png[p+4:p+8];payload=png[p+8:p+8+n];p+=12+n
    if kind==b"IHDR":
        w,h,depth,color,*_=struct.unpack(">IIBBBBB",payload)
        assert w==h==512 and depth==8 and color==6
    elif kind==b"IDAT": parts.append(payload)
raw=zlib.decompress(b"".join(parts))
def a(x,y): return raw[y*(1+w*4)+1+x*4+3]
assert a(0,0)==255 and a(256,256)==0 and a(0,256)>190
assert abs(a(0,256)-a(75,75))<=4 # equal ellipse radii, not square coverage
assert all(a(x,256)>=a(x+1,256) and a(x,256)-a(x+1,256)<=3 for x in range(255))
assert (CONTENT/"licenses/heartbeat-cc0.txt").is_file() and (CONTENT/"licenses/ui-sfx.txt").is_file()
print("PASS: verified WAV assets, public-domain source credit, RGBA vignette clear center")

server=LuaRuntime(unpack_returned_tuples=True)
server.execute(r'''
now=0
function CurTime() return now end
function IsValid(x) return type(x)=='table' and not x.invalid end
function math.Clamp(x,a,b) return math.max(a,math.min(b,x)) end
MASK_SOLID=123
local V={}
function V:DistToSqr(p) return (self.x-p.x)^2+(self.y-p.y)^2+(self.z-p.z)^2 end
function pos(x,y,z,owner) return setmetatable({x=x,y=y or 0,z=z or 0,owner=owner},{__index=V}) end
local E={}
function E:Alive() return not self.dead end
function E:Team() return self.side end
function E:IsBot() return self.bot==true end
function E:IsMarkedForDeletion() return self.deleting==true end
function E:GetPos() return self.position end
function E:EyePos() return pos(self.position.x,0,64,self) end
function E:WorldSpaceCenter() return pos(self.position.x,0,32,self) end
function entity(name,team,x,backend,bot)
 local e={name=name,side=team,position=pos(x),class={Backend=backend},bot=bot}
 return setmetatable(e,{__index=E})
end
human=entity('human',1,0,'player')
far=entity('far',1,10000,'player')
bot=entity('bot human',1,0,'player',true)
dead=entity('dead',1,0,'player');dead.dead=true
monster=entity('proxy',2,10000,'drgbase',true)
body=entity('real body',2,100,'drgbase')
monster.HVM_BodySession={linked=true,body=body}
other=entity('player-backed monster',2,500,'player',true);other.dead=true
players={human,far,bot,dead,monster,other}
rosterScans=0
player={GetAll=function() return players end,Iterator=function()rosterScans=rosterScans+1;return ipairs(players) end}
HVM={Config={},Constants={Team={HUMANS=1,MONSTERS=2}},Classes={ForPlayer=function(p) return p.class end}}
blocked={};traceCount=0
util={AddNetworkString=function(name) assert(name=='HVM.Fear.Intensity') end,
 TraceLine=function(data)
  assert(data.mask==MASK_SOLID and (data.start.owner==human or data.start.owner.perfHuman))
  local seen={};for _,e in ipairs(data.filter) do seen[e]=true end
  assert(seen[human] and seen[monster])
  if data.endpos.owner==body then assert(seen[body]) end
  traceCount=traceCount+1
  return {Hit=blocked[data.endpos.owner]==true,StartSolid=false}
 end}
timer={Create=function(name,interval,_,f) assert(name=='HVM.Fear.Update' and math.abs(interval-0.05)<0.001);update=f end}
hook={Add=function() end}
packets={}
net={Start=function(name) assert(name=='HVM.Fear.Intensity') end,
 WriteUInt=function(value,bits) assert(bits==8 and value>=0 and value<=255);amount=value end,
 Send=function(p) packets[#packets+1]={ply=p,amount=amount} end}
function tick(delta)
 delta=delta or 0.2
 local n=math.floor(delta/0.05+0.5)
 for i=1,n do now=now+delta/n;update() end
end
''')
server.globals().HVM.Config.Fear=server.execute((GM/"config/gameplay/fear.lua").read_text("utf-8-sig"))
# Exercise representative tuning independent of the user's live settings.
server.execute("HVM.Config.Fear.Range=880; HVM.Config.Fear.FullRange=140; HVM.Config.Fear.RespectWalls=true")
server.execute((GM/"players/sv_fear.lua").read_text("utf-8-sig"))
server.execute(r'''
tick();assert(#packets==1 and packets[1].ply==human and packets[1].amount==255 and traceCount==1)
tick();assert(#packets==1) -- no needless repeated positive net
tick(1);assert(#packets==2 and packets[2].ply==human and packets[2].amount==255)
blocked[body]=true;tick();assert(packets[#packets].amount==0)
local n=#packets;tick();assert(#packets==n)
monster.HVM_BodySession.linked=false;monster.position=pos(20);blocked[body]=false;tick()
assert(#packets==n) -- unfinished NPC body cannot become its proxy
monster.HVM_BodySession.linked=true;body.position=pos(600);tick()
assert(packets[#packets].amount>60 and packets[#packets].amount<100)
local mid=packets[#packets].amount
body.position=pos(750);tick();assert(packets[#packets].amount>0 and packets[#packets].amount<mid)
blocked[body]=true;tick();assert(packets[#packets].amount==0)
blocked[body]=false;body.position=pos(881);tick();assert(packets[#packets].amount==0)
other.dead=false;tick();assert(packets[#packets].amount>0)
blocked[other]=true;tick();assert(packets[#packets].amount==0)
HVM.Config.Fear.RespectWalls=false;tick();assert(packets[#packets].amount>0)
HVM.Config.Fear.RespectWalls=true;blocked[other]=false;body.position=pos(700);other.position=pos(300)
local traces=traceCount;tick();assert(traceCount==traces+1) -- farther monster is first in roster, closest traced once
blocked[other]=true;traces=traceCount;tick();assert(traceCount==traces+2 and packets[#packets].amount>0)
other.dead=true;body.position=pos(100);tick()
human.side=2;human.class.Backend='drgbase';tick();assert(packets[#packets].amount==0)
for _,p in ipairs(packets) do assert(p.ply==human) end
-- The complete 0.2s cycle still samples all 32 humans, but no subcycle
-- may trace them all together. Fresh phase-off state clears in 0.05s.
human.side=1;human.class.Backend='player'
local basePlayers=players
players={human,monster}
for i=1,31 do
 local p=entity('perf'..i,1,0,'player')
 p.perfHuman=true;players[#players+1]=p
end
body.position=pos(100);monster.HVM_BodySession.linked=true;blocked[body]=false
local total,peak=0,0
-- One warm cycle distributes newly joined players.
tick()
for i=1,4 do
 local before=traceCount
 now=now+0.05;update()
 local work=traceCount-before
 total=total+work;peak=math.max(peak,work)
end
assert(total==32 and peak<=9, "Fear must stagger the real LOS work without reducing sample frequency")
local phase=true
HVM.Round={IsDriving=function() return true end,IsHuntOpen=function()return phase end}
phase=false
local before=#packets;now=now+0.05;update()
assert(#packets-before==32)
for i=before+1,#packets do assert(packets[i].amount==0) end
local scans=rosterScans
tick()
assert(rosterScans==scans and #packets==before+32,"inactive phase must not scan or resend clears")
-- A second viewer in the same subcycle must not inherit the first
-- viewer’s in-range candidates, even when every earlier trace succeeded.
phase=true
local distant=players[8]
distant.position=pos(10000)
local oldPackets=#packets
local oldTraces=traceCount
tick()
assert(traceCount-oldTraces==31)
for i=oldPackets+1,#packets do assert(packets[i].ply~=distant) end
players=basePlayers; HVM.Round=nil
''')
print("PASS: near live real body, exact distance, walls, player-backed monsters, no proxy, targeted humans only")

client=LuaRuntime(unpack_returned_tuples=True)
client.execute(r'''
now=0
function RealTime() return now end
function FrameTime() return 0.1 end
frame=0;function FrameNumber() return frame end
function IsValid(x) return type(x)=='table' and not x.invalid end
function isstring(x) return type(x)=='string' end
function math.Clamp(x,a,b) return math.max(a,math.min(b,x)) end
function Lerp(t,a,b) return a+(b-a)*t end
function EyePos() return {} end
function ScrW() return 1024 end
function ScrH() return 768 end
p={side=1}
function p:Alive() return not self.dead end
function p:Team() return self.side end
function LocalPlayer() return p end
HVM={Config={},Constants={Team={HUMANS=1,MONSTERS=2}},TeamPicker={IsOpen=false}}
hooks={};hook={Add=function(_,id,f) hooks[id]=f end,Remove=function(_,id) hooks[id]=nil end}
commands={};concommand={Add=function(name,fn) commands[name]=fn end}
net={Receive=function(name,f) assert(name=='HVM.Fear.Intensity');receive=f end,ReadUInt=function(n) assert(n==8);return value end}
file={Exists=function(path,realm) return path=='sound/hvm/heartbeat_single.wav' and realm=='GAME' end}
materialError=false
function Material(path,flags) assert(path=='hvm/ui/fear_vignette_round.png');return {IsError=function()return materialError end} end
function GetConVar() return {GetBool=function() return true end} end
played,drawn={},{}
sound={Play=function(path,_,level,pitch,volume)
 assert(path=='hvm/heartbeat_single.wav' and level==0)
 played[#played+1]={when=now,pitch=pitch,volume=volume}
end}
draw={NoTexture=function() end}
nativePolys=0;textureDraws=0
surface={SetMaterial=function()end,SetDrawColor=function(r,g,b,a) opacity=a end,
 DrawTexturedRect=function(x,y,w,h) assert(x==0 and y==0 and w==1024 and h==768);drawn[#drawn+1]=opacity;textureDraws=textureDraws+1 end,
 DrawRect=function() error("square vignette strips are forbidden") end,
 DrawPoly=function(vertices)
  assert(#vertices==4)
  local area=0
  for i,v in ipairs(vertices) do
   local r=math.sqrt((v.x/512-1)^2+(v.y/384-1)^2)
   assert(r>=0.529) -- radial sectors never hit the clear central ellipse
   local q=vertices[i%4+1];area=area+v.x*q.y-q.x*v.y
  end
  assert(area>0) -- convex clockwise ring sector
  drawn[#drawn+1]=opacity;nativePolys=nativePolys+1
 end}
function packet(v) value=v;receive() end
function step(skipBackground)
 now=now+0.1;frame=frame+1
 hooks['HVM.Fear.Client']()
 if not skipBackground then
  HVM.Fear.DrawVignette() -- same functioning pass as health HUD
  local n=#drawn
  hooks['HVM.Fear.Vignette']();hooks['HVM.Fear.VignetteFallback']();assert(#drawn==n)
 else hooks['HVM.Fear.VignetteFallback']() end
end
''')
client.globals().HVM.Config.Fear=client.execute((GM/"config/gameplay/fear.lua").read_text("utf-8-sig"))
client.execute("HVM.Config.Fear.MaxVignetteAlpha=0.62; HVM.Config.Fear.HeartbeatMaxVolume=0.55")
client.execute((GM/"ui/cl_fear.lua").read_text("utf-8-sig"))
client.execute(r'''
step();assert(#played==0 and #drawn==0)
packet(96)
for i=1,22 do if i%7==0 then packet(96) end;step() end
assert(#played>=2 and #drawn>0)
local distant=played[#played];local farAlpha=drawn[#drawn]
packet(255)
for i=1,25 do if i%7==0 then packet(255) end;step() end
assert(played[#played].volume>distant.volume and played[#played].pitch>distant.pitch)
for i,beat in ipairs(played) do
 assert(beat.volume<=0.55 and beat.volume>=0.12 and beat.pitch>=95 and beat.pitch<=125)
 if i>1 then assert(beat.when-played[i-1].when>=0.764*100/played[i-1].pitch) end
end
local peak=0;for _,alpha in ipairs(drawn) do assert(alpha<=158);peak=math.max(peak,alpha) end
assert(peak>=130 and nativePolys==0 and textureDraws>0) -- no second/square layer
HVM.Config.Fear.MaxVignetteAlpha=1
local function measure(v)
    for i=1,70 do if i%7==1 then packet(v) end;step() end
    local low,high=255,0
    local beats=0
    for i=1,40 do
        if i%7==1 then packet(v) end
        local before=#played;step()
        local alpha=drawn[#drawn]
        low,high=math.min(low,alpha),math.max(high,alpha)
        if #played>before then
            assert(played[#played].when==now)
            beats=beats+1
            local expected=math.floor(255*(.75*(v/255)^.48+.25*(v/255)^.8)+.5)
            assert(math.abs(alpha-expected)<=1,"visual peak must coincide with the scheduled heartbeat")
        end
    end
    assert(beats>1)
    return low,high
end
local farLow,farHigh=measure(96)
local nearLow,nearHigh=measure(255)
assert(nearHigh>=254 and nearLow>=190 and nearLow<=193)
assert(nearHigh-nearLow>farHigh-farLow and farHigh>farLow)
-- A fully close monster still pulses, and a valid config value of 1
-- remains an actual max opacity at each heartbeat peak.
assert(commands.hvm_fear_status) -- diagnostic on the running client
-- Missing PNG and suppressed standard HUDPaint must still paint once.
materialError=true;local nPoly,nTexture=nativePolys,textureDraws
packet(255);step(true)
assert(nativePolys>nPoly and textureDraws==nTexture)
materialError=false
local n=#played;packet(0)
for i=1,18 do step() end
assert(#played==n) -- no new heartbeat behind wall
local d=#drawn;step();assert(#drawn==d) -- vignette faded
packet(255);for i=1,6 do step() end;assert(#played>n)
p.side=2;n=#played;d=#drawn;packet(255);for i=1,15 do step() end
assert(#played==n and #drawn==d)
p.side=1;HVM.Config.Fear.HeartbeatMaxVolume=0;packet(255);for i=1,10 do step() end
assert(#played==n and #drawn>d)
HVM.Config.Fear.Enabled=false;d=#drawn;step();assert(#drawn==d)
''')
print("PASS: smooth human-only vignette, quiet non-overlapping beats, wall fade, toggles")
