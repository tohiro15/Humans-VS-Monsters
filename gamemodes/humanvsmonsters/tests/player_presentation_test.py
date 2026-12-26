"""Lua 5.1: actual TAB builders and overhead hooks with player/NPC fixtures.

Model resources, pixel appearance and live GMod visibility remain in-game checks.
"""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
lua = LuaRuntime(unpack_returned_tuples=True)
g = lua.globals()
g.py_len = len
g.py_sub = lambda text, start, end: text[int(start)-1:int(end)]
lua.execute(r'''
CLIENT=true SERVER=false
function noop() end
function IsValid(x) return type(x)=='table' and not x.invalid end
function isstring(x) return type(x)=='string' end
function string.Trim(s) return (s:gsub('^%s+',''):gsub('%s+$','')) end
function istable(x) return type(x)=='table' end
function Color(r,g,b,a) return {r=r,g=g,b=b,a=a or 255} end
color_white=Color(255,255,255)
utf8={len=function(s) return py_len(s) end,sub=function(s,a,b) return py_sub(s,a,b) end}
function math.Clamp(x,a,b) return math.max(a,math.min(b,x)) end
function Lerp(t,a,b) return a+(b-a)*t end
function FrameTime() return 1/60 end
now=0;function RealTime() return now end
commands={};concommand={Add=function(name,fn) commands[name]=fn end}
played={};sound={Play=function(path,_,level,pitch,volume) played[#played+1]={path=path,level=level,pitch=pitch,volume=volume} end}
local vm={};vm.__index=vm
function Vector(x,y,z) return setmetatable({x=x,y=y,z=z},vm) end
function vm:DistToSqr(v) return (self.x-v.x)^2+(self.y-v.y)^2+(self.z-v.z)^2 end
cameraForward=Vector(1,0,0)
function vm:Forward() return cameraForward end
Angle=Vector
function isvector(v) return getmetatable(v)==vm end
function ScrW() return 1920 end
function ScrH() return 1080 end
TEXT_ALIGN_CENTER=1 TEXT_ALIGN_LEFT=0 TEXT_ALIGN_RIGHT=2 BOX_FRONT=0 TOP=1 FILL=2 RIGHT=3 BOTTOM=4
MASK_VISIBLE=123
GM={}
hook={events={}}
function hook.Add(event,id,fn) hook.events[event]=hook.events[event] or {};hook.events[event][id]=fn end
function hook.Remove(event,id) if hook.events[event] then hook.events[event][id]=nil end end
callbacks={}
timer={Create=function(id,_,_,fn) callbacks[id]=fn end,Remove=function(id) callbacks[id]=nil end}
surface={CreateFont=noop,PlaySound=noop,SetFont=noop,SetDrawColor=noop,DrawPoly=noop,DrawRect=noop,DrawOutlinedRect=noop,
 DrawCircle=noop,DrawLine=noop,GetTextSize=function(text) return py_len(text)*16,32 end}
texts={}
draw={NoTexture=noop,RoundedBox=noop,RoundedBoxEx=noop,SimpleText=function(text) texts[#texts+1]=text end}
traceCalls=0
util={IsValidModel=function(model) return model~='missing.mdl' end,
 TraceLine=function(data) traceCalls=traceCalls+1;assert(data.mask==MASK_VISIBLE);lastTrace=data;return {Hit=occluded==true} end}
gui={EnableScreenClicker=noop}
local entityMethods={}
function entityMethods:GetPos() return self.pos end
function entityMethods:GetModel() return self.model end
function entityMethods:GetNW2Entity() return self.body end
function entityMethods:GetNW2String() return self.class and self.class.ID or "" end
function entityMethods:GetNWString(key,default)
 if key=="HVM.Portrait" then return self.portrait or default end
 if key=="HVM.NameplateRole" then return self.nameplateRole or default end
 return default
end
function entityMethods:IsAdmin() return self.admin==true or self.superadmin==true end
function entityMethods:sam_getrank() return self.rank or "user" end
function entityMethods:sam_get_nwvar(key,default)
 if key=="cloaked" then return self.cloaked==true end
 return default
end
function entityMethods:IsPlayer() return self.player==true end
function entityMethods:IsSuperAdmin() return self.superadmin==true end
function entityMethods:Alive() return not self.dead end
function entityMethods:IsDormant() return self.dormant==true end
function entityMethods:GetNoDraw() return self.nodraw==true end
function entityMethods:Team() return self.side end
function entityMethods:Nick() return self.name end
function entityMethods:EyeAngles() return Angle(0,0,0) end
function entityMethods:EntIndex() return self.id end
function entityMethods:UserID() return self.uid or self.id end
function entityMethods:SteamID64() return tostring(self.id) end
function entityMethods:SteamID() return 'STEAM_'..self.id end
function entityMethods:IsBot() return true end
function entityMethods:Frags() return 2 end
function entityMethods:Deaths() return 1 end
function entityMethods:Ping() return 30 end
-- Simulate the actual observed GMod engine alias: all BOT SteamIDs share
-- one previously muted native state. Real players retain individual state.
nativeBotMute=true;nativeBotMuteCalls=0
function entityMethods:IsMuted()
 if self:IsBot() then return nativeBotMute end
 return self.voiceMuted==true
end
function entityMethods:SetMuted(value)
 if self:IsBot() then nativeBotMute=value;nativeBotMuteCalls=nativeBotMuteCalls+1;return end
 self.voiceMuted=value; self.localMuteCalls=(self.localMuteCalls or 0)+1
end
function entityMethods:IsTyping() return self.typing==true end
function entityMethods:IsSpeaking() return self.speaking==true end
function entityMethods:WorldSpaceAABB()
 return Vector(self.pos.x-16,self.pos.y-16,self.pos.z),Vector(self.pos.x+16,self.pos.y+16,self.pos.z+self.height)
end
function entity(id,name,side,model,x,height)
 return setmetatable({id=id,name=name,side=side,model=model,pos=Vector(x,0,0),height=height or 72},
  {__index=entityMethods})
end
human={ID='medic',Name='Медик',Team=1,Backend='player'}
monster={ID='monster',Name='Существо',Team=2,Backend='drgbase',EntityClass='drg_fixture',Model='fallback_npc.mdl'}
viewer=entity(1,'Viewer',1,'human.mdl',0);viewer.player=true;viewer.class=human
friend=entity(2,'Medic',1,'human.mdl',100);friend.player=true;friend.class=human
target=entity(3,'Monster',2,'proxy_zombie.mdl',10000);target.player=true;target.class=monster;target.nodraw=true
target.body=entity(4,'Body',2,'actual_drg.mdl',100,300)
far=entity(5,'Far',1,'human.mdl',2000);far.player=true;far.class=human
players={viewer,friend,target,far}
player={GetAll=function() return players end,Iterator=function() return ipairs(players) end}
function LocalPlayer() return viewer end
function EyePos() return Vector(10,20,90) end
function EyeAngles() return Angle(0,0,0) end
cam={Start3D2D=function(pos,angles,scale) lastPosition=pos;in3d=true end,End3D2D=function() in3d=false end}
local teams={{ID=1,Key='humans',Name='Люди',Color=Color(70,145,235)},
 {ID=2,Key='monsters',Name='Монстры',Color=Color(225,85,65)}}
HVM={Config={UI={Sounds={},Fonts={}},Teams={Humans=teams[1],Monsters=teams[2]},General={Name='HVM'}},
 Constants={Team={HUMANS=1,MONSTERS=2}},Teams={List=function() return teams end,
 GetConfig=function(id) return teams[id] end,
 IsAdministrativeTeam=function(id) return teams[id]~=nil and teams[id].IsAdministrative==true end,
 IsPlayableTeam=function(id) return teams[id]~=nil and not teams[id].IsAdministrative end},
 Classes={ForPlayer=function(p) return p.class end,PreviewModel=function(c) return c.Model end},
 Monsters={},TeamPicker={IsOpen=false}}
''')
theme = lua.execute((ROOT / "config/ui/theme.lua").read_text("utf-8-sig"))
g.HVM.Config.UI.Theme, g.HVM.Config.UI.Fonts = theme.Theme, theme.Fonts
g.HVM.Config.UI.PlayerNames = lua.execute((ROOT / "config/ui/player_names.lua").read_text("utf-8-sig"))
g.HVM.Config.UI.Scoreboard = lua.execute((ROOT / "config/ui/scoreboard.lua").read_text("utf-8-sig"))
g.HVM.Config.UI.Sounds = lua.execute((ROOT / "config/ui/sounds.lua").read_text("utf-8-sig"))
lua.execute((ROOT / "classes/sh_classes.lua").read_text("utf-8-sig"))
lua.execute("HVM.Classes.Register('medic',human); HVM.Classes.Register('monster',monster); HVM.Classes.IsAvailable=function() return true end")
for path in ("monsters/sh_providers.lua", "core/sh_assets.lua", "ui/cl_theme.lua", "ui/cl_components.lua", "ui/cl_icons.lua", "ui/cl_player_names.lua"):
    lua.execute((ROOT / path).read_text("utf-8-sig"))
lua.execute(r'''
assert(HVM.UI.PlayerModel(target)=='actual_drg.mdl')
local realBody=target.body
target.body=nil
assert(HVM.UI.PlayerModel(target)=='fallback_npc.mdl')
target.class=nil -- no NW2/manifest metadata yet: never show zombie proxy
assert(HVM.UI.PlayerModel(target)==nil)
target.portrait="2|monster|fallback_npc.mdl"
assert(HVM.UI.PlayerModel(target)=='fallback_npc.mdl')
target.portrait="2|manifest_pending|published_only.mdl"
assert(HVM.UI.PlayerModel(target)=='published_only.mdl' and HVM.Classes.GetPortrait(target)==nil)
target.portrait="1|medic|human.mdl"
assert(HVM.UI.PlayerModel(target)==nil) -- reject stale other-side portrait
target.portrait=nil;target.class=monster
target.body=realBody
-- New selected portrait reaches clients while the old NW2 body is valid:
-- never pair the old model with the new class. Later actual variant wins
-- when the server republishes the new body's real model.
local newClass={ID='other_monster',Name='Другой монстр',Team=2,Backend='drgbase',EntityClass='other',Model='other_preview.mdl'}
HVM.Classes.Register(newClass.ID,newClass)
target.portrait="2|other_monster|other_preview.mdl"
assert(HVM.UI.PlayerModel(target)=='other_preview.mdl')
target.portrait="2|other_monster|other_actual_variant.mdl"
assert(HVM.UI.PlayerModel(target)=='other_actual_variant.mdl')
target.portrait=nil
assert(HVM.UI.PlayerModel(target)=='actual_drg.mdl')
assert(HVM.UI.PlayerModel(friend)=='human.mdl')
local render=hook.events.PostDrawTranslucentRenderables['HVM.PlayerNames.DrawFriendlyNames']
local communication,icons=HVM.UI.DrawCommunicationIcon,{}
HVM.UI.DrawCommunicationIcon=function(kind,x,y,size,color)
 icons[#icons+1]={kind=kind,x=x,y=y,size=size,alpha=color.a}
 communication(kind,x,y,size,color)
end
render(false,false,false)
assert(#texts==3 and texts[1]=='Medic' and texts[3]=='Медик' and not in3d)
assert(#icons==0)
assert(lastTrace.start.z==90 and lastPosition.z==72+HVM.Config.UI.PlayerNames.HeightOffset)
-- Known-behind camera is discarded before world tracing. As soon as that
-- anchor is in front, a fresh trace on each frame controls visibility.
friend.pos=Vector(-200,0,0);traceCalls=0;texts={};render(false,false,false)
assert(traceCalls==0 and #texts==0)
cameraForward=Vector(-1,0,0);texts={};render(false,false,false)
assert(traceCalls==1 and #texts==3)
occluded=true;texts={};render(false,false,false);assert(traceCalls==2 and #texts==0)
occluded=false;cameraForward=Vector(1,0,0);friend.pos=Vector(100,0,0)
-- Mock a screen projection: entire label outside right edge skips LOS;
-- an anchor just outside the edge keeps fresh LOS for the visible portion.
local vectorMeta=getmetatable(friend.pos).__index
vectorMeta.ToScreen=function(self) return {x=960+self.y*4,y=540-self.z,visible=true} end
friend.pos=Vector(300,600,0);traceCalls=0;texts={};render(false,false,false)
-- Move farther from the screen edge while preserving body range.
friend.pos=Vector(300,400,0);traceCalls=0;texts={};render(false,false,false)
assert(traceCalls==0 and #texts==0)
friend.pos=Vector(300,250,0);texts={};render(false,false,false)
assert(traceCalls==1 and #texts==3)
occluded=true;texts={};render(false,false,false);assert(traceCalls==2 and #texts==0)
vectorMeta.ToScreen=nil;occluded=false;friend.pos=Vector(100,0,0)
-- Static layouts measure only once per live identity/field/config change.
local originalMeasure=surface.GetTextSize
local measurements=0
surface.GetTextSize=function(text) measurements=measurements+1;return originalMeasure(text) end
friend.name='New medic';texts={};render(false,false,false);assert(measurements>=4 and texts[1]=='New medic')
measurements=0;render(false,false,false);assert(measurements==0)
local oldWidth=HVM.Config.UI.PlayerNames.MaxWidth
HVM.Config.UI.PlayerNames.MaxWidth=oldWidth-2;render(false,false,false);assert(measurements>=4)
HVM.Config.UI.PlayerNames.MaxWidth=oldWidth;friend.name='Medic';surface.GetTextSize=originalMeasure
-- Profession survives late client manifest/NW2 delivery, but stale side or class
-- metadata is not accepted. The crown must reflect the actual SAM admin role.
local crown,crowns=HVM.UI.DrawAdminCrown,{}
HVM.UI.DrawAdminCrown=function(x,y,size,color)
 crowns[#crowns+1]={x=x,y=y,size=size,color=color}
 crown(x,y,size,color)
end
friend.class=nil;friend.portrait="1|builder|human.mdl";friend.nameplateRole="1|builder|0|Строитель"
texts={};render(false,false,false);assert(#texts==3 and texts[3]=='Строитель')
friend.nameplateRole="2|builder|0|Wrong";texts={};render(false,false,false);assert(#texts==2)
friend.nameplateRole="1|medic|0|Медик";texts={};render(false,false,false);assert(#texts==2)
friend.portrait=nil;friend.nameplateRole=nil;friend.class=human
friend.admin=true;texts={};render(false,false,false)
assert(#texts==3 and #crowns==1 and crowns[1].x<0 and crowns[1].color.r>crowns[1].color.b)
friend.admin=false;friend.superadmin=true;texts={};crowns={};render(false,false,false)
assert(#crowns==1)
friend.cloaked=true;friend.typing=true;friend.speaking=true;texts={};crowns={};icons={}
render(false,false,false);assert(#texts==0 and #crowns==0 and #icons==0)
friend.cloaked=false;friend.admin=false;friend.superadmin=false;friend.typing=false;friend.speaking=false
friend.typing=true;texts={};render(false,false,false)
assert(#icons==1 and icons[1].kind=='typing' and icons[1].y+icons[1].size<0 and #texts==3)
icons={};friend.typing=false;friend.speaking=true
render(false,false,false);assert(#icons==1 and icons[1].kind=='voice')
icons={};friend.typing=true
render(false,false,false)
assert(#icons==2 and icons[1].kind=='typing' and icons[2].kind=='voice')
assert(icons[1].x+icons[1].size<icons[2].x and icons[1].y==icons[2].y)
HVM.Config.UI.PlayerNames.ShowTyping=false;icons={}
render(false,false,false);assert(#icons==1 and icons[1].kind=='voice')
HVM.Config.UI.PlayerNames.ShowVoice=false;icons={}
render(false,false,false);assert(#icons==0)
HVM.Config.UI.PlayerNames.ShowVoice=true
HVM.Config.UI.PlayerNames.ShowTyping=true
icons={};friend.pos=Vector(500,0,0)
render(false,false,false);assert(#icons==2 and icons[1].alpha>0 and icons[1].alpha<255)
friend.pos=Vector(100,0,0)
icons={};occluded=true;render(false,false,false);assert(#icons==0)
occluded=false;friend.typing=false;friend.speaking=false
-- Local diagnostic must not invent statuses for a normal viewer, reveal an
-- enemy or override distance and occlusion, and must reset when rank is lost.
local debug=commands.hvm_test_communication_icons
icons={};debug(viewer,'',{'0'});render(false,false,false);assert(#icons==0)
viewer.superadmin=true;icons={};debug(viewer,'',{'0'});render(false,false,false);assert(#icons==2)
occluded=true;icons={};render(false,false,false);assert(#icons==0);occluded=false
debug(viewer,'',{'1'});friend.typing=true;friend.speaking=true;icons={}
render(false,false,false);assert(#icons==0)
debug(viewer,'',{'2'});icons={};render(false,false,false);assert(#icons==2)
friend.typing=false;friend.speaking=false;debug(viewer,'',{'0'});viewer.superadmin=false
icons={};render(false,false,false);assert(#icons==0)
viewer.superadmin=true;icons={};render(false,false,false);assert(#icons==0);viewer.superadmin=false
texts={};occluded=true;render(false,false,false);assert(#texts==0)
occluded=false;texts={};render(true,false,false);assert(#texts==0)
HVM.TeamPicker.IsOpen=true;render(false,false,false);assert(#texts==0)
HVM.TeamPicker.IsOpen=false
viewer.side=2;viewer.class=monster;viewer.pos=Vector(10000,0,0)
viewer.body=entity(6,'OwnBody',2,'own_npc.mdl',0,300)
target.typing=true;target.speaking=true;icons={}
render(false,false,false)
assert(#texts==3 and texts[1]=='Monster' and texts[3]=='Существо')
assert(#icons==2) -- communication status belongs to the hidden player, drawn over their body
assert(lastPosition.z==300+HVM.Config.UI.PlayerNames.HeightOffset)
target.admin=true;target.cloaked=true;texts={};icons={};crowns={}
render(false,false,false);assert(#texts==0 and #icons==0 and #crowns==0)
target.cloaked=false;target.class=nil;target.portrait="2|unknown|published_only.mdl"
target.nameplateRole="2|unknown|1|Монстр из кода"
render(false,false,false);assert(#texts==3 and texts[3]=='Монстр из кода' and #crowns==1)
target.class=monster;target.portrait=nil;target.nameplateRole=nil;target.admin=false
texts={};icons={};target.body.dormant=true;render(false,false,false);assert(#texts==0 and #icons==0)
target.body.dormant=false;target.body=nil;render(false,false,false);assert(#texts==0)
target.body=realBody
''')
print("PASS: actual NPC model/fallback, friendly class labels, hidden owner bodies, range, occlusion and render passes")

# Exercise real scoreboard row/profile creation, not only the shared resolver.
lua.execute(r'''
panels={}
local methods={}
function methods:SetSize(w,h) self.w,self.h=w,h end
function methods:SetWide(w) self.w=w end
function methods:SetTall(h) self.h=h end
function methods:GetWide() return rawget(self,'w') or 400 end
function methods:GetTall() return rawget(self,'h') or 400 end
function methods:GetSize() return self:GetWide(),self:GetTall() end
function methods:GetChildren() return self.children end
function methods:GetCanvas() return self end
function methods:GetParent() return rawget(self,'parent') end
function methods:GetVBar()
 if self.kind~='DScrollPanel' then return nil end
 if not rawget(self,'bar') then self.bar=setmetatable({scroll=0},{__index=methods}) end
 return self.bar
end
function methods:GetScroll() return self.scroll end
function methods:SetScroll(value) self.scroll=value end
function methods:GetEntity() return nil end -- no actual client model in mocks
function methods:SetModel(model) self.model=model end
function methods:SetText(text) self.text=text end
function methods:SetTooltip(tooltip) self.tooltip=tooltip end
function methods:SetEnabled(enabled) self.enabled=enabled end
function methods:IsEnabled() return self.enabled~=false end
function methods:SetFont(font) self.font=font end
function methods:SetValue(value) self.value=value end
function methods:GetValue() return self.value end
function methods:SetPos(x,y) self.x,self.y=x,y end
function methods:Remove()
 self.invalid=true
 for _,child in ipairs(self.children) do child:Remove() end
end
function methods:Clear()
 for _,child in ipairs(self.children) do child:Remove() end
end
vgui={Create=function(kind,parent)
 local panel=setmetatable({kind=kind,parent=parent,children={}},{__index=function(_,key)
  if methods[key] then return methods[key] end
  if key:sub(1,3)=='HVM' or key:sub(-5)=='Value' or key=='invalid' then return nil end
  return noop
 end})
 if parent then parent.children[#parent.children+1]=panel end
 panels[#panels+1]=panel
 return panel
end}
function profileModel()
 for _,panel in ipairs(HVM.Scoreboard.Profile.children) do
  if not panel.invalid and panel.kind=='DModelPanel' then return panel.model end
 end
end
''')
lua.execute((ROOT / "ui/cl_scoreboard.lua").read_text("utf-8-sig"))
lua.execute(r'''
local opening=#played
HVM.Scoreboard.Open()
assert(#played==opening)
HVM.Scoreboard.Open();assert(#played==opening)
local function rowFor(ply)
 for _,row in ipairs(HVM.Scoreboard.Rows) do if row.Player==ply then return row end end
end
assert(rowFor(target).ModelIcon.model=='actual_drg.mdl')
assert(HVM.Scoreboard.TotalPlayers==4 and rowFor(target).RoleIcon and rowFor(target).PingIcon)
assert(HVM.Scoreboard.TotalAdmins==0 and rowFor(friend).RankBadge.RankText=='Игрок')
do
 local rank=rowFor(friend).RankBadge
 local oldMeasure=surface.GetTextSize
 local measures=0
 surface.GetTextSize=function(text)measures=measures+1;return oldMeasure(text)end
 rank:Paint(66,20);assert(measures>0)
 measures=0;rank:Paint(66,20);assert(measures==0)
 rank:Paint(64,20);assert(measures>0)
 surface.GetTextSize=oldMeasure
end
-- Structural stress: one rename in a 132-player roster must not rebuild
-- the other 129 human rows or the opposite team. Reordering/spawn icons,
-- alternating stripes, row identity, scroll and selection all survive.
do
 local original=players;local roster={}
 for i,p in ipairs(original) do roster[i]=p end
 local peers={}
 for i=1,128 do
  local p=entity(200+i,'Perf'..string.format('%03d',i),1,'human.mdl',50)
  p.player=true;p.class=human;roster[#roster+1]=p;peers[i]=p
 end
 players=roster;callbacks['HVM.Scoreboard.Refresh']()
 local before={};for _,row in ipairs(HVM.Scoreboard.Rows) do before[row.Player]=row end
 local oldSelection=HVM.Scoreboard.SelectedPlayer
 HVM.Scoreboard.HumansSection.Scroll:GetVBar():SetScroll(25)
 peers[64].name='AAA-renamed';callbacks['HVM.Scoreboard.Refresh']()
 local replaced=0
 for _,row in ipairs(HVM.Scoreboard.Rows) do
  if before[row.Player]~=row then replaced=replaced+1 end
  assert(row.Alternate==(row.RosterIndex%2==0))
 end
 assert(replaced==1 and rowFor(peers[64])~=before[peers[64]])
 assert(HVM.Scoreboard.HumansSection.Rows[1].Player==peers[64])
 assert(HVM.Scoreboard.HumansSection.Scroll:GetVBar():GetScroll()==25 and HVM.Scoreboard.SelectedPlayer==oldSelection)
 players=original;callbacks['HVM.Scoreboard.Refresh']()
 assert(rowFor(friend)==before[friend] and rowFor(target)==before[target])
 assert(HVM.Scoreboard.TotalPlayers==4 and #HVM.Scoreboard.HumansSection.Rows==2)
end
-- A 26-monster roster only owns live DModelPanels for viewport rows.
-- Scrolling releases the old panels; collapsed sections own none.
do
 local original=players;local roster={}
 for i,p in ipairs(original) do roster[i]=p end
 for i=1,24 do
  local p=entity(500+i,'NPC'..string.format('%03d',i),2,'proxy_zombie.mdl',50)
  p.player=true;p.class=monster;p.body=entity(600+i,'Body',2,'actual_drg.mdl',50,300)
  roster[#roster+1]=p
 end
 players=roster; callbacks['HVM.Scoreboard.Refresh']()
 local section=HVM.Scoreboard.MonstersSection
 local function count()
  local n=0
  for _,row in ipairs(section.Rows) do if IsValid(rawget(row,'ModelIcon')) then n=n+1 end end
  return n
 end
 assert(#section.Rows==26 and count()>0 and count()<26)
 local first=section.Rows[1];local old=first.ModelIcon
 section.Scroll:GetVBar():SetScroll(1000)
 HVM.Scoreboard.Frame:Think()
 assert(not IsValid(old) and not rawget(first,'ModelIcon') and count()<26)
 section.Expanded=false; HVM.Scoreboard.Frame:Think()
 assert(count()==0)
 section.Expanded=true;section.Scroll:GetVBar():SetScroll(0)
 for i=1,20 do HVM.Scoreboard.Frame:Think() end
 assert(count()>0 and count()<26)
 players=original;callbacks['HVM.Scoreboard.Refresh']()
end
-- One bot's visual test mute cannot alias all bots via shared native SteamID.
-- Old already-muted BOT engine flag is deliberately ignored; it is not reset.
assert(not rawget(rowFor(viewer),'LocalMuteButton'))
local voiceButton=rowFor(friend).LocalMuteButton
assert(voiceButton.enabled and voiceButton.LocalMuteState==false)
assert(friend:IsMuted() and target:IsMuted() and far:IsMuted())
assert(not rowFor(target).LocalMuteButton.LocalMuteState and not rowFor(far).LocalMuteButton.LocalMuteState)
local expectedSelection=HVM.Scoreboard.SelectedPlayer
local oldRun=RunConsoleCommand
RunConsoleCommand=function() error("local mute may not run server commands") end
voiceButton:DoClick()
rowFor(target).LocalMuteButton:Think();rowFor(far).LocalMuteButton:Think()
assert(voiceButton.LocalMuteState and not rowFor(target).LocalMuteButton.LocalMuteState and not rowFor(far).LocalMuteButton.LocalMuteState)
assert(voiceButton.tooltip=='Включить голос игрока у себя' and HVM.Scoreboard.SelectedPlayer==expectedSelection)
assert(nativeBotMute and nativeBotMuteCalls==0)
-- Server text mute is independent.
target.muted=true;target.GetNW2Bool=function(self,key,default) return key=="HVM.TextMuted" and self.muted or default end
assert(target:GetNW2Bool("HVM.TextMuted",false) and not rowFor(target).LocalMuteButton.LocalMuteState)
assert(not friend.muted);target.muted=false
-- UserID changes cannot retain the prior connection's simulated mute.
friend.uid=102
voiceButton:DoClick();voiceButton:Think();assert(not voiceButton.enabled)
callbacks['HVM.Scoreboard.Refresh']()
local nextButton=rowFor(friend).LocalMuteButton
assert(nextButton~=voiceButton and nextButton.enabled and not nextButton.LocalMuteState and nativeBotMuteCalls==0)
nextButton:DoClick();assert(nextButton.LocalMuteState)
hook.events.EntityRemoved['HVM.Scoreboard.BotVoiceMuted'](friend)
nextButton:Think();assert(not nextButton.LocalMuteState)
friend.uid=nil;callbacks['HVM.Scoreboard.Refresh']()
voiceButton=rowFor(friend).LocalMuteButton;voiceButton:DoClick();assert(voiceButton.LocalMuteState)
HVM.Scoreboard.Close();HVM.Scoreboard.Open()
voiceButton=rowFor(friend).LocalMuteButton;assert(voiceButton.LocalMuteState)
voiceButton:DoClick();assert(not voiceButton.LocalMuteState and nativeBotMuteCalls==0)
-- A genuine human continues to use the native voice API, never the bot table.
far.IsBot=function() return false end;far.uid=105;callbacks['HVM.Scoreboard.Refresh']()
local humanMute=rowFor(far).LocalMuteButton
assert(humanMute.enabled and not humanMute.LocalMuteState)
humanMute:DoClick();assert(far:IsMuted() and far.localMuteCalls==1 and nativeBotMuteCalls==0)
far.voiceMuted=false;humanMute:Think();assert(not humanMute.LocalMuteState)
humanMute:DoClick();humanMute:DoClick();assert(not far:IsMuted() and far.localMuteCalls==3)
assert(not HVM.Scoreboard.BotVoiceMuted[far])
far.IsBot=nil;far.uid=nil;callbacks['HVM.Scoreboard.Refresh']()
RunConsoleCommand=oldRun
voiceButton:Paint(28,28)
-- SAM's current rank overrides the engine's group, including custom and VIP.
friend.GetUserGroup=function() return 'superadmin' end
friend.rank='vip';callbacks['HVM.Scoreboard.Refresh']()
assert(rowFor(friend).RankBadge.RankText=='VIP' and rowFor(friend).RankBadge.RankKind=='vip' and HVM.Scoreboard.TotalAdmins==0)
HVM.Scoreboard.SelectedPlayer=friend;HVM.Scoreboard.BuildProfile(friend)
assert(HVM.Scoreboard.Profile.RankBadge.RankKind=='vip')
friend.rank='moderator';friend.admin=true;callbacks['HVM.Scoreboard.Refresh']()
assert(rowFor(friend).RankBadge.RankText=='moderator' and rowFor(friend).RankBadge.RankKind=='staff')
assert(HVM.Scoreboard.TotalAdmins==1 and HVM.Scoreboard.Profile.RankBadge.RankText=='moderator')
friend.rank='superadmin';friend.superadmin=true;callbacks['HVM.Scoreboard.Refresh']()
assert(rowFor(friend).RankBadge.RankText=='Суперадмин' and HVM.Scoreboard.TotalAdmins==1)
friend.admin=false;friend.superadmin=false;friend.rank='user';callbacks['HVM.Scoreboard.Refresh']()
assert(HVM.Scoreboard.TotalAdmins==0 and rowFor(friend).RankBadge.RankKind=='user')
assert(HVM.Scoreboard.Profile.RankBadge.RankText=='Игрок')
friend.GetUserGroup=nil
local drawPoly=surface.DrawPoly;local group={}
surface.DrawPoly=function(points) group[#group+1]=points end
HVM.UI.DrawScoreboardIcon('players',0,0,21,Color(174,211,255));surface.DrawPoly=drawPoly
assert(#group==4 and #group[1]==16 and #group[3]==16 and #group[2]==8 and #group[4]==8)
local function maxX(points) local x=-math.huge;for _,p in ipairs(points) do x=math.max(x,p.x) end;return x end
local function minX(points) local x=math.huge;for _,p in ipairs(points) do x=math.min(x,p.x) end;return x end
assert(maxX(group[1])<minX(group[3]) and maxX(group[2])<minX(group[4])) -- negative space
local function area(poly)
 local a=0
 for i,p in ipairs(poly) do local q=poly[i%#poly+1];a=a+p.x*q.y-q.x*p.y end
 return a/2
end
group={};surface.DrawPoly=function(points) group[#group+1]=points end
HVM.UI.DrawScoreboardIcon('bring',0,0,23,Color(174,211,255));assert(#group==1 and #group[1]==3 and area(group[1])>0)
group={};HVM.UI.DrawScoreboardIcon('freeze',0,0,23,Color(174,211,255));surface.DrawPoly=drawPoly
assert(#group==18) -- six spokes and twelve equal branches
-- Every current live role/action has a meaningful explicit icon, not the
-- former generic claws fallback. Native polygons must have clockwise winding.
local oldAbility=HVM.UI.DrawAbilityIcon
HVM.UI.DrawAbilityIcon=function() error('unexpected generic live-ability glyph') end
surface.DrawPoly=function(points) assert(#points>=3 and area(points)>0) end
for _,id in ipairs({'build','repair','fortify','shoot','reload','focus','heal_other','heal_self','heal_group',
    'strike','grab','jump','interaction','laugh','swap-mode','deactivate','stomp','locked'}) do
 HVM.UI.DrawCombatAbilityIcon(id,0,0,35,Color(145,224,190))
end
HVM.UI.DrawAdminCrown(0,0,33,Color(251,204,82))
surface.DrawPoly=drawPoly;HVM.UI.DrawAbilityIcon=oldAbility
assert(rowFor(friend).RoleLabel.font=='HVM.UI.ScoreboardRole' and rowFor(friend).NameLabel.font=='HVM.Scoreboard.PlayerName')
local joiner=entity(99,'Waiting for picker',0,'human.mdl',50);joiner.player=true
joiner.rank='admin';joiner.admin=true
players[#players+1]=joiner;callbacks['HVM.Scoreboard.Refresh']()
assert(HVM.Scoreboard.TotalPlayers==5 and HVM.Scoreboard.TotalAdmins==1 and not rowFor(joiner))
table.remove(players);callbacks['HVM.Scoreboard.Refresh']()
assert(HVM.Scoreboard.TotalPlayers==4 and HVM.Scoreboard.TotalAdmins==0)
surface.GetTextSize=function(text) return py_len(text)*8,18 end
texts={};local f=HVM.Scoreboard.Frame;f:Paint(f.w,f.h)
local found,foundAdmins=false,false
for _,text in ipairs(texts) do
 if text=='ИГРОКОВ: 4' then found=true end
 if text=='АДМИНЫ: 0' then foundAdmins=true end
end
assert(found and foundAdmins)
assert(rowFor(friend).RoleIcon.w==18 and rowFor(friend).PingIcon.w==18)
rowFor(friend).RoleIcon:Paint(18,18);rowFor(friend).PingIcon:Paint(18,18)
local pingQuality=HVM.UI.PingQuality;HVM.UI.PingQuality=nil
rowFor(friend).PingIcon:Paint(18,18) -- cl_scoreboard AutoRefresh before cl_components
HVM.UI.PingQuality=pingQuality
assert(HVM.UI.PingQuality(80)==3 and HVM.UI.PingQuality(81)==2 and HVM.UI.PingQuality(151)==1)
now=1;rowFor(friend).SelectButton:OnCursorEntered();local s=#played;assert(s>=1 and played[s].volume==0.065 and played[s].path=='hvm/ui/kenney_hover.wav')
rowFor(friend).SelectButton:OnCursorEntered();assert(#played==s)
now=now+1;rowFor(friend).SelectButton:DoClick();assert(#played==s+1 and played[#played].volume==0.11 and played[#played].path=='hvm/ui/tactile_click.wav')
local monsterIcon=rowFor(target).ModelIcon
assert(monsterIcon.w==44 and rowFor(friend).ModelIcon.w==36)
assert(monsterIcon.kind=='DModelPanel' and rowFor(friend).ModelIcon.kind=='SpawnIcon')
assert(rawget(monsterIcon,'LayoutEntity'))
HVM.Scoreboard.SelectedPlayer=target
HVM.Scoreboard.BuildProfile(target)
assert(profileModel()=='actual_drg.mdl')
local stableHuman=rowFor(friend)
local humanSection=HVM.Scoreboard.HumansSection
local monsterSection=HVM.Scoreboard.MonstersSection
monsterSection.Scroll:GetVBar():SetScroll(25)
target.body.model='actual_vj.mdl'
callbacks['HVM.Scoreboard.Refresh']()
assert(rowFor(target).ModelIcon.model=='actual_vj.mdl' and profileModel()=='actual_vj.mdl')
assert(rowFor(friend)==stableHuman and HVM.Scoreboard.HumansSection==humanSection)
assert(HVM.Scoreboard.MonstersSection==monsterSection and monsterSection.Scroll:GetVBar():GetScroll()==25)
local stableMonster=rowFor(target)
target.GetNW2Bool=function(self) return self.muted==true end
target.muted=true
callbacks['HVM.Scoreboard.Refresh']()
assert(rowFor(target)==stableMonster and rowFor(friend)==stableHuman)
target.muted=false
target.body=nil
callbacks['HVM.Scoreboard.Refresh']()
assert(rowFor(target).ModelIcon.model=='fallback_npc.mdl' and profileModel()=='fallback_npc.mdl')
target.class=nil
callbacks['HVM.Scoreboard.Refresh']()
assert(not rawget(rowFor(target),'ModelIcon') and rawget(rowFor(target),'ModelPlaceholder') and not profileModel())
target.portrait="2|manifest_pending|published_only.mdl"
callbacks['HVM.Scoreboard.Refresh']()
assert(rowFor(target).ModelIcon.model=='published_only.mdl' and rowFor(target).ModelIcon.kind=='DModelPanel')
target.body=entity(99,'old body',2,'actual_drg.mdl',50,300)
target.portrait="2|other_monster|other_preview.mdl";target.class=monster
callbacks['HVM.Scoreboard.Refresh']()
assert(rowFor(target).ModelIcon.model=='other_preview.mdl' and rowFor(target).RoleLabel.text=='Другой монстр')
target.body=nil
target.portrait="2|monster|fallback_npc.mdl";target.class=monster
callbacks['HVM.Scoreboard.Refresh']()
assert(rowFor(target).ModelIcon.model=='fallback_npc.mdl' and profileModel()=='fallback_npc.mdl')
-- Staff shortcuts use the existing SAM command registry/permissions and a
-- numeric target selector, never a nickname or a new privileged net message.
local permissions={goto=true}
viewer.IsAdmin=function() return true end
viewer.HasPermission=function(_,key) return permissions[key]==true end
sam={command={get_command=function(name) return {permission=name} end}}
target.uid=31
target.UserID=function(self) return self.uid end
local calls={}
RunConsoleCommand=function(...) calls[#calls+1]={...} end
HVM.Scoreboard.BuildProfile(target)
-- A selected player may be kicked after profile construction but before
-- the next frame/roster update. The Paint callback must use only snapshots.
local teamPanel
for _,panel in ipairs(HVM.Scoreboard.Profile.children) do
 if not panel.invalid and rawget(panel,"HVMProfileTeam") then teamPanel=panel end
end
assert(teamPanel)
local oldTeam=target.Team
target.invalid=true
target.Team=function() error("Tried to use a NULL entity") end
teamPanel:Paint(teamPanel.w,teamPanel.h)
target.invalid=nil;target.Team=oldTeam
local shortcut
for _,panel in ipairs(HVM.Scoreboard.Profile.children) do
 if not panel.invalid and rawget(panel,'HVMAdminAction') then
  assert(panel.HVMAdminAction=='goto');shortcut=panel
 end
end
assert(shortcut and shortcut.HVMOutlined==true and shortcut.HVMIcon=='goto')
shortcut:Paint(shortcut.w,shortcut.h)
shortcut:DoClick()
assert(#calls==1 and calls[1][1]=='sam' and calls[1][2]=='goto' and calls[1][3]=='#3')
permissions.goto=false;shortcut:DoClick();assert(#calls==1)
permissions.goto=true;target.uid=32;shortcut:DoClick();assert(#calls==1)
local function action(name)
 for _,panel in ipairs(HVM.Scoreboard.Profile.children) do
  if not panel.invalid and rawget(panel,'HVMAdminAction')==name then return panel end
 end
end
permissions.ban=true;permissions.kick=true;permissions.mute=true;permissions.unmute=true
target.GetNW2Bool=function(self,key,default) return self.muted==true end
target.muted=false
HVM.Scoreboard.BuildProfile(target)
assert(action('mute') and not action('unmute'))
action('ban'):DoClick()
local dialog=HVM.Scoreboard.ActionDialog
local confirm
for _,panel in ipairs(dialog.children) do
 if panel.kind=='DTextEntry' then panel.GetValue=function() return 'тест; "причина"' end
 elseif panel.kind=='DNumberWang' then panel.GetValue=function() return 15 end
 elseif panel.kind=='DButton' then confirm=panel end
end
assert(confirm);confirm:DoClick()
assert(#calls==2 and calls[2][2]=='ban' and calls[2][3]=='#3' and calls[2][4]=='15')
assert(not calls[2][5]:find(';',1,true) and not calls[2][5]:find('"',1,true))
target.muted=true;HVM.Scoreboard.BuildProfile(target)
assert(not action('mute') and action('unmute'))
action('unmute'):DoClick();assert(#calls==3 and calls[3][2]=='unmute')
action('kick'):DoClick();dialog=HVM.Scoreboard.ActionDialog
for _,panel in ipairs(dialog.children) do if panel.kind=='DButton' then confirm=panel end end
permissions.kick=false;confirm:DoClick();assert(#calls==3)
target.IsBot=function() return false end
target.SteamID64=function() return '76561198000000003' end
HVM.Scoreboard.BuildProfile(target)
action('goto'):DoClick()
assert(#calls==4 and calls[4][3]=='76561198000000003')
-- Single authoritative SAM freeze switch; clicking does not fake a state.
permissions.freeze=true;permissions.unfreeze=true
target.sam_get_nwvar=function(self,key,default) assert(key=='frozen');return self.frozen==true end
callbacks['HVM.Scoreboard.Refresh']()
local freeze=action('freeze')
assert(freeze and not action('unfreeze') and freeze.HVMIcon=='freeze')
freeze:DoClick();assert(#calls==5 and calls[5][2]=='freeze' and action('freeze')==freeze)
target.frozen=true -- update from SAM, possibly another administrator
freeze:DoClick();assert(#calls==5) -- old action refuses once state changes
callbacks['HVM.Scoreboard.Refresh']()
local unfreeze=action('unfreeze')
assert(unfreeze and not action('freeze') and unfreeze.HVMIcon=='unfreeze')
unfreeze:DoClick();assert(#calls==6 and calls[6][2]=='unfreeze' and action('unfreeze')==unfreeze)
target.frozen=false;callbacks['HVM.Scoreboard.Refresh']()
assert(action('freeze') and not action('unfreeze'))
-- Revoked permission and connection change never let an old control act.
permissions.freeze=false;local stale=action('freeze');stale:DoClick();assert(#calls==6)
callbacks['HVM.Scoreboard.Refresh']();assert(not action('freeze') and not action('unfreeze'))
permissions.freeze=true;callbacks['HVM.Scoreboard.Refresh']();freeze=action('freeze')
target.uid=33;freeze:DoClick();assert(#calls==6)
callbacks['HVM.Scoreboard.Refresh']();assert(action('freeze') and action('freeze')~=freeze)
viewer.IsAdmin=function() return false end
HVM.Scoreboard.BuildProfile(target)
for _,panel in ipairs(HVM.Scoreboard.Profile.children) do
 assert(panel.invalid or not rawget(panel,'HVMAdminAction'))
end
local afterOpen=#played
HVM.Scoreboard.Close();assert(#played==afterOpen)
HVM.TeamPicker.IsOpen=true
HVM.Scoreboard.Open();assert(#played==afterOpen and not HVM.Scoreboard.Frame)
HVM.TeamPicker.IsOpen=false
function ScrW() return 640 end
function ScrH() return 480 end
HVM.Scoreboard.Open()
assert(#played==afterOpen)
assert(HVM.Scoreboard.Frame:GetWide()<=640 and HVM.Scoreboard.Frame:GetTall()<=480)
assert(HVM.Scoreboard.Roster:GetWide()>0 and HVM.Scoreboard.Profile:GetWide()>180)
for _,width in ipairs({300,HVM.Scoreboard.Roster:GetWide()-15,780}) do
 local row=rowFor(friend);row:PerformLayout(width,56)
 assert(row.NameLabel.x+row.NameLabel.w<=row.RankBadge.x)
 assert(row.RankBadge.x+row.RankBadge.w<=row.PingIcon.x-10)
 assert(row.PingIcon.x+row.PingIcon.w<=row.PingLabel.x)
 assert(row.PingLabel.x+row.PingLabel.w<row.LocalMuteButton.x)
 assert(row.LocalMuteButton.x+row.LocalMuteButton.w<=width)
 assert(row.RoleLabel.y>=row.RankBadge.y+row.RankBadge.h)
 row.RankBadge:Paint(row.RankBadge.w,row.RankBadge.h)
end
-- The additional administrative section is independent of play teams and
-- one staff row does not reserve a third of the roster. A stale body link
-- cannot replace the skeleton or reveal a monster's gameplay identity.
local teamList=HVM.Teams.List()
teamList[3]={ID=3,Key='administration',Name='Администрация',Color=Color(222,169,79),
 TextColor=Color(255,222,151),Model='models/player/skeleton.mdl',IsAdministrative=true,Joinable=false}
local staff=entity(70,'Staff',3,'models/player/skeleton.mdl',100)
staff.player=true;staff.admin=true;staff.rank='admin'
staff.body=entity(71,'StaleNPC',2,'stale_npc.mdl',200,300)
players[#players+1]=staff
assert(HVM.UI.PlayerModel(staff)=='models/player/skeleton.mdl')
callbacks['HVM.Scoreboard.Refresh']()
assert(#HVM.Scoreboard.Sections==3 and HVM.Scoreboard.TotalPlayers==5 and HVM.Scoreboard.TotalAdmins==1)
local administration
for _,section in ipairs(HVM.Scoreboard.Sections) do
 if section.TeamConfig.IsAdministrative then administration=section end
end
assert(administration and administration.PlayerCount==1 and rowFor(staff).ModelIcon.model=='models/player/skeleton.mdl')
HVM.Scoreboard.Frame:Think()
assert(administration:GetTall()<=HVM.Config.UI.Scoreboard.TeamHeaderHeight+HVM.Config.UI.Scoreboard.RowHeight+8.1)
local oldViewerSide=viewer.side;viewer.side=3;HVM.Scoreboard.Frame:Think()
assert(HVM.Scoreboard.Sections[3]==administration)
assert(administration.y>HVM.Scoreboard.HumansSection.y and administration.y>HVM.Scoreboard.MonstersSection.y)
viewer.side=oldViewerSide;HVM.Scoreboard.Frame:Think()
HVM.Scoreboard.SelectedPlayer=staff;HVM.Scoreboard.BuildProfile(staff)
assert(HVM.Scoreboard.Profile.KillsValue.text=='—' and HVM.Scoreboard.Profile.DeathsValue.text=='—')
-- Administrative labels are neutral-visible to either gameplay side, but
-- cloaked staff remain fully hidden and ordinary enemy labels stay hidden.
local oldCrown=HVM.UI.DrawAdminCrown;local dutyCrowns=0
HVM.UI.DrawAdminCrown=function(...) dutyCrowns=dutyCrowns+1;return oldCrown(...) end
local render=hook.events.PostDrawTranslucentRenderables['HVM.PlayerNames.DrawFriendlyNames']
target.sam_get_nwvar=nil -- restore the general fixture after its freeze-only mock
texts={};render(false,false,false)
assert(#texts==3 and texts[1]=='Staff' and texts[3]=='Администрация' and dutyCrowns==1)
staff.cloaked=true;texts={};dutyCrowns=0;render(false,false,false);assert(#texts==0 and dutyCrowns==0)
staff.cloaked=false;viewer.side=1;viewer.body=nil;viewer.pos=Vector(0,0,0);viewer.class=human
texts={};render(false,false,false)
local sawStaff,sawMonster=false,false
for _,text in ipairs(texts) do if text=='Staff' then sawStaff=true elseif text=='Monster' then sawMonster=true end end
assert(sawStaff and not sawMonster)
-- Only an actually authorized duty viewer sees both teams, even while
-- personally cloaked; target cloak, range and LOS remain unchanged.
local oldDuty=HVM.AdminDuty
HVM.AdminDuty={IsAdministrative=function(p)return p:Team()==3 end,
 CanEnter=function(p)return p.authorized==true and not p.frozen end,
 HasPermission=function(p)return p.authorized==true end}
viewer.superadmin=true;texts={};render(false,false,false)
for _,text in ipairs(texts) do assert(text~='Monster') end
viewer.side=3;viewer.class=nil;viewer.authorized=true;viewer.cloaked=true
-- Restore the linked-body fixture after the previous pending/proxy tests.
target.body=entity(99,'actual body',2,'fallback_npc.mdl',50,300)
friend.admin=true;target.admin=true;dutyCrowns=0
texts={};render(false,false,false)
local names={};for _,text in ipairs(texts) do names[text]=true end
assert(names.Medic and names.Monster and names.Staff and not names.Far and dutyCrowns>=2)
target.cloaked=true;texts={};render(false,false,false)
for _,text in ipairs(texts) do assert(text~='Monster') end
target.cloaked=false;occluded=true;texts={};render(false,false,false);assert(#texts==0)
occluded=false;viewer.authorized=false;texts={};render(false,false,false)
for _,text in ipairs(texts) do assert(text~='Monster' and text~='Medic') end
viewer.side=1;viewer.class=human;viewer.cloaked=false;viewer.superadmin=false
friend.admin=false;target.admin=false;HVM.AdminDuty=oldDuty
-- A staff rank playing Humans is still counted globally, but doesn't
-- reserve an empty Administration section. The ordinary two-side TAB returns.
staff.side=1;staff.body=nil;callbacks['HVM.Scoreboard.Refresh']()
assert(#HVM.Scoreboard.Sections==2 and HVM.Scoreboard.TotalAdmins==1)
for _,section in ipairs(HVM.Scoreboard.Sections) do assert(not section.TeamConfig.IsAdministrative) end
staff.side=3;callbacks['HVM.Scoreboard.Refresh']()
assert(#HVM.Scoreboard.Sections==3 and HVM.Scoreboard.TotalAdmins==1)
HVM.UI.DrawAdminCrown=oldCrown
''')
# An actual re-include while TAB and its independent action dialog exist
# must remove the old tree/timer rather than orphaning it in VGUI.
lua.execute(r'''
oldFrame=HVM.Scoreboard.Frame
oldDialog=vgui.Create("DFrame")
HVM.Scoreboard.ActionDialog=oldDialog
assert(IsValid(oldFrame) and IsValid(oldDialog) and callbacks["HVM.Scoreboard.Refresh"])
''')
lua.execute((ROOT / "ui/cl_scoreboard.lua").read_text("utf-8-sig"))
lua.execute(r'''
assert(not IsValid(oldFrame) and not IsValid(oldDialog) and not HVM.Scoreboard.Frame)
assert(not callbacks["HVM.Scoreboard.Refresh"] and #HVM.Scoreboard.Rows==0)
HVM.Scoreboard.Open()
assert(IsValid(HVM.Scoreboard.Frame) and HVM.Scoreboard.Frame~=oldFrame)
assert(callbacks["HVM.Scoreboard.Refresh"])
HVM.Scoreboard.Close()
''')
print("PASS: TAB portraits, 132-player incremental rows, cached rank layouts and AutoRefresh cleanup, independent administration section, neutral duty crown/cloak, total including unassigned, local mute and native SAM permissions")
