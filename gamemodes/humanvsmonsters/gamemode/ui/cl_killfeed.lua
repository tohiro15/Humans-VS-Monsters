-- Capture the stock death messages, retaining the team IDs at the time of death.
HVM.Killfeed = { Entries = {} }
local feed = HVM.Killfeed.Entries
local theme = HVM.UI.Theme
local pending={}
net.Receive("HVM.KillFeedLabels",function()
    pending[#pending+1]={a=net.ReadString(),v=net.ReadString(),icon=net.ReadString(),
        labelA=net.ReadString(),labelV=net.ReadString(),time=RealTime()}
    while #pending>8 do table.remove(pending,1) end
end)

local function labels_for(attacker,victim,inflictor)
    local now=RealTime()
    local i=1
    while i<=#pending do
        local entry=pending[i]
        if now-entry.time>2 then table.remove(pending,i)
        elseif entry.a==tostring(attacker or "") and entry.v==tostring(victim or "")
            and entry.icon==tostring(inflictor or "") then
            table.remove(pending,i)
            return entry.labelA,entry.labelV
        else i=i+1 end
    end
end

local function color_for(teamID)
    local config = HVM.Teams.GetConfig(teamID)
    return config and config.Color or theme.Muted
end

hook.Add("AddDeathNotice", "HVM.Killfeed.Capture", function(attacker, attackerTeam, inflictor, victim, victimTeam)
    local aLabel,vLabel=labels_for(attacker,victim,inflictor)
    local lifetime = math.Clamp(GetConVar("hud_deathnotice_time"):GetFloat(), 0, 30)
    if lifetime <= 0 then return true end
    local selfKill = inflictor == "suicide"
    local icon = tostring(inflictor or "")
    if not killicon.Exists(icon) and killicon.Exists("weapon_" .. icon) then icon = "weapon_" .. icon end
    feed[#feed + 1] = {
        Attacker = selfKill and "" or (aLabel and aLabel~="" and aLabel or tostring(attacker or "Окружение")),
        Victim = vLabel and vLabel~="" and vLabel or tostring(victim or ""),
        AttackerColor = color_for(attackerTeam), VictimColor = color_for(victimTeam),
        Monster = not selfKill and attacker ~= nil and attackerTeam == HVM.Constants.Team.MONSTERS,
        VictimMonster = victimTeam == HVM.Constants.Team.MONSTERS,
        Icon = icon, Start = RealTime(), Lifetime = lifetime
    }
    while #feed > 5 do table.remove(feed, 1) end
    return true
end)

-- Measurements and native glyph dimensions change only with a new entry or
-- viewport/theme change. Transient alpha and X position are the only animation.
local ui=HVM.UI
local FONT="HVM.UI.Body"
local function tinted(c,a) return Color(c.r,c.g,c.b,a) end
local function layout(entry,sw)
    local revision=ui.TextLayoutRevision or 0
    local old=entry.Layout
    if old and old.Screen==sw and old.Revision==revision then return old end
    local half=math.max(40,math.min(240,(sw*.62-108)/2))
    local a=ui.FitText(entry.Attacker,FONT,half)
    local v=ui.FitText(entry.Victim,FONT,half)
    surface.SetFont(FONT)
    local left,right=surface.GetTextSize(a),surface.GetTextSize(v)
    local iw,ih
    if not entry.Monster and killicon.Exists(entry.Icon) then iw,ih=killicon.GetSize(entry.Icon,true) end
    local native=iw and ih and iw>0 and ih>0
    local scale=native and math.min(22/ih,54/iw) or 1
    local middle=math.max(30,native and iw*scale or 30)
    local l={Screen=sw,Revision=revision,Attacker=a,Victim=v,Left=left,Right=right,Native=native,
        IconWidth=iw,IconHeight=ih,Scale=scale,Middle=middle,Width=left+right+middle+58,
        Background=tinted(theme.Background,255),Border=tinted(theme.Border,255),
        LeftColor=tinted(entry.AttackerColor,255),RightColor=tinted(entry.VictimColor,255),
        Claw=Color(243,137,123,255),IconTint=Color(220,229,238,255)}
    entry.Layout=l
    return l
end

function GM:DrawDeathNotice()
    local now=RealTime()
    for i=#feed,1,-1 do
        if now-feed[i].Start>=feed[i].Lifetime then table.remove(feed,i) end
    end
    if #feed==0 then return end
    if HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive() then return end
    if ui.HumanRevealVisible and ui.HumanRevealVisible() then return end
    if not GetConVar("cl_drawhud"):GetBool() or HVM.TeamPicker and HVM.TeamPicker.IsOpen
        or HVM.Scoreboard and IsValid(HVM.Scoreboard.Frame)
        or HVM.Profile and HVM.Profile.IsOpen and HVM.Profile.IsOpen() then return end
    local sw=ScrW()
    local reduce=HVM.Config.UI.ReducedMotion==true
    for i=1,#feed do
        local entry=feed[i]
        local age=now-entry.Start
        local entrance=reduce and 1 or math.Clamp(age/.18,0,1)
        local opacity=math.Clamp(math.min(entrance,(entry.Lifetime-age)/.4),0,1)
        local alpha=math.floor(opacity*255)
        local l=layout(entry,sw)
        local w,h=l.Width,40
        -- Newest entry at the top; old rows retain a stable readable order.
        local x=sw-w-24+(1-entrance)^3*24
        local y=28+(#feed-i)*46
        l.Border.a=math.floor(alpha*.55);l.Background.a=math.floor(alpha*.89)
        l.LeftColor.a=alpha;l.RightColor.a=alpha;l.Claw.a=alpha;l.IconTint.a=alpha
        draw.RoundedBox(6,x,y,w,h,l.Border)
        draw.RoundedBox(5,x+1,y+1,w-2,h-2,l.Background)
        surface.SetDrawColor(l.LeftColor);surface.DrawRect(x+4,y+9,3,h-18)
        surface.SetDrawColor(l.RightColor);surface.DrawRect(x+w-7,y+9,3,h-18)
        draw.SimpleText(l.Attacker,FONT,x+14,y+h/2,l.LeftColor,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        local iconX=x+24+l.Left
        if entry.Monster then
            ui.DrawClaw(iconX+(l.Middle-26)/2,y+7,26,l.Claw)
        elseif l.Native then
            local ix=iconX+(l.Middle-l.IconWidth*l.Scale)/2
            local iy=y+(h-l.IconHeight*l.Scale)/2
            if l.MatrixX~=ix or l.MatrixY~=iy then
                local matrix=Matrix()
                matrix:Translate(Vector(ix,iy,0));matrix:Scale(Vector(l.Scale,l.Scale,1))
                l.Matrix,l.MatrixX,l.MatrixY=matrix,ix,iy
            end
            cam.PushModelMatrix(l.Matrix)
            killicon.Render(0,0,entry.Icon,alpha,true)
            cam.PopModelMatrix()
        else
            draw.SimpleText("×","HVM.UI.Heading",iconX+l.Middle/2,y+h/2,l.IconTint,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        end
        draw.SimpleText(l.Victim,FONT,iconX+l.Middle+10,y+h/2,l.RightColor,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
    end
end
