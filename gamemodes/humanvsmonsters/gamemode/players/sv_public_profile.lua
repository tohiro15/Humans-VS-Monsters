-- Public levels and on-demand profiles use only the authoritative Stats
-- cache. No SQL, personal snapshot fields or network-client identities are
-- accepted as authority. Only the requested, currently connected row is sent.
if not SERVER then return end
local public,stats,storage=HVM.PublicProfile,HVM.Stats,HVM.Storage
util.AddNetworkString(public.Request);util.AddNetworkString(public.Response)
local UINT=4294967295
local function number(value)return math.min(UINT,storage.Normalize(value))end
local function level_of(record)
    if not record.Base or record.InFlight==true then return end
    local xp={}
    -- Same sum semantics as Stats.Cached, without merging every lifetime
    -- statistic or accruing playtime just to publish a lightweight level.
    for _,field in ipairs({"xp","xp_debited"}) do
        local value=storage.Combine(field,record.Base[field],record.Pending and record.Pending[field])
        if type(record.InFlight)=="table" then value=storage.Combine(field,value,record.InFlight[field]) end
        xp[field]=value
    end
    local total=stats.EffectiveXP(xp)
    local d=total and HVM.Progression.DescribeXP(total)
    return d and d.level
end
timer.Create("HVM.PublicProfile.Level",1,0,function()
    for id,record in pairs(stats.Records) do
        local ply=record.Player
        if IsValid(ply) and stats.Identity(ply)==id then
            local level=public.IsTarget(ply) and level_of(record) or nil
            local published=level or -1
            if ply:GetNWInt(public.LevelKey,-1)~=published then ply:SetNWInt(public.LevelKey,published) end
        end
    end
end)
local function field_value(snapshot,path)
    local value=snapshot
    for key in path:gmatch("[^.]+") do
        if type(value)~="table" then return 0 end
        value=value[key]
    end
    return number(value)
end
local requestTimes=setmetatable({},{__mode="k"})
net.Receive(public.Request,function(length,viewer)
    -- token16 + entity index16 + UserID32 + exact SteamID64 and terminator144
    if length~=208 or not stats.Identity(viewer) then return end
    local now=SysTime()
    if (requestTimes[viewer] or 0)>now then return end
    requestTimes[viewer]=now+1
    local token,index,uid,id=net.ReadUInt(16),net.ReadUInt(16),net.ReadUInt(32),net.ReadString()
    if not storage.ValidIdentity(id) then return end
    local target=Entity(index)
    if not public.IsTarget(target) or target:UserID()~=uid or stats.Identity(target)~=id then return end
    local record=stats.Records[id]
    if not record or record.Player~=target then return end
    -- Reuse the production F4 aggregate calculation on demand. Whitelist
    -- every outgoing field: identity metadata, lottery and XP never cross.
    local snapshot=stats.ProfileSnapshot(target)
    local ready=type(snapshot)=="table" and snapshot.ready==true and type(snapshot.overall)=="table"
        and type(snapshot.human)=="table" and type(snapshot.monster)=="table"
    local level=level_of(record)
    net.Start(public.Response)
    net.WriteUInt(token,16);net.WriteUInt(index,16);net.WriteUInt(uid,32)
    net.WriteUInt(level or 127,7);net.WriteBool(ready)
    if ready then
        for _,field in ipairs(public.Fields) do net.WriteUInt(field_value(snapshot,field),32) end
    end
    net.Send(viewer)
end)
hook.Add("PlayerDisconnected","HVM.PublicProfile.Clear",function(ply)requestTimes[ply]=nil end)
