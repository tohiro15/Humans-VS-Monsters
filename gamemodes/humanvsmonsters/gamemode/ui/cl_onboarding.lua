-- Contextual first-spawn help: no popup focus, movement lock or server requests.
HVM.Onboarding = HVM.Onboarding or {}
local guide = HVM.Onboarding
local ui,theme = HVM.UI,HVM.UI.Theme
local config = HVM.Config.UI.Onboarding

local function play_open_sound()
    local settings=HVM.Config.UI.Sounds or {}
    local path=settings.OnboardingOpen
    local volume=math.Clamp(tonumber(settings.OnboardingOpenVolume) or 0,0,0.2)
    if not isstring(path) or path=="" or volume==0 then return end
    -- A client may not have received the new custom asset until reconnect.
    if file and file.Exists and not file.Exists("sound/"..path,"GAME") then return end
    sound.Play(path,EyePos(),0,100,volume)
end

local function close()
    if IsValid(guide.Frame) then guide.Frame:Remove() end
    guide.Frame,guide.Pending,guide.Update,guide.Toggle = nil,nil,nil,nil
end
close() -- safe client auto-refresh; keep Seen for this connection

local function build(class,manual)
    local width = math.min(config.Width or 340,ScrW()-32)
    local frame = vgui.Create("DPanel")
    guide.Frame,guide.Seen = frame,true
    frame:SetAlpha(255)
    frame:SetMouseInputEnabled(false)
    frame:SetKeyboardInputEnabled(false)
    frame:SetZPos(100)
    local accent = ui.Accent(class.Team)
    local duration=math.Clamp(config.Duration or 10,5,120)
    local slide=math.Clamp(config.SlideDuration or 0.32,0.12,1)
    local remaining=duration
    frame.Paint = function(_,w,h)
        draw.RoundedBox(9,0,0,w,h,theme.Border)
        draw.RoundedBox(8,1,1,w-2,h-2,theme.Background)
        draw.RoundedBox(2,14,0,w-28,2,accent)
        if not manual then
            draw.SimpleText(math.ceil(remaining).." с","HVM.UI.Small",w-16,h-18,theme.Muted,TEXT_ALIGN_RIGHT,TEXT_ALIGN_CENTER)
            draw.RoundedBox(2,16,h-8,w-32,3,theme.Surface)
            draw.RoundedBox(2,16,h-8,(w-32)*math.Clamp(remaining/duration,0,1),3,accent)
        end
    end
    local title = ui.Label(frame,ui.FitText(class.Name,"HVM.UI.ClassHeading",width-32),"ClassHeading",theme.Text,30)
    title:Dock(NODOCK)
    title:SetPos(16,14)
    title:SetSize(width-32,30)
    local side = HVM.Teams.GetConfig(class.Team)
    local text,height = ui.WrapText(class.StartHint or (side and side.Objective) or "Осмотрись и найди свою команду.","HVM.UI.ClassBody",width-32)
    local goal = ui.Label(frame,text,"ClassBody",theme.Muted,height)
    goal:Dock(NODOCK)
    goal:SetWrap(false)
    goal:SetPos(16,50)
    goal:SetSize(width-32,height)
    local y = 60+height
    local count = 0
    for _,hint in ipairs(HVM.Classes.ActionHints(class)) do
        local ability = hint.Ability
        if not ability.Locked and count<math.Clamp(config.MaxActions or 5,1,8) then
            local key = ability.Key or "—"
            surface.SetFont("HVM.UI.Small")
            local keyWidth = math.min(width*0.4,math.max(48,surface.GetTextSize(key)+18))
            local row = vgui.Create("DPanel",frame)
            row:SetMouseInputEnabled(false)
            row:SetKeyboardInputEnabled(false)
            row:SetPos(16,y)
            row:SetSize(width-32,32)
            row.Paint = function(_,w,h)
                draw.RoundedBox(4,0,2,keyWidth,h-4,theme.Surface)
                draw.SimpleText(key,"HVM.UI.Small",keyWidth/2,h/2,accent,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
                draw.SimpleText(ui.FitText(ability.Name,"HVM.UI.Body",w-keyWidth-10),"HVM.UI.Body",keyWidth+10,h/2,theme.Text,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
            end
            count,y = count+1,y+36
        end
    end
    local binding = input.LookupBinding("gm_showhelp")
    local helpKey = binding and binding:upper() or "hvm_help"
    local footer = ui.Label(frame,"WASD — движение · M — сменить роль\nTAB — игроки · "..helpKey.." — памятка\nНажмите "..helpKey..", чтобы скрыть памятку","Small",theme.Muted,60)
    footer:Dock(NODOCK)
    footer:SetWrap(false)
    footer:SetPos(16,y+8)
    footer:SetSize(width-32,60)
    local height = y+(manual and 74 or 90)
    frame:SetSize(width,height)
    local top=math.min(config.Top or 120,math.max(16,ScrH()-height-16))
    local outsideX=-width-12
    frame:SetPos(outsideX,top)
    local lastTime,slideTime=RealTime(),0
    local exiting,playPending,wasVisible=false,true,true
    -- The same eased timeline runs forward and backward. Reversing it at
    -- its current position avoids a jump when F1 is pressed during a slide.
    local function place()
        local progress=1-(1-math.Clamp(slideTime/slide,0,1))^3
        frame:SetPos(outsideX+(16-outsideX)*progress,top)
    end
    guide.Toggle=function()
        if not IsValid(frame) then close() return end
        lastTime=RealTime()
        if exiting then
            -- A new deliberate F1 opening is always manual, without a timer,
            -- even when it reverses the automatic first-visit exit.
            exiting,manual,playPending=false,true,true
        else
            exiting,playPending=true,false
            if slideTime<=0 or not wasVisible then close() end
        end
    end
    -- Hidden panels stop receiving Think. Keep visibility/lifetime in the global
    -- update so opening TAB cannot strand this hint in an invisible state.
    guide.Update = function()
        local self = frame
        if not IsValid(self) then close() return end
        local ply = LocalPlayer()
        if config.Enabled==false or not IsValid(ply) or not ply:Alive()
            or ply:GetNW2String("HVM.Class","")~=class.ID then close() return end
        local pickerOpen = HVM.TeamPicker and HVM.TeamPicker.IsOpen
        local tabOpen = HVM.Scoreboard and IsValid(HVM.Scoreboard.Frame)
        local visible=not pickerOpen and not tabOpen and GetConVar("cl_drawhud"):GetBool()
        local now=RealTime()
        local dt=math.max(0,now-lastTime);lastTime=now
        self:SetVisible(visible)
        if not visible then
            wasVisible=false
            -- A deliberately closed guide doesn't linger behind another UI.
            if exiting then close() end
            return
        end
        if playPending and not exiting then playPending=false;play_open_sound() end
        if not wasVisible then dt=0 end
        wasVisible=true
        if not exiting then
            local entering=math.min(dt,slide-slideTime)
            slideTime=slideTime+entering
            dt=dt-entering
            if not manual then
                local holding=math.min(dt,remaining)
                remaining=remaining-holding
                dt=dt-holding
                if remaining<=0 then exiting=true end
            end
        end
        if exiting then
            slideTime=math.max(0,slideTime-dt)
            if slideTime<=0 then close() return end
        end
        place()
    end
end

function guide.Show(classID,manual)
    if config.Enabled==false or (guide.Seen and not manual) then return end
    local ply=LocalPlayer()
    if not manual and IsValid(ply) and ply:GetNW2Int("HVM.OnboardingState",0)==2 then return end
    close()
    -- A manual request is allowed to wait for the active class/manifest
    -- instead of disappearing when NW2 data has not arrived yet.
    if manual or HVM.Classes.Get(classID) then
        guide.Pending = {ClassID=classID,Until=RealTime()+(config.WaitForSpawn or 8),Manual=manual==true}
    end
end

hook.Add("Think","HVM.Onboarding.FirstSpawn",function()
    if guide.Update then guide.Update() end
    local pending = guide.Pending
    if not pending then return end
    if RealTime()>pending.Until then guide.Pending=nil return end
    local ply = LocalPlayer()
    if not IsValid(ply) then return end
    if not pending.Manual then
        local state=ply:GetNW2Int("HVM.OnboardingState",0)
        if state==2 then guide.Pending=nil return end
        if state~=1 then return end
    end
    if not ply:Alive() or (HVM.TeamPicker and HVM.TeamPicker.IsOpen) then return end
    local activeID=ply:GetNW2String("HVM.Class","")
    if pending.Manual then pending.ClassID=activeID end
    if activeID=="" or activeID~=pending.ClassID then return end
    local class=HVM.Classes.Get(activeID)
    if not class then return end
    guide.Pending=nil
    build(class,pending.Manual)
end)

concommand.Add("hvm_help",function()
    if HVM.TeamPicker and HVM.TeamPicker.IsOpen then return end
    local ply = LocalPlayer()
    if IsValid(guide.Frame) and guide.Toggle then guide.Toggle() return end
    if guide.Pending and guide.Pending.Manual then close() return end
    -- F1 promotes a pending automatic guide to manual instead of cancelling
    -- it on a returning player whose server eligibility has not arrived.
    if IsValid(ply) then guide.Show(ply:GetNW2String("HVM.Class",""),true) end
end)
-- Function keys do not reliably reach PlayerBindPress. The native gm_showhelp
-- command is handled by GM:ShowHelp on the server and only opens local help.
net.Receive("HVM.Onboarding.Help",function()
    RunConsoleCommand("hvm_help")
end)
hook.Add("OnScreenSizeChanged","HVM.Onboarding.Resize",close)
