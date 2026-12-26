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

local function clipped_name(value, maxWidth)
    surface.SetFont("HVM.UI.Body")
    if surface.GetTextSize(value) <= maxWidth then return value end
    local length = utf8.len(value) or 0
    while length > 0 do
        local text = utf8.sub(value, 1, length) .. "…"
        if surface.GetTextSize(text) <= maxWidth then return text end
        length = length - 1
    end
    return "…"
end

function GM:DrawDeathNotice()
    if HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive() then return end
    if not GetConVar("cl_drawhud"):GetBool() or (HVM.TeamPicker and HVM.TeamPicker.IsOpen) then return end
    local now = RealTime()
    for i = #feed, 1, -1 do
        if now - feed[i].Start >= feed[i].Lifetime then table.remove(feed, i) end
    end
    local maxNameWidth = math.min(200, ScrW() * 0.22)
    local monsterNameWidth = math.min(310, ScrW()*0.33)
    for index, entry in ipairs(feed) do
        local age = now - entry.Start
        local opacity = math.Clamp(math.min(age / 0.15, (entry.Lifetime - age) / 0.5), 0, 1)
        local alpha = math.floor(opacity * 255)
        if entry.NameWidth ~= maxNameWidth or entry.MonsterNameWidth~=monsterNameWidth then
            entry.LeftName = clipped_name(entry.Attacker,entry.Monster and monsterNameWidth or maxNameWidth)
            entry.RightName = clipped_name(entry.Victim,entry.VictimMonster and monsterNameWidth or maxNameWidth)
            entry.NameWidth,entry.MonsterNameWidth=maxNameWidth,monsterNameWidth
        end
        local attacker, victim = entry.LeftName, entry.RightName
        surface.SetFont("HVM.UI.Body")
        local left = surface.GetTextSize(attacker)
        local right = surface.GetTextSize(victim)
        local iconWidth, iconHeight
        if not entry.Monster and killicon.Exists(entry.Icon) then
            iconWidth, iconHeight = killicon.GetSize(entry.Icon, true)
        end
        -- Stock HL2 font icons are much taller than this row. Scale them instead
        -- of rejecting them; use the same raw dimensions for Render and GetSize.
        local native = iconWidth and iconHeight and iconWidth > 0 and iconHeight > 0
        local iconScale = native and math.min(26 / iconHeight, 64 / iconWidth) or 1
        local middle = entry.Monster and 34 or (native and iconWidth * iconScale or 24)
        local width, height = left + middle + right + 52, 42
        local x = ScrW() - width - 24 + (1 - opacity) * 18
        local y = 28 + (index - 1) * 48
        HVM.UI.AngularPanel(x,y,width,height,Color(theme.Surface.r,theme.Surface.g,theme.Surface.b,alpha*0.35))
        local c1, c2 = entry.AttackerColor, entry.VictimColor
        draw.SimpleText(attacker, "HVM.UI.Body", x + 12, y + height / 2,
            Color(c1.r,c1.g,c1.b,alpha), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        local iconX = x + 24 + left
        if entry.Monster then HVM.UI.DrawClaw(iconX, y + 7, 28, Color(255,160,130,alpha))
        elseif native then
            local matrix = Matrix()
            matrix:Translate(Vector(iconX, y + (height - iconHeight * iconScale) / 2, 0))
            matrix:Scale(Vector(iconScale, iconScale, 1))
            cam.PushModelMatrix(matrix)
            killicon.Render(0, 0, entry.Icon, alpha, true)
            cam.PopModelMatrix()
        else draw.SimpleText("×", "HVM.UI.Heading", iconX + middle / 2, y + height / 2,
            Color(235,241,245,alpha), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER) end
        draw.SimpleText(victim, "HVM.UI.Body", iconX + middle + 12, y + height / 2,
            Color(c2.r,c2.g,c2.b,alpha), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end
end
