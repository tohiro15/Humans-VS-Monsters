if not CLIENT then return end
HVM.TeamPicker = HVM.TeamPicker or {}
local picker = HVM.TeamPicker
local pickerSteps={"Класс","Способности"}
local messages, theme = HVM.Teams.Messages, HVM.UI.Theme
-- Close old panels when this file is refreshed.
if IsValid(picker.Frame) then picker.Frame:Remove() end
picker.Frame, picker.IsOpen, picker.StatusText = nil, false, ""
if IsValid(picker.QueueFrame) then picker.QueueFrame:Remove() end
picker.QueueFrame,picker.QueueOpen=nil,false

local label = HVM.UI.Label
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
        if not IsValid(self) or self:IsEnabled()==false or picker.Submitting then return end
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
    if class and class.Art then return class.Art end -- canonicalized by HVM.Assets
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
    picker.AllowedSide=picker.AllowedSide or HVM.Constants.Team.HUMANS or 1
    picker.IsOpen, picker.Stage = true, "classes"
    picker.Submitting=false;picker.SubmitAt=nil;picker.AcceptedClass=nil
    picker.SelectedTeam, picker.SelectedClass, picker.SelectedAbilities, picker.AbilityClass = nil, nil, {}, nil
    local frame = vgui.Create("DFrame")
    picker.Frame = frame
    frame:SetSize(ScrW(), ScrH())
    frame:SetPos(0, 0)
    frame:SetTitle("")
    frame:ShowCloseButton(false)
    frame:SetDraggable(false)
    local free=picker.AllowedSide==0
    local assigned=not free and picker.AllowedSide==HVM.Constants.Team.MONSTERS
    -- Capture the OPEN context, not mutable picker-state updates. The frame
    -- stays an assigned-role panel until its actual close acknowledgement.
    frame.HVMAssignedMonster=assigned
    frame.HVMFreeMode=free
    frame.HVMPreparationSeen=assigned and HVM.Round and HVM.Round.GetState().Phase=="preparation" or false
    frame.HVMPhaseGraceUntil=RealTime()+45
    frame.HVMLastSelectionEnds=tonumber(picker.SelectionEnds) or 0
    local revealSeconds=math.max(0,math.min(3,tonumber(((HVM.Config.Rounds or {}).Roles or {}).RevealSeconds) or 3))
    local readyGrace=math.max(0,math.min(8,tonumber(((HVM.Config.Rounds or {}).Roles or {}).ReadyGraceSeconds) or 8))
    local revealUntil,revealStarted,revealPanel
    if assigned and not picker.SelectionReady then
        local now=RealTime()
        if picker.RevealSeenNonce~=picker.Nonce then picker.RevealSeenNonce=picker.Nonce;picker.RevealStarted=now end
        revealStarted=picker.RevealStarted or now;revealUntil=revealStarted+revealSeconds+readyGrace
    end
    local introConfig = HVM.Config.UI.TeamPicker.Intro or {}
    local introStarted = not assigned and not picker.HasSeenIntro and not picker.CanClose and introConfig.Enabled ~= false and RealTime() or nil
    picker.HasSeenIntro = true
    local headingProgress, contentProgress = introStarted and 0 or 1, introStarted and 0 or 1
    picker.IntroUntil = introStarted and introStarted+(introConfig.CardsDelay or 0.48)+(introConfig.CardsDuration or 0.40) or 0
    local countdownBack,countdownAccent,countdownText=Color(49,20,29,245),Color(241,105,117),Color(245,231,236)
    local function reveal_top(h)
        local compact=math.min(1,h/780)
        return math.min(h-100*compact-77,h*.57+54*compact),compact
    end
    local function selection_countdown(w,y,reveal)
        local ends=tonumber(picker.SelectionEnds) or 0
        if ends<=0 then return end
        local remaining=math.max(0,math.ceil(ends-CurTime()))
        local width=math.min(340,w-24)
        local left=w/2-width/2
        HVM.UI.AngularPanel(left,y-17,width,34,countdownBack)
        surface.SetDrawColor(countdownAccent);surface.DrawRect(left,y-17,3,34)
        if remaining<=0 then
            draw.SimpleText("ОЖИДАЕМ СЕРВЕР…","HVM.UI.Heading",w/2,y,countdownText,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        else
            draw.SimpleText(reveal and "ОСТАЛОСЬ" or "ДО ПЕРЕДАЧИ РОЛИ","HVM.UI.Body",left+18,y,countdownText,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
            draw.SimpleText(remaining.." с","HVM.UI.Heading",left+width-18,y,countdownAccent,TEXT_ALIGN_RIGHT,TEXT_ALIGN_CENTER)
        end
    end
    frame.Paint = function(_, w, h)
        surface.SetDrawColor(11, 18, 27, assigned and 255 or 218)
        surface.DrawRect(0, 0, w, h)
        if revealUntil then
            local elapsed=math.max(0,RealTime()-revealStarted)
            if HVM.UI.DrawRoleReveal then HVM.UI.DrawRoleReveal(true,w,h,elapsed,revealSeconds) end
            if elapsed>=revealSeconds then
                local top,compact=reveal_top(h)
                selection_countdown(w,math.min(h-58,top+100*compact+25),true)
            end
            return
        end
        HVM.UI.DrawBrand(w/2,Lerp(headingProgress,h/2-34,23),"HVM.UI.IntroBrand",HVM.UI.BrandScale(headingProgress))
        local title = picker.Stage=="classes" and (assigned and "КЕМ ТЫ СТАНЕШЬ?" or "ВЫБЕРИ КЛАСС") or "СПОСОБНОСТИ"
        draw.SimpleText(title,"HVM.UI.Title",w/2,Lerp(headingProgress,h/2+12,64),theme.Text,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        if contentProgress>0 then
            HVM.UI.DrawPickerSteps(picker.Stage,w/2,98,math.max(180,w-320),contentProgress,HVM.UI.Accent(picker.SelectedTeam or (free and HVM.Constants.Team.HUMANS or picker.AllowedSide)),pickerSteps)
        end
        if assigned then selection_countdown(w,h-56,false) end
    end
    local content = vgui.Create("DPanel", frame)
    content:SetSize(ScrW(), ScrH())
    content.Paint = nil
    content:SetAlpha(255*contentProgress)
    if revealUntil then content:SetVisible(false) end
    local function acknowledge_ready()
        if not assigned or picker.SelectionReady or picker.Submitting or not messages.READY or CurTime()>=(tonumber(picker.SelectionEnds) or 0) then return end
        picker.ReadySentNonce=picker.Nonce;picker.Submitting=true;picker.SubmitAt=RealTime();picker.StatusText="Принимаем назначение…"
        net.Start(messages.READY);net.WriteUInt(picker.Nonce or 0,32);net.SendToServer()
    end
    local function decline()
        if picker.Submitting or not messages.DECLINE then return end
        picker.Submitting=true;picker.SubmitAt=RealTime();picker.StatusText="Передаём назначение…"
        net.Start(messages.DECLINE);net.WriteUInt(picker.Nonce or 0,32);net.SendToServer()
    end
    local function open_classes()
        if not revealUntil then return end
        revealUntil=nil
        if IsValid(revealPanel) then revealPanel:Remove() end
        content:SetVisible(true);picker.Submitting=false;picker.SubmitAt=nil;picker.StatusText=""
    end
    if revealUntil then
        revealPanel=vgui.Create("DPanel",frame);revealPanel.Paint=nil
        revealPanel:SetSize(ScrW(),ScrH());revealPanel:SetZPos(50)
        local accept=action(revealPanel,"СТАТЬ МОНСТРОМ",acknowledge_ready,true)
        accept.HVMRevealAccept=true
        local reject=action(revealPanel,"НЕ ХОЧУ",decline);reject.HVMRevealDecline=true
        -- The entry is visual only: neither action accepts input before the
        -- existing reveal deadline. Do not let the generic disabled skin flash grey.
        local red,hoverRed,disabledRed,white=Color(159,39,51),Color(187,46,61),Color(107,33,43),Color(242,245,249)
        for _,button in ipairs({accept,reject}) do button:SetVisible(false);button:SetEnabled(false) end
        accept.Paint=function(self,w,h)
            local color=self.HVMRevealUnavailable and disabledRed or (self:IsEnabled() and self:IsHovered() and hoverRed or red)
            HVM.UI.AngularPanel(0,0,w,h,color)
            draw.SimpleText(self.HVMText or "СТАТЬ МОНСТРОМ","HVM.UI.Body",w/2,h/2,white,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        end
        local motionDuration=math.min(.55,revealSeconds)
        local function place(button,x,y,w,h)
            -- Independent centered bounds, rounded once for Derma. Once the
            -- entrance settles there is no further layout work until a resize.
            w,h=math.floor(w+.5),math.floor(h+.5)
            x,y=math.floor(x-w/2+.5),math.floor(y-h/2+.5)
            if button.HVMLayoutX~=x or button.HVMLayoutY~=y or button.HVMLayoutW~=w or button.HVMLayoutH~=h then
                button.HVMLayoutX,button.HVMLayoutY,button.HVMLayoutW,button.HVMLayoutH=x,y,w,h
                button:SetPos(x,y);button:SetSize(w,h)
            end
        end
        revealPanel.Think=function(self)
            local w,h=ScrW(),ScrH()
            local elapsed=RealTime()-revealStarted
            local settled=elapsed>=revealSeconds
            local reduced=HVM.Config.UI.ReducedMotion==true
            local visible=settled or not reduced and elapsed>=revealSeconds-motionDuration
            local progress=settled and 1 or motionDuration>0 and math.Clamp((elapsed-revealSeconds+motionDuration)/motionDuration,0,1) or 0
            -- Ease-out-back: pop from .82, overshoot about 5%, settle at 1.
            -- A repeated OPEN reuses RevealStarted for this nonce.
            local t=progress-1
            local scale=(settled or reduced) and 1 or .82+.18*(1+4*t*t*t+3*t*t)
            local top,compact=reveal_top(h)
            local width=math.min(290,math.max(1,(w-32)/1.06))
            place(accept,w/2,top+27*compact,width*scale,54*compact*scale)
            local opacity=progress*progress*(3-2*progress)
            place(reject,w/2,top+(81+(1-opacity)*8)*compact,math.min(170,w-16),38*compact)
            accept:SetAlpha(255);reject:SetAlpha(255*opacity)
            accept:SetVisible(visible);reject:SetVisible(visible)
            local available=CurTime()<(tonumber(picker.SelectionEnds) or 0)
            local enabled=settled and not picker.Submitting and available
            accept:SetEnabled(enabled);reject:SetEnabled(enabled)
            accept.HVMRevealUnavailable=not available or picker.Submitting
            accept.HVMText=picker.Submitting and "ПРИНИМАЕМ…" or not available and "ОЖИДАЕМ СЕРВЕР…" or "СТАТЬ МОНСТРОМ"
        end
        revealPanel:Think()
    end
    frame.Think = function()
        if revealUntil and picker.SelectionReady then open_classes() end
        if picker.Submitting and picker.SubmitAt and RealTime()-picker.SubmitAt>3 then
            picker.Submitting=false;picker.StatusText="Сервер не подтвердил действие. Повторите выбор, если время осталось."
        end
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
        if not side then return true end
        if free then
            return picker.AllowedSide~=0 or (picker.Nonce or 0)~=0 or side.ID~=HVM.Constants.Team.HUMANS and side.ID~=HVM.Constants.Team.MONSTERS
                or side.ID==HVM.Constants.Team.MONSTERS and not picker.CanJoinMonsters
        end
        return side.ID~=picker.AllowedSide
    end
    local function area()
        -- Assigned roles reserve a dedicated bottom deadline, separate from
        -- the ability confirmation and status line (including low heights).
        return math.min(1120, ScrW()-40), math.max(210, math.min(680,ScrH()-(assigned and 204 or 176)))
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
        if assigned then
            local refuse=action(content,"НЕ ХОЧУ",decline)
            refuse:SetPos(left+width-126,74);refuse:SetSize(126,38);refuse:SetZPos(20)
            refuse.Think=function(self) self:SetEnabled(not picker.Submitting) end
        end
        if picker.CanClose then
            local close = action(content, "ЗАКРЫТЬ  ×", close_request)
            close:SetSize(126, 38)
            close:SetPos(left+width-126, 74)
            close:SetZPos(20)
            close.HVMClose=true
            close.Paint=function(self,bw,bh)
                draw.RoundedBox(6,0,0,bw,bh,theme.Danger)
                draw.RoundedBox(5,1,1,bw-2,bh-2,self:IsHovered() and theme.Raised or theme.Background)
                draw.SimpleText("ЗАКРЫТЬ  ×","HVM.UI.Body",bw/2,bh/2,theme.Danger,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
            end
        end
    end
    local status = vgui.Create("DLabel", frame)
    status:SetFont("HVM.UI.Small")
    status:SetTextColor(theme.Danger)
    status:SetWrap(true)
    status:SetContentAlignment(5)
    status:SetPos(20, ScrH()-(assigned and 36 or 44))
    status:SetSize(ScrW()-40,assigned and 32 or 36)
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
            if not picker.IsOpen or not IsValid(frame) or picker.Submitting then return end
            if assigned and (not picker.SelectionReady or CurTime()>=(tonumber(picker.SelectionEnds) or 0)) then return end
            if assigned or free then picker.SubmittedClass=class.ID;picker.SubmittedNonce=picker.Nonce;picker.Submitting=true;picker.SubmitAt=RealTime();picker.StatusText="Подтверждаем…" end
            net.Start(messages.CHOOSE)
            net.WriteUInt(picker.Nonce or 0,32)
            net.WriteString(class.ID)
            net.WriteUInt(3, 3)
            for i = 1, 3 do net.WriteString(picker.SelectedAbilities[i] or "") end
            net.SendToServer()
        end
        local deploy = action(footer, "ВСТУПИТЬ В ИГРУ  →", function()
            if IsValid(picker.Confirmation) then return end
            local ply = LocalPlayer()
            local changed = not assigned and picker.CanClose and (ply:Team() ~= side.ID or ply:GetNW2String("HVM.Class","") ~= class.ID)
            if picker.CanClose and not changed then
                for i,ability in ipairs(class.Abilities or {}) do
                    local choice = picker.SelectedAbilities[i] or ability.ID
                    if ply:GetNW2String("HVM.Ability."..i,ability.ID) ~= choice then changed=true break end
                end
            end
            if changed then
                local warning=free and "Сменить класс и команду?" or "Сохранить новый класс человека?"
                picker.Confirmation = HVM.UI.Confirm(frame,warning,submit,accent,sounded_button)
            else submit() end
        end, true)
        deploy.HVMDeploy = true
        deploy.HVMAccent = accent
        if assigned then deploy.HVMTextColor=Color(242,245,249);deploy.HVMDisabledTextColor=Color(242,245,249) end
        deploy:Dock(BOTTOM)
        deploy:SetTall(46)
        deploy:DockMargin(0, 0, 0, 8)
        deploy.Think = function(self)
            local left=math.max(0,(tonumber(picker.SelectionEnds) or 0)-CurTime())
            self:SetEnabled(not unavailable(side) and class_available(class) and not picker.Submitting and (not assigned or left>0))
            self.HVMText=picker.Submitting and "ПОДТВЕРЖДАЕМ…" or assigned and left<=0 and "ОЖИДАЕМ СЕРВЕР…" or "ВСТУПИТЬ В ИГРУ  →"
            if assigned then self.HVMAccent=left>0 and left<=10 and Color(230,85+math.sin(RealTime()*5)*25,88) or accent end
        end
        local scroll = vgui.Create("DScrollPanel", right)
        scroll:Dock(FILL)
        HVM.UI.FlowLabel(scroll, class.Name, "ClassHeading", theme.Text)
        local objective=class.StartHint and class.StartHint~="" and class.StartHint or class.Description or ""
        label(scroll,"ГЛАВНАЯ ЗАДАЧА","Small",accent,22)
        HVM.UI.FlowLabel(scroll,objective,"PickerDescription",theme.Text,16)
        label(scroll, "СПОСОБНОСТИ", "Heading", accent, 30)
        HVM.UI.FlowLabel(scroll,"Нажми на способность, чтобы узнать больше.","PickerDescription",theme.Muted,10)
        local hints = HVM.Classes.ActionHints(class)
        local slots = vgui.Create("DPanel", scroll)
        slots:Dock(TOP)
        slots:SetTall(#hints*58)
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
            heading.Paint = function(self,ow)
                HVM.UI.DrawAbilityIcon(ability and (ability.Locked and "locked" or ability.ID) or "locked",
                    0,3,30,accent)
                draw.SimpleText(HVM.UI.CachedFitText(self,"title",ability and ability.Name or "Слот недоступен",
                    "HVM.UI.Heading",ow-44),"HVM.UI.Heading",44,5,theme.Text)
            end
            local textWidth = math.max(64,right:GetWide()-24)
            local description = ability and ability.Description or "Этот слот ещё не реализован."
            local _, descriptionHeight = HVM.UI.WrapText(description or "","HVM.UI.PickerDescription",textWidth)
            descriptionHeight = math.max(28,descriptionHeight+12)
            label(options,description or "","PickerDescription",theme.Text,descriptionHeight)
            local panelHeight = 12+42+descriptionHeight
            if #choices <= 1 then
                local only = choices[1]
                local locked = not ability or ability.Locked or (only and only.Locked)
                local extraDescription = only and type(only.Description)=="string" and #only.Description>0 and only.Description~=(ability and ability.Description)
                if extraDescription then
                    local _, extraHeight = HVM.UI.WrapText(only.Description,"HVM.UI.PickerDescription",textWidth)
                    extraHeight=extraHeight+12
                    label(options,only.Description,"PickerDescription",theme.Text,extraHeight)
                    panelHeight=panelHeight+extraHeight
                end
                local statusText = locked and "В разработке · способность пока не действует."
                    or (hints[slot] and not hints[slot].Slot and "Управление фиксировано аддоном NPC.")
                    or "Встроенная способность · доступна автоматически. Менять пока нечего."
                local _, statusHeight = HVM.UI.WrapText(statusText,"HVM.UI.Small",textWidth)
                label(options,statusText,"Small",locked and theme.Muted or accent,statusHeight+12)
                options:SetTall(panelHeight+statusHeight+12)
                return
            end
            label(options,"ВАРИАНТЫ ПРИЁМА","Small",accent,28)
            local choicesHeight=0
            for _, option in ipairs(choices) do
                local optionDescription=(ability.Locked or option.Locked) and ("Недоступно · "..(option.Description or "в разработке")) or (option.Description or "")
                local _,detailHeight=HVM.UI.WrapText(optionDescription,"HVM.UI.PickerSummary",math.max(64,textWidth-58))
                local rowHeight=math.max(68,detailHeight+40)
                choicesHeight=choicesHeight+rowHeight+6
                local locked = ability.Locked or option.Locked
                local row = action(options, "", function()
                    if locked then return end
                    picker.SelectedAbilities[hints[slot].Slot] = option.ID
                    slotButtons[slot].HVMChoice = option.Name
                end)
                row.HVMAbilityOption = option.ID
                row:Dock(TOP)
                row:SetTall(rowHeight)
                row:DockMargin(0,0,0,6)
                row:SetEnabled(not locked)
                row.Paint = function(self, rw, rh)
                    local selected = picker.SelectedAbilities[hints[slot].Slot] == option.ID
                    HVM.UI.AngularPanel(0,0,rw,rh,(self:IsHovered() or selected and not locked) and theme.Raised or theme.Surface)
                    if selected and not locked then surface.SetDrawColor(accent);surface.DrawRect(0,5,3,rh-10) end
                    HVM.UI.DrawAbilityIcon(locked and "locked" or option.ID,12,13,28,locked and theme.Muted or accent)
                    draw.SimpleText(HVM.UI.CachedFitText(self,"name",option.Name,"HVM.UI.Body",math.max(8,rw-154)), "HVM.UI.Body", 52, 9, locked and theme.Muted or theme.Text)
                    draw.SimpleText(locked and "НЕДОСТУПНО" or (selected and "✓ ВЫБРАНО" or "ВЫБРАТЬ"),"HVM.UI.Small",
                        rw-12,10,selected and accent or theme.Muted,TEXT_ALIGN_RIGHT)
                end
                local detail = vgui.Create("DLabel", row)
                detail:SetPos(52,30)
                detail:SetSize(math.max(64,textWidth-58),rowHeight-34)
                detail:SetFont("HVM.UI.PickerSummary")
                detail:SetTextColor(theme.Muted)
                detail:SetWrap(true)
                detail:SetMouseInputEnabled(false)
                detail:SetText(optionDescription)
            end
            options:SetTall(panelHeight+28+choicesHeight)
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
            slot:SetTall(54)
            slot:DockMargin(0,0,0,4)
            local keyLabel=ability and not ability.Locked and (ability.Key or tostring(i)) or "—"
            surface.SetFont("HVM.UI.Small")
            local preferredKeyWidth=math.max(38,surface.GetTextSize(keyLabel)+14)
            local selectable=0
            for _,option in ipairs(ability and ability.Options or {}) do if not option.Locked then selectable=selectable+1 end end
            local kind=(not ability or ability.Locked) and "НЕДОСТУПНО" or selectable>1 and "ВЫБРАТЬ ВАРИАНТ  ›" or hint.Slot and "ВСТРОЕНО  ›" or "УПРАВЛЕНИЕ  ›"
            if not ability then kind="НЕДОСТУПНО" end
            slot.Paint = function(self, sw, sh)
                local opened=picker.OpenAbilitySlot==i
                HVM.UI.AngularPanel(0,0,sw,sh,(self:IsHovered() or opened) and theme.Raised or theme.Surface)
                if opened then surface.SetDrawColor(accent);surface.DrawRect(0,5,3,sh-10) end
                draw.RoundedBox(5,8,9,36,36,theme.Background)
                HVM.UI.DrawAbilityIcon(not ability and "locked" or ability.Locked and "locked" or (hint.Slot and picker.SelectedAbilities[hint.Slot]) or ability.ID,
                    12,13,28,ability and not ability.Locked and accent or theme.Muted)
                local keyWidth=math.min(preferredKeyWidth,math.max(38,sw*.28))
                local keyText=HVM.UI.CachedFitText(self,"key",keyLabel,"HVM.UI.Small",keyWidth-8)
                draw.RoundedBox(4,sw-keyWidth-10,15,keyWidth,24,theme.Background)
                draw.SimpleText(keyText,"HVM.UI.Small",sw-keyWidth/2-10,27,ability and not ability.Locked and accent or theme.Muted,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
                local width=math.max(8,sw-66-keyWidth)
                draw.SimpleText(HVM.UI.CachedFitText(self,"name",self.HVMChoice or (ability and ability.Name or "Слот недоступен"),"HVM.UI.Body",width),"HVM.UI.Body",54,7,theme.Text)
                draw.SimpleText(HVM.UI.CachedFitText(self,"kind",kind,"HVM.UI.Small",width),"HVM.UI.Small",54,31,opened and accent or theme.Muted)
            end
        end
        local initialSlot = math.max(1,math.min(#hints,picker.OpenAbilitySlot or 1))
        if hints[initialSlot] then open_options(hints[initialSlot].Ability,initialSlot) end
    end
    show_classes = function(side)
        move_class = nil
        if unavailable(side) then
            if free and picker.AllowedSide==0 and (picker.Nonce or 0)==0 then side=HVM.Teams.GetConfig(HVM.Constants.Team.HUMANS) end
            if unavailable(side) then return end
        end
        local accent = HVM.UI.Accent(side.ID)
        local entering = currentSide ~= side
        currentSide = side
        picker.Stage, picker.SelectedTeam, picker.SelectedClass = "classes", side.ID, nil
        picker.StatusText, picker.SlideUntil = "", 0
        content:Clear()
        navigation(nil)
        if free then
            local human=HVM.Teams.GetConfig(HVM.Constants.Team.HUMANS)
            local monster=HVM.Teams.GetConfig(HVM.Constants.Team.MONSTERS)
            local width=math.min(1120,ScrW()-40)
            local left=(ScrW()-width)/2
            local hbtn=action(content,"ЛЮДИ",function() if human then show_classes(human) end end)
            hbtn:SetPos(left,74);hbtn:SetSize(102,38);hbtn:SetZPos(20);hbtn.HVMFreeHumans=true;hbtn.HVMOutlined=true;hbtn.HVMDisabledTextColor=side.ID==HVM.Constants.Team.HUMANS and HVM.UI.Accent(HVM.Constants.Team.HUMANS) or nil
            local mbtn=action(content,"МОНСТРЫ",function() if monster and not unavailable(monster) then show_classes(monster) end end)
            mbtn:SetPos(left+108,74);mbtn:SetSize(118,38);mbtn:SetZPos(20);mbtn.HVMFreeMonsters=true;mbtn.HVMOutlined=true;mbtn.HVMDisabledTextColor=side.ID==HVM.Constants.Team.MONSTERS and HVM.UI.Accent(HVM.Constants.Team.MONSTERS) or nil
            hbtn:SetEnabled(side.ID~=HVM.Constants.Team.HUMANS)
            mbtn.Think=function(self)
                local permitted=not unavailable(monster)
                self:SetEnabled(side.ID~=HVM.Constants.Team.MONSTERS and permitted and not picker.Submitting)
                if self.HVMFreeSlotAvailable~=permitted then
                    self.HVMFreeSlotAvailable=permitted
                    self:SetTooltip(permitted and "Выбрать класс монстра" or "Нет свободного места для монстра")
                end
            end
        end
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
        -- A single usable monster should be highlighted even when the
        -- catalogue includes locked previews. Still require class click and
        -- final explicit confirmation; no READY/CHOOSE or timer mutation.
        if entering and side.ID==HVM.Constants.Team.MONSTERS then
            local available,only=0,nil
            for index,class in ipairs(classes) do
                if class_available(class) then available=available+1;only=index end
            end
            if available==1 then cursor=only end
        end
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
            if (picker.SlideUntil or 0)>RealTime() or (picker.IntroUntil or 0)>RealTime() or revealUntil then return end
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
            local summary=class.StartHint and class.StartHint~="" and class.StartHint or class.Description or ""
            local blurb = label(body,summary,"PickerSummary",theme.Text,64)
            blurb:Dock(NODOCK)
            blurb:SetWrap(false)
            blurb:SetContentAlignment(7)
            local enabled=class_available(class)
            -- Team-colored action button, not another dark caption. Unavailable
            -- previews remain neutral and never visually promise selection.
            local function mixed(weight)
                local base=theme.Surface
                return Color(Lerp(weight,base.r,accent.r),Lerp(weight,base.g,accent.g),Lerp(weight,base.b,accent.b))
            end
            -- A restrained team tint is readable while remaining part of the
            -- card, not a fully saturated banner. All colors are precomputed.
            local buttonTint=enabled and mixed(.36) or theme.Raised
            local hoverTint=enabled and mixed(.48) or theme.Raised
            local borderTint=enabled and mixed(.70) or theme.Border
            local ink=enabled and Color(244,247,251) or theme.Muted
            local caption=enabled and (assigned and "К СПОСОБНОСТЯМ  →" or "ВЫБРАТЬ КЛАСС  →") or "НЕДОСТУПНО  ×"
            local cta=label(body,"","PickerCTA",ink,30)
            cta.HVMClassCTA=class.ID
            cta:Dock(NODOCK)
            cta:SetWrap(false)
            -- DLabel wrapping/alignment can shift text to the left in GMod.
            -- Paint the caption explicitly at the button's geometric center.
            cta.Paint=function(self,cw,ch)
                local hover=IsValid(card.HVMHitbox) and card.HVMHitbox:IsHovered()
                draw.RoundedBox(6,0,0,cw,ch,borderTint)
                draw.RoundedBox(5,1,1,math.max(0,cw-2),math.max(0,ch-2),hover and hoverTint or buttonTint)
                local text=HVM.UI.CachedFitText(self,"caption",caption,"HVM.UI.PickerCTA",math.max(1,cw-24))
                draw.SimpleText(text,"HVM.UI.PickerCTA",cw/2,ch/2,ink,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
            end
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
                local blurbWidth,blurbHeight = math.floor(layout.w-28),math.max(0,full-34)
                blurb:SetSize(blurbWidth,blurbHeight)
                if self.HVMBlurbWidth ~= blurbWidth then
                    self.HVMBlurbWidth = blurbWidth
                    blurb:SetText(HVM.UI.BoundedText(summary,"HVM.UI.PickerSummary",blurbWidth,blurbHeight))
                end
                cta:SetPos(0,math.max(0,full-30))
                cta:SetSize(layout.w-28,30)
                if t>=1 then
                    self.HVMGeometryReady=true
                    self.HVMStarted,self.HVMFrom=nil,nil
                end
            end
            card.DoClick = function()
                if picker.Submitting or not IsValid(card) or picker.Stage~="classes" or currentSide~=side or (picker.IntroUntil or 0)>RealTime() or revealUntil then return end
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
        local id=picker.AllowedSide or HVM.Constants.Team.HUMANS
        if free then
            local ply=LocalPlayer()
            id=picker.SelectedTeam or (IsValid(ply) and ply:Team()==HVM.Constants.Team.MONSTERS and picker.CanJoinMonsters
                and HVM.Constants.Team.MONSTERS or HVM.Constants.Team.HUMANS)
        end
        local side=HVM.Teams.GetConfig(id)
        if free and unavailable(side) then side=HVM.Teams.GetConfig(HVM.Constants.Team.HUMANS) end
        if side then show_classes(side) end
    end
    frame.HVMRefreshFreeContext=function()
        if not free or not IsValid(frame) then return end
        if picker.AllowedSide~=0 or (picker.Nonce or 0)~=0 then remove_frame();return end
        if currentSide and currentSide.ID==HVM.Constants.Team.MONSTERS and unavailable(currentSide) and not picker.Submitting then
            dismiss_confirmation();show_classes(HVM.Teams.GetConfig(HVM.Constants.Team.HUMANS))
            picker.StatusText="Свободных мест для монстров больше нет."
        end
    end
    frame.OnKeyCodePressed = function(_,key)
        if picker.Submitting or revealUntil then return true end
        if IsValid(picker.Confirmation) then
            if key == KEY_ESCAPE or key == KEY_M or KEY_F2 and key==KEY_F2 then dismiss_confirmation() end
            return true
        end
        if picker.Stage=="classes" and move_class then
            if key==KEY_LEFT then if move_class(-1) then play_sound("TeamPickerSelect") end return true end
            if key==KEY_RIGHT then if move_class(1) then play_sound("TeamPickerSelect") end return true end
        end
        if key == KEY_ESCAPE and picker.Stage == "details" then show_classes(currentSide) return true end
        if key == KEY_ESCAPE and picker.Stage == "classes" then close_request() return true end
        if key == KEY_M or key == KEY_ESCAPE or KEY_F2 and key==KEY_F2 then close_request() return true end
    end
    picker.ShowSides()
    frame:MakePopup()
    gui.EnableScreenClicker(true)
    play_sound("TeamPickerOpen")
    if not assigned and not picker.CanClose then attach_camera() end
    hook.Add("OnPauseMenuShow","HVM.TeamPicker.BlockPauseMenu",function() if picker.IsOpen then return false end end)
    hook.Add("OnScreenSizeChanged","HVM.TeamPicker.Resize",function()
        if not IsValid(frame) then return end
        dismiss_confirmation()
        frame:SetSize(ScrW(),ScrH())
        if IsValid(revealPanel) then revealPanel:SetSize(ScrW(),ScrH()) end
        content:SetSize(ScrW(),ScrH())
        status:SetPos(20,ScrH()-(assigned and 36 or 44))
        status:SetSize(ScrW()-40,assigned and 32 or 36)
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
-- One server-owned class picker for initial, deferred and assigned roles.
function picker.IsAssignedOpen()
    return picker.IsOpen==true and IsValid(picker.Frame) and picker.Frame.HVMAssignedMonster==true
end
function picker.OpenDeferred()
    net.Start(messages.OPEN_REQUEST);net.SendToServer()
end
-- Cancel obsolete client hooks after AutoRefresh.
hook.Remove("HVM.Round.QueueState","HVM.TeamPicker.Deferred")
hook.Remove("Think","HVM.TeamPicker.QueueLifetime")
hook.Remove("OnScreenSizeChanged","HVM.TeamPicker.QueueResize")
hook.Remove("ShutDown","HVM.TeamPicker.QueueClose")
local function input_blocked()
    if HVM.UI.HumanRevealVisible and HVM.UI.HumanRevealVisible() then return true end
    if HVM.Chat and HVM.Chat.IsOpen then return true end
    if gui.IsGameUIVisible and gui.IsGameUIVisible() then return true end
    local panel=sam and sam.menu and sam.menu.get and sam.menu.get()
    if IsValid(panel) and panel:IsVisible() then return true end
    local focus=vgui.GetKeyboardFocus and vgui.GetKeyboardFocus()
    if IsValid(focus) and (focus.IsTextEntry and focus:IsTextEntry() or focus.GetClassName and focus:GetClassName()=="DTextEntry") then return true end
    return false
end
concommand.Add("hvm_team", function()
    if input_blocked() then return end
    if picker.IsOpen then close_request() return end
    net.Start(messages.OPEN_REQUEST)
    net.SendToServer()
end)
hook.Add("PlayerButtonDown", "HVM.TeamPicker.OpenWithM", function(ply, button)
    if ply == LocalPlayer() and button == KEY_M and not input_blocked() then
        RunConsoleCommand("hvm_team")
        return true
    end
end)
-- Default native F2 bind. Suppress gm_showteam in text/modal contexts so
-- the chat's own F2 settings shortcut is not doubled by a gameplay request.
hook.Add("PlayerBindPress","HVM.TeamPicker.F2",function(ply,bind,pressed)
    if bind~="gm_showteam" then return end
    if pressed and not input_blocked() then RunConsoleCommand("hvm_team") end
    return true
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
local function refresh_picker_context()
    local frame=picker.Frame
    if picker.IsOpen and IsValid(frame) and frame.HVMRefreshFreeContext then frame.HVMRefreshFreeContext() end
end
net.Receive(messages.UPDATE, function() HVM.Teams.ReadPickerState(picker);refresh_picker_context() end)
net.Receive(messages.REJECTED, function()
    picker.Submitting=false;picker.SubmitAt=nil;picker.SubmittedClass=nil;picker.SubmittedNonce=nil
    picker.StatusText = net.ReadString()
    HVM.Teams.ReadPickerState(picker);refresh_picker_context()
end)
net.Receive(messages.CHOSEN, function()
    local first,classID = not picker.CanClose and (picker.AllowedSide==HVM.Constants.Team.HUMANS or picker.IsOpen and IsValid(picker.Frame) and picker.Frame.HVMFreeMode),picker.SubmittedClass or picker.SelectedClass
    remove_frame()
    if first and HVM.Onboarding then HVM.Onboarding.Show(classID) end
end)
if messages.ASSIGN_ACCEPTED then net.Receive(messages.ASSIGN_ACCEPTED,function()
    local nonce,classID=net.ReadUInt(32),net.ReadString()
    if not picker.IsAssignedOpen() or nonce~=picker.Nonce then return end
    picker.AcceptedClass=classID;picker.AcceptedAt=RealTime();remove_frame()
end) end
net.Receive(messages.CLOSED, remove_frame)

-- A stale open packet or missed close acknowledgement cannot hide the hunt
-- or map vote. Allow the initial OPEN to arrive before preparation replicates.
hook.Add("Think","HVM.TeamPicker.PhaseClose",function()
    if not picker.IsOpen or not HVM.Round then return end
    local phase=HVM.Round.GetState().Phase
    if IsValid(picker.Frame) and picker.Frame.HVMFreeMode then
        -- A disabled round driver may retain an old phase snapshot. The free
        -- wire context remains authoritative until a new picker-state update.
        local cfg=HVM.Config.Rounds or {}
        if cfg.Enabled==true and (phase=="active" or phase=="preparation" or phase=="finished" or phase=="mapvote") then remove_frame() end
        return
    end
    if phase=="mapvote" or HVM.UI.HumanRevealVisible and HVM.UI.HumanRevealVisible() then remove_frame();return end
    if not picker.IsAssignedOpen() then return end
    local frame=picker.Frame
    local deadline=tonumber(picker.SelectionEnds) or 0
    if deadline>0 then frame.HVMLastSelectionEnds=deadline end
    if frame.HVMLastSelectionEnds>0 and CurTime()>frame.HVMLastSelectionEnds+3 then remove_frame();return end
    local ply=LocalPlayer()
    local status=IsValid(ply) and ply:GetNW2String("HVM.Round.Status","") or ""
    local selecting=status=="selecting_monster" or status=="waiting_monster"
    if phase=="preparation" then frame.HVMPreparationSeen=true
    elseif frame.HVMPreparationSeen or not selecting and (phase=="active" or phase=="finished" or RealTime()>=frame.HVMPhaseGraceUntil) then remove_frame() end
end)
