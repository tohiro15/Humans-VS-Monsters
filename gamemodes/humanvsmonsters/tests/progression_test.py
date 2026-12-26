"""Config and authoritative XP settlement; Lua 5.1, storage mocked."""
from pathlib import Path
from lupa.lua51 import LuaRuntime
root=Path(__file__).resolve().parents[1]/"gamemode"
lua=LuaRuntime(unpack_returned_tuples=True)
lua.execute("HVM={Config={},Stats={}}; awards={}; HVM.Stats.AddByID=function(id,field,amount) assert(field=='xp');awards[id]=(awards[id] or 0)+amount end")
lua.globals().HVM.Config.Progression=lua.execute((root.parent/"tests/fixtures/progression.lua").read_text("utf-8"))
lua.execute((root/"players/sv_progression.lua").read_text("utf-8"))
lua.execute(r"""
local p=HVM.Progression
assert(not p.DescribeXP(nil));assert(p.DescribeXP(0).level==0 and p.DescribeXP(99).levelXP==99)
local d=p.DescribeXP(100);assert(d.level==1 and d.levelXP==0 and d.nextLevelXP==150)
assert(p.DescribeXP(250).level==2 and p.DescribeXP(1000000000).level==100)
local rec={Stats={Survival=123}};local run={ID="id",Side="human",HasBot=false};local m={}
assert(p.Record(rec,"EnemyDamage",2.5));assert(p.Record(rec,"EnemyDamage",2.5))
assert(p.Record(rec,"Revive",1,"patient"));assert(not p.Record(rec,"Revive",1,"patient"))
assert(p.Record(rec,"PropFreeze",1,1));assert(not p.Record(rec,"PropFreeze",1,1))
assert(not p.Record(rec,"Unknown",1))
p.SettleRound(rec,run,true,"alive",m);assert(rec.XPAward==102 and awards.id==102)
p.SettleRound(rec,run,true,"alive",m);assert(awards.id==102)
assert(m.XPWon==1);p.SettleMatch("id",m);assert(awards.id==102)
local risk={RiskSurvived=true};local m2={};p.SettleRound(risk,{ID="risk",Side="human",HasBot=false},false,"alive",m2)
assert(risk.XPAward==23 and awards.risk==23 and not m2.XPWon and not m2.XPLost)
local activeRisk={RiskSurvived=true};p.Record(activeRisk,"EnemyDamage",100)
p.SettleRound(activeRisk,{ID="activeRisk",Side="human",HasBot=false},true,"alive",m2)
assert(activeRisk.XPAward==110 and m2.XPWon==1)
local bot={};p.Record(bot,"KillMonster",5,"target");p.SettleRound(bot,{ID="botmix",Side="human",HasBot=true},true,"alive",{})
assert(not awards.botmix)
local m3={};local one,two={RiskSurvived=true},{RiskSurvived=true}
p.Record(one,"EnemyDamage",1);p.Record(two,"EnemyDamage",1)
p.SettleRound(one,{ID="match",Side="human",HasBot=false},true,"alive",m3)
p.SettleRound(two,{ID="match",Side="human",HasBot=false},true,"alive",m3)
local before=awards.match;p.SettleMatch("match",m3);assert(awards.match==before+65)
p.SettleMatch("match",m3);assert(awards.match==before+65)
""")
print("PASS XP threshold edges, fractional aggregation, per-target uniqueness, risk, bot exclusion and exactly-once settlement")

# Exercise actual Stats and SQLite with the existing profile integration fixture.
from runpy import run_path
fixture=run_path(str(Path(__file__).with_name("profile_stats_test.py")))
lua=fixture["lua"]
lua.globals().HVM.Config.Progression=lua.execute((root.parent/"tests/fixtures/progression.lua").read_text("utf-8"))
lua.execute((root/"players/sv_progression.lua").read_text("utf-8"))
lua.execute(r"""
local s=HVM.Stats;local xp=HVM.Progression
p.invalid=false;hook.Run("PlayerInitialSpawn",p);s.ResetMatch()
local before=s.Cached(p.id).xp
local function rec(p,side) return {Ply=p,Status="alive",Team=side,Stats={},Round=1} end
local function round(winner,eligible,botPresent,withdraw)
 local r=rec(p,1);local records={[p]=r,[q]=rec(q,2)}
 if botPresent then records[bot]=rec(bot,2) end
 s.RoundStarted(records);xp.Record(r,"KillMonster",1,q.id)
 if withdraw then r.Status="withdrawn";r.WithdrawAt=1 end
 s.RoundFinished(records,winner,{Competitive=eligible,Cutoff=100})
 s.RoundFinished(records,winner,{Competitive=eligible,Cutoff=100})
 return r,records
end
round("humans",false);round("none",true);round("humans",true,true);round("humans",true,false,true)
assert(s.Cached(p.id).xp==before)
local r=round("humans",true);assert(r.XPAward==105)
local r2,records=round("humans",true);assert(r2.XPAward==105)
s.MatchFinished(true,records);s.MatchFinished(true,records)
assert(r2.MatchXPAward==65 and s.Cached(p.id).xp==before+275)
local profile=s.ProfileSnapshot(p).profile;assert(profile.level>=2 and profile.xp==before+275)
s.FlushAll();assert(s.Cached(p.id).xp==before+275)
""")
print("PASS XP real statistics/SQLite settlement, forced/no-winner/bot/withdrawn exclusion, persisted profile and match award")

# Reproduce the reported action with real-identity synthetic participants.
# Kill exists in memory immediately, XP is credited only on natural settlement,
# then F4's periodic dirty snapshot delivers the amount to the owner.
lua.execute(r"""
local s,xp=HVM.Stats,HVM.Progression;s.ResetMatch()
local monster={Ply=p,Status="alive",Team=2,Stats={},Round=1}
local human={Ply=q,Status="alive",Team=1,Stats={},Round=1}
local records={[p]=monster,[q]=human};s.RoundStarted(records)
local prior=s.Cached(p.id).xp
assert(xp.Record(monster,"KillHuman",1,q.id));assert(s.Cached(p.id).xp==prior)
human.Status="dead";s.RoundFinished(records,"monsters",{Competitive=true,Cutoff=100})
assert(monster.XPAward==66 and s.Cached(p.id).xp==prior+66)
now=now+2;timers["HVM.Stats.Profile"]()
for i=#net.sent,1,-1 do if net.sent[i].ply==p then latestMonsterProfile=net.sent[i].data;break end end
assert(latestMonsterProfile);expectedMonsterXP=prior+66
""")
import json
assert json.loads(lua.globals().latestMonsterProfile)["profile"]["xp"]==lua.globals().expectedMonsterXP
print("PASS real-identity monster kill XP credited only on natural finish, actual private F4 dirty push")

# Explicit administrative completion is a valid played round, not a cancellation.
lua.execute(r"""
local s,xp=HVM.Stats,HVM.Progression;s.ResetMatch()
local function played(action)
 local human={Ply=p,Status="alive",Team=1,Stats={},Round=1,RiskSurvived=true}
 local monster={Ply=q,Status="alive",Team=2,Stats={},Round=1}
 local roster={[p]=human,[q]=monster};s.RoundStarted(roster)
 if action then xp.Record(human,"EnemyDamage",100) end
 s.RoundFinished(roster,"humans",{Competitive=true,Forced=true,Cutoff=100})
 s.RoundFinished(roster,"humans",{Competitive=true,Forced=true,Cutoff=100})
 return human,roster
end
local prior=s.Cached(p.id);local instant,empty=played(false)
assert(instant.XPAward==0 and s.Cached(p.id).xp==prior.xp)
s.MatchFinished(true,empty);s.MatchFinished(true,empty)
assert(s.Cached(p.id).human_rounds_won==prior.human_rounds_won+1 and s.Cached(p.id).matches_won==prior.matches_won+1 and not instant.MatchXPAward)
s.ResetMatch();prior=s.Cached(p.id)
local first=played(true);assert(first.XPAward==87)
local second,roster=played(true);assert(second.XPAward==87)
s.MatchFinished(true,roster);s.MatchFinished(true,roster)
assert(second.MatchXPAward==65 and s.Cached(p.id).xp==prior.xp+87*2+65)
assert(s.Cached(p.id).human_rounds_won==prior.human_rounds_won+2 and s.Cached(p.id).matches_won==prior.matches_won+1)
""")
print("PASS manual ACTIVE settlement exactly once: eligible XP, rounds/matches, no instant idle or risk bonus")

# Malformed configuration fails closed, retains actual XP and other profile stats.
code=(root/"players/sv_progression.lua").read_text("utf-8")
lua.execute(r"""
local prog=HVM.Progression;local unknown={RiskSurvived=true};prog.Record(unknown,"KillMonster",1,q.id)
prog.SettleRound(unknown,{ID=q.id,Side="human"},true,"alive",{});assert(unknown.XPAward==nil)
local cfg=HVM.Config.Progression;for i=1,100 do cfg.LevelCost[i]=5000000000 end
HVM.Stats.AddByID(p.id,"xp",5200000000)
""")
lua.execute(code)
lua.execute(r"""
local profile=HVM.Stats.ProfileSnapshot(p);assert(profile.ready and profile.profile.xp>4294967295 and profile.profile.level==1 and profile.profile.nextLevelXP==5000000000)
HVM.Config.Progression.LevelCost[1]=0
""")
lua.execute(code)
lua.execute(r"""
local s=HVM.Stats;local xp=HVM.Progression;local profile=s.ProfileSnapshot(p)
assert(profile.ready and profile.profile.xp>4294967295 and profile.profile.level==nil and profile.profile.nextLevelXP==nil and profile.overall.kills~=nil)
local rec={RiskSurvived=true};assert(not xp.Record(rec,"EnemyDamage",50))
xp.SettleRound(rec,{ID=p.id,Side="human",HasBot=false},true,"alive",{});assert(not rec.XPAward)
HVM.Config.Progression.LevelCost[1]=5000000000;HVM.Config.Progression.MinActivitySamples=0
""")
lua.execute(code)
lua.execute(r"""
local xp=HVM.Progression;assert(not xp.DescribeXP(1));local rec={}
xp.SettleRound(rec,{ID=p.id,Side="human",HasBot=false},true,"alive",{});assert(not rec.XPAward)
""")
print("PASS XP invalid thresholds/activity fail closed, legacy nil bot denied, safe lifetime XP > UINT32 and profile remains ready")

# Public template is inert without private deployment configuration; installer
# smoke test independently loads a synthetic local file, never real values.
lua.globals().HVM.Config.Progression=lua.execute((root/"config/server/progression.lua").read_text("utf-8"))
lua.execute(code)
lua.execute(r"""
assert(not HVM.Progression.DescribeXP(1));assert(not HVM.Progression.Record({},"KillMonster",1,"target"))
""")
print("PASS public progression template is inert without deployment override")
