-- HumanVsMonsters | Mandatory / reopenable team picker

if not CLIENT then return end

HVM = HVM or {}
HVM.TeamPicker = HVM.TeamPicker or {}

local NET_OPEN = "HVM.TeamPicker.Open"
local NET_UPDATE = "HVM.TeamPicker.Update"
local NET_CHOOSE = "HVM.TeamPicker.Choose"
local NET_REJECTED = "HVM.TeamPicker.Rejected"
local NET_CHOSEN = "HVM.TeamPicker.Chosen"
local NET_OPEN_REQUEST = "HVM.TeamPicker.OpenRequest"
local NET_CLOSE_REQUEST = "HVM.TeamPicker.CloseRequest"
local NET_CLOSED = "HVM.TeamPicker.Closed"

local picker = HVM.TeamPicker

local function play_ui_sound(key)
    local sounds = HVM.Config and HVM.Config.UI and HVM.Config.UI.Sounds
    local path = sounds and sounds[key]
    if isstring(path) and path ~= "" then
        surface.PlaySound(path)
    end
end
picker.IsOpen = false
picker.Frame = nil
picker.CameraMode = "orbit"
picker.CameraAnchor = Vector(0, 0, 160)
picker.CameraPosition = nil
picker.CameraLookAt = nil
picker.CameraOrbit = false
picker.CameraFOV = nil
picker.CanClose = false
picker.MonsterLimit = 1
picker.MonsterOccupied = 0
picker.CanJoinMonsters = true
picker.StatusText = ""

surface.CreateFont("HVM.TeamPicker.Title", {
    font = "Roboto",
    size = 34,
    weight = 800,
    antialias = true
})
surface.CreateFont("HVM.TeamPicker.Subtitle", {
    font = "Roboto",
    size = 18,
    weight = 500,
    antialias = true
})
surface.CreateFont("HVM.TeamPicker.CardTitle", {
    font = "Roboto",
    size = 31,
    weight = 800,
    antialias = true
})
surface.CreateFont("HVM.TeamPicker.Symbol", {
    font = "Arial",
    size = 78,
    weight = 600,
    antialias = true
})
surface.CreateFont("HVM.TeamPicker.Info", {
    font = "Roboto",
    size = 17,
    weight = 500,
    antialias = true
})
surface.CreateFont("HVM.TeamPicker.Status", {
    font = "Roboto",
    size = 16,
    weight = 500,
    antialias = true
})

local function get_team_config(teamKey)
    if not HVM.Config or not HVM.Config.Teams then return nil end
    return HVM.Config.Teams[teamKey]
end

local function get_monster_available()
    return math.max(0, picker.MonsterLimit - picker.MonsterOccupied)
end

local function send_close_request()
    if not picker.CanClose then return end
    net.Start(NET_CLOSE_REQUEST)
    net.SendToServer()
end

local function remove_frame()
    if IsValid(picker.Frame) then
        picker.Frame:Remove()
    end

    picker.Frame = nil
    picker.IsOpen = false
    gui.EnableScreenClicker(false)
    hook.Remove("CalcView", "HVM.TeamPicker.Camera")
    hook.Remove("HUDShouldDraw", "HVM.TeamPicker.HideGameplayHUD")
    hook.Remove("OnPauseMenuShow", "HVM.TeamPicker.BlockPauseMenu")
    hook.Remove("OnScreenSizeChanged", "HVM.TeamPicker.Resize")
end

local function request_team(teamID, teamKey)
    print("[HVM] Team picker click registered: " .. tostring(teamKey))
    net.Start(NET_CHOOSE)
    net.WriteUInt(teamID, 8)
    net.SendToServer()
end

local function draw_card_background(w, h, teamColor, hovered, disabled)
    local background = Color(17, 23, 33, 242)
    local accent = teamColor

    if hovered and not disabled then
        accent = Color(
            math.min(255, teamColor.r + 25),
            math.min(255, teamColor.g + 25),
            math.min(255, teamColor.b + 25),
            255
        )
    end

    -- Layered rounded rectangles create a clean outline. The top accent is
    -- deliberately thin and inset so it cannot clip outside the card.
    draw.RoundedBox(18, 0, 0, w, h, Color(accent.r, accent.g, accent.b, disabled and 85 or 185))
    draw.RoundedBox(16, 2, 2, w - 4, h - 4, background)
    draw.RoundedBox(2, 13, 7, w - 26, 2, Color(accent.r, accent.g, accent.b, disabled and 90 or 205))

    if hovered and not disabled then
        draw.RoundedBox(14, 3, 3, w - 6, h - 6, Color(accent.r, accent.g, accent.b, 12))
    end
end

local function draw_monster_slots(w, y)
    local limit = math.max(1, picker.MonsterLimit)
    local occupied = math.max(0, picker.MonsterOccupied)
    local displayCount = math.max(limit, occupied)
    local dotSize = 17
    local dotGap = 13
    local totalWidth = displayCount * dotSize + math.max(0, displayCount - 1) * dotGap
    local startX = (w - totalWidth) * 0.5

    for i = 1, displayCount do
        local isAvailable = i > occupied and i <= limit
        local x = startX + (i - 1) * (dotSize + dotGap)

        if isAvailable then
            draw.RoundedBox(12, x - 4, y - 4, dotSize + 8, dotSize + 8, Color(225, 105, 65, 42))
            draw.RoundedBox(9, x, y, dotSize, dotSize, Color(245, 133, 95, 255))
        else
            draw.RoundedBox(9, x, y, dotSize, dotSize, Color(83, 87, 96, 235))
        end
    end
end

local function layout_cards(frame, humanButton, monsterButton)
    if not IsValid(frame) or not IsValid(humanButton) or not IsValid(monsterButton) then return end

    local screenW, screenH = ScrW(), ScrH()
    local gap = math.Clamp(math.floor(screenW * 0.025), 20, 38)
    local cardW = math.min(500, math.floor((screenW - 80 - gap) * 0.5))
    local cardH = math.min(350, math.floor(screenH * 0.43))
    cardH = math.max(270, cardH)

    local totalW = cardW * 2 + gap
    local startX = math.floor((screenW - totalW) * 0.5)
    local cardY = math.floor(screenH * 0.39)

    humanButton:SetSize(cardW, cardH)
    humanButton:SetPos(startX, cardY)
    monsterButton:SetSize(cardW, cardH)
    monsterButton:SetPos(startX + cardW + gap, cardY)
end

local function update_frame_state()
    if not IsValid(picker.Frame) then return end

    local monsterButton = picker.Frame.HVMMonsterButton
    if IsValid(monsterButton) then
        monsterButton:SetEnabled(picker.CanJoinMonsters == true)
    end
end

local HIDDEN_HUD_ELEMENTS = {
    CHudHealth = true,
    CHudBattery = true,
    CHudAmmo = true,
    CHudSecondaryAmmo = true,
    CHudCrosshair = true,
    CHudWeaponSelection = true,
    CHudDamageIndicator = true,
    CHudSuitPower = true
}

local function create_frame()
    if IsValid(picker.Frame) then
        picker.IsOpen = true
        update_frame_state()
        gui.EnableScreenClicker(true)
        picker.Frame:MakePopup()
        return
    end

    -- Use a plain full-screen DPanel instead of DFrame. DFrame's title-bar
    -- client area can offset child hitboxes; the plain panel keeps the card
    -- positions and mouse hitboxes in the same coordinate space.
    local frame = vgui.Create("DPanel")
    frame:SetSize(ScrW(), ScrH())
    frame:SetPos(0, 0)
    frame:SetMouseInputEnabled(true)
    frame:SetKeyboardInputEnabled(true)
    frame:SetZPos(32760)
    frame:SetCursor("arrow")
    frame.Paint = function(_, w, h)
        draw.RoundedBox(0, 0, 0, w, h, Color(7, 10, 16, 222))

        local title = HVM.Config.UI.TeamPicker.Title or "ВЫБЕРИТЕ СТОРОНУ"
        local subtitle = HVM.Config.UI.TeamPicker.Subtitle or "Выберите команду, за которую хотите играть"
        draw.SimpleText(title, "HVM.TeamPicker.Title", w * 0.5, h * 0.185, Color(245, 247, 250), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        draw.SimpleText(subtitle, "HVM.TeamPicker.Subtitle", w * 0.5, h * 0.235, Color(175, 184, 197), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)

        local footer = picker.StatusText ~= "" and picker.StatusText
            or (picker.CanClose and "M / ESC — закрыть меню" or "Выбор команды обязателен для начала игры")
        draw.SimpleText(footer, "HVM.TeamPicker.Status", w * 0.5, h * 0.91, Color(184, 193, 205), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
    end

    frame.OnKeyCodePressed = function(_, key)
        -- When a VGUI panel has keyboard focus PlayerButtonDown is not fired,
        -- so handle M here as well as in the normal in-game key hook.
        if key == KEY_M then
            if picker.CanClose then send_close_request() end
            return true
        end

        if key == KEY_ESCAPE and picker.CanClose then
            send_close_request()
            return true
        end
        if key == KEY_ESCAPE then return true end
    end

    local humanConfig = get_team_config("Humans")
    local monsterConfig = get_team_config("Monsters")

    local humanButton = vgui.Create("DButton", frame)
    humanButton:SetText("")
    humanButton:SetCursor("hand")
    humanButton:SetMouseInputEnabled(true)
    humanButton:SetKeyboardInputEnabled(false)
    humanButton:SetZPos(10)
    humanButton.Paint = function(self, w, h)
        local teamColor = humanConfig and humanConfig.Color or Color(70, 145, 235)
        draw_card_background(w, h, teamColor, self:IsHovered(), false)
        draw.SimpleText(
            humanConfig and humanConfig.Name or "Люди",
            "HVM.TeamPicker.CardTitle", w * 0.5, h * 0.24,
            Color(235, 241, 250), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER
        )
        draw.SimpleText("∞", "HVM.TeamPicker.Symbol", w * 0.5, h * 0.53, teamColor, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        draw.SimpleText("БЕЗ ОГРАНИЧЕНИЯ МЕСТ", "HVM.TeamPicker.Info", w * 0.5, h * 0.79, Color(178, 190, 205), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        if self:IsHovered() then
            draw.RoundedBox(18, 0, 0, w, h, Color(70, 145, 235, 14))
        end
    end
    humanButton.OnCursorEntered = function()
        play_ui_sound("TeamPickerHover")
    end
    humanButton.DoClick = function()
        play_ui_sound("TeamPickerSelect")
        request_team(HVM.Constants.Team.HUMANS, "humans")
    end

    local monsterButton = vgui.Create("DButton", frame)
    monsterButton:SetText("")
    monsterButton:SetCursor("hand")
    monsterButton:SetMouseInputEnabled(true)
    monsterButton:SetKeyboardInputEnabled(false)
    monsterButton:SetZPos(10)
    monsterButton.Paint = function(self, w, h)
        local teamColor = monsterConfig and monsterConfig.Color or Color(225, 105, 65)
        local disabled = not picker.CanJoinMonsters
        draw_card_background(w, h, teamColor, self:IsHovered(), disabled)
        draw.SimpleText(
            monsterConfig and monsterConfig.Name or "Монстры",
            "HVM.TeamPicker.CardTitle", w * 0.5, h * 0.24,
            disabled and Color(145, 148, 155) or Color(245, 239, 236),
            TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER
        )
        draw_monster_slots(w, h * 0.49)

        local available = get_monster_available()
        local slotText = available > 0 and ("СВОБОДНО: " .. available .. " / " .. picker.MonsterLimit)
            or (picker.CanJoinMonsters and "ВАША КОМАНДА" or "НЕТ СВОБОДНЫХ МЕСТ")
        draw.SimpleText(
            slotText, "HVM.TeamPicker.Info", w * 0.5, h * 0.79,
            disabled and Color(135, 139, 148) or Color(235, 190, 176),
            TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER
        )
        if self:IsHovered() and not disabled then
            draw.RoundedBox(18, 0, 0, w, h, Color(225, 105, 65, 14))
        end
    end
    monsterButton.OnCursorEntered = function()
        play_ui_sound("TeamPickerHover")
    end
    monsterButton.DoClick = function()
        if not picker.CanJoinMonsters then return end
        play_ui_sound("TeamPickerSelect")
        request_team(HVM.Constants.Team.MONSTERS, "monsters")
    end

    frame.HVMHumanButton = humanButton
    frame.HVMMonsterButton = monsterButton

    picker.Frame = frame
    picker.IsOpen = true
    play_ui_sound("TeamPickerOpen")
    layout_cards(frame, humanButton, monsterButton)
    update_frame_state()

    frame:MakePopup()
    frame:SetMouseInputEnabled(true)
    frame:SetKeyboardInputEnabled(true)
    frame:MoveToFront()
    gui.EnableScreenClicker(true)

    hook.Add("OnPauseMenuShow", "HVM.TeamPicker.BlockPauseMenu", function()
        if picker.IsOpen then return false end
    end)

    hook.Add("OnScreenSizeChanged", "HVM.TeamPicker.Resize", function()
        if IsValid(picker.Frame) then
            picker.Frame:SetSize(ScrW(), ScrH())
            picker.Frame:SetPos(0, 0)
            layout_cards(picker.Frame, picker.Frame.HVMHumanButton, picker.Frame.HVMMonsterButton)
        end
    end)

    hook.Add("CalcView", "HVM.TeamPicker.Camera", function()
        if not picker.IsOpen then return end

        local cameraConfig = HVM.Config.UI.TeamPicker.Camera or {}
        local fov = picker.CameraFOV or tonumber(cameraConfig.FOV) or 75
        local origin
        local target

        if picker.CameraMode == "fixed" then
            origin = picker.CameraPosition
            target = picker.CameraLookAt
        elseif picker.CameraMode == "custom_orbit" then
            local offset = picker.CameraPosition - picker.CameraLookAt
            local orbit = CurTime() * (tonumber(cameraConfig.OrbitSpeed) or 0.035)
            local rotated = Vector(
                offset.x * math.cos(orbit) - offset.y * math.sin(orbit),
                offset.x * math.sin(orbit) + offset.y * math.cos(orbit),
                offset.z
            )
            target = picker.CameraLookAt
            origin = target + rotated
        else
            local radius = tonumber(cameraConfig.Radius) or 420
            local height = tonumber(cameraConfig.Height) or 190
            local lookAtHeight = tonumber(cameraConfig.LookAtHeight) or 48
            local speed = tonumber(cameraConfig.OrbitSpeed) or 0.035
            local orbit = CurTime() * speed
            local anchor = picker.CameraAnchor
            target = anchor + Vector(0, 0, lookAtHeight)
            origin = anchor + Vector(
                math.cos(orbit) * radius,
                math.sin(orbit) * radius,
                height + math.sin(orbit * 0.65) * 24
            )
        end

        -- Camera collision: trace a small hull from the focus point to the desired camera
        -- position. This keeps the view from passing through buildings and large props.
        local padding = math.max(2, tonumber(cameraConfig.CollisionPadding) or 8)
        local trace = util.TraceHull({
            start = target,
            endpos = origin,
            mins = Vector(-padding, -padding, -padding),
            maxs = Vector(padding, padding, padding),
            filter = LocalPlayer(),
            mask = MASK_SOLID
        })

        if trace.StartSolid then
            -- The look-at point can sit close to map geometry. Reverse the trace
            -- so the camera still stops at the near side of any obstruction.
            local reverseTrace = util.TraceHull({
                start = origin,
                endpos = target,
                mins = Vector(-padding, -padding, -padding),
                maxs = Vector(padding, padding, padding),
                filter = LocalPlayer(),
                mask = MASK_SOLID
            })
            if reverseTrace.Hit then
                origin = reverseTrace.HitPos + reverseTrace.HitNormal * (padding + 2)
            end
        elseif trace.Hit then
            origin = trace.HitPos + trace.HitNormal * (padding + 2)
        end

        return {
            origin = origin,
            angles = (target - origin):Angle(),
            fov = fov,
            drawviewer = false
        }
    end)

    hook.Add("HUDShouldDraw", "HVM.TeamPicker.HideGameplayHUD", function(elementName)
        if picker.IsOpen and HIDDEN_HUD_ELEMENTS[elementName] then
            return false
        end
    end)
end

local function apply_picker_state()
    update_frame_state()
end

local function close_from_local_toggle()
    if not picker.IsOpen then return false end
    if not picker.CanClose then return true end
    send_close_request()
    return true
end

-- Client console command. Also used by the M key.
concommand.Add("hvm_team", function()
    if picker.IsOpen then
        close_from_local_toggle()
        return
    end

    net.Start(NET_OPEN_REQUEST)
    net.SendToServer()
end)

hook.Add("PlayerButtonDown", "HVM.TeamPicker.OpenWithM", function(ply, button)
    if ply ~= LocalPlayer() or button ~= KEY_M then return end
    RunConsoleCommand("hvm_team")
    return true
end)

net.Receive(NET_OPEN, function()
    picker.CanClose = net.ReadBool()
    local hasCustomCamera = net.ReadBool()

    if hasCustomCamera then
        picker.CameraPosition = net.ReadVector()
        picker.CameraLookAt = net.ReadVector()
        picker.CameraOrbit = net.ReadBool()
        picker.CameraFOV = net.ReadFloat()
        picker.CameraMode = picker.CameraOrbit and "custom_orbit" or "fixed"
    else
        picker.CameraAnchor = net.ReadVector()
        picker.CameraPosition = nil
        picker.CameraLookAt = nil
        picker.CameraFOV = nil
        picker.CameraMode = "orbit"
    end

    picker.MonsterLimit = net.ReadUInt(8)
    picker.MonsterOccupied = net.ReadUInt(8)
    picker.CanJoinMonsters = net.ReadBool()
    picker.StatusText = ""
    create_frame()
end)

net.Receive(NET_UPDATE, function()
    picker.MonsterLimit = net.ReadUInt(8)
    picker.MonsterOccupied = net.ReadUInt(8)
    picker.CanJoinMonsters = net.ReadBool()
    apply_picker_state()
end)

net.Receive(NET_REJECTED, function()
    picker.StatusText = net.ReadString()
    picker.MonsterLimit = net.ReadUInt(8)
    picker.MonsterOccupied = net.ReadUInt(8)
    picker.CanJoinMonsters = net.ReadBool()
    apply_picker_state()
end)

net.Receive(NET_CHOSEN, function()
    picker.StatusText = ""
    picker.CanClose = false
    remove_frame()
end)

net.Receive(NET_CLOSED, function()
    picker.StatusText = ""
    picker.CanClose = false
    remove_frame()
end)
