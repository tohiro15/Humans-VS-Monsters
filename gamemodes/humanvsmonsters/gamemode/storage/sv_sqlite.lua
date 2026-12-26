-- SQLite is the durable local cache and write-ahead journal. A cloud save
-- is acknowledged to gameplay only after this local transaction commits.
local storage=HVM.Storage
local fields=storage.Fields
local driver={}
local META="hvm_storage_replica_local"
local OUTBOX="hvm_storage_outbox"
local MAX_SAFE=storage.MaxInteger
local function query(statement)
    local result=sql.Query(statement)
    if result==false then return false,sql.LastError() end
    return true,result
end
local num=storage.IntegerSQL
local function comma(values)return table.concat(values,",")end
local function columns()
    local items={}
    for _,field in ipairs(fields) do items[#items+1]=field.." INTEGER NOT NULL DEFAULT 0" end
    return items
end
local function ensure_fields(name)
    local ok,rows=query("PRAGMA table_info("..name..")")
    if not ok then return false,rows end
    local found={}
    for _,col in ipairs(rows or {}) do found[col.name]=true end
    for _,field in ipairs(fields) do
        if not found[field] then
            local added,err=query("ALTER TABLE "..name.." ADD COLUMN "..field.." INTEGER NOT NULL DEFAULT 0")
            if not added then return false,err end
        end
    end
    return true
end
local function transact(work)
    local ok,err=query("BEGIN")
    if not ok then return false,err end
    local called,result,detail=pcall(work)
    if called and result then
        local committed,why=query("COMMIT")
        if committed then return true,detail end
        query("ROLLBACK");return false,why
    end
    query("ROLLBACK")
    return false,called and detail or "local transaction error"
end
local function read_meta()
    local ok,rows=query("SELECT * FROM "..META.." WHERE singleton=1")
    if not ok then return false,rows end
    local r=rows and rows[1]
    if not r then return false,"replica metadata missing" end
    local high,ack,barrier,sent=tonumber(r.high_seq),tonumber(r.last_ack),tonumber(r.barrier_seq),tonumber(r.sent_through)
    if not high or not ack or not barrier or not sent or sent<ack or sent>high or sent%1~=0 or high<0 or high>MAX_SAFE or ack<0 or ack>high
        or barrier<0 or barrier>high or high%1~=0 or ack%1~=0 or barrier%1~=0 then return false,"invalid replica metadata" end
    if type(r.replica_id)~="string" or not r.replica_id:match("^[0-9a-f]+$") or #r.replica_id~=32
        or type(r.epoch)~="string" or #r.epoch~=32 or not r.epoch:match("^[0-9a-f]+$") then return false,"invalid replica identity" end
    local flag=tonumber(r.bound)
    if flag~=0 and flag~=1 then return false,"invalid local bound flag" end
    local bound=flag==1
    if bound and (barrier<1 or type(r.server_id)~="string" or r.server_id=="" or type(r.destination)~="string" or r.destination=="")
        or not bound and (high~=0 or ack~=0 or barrier~=0) then return false,"invalid local replica lineage" end
    return true,{ReplicaId=r.replica_id,Epoch=r.epoch,Bound=bound,ServerId=r.server_id,
        Destination=r.destination,HighSeq=high,LastAck=ack,BarrierSeq=barrier,SentThrough=sent}
end
function driver.ReadReplicaState()return read_meta() end
function driver.Init(done)
    local ok,err=transact(function()
        local fieldsDDL=comma(columns())
        local made,why=query("CREATE TABLE IF NOT EXISTS hvm_player_stats (steam_id VARCHAR(20) PRIMARY KEY NOT NULL,"..fieldsDDL..")")
        if not made then return false,why end
        made,why=ensure_fields("hvm_player_stats")
        if not made then return false,why end
        made,why=query("CREATE TABLE IF NOT EXISTS "..META.." (singleton INTEGER PRIMARY KEY CHECK(singleton=1),replica_id TEXT NOT NULL,epoch TEXT NOT NULL,bound INTEGER NOT NULL DEFAULT 0,server_id TEXT NOT NULL DEFAULT '',destination TEXT NOT NULL DEFAULT '',high_seq INTEGER NOT NULL DEFAULT 0,last_ack INTEGER NOT NULL DEFAULT 0,barrier_seq INTEGER NOT NULL DEFAULT 0,sent_through INTEGER NOT NULL DEFAULT 0)")
        if not made then return false,why end
        -- Older development databases did not track attempted sends. Only
        -- already acknowledged operations are provably submitted; preserve
        -- all pending rows and fail closed on ambiguous remote checkpoints.
        local inspected,metaCols=query("PRAGMA table_info("..META..")")
        if not inspected then return false,metaCols end
        local hasSent=false
        for _,col in ipairs(metaCols or {}) do if col.name=="sent_through" then hasSent=true;break end end
        if not hasSent then
            made,why=query("ALTER TABLE "..META.." ADD COLUMN sent_through INTEGER NOT NULL DEFAULT 0")
            if not made then return false,why end
            made,why=query("UPDATE "..META.." SET sent_through=last_ack")
            if not made then return false,why end
        end
        made,why=query("INSERT OR IGNORE INTO "..META.." (singleton,replica_id,epoch) VALUES (1,lower(hex(randomblob(16))),lower(hex(randomblob(16))))")
        if not made then return false,why end
        made,why=query("CREATE TABLE IF NOT EXISTS "..OUTBOX.." (seq INTEGER PRIMARY KEY,kind TEXT NOT NULL,steam_id TEXT NOT NULL DEFAULT '',"..fieldsDDL..")")
        if not made then return false,why end
        made,why=ensure_fields(OUTBOX)
        if not made then return false,why end
        return read_meta()
    end)
    done(ok,ok and nil or err)
end
-- First binding always snapshots existing local totals into an EMPTY remote
-- namespace. The bulk baseline, barrier and bind flag share one commit.
function driver.PrepareBootstrap(serverID,destination)
    if type(serverID)~="string" or serverID=="" or type(destination)~="string" or destination=="" then return false,"invalid binding" end
    return transact(function()
        local ok,state=read_meta()
        if not ok then return false,state end
        if state.Bound then
            if state.ServerId==serverID and state.Destination==destination then return true,state end
            return false,"replica destination conflict"
        end
        local empty,rows=query("SELECT seq FROM "..OUTBOX.." LIMIT 1")
        if not empty then return false,rows end
        if rows and rows[1] then return false,"unexpected unbound outbox" end
        local names=comma(fields)
        local values={}
        for _,field in ipairs(fields) do values[#values+1]="MIN("..storage.MaxIntegerSQL..",MAX(0,"..field.."))" end
        ok,rows=query("INSERT INTO "..OUTBOX.." (kind,steam_id,"..names..") SELECT 'set',steam_id,"..comma(values).." FROM hvm_player_stats ORDER BY steam_id")
        if not ok then return false,rows end
        ok,rows=query("INSERT INTO "..OUTBOX.." (kind,steam_id) VALUES ('barrier','')")
        if not ok then return false,rows end
        ok,rows=query("SELECT MAX(seq) AS high FROM "..OUTBOX)
        if not ok then return false,rows end
        local high=tonumber(rows and rows[1] and rows[1].high)
        if not high or high<1 or high>MAX_SAFE then return false,"invalid bootstrap sequence" end
        ok,rows=query("UPDATE "..META.." SET bound=1,server_id="..sql.SQLStr(serverID)..",destination="..sql.SQLStr(destination)..",high_seq="..num(high)..",barrier_seq="..num(high).." WHERE singleton=1 AND bound=0")
        if not ok then return false,rows end
        return read_meta()
    end)
end
-- One bounded transaction per flush group. The result is published only
-- after COMMIT; a failure rolls back every row and (if bound) every delta.
function driver.AddBatch(entries,done)
    local ok,err=transact(function()
        local ok,state=read_meta()
        if not ok then return false,state end
        local high=state.HighSeq
        for _,entry in ipairs(entries) do
            local key=sql.SQLStr(entry.ID)
            local success,e=query("INSERT OR IGNORE INTO hvm_player_stats (steam_id) VALUES ("..key..")")
            if not success then return false,e end
            local updates,values={},state.Bound and {} or nil
            for _,field in ipairs(fields) do
                local value=num(entry.Delta[field])
                if values then values[#values+1]=value end
                local expression
                if storage.FieldModes[field]=="max" then expression="MAX("..field..","..value..")"
                else expression="MIN("..storage.MaxIntegerSQL..","..field.."+"..value..")" end
                updates[#updates+1]=field.."="..expression
            end
            success,e=query("UPDATE hvm_player_stats SET "..comma(updates).." WHERE steam_id="..key)
            if not success then return false,e end
            if state.Bound then
                if high>=MAX_SAFE then return false,"replica sequence exhausted" end
                high=high+1
                success,e=query("INSERT INTO "..OUTBOX.." (seq,kind,steam_id,"..comma(fields)..") VALUES ("..num(high)..",'delta',"..key..","..comma(values)..")")
                if not success then return false,e end
            end
        end
        if high~=state.HighSeq then
            local success,e=query("UPDATE "..META.." SET high_seq="..num(high).." WHERE singleton=1")
            if not success then return false,e end
        end
        return true
    end)
    done(ok,err)
end
driver.AddBatchWithOutbox=driver.AddBatch
function driver.AddDelta(id,delta,done)
    driver.AddBatch({{ID=id,Delta=delta}},done)
end
function driver.PeekOutbox(limit)
    local ok,state=read_meta()
    if not ok then return false,state end
    limit=math.max(1,math.min(32,math.floor(tonumber(limit) or 16)))
    local valid,rows=query("SELECT * FROM "..OUTBOX.." WHERE seq>"..num(state.LastAck).." ORDER BY seq ASC LIMIT "..limit)
    if not valid then return false,rows end
    local result={}
    for index,row in ipairs(rows or {}) do
        local seq=tonumber(row.seq)
        if seq~=state.LastAck+index or seq>state.HighSeq then return false,"local outbox gap" end
        local kind=row.kind
        if seq<state.BarrierSeq and kind~="set" or seq==state.BarrierSeq and kind~="barrier"
            or seq>state.BarrierSeq and kind~="delta" then return false,"local outbox order" end
        if kind=="barrier" and row.steam_id~="" or kind~="barrier" and not storage.ValidIdentity(row.steam_id) then return false,"local outbox identity" end
        local delta=storage.NormalizeFields(row)
        result[#result+1]={Seq=seq,Kind=kind,ID=row.steam_id,Delta=delta}
    end
    if #result==0 and state.LastAck<state.HighSeq then return false,"local outbox missing" end
    return true,result,state
end
-- Durable upper bound of a submitted batch, written before any remote call.
-- A lost response can reconcile only through operations actually attempted.
function driver.MarkSent(ops)
    if type(ops)~="table" or #ops<1 or #ops>32 then return false,"invalid send batch" end
    return transact(function()
        local ok,state=read_meta()
        if not ok then return false,state end
        if not state.Bound then return false,"unbound replica" end
        for index,op in ipairs(ops) do
            if type(op)~="table" or op.Seq~=state.LastAck+index or op.Seq>state.HighSeq then
                return false,"invalid send range"
            end
        end
        local last=ops[#ops].Seq
        local success,rows=query("SELECT COUNT(*) AS n FROM "..OUTBOX.." WHERE seq>"..num(state.LastAck).." AND seq<="..num(last))
        if not success then return false,rows end
        if tonumber(rows and rows[1] and rows[1].n)~=#ops then return false,"local outbox gap before send" end
        if last<=state.SentThrough then return true end
        return query("UPDATE "..META.." SET sent_through="..num(last).." WHERE singleton=1")
    end)
end
function driver.AckThrough(seq)
    return transact(function()
        local ok,state=read_meta()
        if not ok then return false,state end
        if type(seq)~="number" or seq%1~=0 or seq<state.LastAck or seq>state.SentThrough then return false,"invalid remote checkpoint" end
        if seq==state.LastAck then return true end
        if not state.Bound then return false,"unbound replica" end
        -- Verify all acknowledged local operations actually exist before
        -- deleting them. A damaged journal is conflict, not a new baseline.
        local success,rows=query("SELECT COUNT(*) AS n FROM "..OUTBOX.." WHERE seq>"..num(state.LastAck).." AND seq<="..num(seq))
        if not success then return false,rows end
        if tonumber(rows and rows[1] and rows[1].n)~=seq-state.LastAck then return false,"local outbox gap before ack" end
        success,rows=query("DELETE FROM "..OUTBOX.." WHERE seq<="..num(seq))
        if not success then return false,rows end
        return query("UPDATE "..META.." SET last_ack="..num(seq).." WHERE singleton=1")
    end)
end
function driver.Load(id,done)
    local ok,rows=query("SELECT * FROM hvm_player_stats WHERE steam_id="..sql.SQLStr(id))
    if not ok then done(false,rows);return end
    local result=storage.NormalizeFields(rows and rows[1])
    result.steam_id=id
    done(true,result)
end

storage.RegisterDriver("sqlite",driver)
