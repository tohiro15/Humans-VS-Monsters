"""Map vote: actual server/client GLua mocks; no live changelevel or files."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]/"gamemode"/"rounds"
SV=(ROOT/"sv_map_vote.lua").read_text("utf-8-sig")
CL=(ROOT/"cl_map_vote.lua").read_text("utf-8-sig")
server=LuaRuntime(unpack_returned_tuples=True)
server.execute(r'''
SERVER=true CLIENT=false
now=100;phase='mapvote';current='here'
function CurTime()return now end
function IsValid(p)return type(p)=='table' and p.valid~=false end
HVM={LuaRoot='hvm/',Config={Rounds={Vote={Seconds=30,AllVotedSeconds=5,SubmitCooldown=.2,MaxChoices=3}}},Round={}}
function HVM.Round.GetState()return {Phase=phase}end
eligibilityCalls=0
function HVM.Round.IsVoteEligible(p)eligibilityCalls=eligibilityCalls+1;return p.eligible==true and not p.duty end
function HVM.Round.GetVoteTeam(p)return p.side end
game={GetMap=function()return current end}
maps={here=true,large=true,small=true,neutral=true,broken=true,badtitle=true}
configs={'large.lua','here.lua','small.lua','../bad.lua','neutral.lua','missing.lua','broken.lua','badtitle.lua','folder'}
file={Find=function(path,realm)assert(path=='hvm/config/maps/*.lua' and realm=='LUA');return configs end,
 Exists=function(path,realm)assert(realm=='GAME');return maps[path:match('^maps/(.+)%.bsp$')]==true end}
function include(path)
 local name=path:match('hvm/config/maps/(%w+)%.lua')
 if name=='broken' then error('bad lua') end
 local values={
    small={Round={Title='Small',Population={Min=1,Max=6,Recommended=3}}},
    large={Round={Title='Large',Population={Min=20,Max=50,Recommended=32}}},
    neutral={},badtitle={Round='invalid'},here={Round={Title='Current'}}}
 return values[name]
end
players={}
function make(uid,team,allowed,bot)
 local e={uid=uid,side=team,eligible=allowed,bot=bot,valid=true}
 function e:IsPlayer()return true end
 function e:IsBot()return self.bot==true end
 function e:UserID()return self.uid end
 function e:SteamID64()return string.format('765611979%08d',self.uid) end
 function e:Nick()return 'Player '..self.uid end
 players[#players+1]=e
 return e
end
a=make(1,'humans',true);b=make(2,'monsters',true);c=make(3,'humans',true)
bot=make(4,'humans',true,true);notplaying=make(5,'humans',false);duty=make(6,'humans',true);duty.duty=true
player={GetAll=function()return players end}
hook={events={}}
function hook.Add(event,key,fn)hook.events[event]=hook.events[event] or {};hook.events[event][key]=fn end
function hook.Run(event,...)for _,f in pairs(hook.events[event] or {}) do f(...) end end
util={AddNetworkString=function()end}
net={receivers={},sent={},read={},writes={},messages=0}
function net.Start(k)net.writes={k}end
function net.WriteUInt(v,b)assert(type(v)=='number' and v>=0 and v<2^b and v==math.floor(v));net.writes[#net.writes+1]=v end
function net.WriteBool(v)assert(type(v)=='boolean');net.writes[#net.writes+1]=v end
function net.WriteFloat(v)net.writes[#net.writes+1]=v end
function net.WriteString(v)net.writes[#net.writes+1]=v end
function net.Send(p)
 net.messages=net.messages+1
 if p[1] then for _,recipient in ipairs(p) do net.sent[#net.sent+1]={p=recipient,values=net.writes} end
 else net.sent[#net.sent+1]={p=p,values=net.writes} end
end
function net.Broadcast()error('not eligible broadcast')end
function net.Receive(k,f)net.receivers[k]=f end
function net.ReadUInt(b)return table.remove(net.read,1)end
function choose(p,id,index,x,y,len)
 net.read={id,index,x or 128,y or 128};net.receivers['HVM.Round.VoteChoose'](len or 50,p)
end
function last(p)
 for i=#net.sent,1,-1 do if net.sent[i].p==p then return net.sent[i].values end end
end
''')
server.execute(SV)
server.execute(r'''
local v=HVM.Round.MapVote
assert(v.Begin(10,30));assert(v.GetEndsAt()==130)
assert(#net.sent==3 and not last(bot) and not last(notplaying) and not last(duty))
local p=last(a)
assert(p[2]==10 and p[3]==130 and not p[4] and p[5]==3 and p[6]==0 and p[7]==3)
assert(p[8]=='small' and p[9]=='Small' and p[10]==0 and p[11]==0)
assert(p[12]=='neutral' and p[16]=='large')
assert(not v.Begin(11,30))
local sent=#net.sent
choose(a,9,1,1,2);choose(bot,10,1);choose(duty,10,1);choose(a,10,0);choose(a,10,1,1,2,34)
assert(#net.sent==sent)
choose(a,10,2,25,200);assert(#net.sent==sent and v._State.options[2].Votes==1 and v.GetEndsAt()==130)
choose(a,10,1);assert(#net.sent==sent and v._State.options[2].Votes==1)
now=100.21;assert(v.Tick()==nil and last(a)[6]==2 and last(b)[6]==0)
local p=last(a)
assert(p[12]=='neutral' and p[14]==1 and p[15]==1 and p[16]==a:SteamID64()
 and p[17]=='Player 1' and p[18]==false and p[19]==25 and p[20]==200)
now=101;choose(b,10,1,100,255);choose(c,10,1,10,20)
assert(v.GetEndsAt()==106) -- shortened immediately, independent of packet timing
now=101.21;assert(v.Tick()==nil and last(a)[4]==true)
now=102;choose(a,10,1,0,255);assert(v.GetEndsAt()==106 and last(a)[6]==1)
clientPacket=last(a)
-- Same option with changed coordinate replaces, never duplicates.
now=103;choose(a,10,1,5,6);assert(v.GetEndsAt()==106 and last(a)[10]==3)
late=make(7,'humans',true)
sent=#net.sent;choose(late,10,3);assert(#net.sent==sent and not last(late))
assert(v.Tick()==nil)
b.duty=true;now=104;assert(v.Tick()==nil)
assert(last(b)[7]==0 and last(a)[5]==2 and last(a)[10]==2 and v.GetEndsAt()==106)
hook.Run('PlayerDisconnected',c);assert(last(c)[7]==0 and last(a)[5]==1 and last(a)[10]==1)
-- Entity reused for another connection: cannot vote, no stale private packet.
local old=last(a);a.uid=99
choose(a,10,2);assert(last(a)==old and v.GetEndsAt()==106)
now=106;assert(v.Tick()=='small' and v.Tick()==nil and v.GetEndsAt()==0)
assert(not v.Begin(10,30))
-- More than 128 visual stamps, but all real votes count.
players={}
for i=1,130 do make(i,'humans',true) end
now=200;assert(v.Begin(11,30))
net.sent={};local messages=net.messages
for _,p in ipairs(players) do choose(p,11,1,1,255) end
assert(net.messages==messages and v.GetEndsAt()==205 and v._State.options[1].Votes==130)
now=200.21;assert(v.Tick()==nil)
assert(net.messages-messages==1 and #net.sent==130)
local p=last(players[1]);assert(p[5]==130 and p[10]==130 and p[11]==128 and v.GetEndsAt()==205)
''')
# Keep authoritative vote state across script AutoRefresh; no timer reset.
server.execute(SV)
server.execute(r'''
local v=HVM.Round.MapVote
assert(v.GetEndsAt()==205 and v.Tick()==nil)
now=205;assert(v.Tick()=='neutral' and v.GetEndsAt()==0)
players={};now=300;assert(v.Begin(12,30));assert(v.GetEndsAt()==330) -- zero voters, normal timer
now=330;maps.small=false;maps.neutral=false;maps.large=false
assert(v.Tick()==false and v.Tick()==nil and not v.Begin(13,30))
maps.small=true;maps.large=true;maps.neutral=true
players={};a=make(1,'humans',true);b=make(2,'monsters',true)
now=400;assert(v.Begin(13,30))
choose(a,13,2);choose(b,13,1);now=405
assert(v.Tick()=='small') -- deterministic option-order tie
now=500;assert(v.Begin(14,30));phase='active';choose(a,14,1);assert(v.Tick()==false)

-- Global coalescing, including many real players moving their stamp each
-- allowed input. A storm cannot serialize or send one full roster per click.
phase='mapvote'
for _,population in ipairs({32,128}) do
 players={}
 for i=1,population do make(i,i%2==0 and 'monsters' or 'humans',true) end
 now=600+population
 local id=20+population
 assert(v.Begin(id,30))
 local initialNow=now
 local order=v._State.order
 local outsiders=make(population+1,'humans',true)
 local calls,messages=eligibilityCalls,net.messages
 for i=1,500 do choose(outsiders,id,1,i%256,1);choose(players[1],id-1,2,i%256,1) end
 assert(eligibilityCalls==calls and net.messages==messages, 'nonvoter/stale spam must not scan the roster')
 for tick=1,4 do
  -- Arrive just before the next flush, then batch accepted choices.
  now=initialNow+tick*.21-.011
  for i,p in ipairs(players) do choose(p,id,(i%3)+1,(i+tick)%256,tick) end
  local committed=v._State
  assert(committed.cast==population and committed.eligible==population and committed.order==order)
  local callsBefore,sendsBefore=eligibilityCalls,net.messages
  for i=1,500 do choose(players[1],id,1,123,200) end
  assert(eligibilityCalls-callsBefore<=500 and net.messages==sendsBefore)
  assert(committed.voters[players[1]].choice==2 and committed.voters[players[1]].x==1+tick)
  local delivered=#net.sent
  now=initialNow+tick*.21
  assert(v.Tick()==nil)
  -- Only three distinct choices in this fixture; serialize exactly three
  -- packets, each delivered to the corresponding group. Check real wire
  -- positions and private OwnChoice for *every* recipient.
  assert(net.messages-sendsBefore==3 and #net.sent-delivered==population)
  for i=1,population do
   local p=players[i];local snapshot=last(p)
   assert(snapshot[6]==(i%3)+1 and snapshot[5]==population)
   local offset=8;local found=false
   for choice=1,snapshot[7] do
    local stampN=snapshot[offset+3];offset=offset+4
    for _=1,stampN do
     if snapshot[offset]==p:SteamID64() then
      assert(choice==snapshot[6] and snapshot[offset+3]==(i+tick)%256 and snapshot[offset+4]==tick)
      found=true
     end
     offset=offset+5
    end
   end
   assert(found)
  end
 end
 assert(net.messages-messages<=16)
 local pending=v._State
 now=initialNow+1.01
 choose(players[1],id,1,123,200)
 phase='active';assert(v.Tick()==false and not v._State)
 local cleared=net.messages;now=initialNow+2;assert(v.Tick()==nil and net.messages==cleared)
 assert(last(players[1])[7]==0 and not last(outsiders))
 phase='mapvote'
end
''')
print("PASS: approved installed maps only, population order, eligibility/late join, cooldown, stale ID, re-vote, early deadline, disconnect/duty/reuse, capped stamps, reload, deterministic tie, no maps/phase invalidation")

# Feed the captured authoritative wire into the real client decoder.
client=LuaRuntime(unpack_returned_tuples=True)
client.execute(r'''
CLIENT=true SERVER=false
now=102;phase='mapvote'
function CurTime()return now end
function IsValid(p)return p~=nil end
function LocalPlayer()return {SteamID64=function()return '76561197900000001'end}end
HVM={Round={GetState=function()return {Phase=phase}end}}
net={receivers={},read={},writes={},sent=0}
function net.Receive(k,f)net.receivers[k]=f end
function net.ReadUInt(b)return table.remove(net.read,1)end
function net.ReadFloat()return table.remove(net.read,1)end
function net.ReadBool()return table.remove(net.read,1)end
function net.ReadString()return table.remove(net.read,1)end
function net.Start(k)net.writes={k}end
function net.WriteUInt(v,b)assert(v>=0 and v<2^b);net.writes[#net.writes+1]=v end
function net.SendToServer()net.sent=net.sent+1 end
''')
client.execute(CL)
packet=server.globals().clientPacket
client.globals().net.read=client.table_from([packet[i] for i in range(2,len(packet)+1)])
client.execute(r'''
net.receivers['HVM.Round.VoteState']()
local v=HVM.Round.MapVote;local s=v.GetState()
assert(s.VoteID==10 and s.EndsAt==106 and s.AllVoted and s.OwnChoice==1 and s.Eligible==3)
assert(s.Options[1].Votes==3 and #s.Options[1].Stamps==3)
assert(s.OwnX==0 and s.OwnY==1 and s.Options[1].Stamps[2].Team=='monsters')
s.Options[1].Votes=999;s.Options[1].Stamps[1].X=999
assert(v.GetState().Options[1].Votes==3 and v.GetState().OwnX==0)
assert(v.Choose(2,-.5,2));assert(net.writes[2]==10 and net.writes[3]==2 and net.writes[4]==0 and net.writes[5]==255)
assert(v.GetState().OwnChoice==1 and v.GetState().Options[1].Votes==3) -- no prediction
assert(not v.Choose(4,.5,.5) and not v.Choose(1,0/0,.5))
phase='active';assert(not v.Choose(1));phase='mapvote'
now=106;assert(not v.Choose(1))
net.read={9,0,false,0,0,0};net.receivers['HVM.Round.VoteState']();assert(v.GetState())
net.read={10,0,false,0,0,0};net.receivers['HVM.Round.VoteState']();assert(v.GetState()==nil)
assert(not v.Choose(1) and net.sent==1)
''')
print("PASS: paired client/server wire, deep copies, actual own stamps, quantization, no optimistic counters, stale cancel and deadline")
