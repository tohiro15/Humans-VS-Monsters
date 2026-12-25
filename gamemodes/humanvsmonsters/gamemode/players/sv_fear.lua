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

local function intensity(human,bodies,filter,cfg)
    local radius=math.max(1,tonumber(cfg.Range) or 880)
    local full=math.Clamp(tonumber(cfg.FullRange) or 140,0,math.max(0,radius-1))
    local nearest=radius*radius
    local origin=human:GetPos()
    if cfg.RespectWalls==false then
        for _,entry in ipairs(bodies) do
            nearest=math.min(nearest,origin:DistToSqr(entry.pos))
            if nearest<=full*full then break end
        end
    else
        local candidates={}
        for _,entry in ipairs(bodies) do
            local distance=origin:DistToSqr(entry.pos)
            if distance<nearest then candidates[#candidates+1]={center=entry.center,distance=distance} end
        end
        -- Trace nearest first, stop at the first visible creature. No redundant
        -- traces for successively closer bodies in roster order.
        table.sort(candidates,function(a,b) return a.distance<b.distance end)
        local eye=human:EyePos()
        for _,entry in ipairs(candidates) do
            local trace=util.TraceLine({start=eye,endpos=entry.center,filter=filter,mask=MASK_SOLID})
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
    last[ply]={value=value,nextRefresh=now+0.75}
    net.Start(NET)
    net.WriteUInt(value,8)
    net.Send(ply)
end

timer.Create("HVM.Fear.Update",math.Clamp(tonumber((HVM.Config.Fear or {}).UpdateInterval) or 0.2,0.1,1),0,function()
    local cfg=HVM.Config.Fear or {}
    local players=player.GetAll()
    local bodies,filter={},{}
    local teams=HVM.Constants.Team
    for _,ply in ipairs(players) do
        if IsValid(ply) then
            -- Human and monster players aren't walls. Real controlled bodies
            -- are ignored in occlusion traces too; solid map/props/doors aren't.
            filter[#filter+1]=ply
            if cfg.Enabled and ply:Alive() and not ply.HVM_PendingSelection and ply:Team()==teams.MONSTERS then
                local body=real_monster(ply)
                if IsValid(body) then
                    bodies[#bodies+1]={pos=body:GetPos(),center=cfg.RespectWalls~=false and body:WorldSpaceCenter() or nil}
                    if body~=ply then filter[#filter+1]=body end
                end
            end
        end
    end
    local now=CurTime()
    for _,ply in ipairs(players) do
        if IsValid(ply) and not ply:IsBot() then
            local value=0
            if cfg.Enabled and ply:Alive() and not ply.HVM_PendingSelection and ply:Team()==teams.HUMANS and #bodies>0 then
                value=intensity(ply,bodies,filter,cfg)
            end
            send(ply,value,now)
        end
    end
end)
hook.Add("PlayerDisconnected","HVM.Fear.Forget",function(ply) last[ply]=nil end)
