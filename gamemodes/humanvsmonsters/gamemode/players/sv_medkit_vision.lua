-- Only currently eligible medkit holders receive nearby visible ally
-- health ratios. There are no client requests or broadcast health variables.
if not SERVER then return end
local vision=HVM.MedkitVision
util.AddNetworkString(vision.Message)
-- Remove the replaced aim-panel sampler even on a partial AutoRefresh.
timer.Remove("HVM.MedicTarget.Sample")
hook.Remove("PlayerDisconnected","HVM.MedicTarget.Clear")
local last=setmetatable({},{__mode="k"})
local function ratio(ply)
    local hp,maximum=ply:Health(),ply:GetMaxHealth()
    if type(hp)~="number" or type(maximum)~="number" or hp~=hp or maximum~=maximum
        or hp<=0 or maximum<=0 or hp>=math.huge or maximum>=math.huge then return end
    return math.floor(math.Clamp(hp/maximum,0,1)*100+.5)
end
local function send_clear(ply)
    net.Start(vision.Message);net.WriteBool(false);net.Send(ply)
end
local function nearest_first(a,b)
    if a.distance~=b.distance then return a.distance<b.distance end
    return a.uid<b.uid
end
local function by_uid(a,b)return a.uid<b.uid end
local function same(a,b)
    if not a or #a~=#b then return false end
    for i,row in ipairs(b) do
        local old=a[i]
        if old.target~=row.target or old.uid~=row.uid or old.serial~=row.serial or old.ratio~=row.ratio then return false end
    end
    return true
end
local function visible_rows(viewer,candidates,rangeSq,limit)
    local nearest,rows={},{}
    local origin=viewer:GetPos()
    for _,row in ipairs(candidates) do
        if row.target~=viewer and row.ratio~=nil then
            local distance=origin:DistToSqr(row.pos)
            if distance<=rangeSq then
                nearest[#nearest+1]={target=row.target,uid=row.uid,serial=row.serial,ratio=row.ratio,distance=distance}
            end
        end
    end
    table.sort(nearest,nearest_first)
    local eye=viewer:GetShootPos()
    -- Distance-sort first and cap even obstructed probes. No per-frame traces.
    for i=1,math.min(#nearest,limit*2) do
        local row=nearest[i]
        local trace=util.TraceLine({start=eye,endpos=row.target:WorldSpaceCenter(),filter={viewer,row.target},mask=MASK_VISIBLE})
        if trace and not trace.Hit then
            rows[#rows+1]=row
            if #rows>=limit then break end
        end
    end
    table.sort(rows,by_uid) -- stable snapshots even as allies change distance
    return rows
end
timer.Create("HVM.MedkitVision.Sample",.25,0,function()
    local state,now=HVM.Round.GetState(),CurTime()
    local candidates,holders,holding={},{},{}
    for _,ply in player.Iterator() do
        if vision.IsTarget(ply,state) then
            candidates[#candidates+1]={target=ply,uid=ply:UserID(),serial=ply.HVM_SpawnSerial or 0,pos=ply:GetPos()}
            if vision.IsHolder(ply,state) then holders[#holders+1]=ply;holding[ply]=true end
        end
    end
    for viewer in pairs(last) do
        if not holding[viewer] then
            last[viewer]=nil
            if IsValid(viewer) then send_clear(viewer) end
        end
    end
    if #holders==0 then return end -- no health reads when nobody holds a medkit
    for _,row in ipairs(candidates) do row.ratio=ratio(row.target) end
    local rangeSq,limit=vision.Range()^2,vision.Limit()
    local phase=vision.PhaseCode(state)
    for _,viewer in ipairs(holders) do
        local rows=visible_rows(viewer,candidates,rangeSq,limit)
        local prev=last[viewer]
        if not prev or prev.round~=state.Round or prev.phase~=phase or not same(prev.rows,rows) or now>=prev.nextSend then
            net.Start(vision.Message);net.WriteBool(true)
            net.WriteUInt(state.Round,31);net.WriteUInt(phase,3);net.WriteUInt(#rows,5)
            for _,row in ipairs(rows) do
                net.WriteEntity(row.target);net.WriteUInt(row.uid,32);net.WriteUInt(row.ratio,7)
            end
            net.Send(viewer)
            last[viewer]={round=state.Round,phase=phase,rows=rows,nextSend=now+1}
        end
    end
end)
hook.Add("PlayerDisconnected","HVM.MedkitVision.Clear",function(ply)last[ply]=nil end)
