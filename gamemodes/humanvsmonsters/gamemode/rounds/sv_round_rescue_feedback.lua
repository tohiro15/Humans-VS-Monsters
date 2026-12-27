-- Private, bounded rescue positions outside the client's potentially visible set.
-- Never expand PVS: that would also reveal unrelated monster/prop entities.
if not SERVER then return end
local round=HVM.Round
-- Remove the unapproved provisional death cue on partial AutoRefresh too.
-- Future death sounds require separately approved library selection.
hook.Remove("PlayerDeathSound","HVM.Round.HumanDeathSound")
round.PlayHumanDeathSound=nil
local HUMAN=HVM.Constants.Team.HUMANS
local MESSAGE="HVM.Round.WoundedV1"
util.AddNetworkString(MESSAGE)
local sent=setmetatable({},{__mode="k"})
local function settings()
    return ((HVM.Config.UI or {}).PlayerNames or {}).Wounded or {}
end
local function bounded(v,default,low,high)
    v=tonumber(v) or default;if v~=v then v=default end
    return math.Clamp(v,low,high)
end
local function admitted(ply,status,state)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or ply:Team()~=HUMAN
        or ply:GetNoDraw() or round.IsRestricted(ply)
        or ply.sam_get_nwvar and ply:sam_get_nwvar("cloaked",false)==true then return end
    local duty=HVM.AdminDuty
    if duty and (duty.IsNonCombatant and duty.IsNonCombatant(ply)
        or duty.IsAdministrative and duty.IsAdministrative(ply)) then return end
    local rec=round.GetParticipant(ply)
    return rec and rec.Team==HUMAN and rec.Status==status and rec.Round==state.Round
end
local function same(a,b)
    if not a or #a~=#b then return false end
    for i,row in ipairs(b) do
        local old=a[i]
        if old.uid~=row.uid or old.idx~=row.idx or old.pos:DistToSqr(row.pos)>4
            or old.deadline~=row.deadline or old.paused~=row.paused then return false end
    end
    return true
end
local function clear(ply)
    sent[ply]=nil
    if IsValid(ply) then net.Start(MESSAGE);net.WriteBool(false);net.Send(ply) end
end
local function nearest(a,b)
    if a.distance~=b.distance then return a.distance<b.distance end
    return a.uid<b.uid
end
local function by_uid(a,b)return a.uid<b.uid end
timer.Create("HVM.Round.WoundedSample",.25,0,function()
    local state,now=round.GetState(),CurTime()
    local cfg=HVM.Config.Rounds or {}
    local down=round.Downed
    local wounds=settings()
    local candidates={}
    if cfg.Enabled==true and (cfg.Downed or {}).Enabled==true and wounds.Enabled~=false
        and state.Phase=="active" and now<state.EndsAt and down and down._States then
        for target,wound in pairs(down._States) do
            if admitted(target,"downed",state) and down.IsDowned(target) then
                local pos=target:GetPos()
                candidates[#candidates+1]={uid=target:UserID(),idx=target:EntIndex(),pos=pos,
                    deadline=wound.deadline,paused=wound.pausedRemaining or -1}
            end
        end
    end
    local current={}
    if #candidates>0 then
        local range=round.MetersToUnits(bounded(wounds.DistanceMeters,35,5,80))^2
        local limit=math.floor(bounded(wounds.MaxMarkers,12,1,24))
        for _,ply in player.Iterator() do
            if not ply:IsBot() and admitted(ply,"alive",state) then
                local origin=ply:GetPos()
                local rows={}
                for _,row in ipairs(candidates) do
                    local distance=origin:DistToSqr(row.pos)
                    if row.uid~=ply:UserID() and distance<range then
                        rows[#rows+1]={uid=row.uid,idx=row.idx,pos=row.pos,deadline=row.deadline,
                            paused=row.paused,distance=distance}
                    end
                end
                table.sort(rows,nearest)
                for i=#rows,limit+1,-1 do rows[i]=nil end
                table.sort(rows,by_uid)
                if #rows>0 then
                    current[ply]=true
                    local old=sent[ply]
                    if not old or old.round~=state.Round or old.serial~=ply.HVM_SpawnSerial
                        or not same(old.rows,rows) or now>=old.nextSend then
                        net.Start(MESSAGE);net.WriteBool(true);net.WriteUInt(state.Round,31);net.WriteUInt(#rows,5)
                        for _,row in ipairs(rows) do
                            net.WriteUInt(row.idx,16);net.WriteUInt(row.uid,32);net.WriteVector(row.pos)
                            net.WriteFloat(row.deadline);net.WriteFloat(row.paused)
                        end
                        net.Send(ply)
                        sent[ply]={round=state.Round,serial=ply.HVM_SpawnSerial,rows=rows,nextSend=now+.75}
                    end
                end
            end
        end
    end
    for ply in pairs(sent) do if not current[ply] then clear(ply) end end
end)
hook.Add("PlayerDisconnected","HVM.Round.WoundedSample",function(ply)sent[ply]=nil end)
