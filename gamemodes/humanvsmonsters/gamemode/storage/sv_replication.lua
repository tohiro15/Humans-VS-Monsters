-- Server-only replication coordinator. SQLite is always the durable cache
-- and journal. No game-facing read blocks on a remote connection.
local storage=HVM.Storage
local rep=storage.Replication or {}
storage.Replication=rep
if rep.Stop then rep.Stop() end
rep.Generation=rep.Generation or 0
rep.State="local_only"
local clock=SysTime
local RETRY={5,10,20,40,60}
local MAX_SAFE=storage.MaxInteger
local function plain(s,max)
    if type(s)~="string" or #s<1 or #s>max or not s:find("%S") then return false end
    for i=1,#s do
        local byte=s:byte(i)
        if byte<32 or byte==127 then return false end
    end
    return true
end
local function token(s,max)
    return plain(s,max) and s:match("^[%w_%.%-]+$")~=nil
end
local function configuration(cfg)
    if type(cfg)~="table" or cfg.Backend~="auto" then return nil,"disabled" end
    local c=cfg.MySQL
    if type(c)~="table" or c.Adapter~="mysqloo" or not plain(c.Host,255)
        or not plain(c.Database,64) or not plain(c.User,128) or not plain(c.Password,512)
        or not token(c.ServerId,64) then return nil,"incomplete_config" end
    local port=tonumber(c.Port)
    if not port or port~=port or port%1~=0 or port<1 or port>65535 then return nil,"invalid_port" end
    if c.TLSCA~=nil and c.TLSCA~="" and not plain(c.TLSCA,1024) then return nil,"invalid_tls_config" end
    local config={Host=c.Host,Port=port,Database=c.Database,User=c.User,Password=c.Password,ServerId=c.ServerId,
        TLSCA=c.TLSCA and c.TLSCA~="" and c.TLSCA or nil}
    -- Identification of this destination deliberately excludes the username
    -- and password, so rotating credentials doesn't invalidate a journal.
    -- Different endpoint/database/server ID needs explicit operator recovery.
    local parts={config.Host:lower(),tostring(port),config.Database,config.ServerId}
    local destination=""
    for _,part in ipairs(parts) do destination=destination..#part..":"..part end
    config.Destination=destination
    return config
end
rep.ValidateConfig=configuration
local safeReasons={disabled=true,incomplete_config=true,invalid_port=true,module_missing=true,module_api=true,
    connection_failed=true,disconnected=true,query_failed=true,query_api=true,query_aborted=true,
    transaction_api=true,transaction_failed=true,transaction_aborted=true,timeout=true,
    schema_engine=true,schema_metadata=true,schema_identity=true,schema_field=true,schema_lineage=true,schema_triggers=true,
    tls_unavailable=true,invalid_tls_config=true,
    invalid_lineage=true,invalid_batch=true,invalid_sequence=true,invalid_operation=true,invalid_identity=true,
    destination_changed=true,remote_nonempty=true,lineage_mismatch=true,checkpoint_conflict=true,
    local_journal=true,checkpoint_stalled=true,adapter_unavailable=true,local_unavailable=true,
    remote_missing=true,ready=true,connected=true,replicating=true,bootstrap=true,connecting=true}
local function code(reason)return type(reason)=="string" and safeReasons[reason] and reason or "local_journal" end
local function set_state(state,reason)
    reason=code(reason)
    local changed=rep.State~=state or rep.Reason~=reason
    rep.State,rep.Reason=state,reason
    -- No raw exception, host, user, password or SQL escapes this boundary.
    local at=clock()
    if changed and (rep.NextLog or 0)<=at and HVM.Log and HVM.Log.Warn then
        HVM.Log.Warn("[Storage] "..state.." ("..reason..")")
        rep.NextLog=at+10
    end
end
local function abandon()
    rep.Generation=rep.Generation+1
    rep.Busy=nil;rep.Deadline=nil
    local adapter=rep.Adapter;rep.Adapter=nil
    if adapter and type(adapter.Disconnect)=="function" then pcall(adapter.Disconnect) end
end
local function fallback(reason)
    abandon()
    rep.Failures=math.min((rep.Failures or 0)+1,#RETRY)
    -- Bounded jitter avoids synchronized retries after an outage.
    rep.NextAttempt=clock()+RETRY[rep.Failures]+math.random()*0.5
    set_state("fallback",reason)
end
local function conflict(reason)
    abandon()
    set_state("conflict",reason)
end
local function fail_remote(reason)
    if reason=="schema_lineage" or reason=="schema_engine" or reason=="schema_metadata"
        or reason=="schema_identity" or reason=="schema_field" or reason=="schema_triggers"
        or reason=="remote_nonempty" then conflict(reason)
    else fallback(reason) end
end
function rep.Stop()
    abandon()
    rep.Local=nil;rep.Config=nil;rep.Failures=0;rep.NextAttempt=nil
    set_state("local_only","disabled")
end
local function metadata()
    if not rep.Local or type(rep.Local.ReadReplicaState)~="function" then return false,"local_unavailable" end
    local called,ok,result=pcall(rep.Local.ReadReplicaState)
    if not called or not ok or type(result)~="table" then return false,"local_journal" end
    return true,result
end
local function matching(remote,localState)
    return remote.Exists==true and remote.ServerId==rep.Config.ServerId
        and remote.ReplicaId==localState.ReplicaId and remote.Epoch==localState.Epoch
end
local function accept_checkpoint(remote,localState)
    if type(remote)~="table" or not matching(remote,localState) then
        conflict(remote and remote.Exists==false and "remote_missing" or "lineage_mismatch");return false
    end
    local seq=remote.LastSeq
    if type(seq)~="number" or seq~=seq or seq%1~=0 or seq<localState.LastAck or seq>localState.SentThrough
        or seq>MAX_SAFE or seq==0 and remote.Empty~=true
        or remote.Phase~=(seq<localState.BarrierSeq and "bootstrap" or "active") then
        conflict("checkpoint_conflict");return false
    end
    if seq>localState.LastAck then
        local called,ok=pcall(rep.Local.AckThrough,seq)
        if not called or not ok then conflict("local_journal");return false end
    end
    return true,seq
end
local function call(name,seconds,callback,...)
    local adapter=rep.Adapter
    if not adapter or type(adapter[name])~="function" then fallback("adapter_unavailable");return end
    local generation=rep.Generation
    local ticket={}
    rep.Busy=ticket;rep.Deadline=clock()+seconds
    local args={...}
    args[#args+1]=function(ok,value)
        if rep.Generation~=generation or rep.Busy~=ticket then return end
        rep.Busy=nil;rep.Deadline=nil
        if not ok then fail_remote(value);return end
        callback(value)
    end
    local ok=pcall(adapter[name],unpack(args))
    if not ok and rep.Generation==generation and rep.Busy==ticket then fallback("adapter_unavailable") end
end
local function ready(remote)
    local ok,localState=metadata()
    if not ok then conflict("local_journal");return end
    if not localState.Bound then conflict("local_journal");return end
    local valid,seq=accept_checkpoint(remote,localState)
    if not valid then return end
    rep.Failures=0
    if seq==localState.HighSeq then set_state("online","ready")
    else set_state("syncing","replicating") end
end
local function prepare_empty(remote)
    local ok,localState=metadata()
    if not ok then conflict("local_journal");return end
    if localState.Bound then ready(remote);return end
    -- A crash after claiming the remote but before the local snapshot can
    -- resume this exact lineage only if it is still empty at sequence zero.
    if not matching(remote,localState) then conflict("lineage_mismatch");return end
    if remote.LastSeq~=0 or remote.Phase~="bootstrap" or remote.Empty~=true then conflict("remote_nonempty");return end
    set_state("bootstrap","bootstrap")
    call("MigrateSchema",60,function()
        local called,bound=pcall(rep.Local.PrepareBootstrap,rep.Config.ServerId,rep.Config.Destination)
        if not called or not bound then conflict("local_journal");return end
        ready(remote)
    end)
end
local function reconcile(remote)
    local ok,localState=metadata()
    if not ok then conflict("local_journal");return end
    if localState.Bound then
        if type(remote)~="table" or not matching(remote,localState) then
            conflict(remote and remote.Exists==false and "remote_missing" or "lineage_mismatch");return
        end
        local seq=remote.LastSeq
        if type(seq)~="number" or seq~=seq or seq<localState.LastAck or seq>localState.SentThrough or seq%1~=0
            or seq==0 and remote.Empty~=true
            or remote.Phase~=(seq<localState.BarrierSeq and "bootstrap" or "active") then conflict("checkpoint_conflict");return end
        call("MigrateSchema",60,function()ready(remote)end)
        return
    end
    if type(remote)~="table" then fallback("query_failed");return end
    if remote.Exists==true then prepare_empty(remote);return end
    if remote.Empty~=true then conflict("remote_nonempty");return end
    local claim={ServerId=rep.Config.ServerId,ReplicaId=localState.ReplicaId,Epoch=localState.Epoch}
    call("ClaimEmptyReplica",15,prepare_empty,claim)
end
local function connect()
    local ok,localState=metadata()
    if not ok then conflict("local_journal");return end
    if localState.Bound and (localState.Destination~=rep.Config.Destination or localState.ServerId~=rep.Config.ServerId) then
        conflict("destination_changed");return
    end
    if type(storage.MySQLAdapter)~="function" then fallback("adapter_unavailable");return end
    abandon()
    local created,adapter=pcall(storage.MySQLAdapter,rep.Config)
    if not created or type(adapter)~="table" or type(adapter.Connect)~="function" then fallback("adapter_unavailable");return end
    rep.Adapter=adapter
    local generation=rep.Generation
    local ticket={}
    rep.Busy=ticket;rep.Deadline=clock()+5
    set_state("connecting","connecting")
    local called=pcall(adapter.Connect,function(success,reason)
        if rep.Generation~=generation or rep.Busy~=ticket then return end
        rep.Busy=nil;rep.Deadline=nil
        if not success then fallback(reason);return end
        call("CheckSchema",60,function()
            call("ReadReplica",15,reconcile)
        end)
    end,function(reason)
        if rep.Generation==generation and rep.Adapter==adapter then fallback(reason) end
    end)
    if not called and rep.Generation==generation and rep.Busy==ticket then fallback("adapter_unavailable") end
end
function rep.Start(localDriver,cfg)
    rep.Stop()
    rep.Local=localDriver
    local config,reason=configuration(cfg)
    rep.Config=config
    if not config then set_state("local_only",reason);return end
    -- Initialization of SQLite already succeeded. Connecting on the next
    -- timer tick prevents an optional dependency from delaying gameplay.
    rep.NextAttempt=clock()
    set_state("fallback","connecting")
end
function rep.Tick()
    if not rep.Config or rep.State=="local_only" or rep.State=="conflict" then return end
    local at=clock()
    if rep.Busy then
        if at>=(rep.Deadline or math.huge) then fallback("timeout") end
        return
    end
    if rep.State=="fallback" then
        if at>=(rep.NextAttempt or 0) then connect() end
        return
    end
    if rep.State~="online" and rep.State~="syncing" then return end
    local called,ok,ops,localState=pcall(rep.Local.PeekOutbox,16)
    if not called or not ok or type(localState)~="table" then conflict("local_journal");return end
    if #ops==0 then
        set_state("online","ready")
        -- A low-rate remote heartbeat detects a dropped idle connection or
        -- checkpoint restored externally; no synchronous ping/wait calls.
        if at>=(rep.NextHeartbeat or 0) then
            rep.NextHeartbeat=at+30
            local heartbeatAck=localState.LastAck
            call("ReadReplica",15,function(remote)
                if type(remote)~="table" or remote.LastSeq~=heartbeatAck then conflict("checkpoint_conflict");return end
                ready(remote)
            end)
        end
        return
    end
    local previous=localState.LastAck
    local marked,sent=pcall(rep.Local.MarkSent,ops)
    if not marked or not sent then conflict("local_journal");return end
    set_state("syncing","replicating")
    call("ApplyBatch",30,function(remote)
        local good,state=metadata()
        if not good then conflict("local_journal");return end
        if type(remote)~="table" or type(remote.LastSeq)~="number" or remote.LastSeq>ops[#ops].Seq then
            conflict("checkpoint_conflict");return
        end
        local valid,seq=accept_checkpoint(remote,state)
        if not valid then return end
        if seq<=previous then conflict("checkpoint_stalled");return end
        rep.Failures=0;rep.NextHeartbeat=clock()+30
        if seq==state.HighSeq then set_state("online","ready") end
    end,localState,ops)
end
function storage.GetStatus()
    local ok,localState=metadata()
    return {State=rep.State,Reason=rep.Reason or "disabled",LocalReady=storage.Ready==true,
        Pending=ok and localState.HighSeq-localState.LastAck or nil,
        Bound=ok and localState.Bound or false}
end
-- AutoRefresh cancels the old generation above, but Stats intentionally
-- does not reinitialize a healthy local driver. Resume just the transport
-- using its already initialized journal, without rerunning local migrations.
if storage.Ready and storage.Driver then
    rep.Start(storage.Driver,HVM.Config.Storage or {})
end
if timer and timer.Create then timer.Create("HVM.Storage.Replication",1,0,rep.Tick) end
if hook and hook.Add then hook.Add("ShutDown","HVM.Storage.RemoteStop",rep.Stop) end
if concommand and concommand.Add then
    concommand.Add("hvm_storage_status",function(ply)
        -- Server console only, never a request/reply with configuration data.
        if IsValid(ply) then return end
        local status=storage.GetStatus()
        print("[HVM Storage] "..status.State.." / "..status.Reason.." | local="..tostring(status.LocalReady)
            .." | pending="..tostring(status.Pending or "?"))
    end)
end
