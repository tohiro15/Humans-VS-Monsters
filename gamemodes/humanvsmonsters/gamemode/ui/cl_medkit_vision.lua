-- Nearby ally health halos, shown only while actually holding a medkit.
if not CLIENT then return end
local vision=HVM.MedkitVision
-- Partial AutoRefresh must not retain the old aimed numeric panel.
hook.Remove("HUDPaint","HVM.MedicTarget.Paint")
local sample
net.Receive(vision.Message,function()
    if not net.ReadBool() then sample=nil;return end
    local round,phase,count=net.ReadUInt(31),net.ReadUInt(3),net.ReadUInt(5)
    if count>16 then sample=nil;return end
    local rows={}
    local previous=sample and sample.round==round and sample.phase==phase and sample.rows or {}
    local oldByID={}
    for _,row in ipairs(previous) do oldByID[row.uid]=row end
    local seen={}
    for _=1,count do
        local target,uid,percent=net.ReadEntity(),net.ReadUInt(32),net.ReadUInt(7)
        if IsValid(target) and target:IsPlayer() and target:UserID()==uid and percent<=100 and not seen[uid] then
            seen[uid]=true
            local old=oldByID[uid]
            local value=percent/100
            rows[#rows+1]={target=target,uid=uid,value=value,shown=old and old.target==target and old.shown or value}
        end
    end
    sample={round=round,phase=phase,rows=rows,received=RealTime()}
end)

local BUCKETS=10
local colors,batches={},{}
local red,yellow,green=Color(237,78,87),Color(239,204,83),Color(92,214,129)
for i=0,BUCKETS do
    local f=i/BUCKETS
    local a,b,t=red,yellow,f*2
    if f>.5 then a,b,t=yellow,green,(f-.5)*2 end
    colors[i]=Color(math.floor(Lerp(t,a.r,b.r)+.5),math.floor(Lerp(t,a.g,b.g)+.5),math.floor(Lerp(t,a.b,b.b)+.5))
    batches[i]={}
end
local function overlay()
    local roundui=HVM.RoundUI
    return roundui and (roundui.Blocked and roundui.Blocked() or roundui.IsOverlayActive and roundui.IsOverlayActive())
        or HVM.TeamPicker and HVM.TeamPicker.IsOpen
        or HVM.Profile and HVM.Profile.IsOpen and HVM.Profile.IsOpen()
        or HVM.Scoreboard and IsValid(HVM.Scoreboard.Frame)
        or gui.IsGameUIVisible and gui.IsGameUIVisible()
end
hook.Add("PreDrawHalos","HVM.MedkitVision.Halos",function()
    if not sample then return end
    local viewer,state=LocalPlayer(),HVM.Round.GetState()
    if RealTime()-sample.received>1.3 or sample.round~=state.Round or sample.phase~=vision.PhaseCode(state)
        or not vision.IsHolder(viewer,state) then sample=nil;return end
    if overlay() or not halo or not halo.Add then return end
    for i=0,BUCKETS do
        local batch=batches[i]
        for n=#batch,1,-1 do batch[n]=nil end
    end
    local origin,rangeSq=viewer:GetPos(),vision.Range()^2
    local step=math.Clamp(FrameTime()*7,0,1)
    for _,row in ipairs(sample.rows) do
        local target=row.target
        if target~=viewer and vision.IsTarget(target,state) and target:UserID()==row.uid
            and origin:DistToSqr(target:GetPos())<=rangeSq then
            row.shown=Lerp(step,row.shown,row.value)
            local bucket=math.floor(math.Clamp(row.shown,0,1)*BUCKETS+.5)
            local batch=batches[bucket]
            batch[#batch+1]=target
        end
    end
    for i=0,BUCKETS do
        local batch=batches[i]
        -- Actual wound rescue uses its own red through-wall outline; this
        -- health overlay is deliberately depth tested and never stacks with it.
        if #batch>0 then halo.Add(batch,colors[i],1,1,1,true,false) end
    end
end)
