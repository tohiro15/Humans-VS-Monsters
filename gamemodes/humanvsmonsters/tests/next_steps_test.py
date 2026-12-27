"""Regression checks for the next HVM development pass (GLua API mocks)."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
lua = LuaRuntime(unpack_returned_tuples=True)
g = lua.globals()
g.py_len = len
lua.execute(r'''
SERVER=true CLIENT=false
function noop() end
function isstring(x) return type(x)=='string' end
function istable(x) return type(x)=='table' and x.player==nil end -- GLua entities are not tables
function isfunction(x) return type(x)=='function' end
function IsValid(x) return type(x)=='table' and not x.removed and not x.invalid end
function math.Clamp(x,a,b) return math.max(a,math.min(b,x)) end
function string.Trim(s) return (s:gsub('^%s+',''):gsub('%s+$','')) end
utf8={len=function(s) return py_len(s) end}
NULL={invalid=true}
now=10
CurTime=function() return now end
SysTime=CurTime
local vec={}
vec.__index=vec
function vec:DistToSqr(v) return (self.x-v.x)^2 end
local function vector(x) return setmetatable({x=x},vec) end
hooks={}
hook={}
function hook.Add(e,id,f) hooks[e]=hooks[e] or {}; hooks[e][id]=f end
function hook.Run(e,...)
  for _,f in pairs(hooks[e] or {}) do local ret=f(...);if ret~=nil then return ret end end
  if GM[e] then return GM[e](GM,...) end
end
pending={}
timers={}
timer={Create=function(id,_,_,f) timers[id]=f end,Simple=function(delay,f) pending[#pending+1]={when=now+delay,fn=f} end}
function advance(dt)
  now=now+dt
  local old=pending;pending={}
  for _,item in ipairs(old) do if item.when<=now then item.fn() else pending[#pending+1]=item end end
end
local E={}
function E:IsPlayer() return self.player==true end
function E:IsNPC() return self.npc==true end
function E:IsNextBot() return self.npc==true end
function E:Alive() return not self.dead end
function E:GetPos() return self.pos end
function E:Team() return self.side end
function E:Nick() return self.name end
function E:ChatPrint(text) self.lastMessage=text end
function E:Name() return self.name end
function E:GetNW2String(key,default) return self.nw[key] or default end
function E:GetClass() return self.npc and 'npc_fixture' or 'player' end
function E:GetOwner() return self.owner end
function E:GetModel() return self.model end
function E:CallOnRemove(_,fn) self.onRemove=fn end
function E:Remove() if self.removed then return end self.removed=true;if self.onRemove then self.onRemove() end end
function E:SetNW2Bool(k,v) self.nw[k]=v end
function E:GetNW2Bool(k,d) if self.nw[k]~=nil then return self.nw[k] end return d end
function E:SetNW2Int(k,v) self.nw[k]=v end
function E:SetNW2Entity(k,v) self.nw[k]=v end
function E:GetNW2Entity(k) return self.nw[k] or self.body end
function E:IsAdmin() return self.admin==true end
function E:HasPermission(key)
  return (self.admin==true and key=='hvm_chat_announce') or (self.seeAdmin==true and key=='see_admin_chat')
end
function E:sam_get_pdata() return self.mutedUntil end
function E:IsBot() return false end
function E:SteamID64() return self.id end
function E:UserID() return tonumber(self.id:sub(-2)) end
function E:AddFrags(n) self.frags=(self.frags or 0)+n end
function E:AddDeaths(n) self.deaths=(self.deaths or 0)+n end
function E:KillSilent() self.dead=true;hook.Run('PlayerSilentDeath',self) end
function E:Say(text) self.said=text end
function entity(name,player,side,x)
  return setmetatable({name=name,player=player,side=side,pos=vector(x or 0),model='models/props/test.mdl',
    nw={},id='7656119800000000'..tostring(side or 0),HVM_SpawnSerial=1},{__index=E})
end
builder=entity('Builder',true,1,0);builder.class={CanBuild=true}
monster=entity('Monster',true,2,10000)
monster.body=entity('Controlled NPC',false,2,600);monster.body.npc=true;monster.body.HVM_BodyOwner=monster
far=entity('Far',true,1,1600);far.id='76561198000000003'
victim=entity('Victim',true,1,50);victim.id='76561198000000004'
listPlayers={builder,monster,far,victim}
player={GetAll=function() return listPlayers end}
util={AddNetworkString=noop}
sent={}
net={receivers={}}
function net.Start(name) net.current={name=name,values={}} end
local function write(v) table.insert(net.current.values,v) end
net.WriteBool=write net.WriteUInt=write net.WriteString=write net.WriteEntity=write net.WriteFloat=write
function net.Send(recipients) net.current.recipients=recipients;sent[#sent+1]=net.current;net.current=nil end
function net.Broadcast() net.Send(listPlayers) end
function net.Receive(name,f) net.receivers[name]=f end
reads={}
local function read() return table.remove(reads,1) end
net.ReadBool=read net.ReadUInt=read net.ReadString=read
function GMbaseDeath(_,ply,inflictor,attacker) ply.lastKiller=attacker;ply.notices=(ply.notices or 0)+1 end
GM={BaseClass={
  SendDeathNotice=function(_,attacker,icon,victim,flags) lastStockNotice={attacker,icon,victim,flags} end,
  PlayerDeath=GMbaseDeath,
  DoPlayerDeath=function(_,ply,attacker,damage) ply:AddDeaths(1);if attacker and attacker:IsPlayer() then attacker:AddFrags(1) end end,
  OnPhysgunFreeze=function(_,weapon,phys,ent,ply) if phys.deny then return false end phys.moving=false end
}}
HVM={Config={},Classes={ForPlayer=function(p) return p.class end},Monsters={},Constants={Team={MONSTERS=2,HUMANS=1}},
  Teams={IsPlayableTeam=function(id) return id==1 or id==2 end},
  Storage={},Log={Warn=noop},Events={Add=function(event,id,fn) hook.Add('HVM.'..event,id,fn) end}}
function HVM.Monsters.GetBody(p) return p.body end
function HVM.Monsters.ResolvePlayer(ent)
  if not IsValid(ent) then return end
  if ent:IsPlayer() then return ent end
  local owner=ent.HVM_BodyOwner
  if IsValid(owner) and owner.body==ent then return owner end
end
function HVM.Monsters.IsFriendlyFire() return false end
sam={permissions={exists=function(key) return key=='hvm_chat_announce' or key=='see_admin_chat' end},
 command={get_command=function(name) return (name=='pm' or name=='asay') and {} or false end}}
function damage(attacker,amount)
  return {GetAttacker=function() return attacker end,GetInflictor=function() return attacker end,
    GetDamage=function() return amount end,SetDamage=function(self,n) self.damage=n end}
end
function physics()
  return {moving=true,IsMoveable=function(self) return self.moving end}
end
cleanupRefs={}
undo={ReplaceEntity=function() error("must retain native undo reference to deny rather than undoing preceding healthy prop") end}
cleanupCalls,adminCleanupCalls=0,0
cleanup={ReplaceEntity=function(ent,to) cleanupRefs[ent]=to end,
 CC_Cleanup=function()cleanupCalls=cleanupCalls+1 end,
 CC_AdminCleanup=function()adminCleanupCalls=adminCleanupCalls+1 end}
concommand={entries={},Add=function(name,fn)concommand.entries[name]=fn end}
constraint={GetAllConstrainedEntities=function(ent) return ent.constrained or {ent} end}
''')
def load(name):
    return lua.execute((ROOT / name).read_text("utf-8-sig"), name=name)

g.HVM.Config.Building = load("config/gameplay/building.lua")
g.HVM.Config.Chat = load("config/gameplay/chat.lua")
g.HVM.Config.FallDamage = load("config/gameplay/fall_damage.lua")
load("players/sv_fall_damage.lua")
lua.execute(r'''
local cfg=HVM.Config.FallDamage
assert(GM:GetFallDamage(builder,400)==0 and GM:GetFallDamage(builder,526.5)==0)
assert(math.abs(GM:GetFallDamage(builder,724.5)-50)<0.0001)
assert(GM:GetFallDamage(builder,922.5)==100 and GM:GetFallDamage(builder,1200)>100)
cfg.Realistic=false;assert(GM:GetFallDamage(builder,600)==10 and GM:GetFallDamage(builder,400)==0)
cfg.Enabled=false;assert(GM:GetFallDamage(builder,1500)==0)
cfg.Enabled=true;cfg.Realistic=true
monster.HVM_BodySession={body=monster.body}
assert(GM:GetFallDamage(monster,1500)==0)
monster.HVM_BodySession=nil
assert(GM:GetFallDamage(monster,922.5)==100 and GM:GetFallDamage(builder,0/0)==0)
''')
print("PASS: fall damage disabled/static/velocity curve and controlled NPC proxy exclusion")
load("building/sv_props.lua")
load("players/sv_damage.lua")
lua.execute(r'''
local b=HVM.Building
props={}
for i=1,10 do
  assert(b.CanSpawn(builder));props[i]=entity('Prop',false,nil,0);b.Register(builder,props[i].model,props[i])
end
assert(not b.CanSpawn(builder))
assert(b.IsOwnedProp(builder,props[1]) and not b.IsOwnedProp(monster,props[1]))
assert(props[1]:GetNW2Entity('HVM.PropOwner')==builder)
b.Register(builder,props[1].model,props[1]) -- duplicate hook: no extra slot
local extra=entity('Extra',false,nil,0);b.Register(builder,extra.model,extra);advance(0);assert(extra.removed)
local p=props[1]
local phys=physics()
phys.deny=true;GM:OnPhysgunFreeze(nil,phys,p,builder);assert(not b.IsProtectedProp(p))
phys.deny=false;GM:OnPhysgunFreeze(nil,phys,p,monster);assert(not b.IsProtectedProp(p))
phys.moving=true;GM:OnPhysgunFreeze(nil,phys,p,builder);assert(b.IsProtectedProp(p) and p.nw['HVM.PropHP']==100)
local grabCalls=0
monster.body.Grab=function() grabCalls=grabCalls+1 end
HVM.Monsters.ProtectTargetActions(monster.body)
monster.body:Grab(p);assert(grabCalls==0 and not p.removed)
monster.body:Grab(builder);assert(grabCalls==1)
assert(not b.IsRemovalLocked(p) and hook.Run('CanTool',builder,{Entity=p},'remover',nil,1)==nil)
-- Downed/final/queued round actors cannot use native undo/cleanup even
-- for undamaged owned construction; alive preparation restores the native path.
HVM.Round={CanInteract=function()return false end}
assert(hook.Run('CanUndo',builder,{Owner=builder,Entities={p}})==false)
assert(hook.Run('PreUndo',{Owner=builder,Entities={p}})==false)
concommand.entries.gmod_cleanup(builder,'gmod_cleanup',{})
concommand.entries.gmod_admin_cleanup(builder,'gmod_admin_cleanup',{})
assert(cleanupCalls==0 and adminCleanupCalls==0)
HVM.Round.CanInteract=function()return true end
assert(hook.Run('CanUndo',builder,{Owner=builder,Entities={p}})==nil)
concommand.entries.gmod_cleanup(builder,'gmod_cleanup',{})
concommand.entries.gmod_admin_cleanup(builder,'gmod_admin_cleanup',{})
assert(cleanupCalls==1 and adminCleanupCalls==1)
HVM.Round=nil
local tiny=damage(monster.body,0.1)
assert(hook.Run('EntityTakeDamage',p,tiny)==true and p.nw['HVM.PropHP']==99)
assert(b.IsRemovalLocked(p) and p.nw['HVM.PropRemovalLocked'] and cleanupRefs[p]==NULL)
assert(hook.Run('CanTool',builder,{Entity=p},'remover',nil,1)==false and builder.lastMessage)
assert(hook.Run('CanTool',builder,{Entity=p},'remover',nil,3)==nil) -- constraints only
props[3].constrained={props[3],p}
assert(hook.Run('CanTool',builder,{Entity=props[3]},'remover',nil,1)==nil)
assert(hook.Run('CanTool',builder,{Entity=props[3]},'remover',nil,2)==false)
assert(hook.Run('CanProperty',builder,'remover',p)==false)
assert(hook.Run('CanUndo',builder,{Owner=builder,Entities={p}})==false)
assert(hook.Run('PreUndo',{Owner=builder,Entities={p}})==false)
assert(not p.removed and not b.CanSpawn(builder))
''')
# Reload with existing damaged prop and all ten slots still in use.
load("building/sv_props.lua")
lua.execute(r'''
local b=HVM.Building
local p=props[1]
local phys=physics()
assert(b.IsRemovalLocked(p) and b.IsProtectedProp(p) and not b.CanSpawn(builder))
assert(b.IsOwnedProp(builder,p) and p:GetNW2Entity('HVM.PropOwner')==builder)
assert(hook.Run('CanUndo',builder,{Owner=builder,Entities={p}})==false)
local hit=damage(monster.body,39)
assert(hook.Run('EntityTakeDamage',p,hit)==true and p.nw['HVM.PropHP']==60 and hit.damage==0)
phys.moving=true;GM:OnPhysgunFreeze(nil,phys,p,builder);assert(p.nw['HVM.PropHP']==60 and b.IsRemovalLocked(p))
hook.Run('EntityTakeDamage',p,damage(monster.body,60));assert(p.removed and not b.CanSpawn(builder))
''')
# Old recovery callback must still release its original slot after AutoRefresh.
load("building/sv_props.lua")
lua.execute(r'''
local b=HVM.Building
advance(HVM.Config.Building.RecoverySeconds-0.1);assert(not b.CanSpawn(builder))
advance(0.2);assert(b.CanSpawn(builder))
local selfProp=props[2];GM:OnPhysgunFreeze(nil,physics(),selfProp,builder)
hook.Run('EntityTakeDamage',selfProp,damage(builder,100));assert(selfProp.removed and b.CanSpawn(builder))
props[3]:Remove();assert(b.States[builder].slots[3]==nil)
local flat=props[4];assert(not b.IsProtectedProp(flat))
assert(hook.Run('EntityTakeDamage',flat,damage(monster,100))==nil)
-- Other human class and failed/rejected selection emit no committed side change.
local saved=props[5];GM:OnPhysgunFreeze(nil,physics(),saved,builder)
hook.Run('EntityTakeDamage',saved,damage(monster.body,1))
hook.Run('HVM.PlayerJoinedTeam',builder,1,1);assert(not saved.removed and not props[6].removed)
builder.side=2
hook.Run('HVM.PlayerJoinedTeam',builder,2,1)
assert(b.IsRemovalLocked(saved) and not saved.removed and b.IsProtectedProp(saved))
assert(props[4].removed and props[6].removed and props[10].removed)
assert(hook.Run('CanProperty',builder,'remove',saved)==false)
hook.Run('EntityTakeDamage',saved,damage(monster.body,99));assert(saved.removed)
builder.side=1
hook.Run('PostCleanupMap');assert(b.CanSpawn(builder) and not b.IsProtectedProp(props[5]))
-- Practice boundary removes exactly managed constructions, including locked
-- damage, and invalidates recovery slots. No map/admin objects are removed.
local practice=entity('Practice',false,nil,0);b.Register(builder,practice.model,practice)
GM:OnPhysgunFreeze(nil,physics(),practice,builder);hook.Run('EntityTakeDamage',practice,damage(monster.body,1))
local recovering=entity('Recovering',false,nil,0);b.Register(builder,recovering.model,recovering)
GM:OnPhysgunFreeze(nil,physics(),recovering,builder);hook.Run('EntityTakeDamage',recovering,damage(monster.body,100))
local service=entity('AdminProp',false,nil,0);local mapProp=entity('MapProp',false,nil,0)
assert(b.IsRemovalLocked(practice) and recovering.removed)
b.ClearRoundProps();assert(practice.removed and not service.removed and not mapProp.removed)
assert(not next(b.Entities) and b.CanSpawn(builder) and not next(b.States[builder].slots))
local fresh=entity('GraceProp',false,nil,0);b.Register(builder,fresh.model,fresh)
advance(HVM.Config.Building.RecoverySeconds+1);assert(b.IsOwnedProp(builder,fresh) and not fresh.removed)

''')
print("PASS: ten slots, freeze and HP, locked damaged props including tiny damage, remover/undo/cleanup, recovery and reset")

load("chat/sh_chat.lua")
load("chat/sv_chat.lua")
load("players/sv_admin_state.lua")
lua.execute(r'''
local c=HVM.Chat
local acceptedInput={}
HVM.AdminActivity={RecordInput=function(...) assert(select('#',...)==1);acceptedInput[#acceptedInput+1]=... end}
local function sentTo(p,entry)
 for _,recipient in ipairs(entry.recipients) do if recipient==p then return true end end
 return false
end
assert(c.Route(builder,'локальное','local'))
assert(#acceptedInput==1 and acceptedInput[1]==builder)
local entry=sent[#sent]
assert(entry.name==c.MessageNet and entry.values[4]=='local')
assert(entry.values[1]:match(':u1$'))
assert(sentTo(builder,entry) and sentTo(monster,entry) and sentTo(victim,entry) and not sentTo(far,entry))
assert(not c.Route(builder,'too fast','local'))
assert(#acceptedInput==1) -- rejected/spam doesn't record input as accepted chat
far.pos.x=800;advance(1);assert(c.Route(builder,'boundary','local'));assert(sentTo(far,sent[#sent]))
far.pos.x=800.1;advance(1);assert(c.Route(builder,'outside','local'));assert(not sentTo(far,sent[#sent]))
far.pos.x=1600
advance(1);assert(c.Route(builder,'/g <b>текст</b>','local'))
entry=sent[#sent];assert(entry.values[4]=='global' and entry.values[5]=='<b>текст</b>' and sentTo(far,entry))
advance(1);assert(not c.Route(builder,'/announce hello','local'))
builder.admin=true;advance(1);assert(c.Route(builder,'/announce attention','global'))
entry=sent[#sent];assert(entry.values[4]=='announce' and sentTo(far,entry))
local beforeInput=#acceptedInput
assert(not c.Route(builder,'/announce spam','local'))
advance(1);builder.mutedUntil=now+2;assert(not c.Route(builder,'/g blocked','local'))
assert(#acceptedInput==beforeInput)
hook.Run('SAM.RanCommand',builder,'mute',nil,nil,{{builder}})
assert(builder:GetNW2Bool('HVM.TextMuted',false))
advance(3);timers['HVM.Admin.MuteExpiration']();assert(not builder:GetNW2Bool('HVM.TextMuted',true))
assert(c.Parse(string.rep('x',281),'local')==nil and c.Parse('/g','local')==nil)
reads={0,'!pm Friend hello'};net.receivers[c.SubmitNet](180,builder);assert(builder.said=='!pm Friend hello')
advance(1);reads={0,'/pm Friend hi'};net.receivers[c.SubmitNet](180,builder);assert(builder.said=='!pm Friend hi')
advance(1);assert(c.Route(builder,'!g hello','local'))
assert(sent[#sent].values[4]=='global' and sentTo(far,sent[#sent]))
advance(1);assert(c.Route(builder,'/b hello','local'));assert(sent[#sent].values[4]=='global')
advance(1);assert(not c.Route(builder,'!a denied','local')) -- announcement rank alone not enough
assert(sent[#sent].recipients==builder and sent[#sent].values[4]=='system' and sent[#sent].values[1]:match(':s$'))
builder.seeAdmin=true;victim.seeAdmin=true;far.admin=true
advance(1);assert(c.Route(builder,'/a secret','local'))
entry=sent[#sent]
assert(entry.values[4]=='admin' and entry.values[5]=='secret' and sentTo(builder,entry) and sentTo(victim,entry))
assert(entry.values[1]:match(':u1$'))
assert(not sentTo(monster,entry) and not sentTo(far,entry))
advance(1);reads={2,'second secret'};net.receivers[c.SubmitNet](180,builder)
entry=sent[#sent];assert(entry.values[4]=='admin' and entry.values[5]=='second secret' and not sentTo(far,entry))
advance(1);reads={2,'intruder'};net.receivers[c.SubmitNet](180,far)
assert(sent[#sent].values[4]=='system' and sent[#sent].recipients==far)
advance(1);builder.said=nil;reads={0,'!g !pm Friend literal'};net.receivers[c.SubmitNet](180,builder)
assert(builder.said==nil and sent[#sent].values[4]=='global' and sent[#sent].values[5]=='!pm Friend literal')
advance(1);reads={1,'!a !pm Friend literal'};net.receivers[c.SubmitNet](180,builder)
assert(builder.said==nil and sent[#sent].values[4]=='admin' and sent[#sent].values[5]=='!pm Friend literal')
victim.seeAdmin=false;advance(1);assert(c.Route(builder,'!a last','local'));assert(not sentTo(victim,sent[#sent]))
assert(c.Parse('!a','local')==nil and c.Parse('/A','local')==nil and c.Parse('!g','local')==nil)
assert(hook.Run('PlayerSay',victim,'/pm Friend legacy')=='' and victim.said=='!pm Friend legacy')
assert(hook.Run('PlayerSay',victim,'@ report')==nil and hook.Run('PlayerSay',victim,'!asay report')==nil)
local beforeServerSay=#sent
assert(hook.Run('PlayerSay',NULL,'Native console say')==nil)
assert(hook.Run('PlayerSay',NULL,'/pm console text')==nil and #sent==beforeServerSay)
advance(1);assert(hook.Run('PlayerSay',victim,'Local console say')=='')
assert(sent[#sent].values[4]=='local' and sent[#sent].values[1]:match(':u4$'))
-- Channel ID 3 is announcement: exact grant, all connected recipients,
-- distinct announcement cooldown and no fallback when the sender is denied.
advance(5);reads={3,'Direct notice'};net.receivers[c.SubmitNet](180,builder)
entry=sent[#sent]
assert(entry.values[4]=='announce' and entry.values[5]=='Direct notice')
for _,target in ipairs(listPlayers) do assert(sentTo(target,entry)) end
advance(1);reads={3,'Spam notice'};net.receivers[c.SubmitNet](180,builder)
assert(sent[#sent].values[4]=='system' and sent[#sent].recipients==builder)
advance(1);reads={3,'Denied notice'};net.receivers[c.SubmitNet](180,victim)
assert(sent[#sent].values[4]=='system' and sent[#sent].recipients==victim)
advance(1);reads={3,'/g Ordinary global'};net.receivers[c.SubmitNet](180,victim)
assert(sent[#sent].values[4]=='global' and #sent[#sent].recipients==#listPlayers)
advance(1);reads={3,'/pm Friend hello'};net.receivers[c.SubmitNet](180,victim)
assert(victim.said=='!pm Friend hello')
reads={true};net.receivers[c.TypingNet](1,builder);assert(builder:GetNW2Bool('HVM.ChatTyping',false))
advance(HVM.Config.Chat.TypingTimeout+1);timers['HVM.Chat.TypingTimeout']()
assert(not builder:GetNW2Bool('HVM.ChatTyping',true))
-- Normalize the accepted native message exactly once and keep UTF-8 bytes.
local originalParse=c.Parse;local calls=0
c.Parse=function(...)calls=calls+1;return originalParse(...)end
advance(1);reads={1,'Привет'..string.char(1)..'мир'};net.receivers[c.SubmitNet](180,builder)
assert(calls==1 and sent[#sent].values[5]=='Привет мир')
c.Parse=originalParse
advance(1);reads={true};net.receivers[c.TypingNet](1,builder)
assert(builder:GetNW2Bool('HVM.ChatTyping',false))
-- Simulate a stale flag from the pre-persistent renderer version.
victim:SetNW2Bool('HVM.ChatTyping',true)
''')
lua.execute("lastChatID=sent[#sent].values[1];oldChatSerial=HVM.Chat.MessageSerial")
load("chat/sv_chat.lua")
lua.execute(r"""
assert(builder:GetNW2Bool('HVM.ChatTyping',false) and not victim:GetNW2Bool('HVM.ChatTyping',false))
advance(HVM.Config.Chat.TypingTimeout+1);timers['HVM.Chat.TypingTimeout']()
assert(not builder:GetNW2Bool('HVM.ChatTyping',true))
advance(1);assert(HVM.Chat.Route(builder,'After refresh','global'))
assert(HVM.Chat.MessageSerial==oldChatSerial+1 and sent[#sent].values[1]~=lastChatID)
assert(sent[#sent].values[1]:match(':u1$'))
-- A replacement shared config affects already-installed hooks immediately.
local cfg=HVM.Config.Chat;local copy={}
for k,v in pairs(cfg) do copy[k]=v end
advance(1);reads={true};net.receivers[HVM.Chat.TypingNet](1,builder)
assert(builder:GetNW2Bool('HVM.ChatTyping',false))
copy.Enabled=false;HVM.Config.Chat=copy
assert(not HVM.Chat.Route(builder,'Suppressed','global'))
timers['HVM.Chat.TypingTimeout']();assert(not builder:GetNW2Bool('HVM.ChatTyping',true))
HVM.Config.Chat=cfg
""")
print("PASS: local distance, global/announce/admin recipients, trusted sender IDs, unique sequence on refresh, exact SAM grant and aliases, literal nested commands, native reports, mute/rate and typing")

load("players/sv_killcredit.lua")
load("storage/sv_storage.lua")
load("players/sv_stats.lua")
lua.execute(r'''
-- A third-party early event while the human is downed must not count as a
-- kill, publish a notice, or spend the same-life death serial.
local priorRound=HVM.Round
local downRec={Status='downed',Team=1}
HVM.Round={GetParticipant=function(p)return p==victim and downRec or nil end,IsDriving=function()return false end}
victim.Health=function()return 1 end
local sentBefore=#sent
GM:DoPlayerDeath(victim,monster.body,{})
hook.Run('PlayerDeath',victim,monster.body,monster.body)
GM:SendDeathNotice(monster,'weapon_fists',victim,0)
assert(victim:Alive() and not victim.notices and not victim.deaths and not monster.frags and #sent==sentBefore)
assert(not victim.HVM_NoticeSerial and not victim.HVM_BaseDeathSerial and not victim.HVM_StatsDeathSerial)
local mStats,vStats=HVM.Stats.Records[monster.id],HVM.Stats.Records[victim.id]
assert(not mStats or (mStats.Pending.kills or 0)==0)
assert(not vStats or (vStats.Pending.deaths or 0)==0)
-- Revive on the same life; no fake death persists into a second episode.
downRec.Status='alive';hook.Run('PlayerDeath',victim,monster.body,monster.body)
assert(not victim.notices and not victim.HVM_NoticeSerial)
downRec.Status='downed'
HVM.Round=priorRound
-- DrG_RagdollDeath runs KillSilent then a synthetic PlayerDeath with the
-- active body; ensure normal base accounting is neither missing nor duplicated.
victim:KillSilent()
hook.Run('PlayerDeath',victim,monster.body,monster.body)
assert(victim.lastKiller==monster and victim.notices==1 and monster.frags==1 and victim.deaths==1)
hook.Run('PlayerDeath',victim,monster.body,monster.body)
assert(victim.notices==1 and monster.frags==1 and victim.deaths==1)
assert(HVM.Stats.Records[monster.id].Pending.kills==1 and HVM.Stats.Records[victim.id].Pending.deaths==1)
victim.dead=false;victim.HVM_SpawnSerial=2
GM:DoPlayerDeath(victim,far,{}) -- engine may still report Alive in DoPlayerDeath
GM:DoPlayerDeath(victim,far,{}) -- duplicate accounting is ignored
victim.dead=true -- PlayerDeath is the completed death
hook.Run('PlayerDeath',victim,far,far)
assert(victim.lastKiller==far and victim.notices==2 and far.frags==1 and victim.deaths==2)
victim.dead=false;victim.HVM_SpawnSerial=3
HVM.KillCredit.ForceSilent(victim,monster,monster.body)
assert(victim.lastKiller==monster and victim.notices==3 and monster.frags==2 and victim.deaths==3)
local npc=entity('Ordinary NPC',false,2,0);npc.npc=true
assert(HVM.KillCredit.Resolve(npc)==npc)
monster.nw['HVM.Class']='huggy'
HVM.Classes.Get=function(id) if id=='huggy' then return {Name='Хагги Ваги',Team=2} end end
GM:SendDeathNotice(monster,'weapon_fists',victim,0)
local meta=sent[#sent]
assert(meta.name=='HVM.KillFeedLabels' and meta.values[4]=='Хагги Ваги (Monster)')
assert(lastStockNotice[1]==monster and lastStockNotice[3]==victim) -- one stock notice retains achievements
local priorSent=#sent
GM:SendDeathNotice(monster,'weapon_fists',victim,0)
assert(#sent==priorSent) -- duplicate notice after real death
monster.dead=true
GM:SendDeathNotice(victim,'weapon_pistol',monster,0)
assert(sent[#sent].values[5]=='Хагги Ваги (Monster)')
monster.dead=false
''')
print("PASS: active controlled body attribution, direct DrG death/frag, duplicate prevention, ordinary killer and forced fallback")

# Actual prop HP hook uses a unique current participant/slot key, even for
# legacy bot records without identity. PerTarget applies to damage as well.
g.HVM.Config.Progression=lua.execute((ROOT.parent/"tests/fixtures/progression.lua").read_text("utf-8-sig"))
lua.execute(r"""
local cfg=HVM.Config.Progression;cfg.RecordBotRounds=true;cfg.RewardBotRounds=true
cfg.Rewards.PropDamage={Rate=1,MaxUnits=100,PerTarget=50}
""")
load("players/sv_progression.lua")
lua.execute(r"""
local a=entity('BotA',true,1,1);local b=entity('BotB',true,1,2)
for i,t in ipairs({a,b}) do t.IsBot=function()return true end;t.UserID=function()return i end;t.SteamID64=function()return '0' end;t.class={CanBuild=true} end
local source={Team=2,Status='alive',Stats={}}
local roster={[monster]=source,[a]={Team=1,Status='alive',Stats={}},[b]={Team=1,Status='alive',Stats={}}}
HVM.Round={CanInteract=function()return true end,IsDriving=function()return true end,IsHuntOpen=function()return true end,BlockDamage=function()return false end,GetParticipant=function(p)return roster[p] end,GetState=function()return {Phase='active'}end}
for _,owner in ipairs({a,b}) do
 local prop=entity('TestProp',false,1,0)
 HVM.Building.Register(owner,prop:GetModel(),prop);GM:OnPhysgunFreeze(nil,physics(),prop,owner)
 local callback=hooks.EntityTakeDamage['HVM.Building.Damage']
 callback(prop,damage(monster.body,60));callback(prop,damage(monster.body,40));assert(prop.removed)
 callback(prop,damage(monster.body,100))
end
assert(source.HVMXP.Units.PropDamage==100 and source.HVMXP.Units.PropDestroy==2)
assert(source.HVMXP.Targets.PropDamage['bot:1:1']==50 and source.HVMXP.Targets.PropDamage['bot:2:1']==50)
""")
print("PASS XP prop damage per-target cap and distinct bot slot IDs, destruction once")

# Actual SAM XP command descriptors use native SAM formatting/prefix with
# explicit private recipients. Persistence is tested independently.
lua.execute(r"""
local commands={};adminXPCommands=commands;xpPackets={}
sam.player={send_message=function(recipients,template,data) assert(recipients~=nil);xpPackets[#xpPackets+1]={recipients=recipients,template=template,data=data} end}
function sam.command.new(name)
 local c={}
 for _,key in ipairs({"SetCategory","SetPermission","AddArg","Help"}) do c[key]=function(self)return self end end
 function c:OnExecute(fn)self.run=fn;return self end
 function c:End()commands[name]=self end
 return c
end
builder.admin=true;builder.seeAdmin=true;far.seeAdmin=true;victim.seeAdmin=false;monster.seeAdmin=false;monster.admin=false
HVM.Stats.AdjustXP=function(target,kind,amount)
 if amount==42 then return true,"Прогресс уже на границе.",false end
 if amount==43 then return false,"Ошибка." end
 if kind=="level" then return true,"technical durable suffix",true,true,{Kind="level",Delta=-1,BeforeLevel=5,AfterLevel=4} end
 return true,"technical pending suffix",true,false,{Kind="xp",Delta=-7}
end
""")
lua.execute((ROOT.parents[2]/"addons/[admin-system] sam/lua/sam/modules/hvm_progression.lua").read_text("utf-8-sig"))
lua.execute(r"""
local commands=adminXPCommands
local function once(entry,who)
 if entry.recipients==who then return 1 end
 local n=0;if type(entry.recipients)=="table" then for _,p in ipairs(entry.recipients)do if p==who then n=n+1 end end end;return n
end
local function recipients(who)
 local n=0;for _,packet in ipairs(xpPackets)do n=n+once(packet,who)end;return n
end
local before=#sent;builder.lastMessage=nil;victim.lastMessage=nil;far.lastMessage=nil;monster.lastMessage=nil
commands.removexp.run(builder,{victim},10)
assert(#xpPackets==4 and #sent==before)
assert(once(xpPackets[1],builder)==1 and xpPackets[1].template:find("Вы забрали у игрока",1,true) and xpPackets[1].data.V=="7")
assert(once(xpPackets[2],victim)==1 and xpPackets[2].template:find("забрал у вас",1,true))
assert(once(xpPackets[3],far)==1 and xpPackets[3].template:find("забрал у игрока",1,true))
assert(once(xpPackets[4],builder)==1 and xpPackets[4].template:find("ожидает сохранения",1,true))
assert(recipients(builder)==2 and recipients(victim)==1 and recipients(far)==1 and recipients(monster)==0)
assert(not builder.lastMessage and not victim.lastMessage and not far.lastMessage)
-- Durable level change: no technical suffix or duplicate target/staff notice.
xpPackets={};victim.seeAdmin=true;commands.removelevel.run(builder,{victim},1)
assert(#xpPackets==3 and recipients(builder)==1 and recipients(victim)==1 and recipients(far)==1 and recipients(monster)==0)
assert(xpPackets[1].template:find("Вы понизили уровень игрока",1,true) and xpPackets[1].data.V=="5 → 4")
for _,packet in ipairs(xpPackets) do assert(not packet.template:find("сохранено",1,true)) end
-- Self adjustment uses explicit self grammar, no duplicate, custom sender allowed.
xpPackets={};builder.seeAdmin=false;commands.removelevel.run(builder,{builder},1)
assert(xpPackets[1].template:find("Вы понизили себе уровень",1,true) and recipients(builder)==1)
-- Bot or no-op/failure: actor-only native message, no pretend success.
xpPackets={};local bot=entity('Bot',true,1,1);bot.IsBot=function()return true end
commands.addxp.run(builder,{bot},5);assert(#xpPackets==1 and once(xpPackets[1],builder)==1 and xpPackets[1].template:find("бота",1,true))
commands.addxp.run(builder,{victim},42);commands.addxp.run(builder,{victim},43);assert(#xpPackets==3 and recipients(builder)==3 and recipients(victim)==0)
-- Native SAM messages are visible independently of the custom chat setting.
xpPackets={};HVM.Config.Chat.Enabled=false;commands.removelevel.run(builder,{victim},1)
assert(#xpPackets==3 and recipients(builder)==1 and recipients(victim)==1 and recipients(far)==1 and recipients(monster)==0)
HVM.Config.Chat.Enabled=true
""")
print("PASS XP SAM actual native dispatch: personalized sender/target/staff, pending actor warning, no public audience, bot rejection")
