
"""Local durable SQLite journal + asynchronous transport simulation. No MySQL credentials/network."""
from pathlib import Path
import sqlite3

from lupa.lua51 import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]/"gamemode"
lua=LuaRuntime(unpack_returned_tuples=True)
db=sqlite3.connect(":memory:",isolation_level=None)
db.execute("CREATE TABLE hvm_player_stats (steam_id VARCHAR(20) PRIMARY KEY NOT NULL, kills INTEGER NOT NULL DEFAULT 0, xp INTEGER NOT NULL DEFAULT 0)")
db.execute("INSERT INTO hvm_player_stats VALUES ('76561198000000001',9,4)")
queries=[]
last=""
force_outbox_error=False
def query(statement):
    global last
    queries.append(statement)
    try:
        if force_outbox_error and statement.startswith("INSERT INTO hvm_storage_outbox") and "'delta'" in statement:
            raise sqlite3.OperationalError("synthetic outbox failure")
        cursor=db.execute(statement)
        rows=cursor.fetchall()
        return lua.table_from([lua.table_from(dict(zip([x[0] for x in cursor.description],r))) for r in rows]) if rows else None
    except sqlite3.Error as exc:
        last=str(exc)
        return False

g=lua.globals()
g.py_query=query
g.py_error=lambda:last
lua.execute(r'''
now=0
function SysTime()return now end
HVM={Config={Storage={Backend="auto",MySQL={Host="",Port=3306,Database="",User="",Password="",Adapter="mysqloo",ServerId=""}}},Log={}}
logs={}
function HVM.Log.Warn(s)logs[#logs+1]=s end
hook={Add=function()end}
timers={};timer={Create=function(n,_,_,f)timers[n]=f end}
concommand={Add=function()end}
function IsValid(p)return false end
sql={Query=function(s)return py_query(s)end,LastError=function()return py_error()end,
 SQLStr=function(s)return "'"..s:gsub("'","''").."'"end}
nativeCalls=0
function require(name)nativeCalls=nativeCalls+1;assert(name=="mysqloo");error("environment deliberately has no native module")end
''')
for name in ("sv_storage.lua","sv_sqlite.lua","sv_mysql.lua","sv_replication.lua"):
    lua.execute((ROOT/"storage"/name).read_text("utf-8-sig"),name=name)
lua.execute(r'''
local s=HVM.Storage
assert(s.IntegerSQL(math.huge)=="0" and s.IntegerSQL(1e20)=="9007199254740991")
local input={kills=7.8,deaths=-2,xp=0/0,unknown=9}
local copy=s.NormalizeFields(input)
input.kills=99
assert(copy.kills==7 and copy.deaths==0 and copy.xp==0 and copy.unknown==nil)
assert(s.Combine("kills",s.MaxInteger-1,4)==s.MaxInteger)
assert(s.Combine("monster_best_points",13,9)==13)
function init()
  s.Init(function(ok,err)assert(ok,tostring(err))end)
end
function tick()now=now+100;s.Replication.Tick()end
function write(id,delta)
  local succeeded
  s.AddDelta(id,delta,function(ok)succeeded=ok end)
  return succeeded
end
p="76561198000000001";q="76561198000000002"
init();tick()
assert(s.Ready and s.GetStatus().State=="local_only" and nativeCalls==0)
-- Real-looking addresses/tokens, digits, punctuation and Unicode passwords
-- are accepted; raw control bytes including newline and DEL are rejected.
local cfg={Backend="auto",MySQL={Adapter="mysqloo",Host="127.0.0.1",Port=3306,Database="hvm_1",User="root",Password="abc123!#-ü",ServerId="hvm-1"}}
assert(s.Replication.ValidateConfig(cfg))
local original=cfg.MySQL.Password
for _,byte in ipairs({0,1,9,10,13,31,127})do
 cfg.MySQL.Password="valid"..string.char(byte).."bad"
 assert(not s.Replication.ValidateConfig(cfg))
end
cfg.MySQL.Password=original;assert(s.Replication.ValidateConfig(cfg))
assert(write(p,{kills=1,human_best_points=55}))
assert(s.GetStatus().Pending==0)
-- Partial config must not even call require.
HVM.Config.Storage.MySQL.Host="localhost";init();tick()
assert(nativeCalls==0 and s.GetStatus().State=="local_only")
-- Complete config + unavailable native module: no connection attempt is possible.
HVM.Config.Storage.MySQL={Adapter="mysqloo",Host="localhost",Port=3306,Database="hvm_test",User="future",Password="not-real-fixture",ServerId="hvm-beta"}
init();tick()
assert(nativeCalls==1 and s.GetStatus().State=="fallback" and s.GetStatus().Reason=="module_missing")
assert(write(p,{kills=2,human_best_points=70}))
-- Substitute a deterministic asynchronous transport, never native MySQL.
remote={Exists=false,Empty=false,rows={},seq=0}
connections=0;disconnections=0;calls=0
function transport(config)
    assert(config.Password=="not-real-fixture" or config.Password=="rotated-fixture")
    local a={}
    function a.Connect(done,onDisconnect)
        connections=connections+1
        if remote.offline then done(false,"connection_failed")
        elseif remote.hang then remote.late=done
        else remote.disconnect=onDisconnect;done(true) end
    end
    function a.Disconnect()disconnections=disconnections+1 end
    function a.CheckSchema(done)if remote.badSchema then done(false,"schema_engine") else done(true)end end
    function a.MigrateSchema(done)remote.migrations=(remote.migrations or 0)+1;done(true)end
    function a.ReadReplica(done)
        if remote.offline then done(false,"query_failed");return end
        if remote.holdRead then remote.readDone=done;return end
        done(true,{Exists=remote.Exists,Empty=remote.Empty,ServerId=remote.ServerId,ReplicaId=remote.ReplicaId,
          Epoch=remote.Epoch,LastSeq=remote.seq,Phase=remote.Phase})
    end
    function a.ClaimEmptyReplica(meta,done)
        if not remote.Exists and remote.Empty then
            remote.Exists=true;remote.ServerId=meta.ServerId;remote.ReplicaId=meta.ReplicaId;remote.Epoch=meta.Epoch
            remote.seq=0;remote.Phase="bootstrap"
        end
        a.ReadReplica(done)
    end
    function a.ApplyBatch(meta,ops,done)
        calls=calls+1
        assert(#ops<=16)
        if remote.offline then done(false,"query_failed");return end
        for _,op in ipairs(ops)do
            local phase=op.Kind=="delta" and "active" or "bootstrap"
            if meta.ServerId==remote.ServerId and meta.ReplicaId==remote.ReplicaId and meta.Epoch==remote.Epoch
                and remote.Phase==phase and remote.seq==op.Seq-1 then
                if op.Kind=="barrier" then remote.Phase="active"
                else
                    local row=remote.rows[op.ID] or {}
                    for _,field in ipairs(s.Fields)do
                        row[field]=op.Kind=="set" and (op.Delta[field] or 0) or s.Combine(field,row[field],op.Delta[field])
                    end
                    remote.rows[op.ID]=row;remote.Empty=false
                end
                remote.seq=op.Seq
            end
        end
        if remote.forgeAck then
            remote.forgeAck=false
            done(true,{Exists=true,ServerId=remote.ServerId,ReplicaId=remote.ReplicaId,Epoch=remote.Epoch,LastSeq=remote.seq+1,Phase=remote.Phase})
        elseif remote.loseAck then remote.loseAck=false;done(false,"query_failed") else a.ReadReplica(done) end
    end
    return a
end
s.MySQLAdapter=transport
-- Unknown nonempty remote never gets overwritten or bound.
init();tick()
assert(s.GetStatus().State=="conflict" and not s.GetStatus().Bound and not remote.Exists and not remote.migrations)
assert(write(p,{xp=2}))
remote.Empty=true;init();tick()
assert(s.GetStatus().State=="syncing" and s.GetStatus().Bound)
local ok,state=s.Driver.ReadReplicaState()
assert(ok and state.HighSeq==2 and state.BarrierSeq==2 and state.LastAck==0)
-- Bound local baseline exists, but an unexpected remote row at checkpoint
-- zero must not be overwritten by SET bootstrap operations on reconnect.
remote.Empty=false;init();tick()
assert(s.GetStatus().State=="conflict" and s.GetStatus().Pending==2 and remote.seq==0)
remote.Empty=true;init();tick()
assert(s.GetStatus().State=="syncing")
assert(write(p,{kills=3,xp=9,human_best_points=60}))
assert(write(q,{monster_best_points=20,monster_points=19}))
-- Simulate remote committed all ops but the ACK was lost.
remote.loseAck=true;tick()
assert(remote.seq==4 and remote.Phase=="active" and s.GetStatus().State=="fallback" and s.GetStatus().Pending==4)
assert(remote.rows[p].kills==15 and remote.rows[p].xp==15 and remote.rows[p].human_best_points==70)
assert(remote.rows[q].monster_points==19)
local before=calls;tick()
assert(s.GetStatus().State=="online" and s.GetStatus().Pending==0 and calls==before)
assert(remote.rows[p].kills==15) -- no re-add on unknown ACK
-- Offline after binding: no fallback to a second independent aggregate.
remote.offline=true
assert(write(p,{kills=4,human_best_points=72}))
tick();assert(s.GetStatus().State=="fallback" and s.GetStatus().Pending==1 and remote.rows[p].kills==15)
assert(write(q,{monster_best_points=11,monster_points=5}))
-- Removing config retains the replica identity and all outbox operations.
HVM.Config.Storage.Backend="sqlite";init();tick()
assert(s.GetStatus().State=="local_only" and s.GetStatus().Pending==2)
assert(write(p,{kills=1}))
HVM.Config.Storage.Backend="auto";HVM.Config.Storage.MySQL.Password="rotated-fixture"
remote.offline=false;init();tick();tick()
assert(s.GetStatus().State=="online" and s.GetStatus().Pending==0)
assert(remote.rows[p].kills==20 and remote.rows[p].human_best_points==72 and remote.rows[q].monster_best_points==20 and remote.rows[q].monster_points==24)
-- Destination changes are a conflict; credentials alone aren't destination.
HVM.Config.Storage.MySQL.Host="different-host";local beforeConnections=connections
init();tick()
assert(s.GetStatus().State=="conflict" and connections==beforeConnections)
assert(write(p,{xp=1}))
HVM.Config.Storage.MySQL.Host="localhost";init();tick();tick()
assert(s.GetStatus().State=="online" and remote.rows[p].xp==16)
-- Behind an already acknowledged checkpoint: preserve, don't replay baseline.
remote.seq=remote.seq-1;init();tick()
assert(s.GetStatus().State=="conflict" and s.GetStatus().Reason=="checkpoint_conflict")
remote.seq=remote.seq+1
remote.hang=true;init();tick()
assert(s.GetStatus().State=="connecting")
tick();assert(s.GetStatus().State=="fallback" and s.GetStatus().Reason=="timeout")
remote.late(true);assert(s.GetStatus().State=="fallback") -- stale generation callback ignored
remote.hang=false;remote.badSchema=true;tick()
assert(s.GetStatus().State=="conflict" and s.GetStatus().Reason=="schema_engine")
remote.badSchema=false;init();tick()
assert(s.GetStatus().State=="online")
-- A checkpoint beyond the LAST SENT op is impossible for this single writer.
HVM.Config.Storage.Backend="sqlite";init()
for i=1,17 do assert(write(p,{play_seconds=1})) end
HVM.Config.Storage.Backend="auto";init();tick()
local pending=s.GetStatus().Pending;assert(pending==17)
remote.forgeAck=true;tick()
assert(s.GetStatus().State=="conflict" and s.GetStatus().Pending==pending)
-- Authoritative reconnect observes only the batch that really committed.
init();tick();assert(s.GetStatus().Pending==1);tick();assert(s.GetStatus().Pending==0 and s.GetStatus().State=="online")
-- A fabricated reconnect checkpoint within HighSeq but never submitted must
-- preserve every queued row. An idle heartbeat cannot acknowledge new writes.
HVM.Config.Storage.Backend="sqlite";init()
assert(write(p,{play_seconds=1}));assert(write(q,{play_seconds=1}))
local ok,meta=s.Driver.ReadReplicaState();assert(ok and meta.SentThrough==meta.LastAck and meta.HighSeq==meta.LastAck+2)
local trueSeq=remote.seq
remote.seq=meta.HighSeq;HVM.Config.Storage.Backend="auto";init();tick()
assert(s.GetStatus().State=="conflict" and s.GetStatus().Pending==2)
assert(not s.Driver.AckThrough(meta.HighSeq))
remote.seq=trueSeq;init();tick();tick();assert(s.GetStatus().Pending==0)
remote.holdRead=true;tick();assert(remote.readDone)
assert(write(p,{play_seconds=1}))
remote.readDone(true,{Exists=true,ServerId=remote.ServerId,ReplicaId=remote.ReplicaId,Epoch=remote.Epoch,LastSeq=remote.seq+1,Phase="active"})
assert(s.GetStatus().State=="conflict" and s.GetStatus().Pending==1)
remote.holdRead=false;init();tick();tick();assert(s.GetStatus().State=="online" and s.GetStatus().Pending==0)
for _,message in ipairs(logs)do
 assert(not message:find("not-real-fixture",1,true) and not message:find("rotated-fixture",1,true) and not message:find("localhost",1,true))
end
''')
# AutoRefresh must resume transport on an already healthy local driver.
lua.execute(r"""
assert(HVM.Storage.Ready and HVM.Storage.GetStatus().State=="online")
assert(write(p,{play_seconds=1}));reloadBefore=remote.rows[p].play_seconds
reloadConnections=connections;reloadDriver=HVM.Storage.Driver
remote.loseAck=true;tick()
assert(HVM.Storage.GetStatus().State=="fallback" and HVM.Storage.GetStatus().Pending==1)
""")
before=len(queries)
lua.execute((ROOT/"storage"/"sv_replication.lua").read_text("utf-8-sig"))
assert len(queries)==before, "reinclude starts no SQLite read/write/migration"
lua.execute(r"""
assert(HVM.Storage.Ready and HVM.Storage.Driver==reloadDriver)
tick();assert(HVM.Storage.GetStatus().State=="online" and HVM.Storage.GetStatus().Pending==0)
assert(connections==reloadConnections+1 and remote.rows[p].play_seconds==reloadBefore+1)
HVM.Config.Storage.Backend="auto";HVM.Config.Storage.MySQL.Host="";reloadConnections=connections
""")
lua.execute((ROOT/"storage"/"sv_replication.lua").read_text("utf-8-sig"))
lua.execute(r"""
tick();assert(HVM.Storage.GetStatus().State=="local_only" and connections==reloadConnections and nativeCalls==1)
HVM.Config.Storage.MySQL.Host="localhost"
""")
lua.execute((ROOT/"storage"/"sv_replication.lua").read_text("utf-8-sig"))
lua.execute('tick();assert(HVM.Storage.GetStatus().State=="online")')
# Atomic local journal failure after updating the aggregate must roll back both.
force_outbox_error=True
before=db.execute("SELECT kills FROM hvm_player_stats WHERE steam_id='76561198000000001'").fetchone()[0]
seq=db.execute("SELECT high_seq,last_ack FROM hvm_storage_replica_local").fetchone()
lua.execute('assert(not write(p,{kills=99}))')
assert db.execute("SELECT kills FROM hvm_player_stats WHERE steam_id='76561198000000001'").fetchone()[0]==before
assert db.execute("SELECT high_seq,last_ack FROM hvm_storage_replica_local").fetchone()==seq
force_outbox_error=False
lua.execute('assert(write(p,{kills=1}));tick();assert(HVM.Storage.GetStatus().Pending==0 and remote.rows[p].kills==21)')
# XP debit is a monotonic additive field: preserve it through local fallback,
# unknown remote ACK and reconnect without applying a removal twice.
lua.execute(r"""
local s=HVM.Storage;assert(s.GetStatus().State=="online")
local before=remote.rows[p].xp_debited or 0
remote.offline=true;assert(write(p,{xp_debited=5}));tick()
assert(s.GetStatus().Pending==1 and (remote.rows[p].xp_debited or 0)==before)
remote.offline=false;tick();remote.loseAck=true;tick()
assert(s.GetStatus().Pending==1 and remote.rows[p].xp_debited==before+5)
tick();assert(s.GetStatus().Pending==0 and remote.rows[p].xp_debited==before+5)
""")
# Broken local journal detection cannot acknowledge across missing data.
lua.execute('HVM.Config.Storage.Backend="sqlite";init();assert(write(p,{kills=1}));assert(write(q,{xp=1}))')
high,ack=db.execute("SELECT high_seq,last_ack FROM hvm_storage_replica_local").fetchone()
db.execute("DELETE FROM hvm_storage_outbox WHERE seq=?",(ack+1,))
lua.execute(f'local ok=HVM.Storage.Driver.AckThrough({high});assert(not ok);local ok=HVM.Storage.Driver.PeekOutbox(16);assert(not ok)')
assert db.execute("SELECT last_ack FROM hvm_storage_replica_local").fetchone()[0]==ack
print("PASS: optional storage selection, real SQLite baseline/outbox/atomic rollback, mock replication/ACK recovery, config removal/rebind conflicts and stale callback")
