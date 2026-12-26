-- Contextual first-spawn help: no popup focus, movement lock or server requests.
HVM.Onboarding = HVM.Onboarding or {}
local guide = HVM.Onboarding
local ui,theme = HVM.UI,HVM.UI.Theme
local config = HVM.Config.UI.Onboarding
local function rounds_enabled()
    return HVM.Config.Rounds and HVM.Config.Rounds.Enabled==true
end
local function final_spectator(ply)
    return rounds_enabled() and IsValid(ply) and TEAM_SPECTATOR~=nil and ply:Team()==TEAM_SPECTATOR
        and ply:GetNW2Bool("HVM.Round.Participant",false) and ply:GetNW2String("HVM.Round.Status","")=="dead"
end
local RULES=table.concat({
    "• Фора: люди готовятся, монстры ждут.",
    "• Охота: люди побеждают, если кто-то выжил до конца; монстры — если выбили всех.",
    "• Удерживайте E, чтобы поднять раненого. Медик лечит эффективнее.",
    "• После охоты — итоги; в конце матча — голосование за карту.",
    "• F2 / M — класс человека. Если давно не играл за монстра, шанс назначения растёт."
},"\n")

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
    guide.Frame,guide.Pending,guide.Update,guide.Toggle,guide.ChangePage,guide.Page,guide.ManualOpen = nil,nil,nil,nil,nil,nil,false
end
close() -- safe client auto-refresh; keep Seen for this connection

local function build(class,manual)
    local showRules=manual and rounds_enabled()
    local twoPages=showRules and class~=nil
    local width=math.min(config.Width or 340,ScrW()-32)
    local frame = vgui.Create("DPanel")
    guide.Frame,guide.Seen,guide.ManualOpen = frame,true,manual==true
    frame:SetAlpha(255);frame:SetMouseInputEnabled(false);frame:SetKeyboardInputEnabled(false);frame:SetZPos(100)
    local accent=class and ui.Accent(class.Team) or theme.Text
    local duration=math.Clamp(config.Duration or 10,5,120)
    local slide=math.Clamp(config.SlideDuration or .32,.12,1)
    local remaining=duration
    local binding=input.LookupBinding("gm_showhelp")
    local helpKey=binding and binding:upper() or "hvm_help"
    local header=twoPages and 47 or 12
    local pages={}
    local page=class and "class" or "rules"
    local function new_page(name)
        local panel=vgui.Create("DPanel",frame);panel:SetMouseInputEnabled(false);panel:SetKeyboardInputEnabled(false);panel.Paint=nil
        panel:SetPos(0,header);pages[name]={Panel=panel};return panel
    end
    local function fixed_label(parent,value,font,color,x,y,w,h)
        local item=ui.Label(parent,value,font,color,h);item:Dock(NODOCK);item:SetWrap(false);item:SetContentAlignment(7);item:SetPos(x,y);item:SetSize(w,h);return item
    end
    if class then
        local role=new_page("class")
        fixed_label(role,ui.FitText(class.Name,"HVM.UI.ClassHeading",width-32),"ClassHeading",theme.Text,16,3,width-32,30)
        local side=HVM.Teams.GetConfig(class.Team)
        local objective=class.StartHint or side and side.Objective or "Осмотрись и найди свою команду."
        local text,height=ui.WrapText(objective,"HVM.UI.ClassBody",width-32)
        fixed_label(role,text,"ClassBody",theme.Muted,16,36,width-32,height)
        local y=45+height
        local count=0
        local maxActions=math.Clamp(config.MaxActions or 5,1,8)
        for _,hint in ipairs(HVM.Classes.ActionHints(class)) do
            local ability=hint.Ability
            if not ability.Locked and count<maxActions then
                local key=ability.Key or "—"
                surface.SetFont("HVM.UI.Small")
                local keyWidth=math.min(width*.4,math.max(40,surface.GetTextSize(key)+16))
                local label=ui.FitText(ability.Name,"HVM.UI.Body",width-32-keyWidth-10)
                local row=vgui.Create("DPanel",role);row:SetMouseInputEnabled(false);row:SetKeyboardInputEnabled(false)
                row:SetPos(16,y);row:SetSize(width-32,27)
                row.Paint=function(_,w,h)
                    draw.RoundedBox(4,0,2,keyWidth,h-4,theme.Border);draw.RoundedBox(3,1,3,keyWidth-2,h-6,theme.Surface)
                    draw.SimpleText(key,"HVM.UI.Small",keyWidth/2,h/2,accent,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
                    draw.SimpleText(label,"HVM.UI.Body",keyWidth+10,h/2,theme.Text,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
                end
                count,y=count+1,y+30
            end
        end
        pages.class.Height=y+4
    end
    if showRules or not class then
        local rules=new_page("rules")
        fixed_label(rules,"Правила раунда","ClassHeading",theme.Text,16,3,width-32,30)
        local wrapped,rh=ui.WrapText(RULES,"HVM.UI.Small",width-32)
        fixed_label(rules,wrapped,"Small",theme.Muted,16,36,width-32,rh)
        pages.rules.Height=40+rh
    end
    local height,top
    local function select_page(name)
        if not pages[name] then return end
        page=name;guide.Page=name
        for key,data in pairs(pages) do data.Panel:SetVisible(key==name);data.Panel:SetSize(width,data.Height) end
        height=header+pages[name].Height+(manual and 31 or 46)
        frame:SetSize(width,height)
        top=math.min(config.Top or 120,math.max(16,ScrH()-height-16))
    end
    guide.ChangePage=function(name)
        if not twoPages or not IsValid(frame) then return end
        select_page(name or (page=="class" and "rules" or "class"))
    end
    frame.Paint=function(_,w,h)
        draw.RoundedBox(9,0,0,w,h,theme.Border);draw.RoundedBox(8,1,1,w-2,h-2,theme.Background)
        draw.RoundedBox(2,14,0,w-28,2,accent)
        if twoPages then
            local tabWidth=(w-32)/2
            draw.RoundedBox(4,page=="class" and 16 or 16+tabWidth,10,tabWidth,28,theme.Surface)
            draw.SimpleText("Твой класс","HVM.UI.Small",16+tabWidth/2,24,page=="class" and accent or theme.Muted,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
            draw.SimpleText("Правила раунда","HVM.UI.Small",16+tabWidth*1.5,24,page=="rules" and accent or theme.Muted,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
            surface.SetDrawColor(accent);surface.DrawRect(page=="class" and 16 or 16+tabWidth,37,tabWidth,1)
        end
        local footer=twoPages and ("← / → — страницы · "..helpKey.." — закрыть") or (helpKey.." — закрыть памятку")
        draw.SimpleText(footer,"HVM.UI.Small",16,h-(manual and 13 or 29),theme.Muted,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        if not manual then
            draw.SimpleText(math.ceil(remaining).." с","HVM.UI.Small",w-16,h-18,theme.Muted,TEXT_ALIGN_RIGHT,TEXT_ALIGN_CENTER)
            draw.RoundedBox(2,16,h-8,w-32,3,theme.Surface)
            draw.RoundedBox(2,16,h-8,(w-32)*math.Clamp(remaining/duration,0,1),3,accent)
        end
    end
    select_page(page)
    local outsideX=-width-12
    frame:SetPos(outsideX,top)
    local leftDown,rightDown,mouseDown=false,false,false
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
            if rounds_enabled() and not manual then
                -- A first-visit panel has no rules column. Rebuilding rather
                -- than only toggling its lifetime makes F1 the full guide.
                guide.Show(class and class.ID or "",true)
                return
            end
            exiting,manual,playPending=false,true,true;guide.ManualOpen=true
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
        if config.Enabled==false or not IsValid(ply) then close() return end
        if class and (not ply:Alive() or ply:GetNW2String("HVM.Class","")~=class.ID) then close() return end
        if not class and not (manual and rounds_enabled() and (ply:Alive() or final_spectator(ply))) then close() return end
        local pickerOpen = HVM.TeamPicker and HVM.TeamPicker.IsOpen
        local tabOpen = HVM.Scoreboard and IsValid(HVM.Scoreboard.Frame)
        local overlay=HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive()
        local profileOpen=HVM.Profile and HVM.Profile.IsOpen and HVM.Profile.IsOpen()
        local visible=not pickerOpen and not tabOpen and not profileOpen and (manual or not overlay) and GetConVar("cl_drawhud"):GetBool()
        local now=RealTime()
        local dt=math.max(0,now-lastTime);lastTime=now
        self:SetVisible(visible)
        if not visible then
            wasVisible=false
            -- A deliberately closed guide doesn't linger behind another UI.
            if exiting then close() end
            return
        end
        if twoPages and not exiting and input then
            if input.IsKeyDown and KEY_LEFT and KEY_RIGHT and not (HVM.Chat and HVM.Chat.IsOpen) then
                local l,r=input.IsKeyDown(KEY_LEFT),input.IsKeyDown(KEY_RIGHT)
                if l and not leftDown then guide.ChangePage("class") elseif r and not rightDown then guide.ChangePage("rules") end
                leftDown,rightDown=l,r
            end
            if input.IsMouseDown and MOUSE_LEFT and vgui.CursorVisible and vgui.CursorVisible() and gui.MousePos then
                local down=input.IsMouseDown(MOUSE_LEFT)
                if down and not mouseDown and self.GetPos then
                    local fx,fy=self:GetPos();local mx,my=gui.MousePos();local localX,localY=mx-fx,my-fy
                    if localY>=10 and localY<=38 and localX>=16 and localX<=width-16 then guide.ChangePage(localX<width/2 and "class" or "rules") end
                end
                mouseDown=down
            else mouseDown=false end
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
    if HVM.TeamPicker and HVM.TeamPicker.IsOpen then return end
    if pending.Manual and final_spectator(ply) then guide.Pending=nil;build(nil,true);return end
    if not ply:Alive() then return end
    local activeID=ply:GetNW2String("HVM.Class","")
    if pending.Manual and rounds_enabled() and (activeID=="" or not HVM.Classes.Get(activeID)) then guide.Pending=nil;build(nil,true);return end
    if pending.Manual then pending.ClassID=activeID end
    if activeID=="" or activeID~=pending.ClassID then return end
    local class=HVM.Classes.Get(activeID)
    if not class then return end
    guide.Pending=nil
    build(class,pending.Manual)
end)

concommand.Add("hvm_help_page",function()if guide.ChangePage then guide.ChangePage() end end)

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
