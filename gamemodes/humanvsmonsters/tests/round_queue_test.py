"""Replacement of retired queue tests: real role lottery and round lifecycle."""
from pathlib import Path
from lupa.lua51 import LuaRuntime
import ast

ROOT=Path(__file__).resolve().parents[1]/"gamemode"
fixtures=ast.parse((Path(__file__).with_name("round_driver_test.py")).read_text("utf-8-sig"))
values={node.targets[0].id:ast.literal_eval(node.value) for node in fixtures.body
        if isinstance(node,ast.Assign) and isinstance(node.targets[0],ast.Name)
        and node.targets[0].id in ("COMMON","DEPENDENCIES")}

def runtime(config=""):
    r=LuaRuntime(unpack_returned_tuples=True)
    r.execute(values["COMMON"])
    r.execute(r"""
    HVM.Config.Rounds.DynamicRounds={Min=2,Max=6}
    HVM.Config.Rounds.Roles={SelectionSeconds=5,RevealSeconds=0,ReadyGraceSeconds=5}
    HVM.Config.Maps.ByName.current.Round.Grace=4.9
    HVM.Config.Rounds.PhaseSeconds.preparation=3
    HVM.Config.Teams={Humans={ID=1},Monsters={ID=2}}
    HVM.Classes.List=function(side)
      return {{ID=side==1 and 'human' or 'monster',Team=side}}
    end
    HVM.Classes.Default=function(side)return HVM.Classes.List(side)[1]end
    local old=HVM.Classes.Get
    HVM.Classes.Get=function(id)if id=='medic' then return {ID='medic',Team=1} end return old(id) end
    local oldmake=make
    function make(...)
      local p=oldmake(...)
      p.HVM_ActiveAbilities=p.HVM_AbilityLoadout or {} -- a genuinely ready warmup body
      function p:SetNW2Int(k,v)self.nw[k]=v end
      function p:GetNW2Bool(k,d)return self.nw[k]==nil and d or self.nw[k]end
      return p
    end
    """)
    r.globals().HVM.Config.MonsterSlots=r.execute((ROOT/"config/gameplay/monster_slots.lua").read_text("utf-8-sig"))
    # Use the actual slot formula, not a fixture duplicate. Keep the fixture's
    # independent failure injection for CanJoin during rollback tests.
    original_can_join=r.globals().HVM.Teams.CanJoin
    r.execute((ROOT/"teams/sv_rules.lua").read_text("utf-8-sig"))
    r.globals().HVM.Teams.CanJoin=original_can_join
    if config:r.execute(config)
    for name in ("sh_round_state.lua","sv_round_state.lua","sv_map_vote.lua","sv_round_results.lua","sv_round_roles.lua","sv_round_roster.lua","sv_round_driver.lua"):
        r.execute((ROOT/"rounds"/name).read_text("utf-8-sig"),name=name)
    r.execute(values["DEPENDENCIES"])
    r.execute(r"""
    local old=HVM.Round.Space.Unlock
    HVM.Round.Space.Unlock=function(p)old(p);p:SetNW2Bool('HVM.Round.Blackout',false);p:SetNW2Bool('HVM.Round.HuntLocked',false)end
    HVM.Round.Space.RecordRisk=function()end
    markerPublished,markerCleared=0,0
    HVM.Round.Space.Advertise=function()markerPublished=markerPublished+1 end
    HVM.Round.Space.ClearMarkers=function()markerCleared=markerCleared+1 end
    function commit_all()for _,p in ipairs(players) do p:Commit() end end
    function selected()
      for p,rec in pairs(HVM.Round.Driver.Records) do if rec.Team==2 and rec.Status~='withdrawn' then return p,rec end end
    end
    function begin(n)
      for i=1,n do make(i,1,false) end
      HVM.Round.Driver.Initialize();tick(100);tick(102);commit_all();tick(102.1)
    end
    function accept_choose(p,nonce)
      local round=HVM.Round
      local rec=round.GetMonsterAssignment(p)
      if not rec or rec.Nonce~=nonce then return false end
      if not rec.SelectionReady and not round.MonsterPickerReady(p,nonce) then return false end
      return round.ChooseAssignedMonster(p,'monster',{},nonce)
    end
    function settle_grace(at)
      local round=HVM.Round
      tick(at);assert(round.GetState().PrepStage=='setup' and propClears==1 and markerPublished==0)
      commit_all();tick(at+.1)
      local reveal=round.GetState();assert(reveal.PrepStage=='reveal' and markerPublished==0 and propClears==1)
      tick(reveal.EndsAt);local state=round.GetState();assert(state.PrepStage=='grace' and markerPublished==1 and propClears==1)
      assert(math.abs(state.EndsAt-now-HVM.Config.Maps.ByName.current.Round.Grace)<.001)
      return state.EndsAt
    end
    function finish_grace()
      local round=HVM.Round;local ending=round.GetState().EndsAt
      tick(ending-.01);assert(round.GetState().PrepStage=='grace')
      tick(ending);assert(round.GetState().PrepStage=='release' and propClears==1)
      commit_all();tick(ending+.1)
      for i=2,32 do if round.GetState().Phase~='preparation' then break end commit_all();tick(ending+i*.1) end
      assert(round.GetState().Phase=='active')
    end
    """)
    return r

r=runtime()
r.execute(r"""
local roles=HVM.Round.Roles
local expected={[0]=0,[1]=0,[2]=1,[5]=1,[6]=1,[7]=1,[8]=2,[11]=2,[12]=2,[13]=3,[17]=3,[32]=6}
for n,k in pairs(expected) do assert(roles.Capacity(n)==k and HVM.Teams.GetMonsterSlotLimit(n)==k) end
for _,n in ipairs({2,5,6,7,8,11,12,13,17,32}) do
 local list={};for i=1,n do list[i]=make(i+100*n,1,false) end
 local k=roles.Capacity(n)
 local seen={}
 for i=1,200 do
   local picks,p=roles.Draw(list,k)
   local count,sum=0,0
   for _,ply in ipairs(list) do
     if picks[ply] then count=count+1 end
     assert(p[ply]>=0 and p[ply]<=1);sum=sum+p[ply]
   end
   assert(count==k and math.abs(sum-k)<1e-8)
 end
end
local a,b,c=make(2001,1,false),make(2002,1,false),make(2003,1,false)
local list={a,b,c}
roles.HasVIP=function(p)return p==a end
local _,chance=roles.Draw(list,1)
assert(chance[a]>chance[b] and chance[b]==chance[c])
roles.Covered[roles.Identity(a)]=true
local picks,prob=roles.Draw(list,2)
assert(not picks[a] and picks[b] and picks[c] and prob[a]==0)
local ra=roles.Get(a);ra.Wait=7
local reconnect=make(2001,1,false)
assert(roles.Get(reconnect)==ra and roles.Get(reconnect).Wait==7)
local botA,botB=make(2004,1,true),make(2005,1,true)
assert(roles.Identity(botA)~=roles.Identity(botB))
""")
print("PASS: role capacity, exact inclusion probabilities, stable identities, VIP weighting and map coverage")

r=runtime()
r.execute(r"""
local round,roles=HVM.Round,HVM.Round.Roles
local a,b,c=make(3,1,false),make(1,1,false),make(2,1,false)
local roster=round.Roster.Ready()
assert(roster[1]==a and roster[2]==b and roster[3]==c)
roles.MarkDeclined(a)
assert(roles.IsLotteryExcluded(a) and not roles.IsIdentityExcluded(roles.Identity(a),true))
assert(not round.Roster.Forecast(false)[a] and round.Roster.Forecast(true)[a])
roles.RecordAbortedDeclines()
assert(not round.Roster.Forecast(true)[a])
roles.Reset()
local draws,original=0,roles.Draw
roles.Draw=function(list,k)
    draws=draws+1
    assert(list[1]==b and list[2]==c and list[3]==a and k==1)
    local predicted=roles.ComputeProbabilities(list,k,false)
    local picks,actual=original(list,k,function() return .37 end)
    for _,p in ipairs(list) do assert(math.abs(predicted[p]-actual[p])<1e-10) end
    return picks,actual
end
round.Driver.Initialize()
tick(100);tick(100.2);assert(draws==0)
tick(102);assert(draws==1 and players[1]==a)
""")
print("PASS: stable draw order without mutating engine roster, refusal boundaries and forecast parity")

r=runtime()
r.execute(r"""
begin(5)
local round=HVM.Round
assert(round.GetState().Phase=='preparation' and round.GetState().PrepStage=='selection' and round.GetState().PlannedRounds==5 and propClears==0 and markerPublished==0)
local p,rec=selected();assert(p and rec.Status=='selecting_monster')
assert(p:Team()==TEAM_SPECTATOR and not p:Alive() and p.obs==OBS_MODE_FIXED and p.target==nil)
assert(p.nw['HVM.Round.Blackout'] and p.nw['HVM.Round.HuntLocked'])
assert(not round.ChooseAssignedMonster(p,'human',{},rec.Nonce))
assert(not round.ChooseAssignedMonster(p,'monster',{},rec.Nonce+1))
assert(accept_choose(p,rec.Nonce))
assert(not round.ChooseAssignedMonster(p,'monster',{},rec.Nonce))
assert(not p:Alive() and p:Team()==TEAM_SPECTATOR)
local human;for _,q in ipairs(players) do if q~=p then human=q;break end end
assert(round.CanInteract(human) and human.HVM_SpawnSerial==1)
settle_grace(102.2);assert(not p:Alive() and human.HVM_SpawnSerial==2)
assert(round.CanInteract(human))
finish_grace()
assert(round.GetState().Phase=='active' and p:Team()==2 and p:Alive())
assert(not p.nw['HVM.Round.Blackout'] and not p.nw['HVM.Round.HuntLocked'])
assert(round.Roles.Covered[round.Roles.Identity(p)] and round.Roles.Get(p).Wait==0)
local other;for _,q in ipairs(players) do if q~=p then other=q;break end end
other.HVM_HumanPreference={Team=1,ClassID='medic',Loadout={}}
assert(round.AdminEndRound());tick(now+.1);assert(round.GetState().Phase=='finished')
tick(round.GetState().EndsAt);assert(p:Team()==1 and other.HVM_ClassID=='medic')
commit_all();tick(now+.1);tick(round.GetState().EndsAt);commit_all();tick(now+.1)
local next=selected();assert(next and next~=p,'covered player selected while unserved candidates remain')
""")
print("PASS: no monster body in grace, private selection nonce, timeout, class preference restore and repeat prevention")

r=runtime("HVM.Config.Rounds.MinPlayers=5")
r.execute(r"""
begin(5)
local round=HVM.Round
local p,rec=selected()
assert(accept_choose(p,rec.Nonce))
for _,q in ipairs(players) do if q~=p then q.valid=false;hook.Run('PlayerDisconnected',q);break end end
tick(107);commit_all();tick(107.1)
assert(round.GetState().Phase=='idle' and round.Driver.Attempted==0)
assert(round.Roles.Get(p).Hunts==0)
""")
print("PASS: insufficient ready roster cancels before scoring or charging role history")

r=runtime()
r.execute(r"""
begin(2)
local round=HVM.Round
local p,rec=selected();assert(rec.Status=='selecting_monster');local nonce=rec.Nonce
local prior=round.Roles.Get(p).Wait
assert(not round.DeclineMonsterAssignment(p,nonce+1))
tick(107)
local q,nextRec=selected();assert(q and q~=p and rec.Status=='waiting_human' and rec.RefusedMonster and rec.Team==1)
assert(not round.ChooseAssignedMonster(p,'monster',{},nonce) and not round.DeclineMonsterAssignment(p,nonce))
assert(not p:Alive() and p.obs==OBS_MODE_FIXED and not p.picker)
assert(accept_choose(q,nextRec.Nonce))
settle_grace(107.1);finish_grace()
assert(p:Team()==1 and p:Alive() and round.GetParticipant(p)==rec and round.Roles.Get(p).Wait==prior and round.Roles.Get(p).Hunts==0)
""")
print("PASS: N2 timeout returns the same human record; single remaining candidate replaces without bonus")

r=runtime()
r.execute(r"""
make(1,1,true);make(2,1,true)
local round=HVM.Round
round.Driver.Initialize();tick(100);tick(102);tick(102.1)
local p,rec=selected();assert(p:IsBot() and rec.Status=='waiting_monster' and rec.Confirmed)
assert(round.GetState().PrepStage=='setup');commit_all();tick(102.2);assert(round.GetState().PrepStage=='reveal');tick(round.GetState().EndsAt);finish_grace()
assert(round.GetState().Phase=='active' and p:Team()==2)
""")
print("PASS: bots auto-confirm valid default class; real humans never auto-confirm")

# Live regression: one real player and four bots, after refusal/replacement
# and after a previous hunt, exactly the final human gets the full reveal.
for refused in (True,False):
    r=runtime("HVM.Config.Rounds.Roles.HumanRevealSeconds=3")
    r.globals().refused=refused
    r.execute(r"""
local round=HVM.Round
local human=make(1,1,false)
for i=2,5 do make(i,1,true) end
round.Driver.Initialize();tick(100)
if not refused then round.Roles.Covered[round.Roles.Identity(human)]=true end
tick(102);commit_all();tick(102.1)
local priorNonce
if refused then
 local selectedPlayer,assignment=selected();assert(selectedPlayer==human and assignment.Status=="selecting_monster" and human.picker)
 priorNonce=assignment.Nonce
 assert(round.DeclineMonsterAssignment(human,priorNonce));assert(not human.picker)
 assert(not round.ChooseAssignedMonster(human,"monster",{},priorNonce))
end
for i=1,25 do
 if round.GetState().PrepStage=="reveal" then break end
 tick(102.1+i*.1);commit_all()
end
local reveal=round.GetState();local record=round.GetParticipant(human)
assert(reveal.Phase=="preparation" and reveal.PrepStage=="reveal" and math.abs(reveal.EndsAt-now-3)<.001)
assert(record and record.Team==1 and record.Status=="alive" and human:Alive() and human:Team()==1 and not human.picker)
assert(human.nw["HVM.Round.Participant"]==true and human.nw["HVM.Round.Team"]==1 and human.nw["HVM.Round.Status"]=="alive")
assert(not human.nw["HVM.Round.Blackout"] and not human.nw["HVM.Round.HuntLocked"])
local bot,botRec=selected();assert(bot:IsBot() and botRec.Team==2 and botRec.Status=="waiting_monster" and not bot:Alive())
assert(bot.nw["HVM.Round.Team"]==2 and bot.nw["HVM.Round.Status"]=="waiting_monster")
assert(markerPublished==0 and not round.GetMonsterAssignment(human))
if priorNonce then assert(not round.ChooseAssignedMonster(human,"monster",{},priorNonce)) end
tick(reveal.EndsAt-.01);assert(round.GetState().PrepStage=="reveal")
tick(reveal.EndsAt);assert(round.GetState().PrepStage=="grace" and markerPublished==1)
""")
print("PASS: one real retained/refused human and four bots, final replicated role, no stale assignment, uninterrupted 3s reveal before grace")

for leaving_side,expected in ((1,'idle'),(2,'active')):
    r=runtime()
    r.globals().leavingSide=leaving_side
    r.globals().expected=expected
    r.execute(r"""
begin(8)
local round=HVM.Round
local initialMonsters=0
for _,rec in pairs(round.Driver.Records) do if rec.Team==2 then initialMonsters=initialMonsters+1 end end
assert(initialMonsters==2 and round.Roles.Capacity(8)==2 and round.Roles.Capacity(7)==1)
local removed=false
for p,rec in pairs(round.Driver.Records) do
 if not removed and rec.Team==leavingSide then
   removed=true;p.valid=false;hook.Run('PlayerDisconnected',p)
 elseif rec.Team==2 then
   assert(accept_choose(p,rec.Nonce))
 end
end
assert(removed)
if expected=='active' then settle_grace(103);finish_grace() else tick(103);commit_all() end
assert(round.GetState().Phase==expected,round.GetState().Phase)
if expected=='active' then
 local monsters=0; for _,rec in pairs(round.Driver.Records) do if rec.Status=='alive' and rec.Team==2 then monsters=monsters+1 end end
 assert(monsters==1)
end
""")
print("PASS: disconnect at capacity boundary 8→7, excessive monsters cancel and adequate remaining monster proceeds")

# Real SQLite migration from the old player schema, preserving historic values.
import sqlite3
db=sqlite3.connect(':memory:',isolation_level=None)
db.execute('CREATE TABLE hvm_player_stats (steam_id VARCHAR(20) PRIMARY KEY NOT NULL, play_seconds INTEGER DEFAULT 0, kills INTEGER DEFAULT 0, deaths INTEGER DEFAULT 0, human_selections INTEGER DEFAULT 0, monster_selections INTEGER DEFAULT 0)')
db.execute("INSERT INTO hvm_player_stats(steam_id,kills) VALUES('76561198000000001',9)")
r=LuaRuntime(unpack_returned_tuples=True)
def query(statement):
    cursor=db.execute(statement)
    if cursor.description is None:return None
    keys=[x[0] for x in cursor.description]
    return r.table_from([r.table_from(dict(zip(keys,row))) for row in cursor.fetchall()])
r.globals().py_query=query
r.execute(r"""
HVM={Config={Storage={Backend='sqlite'}}}
function isstring(x)return type(x)=='string'end
sql={Query=function(statement)return py_query(statement) end,SQLStr=function(x)return "'"..x.."'"end,LastError=function()return 'test' end}
""")
for name in ('storage/sv_storage.lua','storage/sv_sqlite.lua'):
    r.execute((ROOT/name).read_text('utf-8-sig'))
r.execute(r"""
local id='76561198000000001'
HVM.Storage.Init(function(ok)assert(ok)end)
HVM.Storage.Init(function(ok)assert(ok)end)
HVM.Storage.Load(id,function(ok,b)assert(ok and b.kills==9 and b.xp==0 and b.role_opportunities==0)end)
HVM.Storage.AddDelta(id,{xp=50,role_opportunities=4,role_monster_hunts=1,role_wait_reset_total=3},function(ok)assert(ok)end)
HVM.Storage.Load(id,function(ok,b) assert(ok and b.kills==9 and b.xp==50 and b.role_opportunities-b.role_wait_reset_total==1 and b.role_monster_hunts==1)end)
""")
print("PASS: idempotent old-schema migration, historic kills and persistent risk XP/history")

for forced,missingRun in ((False,False),(True,False),(False,True)):
    r=runtime()
    r.globals().forced=forced
    r.globals().missingRun=missingRun
    r.execute(r"""
HVM.Stats={Add=function(p,field,amount)if field=='xp' then p.xp=(p.xp or 0)+amount end end,
 RoundStarted=function(records)if not missingRun then for _,rec in pairs(records) do rec.HVMStatsRun={Competitive=true} end end end}
HVM.Round.Space.RecordRisk=function(m,records)
 for p,rec in pairs(records) do if rec.Team==1 then rec.Risk=true end end
end
begin(2)
local round=HVM.Round
local p,rec=selected();assert(accept_choose(p,rec.Nonce))
settle_grace(103);finish_grace()
local human; for _,q in ipairs(players) do if q~=p then human=q end end
if forced then assert(round.AdminEndRound()) end
tick(round.GetState().EndsAt)
assert(round.GetState().Phase=='finished')
assert(not human.xp and (round.GetParticipant(human).RiskSurvived==true)==(not forced and not missingRun))
assert(not p.xp)
tick(now+.1);assert(not human.xp and (round.GetParticipant(human).RiskSurvived==true)==(not forced and not missingRun))
""")
print("PASS: driver marks natural competitive risk exactly once without direct XP credit; forced and missing runs denied")

# A removed human class must never resurrect the previous monster role.
r=runtime()
r.execute(r"""
begin(2)
local round=HVM.Round
local p,rec=selected();assert(accept_choose(p,rec.Nonce))
settle_grace(103);finish_grace()
p.HVM_HumanPreference={Team=1,ClassID='medic',Loadout={}}
local original=HVM.Classes.IsAvailable
HVM.Classes.IsAvailable=function(c)return c and c.ID~='medic' and original(c) end
assert(round.AdminEndRound());tick(now+.1);tick(round.GetState().EndsAt)
assert(p:Team()==TEAM_UNASSIGNED and p.HVM_ClassID==nil and p.picker and not p.HVM_HasChosenTeam)
""")
print("PASS: invalidated human preference opens fresh human picker, never restores monster")

# The actual selection window begins when the client finishes reveal.
r=runtime("HVM.Config.Rounds.Roles={SelectionSeconds=30,RevealSeconds=1.5,ReadyGraceSeconds=5};HVM.Config.Maps.ByName.current.Round.Grace=3")
r.execute(r"""
begin(2)
local round=HVM.Round
local p,rec=selected()
assert(math.abs(rec.SelectionHardEnds-138.5)<.001 and rec.SelectionEnds==rec.EntryEnds and rec.EntryEnds==108.5)
assert(not round.ChooseAssignedMonster(p,'monster',{},rec.Nonce))
assert(not round.MonsterPickerReady(p,rec.Nonce+1))
tick(104)
assert(round.MonsterPickerReady(p,rec.Nonce) and rec.SelectionEnds==134)
assert(not round.MonsterPickerReady(p,rec.Nonce) and rec.SelectionEnds==134)
tick(104.1);assert(round.GetState().EndsAt==134)
tick(133);assert(round.GetState().Phase=='preparation' and p:Team()==TEAM_SPECTATOR and not p:Alive())
assert(accept_choose(p,rec.Nonce))
settle_grace(133.1);finish_grace()
assert(round.GetState().Phase=='active')
""")
print("PASS: reveal-aware full 30s selection; nonce replay cannot extend; short grace waits safely")

r=runtime("HVM.Config.Rounds.Roles={SelectionSeconds=30,RevealSeconds=1.5,ReadyGraceSeconds=5};HVM.Config.Maps.ByName.current.Round.Grace=3")
r.execute(r"""
begin(2)
local round=HVM.Round
local p,rec=selected()
tick(108.4);assert(p:Team()==TEAM_SPECTATOR and not p:Alive())
local nonce=rec.Nonce;tick(108.5)
local q,nextRec=selected();assert(q and q~=p and rec.Status=='waiting_human' and not round.MonsterPickerReady(p,nonce))
tick(nextRec.SelectionHardEnds);commit_all();assert(round.GetState().Phase=='idle' and p:Team()==1 and q:Team()==1)
""")
print("PASS: missing READY cannot stall hard-capped preparation")

# Cancel while the assigned client never received the preparation snapshot.
r=runtime("HVM.Config.Rounds.MinPlayers=2")
r.execute(r"""
begin(2)
local round=HVM.Round
local p,rec=selected();assert(p.picker and rec.Status=='selecting_monster')
for _,q in ipairs(players) do if q~=p then q.valid=false;hook.Run('PlayerDisconnected',q)end end
tick(103);tick(107);tick(107.1)
assert(round.GetState().Phase=='idle' and p:Team()==1 and p.picker==false)
""")
print("PASS: canceled preparation sends assigned picker closure before human restore")

# Three real players: first AFK declines, one replacement wave, no free role debt.
r=runtime()
r.execute(r"""
begin(3)
local round=HVM.Round
local p,rec=selected();local oldNonce=rec.Nonce;local oldHunts=round.Roles.Get(p).Hunts
local oldWait=round.Roles.Get(p).Wait
assert(round.GetState().Phase=='preparation')
tick(107)
local q,nextRec=selected()
assert(q and q~=p and nextRec.Nonce~=oldNonce and round.Driver.Replacements==1)
assert(p:Team()==TEAM_SPECTATOR and not p:Alive() and rec.Status=='waiting_human' and p.nw['HVM.Round.Blackout'])
assert(round.Roles.IsDeclined(p) and round.Roles.Get(p).Hunts==oldHunts and round.Roles.Get(p).Wait==oldWait)
assert(round.GetParticipant(p)==rec and not round.ChooseAssignedMonster(q,'monster',{},oldNonce))
p.obs=OBS_MODE_CHASE;p.target=q;tick(107.01);assert(p.obs==OBS_MODE_FIXED and p.target==nil)
assert(accept_choose(q,nextRec.Nonce))
assert(not round.ChooseAssignedMonster(q,'monster',{},nextRec.Nonce))
assert(propClears==0 and markerPublished==0)
settle_grace(107.1);finish_grace()
assert(round.GetState().Phase=='active' and q:Team()==2 and p:Team()==1 and p:Alive())
assert(round.Roles.Get(p).Hunts==oldHunts and round.Roles.Get(p).Wait==oldWait and not round.Roles.Covered[round.Roles.Identity(p)])
assert(round.GetParticipant(p).Status=='alive' and round.CanInteract(p))
maps.nextmap=false;assert(round.AdminEndMatch());tick(now+.05);tick(round.GetState().EndsAt)
assert(round.GetState().Phase=='idle' and not round.Roles.IsDeclined(p) and p:Team()==1)
assert(not p.nw['HVM.Round.Blackout'] and not p.nw['HVM.Round.HuntLocked'])
""")
print("PASS: timeout human return, replacement with fresh nonce, no fairness bonus or gate after reset")

r=runtime()
r.execute(r"""
begin(4)
local round=HVM.Round
local first,rec=selected();tick(107)
local second,secondRec=selected();assert(second and second~=first and round.Driver.Replacements==1)
assert(secondRec.SelectionHardEnds<=round.Driver.ReplacementHardEnds and secondRec.EntryEnds<secondRec.SelectionHardEnds)
tick(secondRec.SelectionHardEnds);commit_all()
assert(round.GetState().Phase=='idle' and first:Team()==1 and second:Team()==1 and round.Driver.Replacements==1)
assert(round.Roles.Get(first).Hunts==0 and round.Roles.Get(second).Hunts==0 and round.Driver.Attempted==0)
local backoff=round.Driver.RetryNotBefore;assert(backoff>now)
tick(now+.1);assert(round.GetState().Phase=='idle')
""")
print("PASS: second AFK cannot start a second replacement wave or endless immediate retries")

for exit_mode in ('disconnect','duty'):
    r=runtime()
    r.globals().exitMode=exit_mode
    r.execute(r"""
begin(3)
local round=HVM.Round
local p,rec=selected();local uid=p:UserID();assert(rec.Status=='selecting_monster')
if exitMode=='disconnect' then p.valid=false;hook.Run('PlayerDisconnected',p)
else p.duty=true;p:SetTeam(3) end
local reconnect=make(uid,1,false)
assert(round.Roles.IsDeclined(reconnect) and not round.Roles.Covered[round.Roles.Identity(reconnect)] and round.Roles.Get(reconnect).Hunts==0)
""")
print("PASS: unconfirmed disconnect or duty preserves stable-identity consent gate")

r=runtime()
r.execute(r"""
begin(2)
local round=HVM.Round
local p,rec=selected()
local oldGet=HVM.Classes.Get
HVM.Classes.Get=function(id)if id=='alternate' then return {ID='alternate',Team=2} end return oldGet(id) end
HVM.Classes.List=function(side)return side==2 and {{ID='monster',Team=2},{ID='alternate',Team=2}} or {{ID='human',Team=1}}end
assert(accept_choose(p,rec.Nonce))
p.spawnFail=true;local ends=settle_grace(103);tick(ends);tick(ends+.1);tick(ends+.2)
assert(rec.ClassID=='monster' and rec.Retried and round.GetState().Phase=='idle')
assert(not round.Roles.IsDeclined(p) and round.Roles.Get(p).Hunts==0)
""")
print("PASS: confirmed real class spawn failure retries only the same choice, never silently alternate")

# A slow picker and an immediate confirmation get exactly the same 20s grace.
for chosen_at in (102.2,131.9):
    r=runtime("HVM.Config.Rounds.Roles={SelectionSeconds=30,RevealSeconds=0,ReadyGraceSeconds=5};HVM.Config.Maps.ByName.current.Round.Grace=20")
    r.globals().chosenAt=chosen_at
    r.execute(r"""
begin(2)
local round=HVM.Round;local p,rec=selected()
local human;for _,q in ipairs(players) do if q~=p then human=q;break end end
assert(propClears==0 and human.HVM_SpawnSerial==1 and round.CanInteract(human))
assert(round.MonsterPickerReady(p,rec.Nonce));tick(chosenAt);assert(round.GetState().PrepStage=='selection' and propClears==0 and markerPublished==0)
assert(accept_choose(p,rec.Nonce))
local ending=settle_grace(chosenAt+.01)
assert(human.HVM_SpawnSerial==2 and ending-now==20)
tick(ending-.01);assert(round.CanInteract(human));now=ending;assert(not round.CanInteract(human))
local locked,look=round.GetInputLock(human);assert(not locked and not look)
local cmd=command(human);assert(not cmd.move and cmd.kept==IN_FORWARD+IN_JUMP and cmd.impulse==0)
tick(ending);assert(round.GetState().PrepStage=='release' and not round.CanInteract(human) and p.pendingSerial)
commit_all();tick(ending+.1);assert(round.GetState().Phase=='active' and round.CanInteract(human) and propClears==1)
""")
print("PASS: equal fixed 20s grace after fast/late selection, practice clear once, release lock")

r=runtime()
r.execute(r"""
begin(3)
local round=HVM.Round;local p,rec=selected()
local human;for _,q in ipairs(players) do if q~=p then human=q;break end end
assert(accept_choose(p,rec.Nonce));human.spawnFail=true
tick(103);commit_all();tick(103.1)
assert(round.GetState().Phase=='idle' and round.Driver.Attempted==0 and round.Roles.Get(p).Hunts==0 and markerPublished==0)
""")
print("PASS: human body setup failure cancels before grace and role/stat charge")

for n in (5,8):
    r=runtime()
    r.globals().population=n
    r.execute(r"""
HVM.Storage=HVM.Storage or {};HVM.Storage.ValidIdentity=function(id)return type(id)=="string" and #id==17 end
local function add(p,key,amount)p.stats=p.stats or {};p.stats[key]=(p.stats[key] or 0)+(amount or 1) end
HVM.Stats={Add=add,Cached=function()return {role_opportunities=0,role_wait_reset_total=0,role_monster_hunts=0} end,
 EnsureRoleBaseline=function()return true end,ReleaseRoleBaseline=function()end,
 AddByID=function(id,key,amt)for _,p in ipairs(players) do if p:SteamID64()==id then add(p,key,amt);return true end end end}
begin(population)
local round=HVM.Round;local p,record=selected();local identity=round.Roles.Identity(p)
p.HVM_HumanPreference={Team=1,ClassID='unavailable',Loadout={}}
local nonce=record.Nonce;round.Roles.Get(p).Wait=4
assert(round.DeclineMonsterAssignment(p,nonce) and not round.DeclineMonsterAssignment(p,nonce))
assert(record.Status=='waiting_human' and record.ClassID=='human' and round.Roles.IsDeclined(p))
for q,rec in pairs(round.Driver.Records) do if rec.Status=='selecting_monster' then assert(accept_choose(q,rec.Nonce)) end end
tick(103);assert(record.Status=='waiting_human' and round.Driver.Replacements==1)
for q,rec in pairs(round.Driver.Records) do if rec.Status=='selecting_monster' then assert(round.Roles.Identity(q)~=identity and accept_choose(q,rec.Nonce)) end end
settle_grace(103.1);finish_grace();assert(p:Team()==1 and p:Alive() and round.Roles.Get(p).Wait==4 and round.Roles.Get(p).Hunts==0)
assert(p.stats.role_opportunities==1 and p.stats.role_wait_reset_total==1 and not p.stats.role_monster_hunts)
local m=0;for _,rec in pairs(round.Driver.Records) do if rec.Team==2 and rec.Status=='alive' then m=m+1 end end
assert(m==round.Roles.Capacity(population))
""")
print("PASS: explicit refusal N5/N8, fallback class, stable-ID replacement exclusion and persisted no-bonus history")

r=runtime()
r.execute(r"""
local first,second,bot=make(1,1,false),make(2,1,false),make(3,1,true)
local round=HVM.Round
round.Driver.Initialize();tick(100);tick(102);commit_all();tick(102.1)
local a,rec=selected();assert(a~=bot)
tick(rec.SelectionEnds);local b,recB=selected();assert(b~=a and b~=bot)
tick(recB.SelectionEnds);commit_all()
assert(round.GetState().Phase=='idle' and round.Roles.IsLotteryExcluded(a) and round.Roles.IsLotteryExcluded(b))
assert(a:Team()==1 and b:Team()==1)
tick(round.Driver.RetryNotBefore);tick(round.GetState().EndsAt);commit_all();tick(now+.1)
local c,recC=selected();assert(c==bot and recC.Confirmed)
assert(round.Roles.IsLotteryExcluded(a) and round.Roles.IsLotteryExcluded(b))
local ends
if round.GetState().PrepStage=="setup" then
    commit_all();tick(now+.1);tick(round.GetState().EndsAt);ends=round.GetState().EndsAt
else ends=settle_grace(now+.1) end
tick(ends);commit_all();tick(ends+.1)
assert(round.GetState().Phase=='active' and round.Roles.Get(a).Wait==0 and round.Roles.Get(b).Wait==0)
round.Roles.ConfirmHumanReady(a);assert(not round.Roles.IsLotteryExcluded(a) and round.Roles.IsLotteryExcluded(b))
""")
print("PASS: canceled two-AFK attempt excludes both from next lottery; eligible bot starts hunt, no bonus and explicit fresh readiness restores eligibility")

r=runtime()
r.execute(r"""
begin(2)
local round=HVM.Round
local p,rec=selected()
assert(accept_choose(p,rec.Nonce))
local ends=settle_grace(103);tick(ends)
assert(rec.Status=='spawning')
p.duty=true;p:SetTeam(3);assert(rec.Status=='withdrawn')
p.duty=false;round.QueueDutyReturn(p,{teamID=1,classID='human',loadout={}})
tick(ends+.1)
assert(round.GetState().Phase=='idle' and not rec.Retried and not rec.RetryEligible and p:Team()==1)
""")
print("PASS: confirmed monster duty excursion during pending release cannot trigger internal spawn retry")

for n in (20,128):
    r=runtime()
    r.globals().population=n
    r.execute(r"""
begin(population)
local round=HVM.Round;local k=round.Roles.Capacity(population)
local picked={}
for q,rec in pairs(round.Driver.Records) do
  if rec.Status=='selecting_monster' then assert(accept_choose(q,rec.Nonce));picked[#picked+1]=rec end
end
assert(#picked==k)
table.sort(picked,function(a,b)return a.UserID<b.UserID end)
local ends=settle_grace(103)
local clearAtStart=markerCleared
for i=1,k do
    tick(ends+(i-1)*.1)
    local materializing=0
    for _,rec in ipairs(picked) do if rec.Status=='spawning' or rec.Status=='alive' then materializing=materializing+1 end end
    assert(materializing==i and picked[i].Status=='spawning' and round.GetState().PrepStage=='release')
    assert(markerCleared==clearAtStart)
    commit_all()
end
tick(ends+k*.1)
assert(round.GetState().Phase=='active' and markerCleared==clearAtStart+1)
""")
print("PASS: release queue 20/128 players starts one validated monster per tick; exact capacity, markers remain until ACTIVE")

r=runtime()
r.execute(r"""
begin(2)
local round=HVM.Round;local p,rec=selected()
assert(accept_choose(p,rec.Nonce));local ends=settle_grace(103);tick(ends)
assert(rec.Status=='spawning' and not round.FailCommittedSpawn(p,rec.ExpectedSerial+1,2))
assert(round.FailCommittedSpawn(p,rec.ExpectedSerial,2) and rec.RetryEligible and rec.Status=='withdrawn')
tick(ends+.1);assert(rec.Retried and rec.Status=='spawning')
commit_all();tick(ends+.2);assert(round.GetState().Phase=='active' and p:Team()==2)
assert(not round.FailCommittedSpawn(p,rec.ExpectedSerial,2))
""")
print("PASS: internal committed provider failure authenticates exact serial and receives only one same-choice retry")

r=runtime()
r.execute(r"""
local round=HVM.Round;local a,b,c=make(1,1,false),make(2,1,false),make(3,1,true)
round.Driver.Initialize();tick(100);tick(101)
local q=round.ProfileChance(a)
assert(q.state=='estimate' and q.percent==50 and round.ProfileChance(b).percent==50 and round.ProfileChance(c).percent==0)
local old=math.random;math.random=function()error('forecast must never call RNG')end
for i=1,100 do assert(round.ProfileChance(a).percent==50) end
local p=round.Roles.ComputeProbabilities({a,b,c},1)
assert(p[a]==.5 and p[b]==.5 and p[c]==0)
math.random=old
tick(102);local selectedP,rec=selected()
assert(round.ProfileChance(selectedP).state=='assigned' and round.ProfileChance(selectedP).percent==100)
assert(accept_choose(selectedP,rec.Nonce));settle_grace(103);finish_grace();tick(now+.1)
assert(round.ProfileChance(selectedP).state=='estimate' and round.ProfileChance(selectedP).percent==0)
""")
print("PASS: cached next-round chance shares exact draw probabilities without RNG, assigned and covered states")

r=runtime("HVM.Config.Rounds.Enabled=false")
r.execute(r"""
local round=HVM.Round
local former=make(1,2,false);local human=make(2,1,false)
former.HVM_HumanPreference={Team=1,ClassID='human',Loadout={}}
local serial=human.HVM_SpawnSerial
round.Driver.Initialize();tick(100)
assert(not round.UsesRoleLottery() and teamSetups==0 and former:Team()==2)
HVM.Config.Rounds.Enabled=true;tick(101);commit_all();tick(101.1)
assert(round.UsesRoleLottery() and teamSetups==1 and former:Team()==1 and human.HVM_SpawnSerial==serial)
assert(former.HVM_ClassID=='human' and round.GetState().Phase=='warmup')
HVM.Config.Rounds.Automatic=false;tick(101.2)
assert(not round.UsesRoleLottery() and round.GetState().Phase=='idle')
assert(round.Begin(3) and round.CanChoose(human));assert(round.SetPhase('preparation',3) and not round.CanChoose(human))
HVM.Config.Rounds.Automatic=true;tick(102);assert(teamSetups==1)
""")
print("PASS: free-mode enable migrates free monsters to saved humans, preserves living humans, installs spectator once, manual lock denies class changes")

r=runtime("HVM.Config.Rounds.CountBots=false")
r.execute(r"""
local h1,h2,bot=make(1,1,false),make(2,1,false),make(3,1,true)
local nonready=make(4,1,false);nonready.HVM_ActiveAbilities={'invalid'}
local round=HVM.Round;round.Driver.Initialize();tick(100);tick(102);tick(102.1)
local p,rec=selected();assert(p==h1 or p==h2)
assert(not round.GetParticipant(bot) and not round.GetParticipant(nonready))
for _,q in ipairs({bot,nonready}) do
    assert(not q:Alive() and q:Team()==TEAM_SPECTATOR and q.nodraw and q.notsolid and q.HVM_RoundQueuedJoin)
end
assert(accept_choose(p,rec.Nonce));settle_grace(103);finish_grace()
for _,q in ipairs({bot,nonready}) do assert(round.CanFreeObserve(q) and not round.CanCombat(q) and not round.CanInteract(q)) end
maps.nextmap=false;assert(round.AdminEndRound());tick(now+.1);tick(round.GetState().EndsAt);commit_all()
assert(bot.HVM_RoundQueuedJoin and not bot:Alive() and not round.GetParticipant(bot))
assert(not nonready.HVM_RoundQueuedJoin and nonready:Team()==1)
HVM.Config.Rounds.CountBots=true;tick(now+.1);commit_all()
assert(not bot.HVM_RoundQueuedJoin and bot:Team()==1 and bot:Alive())
""")
print("PASS: excluded bot/nonready playable bodies quarantined without combat/score, return only at eligible boundary")

# SAM policy mocks model authority without teleport/movement/death side effects.
r=runtime()
r.execute(r"""
local round=HVM.Round
HVM.AdminDuty.IsRestricted=function(p)return p.jailed==true or p.frozen==true end
HVM.AdminDuty.IsJailed=function(p)return p.jailed==true end
HVM.AdminDuty.IsFrozen=function(p)return p.frozen==true end
HVM.AdminDuty.SuspendRoundRestricted=function(p)p.suspended=(p.suspended or 0)+1 end
local locked=make(1,1,false);locked.jailed=true
local a,b=make(2,1,false),make(3,1,false)
local initialSerial=locked.HVM_SpawnSerial
round.Driver.Initialize();tick(100);tick(102);tick(102.1)
assert(not round.GetParticipant(locked) and locked:Alive() and locked:Team()==1 and locked.obs==nil and locked.HVM_SpawnSerial==initialSerial)
assert(not round.CanChoose(locked) and not round.CanInteract(locked) and not round.CanCombat(locked) and round.BlockDamage(a,locked))
local p,rec=selected();assert(p~=locked)
p.frozen=true;local before=p.HVM_SpawnSerial
assert(not round.MonsterPickerReady(p,rec.Nonce) and not round.ChooseAssignedMonster(p,'monster',{},rec.Nonce))
round.OnRestrictionChanged(p,true,false,true)
assert(rec.Status=='withdrawn' and p.HVM_RoundRestrictedReturn and p.suspended==1 and not rec.RetryEligible and p:Team()==TEAM_SPECTATOR)
assert(not round.DeclineMonsterAssignment(p,rec.Nonce))
tick(103);commit_all();assert(round.GetState().Phase=='idle' and p.HVM_RoundRestrictedReturn and p.HVM_SpawnSerial==before+1)
assert(p:Team()==TEAM_SPECTATOR and not p:Alive()) -- existing wait, no new spectator/kill
p.frozen=false;assert(round.OnRestrictionChanged(p,false,false,false));tick(104);commit_all()
assert(p:Team()==1 and p:Alive())
locked.jailed=false;round.OnRestrictionChanged(locked,false,false,false)
""")
print("PASS: restricted ready players never selected, pending monster freeze withdraws without spawn/teleport, release restores human boundary")

r=runtime()
r.execute(r"""
local round=HVM.Round
HVM.AdminDuty.IsRestricted=function(p)return p.jailed==true or p.frozen==true end
HVM.AdminDuty.IsJailed=function(p)return p.jailed==true end
HVM.AdminDuty.IsFrozen=function(p)return p.frozen==true end
HVM.AdminDuty.SuspendRoundRestricted=function(p)p.suspended=(p.suspended or 0)+1 end
begin(3)
local p,rec=selected();assert(accept_choose(p,rec.Nonce))
local ends=settle_grace(103);tick(ends)
p.jailed=true;round.OnRestrictionChanged(p,true,true,false)
assert(rec.Status=='withdrawn' and not rec.RetryEligible and p.suspended==1 and p.HVM_RoundRestrictedReturn)
local serial=p.HVM_SpawnSerial;p:Commit();tick(ends+.1)
assert(round.GetState().Phase=='idle' and p.HVM_SpawnSerial==serial and not rec.Retried)
p.jailed=false;round.OnRestrictionChanged(p,false,false,false);tick(now+.1);commit_all()
assert(p:Team()==1 and p:Alive())
""")
print("PASS: jail during pending release invalidates body serial, no retry/respawn, human restoration only after release")

r=runtime()
r.execute(r"""
local round=HVM.Round
HVM.AdminDuty.IsRestricted=function(p)return p.jailed==true or p.frozen==true end
HVM.AdminDuty.IsJailed=function(p)return p.jailed==true end
HVM.AdminDuty.IsFrozen=function(p)return p.frozen==true end
HVM.AdminDuty.SuspendRoundRestricted=function(p)p.suspended=(p.suspended or 0)+1 end
begin(3)
local p,rec=selected();assert(accept_choose(p,rec.Nonce));settle_grace(103);finish_grace()
local human;for _,q in ipairs(players) do if q~=p then human=q;break end end
local serial=p.HVM_SpawnSerial;p.frozen=true
assert(round.OnRestrictionChanged(p,true,false,true) and not round.CanCombat(p) and not round.CanInteract(p))
assert(round.GetParticipant(p)==rec and rec.Status=='alive' and p:Alive() and p.HVM_SpawnSerial==serial and not p.suspended)
p.frozen=false;assert(round.OnRestrictionChanged(p,false,false,false) and round.CanCombat(p))
human.jailed=true;round.OnRestrictionChanged(human,true,true,false)
assert(not round.GetParticipant(human) and human.HVM_RoundRestrictedReturn and human.suspended==1)
human.jailed=false;assert(round.OnRestrictionChanged(human,false,false,false))
assert(round.CanFreeObserve(human) and not round.GetParticipant(human) and not round.CanCombat(human))
p.frozen=true;round.OnRestrictionChanged(p,true,false,true);assert(round.AdminEndRound());tick(now+.1);tick(round.GetState().EndsAt)
assert(p.HVM_RoundRestrictedReturn and p.suspended==1 and p.HVM_SpawnSerial==serial+1)
p.frozen=false;round.OnRestrictionChanged(p,false,false,false);tick(now+.1);commit_all()
assert(p:Team()==1 and p:Alive())
""")
print("PASS: ACTIVE freeze keeps exact body, unfreeze resumes it, jail exits participation, frozen boundary defers until SAM releases")

for allow,allowXP in ((False,False),(True,False),(True,True)):
    r=runtime()
    r.globals().allowBots=allow
    r.globals().allowXP=allowXP
    r.globals().HVM.Config.Progression=r.execute((ROOT.parent/"tests/fixtures/progression.lua").read_text("utf-8-sig"))
    r.execute(r"""
function SysTime()return now end
timer.Create=function()end
concommand={Add=function()end}
HVM.Config.Progression.RecordBotRounds=allowBots;HVM.Config.Progression.RewardBotRounds=allowXP
for key,reward in pairs(HVM.Config.Progression.Rewards) do if key~="RiskSurvived" then reward.Rate=0 end end
""")
    r.execute((ROOT/'storage/sv_storage.lua').read_text('utf-8-sig'))
    r.execute((ROOT/'players/sv_progression.lua').read_text('utf-8-sig'))
    r.execute((ROOT/'players/sv_stats.lua').read_text('utf-8-sig'))
    r.execute(r"""
local round=HVM.Round
local a,b=make(1,1,false),make(2,1,false);make(3,1,true)
for _,q in ipairs({a,b}) do local record=HVM.Stats.Track(q);record.Base={} end
round.Space.RecordRisk=function(m,records)for p,rec in pairs(records) do
    if rec.Team==1 and not p:IsBot() then rec.Risk=true end
end end
round.Driver.Initialize();tick(100);tick(102);tick(102.1)
local p,rec=selected();assert(not p:IsBot() and accept_choose(p,rec.Nonce))
settle_grace(103);finish_grace()
local human;for _,q in ipairs(players) do if q~=p and not q:IsBot() then human=q end end
assert(round.GetParticipant(human).HVMStatsRun.Competitive==allowBots)
tick(round.GetState().EndsAt)
local record=HVM.Stats.Records[human:SteamID64()]
assert(record and (record.Pending.xp or 0)==(allowBots and allowXP and HVM.Config.Progression.Rewards.RiskSurvived.Rate or 0), "allow="..tostring(allowBots).." actual="..tostring(record and record.Pending.xp).." risk="..tostring(round.GetParticipant(human) and round.GetParticipant(human).Risk).." status="..tostring(round.GetParticipant(human) and round.GetParticipant(human).Status))
""")
print("PASS: actual Stats.RoundStarted competitive marker denies mixed-bot risk XP unless both flags allow; exact synthetic config reward without activity")

r=runtime()
r.execute(r"""
local round=HVM.Round
HVM.AdminDuty.IsRestricted=function(p)return p.jailed==true end
HVM.AdminDuty.IsJailed=function(p)return p.jailed==true end
HVM.AdminDuty.SuspendRoundRestricted=function()end
begin(3)
local p,rec=selected();assert(accept_choose(p,rec.Nonce));settle_grace(103);finish_grace()
local human;for _,q in ipairs(players) do if q~=p then human=q;break end end
human.jailed=true;round.OnRestrictionChanged(human,true,true,false)
tick(round.GetState().EndsAt)
assert(round.GetState().Phase=="finished" and round.GetState().PlannedRounds==2 and not round.Driver.LastFinal)
""")
print("PASS: restricted participant excluded from remaining dynamic match coverage")

for mode,active in (("round",False),("round",True),("match",True),("promote",True)):
    r=runtime()
    r.globals().mode=mode
    r.globals().qualified=active
    r.globals().HVM.Config.Progression=r.execute((ROOT.parent/"tests/fixtures/progression.lua").read_text("utf-8-sig"))
    r.execute(r"""
function SysTime()return now end
timer.Create=function()end
concommand={Add=function()end}
HVM.Config.Progression.MatchMinRounds=1
""")
    r.execute((ROOT/'storage/sv_storage.lua').read_text('utf-8-sig'))
    r.execute((ROOT/'players/sv_progression.lua').read_text('utf-8-sig'))
    r.execute((ROOT/'players/sv_stats.lua').read_text('utf-8-sig'))
    r.execute((ROOT/'rounds/sv_round_metrics.lua').read_text('utf-8-sig'))
    r.execute(r"""
local round=HVM.Round
local a,b=make(1,1,false),make(2,1,false)
for _,q in ipairs({a,b}) do local record=HVM.Stats.Track(q);record.Base={} end
round.Space.RecordRisk=function(m,records)for p,rec in pairs(records) do if rec.Team==1 then rec.Risk=true end end end
round.Driver.Initialize();tick(100);tick(102);tick(102.1)
local monster,rec=selected();assert(accept_choose(monster,rec.Nonce))
settle_grace(103);finish_grace()
local human=monster==a and b or a
if qualified then round.RecordDamage(human,monster,10) end
if mode=="match" then assert(round.AdminEndMatch()) else assert(round.AdminEndRound()) end
tick(now+.1);assert(round.GetState().Phase=="finished")
local record=HVM.Stats.Records[human:SteamID64()]
local hrec=round.GetParticipant(human)
assert(record.Pending.human_rounds_won==1 and hrec.HVMStatsRun.Finalized and not hrec.RiskSurvived)
assert(((hrec.XPAward or 0)>0)==qualified)
if not qualified then assert((record.Pending.xp or 0)==0) end
local xp=record.Pending.xp or 0
if mode=="promote" then
    assert(round.AdminEndMatch())
    assert(record.Pending.human_rounds_won==1 and record.Pending.matches_won==1)
    assert((record.Pending.xp or 0)>=xp and not round.AdminEndMatch())
elseif mode=="match" then
    assert(record.Pending.matches_won==1)
else assert(not record.Pending.matches_won) end
local old=record.Pending.xp or 0;tick(now+.1)
assert(record.Pending.human_rounds_won==1 and (record.Pending.xp or 0)==old)
""")
print("PASS: actual manual ACTIVE endround/endmatch/promotion settle once; earned XP only, no instant/forced risk XP")

r=runtime()
r.execute(r"""
local round=HVM.Round
local available=HVM.Classes.IsAvailable;local mounted=false;local checks=0
HVM.Classes.IsAvailable=function(c)
    if c and c.Team==2 then checks=checks+1;return mounted and available(c) end
    return available(c)
end
local a,b=make(1,1,false),make(2,1,false)
round.Driver.Initialize();tick(100)
assert(round.GetState().Phase=="idle" and a:Alive() and b:Alive() and not a.picker and not b.picker)
assert(a.notice and b.notice and checks==1)
for i=1,9 do tick(100+i*.1) end
assert(checks==1 and round.Driver.Attempted==0)
mounted=true;tick(101);assert(round.GetState().Phase=="warmup")
mounted=false;tick(101.9);tick(102);assert(round.GetState().Phase=="idle" and not selected())
mounted=true;tick(103);assert(round.GetState().Phase=="warmup")
-- Provider removed immediately before the lottery, even if cached ready.
tick(104.9);mounted=false;tick(105)
assert(round.GetState().Phase=="idle" and not selected() and a:Alive() and b:Alive())
mounted=true;tick(106);tick(108);commit_all();tick(108.1)
local p,rec=selected();assert(p and rec.Status=="selecting_monster")
assert(accept_choose(p,rec.Nonce))
""")
print("PASS: missing Workshop provider never offers an impossible role, bounded checks and recovery; revalidate at actual draw")
