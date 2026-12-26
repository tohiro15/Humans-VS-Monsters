-- HumanVsMonsters | Upper round HUD (approved transparent prototype).
-- Reads the local preview or authoritative round snapshot; never drives gameplay.
if not CLIENT then return end

local HOOK = "HVM.RoundHUD"
local OUTLINE = Color(6,9,13,190)
local DIVIDER = Color(196,210,223,170)
local HUMAN = Color(119,178,250)
local MONSTER = Color(249,149,129)
local TEXT = Color(235,241,245)
local MUTED = Color(193,209,223)
local URGENT = Color(255,208,147)
local LAST = Color(250,109,105)
local LAST_SOFT = Color(238,155,148)

local PHASES = {
    idle="Ожидание", waiting="Ожидание", hub="Разминка", warmup="Разминка",
    prep="Фора", preparation="Фора", preparing="Фора",
    active="Охота", hunt="Охота",
    ending="Итоги", result="Итоги", finished="Итоги",
    intermission="Перерыв", mapvote="Выбор карты"
}

local scale,width,height
local phaseLayout={}
local fonts={
    Number={33,400,"Russo One"},
    Label={14,400,"Russo One"},
    Phase={16,400,"Russo One"}, PhaseCompact={13,400,"Russo One"},
}

local function refresh_layout()
    local w,h=ScrW(),ScrH()
    if w==width and h==height then return end
    width,height=w,h
    local nextScale=math.Clamp(math.min(h/1080,w/560),.60,1.60)
    if nextScale==scale then return end
    scale=nextScale;phaseLayout={}
    for name,font in pairs(fonts) do
        surface.CreateFont(HOOK.."."..name,{
            font=font[3],size=math.floor(font[1]*scale+.5),
            weight=font[2],extended=true,antialias=true
        })
    end
end

local function nonnegative(value)
    value=tonumber(value)
    if not value or value~=value or value==math.huge or value==-math.huge then return 0 end
    return math.max(0,math.floor(value))
end

local function snapshot()
    local config=HVM.Config and HVM.Config.Rounds
    if not config then return end
    -- Explicit preview is independent of the authoritative enabled mode.
    if config.Enabled~=true then
        if config.Preview==true and istable(config.PreviewState) then
            return config.PreviewState,config.PreviewState.Remaining,true
        end
        return
    end
    if HVM.Round and HVM.Round.GetState and HVM.Round.GetRemaining then
        local state=HVM.Round.GetState()
        return state,HVM.Round.GetRemaining(state),false
    end
end

-- The installed SAM exposes its existing menu through sam.menu.get().
-- Never take popup focus while it is visible; no mutation of SAM itself.
local function sam_menu_visible()
    local menu=sam and sam.menu
    local panel=menu and type(menu.get)=="function" and menu.get()
    return IsValid(panel) and panel.IsVisible and panel:IsVisible() or false
end

local function final_spectator(ply,state)
    if not state or TEAM_SPECTATOR==nil or not ply.Team or ply:Team()~=TEAM_SPECTATOR
        or not ply.GetNW2Bool or not ply.GetNW2String then return false end
    if state.Phase~="active" and state.Phase~="preparation" then return false end
    -- Only a participant whose final death was confirmed by the server.
    return ply:GetNW2Bool("HVM.Round.Participant",false)
        and ply:GetNW2String("HVM.Round.Status","")=="dead"
end

local function ready(state)
    local ply=LocalPlayer()
    return IsValid(ply) and (ply:Alive() or final_spectator(ply,state)
        or (state and (state.Phase=="finished" or state.Phase=="mapvote")))
        and not (HVM.AdminDuty and HVM.AdminDuty.IsSuspended and HVM.AdminDuty.IsSuspended(ply))
        and not (HVM.TeamPicker and HVM.TeamPicker.IsOpen)
        and not (HVM.Scoreboard and IsValid(HVM.Scoreboard.Frame))
        and not sam_menu_visible()
        and not (HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive())
        and (not gui.IsGameUIVisible or not gui.IsGameUIVisible())
end
HVM.RoundHUD=HVM.RoundHUD or {}
function HVM.RoundHUD.GetBottomY()
    local state=snapshot()
    if not istable(state) or not ready(state) then return end
    refresh_layout()
    return height*.032+(state.Phase=="preparation" and state.PrepStage=="selection" and 82 or 66)*scale
end

local function text(value,kind,x,y,tint)
    draw.SimpleTextOutlined(value,HOOK.."."..kind,x,y,tint,
        TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER,1,OUTLINE)
end

-- Fit against the actual central dividers (±81s). Each fixed phase label is
-- measured once per scale; never measure or allocate text per HUD frame.
local function phase_text(value)
    local cached=phaseLayout[value]
    if cached then return cached.Text,cached.Kind end
    local kind="Phase";local limit=150*scale
    surface.SetFont(HOOK.."."..kind)
    local measured=surface.GetTextSize(value)
    if measured>limit then kind="PhaseCompact";surface.SetFont(HOOK.."."..kind);measured=surface.GetTextSize(value) end
    local display=value
    if measured>limit and HVM.UI and HVM.UI.FitText then
        display=HVM.UI.FitText(display,HOOK.."."..kind,limit)
    end
    phaseLayout[value]={Text=display,Kind=kind}
    return display,kind
end

local function blend(a,b,t)
    return Color(math.floor(a.r+(b.r-a.r)*t+.5),
        math.floor(a.g+(b.g-a.g)*t+.5),math.floor(a.b+(b.b-a.b)*t+.5))
end

local scores={Human={},Monster={}}
local function score_text(key,value,x,y,tint,now,animate)
    local item=scores[key]
    if item.value~=value then
        local previous=item.value
        item.value=value
        item.ends=animate and previous~=nil and now+.38 or nil
        item.direction=previous and (value>previous and 1 or -1) or 0
    elseif not animate then item.ends=nil end
    -- Always display the actual server score. Only the changed glyph is animated.
    local size,color=1,tint
    if item.ends then
        local left=math.Clamp((item.ends-now)/.38,0,1)
        if left<=0 then item.ends=nil
        else
            local wave=math.sin(math.pi*left)
            size=1+.13*wave
            color=blend(tint,item.direction>0 and TEXT or LAST,.52*left)
        end
    end
    local valueText=string.format("%02d",value)
    -- Only allocate a matrix during the brief score change; no scaling work when stable.
    if size~=1 and Matrix and Vector and cam and cam.PushModelMatrix and cam.PopModelMatrix then
        local matrix=Matrix()
        matrix:Translate(Vector(x,y,0));matrix:Scale(Vector(size,size,1))
        cam.PushModelMatrix(matrix,true)
        text(valueText,"Number",0,0,color)
        cam.PopModelMatrix()
    else text(valueText,"Number",x,y,color) end
end

local lastCueSecond,lastCueRound
local function paint()
    local state,remaining,preview=snapshot()
    if not istable(state) or not ready(state) then return end
    refresh_layout()

    local s,cx=scale,width*.5
    local y=height*.032
    local numberY,labelY=y+29*s,y+57*s
    local left,right=cx-145*s,cx+145*s
    local phase=PHASES[state.Phase] or PHASES.idle
    if state.Phase=="preparation" or state.Phase=="prep" or state.Phase=="preparing" then
        local stage=state.PrepStage or "grace"
        phase=({selection="Выбор монстров",setup="Подготовка",reveal="Распределение",grace="Фора",release="Выход монстров"})[stage] or phase
        local ply=LocalPlayer()
        local teams=HVM.Constants and HVM.Constants.Team
        if stage=="grace" and IsValid(ply) and ply.Team and teams and ply:Team()==teams.MONSTERS then phase="Логово" end
    end
    if preview then phase=phase.." · ТЕСТ" end

    local settings=(HVM.Config.Rounds or {}).HUD or {}
    local motion=settings.ReduceMotion~=true and settings.ReducedMotion~=true
    local now=RealTime and RealTime() or 0
    local seconds=nonnegative(remaining)
    local timer=string.format("%02d:%02d",math.floor(seconds/60),seconds%60)
    local active=state.Phase=="active" or state.Phase=="hunt"
    local warn=math.Clamp(tonumber(settings.WarnSeconds) or 10,0,30)
    local timeTint=active and seconds<=30 and URGENT or TEXT
    if active and warn>0 and seconds<=warn then
        -- A gentle, bounded red pulse, not a strobe or alpha flicker.
        local amount=motion and settings.TimerPulse~=false and (.50+.50*math.sin(now*math.pi*2)) or 1
        timeTint=blend(LAST_SOFT,LAST,.42+.58*amount)
        -- Reserved extension point only. No sound path or asset is played here.
        if not preview and settings.FutureTickSound==true and hook.Run
            and (lastCueSecond~=seconds or lastCueRound~=state.Round) then
            lastCueSecond,lastCueRound=seconds,state.Round
            hook.Run("HVM.RoundHUD.FutureTick",seconds)
        end
    else lastCueSecond,lastCueRound=nil,nil end

    local animate=not preview and motion and settings.ScoreAnimation~=false
    score_text("Human",nonnegative(state.HumanScore),left,numberY,HUMAN,now,animate)
    text("ЛЮДИ","Label",left,labelY,HUMAN)
    local roundNumber=nonnegative(state.Round)
    if roundNumber>0 then text("РАУНД "..roundNumber..((state.PlannedRounds or 0)>0 and " / "..state.PlannedRounds or ""),"Label",cx,y,MUTED) end
    text(timer,"Number",cx,numberY,timeTint)
    local phaseLabel,phaseKind=phase_text(phase)
    text(phaseLabel,phaseKind,cx,labelY,MUTED)
    if state.Phase=="preparation" and state.PrepStage=="selection" then
        local ply=LocalPlayer()
        if IsValid(ply) and ply:Team()==HVM.Constants.Team.HUMANS then
            text("Тренировочные постройки исчезнут перед форой","Label",cx,labelY+16*s,MUTED)
        end
    end
    score_text("Monster",nonnegative(state.MonsterScore),right,numberY,MONSTER,now,animate)
    text("МОНСТРЫ","Label",right,labelY,MONSTER)

    local lineY=math.floor(y+25*s)
    local lineHeight=math.max(1,math.floor(35*s))
    surface.SetDrawColor(DIVIDER)
    surface.DrawRect(math.floor(cx-81*s),lineY,1,lineHeight)
    surface.DrawRect(math.floor(cx+81*s),lineY,1,lineHeight)
end

local lastPaintFrame
hook.Add("HUDPaint",HOOK..".Paint",function()
    paint()
    if FrameNumber then lastPaintFrame=FrameNumber() end
end)
hook.Add("PostDrawHUD",HOOK..".Fallback",function()
    if FrameNumber and lastPaintFrame~=FrameNumber() then
        paint();lastPaintFrame=FrameNumber()
    end
end)
hook.Add("OnScreenSizeChanged",HOOK..".Resize",refresh_layout)
refresh_layout()

-- Shared native round overlays. This is presentation only, never a network
-- authority. The results and voting modules own separate panel lifetimes.
HVM.RoundUI=HVM.RoundUI or {}
local ui=HVM.RoundUI
ui.Human,ui.Monster,ui.Text,ui.Muted=HUMAN,MONSTER,TEXT,MUTED
ui.Edge=Color(134,157,174,90)
ui.Dark=Color(12,21,29,220)

function ui.Config()
    return HVM.Config and HVM.Config.Rounds or {}
end
function ui.Reduced()
    local cfg=ui.Config().HUD or {}
    return cfg.ReduceMotion==true or cfg.ReducedMotion==true
end
function ui.TeamColor(key)
    if key=="humans" then return HUMAN end
    if key=="monsters" then return MONSTER end
    return MUTED
end
function ui.IsDuty(ply)
    local duty=HVM.AdminDuty
    return duty and ((duty.IsAdministrative and duty.IsAdministrative(ply))
        or (duty.IsSuspended and duty.IsSuspended(ply)))==true
end
function ui.CanUse(phase)
    local ply=LocalPlayer()
    if ui.Config().Enabled~=true or not IsValid(ply) or ui.IsDuty(ply) then return false end
    local state=HVM.Round and HVM.Round.GetState and HVM.Round.GetState()
    return istable(state) and state.Phase==phase
end
function ui.Blocked()
    return (HVM.TeamPicker and (HVM.TeamPicker.IsOpen or HVM.TeamPicker.QueueOpen))
        or (HVM.Scoreboard and IsValid(HVM.Scoreboard.Frame))
        or (HVM.Chat and HVM.Chat.IsOpen)
        or (HVM.Onboarding and HVM.Onboarding.ManualOpen and IsValid(HVM.Onboarding.Frame))
        or sam_menu_visible()
        or (gui.IsGameUIVisible and gui.IsGameUIVisible()) or false
end

function ui.Number(value)
    local n=tonumber(value)
    if not n or n~=n or n<0 or n>=math.huge then return end
    return math.min(4294967295,math.floor(n))
end
function ui.Time(value)
    local n=ui.Number(value)
    if not n then return "—" end
    return string.format("%02d:%02d",math.floor(n/60),n%60)
end
function ui.SafeText(value,fallback)
    if type(value)~="string" then return fallback or "—" end
    value=value:gsub("[%z\1-\31\127]","")
    if value=="" then return fallback or "—" end
    if utf8 and utf8.len then
        local count=utf8.len(value)
        if not count then return fallback or "—" end
        if count>96 and utf8.sub then value=utf8.sub(value,1,96) end
    elseif #value>288 then value=value:sub(1,288) end
    return value
end

local overlayScale
local overlayFonts={
    Winner={66,400,"Russo One"}, Heading={33,400,"Russo One"},
    Metric={48,400,"Russo One"}, MapTitle={30,400,"Russo One"},
    Subhead={23,400,"Russo One"}, Body={18,600,"PT Sans"},
    Small={15,500,"PT Sans"}, Tiny={13,700,"PT Sans"}, Button={17,700,"PT Sans"},
    ResultMeta={18,700,"PT Sans"}, ResultLabel={17,700,"PT Sans"},
}
function ui.Font(kind) return "HVM.RoundOverlay."..kind end
function ui.LayoutScale()
    local s=math.Clamp(math.min(ScrH()/900,ScrW()/1180),.55,1.42)
    if s~=overlayScale then
        overlayScale=s
        for key,f in pairs(overlayFonts) do
            surface.CreateFont(ui.Font(key),{font=f[3],size=math.floor(f[1]*s+.5),
                weight=f[2],extended=true,antialias=true})
        end
    end
    return s
end
function ui.Fit(value,kind,width)
    local text=ui.SafeText(value)
    if HVM.UI and HVM.UI.FitText then return HVM.UI.FitText(text,ui.Font(kind),math.max(10,width)) end
    return text
end
function ui.Tint(color,alpha)
    if alpha==nil or alpha>=1 then return color end
    return Color(color.r,color.g,color.b,math.floor(255*math.Clamp(alpha,0,1)))
end

-- Only round overlays use a single clean matte tint. The gameplay HUD is
-- unchanged when this full-screen presentation is not visible.
function ui.Backdrop(w,h)
    surface.SetDrawColor(11,19,27,239)
    surface.DrawRect(0,0,w,h)
end
local overlayFrame,overlayActive
function ui.IsOverlayActive()
    local current=FrameNumber and FrameNumber()
    if current and current==overlayFrame then return overlayActive end
    overlayFrame=current
    local f,phase=ui.ResultFrame,"finished"
    if not IsValid(f) or f.HVMRoundVisible~=true then f,phase=ui.VoteFrame,"mapvote" end
    overlayActive=IsValid(f) and f.HVMRoundVisible==true and f.Data
        and type(f.Data.EndsAt)=="number" and CurTime()<f.Data.EndsAt
        and not ui.Blocked() and ui.CanUse(phase) or false
    if not overlayActive and ui.ResultPendingVisible then overlayActive=ui.ResultPendingVisible()==true end
    return overlayActive
end
local HIDDEN_STOCK={CHudHealth=true,CHudBattery=true,CHudAmmo=true,CHudSecondaryAmmo=true,
    CHudWeaponSelection=true,CHudCrosshair=true,CHudHistory=true,CHudDamageIndicator=true,
    CHudPoisonDamageIndicator=true,CHudSuitPower=true,CHudHintDisplay=true,CHudChat=true}
hook.Add("HUDShouldDraw","HVM.RoundOverlay.Stock",function(name)
    if HIDDEN_STOCK[name] and ui.IsOverlayActive() then return false end
end)
hook.Add("PreDrawViewModel","HVM.RoundOverlay.HideViewModel",function()
    if ui.IsOverlayActive() then return true end
end)
hook.Add("PreDrawPlayerHands","HVM.RoundOverlay.HideHands",function()
    if ui.IsOverlayActive() then return true end
end)
function ui.CreateFrame()
    local frame=vgui.Create("DFrame")
    frame:SetTitle("");frame:ShowCloseButton(false);frame:SetDraggable(false)
    frame:SetSizable(false);frame:SetDeleteOnClose(true);frame:SetPos(0,0)
    frame:SetSize(ScrW(),ScrH());frame:SetKeyboardInputEnabled(false)
    frame:SetMouseInputEnabled(false);frame:SetVisible(false)
    frame.HVMRoundVisible=false
    return frame
end
function ui.Visibility(frame,show)
    if not IsValid(frame) or frame.HVMRoundVisible==show then return end
    frame.HVMRoundVisible=show;overlayFrame=nil
    frame:SetVisible(show)
    if show then frame:MakePopup() end
    -- Popup mouse input only, no interception of native chat/keyboard binds.
    frame:SetKeyboardInputEnabled(false);frame:SetMouseInputEnabled(show)
end
function ui.Remove(frame)
    if not IsValid(frame) then return end
    overlayFrame=nil
    frame:SetMouseInputEnabled(false);frame:SetKeyboardInputEnabled(false)
    frame:Remove()
    -- Do not toggle the global screen clicker: another HVM panel may own it.
end
-- Steam avatars are bound to the authoritative SteamID64 snapshot, never to
-- a current player entity, class material or generated spawnicon. Bots and
-- invalid IDs have no native avatar and use the neutral initial instead.
local function steam_avatar_id(id)
    return type(id)=="string" and #id==17 and id:match("^%d+$")~=nil
        and id>"76561197960265728" and id<="76561202255233023"
end
-- Bind once per identity. Steam handles asynchronous image arrival itself.
function ui.SyncSteamAvatar(parent,previous,id,geometry,size)
    if not steam_avatar_id(id) then
        if IsValid(previous) then previous:Remove() end
        geometry.Avatar=nil
        return
    end
    if IsValid(previous) and previous.HVMSteamID~=id then previous:Remove();previous=nil end
    if not IsValid(previous) then
        previous=vgui.Create("AvatarImage",parent)
        if not IsValid(previous) then return end
        previous:SetMouseInputEnabled(false);previous:SetKeyboardInputEnabled(false)
        previous:SetPaintedManually(true)
        if not previous.SetSteamID or not pcall(previous.SetSteamID,previous,id,size or 64) then
            previous:Remove();return
        end
        previous.HVMSteamID=id
    end
    if previous.HVMAvatarX~=geometry.X or previous.HVMAvatarY~=geometry.Y then
        previous:SetPos(geometry.X,geometry.Y)
        previous.HVMAvatarX,previous.HVMAvatarY=geometry.X,geometry.Y
    end
    if previous.HVMAvatarSize~=geometry.Size then
        previous:SetSize(geometry.Size,geometry.Size);previous.HVMAvatarSize=geometry.Size
    end
    geometry.Avatar=previous
    return previous
end
function ui.Circle(cx,cy,r)
    local poly={}
    for i=0,27 do
        local a=math.pi*2*i/28
        local x,y=math.cos(a),math.sin(a)
        poly[#poly+1]={x=cx+x*r,y=cy+y*r,u=(x+1)*.5,v=(y+1)*.5}
    end
    return poly
end
function ui.PortraitGeometry(x,y,r,name)
    local radius=math.max(1,r-2)
    local size=math.max(2,math.floor(radius*2+.5))
    local ax,ay=math.floor(x-size/2+.5),math.floor(y-size/2+.5)
    local initial=utf8 and utf8.sub and utf8.sub(ui.SafeText(name),1,1) or "?"
    return {Ring=ui.Circle(x,y,r),Inner=ui.Circle(ax+size/2,ay+size/2,size/2),
        X=ax,Y=ay,Size=size,CX=x,CY=y,Initial=initial~="" and initial or "?"}
end
function ui.DrawPortrait(geometry,color,alpha)
    if not geometry or alpha<=0 then return end
    local opacity=math.floor(255*alpha+.5)
    draw.NoTexture();surface.SetDrawColor(color.r,color.g,color.b,opacity)
    surface.DrawPoly(geometry.Ring)
    local avatar=geometry.Avatar
    local x1,y1,x2,y2
    if IsValid(avatar) then
        local x,y=avatar:LocalToScreen(0,0)
        x1,y1=math.max(0,math.floor(x)),math.max(0,math.floor(y))
        x2,y2=math.min(ScrW(),math.ceil(x+geometry.Size)),math.min(ScrH(),math.ceil(y+geometry.Size))
    end
    local masked=IsValid(avatar) and x2>x1 and y2>y1
    if masked then
        -- Clear only the avatar rectangle, not the full stencil buffer for
        -- every voter. The native panel is manually painted inside this mask.
        if render.ClearStencilBufferRectangle then render.ClearStencilBufferRectangle(x1,y1,x2,y2,0)
        else render.ClearStencil() end
        render.SetStencilEnable(true)
        render.SetStencilWriteMask(255);render.SetStencilTestMask(255)
        render.SetStencilReferenceValue(1)
        render.SetStencilCompareFunction(STENCIL_ALWAYS)
        render.SetStencilPassOperation(STENCIL_REPLACE)
        render.SetStencilFailOperation(STENCIL_KEEP);render.SetStencilZFailOperation(STENCIL_KEEP)
    end
    draw.NoTexture();surface.SetDrawColor(19,31,42,opacity)
    surface.DrawPoly(geometry.Inner)
    if masked then
        render.SetStencilCompareFunction(STENCIL_EQUAL);render.SetStencilPassOperation(STENCIL_KEEP)
        if avatar.HVMAvatarAlpha~=opacity then avatar:SetAlpha(opacity);avatar.HVMAvatarAlpha=opacity end
        local ok=pcall(avatar.PaintManual,avatar)
        render.SetStencilEnable(false)
        if render.ClearStencilBufferRectangle then render.ClearStencilBufferRectangle(x1,y1,x2,y2,0) end
        if ok then return end
        avatar:Remove();geometry.Avatar=nil
    end
    draw.SimpleText(geometry.Initial or "?",ui.Font("Small"),geometry.CX,geometry.CY,
        Color(232,239,244,opacity),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
end
