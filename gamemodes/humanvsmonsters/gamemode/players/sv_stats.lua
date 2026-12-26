-- Only deltas are written. No delayed Load can overwrite new activity.
HVM.Stats = HVM.Stats or {}
local stats = HVM.Stats
stats.Records = stats.Records or {}

local function accrue(record)
    if not record.LastTime then return end
    local now = SysTime()
    local elapsed = math.max(0, now - record.LastTime) + (record.Fraction or 0)
    local seconds = math.floor(elapsed)
    record.Fraction = elapsed - seconds
    record.LastTime = now
    record.Pending.play_seconds = (record.Pending.play_seconds or 0) + seconds
end

function stats.Track(ply)
    if not IsValid(ply) or ply:IsBot() then return end
    local id = ply:SteamID64()
    if not id or #id ~= 17 or not id:match("^%d+$") then return end
    local record = stats.Records[id]
    if not record then
        record = { Pending = {} }
        stats.Records[id] = record
    end
    if record.Player ~= ply then
        accrue(record)
        record.Player, record.LastTime = ply, SysTime()
    end
    return record
end

function stats.Add(ply, field)
    local record = stats.Track(ply)
    if not record then return end
    record.Pending[field] = (record.Pending[field] or 0) + 1
end

function stats.Flush(id, record)
    accrue(record)
    if record.InFlight then return end
    local batch, hasData = {}, false
    for _, field in ipairs(HVM.Storage.Fields) do
        batch[field] = record.Pending[field] or 0
        if batch[field] > 0 then hasData = true end
    end
    if not hasData then
        if not record.Player then stats.Records[id] = nil end
        return
    end
    record.InFlight = true
    record.Pending = {}
    HVM.Storage.AddDelta(id, batch, function(ok, err)
        record.InFlight = false
        if not ok then
            for field, value in pairs(batch) do
                record.Pending[field] = (record.Pending[field] or 0) + value
            end
            HVM.Log.Warn("Statistics save failed for " .. id .. ": " .. tostring(err))
            return
        end
        if not record.Player then stats.Flush(id, record) end
    end)
end

function stats.FlushAll()
    for id, record in pairs(stats.Records) do stats.Flush(id, record) end
end

hook.Add("PlayerInitialSpawn", "HVM.Stats.Track", function(ply)
    stats.Track(ply)
end)
hook.Add("PlayerDisconnected", "HVM.Stats.Disconnect", function(ply)
    local id = ply:SteamID64()
    local record = stats.Records[id]
    if not record or record.Player ~= ply then return end
    accrue(record)
    record.Player, record.LastTime = nil, nil
    stats.Flush(id, record)
end)
hook.Add("PlayerDeath", "HVM.Stats.Death", function(victim, _, attacker)
    if victim.HVM_RoundInternalDeath then return end
    if HVM.Round and HVM.Round.IsDriving and HVM.Round.IsDriving()
        and (not HVM.Round.IsHuntOpen() and not HVM.Round.IsFinalizing(victim)
            or not HVM.Round.GetParticipant(victim)) then return end
    if victim.HVM_PendingSelection or not HVM.Teams.IsPlayableTeam(victim:Team()) then return end
    local serial=victim.HVM_SpawnSerial
    if serial~=nil and victim.HVM_StatsDeathSerial==serial then return end
    victim.HVM_StatsDeathSerial=serial
    stats.Add(victim, "deaths")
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
HVM.Events.Add("CoreInitialized", "HVM.Stats.Storage", function()
    HVM.Storage.Init(function(ok, err)
        if not ok then HVM.Log.Error(err) return end
        for _, ply in ipairs(player.GetAll()) do stats.Track(ply) end
        stats.FlushAll()
    end)
end)
timer.Create("HVM.Stats.Save", 60, 0, stats.FlushAll)
hook.Add("ShutDown", "HVM.Stats.Flush", stats.FlushAll)
