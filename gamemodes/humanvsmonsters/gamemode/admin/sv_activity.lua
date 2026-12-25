-- Prospective staff activity. The server records only bounded UTC hourly
-- aggregates and ID-only lifetime duty; SAM provides current staff identity.
if not SERVER then return end
HVM.AdminActivity = HVM.AdminActivity or {}
local activity = HVM.AdminActivity
local PERMISSION = "hvm_admin_activity"
local REQUEST, RESPONSE = "HVM.AdminActivity.RequestV3", "HVM.AdminActivity.ResponseV3"
local HOUR, DAY = 3600, 86400

-- Preserve pending samples, session boundaries and rate limits across Lua refresh.
activity.State = activity.State or {
    sessions = {}, pending = {}, metadata = {}, input = {}, cooldown = {},
    epoch = os.time(), monotonic = SysTime()
}
local state = activity.State
state.archivedPending = state.archivedPending or {}
local function clock()
    local mono = SysTime()
    return mono, state.epoch + mono - state.monotonic
end

local function config()
    return HVM.Config.Administration and HVM.Config.Administration.Activity or {}
end
local function setting(key, default, lo, hi)
    local n = tonumber(config()[key])
    if not n or n ~= n then n = default end
    return math.max(lo, math.min(hi, math.floor(n)))
end
local function enabled() return config().Enabled == true end
local function interval() return setting("SampleSeconds", 5, 1, 30) end
local function idle_limit() return setting("IdleSeconds", 300, 30, 1800) end
local function retention() return setting("RetentionDays", 90, 1, 365) end
local function query_days() return math.min(retention(), setting("MaxQueryDays", 31, 1, 31)) end
local function max_staff() return setting("MaxStaff", 100, 1, 100) end
local function valid_id(id)
    return type(id) == "string" and #id == 17 and id:match("^%d+$") and id ~= "00000000000000000"
end
local function player_id(ply)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() then return end
    local id = ply:SteamID64()
    if valid_id(id) then return id end
end
local function register_permission()
    if sam and sam.permissions and sam.permissions.exists and sam.permissions.add
        and not sam.permissions.exists(PERMISSION) then
        sam.permissions.add(PERMISSION, "Other", "superadmin")
    end
end
local function staff(ply)
    if not sam or not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() then return false end
    -- Reject ordinary ranks before converting SteamID64 in per-command hooks.
    local authorized=type(ply.IsAdmin)=="function" and ply:IsAdmin()==true
    -- Custom SAM groups may be explicitly granted duty without inheriting
    -- admin. Other bypass permissions alone never make someone staff.
    if not authorized then
        local duty=HVM.AdminDuty
        if duty and duty.HasPermission then authorized=duty.HasPermission(ply,"admin_mode")==true
        else
            authorized=sam.permissions and sam.permissions.exists and sam.permissions.exists("admin_mode")
                and type(ply.HasPermission)=="function" and ply:HasPermission("admin_mode")==true
        end
    end
    return authorized and player_id(ply)~=nil or false
end
local function tracking_input()
    return enabled() or (tonumber((HVM.Config.Administration or {}).StaffAFKWarningSeconds) or 0)>0
end
function activity.CanView(ply)
    return enabled() and player_id(ply) ~= nil and sam and sam.permissions
        and sam.permissions.exists(PERMISSION) and type(ply.HasPermission) == "function"
        and ply:HasPermission(PERMISSION) == true or false
end

local function clean_text(value, bytes)
    value = tostring(value or ""):gsub("[%z\1-\31\127]", " ")
    if #value <= bytes then return value end
    -- Do not cut into the middle of a UTF-8 codepoint.
    local cut = bytes
    while cut > 0 and value:byte(cut + 1) and value:byte(cut + 1) >= 128 and value:byte(cut + 1) < 192 do
        cut = cut - 1
    end
    return value:sub(1, cut)
end

local function get_meta(ply, id, wall)
    local rank = type(ply.sam_getrank) == "function" and ply:sam_getrank() or ply:GetUserGroup()
    return {id=id, name=clean_text(ply:Nick(), 128), rank=clean_text(rank, 64), seen=math.floor(wall)}
end

-- Database writes are synchronous, small, SQLite transactions. Pending
-- deltas are discarded only after a successful COMMIT, including on failure.
local function query(statement)
    local rows = sql.Query(statement)
    if rows == false then return false, sql.LastError() end
    return true, rows
end
local function ready()
    if state.schemaVersion == 3 then return true end
    local ok = query("CREATE TABLE IF NOT EXISTS hvm_admin_staff (steam_id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL, rank TEXT NOT NULL, last_seen INTEGER NOT NULL)")
    if ok then
        ok = query("CREATE TABLE IF NOT EXISTS hvm_admin_hours (steam_id TEXT NOT NULL, utc_hour INTEGER NOT NULL, game_active REAL NOT NULL DEFAULT 0, duty REAL NOT NULL DEFAULT 0, duty_active REAL NOT NULL DEFAULT 0, outside REAL NOT NULL DEFAULT 0, outside_known INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (steam_id, utc_hour))")
    end
    -- Additive migration only. Existing hourly rows retain their historical
    -- duty/game values, but their outside-work time was not measured.
    if ok then
        local columns
        ok,columns=query("PRAGMA table_info(hvm_admin_hours)")
        local known={}
        for _,column in ipairs(ok and columns or {}) do known[column.name]=true end
        if ok and not known.outside then
            ok=query("ALTER TABLE hvm_admin_hours ADD COLUMN outside REAL NOT NULL DEFAULT 0")
        end
        if ok and not known.outside_known then
            ok=query("ALTER TABLE hvm_admin_hours ADD COLUMN outside_known INTEGER NOT NULL DEFAULT 0")
        end
    end
    if ok then ok = query("CREATE INDEX IF NOT EXISTS hvm_admin_hours_utc ON hvm_admin_hours (utc_hour)") end
    if ok then ok = query("CREATE TABLE IF NOT EXISTS hvm_admin_totals (steam_id TEXT PRIMARY KEY NOT NULL, duty REAL NOT NULL DEFAULT 0)") end
    -- Seed only already-recorded retained observations once per missing ID.
    -- No SAM playtime or historical rank dates become fabricated duty time.
    if ok then ok = query("INSERT OR IGNORE INTO hvm_admin_totals (steam_id,duty) SELECT steam_id,SUM(duty) FROM hvm_admin_hours GROUP BY steam_id HAVING SUM(duty)>0") end
    state.schemaVersion = ok and 3 or nil
    return state.schemaVersion == 3
end
local function cutoff(wall)
    return math.floor(wall / DAY) * DAY - (retention() - 1) * DAY
end
local function prune(wall)
    -- Historical records are retained only for the configured number of UTC days.
    local cut = cutoff(wall)
    for id, hours in pairs(state.pending) do
        for hour, row in pairs(hours) do
            if hour < cut then
                -- Retention can expire an unflushed hourly bucket during a
                -- database outage. Preserve its duty-only lifetime delta.
                state.archivedPending[id]=(state.archivedPending[id] or 0)+math.max(0,math.min(HOUR,row.duty or 0))
                hours[hour]=nil
            end
        end
        if next(hours) == nil then state.pending[id] = nil end
    end
    for id, meta in pairs(state.metadata) do
        if meta.seen < cut then state.metadata[id] = nil end
    end
    return cut
end
local function number_sql(n)
    -- GMod Lua numbers are doubles; never insert untrusted text, NaN or inf.
    return string.format("%.6f", math.max(0, math.min(3600, tonumber(n) or 0)))
end
function activity.Flush()
    if not ready() then return false end
    local _, wall = clock()
    local cut = prune(wall)
    if not query("BEGIN") then return false end
    local ok = true
    local function run(q)
        if ok then ok = query(q) end
    end
    -- SAM is the authoritative current directory. Do not duplicate new
    -- staff names/ranks in activity storage; older rows still follow retention.
    for id, total in pairs(state.archivedPending) do
        if total>0 then
            local key=sql.SQLStr(id)
            local seconds=string.format("%.6f",math.max(0,math.min(4294967294,total)))
            run("INSERT OR IGNORE INTO hvm_admin_totals (steam_id,duty) VALUES ("..key..",0)")
            run("UPDATE hvm_admin_totals SET duty=duty+"..seconds.." WHERE steam_id="..key)
        end
    end
    for id, hours in pairs(state.pending) do
        local key = sql.SQLStr(id)
        for hour, row in pairs(hours) do
            local where = " WHERE steam_id="..key.." AND utc_hour="..hour
            local known=row.outsideKnown==true and 1 or 0
            run("INSERT OR IGNORE INTO hvm_admin_hours (steam_id,utc_hour,outside_known) VALUES ("..key..","..hour..","..known..")")
            local game, duty, active, outside=number_sql(row.game),number_sql(row.duty),number_sql(row.active),number_sql(row.outside)
            -- Work and elapsed outside-work are disjoint; gameplay input can
            -- overlap work when extended access is granted. Retain the joint
            -- hourly bound and credit lifetime only by actual work increment.
            local capacity="MAX(0,3600-duty-outside)"
            local workDelta="MIN("..capacity..","..duty..")"
            local outsideDelta="MIN(MAX(0,"..capacity.."-"..workDelta.."),"..outside..")"
            if (row.duty or 0)>0 then
                run("INSERT OR IGNORE INTO hvm_admin_totals (steam_id,duty) VALUES ("..key..",0)")
                run("UPDATE hvm_admin_totals SET duty=duty+(SELECT "..workDelta.." FROM hvm_admin_hours"..where..") WHERE steam_id="..key)
            end
            run("UPDATE hvm_admin_hours SET game_active=MIN(3600,game_active+"..game.."), duty=duty+"..workDelta
                ..", duty_active=MIN(duty+"..workDelta..",duty_active+"..active.."), outside=outside+"..outsideDelta
                ..", outside_known=MIN(outside_known,"..known..")"..where)
        end
    end
    run("DELETE FROM hvm_admin_hours WHERE utc_hour < "..cut)
    run("DELETE FROM hvm_admin_staff WHERE last_seen < "..cut.." AND NOT EXISTS (SELECT 1 FROM hvm_admin_hours WHERE hvm_admin_hours.steam_id=hvm_admin_staff.steam_id)")
    if ok then ok = query("COMMIT") end
    if not ok then
        query("ROLLBACK")
        if HVM.Log and HVM.Log.Warn then HVM.Log.Warn("Staff activity save failed; pending deltas retained.") end
        return false
    end
    state.pending = {}
    state.archivedPending = {}
    state.metadata = {}
    return true
end

local function add_span(id, from, to, game, duty, active, outside, known)
    if to <= from or not (game or duty or active or outside) then return end
    local hours = state.pending[id] or {}
    state.pending[id] = hours
    while from < to do
        local hour = math.floor(from / HOUR) * HOUR
        local finish = math.min(to, hour + HOUR)
        local elapsed = finish - from
        local row = hours[hour]
        if not row then row={game=0,duty=0,active=0,outside=0,outsideKnown=known==true}
        elseif row.outsideKnown~=true or known~=true then row.outsideKnown=false end
        if game then row.game = row.game + elapsed end
        if duty then row.duty = row.duty + elapsed end
        if active then row.active = row.active + elapsed end
        if outside then row.outside=(row.outside or 0)+elapsed end
        hours[hour] = row
        from = finish
    end
end
local function classification(ply)
    local teamID = ply:Team()
    local teams = HVM.Teams
    local game=teams.IsPlayableTeam(teamID)==true
    local duty=HVM.AdminDuty
    local explicit=duty and duty.IsAuthorizedDuty and duty.IsAuthorizedDuty(ply)==true or false
    local extended=false
    if duty and duty.HasPermission then
        extended=duty.HasPermission(ply,"hvm_noclip_outside_duty")==true
    elseif sam and sam.permissions and sam.permissions.exists and sam.permissions.exists("hvm_noclip_outside_duty") then
        extended=type(ply.HasPermission)=="function" and ply:HasPermission("hvm_noclip_outside_duty")==true
    end
    local work=explicit or extended
    return explicit and "duty" or (extended and "extended" or (game and "game" or "none")),game,work
end

local function input_state(ply, mono)
    local current = state.input[ply]
    local uid = ply:UserID()
    if not current or current.uid ~= uid then
        current = {uid=uid, last=mono}
        state.input[ply] = current
    end
    return current
end
function activity.GetIdleSeconds(ply)
    if not player_id(ply) then return 0 end
    local mono = SysTime()
    return math.max(0, mono - input_state(ply, mono).last)
end

local function advance(id, session, mono, wall)
    local elapsed = math.max(0, math.min(mono - session.mono, interval() * 2))
    if elapsed > 0 then
        -- Never fabricate time during a stall or after a restart. Sample only
        -- the bounded interval ending now, with its previous known staff mode.
        local start = wall - elapsed
        local activeUntil = wall + math.min(0, session.input + idle_limit() - mono)
        local activeEnd=math.min(wall,activeUntil)
        if session.work==nil then
            -- A preserved pre-V3 session is finalized under its old rules.
            -- We cannot infer outside-work time retrospectively.
            if session.mode=="duty" then
                add_span(id,start,wall,false,true,false,false,false)
                add_span(id,start,activeEnd,false,false,true,false,false)
            elseif session.mode=="game" then
                add_span(id,start,activeEnd,true,false,false,false,false)
            end
        else
            if session.work then
                add_span(id,start,wall,false,true,false,false,true)
                add_span(id,start,activeEnd,false,false,true,false,true)
            else
                add_span(id,start,wall,false,false,false,true,true)
            end
            -- Actual gameplay input is independent of work permission.
            -- Extended staff playing can be active in both metrics.
            if session.game then add_span(id,start,activeEnd,true,false,false,false,true) end
        end
    end
    session.mono, session.wall = mono, wall
end
local function stop(ply, mono, wall)
    local session = state.sessions[ply]
    if session then
        advance(session.id, session, mono, wall)
        state.sessions[ply] = nil
    end
end

function activity.SamplePlayer(ply)
    if not IsValid(ply) then return end
    local mono, wall = clock()
    local id = player_id(ply)
    local isStaff=id~=nil and staff(ply)
    if not enabled() or not isStaff then
        stop(ply, mono, wall)
        if not isStaff or not tracking_input() then state.input[ply] = nil end
        return
    end
    local input = input_state(ply, mono)
    local session = state.sessions[ply]
    if session and (session.id ~= id or session.uid ~= input.uid) then
        stop(ply, mono, wall)
        session = nil
    end
    local mode,game,work=classification(ply)
    if not session then
        session={id=id,uid=input.uid,mono=mono,wall=wall,mode=mode,game=game,work=work,input=input.last}
        state.sessions[ply]=session
    else
        advance(id,session,mono,wall)
        session.mode,session.game,session.work=mode,game,work
        session.input=input.last
    end
    -- No new duplicate identity metadata; current name/rank come from SAM.
end

function activity.SampleAll()
    local current = {}
    for _, ply in ipairs(player.GetAll()) do
        current[ply] = true
        activity.SamplePlayer(ply)
    end
    for ply in pairs(state.sessions) do
        if not current[ply] then
            -- Missing disconnect hook: do not infer a disconnection timestamp.
            state.sessions[ply] = nil
        end
    end
    -- A viewer may have no active staff session (custom report permission,
    -- disabled collection or a demoted rank). Prune each connection-keyed
    -- map independently if a disconnect callback was missed.
    for _, map in ipairs({state.input,state.cooldown,state.requests or {}}) do
        for ply in pairs(map) do
            if not current[ply] then map[ply]=nil end
        end
    end
end

-- Trusted server-side activity marker; callers never supply a duration or
-- content. Successful SAM commands can be input even without movement.
local function mark_input(ply, mono, input)
    if mono - input.last >= idle_limit() then activity.SamplePlayer(ply) end
    input.last = mono
    local session = state.sessions[ply]
    if session then session.input = mono end
end
function activity.RecordInput(ply)
    if not tracking_input() or not staff(ply) then return end
    local mono = SysTime()
    mark_input(ply, mono, input_state(ply, mono))
end
hook.Add("SAM.RanCommand", "HVM.AdminActivity.CommandInput", function(ply)
    activity.RecordInput(ply)
end)
hook.Add("StartCommand", "HVM.AdminActivity.Input", function(ply, cmd)
    if not tracking_input() or not staff(ply) then return end
    local mono = SysTime()
    local input = input_state(ply, mono)
    local ang = cmd:GetViewAngles()
    local moved = cmd:GetButtons() ~= 0 or math.abs(cmd:GetForwardMove()) > 1
        or math.abs(cmd:GetSideMove()) > 1 or math.abs(cmd:GetUpMove()) > 1
    if input.pitch and ang then
        local dp = math.abs((ang.p - input.pitch + 180) % 360 - 180)
        local dy = math.abs((ang.y - input.yaw + 180) % 360 - 180)
        moved = moved or dp >= 0.5 or dy >= 0.5
    end
    if ang and (moved or not input.pitch) then input.pitch, input.yaw = ang.p, ang.y end
    if not moved then return end
    -- Attribute the pre-input idle interval before resetting activity time.
    mark_input(ply, mono, input)
end)

hook.Add("OnPlayerChangedTeam", "HVM.AdminActivity.Team", function(ply)
    activity.SamplePlayer(ply)
end)
hook.Add("SAM.ChangedPlayerRank", "HVM.AdminActivity.Rank", function(ply)
    activity.SamplePlayer(ply)
    if enabled() or next(state.pending) or next(state.archivedPending) or next(state.metadata) then activity.Flush() end
end)
hook.Add("PlayerDisconnected", "HVM.AdminActivity.Disconnect", function(ply)
    local mono, wall = clock()
    stop(ply, mono, wall)
    state.input[ply], state.cooldown[ply] = nil, nil
    if state.requests then state.requests[ply]=nil end
    if next(state.pending) or next(state.archivedPending) or next(state.metadata) then activity.Flush() end
end)
hook.Add("ShutDown", "HVM.AdminActivity.Shutdown", function()
    activity.SampleAll()
    if enabled() or next(state.pending) or next(state.archivedPending) or next(state.metadata) then activity.Flush() end
end)

-- Current staff directory comes from SAM, not the historical HVM activity
-- table. Its native SQL interface supports SQLite now and asynchronous MySQL.
-- The local lifetime aggregate is deliberately separate from hourly retention.
local MAX_ROSTER, MAX_U32 = 4096, 4294967295
local function rank_is_staff(rank)
    local ranks = sam and sam.ranks
    local known = ranks and ranks.get_ranks and ranks.get_ranks()
    if type(rank) ~= "string" or not known or not known[rank] then return false end
    if ranks.inherits_from and ranks.inherits_from(rank,"admin") then return true end
    return sam.permissions and sam.permissions.exists and sam.permissions.exists("admin_mode")
        and ranks.has_permission and ranks.has_permission(rank,"admin_mode") == true or false
end

local function uint32(value, fallback)
    local n = tonumber(value)
    if not n or n ~= n or n < 0 or n >= MAX_U32 then return fallback or 0 end
    return math.floor(n)
end
local function rank_expiry(value) return uint32(value,MAX_U32) end
local function expired(value, now)
    return value ~= 0 and value ~= MAX_U32 and value <= now
end
local function steamid64(classic)
    if type(classic) ~= "string" or #classic > 32
        or not classic:match("^STEAM_%d+:[01]:%d+$") then return end
    local id = util.SteamIDTo64(classic)
    if valid_id(id) then return id end
end

-- Keep search literal, case-insensitive for ASCII and Russian Cyrillic, even
-- without the SAM locale extension. No user search text becomes SQL.
local function folded(value)
    value = tostring(value or "")
    return (value:gsub("[A-Z]",function(c) return string.char(c:byte()+32) end)
        :gsub("\208([\144-\175])",function(c)
            local b=c:byte()
            if b<=159 then return string.char(208,b+32) end
            return string.char(209,b-32)
        end):gsub("\208\129", "\209\145"))
end

local function merge_current(stored,onlyID)
    local now = os.time()
    local rows, by_id = {}, {}
    if type(stored) ~= "table" or #stored > MAX_ROSTER then return nil end
    for _, entry in ipairs(stored) do
        local id = steamid64(entry.steamid)
        local expiry = rank_expiry(entry.expiry_date)
        if id and (not onlyID or id==onlyID) and rank_is_staff(entry.rank) and not expired(expiry,now) then
            local row = {id=id,steamid=entry.steamid,name=clean_text(entry.name,128),
                rank=clean_text(entry.rank,64),expiry=expiry,seen=uint32(entry.last_join),
                online=false,mode="none",idle=0}
            -- Native SAM has one unique steamid row. Defensive tie handling
            -- prefers the more recent observed login if old duplicate data exists.
            local old = by_id[id]
            if not old or old.seen < row.seen then by_id[id]=row end
        end
    end
    local _, wall = clock()
    for _, ply in ipairs(player.GetAll()) do
        local id = player_id(ply)
        if id and (not onlyID or id==onlyID) then
            local previous = by_id[id]
            -- Live rank changes/revokes win over the database result, including
            -- asynchronous write/read races during promotion or demotion.
            by_id[id] = nil
            if staff(ply) then
                local meta = get_meta(ply,id,wall)
                local expiry = rank_expiry(ply.sam_rank_expirydate)
                if expiry == MAX_U32 and previous and previous.rank == meta.rank then
                    expiry = previous.expiry
                end
                if not expired(expiry,now) then
                    local classic = ply:SteamID()
                    if steamid64(classic) ~= id then
                        classic = util.SteamIDFrom64(id)
                    end
                    if steamid64(classic) ~= id then classic = id end
                    local warning = tonumber((HVM.Config.Administration or {}).StaffAFKWarningSeconds)
                    local threshold = warning and warning>0 and math.max(30,warning) or idle_limit()
                    local idle = activity.GetIdleSeconds(ply)
                    local tag = idle>=threshold and math.min(1440,math.floor(idle/60))+1 or 0
                    by_id[id] = {id=id,steamid=classic,name=meta.name,rank=meta.rank,
                        expiry=expiry,seen=uint32(meta.seen),online=true,
                        mode=classification(ply),idle=tag}
                end
            end
        end
    end
    local online = 0
    for _, row in pairs(by_id) do
        rows[#rows+1] = row
        if row.online then online=online+1 end
    end
    return rows, online
end

local function query_current_staff(guard, callback)
    if not guard() then return end
    local SQL, ranks = sam and sam.SQL, sam and sam.ranks
    local known = ranks and ranks.get_ranks and ranks.get_ranks()
    if not SQL or type(SQL.Query) ~= "function" or type(SQL.Escape) ~= "function"
        or not SQL.IsConnected or not SQL.IsConnected() or type(known)~="table" then
        callback(nil)
        return
    end
    local names = {}
    for rank in pairs(known) do
        if rank_is_staff(rank) then
            names[#names+1] = SQL.Escape(rank)
            if #names>256 then callback(nil);return end
        end
    end
    local function done(stored)
        if not guard() then return end
        local rows, online = merge_current(stored)
        callback(rows,online)
    end
    if #names == 0 then done({});return end
    -- Exact current rank set + unexpired date from native SAM database.
    -- Unknown expiry is shown explicitly rather than assumed permanent.
    local statement = "SELECT steamid,name,rank,expiry_date,last_join FROM sam_players WHERE rank IN ("
        ..table.concat(names,",")..") AND (expiry_date IS NULL OR expiry_date=0 OR expiry_date>"
        ..math.floor(os.time())..") ORDER BY steamid ASC LIMIT "..(MAX_ROSTER+1)
    local ok = pcall(SQL.Query,statement,done,false)
    if not ok and guard() then callback(nil) end
end

-- Batched SQLite reads for eligible staff only. The lifetime table never
-- contains names/ranks; it stores only a SteamID64 and recorded duty seconds.
local function attach_duty(rows)
    if not ready() then return false end
    local totals = {}
    for offset=1,#rows,200 do
        local ids = {}
        for i=offset,math.min(#rows,offset+199) do
            ids[#ids+1]=sql.SQLStr(rows[i].id)
        end
        local ok, result = query("SELECT steam_id,duty FROM hvm_admin_totals WHERE steam_id IN ("..table.concat(ids,",")..")")
        if not ok then return false end
        for _, row in ipairs(result or {}) do totals[row.steam_id]=tonumber(row.duty) or 0 end
    end
    for _, row in ipairs(rows) do
        local total = (totals[row.id] or 0)+(state.archivedPending[row.id] or 0)
        -- Include current pending sample; transaction retry never increments the
        -- persisted aggregate twice, and once committed pending is cleared.
        for _, hour in pairs(state.pending[row.id] or {}) do
            total=total+math.max(0,math.min(HOUR,hour.duty or 0))
        end
        row.duty=math.max(0,math.min(MAX_U32-1,math.floor(total)))
    end
    return true
end
local function matches(row, field, needle)
    if needle == "" then return true end
    local function has(value) return folded(value):find(needle,1,true) ~= nil end
    if field==1 then return has(row.id) or has(row.steamid) end
    if field==2 then return has(row.name) end
    if field==3 then return has(row.rank) end
    return has(row.id) or has(row.steamid) or has(row.name) or has(row.rank)
end
local sort_keys = {
    [0]=function(row) return folded(row.name) end,
    [1]=function(row) return row.id end,
    [2]=function(row) return folded(row.rank) end,
    [3]=function(row) return row.duty end,
    [4]=function(row) return row.expiry==0 and MAX_U32-1 or row.expiry end,
    [5]=function(row) return row.online and 1 or 0 end
}
local function paginate(rows, online, options)
    local sort_key = sort_keys[options.sort]
    if not sort_key then return nil end
    local filtered = {}
    local needle = folded(clean_text(options.search,96))
    for _, row in ipairs(rows) do
        if matches(row,options.field,needle) then filtered[#filtered+1]=row end
    end
    -- Only duty sort depends on historical totals for all candidates.
    -- Other sorts need totals for the returned page, not an entire directory.
    local dutySort=options.sort==3
    if dutySort and not attach_duty(filtered) then return nil end
    for _,row in ipairs(filtered) do row.sortKey=sort_key(row) end
    table.sort(filtered,function(a,b)
        local x,y=a.sortKey,b.sortKey
        if x==y then return a.id<b.id end
        if options.desc then return x>y end
        return x<y
    end)
    local page_size=math.min(25,max_staff())
    local total=#filtered
    local page=math.max(1,math.min(options.page,math.max(1,math.ceil(total/page_size))))
    local result={}
    for i=(page-1)*page_size+1,math.min(page*page_size,total) do
        result[#result+1]=filtered[i]
    end
    if not dutySort and not attach_duty(result) then return nil end
    local _,wall=clock()
    return {rows=result,total=total,page=page,pageSize=page_size,online=online,
        days=query_days(),today=math.floor(wall/DAY)*DAY}
end

-- Server API kept explicit/async: every caller supplies an authorization
-- lease and current viewer, rechecked before native SAM reads or responses.
function activity.List(ply,options,callback,guard)
    local function allowed()
        return activity.CanView(ply) and (not guard or guard())
    end
    if not allowed() or type(options)~="table" or not sort_keys[options.sort]
        or type(options.page)~="number" or options.page<1 or options.page~=math.floor(options.page)
        or type(options.field)~="number" or options.field<0 or options.field>3 or options.field~=math.floor(options.field)
        or type(options.search)~="string" or #options.search>96 or type(options.desc)~="boolean" then return end
    activity.SampleAll()
    query_current_staff(allowed,function(rows,online)
        if not allowed() then return end
        if not rows then callback(nil);return end
        callback(paginate(rows,online,options))
    end)
end
function activity.IsCurrentStaff(ply,id,callback,guard)
    local function allowed()
        return activity.CanView(ply) and (not guard or guard())
    end
    if not allowed() or not valid_id(id) then return end
    local SQL=sam and sam.SQL
    if not SQL or type(SQL.Query)~="function" or type(SQL.Escape)~="function"
        or not SQL.IsConnected or not SQL.IsConnected() then callback(nil);return end
    local classic=util.SteamIDFrom64(id)
    if steamid64(classic)~=id then callback(false);return end
    -- Native SAM keys by classic SteamID. This detail query only needs the
    -- requested identity, never the entire offline roster. Recheck live role
    -- and expiry after SQL just as for the directory; live demotion wins.
    local statement="SELECT steamid,name,rank,expiry_date,last_join FROM sam_players WHERE steamid="
        ..SQL.Escape(classic).." AND (expiry_date IS NULL OR expiry_date=0 OR expiry_date>"
        ..math.floor(os.time())..") LIMIT 1"
    local function done(stored)
        if not allowed() then return end
        local rows=merge_current(stored,id)
        if not rows then callback(nil);return end
        callback(#rows>0)
    end
    local ok=pcall(SQL.Query,statement,done,false)
    if not ok and allowed() then callback(nil) end
end

local function read_history(id, first, last)
    local days=(last-first)/DAY
    if not valid_id(id) or days<1 or days>query_days() or days~=math.floor(days) or not ready() then return nil end
    local ok, stored = query("SELECT utc_hour,game_active,duty,duty_active,outside,outside_known FROM hvm_admin_hours WHERE steam_id="..sql.SQLStr(id).." AND utc_hour >= "..first.." AND utc_hour < "..last.." ORDER BY utc_hour ASC LIMIT "..(days*24))
    if not ok then return nil end
    local hours = {}
    for _, row in ipairs(stored or {}) do
        local hour = tonumber(row.utc_hour)
        if hour and hour >= first and hour < last and hour % HOUR == 0 then
            hours[hour]={game=tonumber(row.game_active) or 0,duty=tonumber(row.duty) or 0,
                active=tonumber(row.duty_active) or 0,outside=tonumber(row.outside) or 0,outsideKnown=tonumber(row.outside_known)==1}
        end
    end
    for hour, row in pairs(state.pending[id] or {}) do
        if hour >= first and hour < last then
            local previous=hours[hour] or {game=0,duty=0,active=0,outside=0,outsideKnown=true}
            hours[hour]={game=previous.game+(row.game or 0),duty=previous.duty+(row.duty or 0),
                active=previous.active+(row.active or 0),outside=previous.outside+(row.outside or 0),
                outsideKnown=previous.outsideKnown==true and row.outsideKnown==true}
        end
    end
    local result = {}
    local function seconds(n) return math.max(0, math.min(HOUR, math.floor(n or 0))) end
    for hour = first,last-HOUR,HOUR do
        local recorded=hours[hour]~=nil
        local row = hours[hour] or {}
        local work=seconds(row.duty)
        result[#result+1]={game=seconds(row.game),duty=work,active=math.min(work,seconds(row.active)),
            outside=math.min(HOUR-work,seconds(row.outside)),recorded=recorded,
            outsideKnown=recorded and row.outsideKnown==true or false}
    end
    return result, first, days
end

-- Keep the existing server-local latest-N-days helper for other consumers.
-- The client report exclusively uses the strict UTC calendar window below.
function activity.History(id, days)
    if type(days)~="number" or days<1 or days>query_days() or days~=math.floor(days) then return nil end
    local _,wall=clock()
    local today=math.floor(wall/DAY)*DAY
    return read_history(id,today-(days-1)*DAY,today+DAY)
end

local function month_days(year,month)
    if month==2 then
        local leap=year%4==0 and (year%100~=0 or year%400==0)
        return leap and 29 or 28
    end
    return (month==4 or month==6 or month==9 or month==11) and 30 or 31
end
function activity.MonthWindow(month)
    if type(month)~="number" or month~=math.floor(month) or month<0 or month>4294967295 or month%DAY~=0 then return nil end
    local _,wall=clock()
    local today=math.floor(wall/DAY)*DAY
    local cut=cutoff(wall)
    -- Early bounds avoid handing arbitrary epoch values to the OS calendar.
    if month>today or month+31*DAY<=cut then return nil end
    local ok,calendar=pcall(os.date,"!*t",month)
    if not ok or not calendar or calendar.day~=1 or calendar.hour~=0
        or calendar.min~=0 or calendar.sec~=0 then return nil end
    -- Pure UTC Gregorian arithmetic, independent of host timezone/DST.
    local nextMonth=month+month_days(calendar.year,calendar.month)*DAY
    local first=math.max(month,cut)
    local last=math.min(nextMonth,today+DAY)
    if last<=first then return nil end
    -- If MaxQueryDays<month, only the most recent allowed days in that
    -- particular month's retention intersection are included, never another month.
    first=math.max(first,last-query_days()*DAY)
    return first,last
end
function activity.HistoryMonth(id,month)
    if not valid_id(id) then return nil end
    local first,last=activity.MonthWindow(month)
    if not first then return nil end
    return read_history(id,first,last)
end

register_permission()
hook.Add("SAM.LoadedRanks", "HVM.AdminActivity.Permission", register_permission)
util.AddNetworkString(REQUEST)
util.AddNetworkString(RESPONSE)
net.Receive("HVM.AdminActivity.Request",function() end)
net.Receive("HVM.AdminActivity.RequestV2",function() end)
local modes = {none=0,game=1,duty=2,extended=3}
-- One current lease per requester. New requests supersede old ones; entity,
-- connection UserID, SteamID64 and permission must still match in async callback.
-- Invalidate snapshots when native SAM rank updates occur while SQL is pending.
state.requests = {}
state.rosterRevision = (state.rosterRevision or 0) + 1
local function changed_roster()
    state.rosterRevision = state.rosterRevision + 1
end
hook.Add("SAM.ChangedSteamIDRank","HVM.AdminActivity.RosterRevision",changed_roster)
hook.Add("SAM.ChangedPlayerRank","HVM.AdminActivity.RosterRevision",changed_roster)
for _, event in ipairs({"SAM.AddedRank","SAM.RemovedRank","SAM.RankNameChanged","SAM.ChangedInheritRank",
    "SAM.RankPermissionGiven","SAM.RankPermissionTaken","SAM.LoadedRanks"}) do
    hook.Add(event,"HVM.AdminActivity.RosterRevision",function()
        changed_roster()
        -- Attribute the elapsed interval to the previous staff/access state,
        -- then read the updated permission graph at the actual change boundary.
        activity.SampleAll()
    end)
end
local function valid_request(ply,request)
    return state.requests[ply]==request and activity.CanView(ply)
        and ply:UserID()==request.uid and player_id(ply)==request.id
end
local function begin_response(ply,request,ok)
    if not valid_request(ply,request) then return false end
    state.requests[ply]=nil -- consume exactly once, even on timeout
    net.Start(RESPONSE)
    net.WriteUInt(request.token,16)
    net.WriteUInt(request.mode,1)
    net.WriteBool(ok)
    return true
end
local function failure(ply,request)
    if begin_response(ply,request,false) then net.Send(ply) end
end
net.Receive(REQUEST,function(len, ply)
    if not activity.CanView(ply) or len < 17 or len > 815 then return end
    local now = SysTime()
    local last = state.cooldown[ply]
    if last and now-last<0.75 then return end
    state.cooldown[ply]=now
    local token, mode=net.ReadUInt(16),net.ReadUInt(1)
    local options,id,month
    if mode==0 then
        -- 17 header bits + page 16 + sort 3 + desc 1 + field 2 +
        -- string terminator 8 = 47 bits, then at most 96 literal bytes.
        if len<47 or (len-47)%8~=0 or len>47+96*8 then return end
        options={page=net.ReadUInt(16),sort=net.ReadUInt(3),desc=net.ReadBool(),
            field=net.ReadUInt(2),search=net.ReadString()}
        if options.page<1 or not sort_keys[options.sort] or #options.search~=(len-47)/8 then return end
    else
        -- 17 header bits + exact 17-digit ID and terminator (144 bits)
        -- + month UTC epoch UInt32 = 193 bits.
        if len~=193 then return end
        id,month=net.ReadString(),net.ReadUInt(32)
        if not valid_id(id) then return end
    end
    local request={token=token,mode=mode,uid=ply:UserID(),id=player_id(ply),revision=state.rosterRevision}
    state.requests[ply]=request
    local function guard()
        return valid_request(ply,request)
    end
    local function still_current()
        return guard() and request.revision==state.rosterRevision
    end
    -- A validly encoded but unavailable calendar month receives a private
    -- error without querying either SAM staff data or activity storage.
    if mode==1 and not activity.MonthWindow(month) then failure(ply,request);return end
    -- SAM SQL errors may log without invoking the callback (native drivers).
    -- A bounded timeout gives a permitted viewer an explicit failed query,
    -- never a fabricated empty roster. Stale/revoked requests send nothing.
    timer.Simple(4,function()
        if guard() then failure(ply,request)
        elseif state.requests[ply]==request then state.requests[ply]=nil end
    end)
    if mode==0 then
        activity.List(ply,options,function(result)
            if not still_current() or not result then failure(ply,request);return end
            if not begin_response(ply,request,true) then return end
            net.WriteUInt(#result.rows,8)
            net.WriteUInt(result.total,16)
            net.WriteUInt(result.page,16)
            net.WriteUInt(result.pageSize,8)
            net.WriteUInt(result.online,16)
            net.WriteUInt(result.days,6)
            net.WriteUInt(result.today,32)
            for _, row in ipairs(result.rows) do
                net.WriteString(row.id);net.WriteString(row.name);net.WriteString(row.rank);net.WriteString(row.steamid)
                net.WriteBool(row.online);net.WriteUInt(modes[row.mode] or 0,2);net.WriteUInt(row.seen,32)
                net.WriteUInt(row.idle or 0,11);net.WriteUInt(row.expiry,32);net.WriteUInt(row.duty,32)
            end
            net.Send(ply)
        end,still_current)
    else
        -- Validate independently of the visible filtered/paginated list. An
        -- offline current staff member is valid; a former staff ID is not.
        activity.IsCurrentStaff(ply,id,function(known)
            if not still_current() or not known then failure(ply,request);return end
            activity.SampleAll()
            local hours,first,days=activity.HistoryMonth(id,month)
            if not hours then failure(ply,request);return end
            if not begin_response(ply,request,true) then return end
            net.WriteString(id);net.WriteUInt(month,32);net.WriteUInt(first,32);net.WriteUInt(days,6)
            for _, hour in ipairs(hours) do
                net.WriteUInt(hour.game,12);net.WriteUInt(hour.duty,12);net.WriteUInt(hour.active,12);net.WriteUInt(hour.outside,12)
                net.WriteBool(hour.recorded==true);net.WriteBool(hour.outsideKnown==true)
            end
            net.Send(ply)
        end,still_current)
    end
end)

timer.Create("HVM.AdminActivity.Sample", interval(), 0, activity.SampleAll)
timer.Create("HVM.AdminActivity.Flush", setting("FlushSeconds",60,10,300), 0, function()
    activity.SampleAll()
    if enabled() or next(state.pending) or next(state.archivedPending) or next(state.metadata) then activity.Flush() end
end)
-- No historical backfill; this starts current sessions only.
activity.SampleAll()
if enabled() then activity.Flush() end


