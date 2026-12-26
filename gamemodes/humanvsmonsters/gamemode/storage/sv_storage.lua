-- Callback contract: callback(ok, resultOrError). Drivers may answer asynchronously.
HVM.Storage = HVM.Storage or {}
local storage = HVM.Storage
storage.Drivers = storage.Drivers or {}
storage.Fields = {
    "play_seconds","kills","deaths","human_selections","monster_selections",
    "role_opportunities","role_wait_reset_total","role_monster_hunts","xp","xp_debited",
    "human_rounds_won","human_rounds_lost","human_rounds_drawn","human_rounds_abandoned",
    "monster_rounds_won","monster_rounds_lost","monster_rounds_drawn","monster_rounds_abandoned",
    "matches_won","matches_lost","matches_drawn",
    "human_kills","human_deaths","human_damage","human_points","human_best_points",
    "monster_kills","monster_deaths","monster_damage","monster_points","monster_best_points",
    "human_props_built","human_repairs_hp","human_revives","human_healing_hp",
    "human_survived_rounds","monster_props_destroyed"
}
storage.FieldModes={}
for _,field in ipairs(storage.Fields) do storage.FieldModes[field]="sum" end
storage.FieldModes.human_best_points="max"
storage.FieldModes.monster_best_points="max"
-- Keep the same exact-integer ceiling in memory, SQLite and MySQL. SQL
-- literals must be decimal digits even when Lua tostring uses an exponent.
local MAX_SAFE=9007199254740991
storage.MaxInteger=MAX_SAFE
storage.MaxIntegerSQL=string.format("%.0f",MAX_SAFE)
function storage.ValidIdentity(id)
    return type(id)=="string" and #id==17 and id:match("^%d+$")~=nil
end
function storage.Normalize(value)
    local n=tonumber(value) or 0
    if n~=n or n==math.huge or n==-math.huge then return 0 end
    return math.max(0,math.min(MAX_SAFE,math.floor(n)))
end
function storage.IntegerSQL(value)
    return string.format("%.0f",storage.Normalize(value))
end

-- Copy only declared fields. Never retain a caller-owned table while an
-- asynchronous driver is working. Missing fields are zero, including MAXs.
function storage.NormalizeFields(row)
    local result={}
    for _,field in ipairs(storage.Fields) do
        result[field]=storage.Normalize(row and row[field])
    end
    return result
end

function storage.Combine(field,left,right)
    left,right=storage.Normalize(left),storage.Normalize(right)
    if storage.FieldModes[field]=="max" then return math.max(left,right) end
    return math.min(MAX_SAFE,left+right)
end

function storage.RegisterDriver(name, driver)
    storage.Drivers[name] = driver
end

function storage.Init(done)
    storage.Ready=false
    if storage.Replication then storage.Replication.Stop() end
    local cfg=HVM.Config.Storage or {}
    local name=cfg.Backend or "auto"
    -- Both modes use the durable local cache; auto may additionally journal
    -- to an external database when a complete configuration is supplied.
    local driver=storage.Drivers[name=="auto" and "sqlite" or name]
    if not driver then done(false,"Storage driver not installed");return end
    storage.Driver=driver
    driver.Init(function(ok,err)
        storage.Ready=ok==true
        if ok and storage.Replication then storage.Replication.Start(driver,cfg) end
        done(ok,err)
    end)
end

function storage.AddDelta(id, delta, done)
    if not storage.Ready then done(false, "Storage not ready") return end
    if not storage.ValidIdentity(id) or type(delta)~="table" then done(false,"Invalid delta");return end
    storage.Driver.AddDelta(id,storage.NormalizeFields(delta),done)
end

-- Every row succeeds or fails together. Drivers without an atomic batch API
-- keep the existing single-row path; never report partial commits as success.
function storage.SupportsBatch()
    return storage.Ready and storage.Driver and type(storage.Driver.AddBatch)=="function"
end
function storage.AddBatch(entries,done)
    if not storage.SupportsBatch() then done(false,"Batch storage unavailable");return end
    if type(entries)~="table" or #entries<1 or #entries>128 then done(false,"Invalid batch");return end
    local clean,seen={},{}
    for _,entry in ipairs(entries) do
        if type(entry)~="table" or not storage.ValidIdentity(entry.ID) or seen[entry.ID] or type(entry.Delta)~="table" then done(false,"Invalid batch identity");return end
        seen[entry.ID]=true
        clean[#clean+1]={ID=entry.ID,Delta=storage.NormalizeFields(entry.Delta)}
    end
    storage.Driver.AddBatch(clean,done)
end

function storage.Load(id, done)
    if not storage.Ready then done(false, "Storage not ready") return end
    if not storage.ValidIdentity(id) then done(false, "Invalid SteamID64") return end
    storage.Driver.Load(id, done)
end
