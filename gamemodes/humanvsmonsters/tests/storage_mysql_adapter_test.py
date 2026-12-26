
"""MySQLOO API/SQL construction mock. Does not connect to any database."""
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]/"gamemode"/"storage"
lua=LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
HVM={Storage={}}
calls={};txs={};connected=0
local native={SSL_MODE_VERIFY_IDENTITY=7}
function require(name)assert(name=="mysqloo");return native end
state={stats=true,meta=false,nonempty=true,missingXP=true}
function native.connect(host,user,password,database,port)
 assert(port==3306 and password=="private-fixture")
 local db={}
 function db:connect() connected=connected+1;self:onConnected() end
 function db:disconnect(wait)assert(wait==false)end
 function db:setAutoReconnect(on)assert(not on)end
 function db:setMultiStatements(on)assert(not on)end
 function db:setConnectTimeout(n)assert(n==5)end
 function db:setSSLMode(n)assert(n==7);tlsMode=n end
 function db:setSSLSettings(key,cert,ca,capath,cipher)tlsCA=ca end
 if state.noTLS then db.setSSLMode=nil end
 function db:query(statement)
  calls[#calls+1]=statement
  assert(not statement:find("private-fixture",1,true))
  local q={sql=statement}
  function q:start()
   local rows={}
   if self.sql:find("SHOW TABLE STATUS",1,true) then
    if state.stats then rows[#rows+1]={Name="hvm_player_stats",Engine="InnoDB"}end
    if state.meta then rows[#rows+1]={Name="hvm_storage_replica",Engine="InnoDB"}end
   elseif self.sql:find("SHOW COLUMNS FROM hvm_storage_replica",1,true) then
    local schema={singleton="int",server_id="varchar(64)",replica_id="varchar(64)",epoch="varchar(64)",last_seq="bigint unsigned",phase="varchar(16)",schema_version="int"}
    for k,v in pairs(schema) do rows[#rows+1]={Field=k,Type=state.shortMeta and k=="server_id" and "varchar(1)" or v,Key=k=="singleton" and "PRI" or "",Null="NO"}end
   elseif self.sql:find("SHOW COLUMNS FROM hvm_player_stats",1,true) then
    rows={{Field="steam_id",Type=state.shortIdentity and "varchar(1)" or "varchar(20)",Key="PRI",Null="NO"}}
    for _,field in ipairs(HVM.Storage.Fields)do if not (field=="xp" and state.missingXP) then rows[#rows+1]={Field=field,Type="bigint unsigned",Null="NO"}end end
   elseif self.sql:find("SHOW INDEX FROM",1,true) then
    rows={{Key_name="PRIMARY",Column_name=self.sql:find("hvm_player_stats",1,true) and "steam_id" or "singleton",Seq_in_index=1,Non_unique=0}}
    if state.prefixPK then rows[1].Sub_part=1 end
    if state.extraUnique then rows[#rows+1]={Key_name="foreign",Column_name="kills",Seq_in_index=1,Non_unique=0}end
   elseif self.sql:find("SHOW TRIGGERS",1,true) then
    if state.trigger then rows={{Trigger="unexpected"}} end
   elseif self.sql:find("CREATE TABLE IF NOT EXISTS hvm_player_stats",1,true) then state.stats=true
   elseif self.sql:find("CREATE TABLE IF NOT EXISTS hvm_storage_replica",1,true) then state.meta=true
   elseif self.sql:find("ALTER TABLE",1,true) then state.missingXP=false
   elseif self.sql:find("SELECT 1 AS present",1,true) then
    if state.nonempty then rows={{present=1}} end
   elseif self.sql:find("INSERT IGNORE INTO hvm_storage_replica",1,true) then
    assert(not self.sql:find("NOT EXISTS (SELECT 1 FROM hvm_storage_replica",1,true))
    assert(self.sql:find("NOT EXISTS (SELECT 1 FROM hvm_player_stats",1,true))
    if not state.nonempty and not state.row then
     state.row={singleton=1,server_id="hvm-1",replica_id="replica1",epoch="epoch1",last_seq=0,phase="bootstrap",schema_version=1}
    end
   elseif self.sql:find("SELECT * FROM hvm_storage_replica",1,true) then
    if state.row then rows={state.row}end
   end
   self:onSuccess(rows)
  end
  return q
 end
 function db:createTransaction()
  local tr={items={}}
  function tr:addQuery(q)self.items[#self.items+1]=q.sql end
  function tr:start()
   txs[#txs+1]=self.items
   assert(self.items[1]=="SELECT last_seq FROM hvm_storage_replica WHERE singleton=1 FOR UPDATE")
   -- A remote DB would evaluate the conditional statements; the mock only
   -- supplies the returned checkpoint, and all SQL is examined below.
   if state.txError then self:onError("private-fixture should not escape");return end
   state.row.last_seq=state.nextSeq
   state.row.phase="active";state.nonempty=true
   self:onSuccess()
  end
  return tr
 end
 return db
end
''')
for path in ("sv_storage.lua","sv_mysql.lua"):
    lua.execute((ROOT/path).read_text("utf-8-sig"),name=path)
lua.execute(r'''
local create=HVM.Storage.MySQLAdapter
local cfg={Host="mysql.example.test",Port=3306,User="fixture",Password="private-fixture",Database="hvm_fixture",ServerId="hvm-1",TLSCA="certs/ca.pem"}
local adapter=create(cfg)
state.noTLS=true;adapter.Connect(function(ok,err)assert(not ok and err=="tls_unavailable")end)
assert(connected==0)
state.noTLS=false;adapter=create(cfg)
adapter.Connect(function(ok)assert(ok)end)
assert(connected==1 and tlsMode==7 and tlsCA=="certs/ca.pem")
local function count(pattern)
 local n=0;for _,q in ipairs(calls)do if q:find(pattern,1,true) then n=n+1 end end;return n
end
adapter.CheckSchema(function(ok,err)assert(not ok and err=="remote_nonempty")end)
assert(count("ALTER TABLE")==0 and count("CREATE TABLE")==0)
-- Existing complete metadata + a missing stats column: inspection only
-- records missing fields; the coordinator must validate lineage first.
state.meta=true;state.nonempty=false
adapter.CheckSchema(function(ok,err)assert(ok,err)end)
assert(count("ALTER TABLE")==0)
local meta={ServerId="hvm-1",ReplicaId="replica1",Epoch="epoch1"}
adapter.ClaimEmptyReplica(meta,function(ok,row)assert(ok and row.Exists and row.Empty and row.LastSeq==0)end)
adapter.MigrateSchema(function(ok)assert(ok)end)
assert(count("ALTER TABLE hvm_player_stats ADD COLUMN `xp`")==1)
local ops={{Seq=1,Kind="set",ID="76561198000000001",Delta={kills=10,human_best_points=30}},
 {Seq=2,Kind="barrier",ID="",Delta={}},{Seq=3,Kind="delta",ID="76561198000000001",Delta={kills=3,human_best_points=25}}}
state.nextSeq=3
adapter.ApplyBatch(meta,ops,function(ok,row)assert(ok and row.LastSeq==3)end)
local stmts=txs[1]
assert(#stmts==6 and stmts[2]:find("last_seq=0 AND phase='bootstrap'",1,true) and stmts[2]:find("`kills`=VALUES(`kills`)",1,true))
assert(stmts[3]:find("last_seq=1",1,true) and stmts[4]:find("phase='active'",1,true))
assert(stmts[5]:find("last_seq=2 AND phase='active'",1,true))
assert(stmts[5]:find("LEAST(9007199254740991,`kills`+VALUES(`kills`))",1,true))
assert(stmts[5]:find("GREATEST(`human_best_points`,VALUES(`human_best_points`))",1,true))
assert(stmts[6]:find("last_seq=2",1,true))
state.txError=true
adapter.ApplyBatch(meta,{{Seq=4,Kind="delta",ID="76561198000000001",Delta={kills=4}}},function(ok,err)assert(not ok and err=="transaction_failed")end)
adapter.ApplyBatch(meta,{{Seq=4,Kind="delta",ID="bad",Delta={}}},function(ok,err)assert(not ok and err=="invalid_identity")end)
state.extraUnique=true
adapter.CheckSchema(function(ok,err)assert(not ok and err=="schema_identity")end)
state.extraUnique=false;state.prefixPK=true
adapter.CheckSchema(function(ok,err)assert(not ok and err=="schema_identity")end)
state.prefixPK=false;state.shortIdentity=true
adapter.CheckSchema(function(ok,err)assert(not ok and err=="schema_identity")end)
state.shortIdentity=false;state.shortMeta=true
adapter.CheckSchema(function(ok,err)assert(not ok and err=="schema_metadata")end)
state.shortMeta=false;state.trigger=true
adapter.CheckSchema(function(ok,err)assert(not ok and err=="schema_triggers")end)
''')
print("PASS: optional native adapter API mock, TLS identity before login, remote schema read-only until ownership, conditional claim and transactional checkpoint SQL")
