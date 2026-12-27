-- Only deltas are written. No delayed Load can overwrite new activity.
HVM.Stats = HVM.Stats or {}
local stats = HVM.Stats
stats.Records = stats.Records or {}

local storage=HVM.Storage
local function clock()return SysTime()end
local function merge(dst,src)
    for _,field in ipairs(storage.Fields) do
        dst[field]=storage.Combine(field,dst[field],src[field])
    end
end
local function accrue(record)
    if not record.LastTime then return end
    local now=clock()
    local elapsed=math.max(0,now-record.LastTime)+(record.Fraction or 0)
    local seconds=math.floor(elapsed)
    record.Fraction=elapsed-seconds;record.LastTime=now
    record.Pending.play_seconds=storage.Combine("play_seconds",record.Pending.play_seconds,seconds)
end
local function identity(ply)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() then return end
    local id=ply:SteamID64()
    if storage.ValidIdentity(id) then return id end
end
stats.Identity=identity
local function record_for(id)
    local record=stats.Records[id]
    if not record then record={Pending={},ProfileDirty=true};stats.Records[id]=record end
    record.Pending=record.Pending or {}
    return record
end
function stats.Track(ply)
    local id=identity(ply)
    if not id then return end
    local record=record_for(id)
    if record.Player~=ply then
        accrue(record)
        record.Player,record.LastTime=ply,clock();record.ProfileDirty=true
    end
    return record,id
end
-- Role lottery may need a disconnected identity's historical baseline.
-- Keep the cache record until the role authority adopts it; the normal
-- bounded prefetch timer owns all retry reads, never the lottery/F4 path.
function stats.EnsureRoleBaseline(id)
    if not storage.ValidIdentity(id) then return false end
    record_for(id).NeedRoleBaseline=true
    return true
end
function stats.ReleaseRoleBaseline(id)
    local record=stats.Records[id]
    if record then record.NeedRoleBaseline=nil end
end
-- Stable identity writes are also valid for an already disconnected participant.
-- Only server calls this API; network requests never supply an identity.
function stats.AddByID(id,field,amount)
    if not storage.ValidIdentity(id) or not storage.FieldModes[field] then return false end
    if amount==nil then amount=1 end
    amount=storage.Normalize(amount)
    if amount<1 then return false end
    local record=record_for(id)
    record.Pending[field]=storage.Combine(field,record.Pending[field],amount)
    record.ProfileDirty=true
    return true
end
function stats.Add(ply,field,amount)
    local record,id=stats.Track(ply)
    if not record then return false end
    return stats.AddByID(id,field,amount)
end
-- Read only at connect/startup or timed retry. Do not start a DB read while
-- a write is in flight: asynchronous providers cannot then double-count Base+batch.
function stats.Prefetch(id,record)
    if not storage.Ready or record.Base or record.Loading or record.InFlight
        or (record.NextLoad or 0)>clock() or stats.Records[id]~=record then return false end
    local token={}
    record.Loading=token;record.LoadDeadline=clock()+10
    storage.Load(id,function(ok,base)
        if stats.Records[id]~=record or record.Loading~=token then return end
        record.Loading=nil;record.LoadDeadline=nil
        if ok and type(base)=="table" then
            local clean={}
            for _,field in ipairs(storage.Fields) do clean[field]=storage.Normalize(base[field]) end
            record.Base=clean
        else
            record.NextLoad=clock()+30
        end
        record.ProfileDirty=true
    end)
    return true
end
-- Pure snapshot of an identity's cached lifetime values, including changes
-- awaiting a commit. F4, chat commands and rendering cannot trigger SQL.
function stats.Cached(id)
    local record=stats.Records[id]
    if not record or not record.Base or record.InFlight==true then return end
    accrue(record)
    local result={}
    merge(result,record.Base)
    if type(record.InFlight)=="table" then merge(result,record.InFlight) end
    merge(result,record.Pending)
    return result
end
-- A monotonic debit counter supports reversible XP changes without signed
-- journal deltas or destructive aggregate writes. Existing xp is gross earned.
local MAX_XP=9007199254740991
function stats.EffectiveXP(base)
    if not base then return end
    return math.max(0,storage.Normalize(base.xp)-storage.Normalize(base.xp_debited))
end
function stats.CreditXP(id,amount)
    amount=storage.Normalize(amount)
    local requested=amount
    local base=stats.Cached(id)
    if base then amount=math.min(amount,MAX_XP-storage.Normalize(base.xp))
    else
        -- Keep a disconnected or temporarily unloaded award pending, but do
        -- not claim more units than the local pending accumulator can hold.
        local record=stats.Records[id]
        if record then
            local inFlight=type(record.InFlight)=="table" and storage.Normalize(record.InFlight.xp) or 0
            amount=math.min(amount,MAX_XP-storage.Combine("xp",record.Pending.xp,inFlight))
        end
    end
    if requested>amount and (stats.NextXPCapWarning or 0)<=clock() then
        stats.NextXPCapWarning=clock()+60
        HVM.Log.Warn("[Stats] Safe XP storage limit reached; award capped.")
    end
    if amount>0 and stats.AddByID(id,"xp",amount) then return amount end
    return 0
end
function stats.AdjustXP(ply,kind,amount)
    if not storage.Ready then return false,"Хранилище HVM временно недоступно." end
    local record,id=stats.Track(ply)
    if not record then return false,"Для этого игрока нет сохраняемого профиля." end
    local base=stats.Cached(id)
    if not base then return false,"Статистика ещё загружается. Повторите команду позже." end
    if type(amount)~="number" or amount~=amount or amount%1~=0 or amount==0
        or (kind=="xp" and math.abs(amount)>2147483647)
        or (kind=="level" and math.abs(amount)>100) then return false,"Недопустимое количество." end
    local before=stats.EffectiveXP(base);local target
    if kind=="xp" then
        -- Avoid floating-point overflow near the maximum safe integer.
        target=amount>0 and before+math.min(amount,MAX_XP-before) or math.max(0,before+amount)
    elseif kind=="level" and HVM.Progression and HVM.Progression.LevelTarget then
        target=HVM.Progression.LevelTarget(before,amount)
        if target==nil then return false,"Настройки уровней недоступны." end
    else return false,"Недопустимое действие." end
    local diff=target-before
    if diff==0 then return true,"Прогресс уже на указанной границе.",false end
    local field=diff>0 and "xp" or "xp_debited"
    if math.abs(diff)>MAX_XP-storage.Normalize(base[field]) then
        return false,"Достигнут предел безопасного хранения XP. Изменение не выполнено."
    end
    if not stats.AddByID(id,field,math.abs(diff)) then return false,"Изменение не выполнено." end
    -- Explicit moderation changes are flushed immediately where possible;
    -- existing pending/in-flight retry semantics retain a failed write.
    if stats.Flush then stats.Flush(id,record) end
    -- Successful acceptance in memory does not imply a durable commit. The
    -- existing callback folds a committed batch into Base; on failure or
    -- asynchronous completion it remains Pending/InFlight and will retry.
    local durable=storage.Normalize(record.Pending[field])==0 and not record.InFlight
    local status=durable and " Сохранено на диск." or " Применено в памяти, ещё не сохранено на диск; ожидает повторной записи. Не повторяйте команду."
    if kind=="xp" then
        return true,string.format("Опыт изменён: %+.0f XP.",diff)..status,true,durable,{Kind="xp",Delta=diff}
    end
    local from,to=HVM.Progression.DescribeXP(before),HVM.Progression.DescribeXP(target)
    return true,string.format("Уровень изменён: %d → %d.",from.level,to.level)..status,true,durable,
        {Kind="level",Delta=to.level-from.level,BeforeLevel=from.level,AfterLevel=to.level}
end
local function begin_flush(id,record)
    accrue(record)
    if record.InFlight or record.Loading or not storage.Ready then return end
    local batch,hasData={},false
    for _,field in ipairs(storage.Fields) do
        batch[field]=storage.Normalize(record.Pending[field])
        if batch[field]>0 then hasData=true end
    end
    if not hasData then
        if not record.Player and not record.NeedRoleBaseline then stats.Records[id]=nil end
        return
    end
    record.InFlight=batch;record.Pending={}
    return {ID=id,Delta=batch,Record=record}
end
local function complete(entry,ok,err)
    local id,record,batch=entry.ID,entry.Record,entry.Delta
    if stats.Records[id]~=record or record.InFlight~=batch then return end
    record.InFlight=nil
    if ok then
        if record.Base then merge(record.Base,batch) end
        if not record.Player then stats.Flush(id,record) end
    else
        merge(record.Pending,batch)
        HVM.Log.Warn("Statistics save failed for "..id..": "..tostring(err))
    end
    record.ProfileDirty=true
end
function stats.Flush(id,record)
    if (record.Player or record.NeedRoleBaseline) and not record.Base then stats.Prefetch(id,record) end
    local entry=begin_flush(id,record)
    if entry then storage.AddDelta(id,entry.Delta,function(ok,err)complete(entry,ok,err)end) end
end
local function run_group(entries)
    if #entries==0 then return end
    if #entries==1 or not storage.SupportsBatch() then
        for _,entry in ipairs(entries) do
            local item=entry
            storage.AddDelta(item.ID,item.Delta,function(ok,err)complete(item,ok,err)end)
        end
        return
    end
    storage.AddBatch(entries,function(ok,err)
        for _,entry in ipairs(entries) do complete(entry,ok,err) end
    end)
end
function stats.FlushAll()
    -- Collect only a bounded group per transaction. A callback can complete
    -- synchronously, but never sees partially detached per-player batches.
    local entries={}
    for id,record in pairs(stats.Records) do
        if (record.Player or record.NeedRoleBaseline) and not record.Base then stats.Prefetch(id,record) end
        local entry=begin_flush(id,record)
        if entry then entries[#entries+1]=entry end
        if #entries>=128 then run_group(entries);entries={} end
    end
    run_group(entries)
end

hook.Add("PlayerInitialSpawn","HVM.Stats.Track",function(ply)
    local record,id=stats.Track(ply)
    if record then stats.Prefetch(id,record) end
end)
hook.Add("PlayerDisconnected","HVM.Stats.Disconnect",function(ply)
    local id=ply:SteamID64()
    local record=stats.Records[id]
    if not record or record.Player~=ply then return end
    accrue(record)
    record.Player,record.LastTime=nil,nil
    -- Batch periodic saves avoid bursts when a group disconnects together;
    -- a final shutdown flush also includes detached identities.
end)
hook.Add("PlayerDeath", "HVM.Stats.Death", function(victim, _, attacker)
    -- Do not count synthetic addon notifications on a living/downed player.
    if not IsValid(victim) or victim:Alive() or victim.HVM_RoundInternalDeath then return end
    local grace=HVM.Round and HVM.Round.IsGraceEnvironmentalDeath and HVM.Round.IsGraceEnvironmentalDeath(victim)
    if HVM.Round and HVM.Round.IsDriving and HVM.Round.IsDriving()
        and (not grace and not HVM.Round.IsHuntOpen() and not HVM.Round.IsFinalizing(victim)
            or not HVM.Round.GetParticipant(victim)) then return end
    if victim.HVM_PendingSelection or not HVM.Teams.IsPlayableTeam(victim:Team()) then return end
    local serial=victim.HVM_SpawnSerial
    if serial~=nil and victim.HVM_StatsDeathSerial==serial then return end
    victim.HVM_StatsDeathSerial=serial
    stats.Add(victim, "deaths")
    if grace then return end -- lifetime environmental death, never a kill
    -- Total PvP kills, including bot victims. DrG's synthetic PlayerDeath
    -- can identify the controlled NPC rather than its player.
    if HVM.KillCredit then attacker = HVM.KillCredit.Resolve(attacker) end
    if IsValid(attacker) and attacker:IsPlayer() and attacker ~= victim
        and HVM.Teams.IsPlayableTeam(attacker:Team()) then stats.Add(attacker, "kills") end
end)
HVM.Events.Add("PlayerJoinedTeam", "HVM.Stats.Side", function(ply, teamID, previousTeam)
    if previousTeam == teamID then return end
    if teamID == HVM.Constants.Team.HUMANS then stats.Add(ply, "human_selections")
    elseif teamID == HVM.Constants.Team.MONSTERS then stats.Add(ply, "monster_selections") end
end)
-- Core initialization can fail transiently (e.g. unavailable local SQLite).
-- Retry only the failed local startup; never stop a healthy replica here.
local function initialize_storage()
    if storage.Ready or stats.StorageInitializing or (stats.NextStorageInit or 0)>clock() then return end
    local token={}
    stats.StorageInitializing=token
    local function done(ok,err)
        if stats.StorageInitializing~=token then return end
        stats.StorageInitializing=nil
        if not ok then stats.NextStorageInit=clock()+30;HVM.Log.Error(err);return end
        stats.NextStorageInit=nil
        for _,ply in ipairs(player.GetAll()) do
            local record,id=stats.Track(ply)
            if record then stats.Prefetch(id,record) end
        end
        stats.FlushAll()
    end
    local called=pcall(storage.Init,done)
    if not called then done(false,"Local storage initialization failed") end
end
HVM.Events.Add("CoreInitialized","HVM.Stats.Storage",function()
    stats.StorageInitRequested=true
    initialize_storage()
end)
-- Background retries are independent of whether F4 is open. An abandoned
-- async read has no authority once its token expires; delayed callbacks are
-- ignored. A failed write is never guessed/retried until its callback.
timer.Create("HVM.Stats.Prefetch",5,0,function()
    if stats.StorageInitRequested and not storage.Ready then initialize_storage() end
    local budget=8
    for id,record in pairs(stats.Records) do
        if record.Loading and record.LoadDeadline and clock()>=record.LoadDeadline then
            record.Loading=nil;record.LoadDeadline=nil;record.NextLoad=clock()+10
        end
        if (record.Player or record.NeedRoleBaseline) and budget>0 and stats.Prefetch(id,record) then budget=budget-1 end
    end
end)
timer.Create("HVM.Stats.Save",60,0,stats.FlushAll)
hook.Add("ShutDown","HVM.Stats.Flush",stats.FlushAll)

-- Match aggregation. The driver invokes these only at authoritative state
-- transitions, never from result publication or client-facing commands.
stats.MatchSerial=stats.MatchSerial or 1
stats.MatchLedger=stats.MatchLedger or {}
local function side(rec)
    if rec.Team==HVM.Constants.Team.HUMANS then return "human" end
    if rec.Team==HVM.Constants.Team.MONSTERS then return "monster" end
end
local function competitive_bots()
    return (HVM.Config.Progression or {}).RecordBotRounds==true
end
function stats.RoundStarted(records)
    local hasBot=false
    for ply,rec in pairs(records) do
        if rec.Status=="alive" and (rec.Bot==true or IsValid(ply) and ply:IsBot()) then hasBot=true end
    end
    for ply,rec in pairs(records) do
        if rec.Status=="alive" and side(rec) and not rec.HVMStatsRun then
            local id=identity(ply)
            if id then rec.HVMStatsRun={ID=id,Match=stats.MatchSerial,Side=side(rec),
                Competitive=not hasBot or competitive_bots(),HasBot=hasBot} end
        end
    end
end
function stats.RoundFinished(records,winner,options)
    options=options or {}
    for _,rec in pairs(records) do
        local run=rec.HVMStatsRun
        if run and run.Match==stats.MatchSerial and not run.Finalized then
            run.Finalized=true
            if run.Competitive and options.Competitive and (winner=="humans" or winner=="monsters") then
                local id,prefix=run.ID,run.Side
                local status=rec.Status
                if status=="withdrawn" and rec.WithdrawAt and options.Cutoff and rec.WithdrawAt>options.Cutoff then status=rec.BeforeWithdrawStatus end
                if status=="withdrawn" then stats.AddByID(id,prefix.."_rounds_abandoned",1)
                else
                    local won=winner==prefix.."s"
                    stats.AddByID(id,prefix.."_rounds_"..(won and "won" or "lost"),1)
                    local values=rec.Stats or {}
                    for _,name in ipairs({"Kills","Deaths","Damage"}) do stats.AddByID(id,prefix.."_"..name:lower(),values[name] or 0) end
                    local scorer=HVM.Round and HVM.Round.Results and HVM.Round.Results.Points
                    if scorer then
                        -- Results scores the individually floored authoritative metrics.
                        local score=0;local normalized={}
                        for _,name in ipairs({"Kills","Deaths","Damage","Healing","Revives","Repairs","Survival","Points"}) do
                            normalized[name]=math.min(4294967295,storage.Normalize(values[name]))
                        end
                        score=scorer(normalized)
                        stats.AddByID(id,prefix.."_points",score)
                        stats.AddByID(id,prefix.."_best_points",score)
                    end
                    if prefix=="human" then
                        stats.AddByID(id,"human_props_built",values.PropsBuilt or 0)
                        stats.AddByID(id,"human_repairs_hp",values.Repairs or 0)
                        stats.AddByID(id,"human_healing_hp",values.Healing or 0)
                        stats.AddByID(id,"human_revives",values.Revives or 0)
                        if (status=="dead" or status=="respawning") and rec.DeathAt and options.Cutoff
                            and rec.DeathAt>options.Cutoff then status=rec.BeforeDeathStatus or "alive" end
                        -- Downed players count for human victory until finally dead; the
                        -- separate spawn-risk bonus still requires a fully alive player.
                        if status=="alive" or status=="downed" then stats.AddByID(id,"human_survived_rounds",1) end
                    else stats.AddByID(id,"monster_props_destroyed",values.PropsDestroyed or 0) end
                    local ledger=stats.MatchLedger[id] or {Won=0,Lost=0}
                    stats.MatchLedger[id]=ledger
                    if won then ledger.Won=ledger.Won+1 else ledger.Lost=ledger.Lost+1 end
                    if HVM.Progression then HVM.Progression.SettleRound(rec,run,won,status,ledger,options) end
                end
            end
        end
    end
end
function stats.MatchFinished(competitive,records)
    if stats.MatchFinalized==stats.MatchSerial then return end
    stats.MatchFinalized=stats.MatchSerial
    if not competitive then return end
    for id,row in pairs(stats.MatchLedger) do
        if row.Won+row.Lost>0 then
            local outcome=row.Won>row.Lost and "won" or row.Lost>row.Won and "lost" or "drawn"
            stats.AddByID(id,"matches_"..outcome,1)
            if HVM.Progression then HVM.Progression.SettleMatch(id,row) end
        end
    end
    for _,rec in pairs(records or {}) do
        local run=rec.HVMStatsRun
        local row=run and stats.MatchLedger[run.ID]
        if row then
            rec.MatchXPAward=row.XPAward
            rec.MatchXPLevelBefore=row.XPLevelBefore;rec.MatchXPLevelAfter=row.XPLevelAfter
        end
    end
end
function stats.ResetMatch()
    stats.MatchSerial=stats.MatchSerial+1;stats.MatchLedger={};stats.MatchFinalized=nil
end
-- Construction counts only successful registered props (never a spawn request),
-- in real grace/active play. Destruction counts only the enemy managed prop's
-- real health reaching zero, not Undo, map cleanup or the warmup reset.
function stats.PropBuilt(ply)
    local round=HVM.Round
    if not round or not round.IsDriving or not round.IsDriving() then return end
    local rec=round.GetParticipant(ply)
    if not rec or rec.Status~="alive" or side(rec)~="human" then return end
    local state=round.GetState()
    if not (round.IsHuntOpen() or state.Phase=="preparation" and round.GetPreparationStage(state)=="grace") then return end
    rec.Stats.PropsBuilt=(rec.Stats.PropsBuilt or 0)+1
end
function stats.PropDestroyed(ply,owner)
    local round=HVM.Round
    if not round or not round.IsHuntOpen or not round.IsHuntOpen() then return end
    local rec,other=round.GetParticipant(ply),round.GetParticipant(owner)
    if not rec or not other or rec.Status~="alive" or side(rec)~="monster" or side(other)~="human" then return end
    rec.Stats.PropsDestroyed=(rec.Stats.PropsDestroyed or 0)+1
end
