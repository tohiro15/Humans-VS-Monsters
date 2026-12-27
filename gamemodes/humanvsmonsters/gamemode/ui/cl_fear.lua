-- Client-side internal heartbeat and transparent vignette. No changes to
-- player health/stamina, input, or real voice/chat state.
local NET="HVM.Fear.Intensity"
local target,current,lastPacket,nextBeat,lastBeat=0,0,-math.huge,0,-math.huge
local vignette,lastDrawFrame
local fallbackW,fallbackH,fallbackBands
local drawCount,lastAlpha,lastVolume=0,0,0
local reloading=HVM.Fear and HVM.Fear.DrawVignette~=nil
HVM.Fear=HVM.Fear or {}

-- The screen may AutoRefresh without re-executing the settings loader.
-- Initial load already read this revision; only reload a stale/edited config.
if (reloading or (HVM.Config.Fear or {}).Revision~=4)
    and HVM.LuaRoot and include and file and file.Exists
    and file.Exists(HVM.LuaRoot.."config/gameplay/fear.lua","LUA") then
    local latest=include(HVM.LuaRoot.."config/gameplay/fear.lua")
    if istable(latest) then HVM.Config.Fear=latest end
end

local function eligible()
    local cfg=HVM.Config.Fear
    local ply=LocalPlayer()
    return cfg and cfg.Enabled and IsValid(ply) and ply:Alive()
        and ply:Team()==HVM.Constants.Team.HUMANS
        and not (HVM.TeamPicker and HVM.TeamPicker.IsOpen)
end

net.Receive(NET,function()
    target=net.ReadUInt(8)/255
    lastPacket=RealTime()
end)

hook.Add("Think","HVM.Fear.Client",function()
    local now=RealTime()
    local cfg=HVM.Config.Fear or {}
    if not eligible() then
        target,current,nextBeat,lastBeat=0,0,0,-math.huge
        return
    end
    if now-lastPacket>1.5 then target=0 end
    local dt=math.Clamp(FrameTime(),0,0.1)
    local speed=target>current and (tonumber(cfg.RiseSpeed) or 2.6) or (tonumber(cfg.FadeSpeed) or 5)
    current=current+(target-current)*(1-math.exp(-dt*math.max(0.1,speed)))
    if current<0.003 then current=0 end
    local threshold=math.Clamp(tonumber(cfg.HeartbeatMinIntensity) or 0.08,0.01,1)
    if target<threshold or current<threshold then
        -- A wall blocks new beats immediately; the short natural tail of
        -- the previous sample and a smooth visual fade are unobtrusive.
        -- Preserve the current sample's scheduled gap across brief occlusion.
        return
    end
    if now<nextBeat then return end
    local far=math.Clamp(tonumber(cfg.HeartbeatFarInterval) or 1.35,0.3,4)
    local near=math.Clamp(tonumber(cfg.HeartbeatNearInterval) or 0.68,0.3,far)
    local farPitch=math.Clamp(tonumber(cfg.HeartbeatFarPitch) or 95,50,180)
    local nearPitch=math.Clamp(tonumber(cfg.HeartbeatNearPitch) or 125,50,180)
    local pitch=math.floor(Lerp(current,farPitch,nearPitch)+0.5)
    local duration=math.Clamp(tonumber(cfg.HeartbeatSampleSeconds) or 0.764,0.05,3)*100/pitch
    nextBeat=now+math.max(Lerp(current,far,near),duration+0.035)
    lastBeat=now
    local maxVolume=math.Clamp(tonumber(cfg.HeartbeatMaxVolume) or 0.55,0,0.8)
    local minVolume=math.Clamp(tonumber(cfg.HeartbeatMinVolume) or 0.12,0,maxVolume)
    local path=cfg.HeartbeatSound
    if maxVolume>0 and isstring(path) and path~="" and file.Exists("sound/"..path,"GAME") then
        lastVolume=Lerp(current^0.80,minVolume,maxVolume)
        sound.Play(path,EyePos(),0,pitch,lastVolume)
    else lastVolume=0 end
end)

-- Fallback uses disjoint elliptical ring sectors, not intersecting strips.
-- Cache the geometry once per screen size; the mounted texture is one draw.
local function rounded_fallback(w,h,alpha)
    if fallbackW~=w or fallbackH~=h or not fallbackBands then
        fallbackW,fallbackH,fallbackBands=w,h,{}
        local inner,outer,extent=0.53,1.17,1.50
        -- This emergency fallback is used only when the packaged texture is
        -- missing. Keep its curved, disjoint rings without ~1k DrawPoly calls.
        local bands,sectors=10,24
        local function vertex(r,theta)
            return {x=w*(0.5+0.5*r*math.cos(theta)),y=h*(0.5+0.5*r*math.sin(theta))}
        end
        for band=0,bands do
            local r1=Lerp(band/bands,inner,outer)
            local r2=band<bands and Lerp((band+1)/bands,inner,outer) or extent
            local t=math.Clamp(((r1+r2)*0.5-inner)/(outer-inner),0,1)
            local group={shade=t*t*(3-2*t),polys={}}
            for sector=0,sectors-1 do
                local a,b=sector*2*math.pi/sectors,(sector+1)*2*math.pi/sectors
                local p={vertex(r1,a),vertex(r2,a),vertex(r2,b),vertex(r1,b)}
                local minX,maxX,minY,maxY=math.huge,-math.huge,math.huge,-math.huge
                for _,v in ipairs(p) do
                    minX,maxX=math.min(minX,v.x),math.max(maxX,v.x)
                    minY,maxY=math.min(minY,v.y),math.max(maxY,v.y)
                end
                if maxX>=0 and minX<=w and maxY>=0 and minY<=h then
                    group.polys[#group.polys+1]=p
                end
            end
            fallbackBands[#fallbackBands+1]=group
        end
    end
    draw.NoTexture()
    for _,band in ipairs(fallbackBands) do
        local shade=math.floor(alpha*band.shade+0.5)
        if shade>0 then
            surface.SetDrawColor(0,0,0,shade)
            for _,p in ipairs(band.polys) do surface.DrawPoly(p) end
        end
    end
end

local function paint_vignette()
    if HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive() then lastAlpha=0 return end
    if not eligible() or current<=0 then lastAlpha=0 return end
    local cfg=HVM.Config.Fear
    local maximum=math.Clamp(tonumber(cfg.MaxVignetteAlpha) or 0.62,0,1)
    if maximum<=0 then lastAlpha=0 return end
    local frame=FrameNumber()
    if lastDrawFrame==frame then return end
    lastDrawFrame=frame
    local pulse=math.Clamp(1-(RealTime()-lastBeat)/0.3,0,1)^2
    -- Keep a separate portion of the opacity budget for the actual beat.
    -- Multiplying a full-strength base saturated the clamp, eliminating
    -- every pulse at close range. At intensity 1 the peak is still exactly
    -- maximum, while the trough leaves a visible 25% of headroom.
    local base=0.75*current^0.48
    local beat=0.25*current^0.8*pulse
    local alpha=math.floor(255*maximum*(base+beat)+0.5)
    lastAlpha=alpha
    drawCount=drawCount+1
    local w,h=ScrW(),ScrH()
    if not vignette then vignette=Material("hvm/ui/fear_vignette_round.png","smooth") end
    if not vignette:IsError() then
        surface.SetMaterial(vignette)
        surface.SetDrawColor(0,0,0,alpha)
        surface.DrawTexturedRect(0,0,w,h)
    else
        rounded_fallback(w,h,alpha)
    end
end
-- The existing health HUD explicitly calls this in its known live paint
-- pass. Standalone HUDPaint/PostDrawHUD cover another order or hidden status
-- meters, without relying on the native HUDPaintBackground hook.
HVM.Fear.DrawVignette=paint_vignette
hook.Remove("HUDPaintBackground","HVM.Fear.Vignette")
hook.Add("HUDPaint","HVM.Fear.Vignette",paint_vignette)
hook.Add("PostDrawHUD","HVM.Fear.VignetteFallback",paint_vignette)

concommand.Add("hvm_fear_status",function()
    local cfg=HVM.Config.Fear or {}
    print(string.format("[HVM Fear v5] target=%.2f current=%.2f volume=%.2f/%s alpha=%d/%s drawFrames=%d",
        target,current,lastVolume,tostring(cfg.HeartbeatMaxVolume),lastAlpha,
        tostring(cfg.MaxVignetteAlpha),drawCount))
end)
