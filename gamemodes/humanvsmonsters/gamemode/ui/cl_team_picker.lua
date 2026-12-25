if not CLIENT then return end
HVM.TeamPicker = HVM.TeamPicker or {}
local picker = HVM.TeamPicker
local messages, theme = HVM.Teams.Messages, HVM.UI.Theme
-- Close old panels when this file is refreshed.
if IsValid(picker.Frame) then picker.Frame:Remove() end
picker.Frame, picker.IsOpen, picker.StatusText = nil, false, ""

local label = HVM.UI.Label
-- Stock VGUI downward alpha gradient (also used by DColorCube). One
-- bilinearly filtered quad replaces the visibly stepped rows of rectangles.
local cardShade = Material("vgui/gradient-d","smooth noclamp")
local function shade_side_card(w,h)
    if cardShade and not cardShade:IsError() then
        local y=1+(h-2)*0.46
        surface.SetMaterial(cardShade)
        surface.SetDrawColor(19,32,45,220)
        surface.DrawTexturedRect(1,y,w-2,h-1-y)
    else
        -- Missing stock resource: a single uniform tint, never striped.
        surface.SetDrawColor(13,23,33,125)
        surface.DrawRect(1,1,w-2,h-2)
    end
end
local function play_sound(key)
    -- Avoid holding a stale shared helper across client AutoRefresh.
    if HVM.UI.PlaySound then HVM.UI.PlaySound(key) end
end
local function hover_sound(button)
    local enter=button.OnCursorEntered
    button.OnCursorEntered=function(self)
        if enter then enter(self) end
        if IsValid(self) and self:IsEnabled()~=false then play_sound("TeamPickerHover") end
    end
    return button
end
local function sounded_button(button)
    hover_sound(button)
    local click=button.DoClick
    button.DoClick=function(self,...)
        if not IsValid(self) or self:IsEnabled()==false then return end
        play_sound("TeamPickerSelect")
        if click then return click(self,...) end
    end
    return button
end
local function action(parent,text,callback,accent)
    return sounded_button(HVM.UI.Button(parent,text,callback,accent))
end

local function dismiss_confirmation()
    local open = IsValid(picker.Confirmation)
    if open then picker.Confirmation:Remove() end
    picker.Confirmation = nil
    return open
end

local function remove_frame()
    dismiss_confirmation()
    if IsValid(picker.Frame) then picker.Frame:Remove() end
    picker.Frame, picker.IsOpen = nil, false
    gui.EnableScreenClicker(false)
    for event, id in pairs({
        CalcView = "HVM.TeamPicker.Camera", HUDShouldDraw = "HVM.TeamPicker.HideGameplayHUD",
        OnPauseMenuShow = "HVM.TeamPicker.BlockPauseMenu", OnScreenSizeChanged = "HVM.TeamPicker.Resize"
    }) do hook.Remove(event, id) end
end

local function close_request()
    if dismiss_confirmation() then return end
    if not picker.CanClose then return end
    net.Start(messages.CLOSE_REQUEST)
    net.SendToServer()
end

local function attach_camera()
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


end

-- Art is optional: workshop-free installations retain stock model portraits.
local artwork = HVM.UI.Artwork
local function class_available(class)
    if HVM.Classes.IsAvailable then return HVM.Classes.IsAvailable(class) end
    return not class.Locked
end
local function art_key(side, class)
    if class and class.Art then return class.Art:gsub("^hvm/art/", ""):gsub("%.png$", "") end
    if class and (class.ID == "builder" or class.ID == "fighter" or class.ID == "medic") then return class.ID end
    return side.ID == HVM.Constants.Team.MONSTERS and "faction_monsters" or "faction_humans"
end
local function image(material, x, y, w, h, brightness, zoom)
    if not material then return end
    surface.SetMaterial(material)
    surface.SetDrawColor(brightness, brightness, brightness, 255)
    surface.DrawTexturedRectUV(x, y, w, h, HVM.UI.ArtUV(w,h,material:Width(),material:Height(),zoom))
end
local function portrait(parent, side, class, material, interactive)
    if material and not class then return end
    local model = (class and HVM.Classes.PreviewModel and HVM.Classes.PreviewModel(class))
        or (class and class.Model) or side.Model
    if not isstring(model) or model == "" then return end
    -- Request the client model without rejecting a not-yet-loaded resource.
    local panel = vgui.Create("DModelPanel", parent)
    panel:SetModel(model)
    panel:SetMouseInputEnabled(interactive == true)
    panel:SetKeyboardInputEnabled(false)
    panel:SetFOV(40)
    panel:SetCamPos(Vector(90, 12, 56))
    panel:SetLookAt(Vector(0, 0, 42))
    local function fit_model()
        local entity = panel:GetEntity()
        if IsValid(entity) then
            local actual = entity:GetModel()
            if not isstring(actual) or actual:lower()~=model:lower() then return false end
            local minimum, maximum = entity:GetRenderBounds()
            local center = (minimum + maximum) * 0.5
            local extent = math.max(maximum.x-minimum.x, maximum.y-minimum.y, maximum.z-minimum.z)
            if extent<1 then return false end
            extent=math.max(extent,32)
            panel:SetLookAt(center)
            panel:SetCamPos(center + Vector(extent*1.65, extent*0.25, extent*0.1))
            return true
        end
    end
    panel.HVMModelPending = not fit_model()
    panel.HVMNextModelTry, panel.HVMModelTries = RealTime()+0.5, 0
    panel.PaintOver = function(self,w,h)
        if self.HVMModelPending then
            draw.SimpleText(self.HVMModelTries>=8 and "Модель недоступна на клиенте" or "Загрузка модели…",
                "HVM.UI.Small",w/2,h/2,theme.Muted,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        end
    end
    panel:SetAmbientLight(Color(150, 165, 185))
    panel:SetDirectionalLight(BOX_FRONT, side.Color)
    HVM.UI.ModelPose(panel,class,12)
    if interactive then
        panel.OnMousePressed = function(self, button)
            if button ~= MOUSE_LEFT then return end
            self.HVMDragX = gui.MouseX()
            self:MouseCapture(true)
        end
        panel.OnMouseReleased = function(self)
            self.HVMDragX = nil
            self:MouseCapture(false)
        end
    end
    panel.Think = function(self)
        if self.HVMModelPending then
            if fit_model() then self.HVMModelPending=false
            elseif RealTime()>=self.HVMNextModelTry and self.HVMModelTries<8 then
                self.HVMModelTries=self.HVMModelTries+1
                self.HVMNextModelTry=RealTime()+0.75
                self:SetModel(model)
            end
        end
        if self.HVMDragX then
            local x = gui.MouseX()
            self.HVMYaw = (self.HVMYaw + (x-self.HVMDragX)*0.45) % 360
            self.HVMDragX = x
        end
    end
    return panel
end
local function create_frame()
    remove_frame()
    picker.IsOpen, picker.Stage = true, "sides"
    picker.SelectedTeam, picker.SelectedClass, picker.SelectedAbilities, picker.AbilityClass = nil, nil, {}, nil
    local frame = vgui.Create("DFrame")
    picker.Frame = frame
    frame:SetSize(ScrW(), ScrH())
    frame:SetPos(0, 0)
    frame:SetTitle("")
    frame:ShowCloseButton(false)
    frame:SetDraggable(false)
    local introConfig = HVM.Config.UI.TeamPicker.Intro or {}
    local introStarted = not picker.HasSeenIntro and not picker.CanClose and introConfig.Enabled ~= false and RealTime() or nil
    picker.HasSeenIntro = true
    local headingProgress, contentProgress = introStarted and 0 or 1, introStarted and 0 or 1
    picker.IntroUntil = introStarted and introStarted+(introConfig.CardsDelay or 0.48)+(introConfig.CardsDuration or 0.40) or 0
    frame.Paint = function(_, w, h)
        surface.SetDrawColor(11, 18, 27, 218)
        surface.DrawRect(0, 0, w, h)
        HVM.UI.DrawBrand(w/2,Lerp(headingProgress,h/2-34,23),"HVM.UI.IntroBrand",HVM.UI.BrandScale(headingProgress))
        local title = picker.Stage == "sides" and "НА ЧЬЕЙ ТЫ СТОРОНЕ?" or (picker.Stage == "classes" and "НАЙДИ СВОЮ РОЛЬ" or "ТВОЯ РОЛЬ В КОМАНДЕ")
        draw.SimpleText(title,"HVM.UI.Title",w/2,Lerp(headingProgress,h/2+12,64),theme.Text,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        if contentProgress>0 then
            local color=HVM.UI.Accent(picker.SelectedTeam)
            HVM.UI.DrawPickerSteps(picker.Stage,w/2,98,math.max(160,w-320),contentProgress,color)
        end
    end
    local content = vgui.Create("DPanel", frame)
    content:SetSize(ScrW(), ScrH())
    content.Paint = nil
    content:SetAlpha(255*contentProgress)
    frame.Think = function()
        if not introStarted then return end
        local elapsed=RealTime()-introStarted
        headingProgress=HVM.UI.EntranceProgress(elapsed,introConfig.Hold or 0.20,introConfig.MoveDuration or 0.65)
        contentProgress=HVM.UI.EntranceProgress(elapsed,introConfig.CardsDelay or 0.48,introConfig.CardsDuration or 0.40)
        content:SetAlpha(255*contentProgress)
        if headingProgress>=1 and contentProgress>=1 then introStarted=nil end
    end
    content.HVMIntroContent = true
    local show_classes, show_detail
    local currentSide
    local cursor = 1
    local move_class
    local carouselLayer
    local function unavailable(side)
        return side.Joinable == false or (side.ID == HVM.Constants.Team.MONSTERS and not picker.CanJoinMonsters)
    end
    local function area()
        return math.min(1120, ScrW()-40), math.max(210, math.min(680,ScrH()-176))
    end
    local function navigation(backAction)
        local width = math.min(1120,ScrW()-40)
        local left = (ScrW()-width)/2
        if backAction then
            local back = action(content, "←  НАЗАД", backAction)
            back:SetPos(left, 74)
            back:SetSize(126, 38)
            back:SetZPos(20)
            back.HVMBack = true
        end
        if picker.CanClose then
            local close = action(content, "ЗАКРЫТЬ  ×", close_request)
            close:SetSize(126, 38)
            close:SetPos(left+width-126, 74)
            close:SetZPos(20)
        end
    end
    local status = vgui.Create("DLabel", frame)
    status:SetFont("HVM.UI.Small")
    status:SetTextColor(theme.Danger)
    status:SetWrap(true)
    status:SetContentAlignment(5)
    status:SetPos(20, ScrH()-44)
    status:SetSize(ScrW()-40, 36)
    status:SetZPos(100)
    status.Think = function(self) self:SetText(picker.StatusText or "") end

    show_detail = function(side, class)
        local accent = HVM.UI.Accent(side.ID)
        local previousClass = picker.AbilityClass
        picker.Stage, picker.SelectedClass, picker.AbilityClass = "details", class.ID, class.ID
        if previousClass ~= class.ID then picker.SelectedAbilities = {} end
        for i = 1, 3 do
            local ability = class.Abilities and class.Abilities[i]
            if ability and not picker.SelectedAbilities[i] then
                for _, option in ipairs(ability.Options or {}) do
                    if not ability.Locked and not option.Locked then
                        picker.SelectedAbilities[i] = option.ID
                        break
                    end
                end
            end
        end
        picker.StatusText = ""
        content:Clear()
        navigation(function() show_classes(side) end)
        local w, h = area()
        local shell = vgui.Create("DPanel", content)
        shell:SetPos((ScrW()-w)/2, 124)
        shell:SetSize(w, h)
        shell.Paint = function(_, sw, sh) draw.RoundedBox(8,0,0,sw,sh,theme.Background) end
        local visualW = math.floor(w * 0.39)
        local material = artwork(art_key(side, class))
        local art = vgui.Create("DPanel", shell)
        art:SetSize(visualW, h)
        art.Paint = function(_, aw, ah)
            HVM.UI.RoundedImage(8,0,0,aw,ah,function()
                image(material,0,0,aw,ah,105)
                surface.SetDrawColor(12,21,30,110)
                surface.DrawRect(0,0,aw,ah)
            end)
        end
        local modelMaterial = material
        if class.EntityClass or side.ID == HVM.Constants.Team.MONSTERS then modelMaterial = nil end
        local model = portrait(art, side, class, modelMaterial, true)
        if IsValid(model) then model:SetSize(visualW, h*0.78) end
        art.PaintOver = function(_, aw, ah)
            draw.SimpleText("ЛКМ + движение мыши · вращать", "HVM.UI.Small", aw/2, ah-80, theme.Muted, TEXT_ALIGN_CENTER)
            surface.SetDrawColor(accent.r,accent.g,accent.b,90)
            surface.DrawRect(24,ah-52,aw-48,1)
            draw.SimpleText(side.Name:upper(), "HVM.UI.Small", aw/2, ah-32, accent, TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        end
        local right = vgui.Create("DPanel", shell)
        right:SetPos(visualW+18, 12)
        right:SetSize(w-visualW-36, h-24)
        right.Paint = nil
        local footer = vgui.Create("DPanel", right)
        footer:Dock(BOTTOM)
        footer:SetTall(94)
        footer.Paint = nil
        local back = action(footer,"←  К КЛАССАМ",function() show_classes(side) end)
        back:Dock(BOTTOM)
        back:SetTall(36)
        back.HVMBack = true
        local function submit()
            if unavailable(side) or not class_available(class) or picker.SelectedClass ~= class.ID then return end
            if not picker.IsOpen or not IsValid(frame) then return end
            net.Start(messages.CHOOSE)
            net.WriteUInt(side.ID, 8)
            net.WriteString(class.ID)
            net.WriteUInt(3, 3)
            for i = 1, 3 do net.WriteString(picker.SelectedAbilities[i] or "") end
            net.SendToServer()
        end
        local deploy = action(footer, "ВСТУПИТЬ В ИГРУ  →", function()
            if IsValid(picker.Confirmation) then return end
            local ply = LocalPlayer()
            local changed = picker.CanClose and (ply:Team() ~= side.ID or ply:GetNW2String("HVM.Class","") ~= class.ID)
            if picker.CanClose and not changed then
                for i,ability in ipairs(class.Abilities or {}) do
                    local choice = picker.SelectedAbilities[i] or ability.ID
                    if ply:GetNW2String("HVM.Ability."..i,ability.ID) ~= choice then changed=true break end
                end
            end
            if changed then
                local warning="Вы уверены, что хотите поменять набор и класс?"
                if ply:Team()==HVM.Constants.Team.HUMANS and side.ID==HVM.Constants.Team.MONSTERS then
                    warning="Перейти за монстров? Целые постройки исчезнут, повреждённые останутся до разрушения."
                end
                picker.Confirmation = HVM.UI.Confirm(frame,warning,submit,accent,sounded_button)
            else submit() end
        end, true)
        deploy.HVMDeploy = true
        deploy.HVMAccent = accent
        deploy:Dock(BOTTOM)
        deploy:SetTall(46)
        deploy:DockMargin(0, 0, 0, 8)
        deploy.Think = function(self) self:SetEnabled(not unavailable(side) and class_available(class)) end
        local scroll = vgui.Create("DScrollPanel", right)
        scroll:Dock(FILL)
        HVM.UI.FlowLabel(scroll, class.Name, "ClassHeading", theme.Text)
        HVM.UI.FlowLabel(scroll, class.Description or "", "ClassBody", theme.Muted, 18)
        label(scroll, "СПОСОБНОСТИ", "Small", accent, 24)
        local hints = HVM.Classes.ActionHints(class)
        local slots = vgui.Create("DPanel", scroll)
        slots:Dock(TOP)
        slots:SetTall(#hints*50)
        slots.Paint = nil
        local options = vgui.Create("DPanel", scroll)
        options:Dock(TOP)
        options.HVMAbilityDescription = true
        options.Paint = function(_,ow)
            surface.SetDrawColor(accent.r,accent.g,accent.b,90)
            surface.DrawRect(0,0,ow,1)
        end
        options:SetTall(0)
        local slotButtons = {}
        local function open_options(ability, slot)
            options:Clear()
            local choices = hints[slot] and hints[slot].Slot and ability and ability.Options or {}
            picker.OpenAbilitySlot = slot
            options:DockMargin(0,12,0,12)
            options:DockPadding(0,12,0,0)
            local heading = vgui.Create("DPanel",options)
            heading:Dock(TOP)
            heading:SetTall(42)
            heading.Paint = function(_,ow)
                HVM.UI.DrawAbilityIcon(ability and (ability.Locked and "locked" or ability.ID) or "locked",
                    0,3,30,accent)
                draw.SimpleText(HVM.UI.FitText(ability and ability.Name or "Слот недоступен",
                    "HVM.UI.Heading",ow-44),"HVM.UI.Heading",44,5,theme.Text)
            end
            local textWidth = math.max(64,right:GetWide()-24)
            local description = ability and ability.Description or "Этот слот ещё не реализован."
            local _, descriptionHeight = HVM.UI.WrapText(description or "","HVM.UI.Body",textWidth)
            descriptionHeight = math.max(28,descriptionHeight+12)
            label(options,description or "","Body",theme.Muted,descriptionHeight)
            local panelHeight = 12+42+descriptionHeight
            if #choices <= 1 then
                local only = choices[1]
                local locked = not ability or ability.Locked or (only and only.Locked)
                local extraDescription = only and only.Description and only.Description~=(ability and ability.Description)
                if extraDescription then
                    local _, extraHeight = HVM.UI.WrapText(only.Description,"HVM.UI.Body",textWidth)
                    extraHeight=extraHeight+12
                    label(options,only.Description,"Body",theme.Muted,extraHeight)
                    panelHeight=panelHeight+extraHeight
                end
                local statusText = locked and "Способность пока недоступна."
                    or (hints[slot] and not hints[slot].Slot and "Управление задаётся аддоном NPC.")
                    or "Варианты замены для этого слота не настроены."
                local _, statusHeight = HVM.UI.WrapText(statusText,"HVM.UI.Small",textWidth)
                label(options,statusText,"Small",locked and theme.Muted or accent,statusHeight+12)
                options:SetTall(panelHeight+statusHeight+12)
                return
            end
            label(options,"ВАРИАНТЫ ПРИЁМА","Small",accent,28)
            options:SetTall(panelHeight+28+#choices*68)
            for _, option in ipairs(choices) do
                local locked = ability.Locked or option.Locked
                local row = action(options, "", function()
                    if locked then return end
                    picker.SelectedAbilities[hints[slot].Slot] = option.ID
                    slotButtons[slot].HVMChoice = option.Name
                end)
                row.HVMAbilityOption = option.ID
                row:Dock(TOP)
                row:SetTall(62)
                row:DockMargin(0,0,0,6)
                row:SetEnabled(not locked)
                row.Paint = function(self, rw, rh)
                    local selected = picker.SelectedAbilities[hints[slot].Slot] == option.ID
                    HVM.UI.AngularPanel(0,0,rw,rh,self:IsHovered() and theme.Raised or theme.Surface)
                    HVM.UI.DrawAbilityIcon(locked and "locked" or option.ID,12,16,28,locked and theme.Muted or accent)
                    draw.SimpleText(HVM.UI.FitText(option.Name,"HVM.UI.Body",rw-170), "HVM.UI.Body", 52, 9, locked and theme.Muted or theme.Text)
                    draw.SimpleText(locked and "ЗАКРЫТО" or (selected and "ВЫБРАНО" or "ВЫБРАТЬ"),"HVM.UI.Small",
                        rw-12,16,selected and accent or theme.Muted,TEXT_ALIGN_RIGHT)
                end
                local detail = vgui.Create("DLabel", row)
                detail:SetPos(52,30)
                detail:SetSize(right:GetWide()-80,28)
                detail:SetFont("HVM.UI.Small")
                detail:SetTextColor(theme.Muted)
                detail:SetWrap(true)
                detail:SetMouseInputEnabled(false)
                detail:SetText(locked and "Недоступно · " .. (option.Description or "в разработке") or (option.Description or ""))
            end
        end
        for i, hint in ipairs(hints) do
            local ability, choice = hint.Ability, hint.Slot and picker.SelectedAbilities[hint.Slot]
            local slot = action(slots, "", function() open_options(ability,i) end)
            slotButtons[i] = slot
            slot.HVMAbilitySlot = i
            for _, option in ipairs(ability and ability.Options or {}) do
                if option.ID == choice then slot.HVMChoice = option.Name end
            end
            slot:Dock(TOP)
            slot:SetTall(46)
            slot:DockMargin(0,0,0,4)
            slot.Paint = function(self, sw, sh)
                HVM.UI.AngularPanel(0,0,sw,sh,(self:IsHovered() or picker.OpenAbilitySlot==i) and theme.Raised or theme.Surface)
                if picker.OpenAbilitySlot==i then
                    surface.SetDrawColor(accent)
                    surface.DrawRect(0,5,2,sh-10)
                end
                local keyLabel = ability and not ability.Locked and (ability.Key or tostring(i)) or "—"
                surface.SetFont("HVM.UI.Small")
                local keyWidth = math.max(58,surface.GetTextSize(keyLabel)+18)
                draw.RoundedBox(4,8,7,keyWidth,sh-14,theme.Background)
                draw.SimpleText(keyLabel,"HVM.UI.Small",8+keyWidth/2,sh/2,accent,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
                local textX = keyWidth+20
                draw.SimpleText(HVM.UI.FitText(self.HVMChoice or (ability and ability.Name or "Слот недоступен"),"HVM.UI.Small",math.max(8,sw-textX-48)), "HVM.UI.Small", textX, 9, theme.Text)
                local multiple = hint.Slot and #(ability.Options or {})>1
                draw.SimpleText(ability and not ability.Locked and (multiple and "ВЫБРАТЬ ПРИЁМ  ›" or "ПОДРОБНЕЕ  ›") or "В РАЗРАБОТКЕ", "HVM.UI.Small", textX, 27, theme.Muted)
                if ability and sw >= 320 then
                    HVM.UI.DrawAbilityIcon(ability.Locked and "locked" or (hint.Slot and picker.SelectedAbilities[hint.Slot]) or ability.ID,
                        sw-40, sh/2-14, 28, ability.Locked and theme.Muted or accent)
                end
            end
        end
        local initialSlot = math.max(1,math.min(#hints,picker.OpenAbilitySlot or 1))
        if hints[initialSlot] then open_options(hints[initialSlot].Ability,initialSlot) end
    end
    show_classes = function(side)
        move_class = nil
        local accent = HVM.UI.Accent(side.ID)
        if unavailable(side) then picker.ShowSides() return end
        local entering = currentSide ~= side
        currentSide = side
        picker.Stage, picker.SelectedTeam, picker.SelectedClass = "classes", side.ID, nil
        picker.StatusText, picker.SlideUntil = "", 0
        content:Clear()
        navigation(picker.ShowSides)
        carouselLayer = vgui.Create("DPanel",content)
        carouselLayer:SetSize(ScrW(),ScrH())
        carouselLayer:SetZPos(0)
        carouselLayer.Paint = nil
        local layer=carouselLayer
        local classes = HVM.Classes.List(side.ID)
        if #classes == 0 then
            local empty = label(content,"Для этой стороны пока нет доступных классов.","Heading",theme.Muted,100)
            empty.HVMEmptyState = true
            empty:Dock(NODOCK)
            empty:SetContentAlignment(5)
            empty:SetSize(ScrW()-80,100)
            empty:SetPos(40,math.max(140,(ScrH()-100)/2))
            return
        end
        cursor = entering and math.ceil(#classes/2) or math.max(1,math.min(cursor,#classes))
        local w,h = area()
        local ratio,gap = 0.62,24
        local centerW = #classes==1 and math.min(420,w*0.8) or math.min(350,(w-120-2*gap)/(1+2*ratio))
        local centerH = math.min(490,h-58)
        local cards, left, right = {}
        local carouselConfig = HVM.Config.UI.TeamPicker.Carousel or {}
        local duration = math.max(0.01,carouselConfig.Duration or 0.30)
        local spacing = centerW/2+centerW*ratio/2+gap
        local function target(index)
            local offset = index-cursor
            local central = offset==0
            local cw = centerW*(central and 1 or ratio)
            local ch = centerH*(central and 1 or 0.66)
            if not central then
                local _, titleH = HVM.UI.WrapText(classes[index].Name,HVM.UI.CardTitleFont(0),cw-28)
                -- Narrow windows need extra room for a multi-line side title.
                ch=math.max(ch,math.min(centerH,titleH+72))
            end
            return {x=ScrW()/2-cw/2+offset*spacing,
                y=124+(centerH-ch)/2,w=cw,h=ch,open=central and 1 or 0}
        end
        local function refresh_navigation()
            if IsValid(left) then left:SetVisible(cursor>1) end
            if IsValid(right) then right:SetVisible(cursor<#classes) end
        end
        local function move(amount)
            if picker.Stage~="classes" or not IsValid(layer) then return end
            if (picker.SlideUntil or 0)>RealTime() then return end
            local nextCursor = cursor+amount
            if nextCursor<1 or nextCursor>#classes then return end
            cursor = nextCursor
            picker.SlideUntil = RealTime()+duration
            for index,card in ipairs(cards) do
                card.HVMFrom = card.HVMLayout or card.HVMTarget
                card.HVMTarget = target(index)
                card.HVMStarted = RealTime()
                card:SetVisible(math.abs(index-cursor)<=2)
                card:SetZPos(index==cursor and 5 or 1)
                -- Outgoing invisible/faded cards must not intercept clicks.
                local clickable=math.abs(index-cursor)<=1
                card:SetMouseInputEnabled(clickable)
                card.HVMHitbox:SetMouseInputEnabled(clickable)
            end
            refresh_navigation()
            return true
        end
        move_class = move
        for index,class in ipairs(classes) do
            local card = vgui.Create("DButton",carouselLayer)
            cards[index] = card
            card.HVMClassID = class.ID
            card:SetText("")
            -- DButton inherits DLabel's double-click handler: its default
            -- DoDoubleClick is empty, swallowing a rapid second selection.
            card:SetDoubleClickingEnabled(false)
            card:SetZPos(index==cursor and 5 or 1)
            card:SetMouseInputEnabled(math.abs(index-cursor)<=1)
            card.HVMLayout, card.HVMTarget = target(index), target(index)
            local material = artwork(art_key(side,class))
            local model = portrait(card,side,class,material)
            local name = label(card,class.Name,"Body",theme.Text,32)
            name:Dock(NODOCK)
            name:SetWrap(false)
            name:SetContentAlignment(7)
            name.HVMClassTitle = true
            -- This viewport owns the description and CTA. Moving its child upward
            -- clips the old description beneath the image, without a ghost layer.
            local reveal = vgui.Create("DPanel",card)
            reveal.Paint = nil
            reveal:SetMouseInputEnabled(false)
            local body = vgui.Create("DPanel",reveal)
            body.Paint = nil
            body:SetMouseInputEnabled(false)
            local blurb = label(body,class.Description or "","CardSummary",theme.Muted,64)
            blurb:Dock(NODOCK)
            blurb:SetWrap(false)
            blurb:SetContentAlignment(7)
            local cta = label(body,class_available(class) and "О КЛАССЕ  →" or "НЕДОСТУПНО  ×","Small",accent,24)
            cta:Dock(NODOCK)
            -- One transparent hit surface covers portrait, description and CTA.
            -- It avoids child panels ambiguously taking the parent's mouse input.
            local hitbox=vgui.Create("DButton",card)
            card.HVMHitbox=hitbox
            hitbox.HVMClassHitbox=class.ID
            hitbox:SetText("")
            hitbox.Paint=function() end
            hitbox:SetDoubleClickingEnabled(false)
            hitbox:SetKeyboardInputEnabled(false)
            hitbox:SetMouseInputEnabled(math.abs(index-cursor)<=1)
            hitbox:SetZPos(30)
            hover_sound(hitbox)
            hover_sound(card)
            hitbox.DoClick=function() if IsValid(card) then card:DoClick() end end
            card.Paint = function(self,aw,ah)
                local border = self.HVMLayout.open>0.5 and accent or theme.Border
                draw.RoundedBox(10,0,0,aw,ah,Color(border.r,border.g,border.b,65))
                draw.RoundedBox(9,1,1,aw-2,ah-2,Color(theme.Surface.r,theme.Surface.g,theme.Surface.b,115))
                HVM.UI.RoundedImage(9,1,1,aw-2,self.HVMArtHeight-1,function()
                    image(material,1,1,aw-2,self.HVMArtHeight-1,85+30*self.HVMLayout.open)
                end)
            end
            card.Think = function(self)
                -- A settled card does not need repeated geometry/Z-order
                -- invalidation while the VGUI button is pressed or hovered.
                if self.HVMGeometryReady and not self.HVMStarted then return end
                local t = self.HVMStarted and math.min(1,(RealTime()-self.HVMStarted)/duration) or 1
                t=HVM.UI.Ease(t)
                local a,b = self.HVMFrom or self.HVMTarget,self.HVMTarget
                local layout = {}
                for _,key in ipairs({"x","y","w","h","open"}) do layout[key]=Lerp(t,a[key],b[key]) end
                self.HVMLayout = layout
                self:SetPos(layout.x,layout.y)
                self:SetSize(layout.w,layout.h)
                hitbox:SetPos(0,0)
                hitbox:SetSize(layout.w,layout.h)
                local distance=(layout.x+layout.w/2-ScrW()/2)/spacing
                self.HVMEdgeAlpha=HVM.UI.CarouselAlpha(distance,carouselConfig.FadeStart or 1.02,carouselConfig.FadeEnd or 1.90)
                self:SetAlpha(self.HVMEdgeAlpha)
                if t>=1 then self:SetVisible(math.abs(index-cursor)<=1) end
                local font = HVM.UI.CardTitleFont(layout.open)
                local titleWidth = math.floor(layout.w-28)
                if self.HVMTitleFont~=font or self.HVMTitleWidth~=titleWidth then
                    local text, height = HVM.UI.WrapText(class.Name,font,titleWidth)
                    self.HVMTitleFont,self.HVMTitleWidth,self.HVMTitleHeight = font,titleWidth,height
                    name:SetFont(font)
                    name:SetText(text)
                end
                local full = math.max(60,math.min(100,centerH*0.23))
                local visible = full*layout.open
                local titleH = self.HVMTitleHeight
                local artH = math.max(40,layout.h-titleH-32-visible)
                self.HVMArtHeight = artH
                if IsValid(model) then
                    -- DModelPanel's 3D blend uses its own alpha, not its parent's.
                    model:SetAlpha(self.HVMEdgeAlpha)
                    model:SetPos(10,8)
                    model:SetSize(layout.w-20,artH-12)
                end
                name:SetPos(14,artH+12)
                name:SetSize(layout.w-28,titleH)
                reveal:SetPos(14,artH+12+titleH+8)
                reveal:SetSize(layout.w-28,visible)
                body:SetPos(0,visible-full)
                body:SetSize(layout.w-28,full)
                blurb:SetPos(0,0)
                local blurbWidth,blurbHeight = math.floor(layout.w-28),math.max(0,full-28)
                blurb:SetSize(blurbWidth,blurbHeight)
                if self.HVMBlurbWidth ~= blurbWidth then
                    self.HVMBlurbWidth = blurbWidth
                    blurb:SetText(HVM.UI.BoundedText(class.Description or "","HVM.UI.CardSummary",blurbWidth,blurbHeight))
                end
                cta:SetPos(0,math.max(0,full-24))
                cta:SetSize(layout.w-28,24)
                if t>=1 then
                    self.HVMGeometryReady=true
                    self.HVMStarted,self.HVMFrom=nil,nil
                end
            end
            card.DoClick = function()
                if not IsValid(card) or picker.Stage~="classes" or currentSide~=side then return end
                -- A second click on the chosen card is an explicit request
                -- for details, even before its 0.30s slide has finished.
                if index==cursor then
                    play_sound("TeamPickerSelect")
                    show_detail(side,class)
                elseif math.abs(index-cursor)==1 and move(index-cursor) then play_sound("TeamPickerSelect") end
            end
            card:Think()
        end
        if #classes>1 then
            local y = 124+centerH/2-20
            local outer = centerW/2+centerW*ratio+gap
            left = action(content,"←",function() move(-1) end)
            left:SetPos(ScrW()/2-outer-48,y)
            left:SetSize(38,40)
            left:SetZPos(10)
            left:SetDoubleClickingEnabled(false)
            left.HVMCarouselArrow, left.HVMDirection = true,-1
            right = action(content,"→",function() move(1) end)
            right:SetPos(ScrW()/2+outer+10,y)
            right:SetSize(38,40)
            right:SetZPos(10)
            right:SetDoubleClickingEnabled(false)
            right.HVMCarouselArrow, right.HVMDirection = true,1
            refresh_navigation()
        end
    end
    picker.ShowSides = function()
        picker.SlideUntil=0
        picker.Stage, picker.SelectedClass, picker.SelectedTeam, picker.StatusText = "sides",nil,nil,""
        picker.SelectedAbilities, picker.AbilityClass = {}, nil
        currentSide, cursor = nil, 1
        content:Clear()
        navigation()
        local sides = {}
        for _,side in ipairs(HVM.Teams.List()) do
        if side.Joinable ~= false and side.IsAdministrative~=true then sides[#sides+1]=side end
    end
        local w,h = area()
        local columns = math.min(2,math.max(1,#sides))
        local rows = math.ceil(#sides/columns)
        local gap = 22
        local cw,ch = (w-gap*(columns-1))/columns,math.min(520,(h-gap*(rows-1))/math.max(1,rows))
        for index,side in ipairs(sides) do
            local button = vgui.Create("DButton",content)
            button.HVMSideID = side.ID
            button:SetText("")
            local x = (ScrW()-w)/2+((index-1)%columns)*(cw+gap)
            local y = 124+math.floor((index-1)/columns)*(ch+gap)
            button:SetSize(cw,ch)
            button:SetPos(x,y)
            button.HoverAmount = 0
            local material = artwork(art_key(side))
            local model = portrait(button,side,nil,material)
            local objective = vgui.Create("DLabel",button)
            objective:SetFont("HVM.UI.Body")
            objective:SetText(side.Objective or "")
            objective:SetTextColor(theme.Muted)
            objective:SetWrap(true)
            objective:SetMouseInputEnabled(false)
            button.Think = function(self)
                self.HoverAmount = Lerp(1-math.exp(-FrameTime()*10),self.HoverAmount,self:IsHovered() and not unavailable(side) and 1 or 0)
                local amount = self.HoverAmount
                local grow = 1+amount*0.018
                self:SetSize(cw*grow,ch*grow)
                self:SetPos(x-cw*(grow-1)/2,y-ch*(grow-1)/2)
                objective:SetPos(22,self:GetTall()*0.64+38)
                objective:SetSize(self:GetWide()-44,math.max(30,self:GetTall()*0.25-40))
                if IsValid(model) then
                    model:SetAlpha(255*contentProgress)
                    model:SetPos(0,0)
                    model:SetSize(self:GetWide(),self:GetTall()*0.63)
                end
            end
            button.Paint = function(self,aw,ah)
                draw.RoundedBox(12,0,0,aw,ah,self:IsHovered() and HVM.UI.Accent(side.ID) or theme.Border)
                HVM.UI.RoundedImage(11,1,1,aw-2,ah-2,function()
                    image(material,1,1,aw-2,ah-2,175+self.HoverAmount*65,1+self.HoverAmount*0.055)
                    surface.SetDrawColor(13,23,33,42-self.HoverAmount*24)
                    surface.DrawRect(1,1,aw-2,ah-2)
                    shade_side_card(aw,ah)
                end)
            end
            button.PaintOver = function(self,aw,ah)
                draw.SimpleText(side.Name:upper(),"HVM.UI.Title",22,ah*0.64,theme.Text)
                local text = side.Unlimited and "МЕСТА: ∞" or "МЕСТА: СВОБОДНО"
                if side.ID == HVM.Constants.Team.MONSTERS then
                    text = unavailable(side) and "МЕСТ НЕТ  ×" or ("МЕСТА: " .. math.max(0,(picker.MonsterLimit or 0)-(picker.MonsterOccupied or 0)) .. " / " .. (picker.MonsterLimit or 0) .. "  →")
                end
                draw.SimpleText(text,"HVM.UI.Small",22,ah-24,unavailable(side) and theme.Muted or HVM.UI.Accent(side.ID))
            end
            hover_sound(button)
            button.DoClick = function()
                if (picker.IntroUntil or 0)>RealTime() then return end
                if unavailable(side) then return end
                show_classes(side)
                play_sound("TeamPickerSelect")
            end
        end
    end
    frame.OnKeyCodePressed = function(_,key)
        if IsValid(picker.Confirmation) then
            if key == KEY_ESCAPE or key == KEY_M then dismiss_confirmation() end
            return true
        end
        if picker.Stage=="classes" and move_class then
            if key==KEY_LEFT then if move_class(-1) then play_sound("TeamPickerSelect") end return true end
            if key==KEY_RIGHT then if move_class(1) then play_sound("TeamPickerSelect") end return true end
        end
        if key == KEY_ESCAPE and picker.Stage == "details" then show_classes(currentSide) return true end
        if key == KEY_ESCAPE and picker.Stage == "classes" then picker.ShowSides() return true end
        if key == KEY_M or key == KEY_ESCAPE then close_request() return true end
    end
    picker.ShowSides()
    frame:MakePopup()
    gui.EnableScreenClicker(true)
    play_sound("TeamPickerOpen")
    attach_camera()
    hook.Add("OnPauseMenuShow","HVM.TeamPicker.BlockPauseMenu",function() if picker.IsOpen then return false end end)
    hook.Add("OnScreenSizeChanged","HVM.TeamPicker.Resize",function()
        if not IsValid(frame) then return end
        dismiss_confirmation()
        frame:SetSize(ScrW(),ScrH())
        content:SetSize(ScrW(),ScrH())
        status:SetPos(20,ScrH()-44)
        status:SetSize(ScrW()-40,36)
        local stage, selected, statusText = picker.Stage, picker.SelectedClass, picker.StatusText
        picker.SlideUntil=0
        if stage=="details" and currentSide and HVM.Classes.Get(selected) then
            show_detail(currentSide,HVM.Classes.Get(selected))
        elseif stage=="classes" and currentSide then show_classes(currentSide)
        else picker.ShowSides() end
        picker.StatusText=statusText
    end)
    hook.Add("HUDShouldDraw","HVM.TeamPicker.HideGameplayHUD",function() if picker.IsOpen then return false end end)
end
concommand.Add("hvm_team", function()
    if picker.IsOpen then close_request() return end
    net.Start(messages.OPEN_REQUEST)
    net.SendToServer()
end)
hook.Add("PlayerButtonDown", "HVM.TeamPicker.OpenWithM", function(ply, button)
    if ply == LocalPlayer() and button == KEY_M then
        RunConsoleCommand("hvm_team")
        return true
    end
end)

net.Receive(messages.OPEN, function()
    HVM.Classes.ReadManifest()
    picker.CanClose = net.ReadBool()
    local custom = net.ReadBool()
    if custom then
        picker.CameraPosition = net.ReadVector()
        picker.CameraLookAt = net.ReadVector()
        picker.CameraOrbit = net.ReadBool()
        picker.CameraFOV = net.ReadFloat()
        picker.CameraMode = picker.CameraOrbit and "custom_orbit" or "fixed"
    else
        picker.CameraAnchor = net.ReadVector()
        picker.CameraMode, picker.CameraFOV = "orbit", nil
    end
    HVM.Teams.ReadPickerState(picker)
    picker.StatusText = ""
    create_frame()
end)
net.Receive(messages.UPDATE, function() HVM.Teams.ReadPickerState(picker) end)
net.Receive(messages.REJECTED, function()
    picker.StatusText = net.ReadString()
    HVM.Teams.ReadPickerState(picker)
end)
net.Receive(messages.CHOSEN, function()
    local first,classID = not picker.CanClose,picker.SelectedClass
    remove_frame()
    if first and HVM.Onboarding then HVM.Onboarding.Show(classID) end
end)
net.Receive(messages.CLOSED, remove_frame)
