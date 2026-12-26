-- Authoritative fair role lottery, independent of body lifecycle.
local round=HVM.Round
local roles=round.Roles or {}
round.Roles=roles
roles.History=roles.History or {}
roles.Covered=roles.Covered or {}
roles.Declined=roles.Declined or {}
roles.AbortExcluded=roles.AbortExcluded or {}
local monster=HVM.Constants.Team.MONSTERS
-- Future VIP integration: server-owned callback; absent hook grants no bonus.
roles.HasVIP=roles.HasVIP or function(ply) return hook.Run("HVM.Round.VIPPriority",ply)==true end
local function settings()return (HVM.Config.Rounds or {}).Roles or {} end
local function finite(v,default,low,high)
    v=tonumber(v) or default
    if v~=v then v=default end
    return math.max(low,math.min(high,v))
end
function roles.Identity(ply)
    if not IsValid(ply) then return end
    if ply:IsBot() then return "bot:"..tostring(ply:UserID()) end
    local id=ply:SteamID64()
    if type(id)=="string" and #id==17 and id:match("^%d+$") and id~="00000000000000000" then return id end
    return "session:"..tostring(ply:UserID())
end
-- A refusal is scoped to the current reservation cycle; stable identity
-- prevents reconnecting into its replacement draw, not future human play.
function roles.MarkDeclinedIdentity(id)
    if type(id)=="string" and #id>0 then roles.Declined[id]=true end
end
function roles.MarkDeclined(ply)
    roles.MarkDeclinedIdentity(roles.Identity(ply))
end
function roles.IsDeclined(ply)
    local id=roles.Identity(ply);return id~=nil and roles.Declined[id]==true
end
function roles.ClearDeclined() roles.Declined={} end
function roles.RecordAbortedDeclines()
    for id in pairs(roles.Declined) do roles.AbortExcluded[id]=true end
end
-- A refusal expires at the next boundary, but an aborted start must not
-- immediately assign the same person again. The profile uses the same rule.
function roles.IsIdentityExcluded(id,nextBoundary)
    return id~=nil and (roles.AbortExcluded[id]==true or (not nextBoundary and roles.Declined[id]==true))
end
function roles.IsLotteryExcluded(ply)
    return roles.IsIdentityExcluded(roles.Identity(ply))
end
function roles.LotteryEligibleCount(list)
    local n=0
    for _,ply in ipairs(list) do if not roles.IsLotteryExcluded(ply) then n=n+1 end end
    return n
end
function roles.ConfirmHumanReady(ply)
    local id=roles.Identity(ply);if id then roles.AbortExcluded[id]=nil end
end
-- Stats owns the single baseline read and includes all outstanding deltas
-- from its cache. During DB outages keep exact role events in a fixed-size
-- aggregate, not a forever-failed record or a growing list of Player objects.
roles.PendingSync=roles.PendingSync or {}
local fields={"role_opportunities","role_wait_reset_total","role_monster_hunts"}
local function valid_identity(id)
    return HVM.Storage and HVM.Storage.ValidIdentity and HVM.Storage.ValidIdentity(id)==true
end
local function warn(message)
    if HVM.Log and HVM.Log.Warn then HVM.Log.Warn(message) end
end
local function count(value)
    return math.floor(finite(value,0,0,9007199254740991))
end
local function ensure_baseline(rec)
    if rec.Ensured then return end
    local stats=HVM.Stats
    if stats and stats.EnsureRoleBaseline and stats.EnsureRoleBaseline(rec.ID) then rec.Ensured=true end
end
local function enqueue_delta(rec,field,value)
    if value>0 then rec.Outbox[field]=(rec.Outbox[field] or 0)+value end
end
local function drain(rec)
    local stats=HVM.Stats
    if not stats or not stats.AddByID then return false end
    for _,field in ipairs(fields) do
        local value=rec.Outbox[field] or 0
        -- Accepted means handed to Stats' lossless pending/in-flight path.
        -- Never resubmit the same accepted delta after a partial rejection.
        if value>0 and stats.AddByID(rec.ID,field,value) then rec.Outbox[field]=nil end
    end
    if next(rec.Outbox)~=nil then return false end
    if rec.Ensured and stats.ReleaseRoleBaseline then
        stats.ReleaseRoleBaseline(rec.ID);rec.Ensured=nil
    end
    roles.PendingSync[rec.ID]=nil
    return true
end
local function reconcile(rec)
    if not rec.Persistent then return end
    if rec.PersistenceReady then
        if next(rec.Outbox)~=nil or rec.Ensured then drain(rec) end
        return
    end
    ensure_baseline(rec)
    local stats=HVM.Stats
    local base=stats and stats.Cached and stats.Cached(rec.ID)
    if type(base)~="table" or not stats.AddByID then
        if not rec.Ready and CurTime()>=(rec.LoadDeadline or math.huge) then
            rec.Ready=true
            warn("[Roles] Storage unavailable; using current-session fairness until recovery.")
        end
        return
    end
    local pending=rec.Pending
    local baseWait=math.max(0,count(base.role_opportunities)-count(base.role_wait_reset_total))
    -- If a monster was played, the first hunt resets the *historical*
    -- wait too. Later resets are already in the session aggregate.
    local reset=pending.Reset+(pending.FirstMonster and baseWait or 0)
    rec.Wait=(pending.FirstMonster and 0 or baseWait)+pending.Wait
    rec.Hunts=count(base.role_monster_hunts)+pending.Hunts
    enqueue_delta(rec,"role_opportunities",pending.Opp)
    enqueue_delta(rec,"role_wait_reset_total",reset)
    enqueue_delta(rec,"role_monster_hunts",pending.Hunts)
    -- Detach once, before writes. Cached() may include these AddByID deltas
    -- on the very next call; never adopt that baseline again.
    rec.Pending=nil
    rec.PersistenceReady=true;rec.Ready=true
    drain(rec)
end
local function apply_pending(rec,isMonster,refused)
    local pending=rec.Pending
    pending.Opp=pending.Opp+1
    if isMonster then
        pending.Reset=pending.Reset+pending.Wait+1
        pending.Hunts=pending.Hunts+1;pending.FirstMonster=true;pending.Wait=0
    elseif refused then
        pending.Reset=pending.Reset+1
    else pending.Wait=pending.Wait+1 end
end
local function update_session(rec,isMonster,refused)
    if isMonster then rec.Wait=0;rec.Hunts=rec.Hunts+1
    elseif not refused then rec.Wait=rec.Wait+1 end
end
local function new_record(id,legacy)
    local persistent=valid_identity(id) and true or false
    local rec={Version=2,ID=id,Persistent=persistent,Wait=0,Hunts=0,
        Ready=not persistent,Outbox={},LoadDeadline=CurTime()+5}
    if persistent then
        rec.Pending={Opp=0,Reset=0,Hunts=0,Wait=0,FirstMonster=false}
    end
    if legacy then
        rec.Wait,rec.Hunts=count(legacy.Wait),count(legacy.Hunts)
        if legacy.Ready and not legacy.Failed then
            -- Existing successful records already wrote their live events.
            -- Do not replay their baseline on AutoRefresh.
            rec.Ready=true;rec.PersistenceReady=persistent;rec.Pending=nil
        else
            -- Old failed records do not contain a complete historical event
            -- ledger. Preserve session fairness until the cache loads, but
            -- never fabricate the unrecorded past rounds.
            rec.Ready=not persistent or legacy.Ready==true
            if legacy.Failed then warn("[Roles] Legacy failed history had incomplete counters; future starts will be retained.") end
            for _,event in ipairs(legacy.Events or {}) do
                if rec.Pending then apply_pending(rec,event.Monster==true,event.Refused==true) end
                update_session(rec,event.Monster==true,event.Refused==true)
            end
        end
    end
    -- Replace a legacy rec: an outstanding callback from the previous
    -- script instance sees a different identity and cannot overwrite it.
    roles.History[id]=rec
    if persistent and not rec.PersistenceReady then roles.PendingSync[id]=rec end
    return rec
end
function roles.Get(ply)
    local id=roles.Identity(ply)
    if not id then return end
    local rec=roles.History[id]
    if not rec or rec.Version~=2 then rec=new_record(id,rec) end
    reconcile(rec)
    return rec
end
function roles.Apply(rec,ply,isMonster,refused)
    if not rec then return end
    reconcile(rec)
    if rec.Persistent then
        if rec.PersistenceReady then
            enqueue_delta(rec,"role_opportunities",1)
            if isMonster then
                enqueue_delta(rec,"role_wait_reset_total",rec.Wait+1)
                enqueue_delta(rec,"role_monster_hunts",1)
            elseif refused then enqueue_delta(rec,"role_wait_reset_total",1) end
            roles.PendingSync[rec.ID]=rec
            drain(rec)
        else apply_pending(rec,isMonster,refused) end
    end
    update_session(rec,isMonster,refused)
end
-- Include disconnected identities that started a hunt while storage was
-- unavailable. A rotating cursor avoids starving late entries when the
-- first unresolved baseline stays offline. Stats handles read retries.
local syncList,syncIndex={},1
local function sync_pending()
    if syncIndex>#syncList then
        syncList={};syncIndex=1
        for id,rec in pairs(roles.PendingSync) do syncList[#syncList+1]=rec end
    end
    for _=1,8 do
        local rec=syncList[syncIndex]
        if not rec then break end
        syncIndex=syncIndex+1
        if roles.History[rec.ID]==rec and roles.PendingSync[rec.ID]==rec then reconcile(rec) end
    end
end
if timer and timer.Create then timer.Create("HVM.Round.RoleHistory.Reconcile",1,0,sync_pending) end
hook.Add("ShutDown","HVM.Round.RoleHistory.Pending",function()
    local before,unresolved=0,0
    local entries={}
    for _,rec in pairs(roles.PendingSync) do entries[#entries+1]=rec end
    for _,rec in ipairs(entries) do
        local had=rec.PersistenceReady
        local outstanding=next(rec.Outbox)~=nil
        reconcile(rec)
        if (not had and rec.PersistenceReady) or outstanding then before=before+1 end
        if roles.PendingSync[rec.ID] then unresolved=unresolved+1 end
    end
    if before>0 and HVM.Stats and HVM.Stats.FlushAll then HVM.Stats.FlushAll() end
    if unresolved>0 then warn("[Roles] Unresolved persistent role histories at shutdown: "..unresolved) end
end)
function roles.Capacity(n)
    return HVM.Teams.GetMonsterSlotLimit(n)
end
-- Exact fixed-size inclusion sampling: capped probabilities sum to k.
-- Independent random order avoids favoring a particular adjacent pair.
function roles.Probabilities(weights,k)
    local n=#weights;local p={};if k<=0 then for i=1,n do p[i]=0 end return p end
    if k>=n then for i=1,n do p[i]=1 end return p end
    local sum=0;for _,w in ipairs(weights) do sum=sum+w end
    local left,remaining=k,sum
    local active={};for i=1,n do active[i]=true end
    while true do
        local removed=false
        local scale=left/remaining
        for i,w in ipairs(weights) do
            if active[i] and scale*w>=1 then active[i]=false;p[i]=1;left=left-1;remaining=remaining-w;removed=true end
        end
        if not removed then
            for i,w in ipairs(weights) do if active[i] then p[i]=left*w/remaining end end
            return p
        end
    end
end
-- The authoritative draw and purely observational forecast share exactly
-- the same weighting, coverage tiers and slot count. No storage reads/RNG
-- on the forecast path.
local function groups_for(list,forecast,nextBoundary)
    local groups={{},{},{}}
    local s=settings()
    local waitCap=finite(s.MaxWait,10,0,100)
    local bonus=finite(s.NewPlayerBonus,2,0,10)
    local multiplier=finite(s.VIPMultiplier,1.15,1,2)
    for _,ply in ipairs(list) do
        local id=roles.Identity(ply)
        local excluded=roles.IsIdentityExcluded(id,nextBoundary)
        if not excluded then
            local record=roles.History[id]
            if not forecast then record=roles.Get(ply) end
            if record and record.Ready then
                local covered=roles.Covered[id]
                local tier=covered and 3 or ply:IsBot() and 2 or 1
                local w=1+finite(record.Wait,0,0,waitCap)+(record.Hunts==0 and bonus or 0)
                if roles.HasVIP and roles.HasVIP(ply)==true then w=w*multiplier end
                groups[tier][#groups[tier]+1]={Ply=ply,Weight=w}
            end
        end
    end
    return groups
end
-- Keep the same tier boundaries for forecasts and draws. Shuffling and
-- threshold sampling remain exclusive to Draw, including empty tiers.
local function tier_probabilities(group,remaining)
    local weights={}
    for i,entry in ipairs(group) do weights[i]=entry.Weight end
    local count=math.min(remaining,#group)
    return count,roles.Probabilities(weights,count)
end
local function empty_chances(list)
    local chance={}
    for _,ply in ipairs(list) do chance[ply]=0 end
    return chance
end
function roles.ComputeProbabilities(list,k,nextBoundary)
    local chance=empty_chances(list)
    for _,group in ipairs(groups_for(list,true,nextBoundary)) do
        local count,p=tier_probabilities(group,k)
        for i,entry in ipairs(group) do chance[entry.Ply]=p[i] end
        k=k-count
    end
    return chance
end
function roles.Draw(list,k,random)
    random=random or math.random
    local groups=groups_for(list,false,false)
    local picked,chance={},empty_chances(list)
    for _,group in ipairs(groups) do
        for i=#group,2,-1 do
            local j=math.min(i,1+math.floor(random()*i))
            group[i],group[j]=group[j],group[i]
        end
        local count,p=tier_probabilities(group,k)
        local threshold,cumulative,selected=random(),0,0
        for i,entry in ipairs(group) do
            chance[entry.Ply]=p[i]
            cumulative=cumulative+p[i]
            if selected<count and cumulative>threshold then
                picked[entry.Ply]=true
                selected=selected+1
                threshold=threshold+1
            end
        end
        k=k-count
    end
    return picked,chance
end
function roles.Commit(records)
    for ply,rec in pairs(records) do
        if rec.Status=="alive" and IsValid(ply) and not rec.RoleHistoryCommitted then
            local isMonster=rec.Team==monster
            local played=roles.Get(ply)
            if played then
                -- Once per committed round record, independent of later
                -- disconnects or repeat result publications.
                rec.RoleHistoryCommitted=true
                if isMonster then roles.Covered[roles.Identity(ply)]=true end
                roles.Apply(played,ply,isMonster,rec.RefusedMonster and not isMonster)
            end
        end
    end
end
-- Coverage follows the map series; current-attempt refusals are separate.
function roles.Reset()roles.Covered={};roles.AbortExcluded={};roles.ClearDeclined() end
function roles.Planned(list,completed)
    local config=(HVM.Config.Rounds or {}).DynamicRounds or {}
    local max=math.floor(finite(config.Max,6,1,20))
    local min=math.floor(finite(config.Min,2,1,max))
    local k=roles.Capacity(#list)
    local outstanding=0
    for _,p in ipairs(list) do if not roles.Covered[roles.Identity(p)] then outstanding=outstanding+1 end end
    return math.min(max,math.max(min,completed+(k>0 and math.ceil(outstanding/k) or 0)))
end
hook.Add("PlayerInitialSpawn","HVM.Round.RoleHistory",function(ply) roles.Get(ply) end)
