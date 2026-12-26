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
hook.Add("PostDrawHUD","HVM.Round.DenFallback",function()
    local ply=LocalPlayer()
    if round.IsClientFreeObserver(ply) then
        local picker=HVM.TeamPicker
        if not (picker and picker.IsOpen) and not (HVM.Scoreboard and IsValid(HVM.Scoreboard.Frame)) then
            draw.SimpleText("Наблюдатель · До следующего раунда","HVM.UI.Body",ScrW()/2,ScrH()-85,Color(232,237,245),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
            draw.SimpleText("WASD — полёт, мышь — обзор","HVM.UI.Small",ScrW()/2,ScrH()-60,Color(147,161,182),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        end
        return
    end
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
local ring={}
for i=0,23 do
    local a,b=i*math.pi/12,(i+1)*math.pi/12
    local ax,ay,bx,by=100*math.cos(a),100*math.sin(a),100*math.cos(b),100*math.sin(b)
    ring[#ring+1]={{x=ax,y=ay},{x=bx,y=by},{x=bx*.87,y=by*.87},{x=ax*.87,y=ay*.87}}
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
        points[i]={Pos=pos,Ground=ground+Vector(0,0,2)}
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
    local pulse=.5+.5*math.sin(RealTime()*math.pi*1.6)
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
        draw.NoTexture();surface.SetDrawColor(235,47,63,math.floor(100+110*pulse))
        for _,quad in ipairs(ring) do surface.DrawPoly(quad) end
        cam.End3D2D()
    end
end)
hook.Add("HUDPaint","HVM.Round.MonsterMarkers",function()
    local ply=marker_viewer()
    if not ply then return end
    local origin=ply:GetPos()
    for _,point in ipairs(markers) do
        local screen=(point.Pos+Vector(0,0,48)):ToScreen()
        if screen.visible and screen.x>=36 and screen.x<=ScrW()-36 and screen.y>=40 and screen.y<=ScrH()-32 then
            local x,y=screen.x,screen.y
            local meters=math.floor(round.UnitsToMeters(math.sqrt(origin:DistToSqr(point.Pos)))+.5)
            local ui=HVM.UI
            if ui and ui.DrawMonsterRevealIcon then ui.DrawMonsterRevealIcon(x-15,y-15,30,Color(235,53,66,235)) end
            draw.SimpleText("Монстр","HVM.UI.Small",x,y-26,Color(238,80,74),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
            draw.SimpleText(meters.." м","HVM.UI.Small",x,y+25,Color(233,224,225),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        end
    end
end)
