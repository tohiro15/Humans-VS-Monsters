-- Fallback only when the map author has no safe den. The server still owns
-- all actual control and damage locks; this overlay is not an authority.
local round=HVM.Round
local lockedAngle
local function waiting()
    local ply=LocalPlayer()
    return IsValid(ply) and (ply:Team()==HVM.Constants.Team.MONSTERS or ply:Team()==TEAM_SPECTATOR and (ply:GetNW2String("HVM.Round.Status","")=="waiting_monster" or ply:GetNW2String("HVM.Round.Status","")=="selecting_monster" or ply:GetNW2String("HVM.Round.Status","")=="waiting_human"))
        and not HVM.Teams.IsAdministrativeTeam(ply:Team())
        and round.GetState().Phase==round.Phase.PREPARATION
        and ply:GetNW2Bool("HVM.Round.HuntLocked",false)
        and ply:GetNW2Bool("HVM.Round.Blackout",false)
end
local function queued()
    local ply=LocalPlayer()
    if not IsValid(ply) or ply:Team()~=TEAM_UNASSIGNED and not (ply:Team()==TEAM_SPECTATOR and ply:GetNW2Bool("HVM.Round.Declined",false))
        or (HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant(ply)) then return false end
    local p=round.GetState().Phase
    return (p==round.Phase.PREPARATION or p==round.Phase.ACTIVE or p==round.Phase.FINISHED or p==round.Phase.MAPVOTE)
        and not ply:GetNW2Bool("HVM.Round.Participant",false)
end
local observerText=Color(232,237,245)
local observerMuted=Color(147,161,182)
local observerBack=Color(15,24,34,238)
local observerBorder=Color(50,65,84,230)
local observerInset=Color(8,15,24,220)
local observerKey=Color(34,48,64,245)
local observerAccent=Color(135,191,250)
local observerHuman=Color(135,191,250)
local observerMonster=Color(245,122,124)
local clockSecond,clockText
local function observer_clock(state)
    local remain=math.ceil(round.GetRemaining(state))
    if clockSecond~=remain then
        clockSecond,clockText=remain,string.format("%02d:%02d",math.floor(remain/60),remain%60)
    end
    return clockText
end
local function observer_visible()
    return not (HVM.TeamPicker and HVM.TeamPicker.IsOpen)
        and not (HVM.Scoreboard and IsValid(HVM.Scoreboard.Frame))
        and not (HVM.Profile and HVM.Profile.IsOpen and HVM.Profile.IsOpen())
        and not (HVM.Chat and HVM.Chat.IsOpen)
        and not (HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive())
        and not (gui and gui.IsGameUIVisible and gui.IsGameUIVisible())
end
-- Attack commands remain masked in CreateMove and on the server. A single
-- one-bit spectator-only request selects direction, not a client target.
local OBSERVER_CYCLE="HVM.Round.ObserverCycleV2"
local selected
local nextCycle=0
local function free_input(ply)
    return round.IsClientFreeObserver(ply) and not round.IsRestricted(ply)
        and not (HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant(ply)) and observer_visible()
end
local function visible_target(data)
    local ply=data.Ply
    if not IsValid(ply) or not ply:IsPlayer() or ply:UserID()~=data.UserID or not ply:Alive()
        or ply:Team()~=data.Team or not ply:GetNW2Bool("HVM.Round.Participant",false)
        or round.IsRestricted(ply) or (HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant(ply))
        or ply.sam_get_nwvar and ply:sam_get_nwvar("cloaked",false)==true then return false end
    local status=ply:GetNW2String("HVM.Round.Status","")
    return status=="alive" or status=="downed"
end
if net and net.Receive then
    net.Receive("HVM.Round.ObserverCycleV1",function() end)
    net.Receive(OBSERVER_CYCLE,function()
        local roundNumber,revision=net.ReadUInt(31),net.ReadUInt(31)
        local ply,uid,team,level=net.ReadEntity(),net.ReadUInt(32),net.ReadUInt(8),net.ReadUInt(7)
        local classID,name=net.ReadString(),net.ReadString()
        local state=round.GetState()
        if roundNumber~=state.Round or revision~=state.Revision or not round.IsClientFreeObserver(LocalPlayer()) then return end
        local human=team==HVM.Constants.Team.HUMANS
        if not human and team~=HVM.Constants.Team.MONSTERS then return end
        local data={Ply=ply,UserID=uid,Team=team,Round=roundNumber,Revision=revision,Until=RealTime()+3,
            Name=name:gsub("%c"," "),Level=level<=100 and tostring(level) or "—",Color=human and observerHuman or observerMonster}
        if not visible_target(data) then selected=nil;return end
        local class=HVM.Classes and HVM.Classes.Get(classID)
        local faction=human and "ЧЕЛОВЕК" or "МОНСТР"
        data.Role=faction..(class and class.Team==team and ("  ·  "..class.Name) or "")
        selected=data
    end)
end
hook.Add("PlayerBindPress","HVM.Round.ObserverCycle",function(ply,bind,pressed)
    if ply~=LocalPlayer() or not free_input(ply) then return end
    if input and input.TranslateAlias then bind=input.TranslateAlias(bind) or bind end
    bind=string.lower(string.Trim(bind))
    if bind~="+attack" and bind~="+attack2" then return end
    if pressed and RealTime()>=nextCycle then
        nextCycle=RealTime()+.35
        net.Start(OBSERVER_CYCLE);net.WriteBool(bind=="+attack");net.SendToServer()
    end
    return true
end)
local controlLayout={}
local controlSpecs={
    {key="WASD",label="ПОЛЁТ",width=58,labelWidth=54},
    {key="ЛКМ / ПКМ",label="К ИГРОКУ",width=86,labelWidth=78},
    {key="M",label="КЛАСС",width=32,labelWidth=54}
}
local function fit_observer(text,font,w)
    return HVM.UI and HVM.UI.FitText and HVM.UI.FitText(text,font,math.max(w,1)) or text
end
local function control_strip(x,y,w)
    local gap=10
    if controlLayout.width~=w then
        local cell=(w-gap*(#controlSpecs-1))/#controlSpecs
        controlLayout.width,controlLayout.cell=w,cell
        for i,spec in ipairs(controlSpecs) do
            local keyWidth=math.min(spec.width,math.max(25,cell*.53))
            local label=fit_observer(spec.label,"HVM.UI.Body",cell-keyWidth-24)
            local labelWidth=math.min(spec.labelWidth,math.max(1,cell-keyWidth-24))
            if surface.GetTextSize and surface.SetFont then
                surface.SetFont("HVM.UI.Body")
                labelWidth=surface.GetTextSize(label)
            end
            controlLayout[i]={Width=keyWidth,Key=fit_observer(spec.key,"HVM.UI.Small",keyWidth-8),
                Label=label,Offset=math.max(6,(cell-keyWidth-8-labelWidth)/2)}
        end
    end
    for i,control in ipairs(controlLayout) do
        local cx=x+(i-1)*(controlLayout.cell+gap)
        -- Three separate shortcut cards with equal gaps. Each key and its
        -- label are centered as a pair, not lost in one continuous strip.
        draw.RoundedBox(6,cx,y,controlLayout.cell,34,observerBorder)
        draw.RoundedBox(5,cx+1,y+1,controlLayout.cell-2,32,observerInset)
        local kx=cx+control.Offset
        draw.RoundedBox(4,kx,y+4,control.Width,26,observerKey)
        draw.SimpleText(control.Key,"HVM.UI.Small",kx+control.Width/2,y+17,observerText,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        draw.SimpleText(control.Label,"HVM.UI.Body",kx+control.Width+8,y+17,observerText,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
    end
end
local function observer_hud(ply,state)
    local cfg=HVM.Config.Rounds or {}
    if cfg.Enabled~=true or not IsValid(ply) or ply:Team()~=TEAM_SPECTATOR
        or (HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant(ply)) or round.IsRestricted(ply)
        or ply:GetNW2Bool("HVM.Round.Blackout",false) then selected=nil;return false end
    local free=round.IsClientFreeObserver(ply)
    local phase=state.Phase
    local final=phase==round.Phase.FINISHED or phase==round.Phase.MAPVOTE
    if not free then selected=nil end
    if not free and not final then return false end
    if selected and (selected.Round~=state.Round or selected.Revision~=state.Revision
        or RealTime()>=selected.Until or not visible_target(selected)) then selected=nil end
    -- Final spectator mode is fixed. Never advertise movement controls there,
    -- or cover the real results/ballot panel when it is available.
    if not observer_visible() then return true end
    local sw,sh=ScrW(),ScrH()
    local width=math.min(628,sw-32)
    local height=free and 131 or 90
    local x,y=(sw-width)/2,sh-height-22
    local timerWidth=math.min(176,math.floor(width*.34))
    local timerX=x+width-timerWidth-9
    local accent=selected and selected.Color or observerAccent
    draw.RoundedBox(10,x,y,width,height,observerBorder)
    draw.RoundedBox(9,x+1,y+1,width-2,height-2,observerBack)
    draw.RoundedBox(3,x+1,y+12,3,62,accent)
    draw.SimpleText("НАБЛЮДЕНИЕ","HVM.UI.Small",x+15,y+16,observerMuted,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
    if free and selected then
        local labelWidth=timerX-x-72
        if selected.Width~=labelWidth then
            selected.Width=labelWidth
            selected.NameText=fit_observer(selected.Name,"HVM.UI.Heading",labelWidth)
            selected.RoleText=fit_observer(selected.Role,"HVM.UI.Small",labelWidth)
        end
        draw.RoundedBox(6,x+15,y+29,42,44,accent)
        draw.RoundedBox(5,x+16,y+30,40,42,observerInset)
        draw.SimpleText(selected.Level,"HVM.UI.Heading",x+36,y+47,accent,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        draw.SimpleText("УР.","HVM.UI.Small",x+36,y+65,observerMuted,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        draw.SimpleText(selected.NameText,"HVM.UI.Heading",x+65,y+42,observerText,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        draw.SimpleText(selected.RoleText,"HVM.UI.Small",x+65,y+65,accent,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
    else
        local label=free and "Свободный полёт" or phase==round.Phase.FINISHED and "Итоги раунда" or "Голосование за карту"
        local description=free and "Перелетайте к участникам охоты" or phase==round.Phase.FINISHED and "M — класс человека" or "Ожидайте следующую карту"
        draw.SimpleText(label,"HVM.UI.Heading",x+15,y+42,observerText,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        draw.SimpleText(description,"HVM.UI.Small",x+15,y+65,observerMuted,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
    end
    -- A distinct, compact time inset rather than another centered sentence
    -- in the identity/control block. The published phase deadline is used.
    draw.RoundedBox(7,timerX,y+9,timerWidth,69,observerInset)
    draw.SimpleText(free and "ДО КОНЦА ОХОТЫ" or "ДО ЗАВЕРШЕНИЯ","HVM.UI.Small",
        timerX+timerWidth/2,y+27,observerMuted,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    draw.SimpleText(observer_clock(state),"HVM.UI.Title",timerX+timerWidth/2,y+52,observerText,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    if free then control_strip(x+9,y+86,width-18) end
    return true
end
hook.Add("PostDrawHUD","HVM.Round.DenFallback",function()
    local ply=LocalPlayer()
    if observer_hud(ply,round.GetState()) then return end
    local den,late=waiting(),queued()
    if not den and not late then return end
    surface.SetDrawColor(5,8,13,255)
    surface.DrawRect(0,0,ScrW(),ScrH())
    -- Keep the opaque blackout during assignment/reveal, but never render
    -- the waiting caption underneath the separate full-screen class picker.
    if den then
        local ply=LocalPlayer()
        local picker=HVM.TeamPicker
        if ply:GetNW2String("HVM.Round.Status","")=="selecting_monster"
            or picker and picker.IsAssignedOpen and picker.IsAssignedOpen() then return end
    end
    local remain=math.ceil(round.GetRemaining())
    local declined=late and LocalPlayer():GetNW2Bool("HVM.Round.Declined",false)
    local stage=round.GetPreparationStage(round.GetState())
    local title=den and (stage=="selection" and "ОЖИДАНИЕ РАСПРЕДЕЛЕНИЯ РОЛЕЙ" or (stage=="setup" or stage=="reveal") and "ПОДГОТОВКА" or stage=="release" and "МОНСТРЫ ВЫХОДЯТ" or "ОХОТА СКОРО НАЧНЁТСЯ") or declined and "НАЗНАЧЕНИЕ ПЕРЕДАНО" or "РАУНД УЖЕ ИДЁТ"
    draw.SimpleText(title,"HVM.UI.Title",ScrW()/2,ScrH()/2-50,Color(232,237,245),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    local clock=den and tostring(remain) or string.format("%02d:%02d",math.floor(remain/60),remain%60)
    draw.SimpleText(clock,"HVM.UI.Title",ScrW()/2,ScrH()/2+5,Color(233,118,100),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    local accepted=HVM.TeamPicker and HVM.TeamPicker.AcceptedClass
    local acceptedClass=den and accepted and HVM.Classes.Get(accepted)
    draw.SimpleText(acceptedClass and ("Роль закреплена: "..acceptedClass.Name) or den and "Дождитесь открытия охоты" or declined and "Выберите класс на следующей разминке" or "Выбор класса откроется перед следующим раундом",
        "HVM.UI.Body",ScrW()/2,ScrH()/2+58,Color(147,161,182),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
end)
-- Stop raw mouse input and usercmd prediction locally, in addition to the
-- authoritative server. VGUI clicks/keyboard navigation are not usercmds.
local function lock_state(ply)
    local blocked,look=round.GetClientInputLock(ply)
    if not look then lockedAngle=nil end
    if look then
        lockedAngle=lockedAngle or ply:EyeAngles()
        if ply:GetNW2Bool("HVM.Round.HuntLocked",false) and ply.GetNW2Angle then
            lockedAngle=ply:GetNW2Angle("HVM.Round.LockAngle",lockedAngle)
        end
    end
    return blocked,look
end
local function lock_command(ply,cmd)
    if round.ApplyRestriction(ply,cmd) then return end
    if round.IsClientFreeObserver(ply) or round.IsClientHumanRelease(ply) then round.ClearObserverActions(cmd);lockedAngle=nil;return end
    local blocked,look=lock_state(ply)
    if not blocked then return end
    if ply:Team()==TEAM_SPECTATOR and not look then
        -- Attack keys are server-authorized ally cycling requests, never
        -- firing from this observer. Do not remove that protocol clientside.
        cmd:SetButtons(bit.band(cmd:GetButtons(),bit.bor(IN_ATTACK,IN_ATTACK2)))
        cmd:ClearMovement()
        if cmd.SetImpulse then cmd:SetImpulse(0) end
        return
    end
    round.ClearLockedCommand(cmd,look and lockedAngle or nil)
end
hook.Add("CreateMove","HVM.Round.DenPrediction",function(cmd) lock_command(LocalPlayer(),cmd) end)
hook.Add("StartCommand","HVM.Round.LockedPrediction",function(ply,cmd)
    if ply==LocalPlayer() then lock_command(ply,cmd) end
end)
hook.Add("InputMouseApply","HVM.Round.LockedView",function(cmd)
    local _,look=lock_state(LocalPlayer())
    if look then cmd:SetViewAngles(lockedAngle);return true end
end)
local function lock_move(ply,mv)
    if ply~=LocalPlayer() then return end
    local blocked,look=round.GetClientInputLock(ply)
    if blocked and (ply:Team()~=TEAM_SPECTATOR or look) then round.ClearLockedMove(mv) end
end
hook.Add("SetupMove","HVM.Round.LockedPrediction",lock_move)
hook.Add("FinishMove","HVM.Round.LockedPrediction",lock_move)

-- Marker snapshots are event-driven. Ground traces happen once per new
-- server snapshot, never in HUDPaint/render hooks.
local markers={}
local nearby={}
local nextNearby=0
local ring,ringFill={},{}
for i=0,23 do
    local a,b=i*math.pi/12,(i+1)*math.pi/12
    local ax,ay,bx,by=100*math.cos(a),100*math.sin(a),100*math.cos(b),100*math.sin(b)
    ring[#ring+1]={{x=ax,y=ay},{x=bx,y=by},{x=bx*.87,y=by*.87},{x=ax*.87,y=ay*.87}}
    ringFill[#ringFill+1]={x=ax*.87,y=ay*.87}
end
if net then net.Receive("HVM.Round.MonsterMarkersV1",function()
    local count=net.ReadUInt(7)
    if count>64 then return end
    local points={}
    for i=1,count do
        local pos=net.ReadVector()
        local ground=pos
        if util and util.TraceLine then
            local hit=util.TraceLine({start=pos+Vector(0,0,24),endpos=pos-Vector(0,0,256),mask=MASK_SOLID_BRUSHONLY})
            if hit and hit.Hit and not hit.StartSolid and hit.HitNormal and hit.HitNormal.z>.5 then ground=hit.HitPos end
        end
        points[i]={Pos=pos,Ground=ground+Vector(0,0,2),Label=pos+Vector(0,0,48)}
    end
    markers=points;nearby={};nextNearby=0
end) end
local function marker_viewer()
    local ply=LocalPlayer()
    if not IsValid(ply) or ply:Team()~=HVM.Constants.Team.HUMANS or not ply:Alive()
        then return end
    local stage=round.GetPreparationStage(round.GetState())
    if stage~="grace" and stage~="release" then return end
    return ply
end
local groundAngle
hook.Add("PostDrawTranslucentRenderables","HVM.Round.MonsterGroundMarkers",function(depth,skybox,sky3D)
    if depth or skybox or sky3D or #markers==0 then return end
    local ply=marker_viewer()
    if not ply then return end
    -- Depth is normal 3D depth: no IgnoreZ or world render state changes.
    local reduced=HVM.Config.UI and HVM.Config.UI.ReducedMotion==true
    -- A repeating eased breath, with a subtle filled warning area and a
    -- brighter perimeter. Fixed-size geometry is reused per marker.
    local pulse=reduced and .5 or .5+.5*math.sin(RealTime()*math.pi*1.3)
    local radius=45+14*pulse
    local origin=ply:GetPos()
    groundAngle=groundAngle or Angle(0,0,0)
    -- Refresh nearest 12 at 4 Hz, not authored order and not per-frame.
    if RealTime()>=nextNearby then
        nextNearby=RealTime()+.25
        local candidates={}
        for i,point in ipairs(markers) do
            local distance=origin:DistToSqr(point.Ground)
            if distance<2400*2400 then candidates[#candidates+1]={Point=point,Distance=distance,Index=i} end
        end
        table.sort(candidates,function(a,b)return a.Distance==b.Distance and a.Index<b.Index or a.Distance<b.Distance end)
        nearby={};for i=1,math.min(12,#candidates) do nearby[i]=candidates[i].Point end
    end
    for _,point in ipairs(nearby) do
        cam.Start3D2D(point.Ground,groundAngle,radius/100)
        draw.NoTexture()
        surface.SetDrawColor(235,47,63,math.floor(12+28*pulse))
        surface.DrawPoly(ringFill)
        surface.SetDrawColor(235,65,76,math.floor(130+100*pulse))
        for _,quad in ipairs(ring) do surface.DrawPoly(quad) end
        cam.End3D2D()
    end
end)
local markerIconColor=Color(235,53,66,235)
local markerNameColor=Color(238,80,74)
local markerDistanceColor=Color(233,224,225)
hook.Add("HUDPaint","HVM.Round.MonsterMarkers",function()
    local ply=marker_viewer()
    if not ply then return end
    local origin=ply:GetPos()
    for _,point in ipairs(markers) do
        local screen=point.Label:ToScreen()
        if screen.visible and screen.x>=36 and screen.x<=ScrW()-36 and screen.y>=40 and screen.y<=ScrH()-32 then
            local x,y=screen.x,screen.y
            local meters=math.floor(round.UnitsToMeters(math.sqrt(origin:DistToSqr(point.Pos)))+.5)
            local ui=HVM.UI
            if ui and ui.DrawMonsterRevealIcon then ui.DrawMonsterRevealIcon(x-15,y-15,30,markerIconColor) end
            if point.Meters~=meters then point.Meters=meters;point.DistanceLabel=meters.." м" end
            draw.SimpleText("Монстр","HVM.UI.Small",x,y-26,markerNameColor,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
            draw.SimpleText(point.DistanceLabel,"HVM.UI.Small",x,y+25,markerDistanceColor,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        end
    end
end)
