-- HumanVsMonsters | Vertical team scoreboard with player profile panel

if not CLIENT then return end

HVM = HVM or {}
HVM.Scoreboard = HVM.Scoreboard or {}

local scoreboard = HVM.Scoreboard
scoreboard.Frame = nil
scoreboard.Rows = {}
scoreboard.Signature = nil
scoreboard.SelectedPlayer = nil
scoreboard.ExpandedByTeam = scoreboard.ExpandedByTeam or {}

local C = {
    Background = HVM.UI.Theme.Background,
    Panel = HVM.UI.Theme.Surface,
    Text = HVM.UI.Theme.Text,
    MutedText = HVM.UI.Theme.Muted,
    Blue = Color(67, 145, 235),
    BlueText = Color(174, 211, 255),
    Red = Color(222, 91, 73),
    RedText = Color(255, 183, 166)
}

surface.CreateFont("HVM.Scoreboard.Title", {
    font = "Russo One", size = 23, weight = 400, antialias = true, extended = true
})
surface.CreateFont("HVM.Scoreboard.TeamTitle", {
    font = "Russo One", size = 16, weight = 400, antialias = true, extended = true
})
surface.CreateFont("HVM.Scoreboard.PlayerName", {
    font = "PT Sans", size = 17, weight = 400, antialias = true, extended = true
})
surface.CreateFont("HVM.Scoreboard.Meta", {
    font = "PT Sans", size = 13, weight = 400, antialias = true, extended = true
})
surface.CreateFont("HVM.Scoreboard.ProfileName", {
    font = "Russo One", size = 20, weight = 400, antialias = true, extended = true
})
surface.CreateFont("HVM.Scoreboard.Section", {
    font = "Roboto", size = 12, weight = 800, antialias = true
})
surface.CreateFont("HVM.Scoreboard.StatValue", {
    font = "Roboto", size = 19, weight = 800, antialias = true
})

local play_ui_sound = HVM.UI.PlaySound

local function get_team_config(key)
    return HVM.Config and HVM.Config.Teams and HVM.Config.Teams[key]
end

local function get_local_team_key()
    local ply = LocalPlayer()
    if not IsValid(ply) then return "Humans" end

    local teamID = ply:Team()
    if teamID == HVM.Constants.Team.MONSTERS then
        return "Monsters"
    end

    return "Humans"
end

local function get_model_path(ply)
    return HVM.UI.PlayerModel(ply)
end

local function can_admin_action(name)
    if not sam or not sam.command or not sam.command.get_command then return false end
    local viewer = LocalPlayer()
    if not IsValid(viewer) or not viewer:IsAdmin() then return false end
    local command = sam.command.get_command(name)
    return command and (not command.permission or viewer:HasPermission(command.permission)) or false
end

local function is_muted(ply)
    return IsValid(ply) and ply.GetNW2Bool and ply:GetNW2Bool("HVM.TextMuted",false) or false
end

local function can_target_action(action,ply)
    return can_admin_action(action.Command)
        and (action.Muted==nil or action.Muted==is_muted(ply))
end

local function open_admin_action(action,ply,targetID)
    local steam64=IsValid(ply) and not ply:IsBot() and ply:SteamID64() or nil
    local function valid_target()
        return IsValid(ply) and ply:UserID()==targetID
            and (not steam64 or ply:SteamID64()==steam64) and can_target_action(action,ply)
    end
    local function run(reason,minutes)
        if not valid_target() then return end
        -- SAM supports exact SteamID64; unlike an entity index it cannot be
        -- reused by another human between the client click and server receipt.
        local args={"sam",action.Command,steam64 or ("#"..ply:EntIndex())}
        if action.Duration then args[#args+1]=tostring(math.Clamp(math.floor(tonumber(minutes) or 0),0,5256000)) end
        if action.Reason then
            -- Do not allow typed console separators/quotes to alter SAM's args.
            reason=string.Trim(tostring(reason or ""):gsub("[%c;\"\\]"," "))
            local length=utf8.len(reason)
            reason=length and utf8.sub(reason,1,math.min(120,length)) or ""
            if reason~="" then args[#args+1]=reason end
        end
        RunConsoleCommand(unpack(args))
    end
    if not valid_target() then return end
    if not action.Reason then run() return end
    if IsValid(scoreboard.ActionDialog) then scoreboard.ActionDialog:Remove() end
    local frame=vgui.Create("DFrame")
    scoreboard.ActionDialog=frame
    frame:SetTitle(action.Label.." · "..ply:Nick())
    frame:SetSize(math.min(400,ScrW()-32),action.Duration and 210 or 165)
    frame:Center()
    frame:MakePopup()
    frame:SetZPos(32767)
    local reasonLabel=HVM.UI.Label(frame,"Причина","Small",C.Text,1)
    reasonLabel:Dock(NODOCK)
    reasonLabel:SetPos(16,36)
    reasonLabel:SetSize(frame:GetWide()-32,22)
    local reason=vgui.Create("DTextEntry",frame)
    reason:SetPos(16,61)
    reason:SetSize(frame:GetWide()-32,30)
    reason:SetPlaceholderText("Укажите причину")
    local minutes
    if action.Duration then
        local label=HVM.UI.Label(frame,"Срок в минутах (0 — бессрочно)","Small",C.Text,1)
        label:Dock(NODOCK)
        label:SetPos(16,96)
        label:SetSize(frame:GetWide()-32,22)
        minutes=vgui.Create("DNumberWang",frame)
        minutes:SetPos(16,121)
        minutes:SetSize(frame:GetWide()-32,26)
        minutes:SetMinMax(0,5256000)
        minutes:SetDecimals(0)
        minutes:SetValue(30)
    end
    local accept=HVM.UI.Button(frame,"Подтвердить",function()
        if not valid_target() then frame:Remove() return end
        run(reason:GetValue(),IsValid(minutes) and minutes:GetValue() or nil)
        frame:Remove()
    end,true)
    accept:SetPos(16,frame:GetTall()-46)
    accept:SetSize(frame:GetWide()-32,32)
    frame.Think=function(self)
        if not valid_target() then self:Remove() end
    end
    frame.OnKeyCodePressed=function(self,key)
        if key==KEY_ESCAPE then self:Remove() end
    end
    frame.OnRemove=function(self)
        if scoreboard.ActionDialog==self then
            scoreboard.ActionDialog=nil
            if not IsValid(scoreboard.Frame) then gui.EnableScreenClicker(false) end
        end
    end
    reason:RequestFocus()
end

local function get_players_for_team(teamID)
    local result = {}
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply:Team() == teamID then
            result[#result + 1] = ply
        end
    end

    table.sort(result, function(a, b)
        return string.lower(a:Nick()) < string.lower(b:Nick())
    end)

    return result
end

local function make_signature()
    local parts = {}
    for _,action in ipairs(HVM.Config.UI.Scoreboard.AdminActions or {}) do
        parts[#parts+1] = action.Command..":"..tostring(can_admin_action(action.Command))
    end
    for _, config in ipairs(HVM.Teams.List()) do
        for _, ply in ipairs(get_players_for_team(config.ID)) do
            local class,_,portraitID=HVM.Classes.GetPortrait(ply)
            parts[#parts + 1] = table.concat({
                config.Key, tostring(ply:EntIndex()), ply:SteamID64() or "",
                ply:Nick(), tostring(get_model_path(ply)), portraitID or "", class and class.ID or "",
                tostring(is_muted(ply))
            }, ":")
        end
    end
    return table.concat(parts, "|")
end

local function update_row_state(row)
    if not IsValid(row) or not IsValid(row.Player) then return end

    if IsValid(row.PingLabel) then
        row.PingLabel:SetText(tostring(row.Player:Ping()) .. " ms")
    end
end

local function select_player(ply)
    if not IsValid(ply) then return end
    if scoreboard.SelectedPlayer~=ply and IsValid(scoreboard.ActionDialog) then scoreboard.ActionDialog:Remove() end
    scoreboard.SelectedPlayer = ply
    play_ui_sound("ScoreboardPlayerSelect")
    if IsValid(scoreboard.Profile) then
        scoreboard.BuildProfile(ply)
    end
end

local function create_player_row(parent, ply, teamConfig, rowIndex)
    local targetPlayer = ply

    -- A plain panel provides row styling; one transparent button selects the player.
    local row = vgui.Create("DPanel", parent)
    row:SetTall(tonumber(HVM.Config.UI.Scoreboard.RowHeight) or 48)
    row:Dock(TOP)
    row:DockMargin(5, 2, 5, 2)
    row:SetPaintBackground(false)
    row.Player = targetPlayer
    row.TeamColor = teamConfig.Color
    row.TextColor = teamConfig.TextColor or C.Text
    row.Alternate = rowIndex % 2 == 0
    row.HoverAmount = 0

    row.Paint = function(self, w, h)
        local color = self.TeamColor
        local shade = self.Alternate and 0.19 or 0.13
        local bg = Color(
            math.floor(HVM.UI.Theme.Surface.r + color.r * shade),
            math.floor(HVM.UI.Theme.Surface.g + color.g * shade),
            math.floor(HVM.UI.Theme.Surface.b + color.b * shade),
            245
        )

        local hovered = IsValid(self.SelectButton) and self.SelectButton:IsHovered()
        self.HoverAmount = Lerp(math.min(1, FrameTime() * 12), self.HoverAmount, hovered and 1 or 0)
        local brighten = self.HoverAmount * 28
        bg = Color(
            math.min(255, bg.r + brighten),
            math.min(255, bg.g + brighten),
            math.min(255, bg.b + brighten),
            248
        )

        if scoreboard.SelectedPlayer == targetPlayer then
            draw.RoundedBox(7, 0, 0, w, h, Color(color.r, color.g, color.b, 190))
            draw.RoundedBox(6, 1, 1, w - 2, h - 2, bg)
            draw.RoundedBox(6, 1, 1, 3, h - 2, color)
        elseif self.HoverAmount > 0.02 then
            local alpha = math.floor(45 + 65 * self.HoverAmount)
            draw.RoundedBox(7, 0, 0, w, h, Color(color.r, color.g, color.b, alpha))
            draw.RoundedBox(6, 1, 1, w - 2, h - 2, bg)
        else
            draw.RoundedBox(7, 0, 0, w, h, bg)
        end
    end

    local selectButton = vgui.Create("DButton", row)
    selectButton:SetPos(0, 0)
    selectButton:SetSize(row:GetWide(), row:GetTall())
    selectButton:SetText("")
    selectButton:SetZPos(-10)
    selectButton.Paint = function() end
    selectButton.DoClick = function()
        select_player(targetPlayer)
    end
    selectButton.OnCursorEntered = function()
        play_ui_sound("ScoreboardPlayerHover")
    end
    row.SelectButton = selectButton
    row.PerformLayout = function(self, w, h)
        if IsValid(self.SelectButton) then
            self.SelectButton:SetPos(0, 0)
            self.SelectButton:SetSize(w, h)
        end
    end

    local model = get_model_path(targetPlayer)
    local nameLeft = 12
    local config=HVM.Config.UI.Scoreboard
    local monster=teamConfig.ID==HVM.Constants.Team.MONSTERS
    local size=math.max(12,math.min(tonumber(monster and config.MonsterIconSize or config.IconSize) or 36,row:GetTall()-4))
    if model then
        local class=HVM.Classes.GetPortrait(targetPlayer)
        -- If the manifest isn't present yet, still animate the authoritative
        -- NPC preview with generic idle candidates, not a stock SpawnIcon.
        local icon = HVM.UI.ModelIcon(row,model,size,monster and config.MonsterIconZoom or 1,
            monster and (class or {}) or nil,
            monster and function() return HVM.Monsters.GetBody(targetPlayer) end or nil)
        icon:SetPos(5,(row:GetTall()-size)/2)
        row.ModelIcon = icon
        nameLeft = size+12
    elseif monster then
        local placeholder=vgui.Create("DPanel",row)
        placeholder:SetPos(5,(row:GetTall()-size)/2)
        placeholder:SetSize(size,size);placeholder:SetMouseInputEnabled(false)
        placeholder.Paint=function(_,w,h)
            draw.RoundedBox(6,0,0,w,h,HVM.UI.Theme.Raised)
            draw.SimpleText("…","HVM.Scoreboard.Meta",w/2,h/2,C.RedText,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        end
        row.ModelPlaceholder=placeholder
        nameLeft=size+12
    end

    local ping = vgui.Create("DLabel", row)
    ping:Dock(RIGHT)
    ping:DockMargin(5, 0, 5, 0)
    ping:SetWide(54)
    ping:SetFont("HVM.Scoreboard.Meta")
    ping:SetTextColor(Color(170, 184, 201))
    ping:SetContentAlignment(5)
    ping:SetMouseInputEnabled(false)
    row.PingLabel = ping

    local name = vgui.Create("DLabel", row)
    name:SetPos(nameLeft,7)
    name:SetSize(math.max(20,row:GetWide()-nameLeft-70),22)
    name:SetFont("HVM.Scoreboard.PlayerName")
    name:SetTextColor(row.TextColor)
    name:SetText(targetPlayer:Nick())
    name:SetContentAlignment(4)
    name:SetWrap(false)
    name:SetMouseInputEnabled(false)
    row.NameLabel = name

    local class=HVM.Classes.GetPortrait(targetPlayer)
    local role = vgui.Create("DLabel",row)
    role:SetPos(nameLeft,30)
    role:SetSize(math.max(20,row:GetWide()-nameLeft-70),18)
    role:SetFont("HVM.Scoreboard.Meta")
    role:SetTextColor(C.MutedText)
    role:SetText(class and class.Name or teamConfig.Name)
    role:SetMouseInputEnabled(false)
    row.RoleLabel = role
    local layout = row.PerformLayout
    row.PerformLayout = function(self,w,h)
        layout(self,w,h)
        name:SetSize(math.max(20,w-nameLeft-70),22)
        name:SetText(HVM.UI.FitText(targetPlayer:Nick(),"HVM.Scoreboard.PlayerName",math.max(20,w-nameLeft-70)))
        role:SetSize(math.max(20,w-nameLeft-70),18)
        role:SetText(HVM.UI.FitText(class and class.Name or teamConfig.Name,"HVM.Scoreboard.Meta",math.max(20,w-nameLeft-70)))
    end

    update_row_state(row)
    scoreboard.Rows[#scoreboard.Rows + 1] = row
    return row
end

local function style_scrollbar(scroll)
    if not IsValid(scroll) then return end
    local bar = scroll:GetVBar()
    if not IsValid(bar) then return end

    local configuredWidth = HVM.Config.UI.Scoreboard.ScrollbarWidth
    bar:SetWide(math.Clamp(tonumber(configuredWidth) or 3, 2, 5))
    bar.Paint = function() end

    if IsValid(bar.btnUp) then
        bar.btnUp:SetTall(0)
        bar.btnUp.Paint = function() end
    end
    if IsValid(bar.btnDown) then
        bar.btnDown:SetTall(0)
        bar.btnDown.Paint = function() end
    end
    if IsValid(bar.btnGrip) then
        bar.btnGrip.Paint = function(self, w, h)
            if h <= 0 then return end
            local alpha = self:IsHovered() and 170 or 85
            draw.RoundedBox(3, 1, 1, w - 2, h - 2, Color(153, 169, 190, alpha))
        end
    end
end

local function create_team_section(parent, key, teamConfig, players)
    local section = vgui.Create("DPanel", parent)
    section:SetPaintBackground(false)
    section.TeamKey = key
    section.TeamConfig = teamConfig
    section.PlayerCount = #players
    section.Expanded = scoreboard.ExpandedByTeam[key] ~= false
    section.CurrentHeight = 40

    local header = vgui.Create("DButton", section)
    header:Dock(TOP)
    header:SetTall(40)
    header:SetText("")
    header:SetCursor("hand")
    header.Paint = function(self, w, h)
        local color = teamConfig.Color
        local bg = Color(
            math.floor(HVM.UI.Theme.Raised.r + color.r * 0.08),
            math.floor(HVM.UI.Theme.Raised.g + color.g * 0.08),
            math.floor(HVM.UI.Theme.Raised.b + color.b * 0.08),
            self:IsHovered() and 248 or 230
        )
        draw.RoundedBox(8, 0, 0, w, h, bg)
        draw.RoundedBox(8, 0, 0, 3, h, color)
        draw.SimpleText(teamConfig.Name:upper(), "HVM.Scoreboard.TeamTitle", 15, h * 0.5,
            teamConfig.TextColor or color, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        draw.SimpleText(tostring(section.PlayerCount), "HVM.Scoreboard.TeamTitle", w - 39, h * 0.5,
            teamConfig.TextColor or color, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
        draw.SimpleText(section.Expanded and "−" or "+", "HVM.Scoreboard.TeamTitle",
            w - 17, h * 0.5, teamConfig.TextColor or color,
            TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end
    header.OnCursorEntered = function()
        play_ui_sound("ScoreboardCategoryHover")
    end

    local scroll = vgui.Create("DScrollPanel", section)
    scroll:SetPos(0, 44)
    scroll:SetSize(100, 0)
    scroll.Paint = nil
    section.Scroll = scroll
    section.Header = header
    style_scrollbar(scroll)

    header.DoClick = function()
        section.Expanded = not section.Expanded
        scoreboard.ExpandedByTeam[key] = section.Expanded
        play_ui_sound("ScoreboardCategoryToggle")
    end

    for index, ply in ipairs(players) do
        create_player_row(scroll:GetCanvas(), ply, teamConfig, index)
    end

    return section
end

local function roster_contains(ply, humans, monsters)
    if not IsValid(ply) then return false end
    for _, candidate in ipairs(humans) do
        if candidate == ply then return true end
    end
    for _, candidate in ipairs(monsters) do
        if candidate == ply then return true end
    end
    return false
end

local function update_profile_values()
    local profile = scoreboard.Profile
    local ply = scoreboard.SelectedPlayer
    if not IsValid(profile) or not IsValid(ply) then return end

    if IsValid(profile.PingValue) then
        profile.PingValue:SetText(tostring(ply:Ping()) .. " ms")
    end
    if IsValid(profile.KillsValue) then
        profile.KillsValue:SetText(tostring(ply:Frags()))
    end
    if IsValid(profile.DeathsValue) then
        profile.DeathsValue:SetText(tostring(ply:Deaths()))
    end
    if IsValid(profile.ScoreValue) then
        local score = ply.GetScore and ply:GetScore() or ply:Frags()
        profile.ScoreValue:SetText(tostring(score))
    end
end

local function get_model_preview_camera(preview)
    local entity = preview:GetEntity()
    if not IsValid(entity) then return end

    entity:SetupBones()

    local mins, maxs = entity:GetRenderBounds()
    if not isvector(mins) or not isvector(maxs) then
        mins, maxs = entity:OBBMins(), entity:OBBMaxs()
    end

    local center = (mins + maxs) * 0.5
    local size = maxs - mins
    local fov = 46
    local halfFOV = math.rad(fov * 0.5)
    local tanHalfFOV = math.max(0.01, math.tan(halfFOV))

    -- Fit the full render bounds with generous margins. The previous camera
    -- was too close for both standard citizen and zombie player models.
    local verticalDistance = (math.max(size.z, 1) * 0.5) / tanHalfFOV
    local horizontalDistance = (math.max(size.x, 1) * 0.5) / tanHalfFOV
    local depthDistance = (math.max(size.y, 1) * 0.5) / tanHalfFOV
    local distance = math.max(verticalDistance, horizontalDistance, depthDistance) * 2.0
    distance = math.max(distance, 175)

    preview:SetFOV(fov)
    preview:SetLookAt(center + Vector(0, 0, size.z * 0.015))
    preview:SetCamPos(center + Vector(distance, distance * 0.08, size.z * 0.015))
    preview:SetDirectionalLight(BOX_FRONT, Color(235, 240, 250))
    preview:SetAmbientLight(Color(105, 115, 130))
end

function scoreboard.BuildProfile(ply)
    local profile = scoreboard.Profile
    if not IsValid(profile) then return end

    local canvas = profile:GetCanvas()
    for _, child in ipairs(canvas:GetChildren()) do
        if IsValid(child) then child:Remove() end
    end
    profile.SelectedPlayer = ply

    if not IsValid(ply) then
        profile.Paint = function(_, w, h)
            draw.RoundedBox(10, 0, 0, w, h, C.Panel)
            draw.SimpleText("ПРОФИЛЬ ИГРОКА", "HVM.Scoreboard.Section", 16, 20,
                C.MutedText, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            draw.SimpleText("Выберите игрока в списке", "HVM.Scoreboard.Meta",
                w * 0.5, h * 0.5, C.MutedText, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        end
        return
    end

    profile.Paint = function(_, w, h)
        draw.RoundedBox(10, 0, 0, w, h, C.Panel)
        draw.RoundedBox(10, 0, 0, w, 2, Color(90, 105, 125, 135))
        draw.SimpleText("ПРОФИЛЬ ИГРОКА", "HVM.Scoreboard.Section", 16, 20,
            C.MutedText, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end

    local y = 34
    local config=HVM.Config.UI.Scoreboard
    local previewHeight=math.min(tonumber(config.ProfilePreviewHeight) or 150,math.max(100,profile:GetWide()*0.55))
    local model = get_model_path(ply)
    if model then
        local preview = vgui.Create("DModelPanel", canvas)
        preview:SetPos(12, y)
        preview:SetSize(profile:GetWide() - 24, previewHeight)
        preview:SetMouseInputEnabled(false)
        preview:SetKeyboardInputEnabled(false)
        preview:SetModel(model)
        local class=HVM.Classes.GetPortrait(ply)
        HVM.UI.ModelPose(preview,class,38)
        local drawModel = preview.Paint
        local art = class and class.Art or (ply:Team()==HVM.Constants.Team.MONSTERS and "faction_monsters" or "faction_humans")
        preview.Paint = function(self,w,h)
            HVM.UI.RoundedImage(8,0,0,w,h,function() HVM.UI.DrawArtwork(art,0,0,w,h,75) end)
            return drawModel(self,w,h)
        end
        get_model_preview_camera(preview)
        y = y + previewHeight + 8
    end

    local name = vgui.Create("DLabel", canvas)
    name:SetPos(16, y)
    name:SetSize(profile:GetWide() - 32, 28)
    name:SetFont("HVM.Scoreboard.ProfileName")
    name:SetTextColor(C.Text)
    name:SetText(HVM.UI.FitText(ply:Nick(),"HVM.Scoreboard.ProfileName",profile:GetWide()-32))
    name:SetMouseInputEnabled(false)
    y = y + 31

    local teamConfig = HVM.Teams.GetConfig(ply:Team())
    local class = HVM.Classes.GetPortrait(ply)
    local teamLabel = vgui.Create("DPanel", canvas)
    teamLabel:SetPos(16, y)
    teamLabel:SetSize(profile:GetWide() - 32, 25)
    teamLabel.Paint = function(_, w, h)
        local tc = teamConfig and teamConfig.Color or C.MutedText
        draw.RoundedBox(6, 0, 0, w, h, HVM.UI.Theme.Raised)
        local caption = class and class.Name or (teamConfig and teamConfig.Name or "Неизвестно")
        draw.SimpleText(HVM.UI.FitText(caption,"HVM.Scoreboard.Meta",w-18),
            "HVM.Scoreboard.Meta", 9, h * 0.5,
            teamConfig and (teamConfig.TextColor or tc) or C.Text,
            TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end
    y = y + 34

    local steamID = ply:IsBot() and "BOT" or ply:SteamID()
    local steamPanel = vgui.Create("DPanel", canvas)
    steamPanel:SetPos(16, y)
    steamPanel:SetSize(profile:GetWide() - 32, 44)
    steamPanel.Paint = function(_, w, h)
        draw.RoundedBox(6, 0, 0, w, h, HVM.UI.Theme.Raised)
        draw.SimpleText("STEAM ID", "HVM.Scoreboard.Section", 9, 9,
            C.MutedText, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        draw.SimpleText(steamID, "HVM.Scoreboard.Meta", 9, 29,
            C.Text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end

    local copyButton = vgui.Create("DButton", steamPanel)
    copyButton:Dock(RIGHT)
    copyButton:DockMargin(0, 6, 6, 6)
    copyButton:SetWide(34)
    copyButton:SetText("")
    copyButton.Paint = function(self, w, h)
        draw.RoundedBox(5, 0, 0, w, h,
            self:IsHovered() and Color(57, 75, 99) or Color(36, 47, 63))
        surface.SetDrawColor(220, 229, 240, 240)
        surface.DrawOutlinedRect(w * 0.27, h * 0.20, 10, 12, 1)
        surface.DrawOutlinedRect(w * 0.43, h * 0.36, 10, 12, 1)
    end
    copyButton.DoClick = function()
        if SetClipboardText then
            SetClipboardText(steamID)
            play_ui_sound("ScoreboardPlayerSelect")
            if notification and notification.AddLegacy then
                notification.AddLegacy("Steam ID скопирован", NOTIFY_GENERIC, 1.5)
            end
        end
    end
    y = y + 54

    local statsTitle = vgui.Create("DLabel", canvas)
    statsTitle:SetPos(16, y)
    statsTitle:SetSize(profile:GetWide() - 32, 20)
    statsTitle:SetFont("HVM.Scoreboard.Section")
    statsTitle:SetTextColor(C.MutedText)
    statsTitle:SetText("СТАТИСТИКА")
    statsTitle:SetMouseInputEnabled(false)
    y = y + 25

    local statItems = {
        { key = "KillsValue", title = "УБИЙСТВА", value = ply:Frags() },
        { key = "DeathsValue", title = "СМЕРТИ", value = ply:Deaths() },
        { key = "ScoreValue", title = "СЧЁТ", value = ply.GetScore and ply:GetScore() or ply:Frags() },
        { key = "PingValue", title = "ПИНГ", value = tostring(ply:Ping()) .. " ms" }
    }

    local gap = 8
    local statWidth = math.floor((profile:GetWide() - 32 - gap) * 0.5)
    for index, stat in ipairs(statItems) do
        local statData = stat
        local column = (index - 1) % 2
        local rowIndex = math.floor((index - 1) / 2)
        local card = vgui.Create("DPanel", canvas)
        card:SetPos(16 + column * (statWidth + gap), y + rowIndex * 61)
        card:SetSize(statWidth, 54)
        card.Paint = function(_, w, h)
            draw.RoundedBox(7, 0, 0, w, h, HVM.UI.Theme.Raised)
            draw.SimpleText(statData.title, "HVM.Scoreboard.Section", 9, 13,
                C.MutedText, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end

        local valueLabel = vgui.Create("DLabel", card)
        valueLabel:SetPos(9, 21)
        valueLabel:SetSize(statWidth - 18, 27)
        valueLabel:SetFont("HVM.Scoreboard.StatValue")
        valueLabel:SetTextColor(C.Text)
        valueLabel:SetText(tostring(statData.value))
        valueLabel:SetMouseInputEnabled(false)
        profile[statData.key] = valueLabel
    end

    y = y+126
    local actions = {}
    for _,action in ipairs(HVM.Config.UI.Scoreboard.AdminActions or {}) do
        if can_target_action(action,ply) then actions[#actions+1]=action end
    end
    if #actions>0 then
        local heading = vgui.Create("DLabel",canvas)
        heading:SetPos(16,y)
        heading:SetSize(profile:GetWide()-32,24)
        heading:SetFont("HVM.Scoreboard.Section")
        heading:SetTextColor(C.MutedText)
        heading:SetText("ДЕЙСТВИЯ АДМИНИСТРАТОРА")
        y = y+30
        local targetID = ply:UserID()
        local height=tonumber(config.AdminButtonHeight) or 36
        local gap=tonumber(config.AdminButtonGap) or 6
        for i,action in ipairs(actions) do
            local button=HVM.UI.Button(canvas,action.Label,function() open_admin_action(action,ply,targetID) end)
            button.HVMAdminAction=action.Command
            button.HVMOutlined=true
            button:SetPos(16,y+(i-1)*(height+gap))
            button:SetSize(profile:GetWide()-32,height)
            button.Think=function(self)
                self:SetEnabled(IsValid(ply) and ply:UserID()==targetID and can_target_action(action,ply))
            end
        end
    end

    update_profile_values()
end

local function layout_sections()
    -- Preserve the two-side layout. Additional registered teams get their own
    -- independently scrollable section, with the local side placed first.
    local sections = scoreboard.Sections or {}
    if #sections ~= 2 or not IsValid(scoreboard.HumansSection) or not IsValid(scoreboard.MonstersSection) then
        if not IsValid(scoreboard.Roster) or #sections == 0 then return end
        local w, h = scoreboard.Roster:GetSize()
        table.sort(sections, function(a, b)
            local localID = IsValid(LocalPlayer()) and LocalPlayer():Team() or -1
            if (a.TeamConfig.ID == localID) ~= (b.TeamConfig.ID == localID) then
                return a.TeamConfig.ID == localID
            end
            return a.TeamConfig.ID < b.TeamConfig.ID
        end)
        local header = 40
        local content = math.max(0, h - #sections * header - (#sections - 1) * 8)
        local expanded = 0
        for _, section in ipairs(sections) do
            if section.Expanded and section.PlayerCount > 0 then expanded = expanded + 1 end
        end
        local y = 0
        for _, section in ipairs(sections) do
            local height = header
            if section.Expanded and section.PlayerCount > 0 then height = height + content / math.max(1, expanded) end
            section:SetPos(0, y)
            section:SetSize(w, height)
            section.Scroll:SetPos(0, header)
            section.Scroll:SetSize(w, math.max(0, height - header))
            section.Scroll:SetVisible(height > header)
            y = y + height + 8
        end
        return
    end
    if not IsValid(scoreboard.Roster) or not IsValid(scoreboard.HumansSection)
        or not IsValid(scoreboard.MonstersSection) then return end

    local roster = scoreboard.Roster
    local w, h = roster:GetSize()
    local headerHeight = tonumber(HVM.Config.UI.Scoreboard.TeamHeaderHeight) or 40
    local gap = 8
    local availableContent = math.max(0, h - headerHeight * 2 - gap)
    local rowPitch = (tonumber(HVM.Config.UI.Scoreboard.RowHeight) or 48) + 4

    local humans = scoreboard.HumansSection
    local monsters = scoreboard.MonstersSection
    local activeKey = get_local_team_key()
    local active = activeKey == "Monsters" and monsters or humans
    local inactive = activeKey == "Monsters" and humans or monsters

    local activeDemand = active.Expanded and (active.PlayerCount * rowPitch) or 0
    local inactiveDemand = inactive.Expanded and (inactive.PlayerCount * rowPitch) or 0
    local totalDemand = activeDemand + inactiveDemand

    local activeContent = activeDemand
    local inactiveContent = inactiveDemand

    -- When both rosters overflow the viewport, reserve the larger share for
    -- the local player's team. If one side has fewer rows than its share,
    -- redistribute the unused space to the side that still has hidden rows.
    if totalDemand > availableContent and totalDemand > 0 then
        local configuredShare = tonumber(HVM.Config.UI.Scoreboard.ActiveTeamSpaceShare) or 0.70
        local activeShare = math.Clamp(configuredShare, 0.55, 0.85)

        activeContent = math.min(activeDemand, availableContent * activeShare)
        inactiveContent = math.min(inactiveDemand, availableContent * (1 - activeShare))

        local remaining = math.max(0, availableContent - activeContent - inactiveContent)
        local extraActive = math.min(remaining, math.max(0, activeDemand - activeContent))
        activeContent = activeContent + extraActive
        remaining = math.max(0, remaining - extraActive)

        local extraInactive = math.min(remaining, math.max(0, inactiveDemand - inactiveContent))
        inactiveContent = inactiveContent + extraInactive
    end

    local activeTarget = headerHeight + activeContent
    local inactiveTarget = headerHeight + inactiveContent
    local speed = math.min(1, FrameTime() * 14)

    active.CurrentHeight = Lerp(speed, active.CurrentHeight or activeTarget, activeTarget)
    inactive.CurrentHeight = Lerp(speed, inactive.CurrentHeight or inactiveTarget, inactiveTarget)
    if math.abs(active.CurrentHeight - activeTarget) < 0.5 then active.CurrentHeight = activeTarget end
    if math.abs(inactive.CurrentHeight - inactiveTarget) < 0.5 then inactive.CurrentHeight = inactiveTarget end

    -- The team the local player belongs to is always the upper section.
    active:SetPos(0, 0)
    active:SetSize(w, math.max(headerHeight, active.CurrentHeight))
    inactive:SetPos(0, active.CurrentHeight + gap)
    inactive:SetSize(w, math.max(headerHeight, inactive.CurrentHeight))

    for _, section in ipairs({ active, inactive }) do
        local scroll = section.Scroll
        if IsValid(scroll) then
            scroll:SetPos(0, headerHeight)
            scroll:SetSize(w, math.max(0, section:GetTall() - headerHeight))
            scroll:SetVisible(section.Expanded and section.PlayerCount > 0
                and section:GetTall() > headerHeight + 2)
        end
    end
end

local function rebuild_roster()
    if not IsValid(scoreboard.Frame) or not IsValid(scoreboard.Roster) then return end
    for _, section in ipairs(scoreboard.Sections or {}) do
        if IsValid(section) then section:Remove() end
    end
    scoreboard.Rows, scoreboard.Sections = {}, {}
    local all = {}
    for _, config in ipairs(HVM.Teams.List()) do
        local players = get_players_for_team(config.ID)
        for _, ply in ipairs(players) do all[#all + 1] = ply end
        local section = create_team_section(scoreboard.Roster, config.Key, config, players)
        scoreboard.Sections[#scoreboard.Sections + 1] = section
        if config.ID == HVM.Constants.Team.HUMANS then scoreboard.HumansSection = section end
        if config.ID == HVM.Constants.Team.MONSTERS then scoreboard.MonstersSection = section end
    end
    scoreboard.Signature = make_signature()
    local found = false
    for _, ply in ipairs(all) do if ply == scoreboard.SelectedPlayer then found = true end end
    if not found then
        local own = LocalPlayer()
        scoreboard.SelectedPlayer = IsValid(own) and HVM.Teams.IsPlayableTeam(own:Team()) and own or all[1]
    end
    scoreboard.BuildProfile(scoreboard.SelectedPlayer)
    layout_sections()
end

function scoreboard.Open()
    if IsValid(scoreboard.Frame) then return end
    if HVM.TeamPicker and HVM.TeamPicker.IsOpen then return end

    local config = HVM.Config.UI.Scoreboard or {}
    local width = math.min(tonumber(config.Width) or 1160, ScrW() - 40)
    local height = math.min(tonumber(config.Height) or 720, ScrH() - 40)
    -- Respect actual screen bounds, including small 640x480 windows.
    width = math.max(1,width)
    height = math.max(1,height)

    local frame = vgui.Create("DPanel")
    frame:SetSize(width, height)
    frame:Center()
    frame:SetMouseInputEnabled(true)
    frame:SetKeyboardInputEnabled(false)
    frame:MakePopup()
    frame:SetKeyboardInputEnabled(false)
    frame:SetZPos(32000)
    frame.Paint = function(_, w, h)
        draw.RoundedBox(14, 0, 0, w, h, HVM.UI.Theme.Border)
        draw.RoundedBox(12, 2, 2, w - 4, h - 4, C.Background)
        -- Thin, inset blue/red accents: no oversized stripe outside the frame.
        draw.RoundedBoxEx(2, 14, 8, (w - 28) * 0.5, 2, C.Blue, true, false, false, false)
        draw.RoundedBoxEx(2, 14 + (w - 28) * 0.5, 8, (w - 28) * 0.5, 2, C.Red, false, true, false, false)
        draw.SimpleText(HVM.Config.General.Name or "Люди VS Монстры",
            "HVM.Scoreboard.Title", 18, 30, C.Text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end

    local contentX, contentY = 12, 54
    local contentW, contentH = width - 24, height - 66
    local gap = 12
    local preferred=tonumber(config.ProfileWidth) or 330
    local profileWidth=math.floor(math.min(preferred,contentW*(tonumber(config.ProfileShare) or 0.34)))
    profileWidth=math.max(math.min(230,contentW*0.42),profileWidth)
    local rosterWidth = contentW - profileWidth - gap

    local roster = vgui.Create("DPanel", frame)
    roster:SetPos(contentX, contentY)
    roster:SetSize(rosterWidth, contentH)
    roster:SetPaintBackground(false)

    local profile = vgui.Create("DScrollPanel", frame)
    profile:SetPos(contentX + rosterWidth + gap, contentY)
    profile:SetSize(profileWidth, contentH)
    scoreboard.Profile = profile
    style_scrollbar(profile)
    scoreboard.Roster = roster

    frame.Think = function()
        if not IsValid(scoreboard.Frame) then return end
        layout_sections()
    end

    scoreboard.Frame = frame
    scoreboard.Signature = nil
    gui.EnableScreenClicker(true)

    scoreboard.BuildProfile(nil)
    rebuild_roster()

    timer.Create("HVM.Scoreboard.Refresh", math.max(0.25, tonumber(config.RefreshInterval) or 0.5), 0, function()
        if not IsValid(scoreboard.Frame) then
            timer.Remove("HVM.Scoreboard.Refresh")
            return
        end

        local signature = make_signature()

        if signature ~= scoreboard.Signature then
            rebuild_roster()
        else
            for _, row in ipairs(scoreboard.Rows) do
                update_row_state(row)
            end
            update_profile_values()
        end
    end)
end

function scoreboard.Close()
    timer.Remove("HVM.Scoreboard.Refresh")
    if IsValid(scoreboard.Frame) then
        scoreboard.Frame:Remove()
    end
    scoreboard.Frame = nil
    scoreboard.Roster = nil
    scoreboard.Profile = nil
    scoreboard.HumansSection = nil
    scoreboard.MonstersSection = nil
    scoreboard.Sections = {}
    scoreboard.Rows = {}
    scoreboard.Signature = nil
    scoreboard.SelectedPlayer = nil
    if IsValid(scoreboard.ActionDialog) then scoreboard.ActionDialog:MakePopup()
    else gui.EnableScreenClicker(false) end
end

function GM:ScoreboardShow()
    scoreboard.Open()
    return true
end

function GM:ScoreboardHide()
    scoreboard.Close()
end
