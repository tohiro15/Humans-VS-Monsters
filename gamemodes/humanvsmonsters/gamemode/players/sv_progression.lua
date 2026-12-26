-- Server-only rewards: record bounded actual actions, settle once at authoritative cutoff.
HVM.Progression=HVM.Progression or {}
local p=HVM.Progression
local cfg=type(HVM.Config.Progression)=="table" and HVM.Config.Progression or {}
local function number(v,max)
    v=tonumber(v)
    if not v or v~=v or v<0 or v>max then return 0 end
    return v
end
local function integer(v,max) local n=number(v,max);return n%1==0 and n or 0 end
local MAX_SAFE=9007199254740991
local levels={ [0]=0 }
local maxLevel=integer(cfg.MaxLevel,100)
local minActivity=integer(cfg.MinActivitySamples,3600)
local valid=maxLevel>=1 and minActivity>=1 and type(cfg.LevelCost)=="table"
if valid then
    for i=1,100 do
        local cost=integer(cfg.LevelCost[i],MAX_SAFE)
        if cost<1 or levels[i-1]>MAX_SAFE-cost then valid=false;break end
        levels[i]=levels[i-1]+cost
    end
end
if not valid and cfg.Enabled==true then
    local now=SysTime and SysTime() or os.clock()
    if not p.NextInvalidWarning or now>=p.NextInvalidWarning then
        p.NextInvalidWarning=now+60
        if HVM.Log and HVM.Log.Warn then HVM.Log.Warn("[Progression] Invalid level or activity configuration; XP rewards and level display disabled.") end
    end
end
local enabled=valid and cfg.Enabled==true
function p.DescribeXP(total)
    if not valid or total==nil then return end
    total=math.floor(number(total,9007199254740991))
    local level=0
    for i=1,maxLevel do if total<levels[i] then break end;level=i end
    return {level=level,levelXP=level==maxLevel and 0 or total-levels[level],nextLevelXP=level<maxLevel and levels[level+1]-levels[level] or 0,maxLevel=maxLevel}
end
-- Level edits retain the fractional progress within the destination level.
-- At max level excess XP has no progress fraction; moving down starts at
-- the destination threshold. Edits at an existing bound are no-ops.
function p.LevelTarget(total,delta)
    local d=p.DescribeXP(total)
    if not d or type(delta)~="number" or delta~=delta or delta%1~=0 then return end
    local level=math.max(0,math.min(maxLevel,d.level+delta))
    if level==d.level then return total end
    if level==maxLevel then return levels[level] end
    local cost=levels[level+1]-levels[level]
    local fraction=d.nextLevelXP>0 and d.levelXP/d.nextLevelXP or 0
    return levels[level]+math.min(cost-1,math.floor(cost*fraction))
end
local function effective(base)
    return HVM.Stats.EffectiveXP and HVM.Stats.EffectiveXP(base) or base and base.xp
end
local function credit(id,amount)
    if HVM.Stats.CreditXP then return HVM.Stats.CreditXP(id,amount) end
    if amount>0 then HVM.Stats.AddByID(id,"xp",amount) end
    return amount
end
local actions={KillMonster=true,KillHuman=true,EnemyDamage=true,DamageTaken=true,Revive=true,AllyHeal=true,PropFreeze=true,PropDestroy=true,PropDamage=true,Death=true,Downed=true,DownEnemy=true,MonsterRespawn=true}
local meaningful={KillMonster=true,KillHuman=true,EnemyDamage=true,Revive=true,AllyHeal=true,PropFreeze=true,PropDestroy=true,PropDamage=true,DownEnemy=true}
local rewards={}
for _,key in ipairs({"KillMonster","KillHuman","EnemyDamage","DamageTaken","Revive","AllyHeal","Repair","PropFreeze","PropDestroy","PropDamage","SurvivalSeconds","Survived","RoundCompleted","RoundWon","RoundLost","RiskSurvived","MatchWon","MatchLost","MatchDrawn","Death","Downed","DownEnemy","MonsterRespawn"}) do
    local r=type(cfg.Rewards)=="table" and cfg.Rewards[key] or nil
    r=type(r)=="table" and r or {}
    rewards[key]={Rate=number(r.Rate,1000000),MaxUnits=integer(r.MaxUnits,100000),PerTarget=integer(r.PerTarget,100000)}
end
local function award(key,units)local r=rewards[key];return r.Rate*math.min(r.MaxUnits,number(units,1000000000)) end
local function ledger(rec)
    rec.HVMXP=rec.HVMXP or {Units={},Targets={},Samples=0};return rec.HVMXP
end
function p.Record(rec,event,units,key)
    if not enabled or type(rec)~="table" or rec.Bot or rec.HVMStatsRun and rec.HVMStatsRun.Finalized then return false end
    units=number(units,1000000000);if units<=0 then return false end
    if event=="ActivitySample" then local l=ledger(rec);l.Samples=math.min(3600,l.Samples+math.min(1,units));return true end
    if not actions[event] then return false end
    local r=rewards[event];local l=ledger(rec)
    if r.PerTarget>0 and (type(key)~="string" and type(key)~="number" or #tostring(key)>96) then return false end
    if meaningful[event] then l.Meaningful=true end
    local delta=math.min(units,r.MaxUnits-(l.Units[event] or 0))
    if delta<=0 then return false end
    if r.PerTarget>0 then
        if type(key)~="string" and type(key)~="number" then return false end
        key=tostring(key);if #key>96 then return false end
        local targets=l.Targets[event] or {};l.Targets[event]=targets
        delta=math.min(delta,r.PerTarget-(targets[key] or 0));if delta<=0 then return false end
        targets[key]=(targets[key] or 0)+delta
    end
    l.Units[event]=(l.Units[event] or 0)+delta
    return true
end
function p.SettleRound(rec,run,won,status,match,options)
    if run.XPFinalized then return end
    run.XPFinalized=true
    if not enabled or not (run.HasBot==false or run.HasBot==true and cfg.RecordBotRounds==true and cfg.RewardBotRounds==true) then return end
    local l=ledger(rec);local risk=not (options and options.Forced) and run.Side=="human" and status=="alive" and rec.RiskSurvived==true
    -- Risk is a separate reward, not proof of normal participation.
    local qualified=l.Meaningful or l.Samples>=minActivity
    local action=0
    if qualified then
        for event,units in pairs(l.Units) do action=action+award(event,units) end
        action=action+award("SurvivalSeconds",(rec.Stats or {}).Survival or 0)
    end
    local amount=math.min(action,integer(cfg.MaxActionXPPerRound,1000000000))
    if qualified then
        amount=amount+award("RoundCompleted",1)+award(won and "RoundWon" or "RoundLost",1)
        if run.Side=="human" and (status=="alive" or status=="downed") then amount=amount+award("Survived",1) end
        match.XPWon=(match.XPWon or 0)+(won and 1 or 0);match.XPLost=(match.XPLost or 0)+(won and 0 or 1)
    end
    if risk then amount=amount+award("RiskSurvived",1) end
    amount=math.floor(amount)
    local before=effective(HVM.Stats.Cached and HVM.Stats.Cached(run.ID))
    if before then rec.XPLevelBefore=p.DescribeXP(before).level end
    amount=credit(run.ID,amount);rec.XPAward=amount
    if before then rec.XPLevelAfter=p.DescribeXP(math.min(MAX_SAFE,before+amount)).level end
end
function p.SettleMatch(id,row)
    if not enabled or row.XPFinalized then return end
    row.XPFinalized=true
    local w,l=row.XPWon or 0,row.XPLost or 0
    if w+l<math.max(1,integer(cfg.MatchMinRounds,10000)) then return end
    local amount=math.floor(award(w>l and "MatchWon" or l>w and "MatchLost" or "MatchDrawn",1))
    local before=effective(HVM.Stats.Cached and HVM.Stats.Cached(id))
    if before then row.XPLevelBefore=p.DescribeXP(before).level end
    amount=credit(id,amount);row.XPAward=amount
    if before then row.XPLevelAfter=p.DescribeXP(math.min(MAX_SAFE,before+amount)).level end
end
