-- HumanVsMonsters | Custom minimal crosshair

if not CLIENT then return end

local HOOK_ID = "HVM.CustomCrosshair"

-- A compass, deliberately not a 2D silhouette or map marker. All targets
-- come from the already-admitted private Huggy echo snapshot. Sixteen
-- angular cells bound HUD clutter even at the 128-player snapshot cap.
local ECHO_SECTORS=16
local TAU=math.pi*2
local KEEP_GAP=math.cos(math.rad(12))
local nearest,xDir,yDir,ownerID={},{},{},{}
-- A soft, asymmetric ink/blood-like directional streak, not a geometric
-- arrow. Convex outline is prepared once in radial/lateral coordinates.
-- Rounded root touches the ring; the narrow tail stretches toward the prey.
local streakShape={
    {0,-.05},{.06,-.55},{.20,-.94},{.38,-1},{.60,-.70},
    {.82,-.38},{.96,-.16},{1,0},{.985,.14},{.94,.25},
    {.83,.42},{.58,.78},{.30,.98},{.10,.65},{.02,.32},
}
local rimVertices,streakVertices={},{}
for i=1,#streakShape do rimVertices[i]={};streakVertices[i]={} end
local ringTint=Color(242,144,148,40)
local rimTint=Color(104,15,32,85)
local streakTint=Color(215,51,71,176)

local function number(value,default,low,high)
    local n=tonumber(value)
    if not n or n~=n or math.abs(n)==math.huge then n=default end
    return math.Clamp(n,low,high)
end
local function finite(n) return type(n)=="number" and n==n and math.abs(n)<math.huge end
local function echo_row_allowed(row)
    local ent=row.ent
    -- Missing/dormant entities may be outside PVS: the fresh, private
    -- server-admitted row is the only authority there. Never scan players.
    if not IsValid(ent) then return true end
    if not ent:IsPlayer() or ent:UserID()~=row.uid then return false end
    local duty=HVM.AdminDuty
    if duty and (duty.IsNonCombatant and duty.IsNonCombatant(ent) or duty.IsRestricted and duty.IsRestricted(ent)) then return false end
    if type(ent.sam_get_nwvar)=="function" and ent:sam_get_nwvar("cloaked",false)==true then return false end
    if ent:IsDormant() then return true end
    if not ent:Alive() or ent:Team()~=HVM.Constants.Team.HUMANS or ent:GetNoDraw() then return false end
    local status=ent:GetNW2String("HVM.Round.Status","")
    return status=="" or status=="alive"
end
local function echo_overlay()
    return HVM.Profile and HVM.Profile.IsOpen and HVM.Profile.IsOpen()
        or HVM.Scoreboard and IsValid(HVM.Scoreboard.Frame)
        or HVM.Chat and HVM.Chat.IsOpen
        or gui and gui.IsGameUIVisible and gui.IsGameUIVisible()
end
local function better_than(a,b)
    if not nearest[b] or nearest[b]==math.huge then return true end
    if xDir[a]*xDir[b]+yDir[a]*yDir[b]<=KEEP_GAP then return true end
    if nearest[a]~=nearest[b] then return nearest[a]<nearest[b] end
    if ownerID[a]~=ownerID[b] then return ownerID[a]<ownerID[b] end
    return a<b
end
local function draw_streak(cx,cy,dx,dy,radius,length,scale,spread)
    local r0=radius-.65*scale
    local span=length+.65*scale
    local nx,ny=-dy,dx
    for i,p in ipairs(streakShape) do
        local r,u=r0+span*p[1],spread*p[2]
        local outerR,outerU=r0-.55*scale+(span+1.15*scale)*p[1],(spread+.72*scale)*p[2]
        local core,rim=streakVertices[i],rimVertices[i]
        core.x,core.y=cx+dx*r+nx*u,cy+dy*r+ny*u
        rim.x,rim.y=cx+dx*outerR+nx*outerU,cy+dy*outerR+ny*outerU
    end
    surface.SetDrawColor(rimTint);surface.DrawPoly(rimVertices)
    surface.SetDrawColor(streakTint);surface.DrawPoly(streakVertices)
end
local function draw_echo_compass(ply,cx,cy,config)
    local compat=HVMHuggyCompat
    local cfg=config.EchoCompass
    if type(cfg)~="table" or cfg.Enabled==false or not compat or type(compat.GetEchoTargets)~="function"
        or echo_overlay() or not HVM.Monsters or not HVM.Monsters.GetBody then return end
    local duty=HVM.AdminDuty
    if duty and (duty.IsNonCombatant and duty.IsNonCombatant(ply) or duty.IsRestricted and duty.IsRestricted(ply)) then return end
    if ply:GetNW2String("HVM.Round.Status","")~="alive" then return end
    local body=HVM.Monsters.GetBody(ply)
    if not IsValid(body) then return end
    local class=body:GetClass()
    if class~="npc_drg_huggy_wuggy" and class~="npc_drg_hvm_huggy_wuggy" then return end
    local rows,expires=compat.GetEchoTargets()
    local now=CurTime()
    if type(rows)~="table" or not finite(expires) or expires<=now then return end
    local fade=math.Clamp((expires-now)/.35,0,1)
    local origin=body:GetPos()
    local yaw=math.rad(EyeAngles().y)
    local cosYaw,sinYaw=math.cos(yaw),math.sin(yaw)
    local scale=math.Clamp(math.min(ScrH()/1080,ScrW()/960),.80,1.4)
    local radius=number(cfg.Radius,37,27,64)*scale
    local minLength=number(cfg.MinArrow,8,6,16)
    local maxLength=math.max(minLength+1,number(cfg.MaxArrow,27,12,44))
    local distanceScale=number(cfg.DistanceScale,1600,100,15000)
    -- One gentle pulse shared by the whole compass. It never changes relative
    -- bearings or reverses the near/far length order between two targets.
    local wave=(1+math.sin(now*TAU*number(cfg.PulseFrequency,.85,.2,2)))/2
    local amplitude=number(cfg.PulseAmplitude,.10,0,.18)
    local stretch=1-amplitude*(1-wave)
    local spread=number(cfg.StreakWidth,3.0,2.0,3.2)*scale*(.94+.06*wave)
    for i=1,ECHO_SECTORS do nearest[i]=math.huge end
    for i=1,math.min(#rows,128) do
        local row=rows[i]
        local pos=type(row)=="table" and row.pos
        if pos and (isvector and isvector(pos) or type(pos)=="table") and finite(pos.x) and finite(pos.y) and finite(pos.z)
            and echo_row_allowed(row) then
            local x,y,z=pos.x-origin.x,pos.y-origin.y,pos.z-origin.z
            local horizontal=x*x+y*y
            local distance=horizontal+z*z
            -- A vertically aligned target has no honest compass bearing.
            if horizontal>1 and finite(distance) then
                local hyp=math.sqrt(horizontal)
                local dx=(x*sinYaw-y*cosYaw)/hyp
                local dy=-(x*cosYaw+y*sinYaw)/hyp
                local index=math.floor((math.atan2(dy,dx)+TAU)*ECHO_SECTORS/TAU+.5)%ECHO_SECTORS+1
                local uid=tonumber(row.uid) or i
                if distance<nearest[index] or distance==nearest[index] and uid<ownerID[index] then
                    nearest[index],xDir[index],yDir[index],ownerID[index]=distance,dx,dy,uid
                end
            end
        end
    end
    -- The ring is only a faint active-echo cue (also when no people are
    -- admitted); it disappears with the sample. No permanent HUD artifacts.
    ringTint.a=math.floor(number(cfg.RingAlpha,40,0,100)*fade+.5)
    local alpha=number(cfg.ArrowAlpha,176,25,240)*fade*(.88+.12*wave)
    streakTint.a=math.floor(alpha+.5)
    rimTint.a=math.floor(alpha*.48+.5)
    surface.DrawCircle(cx,cy,radius,ringTint)
    draw.NoTexture()
    for i=1,ECHO_SECTORS do
        if nearest[i]<math.huge and better_than(i,(i-2)%ECHO_SECTORS+1) and better_than(i,i%ECHO_SECTORS+1) then
            local d=math.sqrt(nearest[i])
            -- Smooth, strictly increasing distance response, asymptotically
            -- bounded even on maps configured with unlimited echo range.
            local length=(minLength+(maxLength-minLength)*d/(d+distanceScale))*scale*stretch
            draw_streak(cx,cy,xDir[i],yDir[i],radius,length,scale,spread)
        end
    end
end

-- Hide the built-in Garry's Mod crosshair, without disabling the rest of the HUD.
hook.Add("HUDShouldDraw", HOOK_ID .. ".HideDefault", function(elementName)
    if elementName == "CHudCrosshair" then
        return false
    end
end)

-- Draw our own compact center point during normal gameplay only.
hook.Add("HUDPaint", HOOK_ID .. ".Paint", function()
    if HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive() then return end
    if HVM.TeamPicker and HVM.TeamPicker.IsOpen then return end
    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() or not GetConVar("cl_drawhud"):GetBool()
        or (HVM.AdminDuty and HVM.AdminDuty.IsAdministrative(ply)) then return end

    local config = HVM.Config
        and HVM.Config.UI
        and HVM.Config.UI.Crosshair

    if not config or not config.Enabled then return end

    local size = math.max(1, math.floor(tonumber(config.Size) or 2))
    local outlineSize = math.max(0, math.floor(tonumber(config.OutlineSize) or 0))

    local x = math.floor(ScrW() * 0.5)
    local y = math.floor(ScrH() * 0.5)

    if ply:Team() == HVM.Constants.Team.MONSTERS then
        draw_echo_compass(ply,x+1,y,config)
        HVM.UI.DrawClaw(x - 11, y - 12, 24, Color(240, 178, 160, 215))
        return
    end

    if outlineSize > 0 then
        surface.SetDrawColor(config.OutlineColor or color_black)
        surface.DrawRect(
            x - size * 0.5 - outlineSize,
            y - size * 0.5 - outlineSize,
            size + outlineSize * 2,
            size + outlineSize * 2
        )
    end

    surface.SetDrawColor(config.Color or color_white)
    surface.DrawRect(
        x - size * 0.5,
        y - size * 0.5,
        size,
        size
    )
end)
