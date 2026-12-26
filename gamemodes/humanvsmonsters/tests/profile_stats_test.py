
"""Production F4: SQLite migration/batch, async cache and private round snapshots."""
from pathlib import Path
import sqlite3,json
from lupa.lua51 import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]/"gamemode"
lua=LuaRuntime(unpack_returned_tuples=True)
db=sqlite3.connect(":memory:",isolation_level=None)
db.execute("CREATE TABLE hvm_player_stats (steam_id VARCHAR(20) PRIMARY KEY NOT NULL, kills INTEGER NOT NULL DEFAULT 0, deaths INTEGER NOT NULL DEFAULT 0, human_selections INTEGER NOT NULL DEFAULT 0, monster_selections INTEGER NOT NULL DEFAULT 0, xp INTEGER NOT NULL DEFAULT 0)")
db.execute("INSERT INTO hvm_player_stats VALUES ('76561198000000001',7,2,500,700,25)")
queries=[]
last_error=""
fail_second=False
updates=0
def query(statement):
    global last_error,updates
    queries.append(statement)
    try:
        if statement.startswith("UPDATE hvm_player_stats"):
            updates+=1
            if fail_second and updates==2:
                raise sqlite3.OperationalError("synthetic second row failure")
        cursor=db.execute(statement)
        rows=cursor.fetchall()
        return lua.table_from([lua.table_from(dict(zip([x[0] for x in cursor.description],row))) for row in rows]) if rows else None
    except sqlite3.Error as exc:
        last_error=str(exc)
        return False

def plain(value):
    if hasattr(value,"items"):
        return {str(k):plain(v) for k,v in value.items()}
    return value
lua.globals().py_query=query
lua.globals().py_error=lambda:last_error
lua.globals().py_json=lambda value:json.dumps(plain(value),ensure_ascii=False,separators=(",",":"))
lua.execute(r'''
now=0
function SysTime()return now end
CurTime=SysTime
function math.Clamp(n,a,b)return math.max(a,math.min(b,n))end
function IsValid(p)return type(p)=="table" and not p.invalid end
function isstring(v)return type(v)=="string"end
HVM={Storage={},Stats={},Config={Storage={Backend="sqlite"},Progression={RecordBotRounds=false},Rounds={}},
 Constants={Team={HUMANS=1,MONSTERS=2}},Teams={},Classes={},Round={},Events={},Log={Warn=function()end,Error=function(e)error(e)end}}
sql={Query=function(s)return py_query(s)end,LastError=function()return py_error()end,
 SQLStr=function(s)return "'"..s.."'"end}
hooks={};timers={};events={}
hook={Add=function(event,id,fn)hooks[event]=hooks[event] or {};hooks[event][id]=fn end}
function hook.Run(event,...)for _,f in pairs(hooks[event] or {}) do f(...) end end
timer={Create=function(n,_,_,fn)timers[n]=fn end}
function HVM.Events.Add(n,_,f)events[n]=f end
function HVM.Teams.GetConfig(team)return {Name=team==1 and "Люди" or "Монстры"}end
function HVM.Teams.IsPlayableTeam(team)return team==1 or team==2 end
function HVM.Classes.ForPlayer(p)return {Name=p.team==1 and "Строитель" or "Хагги"}end
function HVM.Round.ProfileChance(p)return {state=p.chance and "estimate" or "unavailable",percent=p.chance,waitRounds=p.waitRounds}end
function HVM.Round.IsDriving()return true end
function HVM.Round.IsHuntOpen()return currentPhase=="active"end
function HVM.Round.GetState()return {Phase=currentPhase,PrepStage=stage} end
function HVM.Round.GetPreparationStage(s)return s.PrepStage end
function HVM.Round.GetParticipant(p)return currentRecords and currentRecords[p] end
util={strings={},AddNetworkString=function(n)util.strings[n]=true end,TableToJSON=function(t)return py_json(t)end}
net={receivers={},sent={}}
function net.Receive(n,f)net.receivers[n]=f end
function net.Start(n)net.packet={n=n} end
function net.WriteUInt(n,b)net.packet.length=n;assert(b==16)end
function net.WriteData(data,n)assert(n==#data and net.packet.length==n);net.packet.data=data end
function net.Send(p)net.packet.ply=p;net.sent[#net.sent+1]=net.packet end
function net.Broadcast()error("private profile must not broadcast")end
function concommand_dummy()end
concommand={Add=function(n,f)end}
local E={}
function E:IsPlayer()return true end
function E:IsBot()return self.bot==true end
function E:SteamID64()return self.id end
function E:SteamID()return "STEAM_0:1:"..self.id:sub(-2)end
function E:Nick()return self.nick end
function E:Team()return self.team end
function E:Alive()return not self.dead end
function E:GetUserGroup()return "user"end
function E:sam_get_nwvar(k,d)return k=="is_authed" and self.auth==true or d end
function E:sam_getrank()return "vip" end
function E:sam_get_play_time()return 99.7 end
function E:ChatPrint(s)self.chat=s end
function make(n,team,bot)
 return setmetatable({id="765611980000000"..string.format("%02d",n),team=team,nick="игрок "..n,bot=bot}, {__index=E})
end
p=make(1,1);q=make(2,2);bot=make(3,2,true);players={p,q,bot}
player={GetAll=function()return players end}
''')
for path in ("storage/sv_storage.lua","storage/sv_sqlite.lua","players/sv_stats.lua","players/sv_profile.lua","rounds/sv_round_results.lua"):
    # Results publication is not exercised; only its actual score formula.
    lua.execute((ROOT/path).read_text("utf-8-sig"),name=path)
lua.execute('events.CoreInitialized()')
assert db.execute("SELECT xp,kills,human_selections,monster_selections,human_best_points FROM hvm_player_stats WHERE steam_id='76561198000000001'").fetchone()==(25,7,500,700,0)
lua.execute(r'''
local s=HVM.Stats
local a=s.ProfileSnapshot(p)
assert(a.ready and a.profile.xp==25 and a.profile.level==nil and a.overall.kills==7 and a.overall.deaths==2)
assert(a.human.starts==0 and a.monster.starts==0) -- class selection history not rounds
p.auth=true;p.chance=37.6;p.waitRounds=12
a=s.ProfileSnapshot(p);assert(a.profile.playSeconds==99 and a.profile.rank=="vip" and a.chance.percent==37.6 and a.chance.waitRounds==12)
p.chance=nil;assert(s.ProfileSnapshot(p).chance.waitRounds==0)
p.chance=37.6
q.auth=false;now=10;a=s.ProfileSnapshot(q);assert(a.profile.playSeconds==10 and a.profile.xp==0)
assert(not s.ProfileSnapshot(bot))
net.receivers["HVM.Profile.RequestV1"](16,p);assert(#net.sent==0)
net.receivers["HVM.Profile.RequestV1"](0,p);assert(#net.sent==1 and net.sent[1].ply==p)
net.receivers["HVM.Profile.RequestV1"](0,p);assert(#net.sent==1)
''')
pkt=lua.globals().net.sent[1]
decoded=json.loads(pkt.data)
assert decoded["v"]==1 and decoded["profile"]["steamID64"]=="76561198000000001"
before=len(queries)
lua.execute(r'''
now=11;net.receivers["HVM.Profile.RequestV1"](0,p)
assert(#net.sent==2 and net.sent[2].ply==p)
HVM.Stats.Show(p)
timers["HVM.Stats.Profile"]()
''')
assert len(queries)==before,"F4 and chat must not read SQL"
# Async base is not zero, and no F4 request forces a read, flush or retry.
lua.execute(r'''
local s=HVM.Stats
driver=HVM.Storage.Driver
nativeLoad=driver.Load
driver.Load=function(id,done) pendingLoad=done end
r=make(4,1);hook.Run("PlayerInitialSpawn",r)
assert(not s.ProfileSnapshot(r).ready and s.ProfileSnapshot(r).overall==nil)
s.Add(r,"kills",5);assert(not s.ProfileSnapshot(r).ready)
net.receivers["HVM.Profile.RequestV1"](0,r)
assert(net.sent[#net.sent].ply==r)
driver.Load=nativeLoad;pendingLoad(true,{kills=6})
assert(s.ProfileSnapshot(r).overall.kills==11)
''')
# The read above was deferred by the test and profile responses did not read DB.
assert len(queries)==before
lua.execute(r'''
local s=HVM.Stats
nativeDelta=driver.AddDelta
driver.AddDelta=function(id,b,done) deferred={id=id,b=b,done=done} end
s.Add(p,"kills",3);s.Add(p,"human_best_points",50)
s.Flush(p.id,s.Records[p.id])
assert(s.ProfileSnapshot(p).overall.kills==10 and s.ProfileSnapshot(p).human.bestPoints==50)
s.Add(p,"kills",2);s.Add(p,"human_best_points",20)
assert(s.ProfileSnapshot(p).overall.kills==12 and s.ProfileSnapshot(p).human.bestPoints==50)
nativeDelta(deferred.id,deferred.b,function(ok,e)deferred.done(ok,e)end)
driver.AddDelta=nativeDelta
assert(s.ProfileSnapshot(p).overall.kills==12 and s.ProfileSnapshot(p).human.bestPoints==50)
-- Failed async write requeues the exact same candidate/amount, once.
driver.AddDelta=function(id,b,done) deferred={id=id,b=b,done=done} end
s.Flush(p.id,s.Records[p.id]);s.Add(p,"human_best_points",80)
deferred.done(false,"failure")
assert(s.ProfileSnapshot(p).overall.kills==12 and s.ProfileSnapshot(p).human.bestPoints==80)
driver.AddDelta=nativeDelta
s.Add(q,"monster_points",23)
''')
fail_second=True;updates=0
lua.execute("HVM.Stats.FlushAll()")
assert db.execute("SELECT kills,human_best_points FROM hvm_player_stats WHERE steam_id='76561198000000001'").fetchone()==(10,50)
assert db.execute("SELECT monster_points FROM hvm_player_stats WHERE steam_id='76561198000000002'").fetchone() is None
assert lua.eval("HVM.Stats.ProfileSnapshot(p).overall.kills")==12
assert lua.eval("HVM.Stats.ProfileSnapshot(q).monster.points")==23
fail_second=False
begin=sum(q=="BEGIN" for q in queries)
lua.execute("HVM.Stats.FlushAll()")
assert sum(q=="BEGIN" for q in queries)==begin+1
assert db.execute("SELECT kills,human_best_points FROM hvm_player_stats WHERE steam_id='76561198000000001'").fetchone()==(12,80)
assert db.execute("SELECT monster_points FROM hvm_player_stats WHERE steam_id='76561198000000002'").fetchone()==(23,)
lua.execute(r'''
local s=HVM.Stats
local function rec(p,side,vals)return {Ply=p,Status="alive",Team=side,Stats=vals or {},Round=1}end
currentRecords={[p]=rec(p,1,{Kills=2,Deaths=1,Damage=80,Survival=50,Healing=10,Revives=1}),[q]=rec(q,2,{Kills=1,Damage=100,Deaths=2,Survival=30})}
currentPhase="preparation";stage="selection";s.PropBuilt(p)
assert(not currentRecords[p].Stats.PropsBuilt)
stage="grace";s.PropBuilt(p)
assert(currentRecords[p].Stats.PropsBuilt==1)
s.RoundStarted(currentRecords)
currentPhase="active";s.PropBuilt(p);s.PropDestroyed(q,p)
assert(currentRecords[p].Stats.PropsBuilt==2 and currentRecords[q].Stats.PropsDestroyed==1)
s.RoundFinished(currentRecords,"humans",{Competitive=true,Cutoff=100})
s.RoundFinished(currentRecords,"humans",{Competitive=true,Cutoff=100})
local a=s.ProfileSnapshot(p);local b=s.ProfileSnapshot(q)
assert(a.human.won==1 and a.human.kills==2 and a.human.propsBuilt==2 and a.human.revives==1 and a.human.survived==1)
assert(a.human.points==299 and a.human.bestPoints==299 and a.overall.kills==12) -- legacy lifetime not doubled
assert(b.monster.lost==1 and b.monster.propsDestroyed==1 and b.monster.damage==100 and b.monster.points==159)
-- Same real player can have a different role next round; personal match result
-- follows the participating round outcomes, not final team at map change.
currentRecords={[p]=rec(p,2,{Kills=1}),[q]=rec(q,1,{Damage=10})}
s.RoundStarted(currentRecords);s.RoundFinished(currentRecords,"monsters",{Competitive=true,Cutoff=100})
s.MatchFinished(true);s.MatchFinished(true)
a=s.ProfileSnapshot(p);b=s.ProfileSnapshot(q)
assert(a.overall.matches.won==1 and b.overall.matches.lost==1 and a.monster.won==1 and a.overall.bestPoints==299)
s.ResetMatch()
-- Administrative forced/no-winner rounds never contribute competitive results.
currentRecords={[p]=rec(p,1,{Kills=999}),[q]=rec(q,2,{Kills=999})}
s.RoundStarted(currentRecords);s.RoundFinished(currentRecords,"humans",{Competitive=false});s.MatchFinished(false)
assert(s.ProfileSnapshot(p).human.won==1 and s.ProfileSnapshot(p).overall.matches.won==1)
s.ResetMatch()
-- Bot practice does not persist competitive wins; legacy starts are separate.
currentRecords={[p]=rec(p,1,{Kills=999}),[bot]=rec(bot,2,{Kills=999})}
s.RoundStarted(currentRecords);s.RoundFinished(currentRecords,"humans",{Competitive=true});s.MatchFinished(true)
assert(s.ProfileSnapshot(p).human.won==1)
s.ResetMatch()
-- Downed is not finally dead at the authoritative cutoff; dead/withdrawn are not survivors.
local before=s.ProfileSnapshot(q).human.survived
currentRecords={[p]=rec(p,2),[q]=rec(q,1)}
s.RoundStarted(currentRecords);currentRecords[q].Status="downed"
s.RoundFinished(currentRecords,"humans",{Competitive=true,Cutoff=100})
assert(s.ProfileSnapshot(q).human.survived==before+1)
s.ResetMatch()
currentRecords={[p]=rec(p,1),[q]=rec(q,2)}
s.RoundStarted(currentRecords);currentRecords[p].Status="dead";currentRecords[p].DeathAt=90
s.RoundFinished(currentRecords,"monsters",{Competitive=true,Cutoff=100})
assert(s.ProfileSnapshot(p).human.survived==1)
s.ResetMatch()
-- A stable identity remains persisted after disconnect/withdraw, no victory.
currentRecords={[p]=rec(p,1),[q]=rec(q,2)}
s.RoundStarted(currentRecords);currentRecords[p].Status="withdrawn";currentRecords[p].WithdrawAt=10
hook.Run("PlayerDisconnected",p);p.invalid=true
s.RoundFinished(currentRecords,"humans",{Competitive=true,Cutoff=20});s.MatchFinished(true)
assert(s.Cached(p.id).human_rounds_abandoned==1 and s.Cached(p.id).human_rounds_won==1 and s.Cached(p.id).human_survived_rounds==1)
s.FlushAll()
''')
assert db.execute("SELECT human_rounds_abandoned,human_rounds_won,human_props_built,monster_rounds_won,matches_won FROM hvm_player_stats WHERE steam_id='76561198000000001'").fetchone()==(1,1,2,1,1)
print("PASS: F4 private cached profile, non-fabricated loading, legacy migration and MAX/batch rollback; natural role/match/prop stats without double-count")

# A disconnected role baseline must remain available until adopted, even with no deltas.
before=len(queries)
lua.execute(r"""
local s=HVM.Stats
assert(not s.Records[p.id] and not s.EnsureRoleBaseline("invalid"))
assert(s.EnsureRoleBaseline(p.id) and not s.Cached(p.id))
""")
assert len(queries)==before
lua.execute(r"""
local s=HVM.Stats
timers["HVM.Stats.Prefetch"]();assert(s.Cached(p.id).human_survived_rounds==1)
s.FlushAll();assert(s.Records[p.id].NeedRoleBaseline and not s.Records[p.id].Player)
s.ReleaseRoleBaseline(p.id);s.FlushAll();assert(not s.Records[p.id])
-- A transient local initialization failure has a single bounded retry (30s).
local storage=HVM.Storage;local init=storage.Init;local n=0
storage.Ready=false;HVM.Log.Error=function() end
storage.Init=function(done) n=n+1;if n==1 then done(false,"fixture unavailable") else init(done) end end
events.CoreInitialized();assert(n==1 and not storage.Ready)
now=now+29;timers["HVM.Stats.Prefetch"]();assert(n==1)
now=now+1;timers["HVM.Stats.Prefetch"]();assert(n==2 and storage.Ready)
now=now+60;timers["HVM.Stats.Prefetch"]();events.CoreInitialized();assert(n==2)
storage.Init=init
""")
print("PASS: detached identity role baseline retained until adoption; init retry after 30s only when local storage not ready")
