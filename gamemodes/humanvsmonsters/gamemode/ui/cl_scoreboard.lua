-- HumanVsMonsters | Vertical team scoreboard with player profile panel

if not CLIENT then return end

HVM = HVM or {}
HVM.Scoreboard = HVM.Scoreboard or {}

local scoreboard = HVM.Scoreboard
-- A partial Lua refresh must remove the old tree and its timer before
-- replacing Lua state, otherwise its VGUI callbacks remain on screen.
if IsValid(scoreboard.ActionDialog) then scoreboard.ActionDialog:Remove() end
if IsValid(scoreboard.Frame) then
    scoreboard.Frame:Remove()
    if not (HVM.Chat and HVM.Chat.IsOpen) and not (HVM.TeamPicker and HVM.TeamPicker.IsOpen) then
        gui.EnableScreenClicker(false)
    end
end
timer.Remove("HVM.Scoreboard.Refresh")
scoreboard.Frame,scoreboard.ActionDialog,scoreboard.Roster,scoreboard.Profile=nil,nil,nil,nil
scoreboard.Sections,scoreboard.HumansSection,scoreboard.MonstersSection={},nil,nil
scoreboard.Rows = {}
scoreboard.Signature = nil
scoreboard.SelectedPlayer = nil
scoreboard.ExpandedByTeam = scoreboard.ExpandedByTeam or {}
-- Native voice blocking aliases bots' shared SteamID ("BOT"). Bots have no
-- human microphone; keep their test/visual mute state local per connection,
-- never call the native voice mute API for them.
scoreboard.BotVoiceMuted = scoreboard.BotVoiceMuted or {}
hook.Add("EntityRemoved","HVM.Scoreboard.BotVoiceMuted",function(entity)
    scoreboard.BotVoiceMuted[entity]=nil
end)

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

-- Keep the existing scoreboard font IDs; values are configured centrally.
for _,name in ipairs({"Title","TeamTitle","PlayerName","Meta","ProfileName","Section","StatValue"}) do
    local font=HVM.Config.UI.Fonts["Scoreboard"..name] or HVM.Config.UI.Fonts.ChatName or {17,700,"PT Sans"}
    surface.CreateFont("HVM.Scoreboard."..name,{font=font[3],size=font[1],weight=font[2],extended=true,antialias=true})
end
local ui=HVM.UI
-- AutoRefresh may reload this screen before the shared UI helpers.
local function play_ui_sound(key)
    if ui.PlaySound then ui.PlaySound(key) end
end
local function draw_icon(...)
    if ui.DrawScoreboardIcon then ui.DrawScoreboardIcon(...) end
end
local function ping_tint(ping)
    if ui.PingQuality then local _,tint=ui.PingQuality(ping);return tint end
    local theme=ui.Theme
    if ping<=(tonumber(theme.PingGoodMax) or 80) then return theme.PingGood or Color(145,224,190) end
    if ping<=(tonumber(theme.PingMediumMax) or 150) then return theme.PingMedium or Color(255,201,125) end
    return theme.PingPoor or Color(255,103,114)
end
local function opacity(color,alpha) return Color(color.r,color.g,color.b,alpha) end
local rankColors={
    staff=Color(251,204,82), vip=Color(143,216,185),
    user=Color(161,177,194), custom=Color(174,199,230)
}
local function player_rank(ply)
    -- SAM stores its actual rank separately from engine GetUserGroup.
    -- IsAdmin follows SAM inheritance; a rank's display name is not a permission.
    local raw=type(ply.sam_getrank)=="function" and ply:sam_getrank()
        or (type(ply.GetUserGroup)=="function" and ply:GetUserGroup()) or "user"
    if not isstring(raw) or raw=="" then raw="user" end
    -- ASCII control bytes only: locale-sensitive %c can split Cyrillic UTF-8.
    raw=raw:gsub("[%z\1-\31\127]"," "):gsub("^ +",""):gsub(" +$","")
    if raw=="" then raw="user" end
    local key=string.lower(raw)
    local labels=HVM.Config.UI.Scoreboard.RankLabels or {}
    local label=labels[key] or raw
    if not isstring(label) or label=="" then label=raw end
    label=label:gsub("[%z\1-\31\127]"," ")
    local staff=ply:IsAdmin()==true
    local vip=key=="vip" or (type(ply.CheckGroup)=="function" and ply:CheckGroup("vip"))
    local kind=staff and "staff" or (vip and "vip" or (key=="user" and "user" or "custom"))
    return label,kind,raw
end
local function rank_badge(panel,x,y,w,h,label,kind)
    if w<1 then return end
    local tint=rankColors[kind] or rankColors.user
    ui.AngularPanel(x,y,w,h,opacity(tint,48))
    local crown=kind=="staff" and w>=36 and ui.DrawAdminCrown
    if crown then ui.DrawAdminCrown(x+5,y+(h-14)/2,14,tint) end
    local left=crown and 23 or 6
    local revision=ui.TextLayoutRevision or 0
    local cached=panel.RankLayout
    if type(cached)~="table" or cached.label~=label or cached.width~=w or cached.left~=left or cached.revision~=revision then
        cached={label=label,width=w,left=left,revision=revision,
            text=ui.FitText(label,"HVM.Scoreboard.Meta",math.max(1,w-left-5))}
        panel.RankLayout=cached
    end
    draw.SimpleText(cached.text,"HVM.Scoreboard.Meta",x+left,y+h/2,tint,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
end

local function icon_button(button, label, icon, tint, filled)
    button.Paint=function(self,w,h)
        local enabled=self:IsEnabled()
        local accent=enabled==false and C.MutedText or tint
        local hovered=enabled~=false and self:IsHovered()
        ui.AngularPanel(0,0,w,h,opacity(accent,hovered and 170 or 95))
        ui.AngularPanel(1,1,w-2,h-2,filled and opacity(accent,hovered and 235 or 210)
            or (hovered and HVM.UI.Theme.Raised or C.Panel))
        -- Identical tile and optical scale for every action glyph.
        local tile=math.min(28,h-6)
        local glyph=tile-5
        local iconTint=filled and C.Background or accent
        draw.RoundedBox(5,8,math.floor((h-tile)/2),tile,tile,opacity(iconTint,filled and 38 or 25))
        draw_icon(icon,8+(tile-glyph)/2,(h-glyph)/2,glyph,iconTint)
        local font="HVM.UI.ScoreboardAction"
        draw.SimpleText(ui.FitText(label,font,math.max(10,w-54)),font,46,h/2,
            filled and C.Background or (enabled==false and C.MutedText or C.Text),TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
    end
    button.OnCursorEntered=function() play_ui_sound("ScoreboardCategoryHover") end
end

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

local function is_frozen(ply)
    -- SAM publishes this state to every client, including late joiners.
    -- Do not infer it from movement speed or toggle optimistically.
    return IsValid(ply) and type(ply.sam_get_nwvar)=="function"
        and ply:sam_get_nwvar("frozen",false)==true or false
end

local function can_target_action(action,ply)
    local frozen=action.Frozen
    -- Partial Lua refresh may still have the older config without Frozen.
    if action.Command=="freeze" then frozen=false
    elseif action.Command=="unfreeze" then frozen=true end
    return can_admin_action(action.Command)
        and (action.Muted==nil or action.Muted==is_muted(ply))
        and (frozen==nil or frozen==is_frozen(ply))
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
    local reasonLabel=HVM.UI.Label(frame,"Причина","ScoreboardSection",C.Text,1)
    reasonLabel:Dock(NODOCK)
    reasonLabel:SetPos(16,36)
    reasonLabel:SetSize(frame:GetWide()-32,22)
    local reason=vgui.Create("DTextEntry",frame)
    reason:SetPos(16,61)
    reason:SetSize(frame:GetWide()-32,30)
    reason:SetFont("HVM.UI.ScoreboardAction")
    reason:SetPlaceholderText("Укажите причину")
    local minutes
    if action.Duration then
        local label=HVM.UI.Label(frame,"Срок в минутах (0 — бессрочно)","ScoreboardSection",C.Text,1)
        label:Dock(NODOCK)
        label:SetPos(16,96)
        label:SetSize(frame:GetWide()-32,22)
        minutes=vgui.Create("DNumberWang",frame)
        minutes:SetPos(16,121)
        minutes:SetSize(frame:GetWide()-32,26)
        minutes:SetMinMax(0,5256000)
        minutes:SetDecimals(0)
        minutes:SetFont("HVM.UI.ScoreboardAction")
        minutes:SetValue(30)
    end
    local accept=HVM.UI.Button(frame,"Подтвердить",function()
        if not valid_target() then frame:Remove() return end
        play_ui_sound("ScoreboardPlayerSelect")
        run(reason:GetValue(),IsValid(minutes) and minutes:GetValue() or nil)
        frame:Remove()
    end,true)
    accept:SetPos(16,frame:GetTall()-46)
    accept:SetSize(frame:GetWide()-32,32)
    icon_button(accept,"Подтвердить","check",C.BlueText,true)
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

local function player_signature(ply)
    local class,_,portraitID=HVM.Classes.GetPortrait(ply)
    local label,kind,rank=player_rank(ply)
    -- UserID distinguishes a newly joined bot/player reusing an entity index;
    -- length-safe nickname quoting avoids separator collisions.
    local nick=ply:Nick()
    return table.concat({tostring(ply:Team()),tostring(ply:EntIndex()),tostring(ply:UserID()),
        ply:SteamID64() or "",string.format("%q",nick),tostring(get_model_path(ply)),
        portraitID or "",class and class.ID or "",class and class.Name or "",
        string.format("%q",rank),string.format("%q",label),kind},"\31"),nick
end

local function profile_signature(ply, rowSignature)
    if not IsValid(ply) then return "" end
    local parts={rowSignature or player_signature(ply),tostring(is_muted(ply))}
    for _,action in ipairs(HVM.Config.UI.Scoreboard.AdminActions or {}) do
        parts[#parts+1]=action.Command..":"..tostring(can_target_action(action,ply))
    end
    return table.concat(parts,"\30")
end

local function roster_snapshot()
    -- EntityRemoved is the normal cleanup; this also handles stale/reused
    -- entities after Lua refresh, bot rejoin or UserID changes.
    for bot,uid in pairs(scoreboard.BotVoiceMuted) do
        if not IsValid(bot) or not bot:IsBot() or bot:UserID()~=uid then
            scoreboard.BotVoiceMuted[bot]=nil
        end
    end
    local grouped,signatures={},{}
    local teams={}
    for _,config in ipairs(HVM.Teams.List()) do teams[#teams+1]=config end
    local spectator=HVM.Round and HVM.Round.GetSpectatorConfig and HVM.Round.GetSpectatorConfig()
    if spectator then teams[#teams+1]=spectator end
    for _,config in ipairs(teams) do grouped[config.ID]={} end
    -- Resolve sort keys once per refresh, not on every comparison. Keep
    -- UserID as the deterministic tie-breaker for identical nicknames.
    local names={}
    local total,admins=0,0
    for _,ply in player.Iterator() do
        total=total+1
        if IsValid(ply) then
            if ply:IsAdmin() then admins=admins+1 end
            local group=grouped[ply:Team()]
            if group then
                group[#group+1]=ply
                local signature,nick=player_signature(ply)
                signatures[ply]=signature
                names[ply]=string.lower(nick)
            end
        end
    end
    local function by_name(a,b)
        if names[a]==names[b] then return a:UserID()<b:UserID() end
        return names[a]<names[b]
    end
    for _,group in pairs(grouped) do
        if #group>1 then table.sort(group,by_name) end
    end
    -- A rank count is not a duty roster. Hide an empty administrative
    -- section so the approved two-team layout remains unchanged.
    local visible={}
    for _,side in ipairs(teams) do
        if (side.IsAdministrative~=true and side.IsSpectator~=true) or #grouped[side.ID]>0 then visible[#visible+1]=side end
    end
    return visible,grouped,signatures,total,admins
end
local function header_height()
    return math.max(32,tonumber(HVM.Config.UI.Scoreboard.TeamHeaderHeight) or 40)
end
local function get_scroll(panel)
    local bar=IsValid(panel) and panel:GetVBar()
    return IsValid(bar) and bar.GetScroll and tonumber(bar:GetScroll()) or 0
end
local function restore_scroll(panel,position)
    if not IsValid(panel) or position==nil then return end
    if panel.InvalidateLayout then panel:InvalidateLayout(true) end
    local bar=panel:GetVBar()
    if IsValid(bar) and bar.SetScroll then bar:SetScroll(position) end
end

local function update_public_level(badge,ply)
    if not IsValid(badge) or not IsValid(ply) then return end
    local public=HVM.PublicProfile
    local bot=ply:IsBot()
    local level=public and (public.DisplayLevel or public.Level) and (public.DisplayLevel or public.Level)(ply) or nil
    if badge.LastLevel~=level or badge.LastBot~=bot then
        badge.LastLevel,badge.LastBot=level,bot
        badge.Caption=level==nil and "—" or tostring(level)
        badge.HasLevel=level~=nil
        local tooltip=badge.TooltipTarget or badge
        if IsValid(tooltip) and tooltip.SetTooltip then
            tooltip:SetTooltip(bot and (level~=nil and "Тестовый уровень бота — история не сохраняется" or "У ботов нет уровней")
                or level==nil and "Уровень игрока пока недоступен" or "Уровень игрока: "..level)
        end
    end
end
local function draw_level_badge(badge,w,h,accent,font)
    if w<3 or h<3 then return end
    local tint=badge.HasLevel and accent or C.MutedText
    local radius=math.min(w,h)/2
    local edge=opacity(tint,badge.HasLevel and 80 or 30)
    if ui.DrawDisc then
        ui.DrawDisc(w/2,h/2,radius,edge)
        ui.DrawDisc(w/2,h/2,radius-1,HVM.UI.Theme.Background)
    else
        draw.RoundedBox(math.floor(radius),0,0,w,h,edge)
        draw.RoundedBox(math.floor(radius)-1,1,1,w-2,h-2,HVM.UI.Theme.Background)
    end
    local caption=badge.Caption or "—"
    draw.SimpleText(caption,#caption>=3 and "HVM.Scoreboard.Meta" or font,w/2,h/2,tint,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
end
local function update_row_state(row)
    if not IsValid(row) or not IsValid(row.Player) then return end

    if IsValid(row.PingLabel) then
        row.PingLabel:SetText(tostring(row.Player:Ping()) .. " ms")
    end
    update_public_level(row.LevelBadge,row.Player)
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
    row.OwnPlayer=targetPlayer==LocalPlayer()
    row.HoverAmount = 0

    row.Paint = function(self, w, h)
        local color = self.TeamColor
        -- Softer team tint; selected row, class, rank and identity remain
        -- the focus rather than a roster full of equally bright rectangles.
        local shade = self.Alternate and 0.12 or 0.08
        local bg = Color(
            math.floor(HVM.UI.Theme.Surface.r + color.r * shade),
            math.floor(HVM.UI.Theme.Surface.g + color.g * shade),
            math.floor(HVM.UI.Theme.Surface.b + color.b * shade),
            245
        )

        local hovered = IsValid(self.SelectButton) and self.SelectButton:IsHovered()
        self.HoverAmount = Lerp(math.min(1, FrameTime() * 12), self.HoverAmount, hovered and 1 or 0)
        local brighten = self.HoverAmount * 18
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
        -- The local player's reserved voice slot is otherwise empty.
        -- Distinguish your own row even while inspecting somebody else.
        if self.OwnPlayer and w>=150 then
            draw.SimpleText("ВЫ","HVM.Scoreboard.Meta",w-19,h/2,C.MutedText,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        end
    end

    local selectButton = vgui.Create("DButton", row)
    selectButton:SetPos(0, 0)
    selectButton:SetSize(row:GetWide(), row:GetTall())
    selectButton:SetText("")
    selectButton:SetCursor("hand")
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
    if model and not monster then
        local icon = HVM.UI.ModelIcon(row,model,size,1)
        icon:SetPos(5,(row:GetTall()-size)/2)
        row.ModelIcon = icon
        nameLeft = size+12
    elseif monster then
        -- Keep a cheap placeholder in every row. Instantiate the expensive
        -- animated NPC portrait only while its row intersects the viewport.
        row.HVMUpdatePortrait=function(self,visible)
            if not visible or not model then
                if IsValid(self.ModelIcon) then self.ModelIcon:Remove() end
                self.ModelIcon=nil
            elseif not IsValid(self.ModelIcon) and IsValid(targetPlayer) then
                local class=HVM.Classes.GetPortrait(targetPlayer)
                local icon=HVM.UI.ModelIcon(self,model,size,config.MonsterIconZoom or 1,
                    class or {},function()
                        if IsValid(targetPlayer) then return HVM.Monsters.GetBody(targetPlayer) end
                    end)
                icon:SetPos(5,(self:GetTall()-size)/2)
                self.ModelIcon=icon
            end
            if IsValid(self.ModelPlaceholder) then self.ModelPlaceholder:SetVisible(not IsValid(self.ModelIcon)) end
        end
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

    -- Leave an aligned local-voice slot to the right of the ping column.
    -- The own row reserves the same space but has no self-mute control.
    local voiceReserve=36
    local ping = vgui.Create("DLabel", row)
    ping:SetSize(52,row:GetTall())
    ping:SetFont("HVM.Scoreboard.Meta")
    ping:SetTextColor(C.Text)
    ping:SetContentAlignment(5)
    ping:SetMouseInputEnabled(false)
    row.PingLabel = ping
    local pingIcon=vgui.Create("DPanel",row)
    pingIcon:SetPos(math.max(0,row:GetWide()-75-voiceReserve),19)
    pingIcon:SetSize(18,18)
    pingIcon:SetMouseInputEnabled(false)
    pingIcon.Paint=function(_,w,h)
        if not IsValid(targetPlayer) then return end
        draw_icon("ping",0,(h-w)/2,w,ping_tint(targetPlayer:Ping()))
    end
    row.PingIcon=pingIcon

    -- Native GMod local voice mute (same API as the stock scoreboard).
    -- No command, admin permission, HVM.TextMuted update or server packet.
    if targetPlayer~=LocalPlayer() then
        local targetUserID=targetPlayer:UserID()
        local targetBot=targetPlayer:IsBot()
        local mute=vgui.Create("DButton",row)
        mute:SetText("");mute:SetCursor("hand");mute:SetSize(28,28);mute:SetZPos(5)
        local function valid_target()
            return IsValid(targetPlayer) and targetPlayer~=LocalPlayer()
                and targetPlayer:UserID()==targetUserID and targetPlayer:IsBot()==targetBot
                and (targetBot or (type(targetPlayer.IsMuted)=="function" and type(targetPlayer.SetMuted)=="function"))
        end
        local function get_muted()
            if targetBot then return scoreboard.BotVoiceMuted[targetPlayer]==targetUserID end
            return targetPlayer:IsMuted()==true
        end
        local function refresh_mute(button)
            local valid=valid_target()
            local muted=valid and get_muted() or false
            if button.LocalMuteState~=muted or button.LocalMuteValid~=valid then
                button.LocalMuteState,button.LocalMuteValid=muted,valid
                button:SetEnabled(valid)
                button:SetTooltip(muted and "Включить голос игрока у себя"
                    or "Отключить голос игрока только у себя")
            end
            return muted,valid
        end
        mute.Think=function(self) refresh_mute(self) end
        mute.Paint=function(self,w,h)
            local muted,valid=refresh_mute(self)
            local tint=muted and Color(255,132,126) or C.BlueText
            if not valid then tint=C.MutedText end
            ui.AngularPanel(0,0,w,h,opacity(tint,self:IsHovered() and 105 or 54))
            local glyph=math.min(w,h)-8
            draw_icon(muted and "mute" or "unmute",(w-glyph)/2,(h-glyph)/2,glyph,tint)
        end
        mute.DoClick=function(self)
            if not valid_target() then return end
            local muted=not get_muted()
            if targetBot then
                scoreboard.BotVoiceMuted[targetPlayer]=muted and targetUserID or nil
            else
                targetPlayer:SetMuted(muted)
            end
            refresh_mute(self)
            play_ui_sound("ScoreboardPlayerSelect")
        end
        mute.OnCursorEntered=function() if valid_target() then play_ui_sound("ScoreboardPlayerHover") end end
        row.LocalMuteButton=mute
        refresh_mute(mute)
    end

    local name = vgui.Create("DLabel", row)
    name:SetPos(nameLeft,7)
    name:SetSize(math.max(1,row:GetWide()-nameLeft-85-voiceReserve),22)
    name:SetFont("HVM.Scoreboard.PlayerName")
    name:SetTextColor(row.TextColor)
    name:SetText(targetPlayer:Nick())
    name:SetContentAlignment(4)
    name:SetWrap(false)
    name:SetMouseInputEnabled(false)
    row.NameLabel = name

    local class=HVM.Classes.GetPortrait(targetPlayer)
    local roleIcon=vgui.Create("DPanel",row)
    roleIcon:SetPos(nameLeft,30);roleIcon:SetSize(18,18);roleIcon:SetMouseInputEnabled(false)
    roleIcon.Paint=function(_,w,h)
        local size=math.min(w,h)
        if teamConfig.IsAdministrative and ui.DrawAdminCrown then ui.DrawAdminCrown(0,0,size,row.TextColor)
        else draw_icon(monster and "monster" or "role",0,0,size,row.TextColor) end
    end
    row.RoleIcon=roleIcon
    local role = vgui.Create("DLabel",row)
    role:SetPos(nameLeft+23,30)
    role:SetSize(math.max(1,row:GetWide()-nameLeft-108-voiceReserve),18)
    role:SetFont("HVM.UI.ScoreboardRole")
    role:SetTextColor(C.MutedText)
    role:SetText(class and class.Name or teamConfig.Name)
    role:SetMouseInputEnabled(false)
    row.RoleLabel = role

    -- Public progression sits between the portrait and two-line identity.
    -- It is not a roster-signature field, so XP never recreates portraits.
    local levelBadge
    if teamConfig.ID==HVM.Constants.Team.HUMANS or teamConfig.ID==HVM.Constants.Team.MONSTERS then
        levelBadge=vgui.Create("DPanel",row)
        levelBadge:SetMouseInputEnabled(false)
        levelBadge.Caption="—"
        levelBadge.TooltipTarget=selectButton
        levelBadge.Paint=function(self,w,h)
            draw_level_badge(self,w,h,row.TextColor,"HVM.Scoreboard.Meta")
        end
        row.LevelBadge=levelBadge
    end

    -- The rank occupies its own measured slot, not the class or ping column.
    local rankText,rankKind=player_rank(targetPlayer)
    local rank=vgui.Create("DPanel",row)
    rank:SetMouseInputEnabled(false)
    rank.RankText,rank.RankKind=rankText,rankKind
    rank.Paint=function(self,w,h) rank_badge(self,0,0,w,h,rankText,rankKind) end
    row.RankBadge=rank
    local layout = row.PerformLayout
    row.PerformLayout = function(self,w,h)
        layout(self,w,h)
        local room=math.max(0,w-nameLeft-85-voiceReserve)
        local badgeSize=IsValid(levelBadge) and (room>=112 and 28 or room>=80 and 24 or 0) or 0
        local textLeft=nameLeft+(badgeSize>0 and badgeSize+6 or 0)
        local textRoom=math.max(0,room-(textLeft-nameLeft))
        if IsValid(levelBadge) then
            levelBadge:SetVisible(badgeSize>0)
            levelBadge:SetPos(nameLeft,(h-badgeSize)/2);levelBadge:SetSize(badgeSize,badgeSize)
        end
        surface.SetFont("HVM.Scoreboard.Meta")
        local natural=surface.GetTextSize(rankText)+(rankKind=="staff" and 28 or 12)
        local rankWidth=math.max(0,math.min(146,natural,math.floor(textRoom*.53)))
        if rankWidth<20 then rankWidth=0 end
        local nameWidth=math.max(1,textRoom-rankWidth-(rankWidth>0 and 5 or 0))
        rank:SetVisible(rankWidth>=20)
        rank:SetPos(nameLeft+room-rankWidth,8);rank:SetSize(rankWidth,20)
        name:SetPos(textLeft,7)
        name:SetSize(nameWidth,22)
        name:SetText(ui.FitText(targetPlayer:Nick(),"HVM.Scoreboard.PlayerName",nameWidth))
        local roleWidth=math.max(1,w-textLeft-108-voiceReserve)
        roleIcon:SetPos(textLeft,30)
        role:SetPos(textLeft+23,30)
        role:SetSize(roleWidth,18)
        role:SetText(ui.FitText(class and class.Name or teamConfig.Name,"HVM.UI.ScoreboardRole",roleWidth))
        ping:SetPos(math.max(0,w-57-voiceReserve),0)
        ping:SetSize(52,h)
        pingIcon:SetPos(math.max(0,w-75-voiceReserve),(h-18)/2)
        if IsValid(row.LocalMuteButton) then row.LocalMuteButton:SetPos(math.max(0,w-34),(h-28)/2) end
    end

    update_row_state(row)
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
    section.CurrentHeight = header_height()
    section.Rows={}

    local header = vgui.Create("DButton", section)
    header:Dock(TOP)
    header:SetTall(header_height())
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
        local tint=teamConfig.TextColor or color
        ui.AngularPanel(8,(h-32)/2,32,32,opacity(color,65))
        if teamConfig.IsAdministrative and ui.DrawAdminCrown then ui.DrawAdminCrown(11.5,(h-25)/2,25,tint)
        else draw_icon(teamConfig.ID==HVM.Constants.Team.MONSTERS and "monster" or "human",11.5,(h-25)/2,25,tint) end
        draw.SimpleText(ui.FitText(teamConfig.Name:upper(),"HVM.Scoreboard.TeamTitle",math.max(10,w-128)),
            "HVM.Scoreboard.TeamTitle",44,h*.5,tint,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        draw.RoundedBox(6,w-82,(h-24)/2,47,24,opacity(color,50))
        draw.SimpleText(tostring(section.PlayerCount),"HVM.UI.ScoreboardCount",w-58.5,h*.5,tint,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        draw.SimpleText(section.Expanded and "−" or "+","HVM.Scoreboard.TeamTitle",
            w-17,h*.5,tint,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
    header.OnCursorEntered = function()
        play_ui_sound("ScoreboardCategoryHover")
    end

    local scroll = vgui.Create("DScrollPanel", section)
    scroll:SetPos(0, header_height())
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

    return section
end

local function update_section(section,players,signatures)
    local parts={}
    for _,ply in ipairs(players) do parts[#parts+1]=signatures[ply] end
    local signature=table.concat(parts,"\29")
    if section.Signature==signature then return end
    local scroll=section.Scroll
    local canvas=scroll:GetCanvas()
    local position=get_scroll(scroll)
    -- Reconcile rows by live entity AND connection identity. A changed
    -- nickname/class/rank can reorder the roster, but unchanged portraits,
    -- DModelPanels, button closures and hover state stay alive.
    local previous={}
    for _,row in ipairs(section.Rows) do
        if IsValid(row) then previous[row.Player]=row end
    end
    local nextRows={}
    for index,ply in ipairs(players) do
        local row=previous[ply]
        previous[ply]=nil
        local identity=ply:UserID()
        if not IsValid(row) or row.RosterSignature~=signatures[ply]
            or row.RosterUserID~=identity or row:GetParent()~=canvas then
            if IsValid(row) then row:Remove() end
            row=create_player_row(canvas,ply,section.TeamConfig,index)
            row.RosterSignature,row.RosterUserID=signatures[ply],identity
        end
        if row.RosterIndex~=index then
            row.RosterIndex=index
            row.Alternate=index%2==0
            row:SetZPos(index)
        end
        nextRows[index]=row
    end
    for _,row in pairs(previous) do if IsValid(row) then row:Remove() end end
    section.Rows=nextRows
    section.PlayerCount=#players
    section.Signature=signature
    restore_scroll(scroll,position)
end

local function update_profile_values()
    local profile = scoreboard.Profile
    local ply = scoreboard.SelectedPlayer
    if not IsValid(profile) or not IsValid(ply) then return end
    update_public_level(profile.LevelBadge,ply)

    if IsValid(profile.PingValue) then
        profile.PingValue:SetText(tostring(ply:Ping()) .. " ms")
    end
    local side=HVM.Teams.GetConfig(ply:Team())
    local duty=side and side.IsAdministrative
    if IsValid(profile.KillsValue) then
        profile.KillsValue:SetText(duty and "—" or tostring(ply:Frags()))
    end
    if IsValid(profile.DeathsValue) then
        profile.DeathsValue:SetText(duty and "—" or tostring(ply:Deaths()))
    end
    if IsValid(profile.ScoreValue) then
        local score = ply.GetScore and ply:GetScore() or ply:Frags()
        profile.ScoreValue:SetText(duty and "—" or tostring(score))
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

    local position=profile.SelectedPlayer==ply and get_scroll(profile) or 0
    profile.Signature=profile_signature(ply)
    local canvas = profile:GetCanvas()
    for _, child in ipairs(canvas:GetChildren()) do
        if IsValid(child) then child:Remove() end
    end
    profile.SelectedPlayer = ply
    profile.LevelBadge,profile.NameLabel,profile.StatsHeader,profile.PublicStatsButton=nil,nil,nil,nil

    if not IsValid(ply) then
        profile.Paint = function(_, w, h)
            draw.RoundedBox(10, 0, 0, w, h, C.Panel)
            draw_icon("human",16,10,20,C.MutedText)
            draw.SimpleText("ПРОФИЛЬ ИГРОКА","HVM.Scoreboard.Section",39,20,
                C.MutedText,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
            draw.SimpleText("Выберите игрока в списке", "HVM.Scoreboard.Meta",
                w * 0.5, h * 0.5, C.MutedText, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        end
        return
    end

    local ownProfile=ply==LocalPlayer()
    profile.Paint = function(_, w, h)
        draw.RoundedBox(10, 0, 0, w, h, C.Panel)
        draw.RoundedBox(10, 0, 0, w, 2, Color(90, 105, 125, 135))
        draw_icon("human",16,10,20,C.MutedText)
        draw.SimpleText(ownProfile and "ВАШ ПРОФИЛЬ" or "ПРОФИЛЬ ИГРОКА","HVM.Scoreboard.Section",39,20,
            C.MutedText,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
    end

    local y = 34
    -- Capture presentation data while the entity is valid. The selected
    -- player can disconnect between roster refresh and the next Paint.
    local teamID=ply:Team()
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
        local art = class and class.Art or (teamID==HVM.Constants.Team.MONSTERS and "faction_monsters" or "faction_humans")
        preview.Paint = function(self,w,h)
            HVM.UI.RoundedImage(8,0,0,w,h,function() HVM.UI.DrawArtwork(art,0,0,w,h,75) end)
            return drawModel(self,w,h)
        end
        get_model_preview_camera(preview)
        y = y + previewHeight + 8
    end

    local gameplay=teamID==HVM.Constants.Team.HUMANS or teamID==HVM.Constants.Team.MONSTERS
    local levelWidth=gameplay and math.max(0,math.min(32,math.floor((profile:GetWide()-32)*.40))) or 0
    local nameWidth=math.max(1,profile:GetWide()-32-(levelWidth>0 and levelWidth+8 or 0))
    local name = vgui.Create("DLabel", canvas)
    name:SetPos(16, y)
    name:SetSize(nameWidth,32)
    name:SetFont("HVM.Scoreboard.ProfileName")
    name:SetTextColor(C.Text)
    name:SetText(HVM.UI.FitText(ply:Nick(),"HVM.Scoreboard.ProfileName",nameWidth))
    name:SetMouseInputEnabled(false)
    profile.NameLabel=name
    if gameplay and levelWidth>0 then
        local badge=vgui.Create("DPanel",canvas)
        badge:SetPos(profile:GetWide()-16-levelWidth,y+(32-levelWidth)/2);badge:SetSize(levelWidth,levelWidth)
        badge:SetMouseInputEnabled(true)
        badge.Caption="—"
        local accent=teamID==HVM.Constants.Team.MONSTERS and C.RedText or C.BlueText
        badge.Paint=function(self,w,h)
            draw_level_badge(self,w,h,accent,"HVM.Scoreboard.PlayerName")
        end
        profile.LevelBadge=badge
        update_public_level(badge,ply)
    end
    y = y + 35

    local teamConfig = HVM.Teams.GetConfig(teamID)
    if not teamConfig and teamID==TEAM_SPECTATOR and HVM.Round and HVM.Round.GetSpectatorConfig then
        teamConfig=HVM.Round.GetSpectatorConfig()
    end
    local class = HVM.Classes.GetPortrait(ply)
    local teamLabel = vgui.Create("DPanel", canvas)
    teamLabel:SetPos(16, y)
    teamLabel:SetSize(profile:GetWide() - 32, 25)
    teamLabel.HVMProfileTeam=true
    local teamIcon=teamID==HVM.Constants.Team.MONSTERS and "monster" or "role"
    local classCaption=class and class.Name or (teamConfig and teamConfig.Name or "Неизвестно")
    teamLabel.Paint = function(self, w, h)
        local tc = teamConfig and teamConfig.Color or C.MutedText
        draw.RoundedBox(6,0,0,w,h,opacity(tc,32))
        if teamConfig and teamConfig.IsAdministrative and ui.DrawAdminCrown then ui.DrawAdminCrown(7,(h-20)/2,20,tc)
        else draw_icon(teamIcon,7,(h-20)/2,20,tc) end
        local width,revision=math.max(10,w-38),ui.TextLayoutRevision
        if self.HVMFitWidth~=width or self.HVMFitRevision~=revision then
            self.HVMFitWidth,self.HVMFitRevision=width,revision
            self.HVMFitCaption=ui.FitText(classCaption,"HVM.UI.ScoreboardRole",width)
        end
        draw.SimpleText(self.HVMFitCaption,
            "HVM.UI.ScoreboardRole",31,h*.5,
            teamConfig and (teamConfig.TextColor or tc) or C.Text,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
    end
    y = y + 34

    local rankText,rankKind=player_rank(ply)
    local rankPanel=vgui.Create("DPanel",canvas)
    rankPanel:SetPos(16,y);rankPanel:SetSize(profile:GetWide()-32,27)
    rankPanel.RankText,rankPanel.RankKind=rankText,rankKind
    local caption="РАНГ: "..rankText
    rankPanel.Paint=function(self,w,h)
        rank_badge(self,0,0,w,h,caption,rankKind)
    end
    profile.RankBadge=rankPanel
    y=y+34

    local steamID = ply:IsBot() and "BOT" or ply:SteamID()
    local steamPanel = vgui.Create("DPanel", canvas)
    steamPanel:SetPos(16, y)
    steamPanel:SetSize(profile:GetWide() - 32, 44)
    steamPanel.Paint = function(self, w, h)
        draw.RoundedBox(6, 0, 0, w, h, HVM.UI.Theme.Raised)
        draw_icon("id",9,12,22,C.BlueText)
        draw.SimpleText("STEAM ID","HVM.Scoreboard.Section",38,10,
            C.MutedText,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        local width,revision=math.max(10,w-84),ui.TextLayoutRevision
        if self.HVMFitWidth~=width or self.HVMFitRevision~=revision then
            self.HVMFitWidth,self.HVMFitRevision=width,revision
            self.HVMFitCaption=ui.FitText(steamID,"HVM.UI.ScoreboardID",width)
        end
        draw.SimpleText(self.HVMFitCaption,
            "HVM.UI.ScoreboardID",38,29,C.Text,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
    end

    local copyButton = vgui.Create("DButton", steamPanel)
    copyButton:Dock(RIGHT)
    copyButton:DockMargin(0, 6, 6, 6)
    copyButton:SetWide(34)
    copyButton:SetText("")
    copyButton:SetCursor("hand")
    copyButton:SetTooltip("Скопировать SteamID")
    copyButton.Paint = function(self, w, h)
        draw.RoundedBox(5, 0, 0, w, h,
            self:IsHovered() and Color(57, 75, 99) or Color(36, 47, 63))
        draw_icon("copy",(w-20)/2,(h-20)/2,20,C.BlueText)
    end
    copyButton.OnCursorEntered=function() play_ui_sound("ScoreboardPlayerHover") end
    copyButton.DoClick = function()
        if SetClipboardText then
            SetClipboardText(steamID)
            play_ui_sound("ScoreboardPlayerSelect")
            if notification and notification.AddLegacy then
                notification.AddLegacy("Steam ID скопирован", NOTIFY_GENERIC, 1.5)
            end
        end
    end
    y = y + 57

    -- One coherent statistics header. The public-detail action is visually
    -- distinct from SAM admin actions and no longer crowds the cards below.
    local buttonWidth=gameplay and math.min(118,math.floor((profile:GetWide()-32)*.48)) or 0
    local titleWidth=math.max(1,profile:GetWide()-32-(buttonWidth>0 and buttonWidth+8 or 0))
    local statsTitle = vgui.Create("DLabel", canvas)
    statsTitle:SetPos(16,y)
    statsTitle:SetSize(titleWidth,27)
    statsTitle:SetFont("HVM.Scoreboard.Section")
    statsTitle:SetTextColor(C.MutedText)
    statsTitle:SetText(ui.FitText(teamConfig and teamConfig.IsAdministrative and "ВНЕ ИГРОВОГО ЗАЧЁТА" or "СТАТИСТИКА","HVM.Scoreboard.Section",titleWidth))
    statsTitle:SetMouseInputEnabled(false)
    profile.StatsHeader=statsTitle
    if gameplay then
        local targetID=ply:UserID()
        local caption=ply:IsBot() and "Без истории" or "Подробнее"
        local function available()
            local public=HVM.PublicProfile
            return IsValid(ply) and ply:UserID()==targetID and public and public.IsTarget and public.IsTarget(ply)
        end
        local statsButton=HVM.UI.Button(canvas,caption,function()
            if available() and HVM.PublicProfile.Open then play_ui_sound("ScoreboardPlayerSelect");HVM.PublicProfile.Open(ply) end
        end)
        statsButton.HVMPublicStats=true
        statsButton.Paint=function(self,w,h)
            local enabled=self:IsEnabled()
            local tint=enabled and C.BlueText or C.MutedText
            draw.RoundedBox(6,0,0,w,h,opacity(tint,enabled and (self:IsHovered() and 84 or 55) or 15))
            local icon=enabled and w>=78
            if icon then draw_icon("profile_chart",6,(h-15)/2,15,tint) end
            local left=icon and 25 or 6
            local width,revision=math.max(1,w-left-6),ui.TextLayoutRevision
            if self.HVMFitWidth~=width or self.HVMFitRevision~=revision then
                self.HVMFitWidth,self.HVMFitRevision=width,revision
                self.HVMFitCaption=ui.FitText(caption,"HVM.Scoreboard.Meta",width)
            end
            draw.SimpleText(self.HVMFitCaption,"HVM.Scoreboard.Meta",(w+left-6)/2,h/2,tint,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        end
        statsButton.OnCursorEntered=function()if statsButton:IsEnabled() then play_ui_sound("ScoreboardPlayerHover") end end
        statsButton:SetTooltip(ply:IsBot() and "У ботов нет постоянной статистики" or "Посмотреть полную статистику игрока")
        statsButton:SetCursor("hand")
        statsButton:SetPos(profile:GetWide()-16-buttonWidth,y);statsButton:SetSize(buttonWidth,27)
        statsButton:SetEnabled(available()==true)
        statsButton.Think=function(self)
            local enabled=available()==true
            if self:IsEnabled()~=enabled then self:SetEnabled(enabled) end
        end
        profile.PublicStatsButton=statsButton
    end
    y = y + 37

    local statItems = {
        { key = "KillsValue", title = "УБИЙСТВА", icon="kills", value = ply:Frags() },
        { key = "DeathsValue", title = "СМЕРТИ", icon="deaths", value = ply:Deaths() },
        { key = "ScoreValue", title = "СЧЁТ", icon="score", value = ply.GetScore and ply:GetScore() or ply:Frags() },
        { key = "PingValue", title = "ПИНГ", icon="ping", value = tostring(ply:Ping()) .. " ms" }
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
            local drawBadge=w>=112
            if drawBadge then draw_icon(statData.icon,w-27,4,19,C.BlueText) end
            draw.SimpleText(ui.FitText(statData.title,"HVM.Scoreboard.Section",math.max(10,w-(drawBadge and 35 or 18))),
                "HVM.Scoreboard.Section",9,13,C.MutedText,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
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
        heading:SetPos(39,y)
        heading:SetSize(profile:GetWide()-55,24)
        heading:SetFont("HVM.Scoreboard.Section")
        heading:SetTextColor(C.MutedText)
        heading:SetText(ui.FitText("ДЕЙСТВИЯ АДМИНИСТРАТОРА","HVM.Scoreboard.Section",math.max(10,profile:GetWide()-55)))
        local shield=vgui.Create("DPanel",canvas)
        shield:SetPos(15,y+2);shield:SetSize(21,21);shield:SetMouseInputEnabled(false)
        shield.Paint=function(_,w,h) draw_icon("staff",0,0,math.min(w,h),C.BlueText) end
        y = y+30
        local targetID = ply:UserID()
        local height=tonumber(config.AdminButtonHeight) or 36
        local gap=tonumber(config.AdminButtonGap) or 6
        for i,action in ipairs(actions) do
            local button=HVM.UI.Button(canvas,action.Label,function()
                if not IsValid(ply) or ply:UserID()~=targetID or not can_target_action(action,ply) then return end
                play_ui_sound("ScoreboardPlayerSelect")
                open_admin_action(action,ply,targetID)
            end)
            button.HVMAdminAction=action.Command
            if action.Command=="freeze" or action.Command=="unfreeze" then
                button:SetTooltip(action.Label)
            end
            button.HVMOutlined=true
            button.HVMIcon=action.Icon or action.Command
            icon_button(button,action.Label,button.HVMIcon,action.Danger and C.RedText or C.BlueText,false)
            button:SetPos(16,y+(i-1)*(height+gap))
            button:SetSize(profile:GetWide()-32,height)
            button.Think=function(self)
                self:SetEnabled(IsValid(ply) and ply:UserID()==targetID and can_target_action(action,ply))
            end
        end
    end

    update_profile_values()
    restore_scroll(profile,position)
end

-- Rows have uniform height and a four-pixel DockMargin. Use the scroll
-- offset rather than relying on panel layout having run this frame.
local function sync_visible_portraits(section)
    if section.TeamConfig.ID~=HVM.Constants.Team.MONSTERS then return end
    local scroll=section.Scroll
    if not IsValid(scroll) then return end
    local height=section.Expanded and scroll:GetTall() or 0
    local pitch=math.max(1,(tonumber(HVM.Config.UI.Scoreboard.RowHeight) or 48)+4)
    local offset=get_scroll(scroll)
    local first=height>2 and math.max(1,math.floor(offset/pitch)) or 1
    local last=height>2 and math.min(#section.Rows,math.ceil((offset+height)/pitch)+1) or 0
    if section.HVMPortraitFirst==first and section.HVMPortraitLast==last
        and section.HVMPortraitSignature==section.Signature then return end
    section.HVMPortraitFirst,section.HVMPortraitLast,section.HVMPortraitSignature=first,last,section.Signature
    for i,row in ipairs(section.Rows) do
        if IsValid(row) and row.HVMUpdatePortrait then row:HVMUpdatePortrait(i>=first and i<=last) end
    end
end

local function layout_sections()
    -- Preserve the two-side layout. Administrative teams always come
    -- after gameplay teams (even for staff viewers); keep local gameplay
    -- side preference and independently scrollable sections.
    local sections = scoreboard.Sections or {}
    if #sections ~= 2 or not IsValid(scoreboard.HumansSection) or not IsValid(scoreboard.MonstersSection) then
        if not IsValid(scoreboard.Roster) or #sections == 0 then return end
        local w, h = scoreboard.Roster:GetSize()
        local localID = IsValid(LocalPlayer()) and LocalPlayer():Team() or -1
        if HVM.Teams.IsAdministrativeTeam(localID) or localID==TEAM_SPECTATOR then localID=-1 end
        table.sort(sections, function(a, b)
            local aAdmin,bAdmin=a.TeamConfig.IsAdministrative==true,b.TeamConfig.IsAdministrative==true
            if aAdmin~=bAdmin then return not aAdmin end
            local aSpec,bSpec=a.TeamConfig.IsSpectator==true,b.TeamConfig.IsSpectator==true
            if aSpec~=bSpec then return not aSpec end
            if (a.TeamConfig.ID == localID) ~= (b.TeamConfig.ID == localID) then
                return a.TeamConfig.ID == localID
            end
            return a.TeamConfig.ID < b.TeamConfig.ID
        end)
        local header = header_height()
        local content = math.max(0, h - #sections * header - (#sections - 1) * 8)
        -- Allocate only useful row height: one staff member should not take
        -- a third of a busy game roster. Retain preference for local team.
        local rowH=(tonumber(HVM.Config.UI.Scoreboard.RowHeight) or 56)+4
        local demand,allocated={},{}
        local remaining=content
        local share=math.Clamp(tonumber(HVM.Config.UI.Scoreboard.ActiveTeamSpaceShare) or .7,.55,.85)
        for _,section in ipairs(sections) do
            demand[section]=section.Expanded and section.PlayerCount*rowH+4 or 0
            if section.PlayerCount==0 then demand[section]=0 end
            allocated[section]=0
        end
        for _=1,#sections do
            local weightSum=0
            local weights={}
            for _,section in ipairs(sections) do
                if allocated[section]<demand[section] then
                    weights[section]=section.TeamConfig.ID==localID and share or (1-share)/math.max(1,#sections-1)
                    weightSum=weightSum+weights[section]
                end
            end
            if weightSum<=0 or remaining<=0.01 then break end
            local given=0
            for _,section in ipairs(sections) do
                if weights[section] then
                    local part=math.min(demand[section]-allocated[section],remaining*weights[section]/weightSum)
                    allocated[section]=allocated[section]+part;given=given+part
                end
            end
            remaining=math.max(0,remaining-given)
        end
        local y = 0
        for _, section in ipairs(sections) do
            local height = header+allocated[section]
            section:SetPos(0, y)
            section:SetSize(w, height)
            section.Scroll:SetPos(0, header)
            section.Scroll:SetSize(w, math.max(0, height - header))
            section.Scroll:SetVisible(height > header)
            sync_visible_portraits(section)
            y = y + height + 8
        end
        return
    end
    if not IsValid(scoreboard.Roster) or not IsValid(scoreboard.HumansSection)
        or not IsValid(scoreboard.MonstersSection) then return end

    local roster = scoreboard.Roster
    local w, h = roster:GetSize()
    local headerHeight = header_height()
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
            sync_visible_portraits(section)
        end
    end
end

local function refresh_roster()
    if not IsValid(scoreboard.Frame) or not IsValid(scoreboard.Roster) then return end
    local teams,grouped,signatures,total,admins=roster_snapshot()
    scoreboard.TotalPlayers=total
    scoreboard.TotalAdmins=admins
    local existing={}
    for _,section in ipairs(scoreboard.Sections or {}) do
        if IsValid(section) then existing[section.TeamConfig.ID]=section end
    end
    scoreboard.Rows,scoreboard.Sections={},{}
    scoreboard.HumansSection,scoreboard.MonstersSection=nil,nil
    local first
    for _,config in ipairs(teams) do
        local players=grouped[config.ID]
        first=first or players[1]
        local section=existing[config.ID]
        existing[config.ID]=nil
        if not IsValid(section) or section.TeamConfig~=config or section:GetParent()~=scoreboard.Roster then
            if IsValid(section) then section:Remove() end
            section=create_team_section(scoreboard.Roster,config.Key,config,players)
        end
        update_section(section,players,signatures)
        scoreboard.Sections[#scoreboard.Sections+1]=section
        for _,row in ipairs(section.Rows) do
            scoreboard.Rows[#scoreboard.Rows+1]=row
            update_row_state(row)
        end
        if config.ID==HVM.Constants.Team.HUMANS then scoreboard.HumansSection=section end
        if config.ID==HVM.Constants.Team.MONSTERS then scoreboard.MonstersSection=section end
    end
    for _,section in pairs(existing) do if IsValid(section) then section:Remove() end end
    if not signatures[scoreboard.SelectedPlayer] then
        local own=LocalPlayer()
        scoreboard.SelectedPlayer=signatures[own] and own or first
    end
    local target=scoreboard.SelectedPlayer
    local profile=scoreboard.Profile
    if IsValid(profile) then
        if profile.SelectedPlayer~=target or profile.Signature~=profile_signature(target,signatures[target]) then
            scoreboard.BuildProfile(target)
        else update_profile_values() end
    end
    layout_sections()
end

function scoreboard.Open()
    if IsValid(scoreboard.Frame) then return end
    if HVM.TeamPicker and HVM.TeamPicker.IsOpen then return end
    if ui.RefreshSoundConfig then ui.RefreshSoundConfig() end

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
    local headerCache={}
    local function fit_header(key,caption,font,width)
        local row=headerCache[key]
        local revision=ui.TextLayoutRevision
        if not row or row.caption~=caption or row.width~=width or row.revision~=revision then
            row={caption=caption,width=width,revision=revision,text=ui.FitText(caption,font,width)}
            headerCache[key]=row
        end
        return row.text
    end
    frame.Paint = function(_, w, h)
        draw.RoundedBox(14, 0, 0, w, h, HVM.UI.Theme.Border)
        draw.RoundedBox(12, 2, 2, w - 4, h - 4, C.Background)
        -- Thin, inset blue/red accents: no oversized stripe outside the frame.
        draw.RoundedBoxEx(2, 14, 8, (w - 28) * 0.5, 2, C.Blue, true, false, false, false)
        draw.RoundedBoxEx(2, 14 + (w - 28) * 0.5, 8, (w - 28) * 0.5, 2, C.Red, false, true, false, false)
        local badgeW=math.min(156,math.max(76,w*.23))
        local badgeX=w-badgeW-15
        local adminW=math.min(150,math.max(65,w*.23))
        local adminX=badgeX-adminW-7
        draw.SimpleText(fit_header("title",HVM.Config.General.Name or "Люди VS Монстры","HVM.Scoreboard.Title",math.max(10,adminX-29)),
            "HVM.Scoreboard.Title",18,30,C.Text,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        ui.AngularPanel(adminX,17,adminW,27,opacity(rankColors.staff,48))
        if ui.DrawAdminCrown then ui.DrawAdminCrown(adminX+7,20,21,rankColors.staff) end
        local admins="АДМИНЫ: "..tostring(scoreboard.TotalAdmins or 0)
        draw.SimpleText(fit_header("admins",admins,"HVM.UI.ScoreboardCount",math.max(10,adminW-34)),
            "HVM.UI.ScoreboardCount",adminX+30,30,rankColors.staff,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        ui.AngularPanel(badgeX,17,badgeW,27,opacity(C.Blue,60))
        draw_icon("players",badgeX+7,20,21,C.BlueText)
        local total="ИГРОКОВ: "..tostring(scoreboard.TotalPlayers or 0)
        draw.SimpleText(fit_header("players",total,"HVM.UI.ScoreboardCount",math.max(10,badgeW-34)),
            "HVM.UI.ScoreboardCount",badgeX+30,30,C.Text,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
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

    scoreboard.Sections={}
    scoreboard.BuildProfile(nil)
    refresh_roster()

    timer.Create("HVM.Scoreboard.Refresh", math.max(0.25, tonumber(config.RefreshInterval) or 0.5), 0, function()
        if not IsValid(scoreboard.Frame) then
            timer.Remove("HVM.Scoreboard.Refresh")
            return
        end

        refresh_roster()
    end)
end

function scoreboard.Close()
    timer.Remove("HVM.Scoreboard.Refresh")
    if HVM.PublicProfile and HVM.PublicProfile.Close then HVM.PublicProfile.Close() end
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
    scoreboard.TotalPlayers=0
    scoreboard.TotalAdmins=0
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
