-- Optional MySQLOO adapter. Loaded server-side; native module is not required
-- or touched until the coordinator supplies a complete validated config.
local storage=HVM.Storage
local fields=storage.Fields
local META="hvm_storage_replica"
local STATS="hvm_player_stats"
local num=storage.IntegerSQL
local function list(t)return table.concat(t,",")end
local function field_def(field)return "`"..field.."` BIGINT UNSIGNED NOT NULL DEFAULT 0" end
local function token(value,max)
    return type(value)=="string" and #value>0 and #value<=max and value:match("^[%w_%.%-]+$")~=nil
end
local function safe_lineage(meta)
    return type(meta)=="table" and token(meta.ServerId,64) and token(meta.ReplicaId,64) and token(meta.Epoch,64)
end
local function literal(value)
    -- Only strictly validated ASCII IDs are interpolated. Credentials never
    -- appear in SQL, status, or log messages; numeric values are normalized.
    return "'"..value.."'"
end
local function predicate(meta,seq,phase)
    return "singleton=1 AND server_id="..literal(meta.ServerId).." AND replica_id="..literal(meta.ReplicaId)
        .." AND epoch="..literal(meta.Epoch).." AND last_seq="..num(seq).." AND phase="..literal(phase)
end
local function available(obj,name)
    return obj~=nil and type(obj[name])=="function"
end
local function once(callback)
    local completed=false
    return function(...)
        if completed then return end
        completed=true;callback(...)
    end
end
local function query(db,statement,done)
    done=once(done)
    local ok=pcall(function()
        local q=db:query(statement)
        if not available(q,"start") then done(false,"query_api");return end
        q.onSuccess=function(_,rows)done(true,rows or {}) end
        q.onError=function()done(false,"query_failed")end
        q.onAborted=function()done(false,"query_aborted")end
        q:start()
    end)
    if not ok then done(false,"query_api") end
end
local function transaction(db,statements,done)
    done=once(done)
    local ok=pcall(function()
        local tx=db:createTransaction()
        if not available(tx,"addQuery") or not available(tx,"start") then done(false,"transaction_api");return end
        for _,sql in ipairs(statements) do tx:addQuery(db:query(sql)) end
        tx.onSuccess=function()done(true)end
        tx.onError=function()done(false,"transaction_failed")end
        tx.onAborted=function()done(false,"transaction_aborted")end
        tx:start()
    end)
    if not ok then done(false,"transaction_api") end
end
local function make_adapter(config)
    local adapter={}
    local db
    function adapter.Connect(done,onDisconnect)
        done=once(done)
        local loaded,module=pcall(require,"mysqloo")
        if not loaded then done(false,"module_missing");return end
        local native=type(module)=="table" and module or mysqloo
        if type(native)~="table" or type(native.connect)~="function" then done(false,"module_api");return end
        local ok=pcall(function()
            db=native.connect(config.Host,config.User,config.Password,config.Database,config.Port)
            if not available(db,"connect") or not available(db,"query") or not available(db,"createTransaction")
                or not available(db,"disconnect") then done(false,"module_api");return end
            -- Remote hosts must verify the server identity before login;
            -- do not silently downgrade transport when an older binary lacks TLS.
            local host=config.Host:lower()
            local loopback=host=="localhost" or host=="127.0.0.1" or host=="::1" or host=="[::1]"
            if not loopback or config.TLSCA then
                if not available(db,"setSSLMode") or type(native.SSL_MODE_VERIFY_IDENTITY)~="number" then
                    done(false,"tls_unavailable");return
                end
                if config.TLSCA then
                    if not available(db,"setSSLSettings") then done(false,"tls_unavailable");return end
                    db:setSSLSettings(nil,nil,config.TLSCA,nil,nil)
                end
                db:setSSLMode(native.SSL_MODE_VERIFY_IDENTITY)
            end
            if available(db,"setAutoReconnect") then db:setAutoReconnect(false) end
            if available(db,"setMultiStatements") then db:setMultiStatements(false) end
            if available(db,"setConnectTimeout") then db:setConnectTimeout(5) end
            if available(db,"setReadTimeout") then db:setReadTimeout(10) end
            if available(db,"setWriteTimeout") then db:setWriteTimeout(10) end
            db.onConnected=function()done(true)end
            db.onConnectionFailed=function()done(false,"connection_failed")end
            db.onDisconnected=function()if onDisconnect then onDisconnect("disconnected") end end
            db:connect()
        end)
        if not ok then done(false,"module_api") end
    end
    function adapter.Disconnect()
        local old=db;db=nil
        if available(old,"disconnect") then pcall(old.disconnect,old,false) end
    end
    local missingFields={}
    local function varchar_capacity(column,minimum)
        local ty=column and type(column.Type)=="string" and column.Type:lower()
        local size=ty and tonumber(ty:match("^varchar%((%d+)%)$"))
        return size~=nil and size>=minimum
    end
    local function inspect(done)
        local function validate_indexes(name,column,callback)
            query(db,"SHOW INDEX FROM "..name,function(ok,rows)
                if not ok then done(false,rows);return end
                local primary=0
                for _,r in ipairs(rows) do
                    if r.Key_name=="PRIMARY" then
                        primary=primary+1
                        if r.Column_name~=column or tonumber(r.Seq_in_index)~=1 or r.Sub_part~=nil then done(false,"schema_identity");return end
                    elseif tonumber(r.Non_unique)~=1 then done(false,"schema_identity");return end
                end
                if primary~=1 then done(false,"schema_identity");return end
                callback()
            end)
        end
        query(db,"SHOW COLUMNS FROM "..META,function(good,metaRows)
            if not good then done(false,metaRows);return end
            local meta={}
            for _,col in ipairs(metaRows) do meta[col.Field]=col end
            local expected={singleton="^int",server_id="^varchar",replica_id="^varchar",epoch="^varchar",last_seq="^bigint",phase="^varchar",schema_version="^int"}
            for name,pattern in pairs(expected) do
                local c=meta[name]
                if not c or type(c.Type)~="string" or not c.Type:lower():match(pattern) or c.Null~="NO" then
                    done(false,"schema_metadata");return
                end
            end
            if meta.singleton.Key~="PRI" or not varchar_capacity(meta.server_id,64)
                or not varchar_capacity(meta.replica_id,64) or not varchar_capacity(meta.epoch,64)
                or not varchar_capacity(meta.phase,9) then done(false,"schema_metadata");return end
            query(db,"SHOW COLUMNS FROM "..STATS,function(ok,cols)
                if not ok then done(false,cols);return end
                local seen={}
                for _,col in ipairs(cols) do seen[col.Field]=col end
                if not seen.steam_id or seen.steam_id.Key~="PRI" or seen.steam_id.Null~="NO"
                    or not varchar_capacity(seen.steam_id,17) then done(false,"schema_identity");return end
                missingFields={}
                for _,field in ipairs(fields) do
                    local col=seen[field]
                    if not col then missingFields[#missingFields+1]=field
                    elseif type(col.Type)~="string" or not col.Type:lower():match("^bigint") or col.Null~="NO" then
                        done(false,"schema_field");return
                    end
                end
                validate_indexes(META,"singleton",function()
                    validate_indexes(STATS,"steam_id",function()
                        query(db,"SHOW TRIGGERS WHERE `Table` IN ("..literal(STATS)..","..literal(META)..")",function(ok,rows)
                            if not ok then done(false,rows);return end
                            if rows[1] then done(false,"schema_triggers");return end
                            done(true)
                        end)
                    end)
                end)
            end)
        end)
    end
    function adapter.CheckSchema(done)
        local definitions={"`steam_id` VARCHAR(20) NOT NULL PRIMARY KEY"}
        for _,field in ipairs(fields) do definitions[#definitions+1]=field_def(field) end
        local createStats="CREATE TABLE IF NOT EXISTS "..STATS.." ("..list(definitions)..") ENGINE=InnoDB"
        local createMeta="CREATE TABLE IF NOT EXISTS "..META.." (singleton INT NOT NULL PRIMARY KEY, server_id VARCHAR(64) NOT NULL,replica_id VARCHAR(64) NOT NULL,epoch VARCHAR(64) NOT NULL,last_seq BIGINT UNSIGNED NOT NULL DEFAULT 0,phase VARCHAR(16) NOT NULL,schema_version INT NOT NULL DEFAULT 1) ENGINE=InnoDB"
        local function table_status(afterCreate)
            query(db,"SHOW TABLE STATUS WHERE Name IN ("..literal(STATS)..","..literal(META)..")",function(ok,rows)
                if not ok then done(false,rows);return end
                local found={}
                for _,r in ipairs(rows) do
                    if type(r.Engine)~="string" or r.Engine:lower()~="innodb" then done(false,"schema_engine");return end
                    found[r.Name]=true
                end
                if found[STATS] and found[META] then inspect(done);return end
                if afterCreate or found[META] then done(false,"schema_metadata");return end
                -- If an unrelated stats table is nonempty, never create
                -- metadata or ALTER it merely because auto mode is enabled.
                local function createMetaOnly()
                    query(db,createMeta,function(success,err)
                        if success then table_status(true) else done(false,err) end
                    end)
                end
                if found[STATS] then
                    query(db,"SELECT 1 AS present FROM "..STATS.." LIMIT 1",function(success,data)
                        if not success then done(false,data) elseif data[1] then done(false,"remote_nonempty")
                        else createMetaOnly() end
                    end)
                else query(db,createStats,function(success,err)
                    if success then createMetaOnly() else done(false,err) end
                end) end
            end)
        end
        query(db,"SELECT 1",function(ok,err)
            if ok then table_status(false) else done(false,err) end
        end)
    end
    -- Only the coordinator calls this after proving matching lineage or
    -- claiming an empty namespace. No destructive schema repair is attempted.
    function adapter.MigrateSchema(done)
        local function migrate(i)
            if i>#missingFields then missingFields={};done(true);return end
            query(db,"ALTER TABLE "..STATS.." ADD COLUMN "..field_def(missingFields[i]),function(ok,err)
                if ok then migrate(i+1) else done(false,err) end
            end)
        end
        migrate(1)
    end
    local function absent_or_empty(result,done)
        query(db,"SELECT 1 AS present FROM "..STATS.." LIMIT 1",function(ok,rows)
            if not ok then done(false,rows);return end
            result.Empty=not rows[1];done(true,result)
        end)
    end
    function adapter.ReadReplica(done)
        -- Do not hide extra metadata rows; a database is owned by one HVM lineage.
        query(db,"SELECT * FROM "..META.." LIMIT 2",function(ok,rows)
            if not ok then done(false,rows);return end
            if not rows[1] then absent_or_empty({Exists=false},done);return end
            local row=rows[1]
            local seq=tonumber(row.last_seq)
            local state={Exists=true,ServerId=row.server_id,ReplicaId=row.replica_id,Epoch=row.epoch,
                LastSeq=seq,Phase=row.phase}
            if rows[2] or tonumber(row.singleton)~=1 or tonumber(row.schema_version)~=1
                or not safe_lineage(state) or not seq or seq<0 or seq>storage.MaxInteger or seq%1~=0
                or state.Phase~="bootstrap" and state.Phase~="active" then done(false,"schema_lineage");return end
            if seq==0 then absent_or_empty(state,done) else done(true,state) end
        end)
    end
    function adapter.ClaimEmptyReplica(meta,done)
        if not safe_lineage(meta) then done(false,"invalid_lineage");return end
        -- A single atomic guarded insert. An existing row is never overwritten.
        local sql="INSERT IGNORE INTO "..META.." (singleton,server_id,replica_id,epoch,last_seq,phase,schema_version) SELECT 1,"
            ..literal(meta.ServerId)..","..literal(meta.ReplicaId)..","..literal(meta.Epoch)..",0,'bootstrap',1 WHERE NOT EXISTS (SELECT 1 FROM "..STATS.." LIMIT 1)"
        query(db,sql,function(ok,err)
            if not ok then done(false,err);return end
            adapter.ReadReplica(done)
        end)
    end
    function adapter.ApplyBatch(meta,ops,done)
        if not safe_lineage(meta) or type(ops)~="table" or #ops<1 or #ops>32 then done(false,"invalid_batch");return end
        local stmts={"SELECT last_seq FROM "..META.." WHERE singleton=1 FOR UPDATE"}
        for i,op in ipairs(ops) do
            local seq=op.Seq
            if type(seq)~="number" or seq~=seq or seq<1 or seq>storage.MaxInteger or seq%1~=0
                or i>1 and seq~=ops[i-1].Seq+1 then done(false,"invalid_sequence");return end
            local kind=op.Kind
            if kind~="set" and kind~="delta" and kind~="barrier" then done(false,"invalid_operation");return end
            local phase=kind=="delta" and "active" or "bootstrap"
            local where=predicate(meta,seq-1,phase)
            if kind~="barrier" then
                if not storage.ValidIdentity(op.ID) or type(op.Delta)~="table" then done(false,"invalid_identity");return end
                local names,values,updates={"`steam_id`"},{literal(op.ID)},{}
                for _,field in ipairs(fields) do
                    local col="`"..field.."`";names[#names+1]=col;values[#values+1]=num(op.Delta[field])
                    local expr="VALUES("..col..")"
                    if kind=="delta" then
                        if storage.FieldModes[field]=="max" then expr="GREATEST("..col..","..expr..")"
                        else expr="LEAST("..storage.MaxIntegerSQL..","..col.."+"..expr..")" end
                    end
                    updates[#updates+1]=col.."="..expr
                end
                -- Conditional SELECT produces no row on retry/gap/mismatch.
                -- The metadata row is locked for the whole transaction.
                stmts[#stmts+1]="INSERT INTO "..STATS.." ("..list(names)..") SELECT "..list(values).." FROM "..META.." WHERE "..where
                    .." ON DUPLICATE KEY UPDATE "..list(updates)
            end
            stmts[#stmts+1]="UPDATE "..META.." SET last_seq="..num(seq)..(kind=="barrier" and ",phase='active'" or "").." WHERE "..where
        end
        transaction(db,stmts,function(ok,err)
            if not ok then done(false,err);return end
            -- A successful transaction may have been a guarded no-op. Only
            -- the authoritative checkpoint read permits deletion of our log.
            adapter.ReadReplica(done)
        end)
    end
    return adapter
end
storage.MySQLAdapter=make_adapter
