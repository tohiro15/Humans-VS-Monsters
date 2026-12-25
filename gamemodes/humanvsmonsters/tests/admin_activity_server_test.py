"""Server-only staff activity + SAM current-roster V2 regression.

Uses genuine in-memory SQLite and deferred mock SAM SQL callbacks, not sv.db.
"""
import sqlite3
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "gamemode"
server = LuaRuntime(unpack_returned_tuples=True)
db = sqlite3.connect(":memory:", isolation_level=None)
db.row_factory = sqlite3.Row
db.execute("CREATE TABLE sam_players (steamid TEXT PRIMARY KEY, name TEXT, rank TEXT, expiry_date INTEGER, last_join INTEGER)")
BASE = 76561197960265728
epoch = 86400 * 20000 + 86400 - 2
def classic(n):
    return f"STEAM_0:{n%2}:{n//2}"
def sid(n):
    return str(BASE+n)
for n,name,rank,expiry in [
    (1,"Игрок A","admin",0),(2,"Дежурный B","operator",epoch+50000),
    (3,"Former","user",0),(4,"Expired","admin",epoch-1),
    (5,"Архив С","admin",0),(6,"Unknown","admin",None),
    (7,"Custom","operator",epoch+10000),(8,"Helper","helper",0),
    (10,"Known New","admin",0)
]:
    db.execute("INSERT INTO sam_players VALUES(?,?,?,?,?)",(classic(n),name,rank,expiry,epoch-10))
for n in range(20,50):
    db.execute("INSERT INTO sam_players VALUES(?,?,?,?,?)",(classic(n),f"Current {n}","admin",0,epoch-20))
db.execute("INSERT INTO sam_players VALUES('BOT','Shared bot','admin',0,0)")
# Existing V2 database: outside-work was never measured. Migration must
# preserve both old values and the fact of unknown coverage.
db.execute("CREATE TABLE hvm_admin_hours (steam_id TEXT NOT NULL,utc_hour INTEGER NOT NULL,game_active REAL NOT NULL DEFAULT 0,duty REAL NOT NULL DEFAULT 0,duty_active REAL NOT NULL DEFAULT 0,PRIMARY KEY(steam_id,utc_hour))")
db.execute("INSERT INTO hvm_admin_hours VALUES(?,?,?,?,?)",(sid(5),1727740800+86400,0,0,0))
db.execute("INSERT INTO hvm_admin_hours VALUES(?,?,?,?,?)",(sid(7),1727740800+86400+3600,3,9,2))
fail_next=False
queries=[]
def query(statement):
    global fail_next
    queries.append(statement)
    if fail_next and statement.startswith("UPDATE hvm_admin_hours"):
        fail_next=False
        return False
    try:
        rows=db.execute(statement).fetchall()
        if not rows:return None
        return server.table_from([server.table_from(dict(r)) for r in rows])
    except sqlite3.Error as e:
        print("SQL:",str(e))
        return False

def to64(value):
    try:
        prefix, parity, number=value.split(":")
        if not prefix.startswith("STEAM_") or parity not in ("0","1"):return "0"
        return str(BASE+int(parity)+2*int(number))
    except (ValueError,TypeError):
        return "0"
def toclassic(value):
    try:return classic(int(value)-BASE)
    except (ValueError,TypeError):return "NULL"
g=server.globals()
g.py_query=query
g.py_to64=to64
g.py_classic=toclassic
g.py_sid=sid
g.py_epoch=epoch
server.execute(r'''
SERVER=true CLIENT=false
now=0;epoch=py_epoch
os.time=function()return epoch+math.floor(now)end
function SysTime()return now end
function IsValid(p)return p and p.valid~=false end
HVM={Config={Administration={StaffAFKWarningSeconds=0,Activity={
 Enabled=true,SampleSeconds=5,IdleSeconds=30,FlushSeconds=60,
 RetentionDays=90,MaxQueryDays=31,MaxStaff=100}}},
 Teams={IsAdministrativeTeam=function(t)return t==3 end,IsPlayableTeam=function(t)return t==1 or t==2 end},
 Log={Warn=function()end}}
hook={events={}}
function hook.Add(n,id,f)hook.events[n]=hook.events[n] or {};hook.events[n][id]=f end
function hook.Run(n,...)for _,f in pairs(hook.events[n] or {}) do f(...) end end
timer={entries={},later={}}
function timer.Create(n,delay,reps,f)timer.entries[n]=f end
function timer.Simple(delay,f)timer.later[#timer.later+1]={at=now+delay,fn=f}end
function timeouts()
 local list=timer.later;timer.later={}
 for _,item in ipairs(list)do if item.at<=now then item.fn()else timer.later[#timer.later+1]=item end end
end
sql={Query=py_query,LastError=function()return 'mock error'end}
function sql.SQLStr(v)return "'"..v:gsub("'","''").."'"end
util={AddNetworkString=function()end,SteamIDTo64=py_to64,SteamIDFrom64=py_classic}
local rankdata={
 user={},admin={inherit='user'},superadmin={inherit='admin'},operator={inherit='user',duty=true},helper={inherit='user'}
}
registered={admin_mode=true,hvm_noclip_outside_duty=true}
sam={ranks={get_ranks=function()return rankdata end},permissions={
 exists=function(k)return registered[k]~=nil end,
 add=function(k,c,r)assert(c=='Other'and r=='superadmin');assert(not registered[k]);registered[k]=true end}}
function sam.ranks.inherits_from(r,target)
 while r do if r==target then return true end;r=rankdata[r] and rankdata[r].inherit end
 return false
end
function sam.ranks.has_permission(r,p)return p=='admin_mode' and (r=='admin'or r=='superadmin'or (rankdata[r] and rankdata[r].duty))or false end
sam.SQL={IsConnected=function()return true end,Escape=sql.SQLStr}
sqlCalls=0;defer=false;deferred={}
function sam.SQL.Query(statement,callback)
 sqlCalls=sqlCalls+1
 local result=py_query(statement)
 assert(result~=false)
 result=result or {}
 if defer then deferred[#deferred+1]=function()callback(result)end else callback(result)end
end
players={}
function make(n,team,rank,bot,uid)
 local p={id=py_sid(n),team=team,rank=rank,bot=bot,uid=uid,valid=true,view=false}
 function p:IsPlayer()return true end
 function p:IsBot()return self.bot end
 function p:SteamID64()self.idReads=(self.idReads or 0)+1;return self.id end
 function p:SteamID()return self.bot and 'BOT' or py_classic(self.id)end
 function p:IsAdmin()return sam.ranks.inherits_from(self.rank,'admin')end
 function p:Team()return self.team end
 function p:UserID()return self.uid end
 function p:Nick()return "O'Brien"end
 function p:sam_getrank()return self.rank end
 function p:HasPermission(k)
  if k=='hvm_noclip_outside_duty' then return self.extended==true end
  return (self.view and k=='hvm_admin_activity')or sam.ranks.has_permission(self.rank,k)
 end
 players[#players+1]=p
 return p
end
a=make(1,1,'admin',false,1);a.view=true;a.sam_rank_expirydate=0
b=make(2,3,'operator',false,2);b.sam_rank_expirydate=epoch+50000
u=make(3,1,'user',false,3)
bot=make(9,1,'admin',true,4)
bad=make(8,1,'admin',false,5);bad.id='bad'
player={GetAll=function()return players end}
HVM.AdminDuty={HasPermission=function(p,k)return registered[k] and p:HasPermission(k)==true or false end,
 IsAuthorizedDuty=function(p)return p.team==3 and (p:IsAdmin() or p:HasPermission('admin_mode'))end}
net={receivers={},sent={},read={},writes={}}
function net.Receive(k,f)net.receivers[k]=f end
function net.Start(k)net.writes={k}end
function net.WriteUInt(v,b)assert(type(v)=='number'and v>=0 and v<2^b);net.writes[#net.writes+1]=v end
function net.WriteBool(v)net.writes[#net.writes+1]=v end
function net.WriteString(v)net.writes[#net.writes+1]=v end
function net.Send(p)net.sent[#net.sent+1]={p=p,values=net.writes}end
function net.ReadUInt(b)return table.remove(net.read,1)end
function net.ReadString()return table.remove(net.read,1)end
function net.ReadBool()return table.remove(net.read,1)end
function listwire(p,token,page,sort,desc,field,search)
 net.read={token,0,page,sort,desc,field,search}
 net.receivers['HVM.AdminActivity.RequestV3'](47+#search*8,p)
end
function detailwire(p,token,id,month)
 net.read={token,1,id,month};net.receivers['HVM.AdminActivity.RequestV3'](193,p)
end
function roster(field,search,sort,desc,page)
 local result
 HVM.AdminActivity.List(a,{field=field,search=search,sort=sort or 0,desc=desc or false,page=page or 1},function(r)result=r end)
 return result
end
function lookup(result,id)
 for _,r in ipairs(result.rows)do if r.id==id then return r end end
end
function input(p)
 local cmd={GetViewAngles=function()return {p=0,y=0}end,GetButtons=function()return 1 end,
 GetForwardMove=function()return 0 end,GetSideMove=function()return 0 end,GetUpMove=function()return 0 end}
 hook.Run('StartCommand',p,cmd)
end
''')
source=(ROOT/"admin"/"sv_activity.lua").read_text("utf-8-sig")
server.execute(source)
server.execute(r'''
local act=HVM.AdminActivity
assert(act.CanView(a) and not act.CanView(b) and not act.CanView(bot))
local reads=u.idReads or 0
input(u);assert((u.idReads or 0)==reads) -- ordinary command avoids ID conversion
local cfg=HVM.Config.Administration.Activity
cfg.Enabled=false
reads=a.idReads or 0;input(a);assert((a.idReads or 0)==reads)
HVM.Config.Administration.StaffAFKWarningSeconds=60
input(a);assert((a.idReads or 0)>reads) -- tracking still available for warnings
HVM.Config.Administration.StaffAFKWarningSeconds=0;cfg.Enabled=true
now=5;act.SampleAll()
local h=act.History(a.id,2);assert(h[24].game==2 and h[25].game==3 and h[24].outside==2 and h[25].outside==3 and h[25].outsideKnown)
local h2=act.History(b.id,2);assert(h2[24].duty==2 and h2[25].duty==3 and h2[25].active==3 and h2[25].outside==0 and h2[25].outsideKnown)
-- UTC monthly calendar: October begins on its true first day, and today's
-- midnight is included while future calendar days are excluded.
local month=1727740800
local calendar,first,days=act.HistoryMonth(a.id,month)
assert(first==month and days==5 and #calendar==120)
assert(calendar[96].recorded and calendar[96].game==2 and calendar[96].outsideKnown)
assert(calendar[97].recorded and calendar[97].game==3 and calendar[97].outside==3)
assert(not calendar[1].recorded and calendar[1].game==0 and not calendar[1].outsideKnown)
-- An actual stored zero and a fractional pending sample both differ from
-- absent measurements, even if integer seconds on the wire are zero.
local off=py_sid(5)
calendar=act.HistoryMonth(off,month)
assert(calendar[25].recorded and calendar[25].game==0 and not calendar[25].outsideKnown and not calendar[26].recorded)
local old=act.HistoryMonth(py_sid(7),month)
assert(old[26].duty==9 and old[26].game==3 and old[26].active==2 and not old[26].outsideKnown)
assert(roster(1,py_sid(7)).rows[1].duty==9) -- real legacy duty seeded only once
act.State.pending[off]={[month+86400]={game=0,duty=0,active=0,outside=1,outsideKnown=true},
 [month+86400+3600]={game=.25,duty=0,active=0,outside=.25,outsideKnown=true}}
calendar=act.HistoryMonth(off,month)
assert(calendar[25].outside==1 and not calendar[25].outsideKnown) -- actual partial new seconds, old unknown
assert(calendar[26].recorded and calendar[26].game==0 and calendar[26].outside==0 and calendar[26].outsideKnown)
act.State.pending[off]=nil
-- Calendar accepts only midnight on day one, leap year and non-leap year
-- lengths are UTC arithmetic, and past/future dates are strictly bounded.
assert(not act.HistoryMonth(a.id,month+86400) and not act.HistoryMonth(a.id,month+1))
assert(not act.HistoryMonth(a.id,1730419200))
local cfg=HVM.Config.Administration.Activity
cfg.RetentionDays=3
calendar,first,days=act.HistoryMonth(a.id,month)
assert(first==month+2*86400 and days==3 and #calendar==72)
cfg.MaxQueryDays=2
calendar,first,days=act.HistoryMonth(a.id,month)
assert(first==month+3*86400 and days==2)
assert(not act.HistoryMonth(a.id,1725148800)) -- September fully outside retention
cfg.RetentionDays=365;cfg.MaxQueryDays=31
calendar,first,days=act.HistoryMonth(a.id,1706745600)
assert(first==1706745600 and days==29 and #calendar==696 and not calendar[696].recorded)
local originalEpoch=act.State.epoch
act.State.epoch=1740787200 -- 1 March 2025, no sampling or writes
calendar,first,days=act.HistoryMonth(a.id,1738368000)
assert(first==1738368000 and days==28 and #calendar==672)
act.State.epoch=originalEpoch;cfg.RetentionDays=90
local r=roster(0,'',0,false,1)
assert(r.total==36 and #r.rows==25 and r.page==1 and r.pageSize==25 and r.online==2)
r=roster(0,'',0,false,2);assert(r.total==36 and #r.rows==11 and r.page==2)
r=roster(0,'',0,false,999);assert(r.page==2)
r=roster(2,'АРХИВ');assert(r.total==1 and r.rows[1].id==py_sid(5) and not r.rows[1].online)
r=roster(1,py_sid(6));assert(r.total==1 and r.rows[1].expiry==4294967295)
r=roster(1,py_classic(py_sid(7)));assert(r.total==1 and r.rows[1].expiry==epoch+10000)
assert(roster(1,py_sid(4)).total==0 and roster(1,py_sid(3)).total==0 and roster(1,'BOT').total==0)
assert(roster(3,'operator').total==2)
assert(roster(2,"' OR 1=1 --").total==0)
r=roster(0,'',5,true,1);assert(r.rows[1].online and r.rows[2].online and not r.rows[3].online)
r=roster(0,'',4,false,1);assert(r.rows[1].id==py_sid(7) and r.rows[2].id==b.id)
r=roster(0,'',4,false,2);assert(r.rows[#r.rows].expiry==4294967295)
r=roster(0,'',2,false,2);assert(r.rows[#r.rows].rank=='operator')
r=roster(1,a.id);assert(r.rows[1].name=="O'Brien" and r.rows[1].online)
assert(act.Flush())
-- One real current offline staff can have no historical activity at all.
r=roster(2,'Known New');assert(r.total==1 and r.rows[1].duty==0)
-- Accurate mode transition, stall cap and idle flags.
now=7;act.SamplePlayer(a);a.team=3;hook.Run('OnPlayerChangedTeam',a)
now=10;act.SampleAll();h=act.History(a.id,2)
assert(h[25].game==5 and h[25].duty==3 and h[25].active==3)
now=100;act.SampleAll();h=act.History(a.id,2)
assert(h[25].duty==13 and h[25].active==3)
assert(act.GetIdleSeconds(a)==100 and roster(1,a.id).rows[1].idle==2)
input(a);assert(act.GetIdleSeconds(a)==0 and roster(1,a.id).rows[1].idle==0)
hook.Run('SAM.RanCommand',b,'test',{});assert(act.GetIdleSeconds(b)==0)
now=105;act.SampleAll();h=act.History(a.id,2)
assert(h[25].duty==18 and h[25].active==8)
now=107;a.rank='user';hook.Run('SAM.ChangedPlayerRank',a,'user','admin')
assert(roster(1,a.id).total==0) -- live revoke beats stale SAM SQL rank
assert(act.History(a.id,2)[25].duty==20)
now=110;act.SampleAll();assert(act.History(a.id,2)[25].duty==20)
-- User without the exact report permission never queries SAM SQL.
local queries=sqlCalls;listwire(u,1,1,0,false,0,'');assert(sqlCalls==queries and #net.sent==0)
listwire(a,2,1,3,true,0,'');assert(#net.sent==1 and net.sent[1].p==a)
now=111;detailwire(a,3,py_sid(5),month);assert(#net.sent==2 and net.sent[2].p==a) -- off-page current valid
local detail=net.sent[2].values
assert(detail[4]==true and detail[5]==py_sid(5) and detail[6]==month and detail[7]==month and detail[8]==5)
assert(detail[9+24*6+4]==true and detail[9+24*6+5]==false) -- old stored zero, outside unknown
assert(detail[9+25*6+4]==false and detail[9+25*6+5]==false) -- no row at all
now=112;detailwire(a,4,py_sid(3),month);assert(#net.sent==3 and net.sent[3].values[4]==false) -- former denied
-- Native async query completion must not leak on permission revoke/reconnect.
defer=true;now=113;listwire(a,5,1,0,false,0,'');assert(#net.sent==3 and #deferred==1)
a.view=false;table.remove(deferred,1)();assert(#net.sent==3)
a.view=true;now=114;listwire(a,6,1,0,false,0,'');a.uid=99
table.remove(deferred,1)();assert(#net.sent==3);a.uid=1
now=115;listwire(a,7,1,0,false,0,'')
now=116;listwire(a,8,2,0,false,0,'')
table.remove(deferred,1)();assert(#net.sent==3)
table.remove(deferred,1)();assert(#net.sent==4 and net.sent[4].values[2]==8)
now=117;listwire(a,9,1,0,false,0,'')
hook.Run('SAM.RankPermissionTaken','operator','admin_mode')
table.remove(deferred,1)();assert(#net.sent==4) -- rank graph revision stale; no data
now=122;timeouts();assert(#net.sent==5 and net.sent[5].values[4]==false)
now=123;listwire(a,10,1,0,false,0,'')
now=128;timeouts();assert(#net.sent==6 and net.sent[6].values[4]==false)
table.remove(deferred,1)();assert(#net.sent==6)
defer=false
now=129;local priorQueries=sqlCalls
detailwire(a,11,py_sid(5),1730419200)
assert(#net.sent==7 and net.sent[7].values[4]==false and sqlCalls==priorQueries) -- future month, no SQL
now=130;act.SampleAll()
''')
before=db.execute("SELECT duty FROM hvm_admin_totals WHERE steam_id=?",(sid(2),)).fetchone()[0]
fail_next=True
server.execute("assert(not HVM.AdminActivity.Flush());assert(next(HVM.AdminActivity.State.pending))")
assert db.execute("SELECT duty FROM hvm_admin_totals WHERE steam_id=?",(sid(2),)).fetchone()[0]==before
server.execute("assert(HVM.AdminActivity.Flush());assert(not next(HVM.AdminActivity.State.pending))")
after=db.execute("SELECT duty FROM hvm_admin_totals WHERE steam_id=?",(sid(2),)).fetchone()[0]
assert after>before
server.execute(source)
assert db.execute("SELECT duty FROM hvm_admin_totals WHERE steam_id=?",(sid(2),)).fetchone()[0]==after
server.execute(r'''
local act=HVM.AdminActivity
local r=roster(0,'',3,true,1)
assert(r.rows[1].id==b.id and r.rows[1].duty>0)
now=132;hook.Run('PlayerDisconnected',b);b.valid=false
assert(not act.State.sessions[b] and not act.State.input[b])
now=135;act.SampleAll();assert(not act.State.sessions[b])
local duty=roster(1,b.id).rows[1].duty
HVM.Config.Administration.Activity.RetentionDays=1;assert(act.Flush())
assert(roster(1,b.id).rows[1].duty==duty)
-- Old unflushed bucket crossing retention still credits lifetime once.
act.State.pending[b.id]={[86400*20000+82800]={game=0,duty=7,active=2}}
assert(act.Flush() and roster(1,b.id).rows[1].duty==duty+7)
assert(act.Flush() and roster(1,b.id).rows[1].duty==duty+7)
assert(not act.History(b.id,2))
-- Extended permission alone does not turn an ordinary user into staff.
u.extended=true;now=140;act.SamplePlayer(u);assert(not act.State.sessions[u])
-- A verified staff role with extended permission works outside duty.
u.rank='operator';u.team=1;act.SamplePlayer(u)
now=145;act.SampleAll()
local extended=act.HistoryMonth(u.id,1727740800)
-- retention=1 clips report to today; first hour contains these samples.
assert(extended[1].game==5 and extended[1].duty==5 and extended[1].active==5 and extended[1].outside==0 and extended[1].outsideKnown)
assert(roster(1,u.id).rows[1].mode=='extended')
u.extended=false;hook.Run('SAM.RankPermissionTaken','operator','hvm_noclip_outside_duty')
now=150;act.SampleAll();extended=act.HistoryMonth(u.id,1727740800)
assert(extended[1].game==10 and extended[1].duty==5 and extended[1].outside==5)
u.extended=true;hook.Run('SAM.RankPermissionGiven','operator','hvm_noclip_outside_duty')
now=155;act.SampleAll();extended=act.HistoryMonth(u.id,1727740800)
assert(extended[1].game==15 and extended[1].duty==10 and extended[1].active==10 and extended[1].outside==5)
-- After idle and a long stall: bounded work elapsed still counts, gameplay
-- and active work do not. Work + outside cannot exceed elapsed coverage.
now=200;act.SampleAll();extended=act.HistoryMonth(u.id,1727740800)
assert(extended[1].game==15 and extended[1].duty==20 and extended[1].active==10 and extended[1].outside==5)
assert(act.Flush())
assert(roster(1,u.id).rows[1].duty==20)
''')
assert db.execute("SELECT COUNT(*) FROM hvm_admin_hours WHERE utc_hour < ?", (86400*20001,)).fetchone()[0]==0
assert db.execute("SELECT COUNT(*) FROM hvm_admin_staff").fetchone()[0]==0
# Directory size >2 read batches: non-duty sort fetches only page totals,
# while actual duty sorting must compare full candidate totals.
for n in range(1000,1420):
    db.execute("INSERT INTO sam_players VALUES(?,?,?,?,?)",(classic(n),f"Audit {n}","admin",0,epoch-10))
    db.execute("INSERT INTO hvm_admin_totals VALUES(?,?)",(sid(n),n))
queries.clear()
server.execute("local r=roster(2,'Audit',0,false,2);assert(r.total==420 and #r.rows==25 and r.rows[1].duty==1025)")
totals=[q for q in queries if q.startswith("SELECT steam_id,duty FROM")]
assert len(totals)==1 and totals[0].count("'")==50, totals
queries.clear()
server.execute("local r=roster(2,'Audit',3,true,1);assert(r.total==420 and r.rows[1].duty==1419)")
totals=[q for q in queries if q.startswith("SELECT steam_id,duty FROM")]
assert len(totals)==3, totals
queries.clear()
server.execute("""local result;HVM.AdminActivity.IsCurrentStaff(a,py_sid(1377),function(v)result=v end);assert(result==true)""")
sam_reads=[q for q in queries if q.startswith("SELECT steamid,name,rank")]
assert len(sam_reads)==1 and "WHERE steamid=" in sam_reads[0] and "LIMIT 1" in sam_reads[0],sam_reads
# Exercise exact detail-path async leases, not just list leases.
server.execute(r'''
local act=HVM.AdminActivity
local prior=#net.sent;defer=true;now=201
detailwire(a,100,py_sid(1377),1727740800);assert(#deferred==1)
a.view=false;table.remove(deferred,1)();assert(#net.sent==prior)
a.view=true;now=202;detailwire(a,101,u.id,1727740800);assert(#deferred==1)
u.rank='user' -- target changes while SQL runs, live rank must win
table.remove(deferred,1)();assert(#net.sent==prior+1 and net.sent[#net.sent].values[4]==false)
u.rank='operator';now=203;detailwire(a,102,py_sid(1377),1727740800)
hook.Run('SAM.ChangedSteamIDRank',py_classic(py_sid(1377)),'user')
table.remove(deferred,1)();assert(#net.sent==prior+1)
now=208;timeouts();assert(#net.sent==prior+2 and net.sent[#net.sent].values[4]==false)
defer=false
''')
# Non-session viewer maps also cleaned on a missing disconnect event.
server.execute("""local state=HVM.AdminActivity.State;local lost={}
state.input[lost]={};state.cooldown[lost]=now;state.requests[lost]={}
HVM.AdminActivity.SampleAll();assert(not state.input[lost] and not state.cooldown[lost] and not state.requests[lost])""")
print("PASS: native SAM DB current offline/online staff, real expiry, custom rank, literal search, sorting/pagination, lifetime duty beyond retention, UTC/rollback/reload, V3 month/leap/retention/recorded flags, additive outside migration, extended work/game overlap, async lease and former-staff denial")
print("PASS: hot input gate, one page totals query (25 of 420), duty-sort full 3 batches, one exact indexed detail query, non-session connection cleanup")

