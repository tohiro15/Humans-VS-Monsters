-- The server calculates only a coarse proximity intensity. Clients receive
-- no monster identity/position, and occluded bodies do not trigger the effect.
local NET="HVM.Fear.Intensity"
util.AddNetworkString(NET)
local last=setmetatable({},{__mode="k"})
-- A partial server AutoRefresh can leave the earlier radius in shared settings.
if (HVM.Config.Fear or {}).Revision~=4 and HVM.LuaRoot
    and include and file and file.Exists(HVM.LuaRoot.."config/gameplay/fear.lua","LUA") then
    local latest=include(HVM.LuaRoot.."config/gameplay/fear.lua")
    if istable(latest) then HVM.Config.Fear=latest end
end

local function real_monster(ply)
    local session=ply.HVM_BodySession
    if session then
        local body=session.body
        if session.linked and not session.dying and IsValid(body) and not body:IsMarkedForDeletion() then return body end
        return nil
    end
    local class=HVM.Classes.ForPlayer(ply)
    if class and (class.Backend or "player")=="player" and not class.EntityClass then return ply end
    -- Never use the hidden physical player if an NPC class has no live body.
end

local function closer(a,b) return a.distance<b.distance end

-- The scratch list and trace request belong to one subcycle. Each body
-- is sampled once, then reused for every human's synchronous LOS query.
local function intensity(human,bodies,candidates,request,radius,full)
    local nearest=radius*radius
    local origin=human:GetPos()
    if not request then
        for _,entry in ipairs(bodies) do
            nearest=math.min(nearest,origin:DistToSqr(entry.pos))
            if nearest<=full*full then break end
        end
    else
        local count=0
        for _,entry in ipairs(bodies) do
            local distance=origin:DistToSqr(entry.pos)
            if distance<nearest then
                count=count+1
                entry.distance=distance
                candidates[count]=entry
            end
        end
        -- A previous viewer may have had more monsters in range.
        for i=#candidates,count+1,-1 do candidates[i]=nil end
        if count==0 then return 0 end
        if count>1 then table.sort(candidates,closer) end
        request.start=human:EyePos()
        for _,entry in ipairs(candidates) do
            request.endpos=entry.center
            local trace=util.TraceLine(request)
            if not trace.Hit and not trace.StartSolid then nearest=entry.distance break end
        end
    end
    local factor=math.Clamp((radius-math.sqrt(nearest))/(radius-full),0,1)
    return math.floor(255*factor^1.15+0.5)
end

local function send(ply,value,now)
    local previous=last[ply]
    if value==0 and not previous then return end
    -- Periodic positive refresh also recovers a freshly reloaded client.
    if previous and previous.value==value and (value==0 or now<previous.nextRefresh) then return end
    if value==0 then last[ply]=nil else last[ply]={value=value,nextRefresh=now+0.75} end
    net.Start(NET)
    net.WriteUInt(value,8)
    net.Send(ply)
end

-- Stagger expensive LOS work across four subcycles. A player still
-- receives one fresh distance/occlusion sample per configured interval.
local slices=4
local slice,nextSlice=0,0
local assigned=setmetatable({},{__mode="k"})
local interval=math.Clamp(tonumber((HVM.Config.Fear or {}).UpdateInterval) or 0.2,0.1,1)
timer.Create("HVM.Fear.Update",interval/slices,0,function()
    local cfg=HVM.Config.Fear or {}
    local round=HVM.Round
    local enabled=cfg.Enabled and (not round or not round.IsDriving or not round.IsDriving()
        or not round.IsHuntOpen or round.IsHuntOpen())
    local now=CurTime()
    if not enabled then
        -- One clear per affected client, then no roster scans while idle.
        for ply in pairs(last) do
            if IsValid(ply) then send(ply,0,now) else last[ply]=nil end
        end
        slice=(slice+1)%slices
        return
    end
    local radius=math.max(1,tonumber(cfg.Range) or 880)
    local full=math.Clamp(tonumber(cfg.FullRange) or 140,0,radius-1)
    local bodies={}
    local filter=cfg.RespectWalls~=false and {} or nil
    local request=filter and {filter=filter,mask=MASK_SOLID}
    local candidates=filter and {}

    local teams=HVM.Constants.Team
    for _,ply in player.Iterator() do
        if IsValid(ply) then
            -- Human and monster players aren't walls. Real controlled bodies
            -- are ignored in occlusion traces too; solid map/props/doors aren't.
            if filter then filter[#filter+1]=ply end
            if ply:Alive() and not ply.HVM_PendingSelection and ply:Team()==teams.MONSTERS then
                local body=real_monster(ply)
                if IsValid(body) then
                    bodies[#bodies+1]={pos=body:GetPos(),center=cfg.RespectWalls~=false and body:WorldSpaceCenter() or nil}
                    if filter and body~=ply then filter[#filter+1]=body end
                end
            end
        end
    end
    for _,ply in player.Iterator() do
        if IsValid(ply) and not ply:IsBot() then
            if ply:Alive() and not ply.HVM_PendingSelection and ply:Team()==teams.HUMANS and #bodies>0 then
                if assigned[ply]==nil then
                    assigned[ply]=nextSlice
                    nextSlice=(nextSlice+1)%slices
                end
                if assigned[ply]==slice then send(ply,intensity(ply,bodies,candidates,request,radius,full),now) end
            else
                -- Clear on the next short subcycle, not the next sample.
                send(ply,0,now)
            end
        end
    end
    slice=(slice+1)%slices
end)
hook.Add("PlayerDisconnected","HVM.Fear.Forget",function(ply) last[ply]=nil;assigned[ply]=nil end)
