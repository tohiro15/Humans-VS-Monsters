-- Round MVP downed HUD and predicted crawl. No client-authoritative actions.
if not CLIENT then return end
local KEY="HVM.Round."
local HUMAN=HVM.Constants.Team.HUMANS
local function config()
    return (HVM.Config.Rounds or {}).Downed or {}
end
local function active()
    local rounds=HVM.Config.Rounds or {}
    if rounds.Enabled~=true or config().Enabled~=true or not HVM.Round or not HVM.Round.GetState then return false end
    local snapshot=HVM.Round.GetState()
    return snapshot and snapshot.Phase=="active"
end
local function downed(ply)
    return active() and IsValid(ply) and ply:Alive() and ply:Team()==HUMAN
        and ply:GetNW2Bool(KEY.."Downed",false)
end
-- Local presentation only. Never move the player or alter attack/crawl
-- origin. A trace is recomputed from the current real eye every CalcView.
local camera={blend=0,clearance=1}
local cameraMins,cameraMaxs=Vector(-6,-6,-6),Vector(6,6,6)
local cameraLift=Vector(0,0,20)
-- Trace filters return true to hit an entity. Players and actual owned
-- monster bodies may pass through this cosmetic camera; other NPCs, doors,
-- world geometry and physics props still block its full hull.
local function camera_filter(ent)
    if not IsValid(ent) then return true end
    if ent:IsPlayer() then return false end
    if ent:IsNPC() or ent:IsNextBot() then
        local owner=HVM.Monsters.ResolvePlayer(ent)
        if IsValid(owner) and owner:Team()==HVM.Constants.Team.MONSTERS
            and HVM.Monsters.GetBody(owner)==ent then return false end
    end
    return true
end
local cameraTrace={mins=cameraMins,maxs=cameraMaxs,filter=camera_filter,mask=MASK_SOLID}

local function reset_camera()
    camera.ply,camera.at=nil,nil
    camera.blend,camera.clearance=0,1
end
hook.Add("CalcView","HVM.Round.DownedCamera",function(ply,origin,angles,fov,znear,zfar)
    if ply~=LocalPlayer() or not active() or not IsValid(ply) or not ply:Alive()
        or ply:Team()~=HUMAN or ply:InVehicle()
        or not ply:GetNW2Bool(KEY.."Participant",false)
        or HVM.Round.IsRestricted(ply)
        or (HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant(ply))
        or (HVM.TeamPicker and HVM.TeamPicker.IsOpen)
        or (HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive())
        or IsValid(HVM.Monsters.GetBody(ply)) then reset_camera();return end
    local isDown=downed(ply)
    local now=RealTime()
    if camera.ply~=ply then reset_camera();camera.ply,camera.at=ply,now end
    local dt=math.Clamp(now-(camera.at or now),0,.1)
    camera.at=now
    -- A bounded reversible blend, rather than snapping when the NW state
    -- changes. The same trace clamps both outward and return transitions.
    camera.blend=math.Clamp(camera.blend+(isDown and dt/.28 or -dt/.23),0,1)
    if camera.blend<=0 then camera.clearance=1;return end
    local t=camera.blend
    local ease=t*t*(3-2*t)
    local offset=(-angles:Forward()*106+cameraLift)*ease
    cameraTrace.start,cameraTrace.endpos=origin,origin+offset
    local trace=util.TraceHull(cameraTrace)
    local allowed=(trace.StartSolid or trace.AllSolid) and 0 or math.Clamp(trace.Fraction or (trace.Hit and 0 or 1),0,1)
    -- Avoid crossing a newly encountered wall. Recover smoothly when the
    -- obstruction disappears; the current trace can always cut it shorter.
    camera.clearance=math.min(allowed,camera.clearance+dt*4)
    local distance=offset:Length()*camera.clearance
    if distance<1 then return end
    return {origin=origin+offset*camera.clearance,angles=angles,fov=fov,
        znear=znear,zfar=zfar,drawviewer=distance>18}
end)
-- Render suppression only; returning nil immediately restores default rendering
-- after revive/death/phase change without persistent viewmodel flags.
hook.Add("PreDrawViewModel","HVM.Round.DownedViewModel",function(_,ply)
    if ply==LocalPlayer() and downed(ply) then return true end
end)
hook.Add("PreDrawPlayerHands","HVM.Round.DownedHands",function(_,_,ply)
    if ply==LocalPlayer() and downed(ply) then return true end
end)
hook.Add("HUDShouldDraw","HVM.Round.DownedWeaponHUD",function(name)
    if (name=="CHudAmmo" or name=="CHudSecondaryAmmo" or name=="CHudWeaponSelection") and downed(LocalPlayer()) then return false end
end)
hook.Add("PlayerBindPress","HVM.Round.DownedWeaponSwitch",function(ply,bind,pressed)
    if ply~=LocalPlayer() or not pressed or not downed(ply) then return end
    if input.TranslateAlias then bind=input.TranslateAlias(bind) or bind end
    bind=string.lower(string.Trim(bind))
    if bind=="invnext" or bind=="invprev" or bind=="lastinv" or bind:match("^slot%d+$") then return true end
end)
local function can_crawl(ply)
    return downed(ply) and not (HVM.Round.GetClientInputLock and HVM.Round.GetClientInputLock(ply))
end
local function being_revived(ply)
    return ply:GetNW2Float(KEY.."BleedPausedRemaining",-1)>=0
end
local function crawl_speed() return math.Clamp(tonumber(config().CrawlSpeed) or 35,5,120) end
local function clamp_velocity(mv)
    local speed=crawl_speed()
    local v=mv:GetVelocity()
    local horizontal=math.sqrt(v.x*v.x+v.y*v.y)
    if horizontal>speed then mv:SetVelocity(Vector(v.x*speed/horizontal,v.y*speed/horizontal,v.z)) end
end
hook.Add("StartCommand","HVM.Round.DownedInput",function(ply,cmd)
    if ply~=LocalPlayer() or not can_crawl(ply) then return end
    for _,key in ipairs({IN_ATTACK,IN_ATTACK2,IN_RELOAD,IN_USE,IN_JUMP,IN_SPEED}) do cmd:RemoveKey(key) end
    cmd:AddKey(IN_DUCK)
    if being_revived(ply) then HVM.Round.BlockDownedReviveCommand(cmd) end
    if cmd.SetImpulse then cmd:SetImpulse(0) end
end)
hook.Add("SetupMove","HVM.Round.DownedCrawl",function(ply,mv)
    if ply~=LocalPlayer() or not can_crawl(ply) then return end
    local speed=crawl_speed()
    if being_revived(ply) then HVM.Round.BlockDownedReviveMove(mv,speed,ply:OnGround());return end
    mv:SetMaxSpeed(speed)
    mv:SetMaxClientSpeed(speed)
    mv:SetButtons(bit.bor(bit.band(mv:GetButtons(),bit.bnot(IN_JUMP+IN_SPEED)),IN_DUCK))
    clamp_velocity(mv)
end)
hook.Add("FinishMove","HVM.Round.DownedCrawlCap",function(ply,mv)
    if ply==LocalPlayer() and can_crawl(ply) and not being_revived(ply) then clamp_velocity(mv) end
end)

local WARM=Color(250,148,132)
local BLUE=Color(135,191,250)
local WHITE=Color(237,242,248)
local MUTED=Color(199,213,225)
local BACK=Color(15,24,34,238)
local TRACK=Color(62,78,95,220)
local DIVIDER=Color(106,128,149,90)
local INSET=Color(6,14,22,150)
local width,height,scale
local function layout()
    local w,h=ScrW(),ScrH()
    if w==width and h==height then return end
    width,height=w,h
    local s=math.Clamp(math.min(h/1080,w/560),.65,1.5)
    if scale==s then return end
    scale=s
    surface.CreateFont("HVM.Round.Downed.Title",{font="Russo One",size=math.floor(23*s+.5),weight=400,extended=true})
    surface.CreateFont("HVM.Round.Downed.Body",{font="PT Sans",size=math.floor(16*s+.5),weight=700,extended=true})
    surface.CreateFont("HVM.Round.Downed.Timer",{font="Russo One",size=math.floor(34*s+.5),weight=400,extended=true})
    surface.CreateFont("HVM.Round.Downed.Meta",{font="PT Sans",size=math.floor(13*s+.5),weight=700,extended=true})
end
local lastMode,lastSubject,shownProgress
local function bleed_remaining(ply)
    local remaining=ply:GetNW2Float(KEY.."BleedPausedRemaining",-1)
    if remaining>=0 then return remaining,true end
    return math.max(0,ply:GetNW2Float(KEY.."BleedEnd",0)-CurTime()),false
end
local function clear_motion()
    lastMode,lastSubject,shownProgress=nil,nil,nil
end
local function draw_status(mode,subject,title,detail,label,progress,accent,remaining,paused)
    layout()
    local s=scale
    local w,h=math.min(width-20,410*s),116*s
    local x,y=(width-w)/2,math.min(height*.63,height-h-18*s)
    draw.RoundedBox(9*s,x,y,w,h,BACK)
    draw.RoundedBox(3*s,x+5*s,y+12*s,4*s,h-24*s,accent)
    local left=x+19*s
    draw.SimpleText(title,"HVM.Round.Downed.Title",left,y+18*s,WHITE,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
    draw.SimpleText(detail,"HVM.Round.Downed.Body",left,y+45*s,MUTED,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
    if remaining~=nil then
        local seconds=math.max(0,math.ceil(remaining))
        local right=x+w-18*s
        local time=string.format("%02d:%02d",math.floor(seconds/60),seconds%60)
        draw.RoundedBox(6*s,right-105*s,y+11*s,105*s,59*s,INSET)
        draw.SimpleText(time,"HVM.Round.Downed.Timer",right-8*s,y+12*s,accent,TEXT_ALIGN_RIGHT,TEXT_ALIGN_TOP)
        draw.SimpleText(paused and "ПАУЗА" or "ОСТАЛОСЬ","HVM.Round.Downed.Meta",right-9*s,y+47*s,MUTED,TEXT_ALIGN_RIGHT,TEXT_ALIGN_TOP)
    end
    surface.SetDrawColor(DIVIDER.r or 106,DIVIDER.g or 128,DIVIDER.b or 149,DIVIDER.a or 90)
    surface.DrawRect(left,y+75*s,w-38*s,1)
    draw.SimpleText(label,"HVM.Round.Downed.Meta",left,y+80*s,MUTED,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
    local bx,by,bw=left,y+h-12*s,w-38*s
    local target=math.Clamp(progress,0,1)
    if lastMode~=mode or lastSubject~=subject or shownProgress==nil or target<shownProgress-.2 then
        shownProgress=target
    else
        local step=math.Clamp((FrameTime and FrameTime() or .016)*12,0,1)
        shownProgress=shownProgress+(target-shownProgress)*step
    end
    lastMode,lastSubject=mode,subject
    draw.RoundedBox(3*s,bx,by,bw,5*s,TRACK)
    if shownProgress>0 then draw.RoundedBox(3*s,bx,by,bw*shownProgress,5*s,accent) end
end
local function hud_allowed(ply)
    return IsValid(ply) and ply:Alive() and ply:Team()==HUMAN
        and not (HVM.TeamPicker and HVM.TeamPicker.IsOpen)
        and not (HVM.Scoreboard and IsValid(HVM.Scoreboard.Frame))
        and (not gui.IsGameUIVisible or not gui.IsGameUIVisible())
end
local function paint()
    if not active() then clear_motion();return end
    local ply=LocalPlayer()
    if not hud_allowed(ply) then clear_motion();return end
    if downed(ply) then
        local remaining,paused=bleed_remaining(ply)
        local progress=ply:GetNW2Float(KEY.."ReviveProgress",0)
        if paused then
            draw_status("patient-revive",ply,"Вас поднимают","Дождитесь помощи","ПОДЪЁМ",progress,BLUE,remaining,true)
        else
            draw_status("patient-bleed",ply,"Вы ранены","Ждите союзника","ВРЕМЯ ДО СМЕРТИ",remaining/math.max(1,tonumber(config().BleedoutSeconds) or 30),WARM,remaining,false)
        end
        return
    end
    if not ply:GetNW2Bool(KEY.."ReviveEligible",false) then clear_motion();return end
    local trace=ply:GetEyeTrace()
    local ally=trace and trace.Entity
    if not IsValid(ally) or not ally:IsPlayer() or ally==ply or not downed(ally) then clear_motion();return end
    if ply:GetPos():DistToSqr(ally:GetPos())>math.Clamp(tonumber(config().Range) or 80,24,200)^2 then clear_motion();return end
    local _,paused=bleed_remaining(ally)
    local progress=ally:GetNW2Float(KEY.."ReviveProgress",0)
    local key=(input.LookupBinding("+use") or "E"):upper()
    if ply:GetNW2Bool(KEY.."Reviving",false) and paused then
        draw_status("helper-own",ally,"Поднимаете союзника","Удерживайте "..key,"ПОДЪЁМ · ТАЙМЕР НА ПАУЗЕ",progress,BLUE)
    elseif paused then
        draw_status("helper-other",ally,"Союзника поднимают","Другой игрок оказывает помощь","ПОДЪЁМ · ТАЙМЕР НА ПАУЗЕ",progress,MUTED)
    else
        draw_status("helper-ready",ally,"Раненый союзник","Удерживайте "..key..", чтобы поднять","ПОМОЩЬ СОЮЗНИКУ",0,BLUE)
    end
end
hook.Add("HUDPaint","HVM.Round.DownedHUD",paint)
