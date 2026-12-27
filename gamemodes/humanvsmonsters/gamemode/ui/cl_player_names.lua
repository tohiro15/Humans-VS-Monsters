-- Friendly overhead labels follow either a player or their controlled NPC body.
if not CLIENT then return end
local HOOK_ID="HVM.PlayerNames"
local config=HVM.Config.UI.PlayerNames
local ui=HVM.UI
local communicationTest -- nil = real player status; 0 = show, 1 = hide
local HUMAN=HVM.Constants.Team.HUMANS
local KEY="HVM.Round."
local rescueRows,rescueCount,rescueFrame,rescueViewer={},0,nil,nil
local rescueSample
local message="HVM.Round.WoundedV1"
local rescueFonts="HVM.PlayerNames.Wounded"
local rescueNameCache=setmetatable({},{__mode="k"})
local rescueScale
local rescueGlow=Color(175,46,49,135)
local levelTexts={}
for i=0,100 do levelTexts[i]=tostring(i) end
local markerBoxes={}
local ringPoints,ringQuad={},{{},{},{},{}}
local RING_STEPS=32
for i=0,RING_STEPS do
    local angle=i/RING_STEPS*math.pi*2-math.pi/2
    ringPoints[i]={x=math.cos(angle),y=math.sin(angle)}
end

local function wounded_config()
    return type(config.Wounded)=="table" and config.Wounded or {}
end
local function rescue_range()
    local settings=wounded_config()
    local meters=tonumber(settings.DistanceMeters) or 35
    if meters~=meters then meters=35 end
    return HVM.Round.MetersToUnits(math.Clamp(meters,5,80))
end
local function setting(name,default,low,high)
    local value=tonumber(wounded_config()[name]) or default
    if value~=value then value=default end
    return math.Clamp(value,low,high)
end
local function noncombatant(ply)
    local duty=HVM.AdminDuty
    return duty and (duty.IsNonCombatant and duty.IsNonCombatant(ply)
        or duty.IsAdministrative and duty.IsAdministrative(ply)
        or duty.IsRestricted and duty.IsRestricted(ply)) or false
end
local function rescue_allowed(ply)
    local cfg=HVM.Config.Rounds or {}
    local round=HVM.Round
    if wounded_config().Enabled==false or cfg.Enabled~=true or (cfg.Downed or {}).Enabled~=true
        or not round or not round.GetState or not round.MetersToUnits or not round.UnitsToMeters
        or not IsValid(ply) or not ply:Alive() or ply:Team()~=HUMAN or noncombatant(ply)
        or not ply:GetNW2Bool(KEY.."Participant",false)
        or ply:GetNW2String(KEY.."Status","")~="alive" or ply:GetNW2Bool(KEY.."Downed",false) then return false end
    local state=round.GetState()
    if not state or state.Phase~="active" or type(state.EndsAt)~="number" or CurTime()>=state.EndsAt then return false end
    local overlay=HVM.RoundUI
    return not (overlay and overlay.Blocked and overlay.Blocked())
        and not (overlay and overlay.IsOverlayActive and overlay.IsOverlayActive())
        and not (HVM.TeamPicker and HVM.TeamPicker.IsOpen)
        and not (HVM.Profile and HVM.Profile.IsOpen and HVM.Profile.IsOpen())
        and not (HVM.Scoreboard and IsValid(HVM.Scoreboard.Frame))
        and not (gui.IsGameUIVisible and gui.IsGameUIVisible())
end
local function wounded_ally(target,viewer)
    return IsValid(target) and target~=viewer and target:IsPlayer() and target:Alive()
        and target:Team()==HUMAN and target:GetNW2Bool(KEY.."Downed",false)
        and target:GetNW2Bool(KEY.."Participant",false)
        and target:GetNW2String(KEY.."Status","")=="downed"
        and not noncombatant(target) and not target:IsDormant() and not target:GetNoDraw()
        and not (type(target.sam_get_nwvar)=="function" and target:sam_get_nwvar("cloaked",false)==true)
end
-- A reliable unicast snapshot is authoritative for the out-of-PVS fallback.
-- Entity indices are paired with UserID to reject a recycled player slot.
net.Receive(message,function()
    if not net.ReadBool() then rescueSample=nil;return end
    local roundID,count=net.ReadUInt(31),net.ReadUInt(5)
    if count>24 then rescueSample=nil;return end
    local rows,seen={},{}
    for i=1,count do
        local idx,uid,pos=net.ReadUInt(16),net.ReadUInt(32),net.ReadVector()
        local deadline,paused=net.ReadFloat(),net.ReadFloat()
        if idx>0 and uid>0 and not seen[uid] and deadline>0 and deadline<math.huge
            and (paused==-1 or paused>=0 and paused<math.huge) then
            local row={idx=idx,uid=uid,pos=pos,deadline=deadline,paused=paused}
            seen[uid]=row;rows[#rows+1]=row
        end
    end
    rescueSample={round=roundID,rows=rows,byID=seen,received=RealTime()}
end)
local function snapshot_rows()
    if not rescueSample then return end
    local state=HVM.Round.GetState()
    if RealTime()-rescueSample.received>1.1 or state.Phase~="active" or rescueSample.round~=state.Round
        or CurTime()>=state.EndsAt then rescueSample=nil;return end
    return rescueSample.rows
end
local function snapshot_target(row)
    local target=Entity(row.idx)
    if IsValid(target) then
        if not target:IsPlayer() or target:UserID()~=row.uid then return nil,false end
        return target,true
    end
    return nil,true -- engine entity need not be transmitted in this PVS
end
local function remote_current(row,viewer)
    local target,valid=snapshot_target(row)
    if not valid or target==viewer or row.uid==viewer:UserID() then return false end
    -- Once a body is transmitted, the authoritative local alive/revive state
    -- invalidates its old remote snapshot immediately rather than duplicating it.
    if IsValid(target) and not target:IsDormant() then return false end
    return row.paused>=0 or row.deadline>CurTime()
end
local function clear_rescue()
    for i=#rescueRows,1,-1 do rescueRows[i]=nil end
    rescueCount,rescueFrame,rescueViewer=0,nil,nil
end
local function remember_wounded(target,screen,distance,near,remote)
    rescueCount=rescueCount+1
    local row=rescueRows[rescueCount] or {}
    rescueRows[rescueCount]=row
    row.target,row.x,row.y,row.distance,row.near=target,screen.x,screen.y,distance,near
    row.remote,row.uid=remote,remote and remote.uid or target:UserID()
    local meters=math.max(1,math.floor(HVM.Round.UnitsToMeters(distance)+.5))
    if row.meters~=meters then row.meters=meters;row.distanceText=meters.." м" end
end
local function append_remote(viewer,view)
    local rows=snapshot_rows()
    if not rows then return end
    for _,row in ipairs(rows) do
        if remote_current(row,viewer) then
            local dist=view.bodyPos:DistToSqr(row.pos)
            if dist<view.rescueDistanceSqr then
                local pos=Vector(row.pos.x,row.pos.y,row.pos.z+setting("AnchorHeight",16,6,24))
                local eye,forward=view.eye,view.forward
                local depth=(pos.x-eye.x)*forward.x+(pos.y-eye.y)*forward.y+(pos.z-eye.z)*forward.z
                if depth>0 then
                    local point=pos:ToScreen()
                    if point and point.visible and point.x>=0 and point.x<=view.screenW and point.y>=0 and point.y<=view.screenH then
                        remember_wounded(nil,point,math.sqrt(dist),false,row)
                    end
                end
            end
        end
    end
end
local function current_rescue()
    if rescueCount==0 or rescueFrame~=FrameNumber() or rescueViewer~=LocalPlayer()
        or not rescue_allowed(rescueViewer) then return end
    return rescueViewer
end
local function marker_scale()
    local s=math.Clamp(math.min(ScrH()/1080,ScrW()/1280),.75,1.4)
    if rescueScale~=s then
        rescueScale=s
        surface.CreateFont(rescueFonts..".Timer",{font="Roboto",size=math.floor(21*s+.5),weight=500,antialias=true,extended=true})
        surface.CreateFont(rescueFonts..".Status",{font="Roboto",size=math.floor(12*s+.5),weight=500,antialias=true,extended=true})
        surface.CreateFont(rescueFonts..".Name",{font="Roboto",size=math.floor(13*s+.5),weight=500,antialias=true,extended=true})
    end
    return s
end
local function marker_name(target,width)
    local name=target:Nick()
    if not isstring(name) or name=="" then name="Игрок" end
    local row=rescueNameCache[target]
    if not row or row.name~=name or row.width~=width or row.scale~=rescueScale then
        row={name=name,width=width,scale=rescueScale,text=ui.FitText(name,rescueFonts..".Name",width)}
        rescueNameCache[target]=row
    end
    return row.text
end

-- Positive remaining time from the server is frozen for the entire rescue;
-- only a running, non-paused wound counts down against the server clock.
local function wound_time(target,now)
    local paused=target:GetNW2Float(KEY.."BleedPausedRemaining",-1)
    if type(paused)=="number" and paused>=0 and paused<math.huge then return paused,true end
    local deadline=target:GetNW2Float(KEY.."BleedEnd",0)
    if type(deadline)=="number" and deadline>0 and deadline<math.huge then return math.max(0,deadline-now),false end
    return nil,false
end
local function ring(cx,cy,outer,inner,fraction,tint)
    local count=math.floor(math.Clamp(fraction,0,1)*RING_STEPS+.5)
    if count==0 then return end
    draw.NoTexture();surface.SetDrawColor(tint)
    for i=0,count-1 do
        local a,b=ringPoints[i],ringPoints[i+1]
        ringQuad[1].x,ringQuad[1].y=cx+a.x*outer,cy+a.y*outer
        ringQuad[2].x,ringQuad[2].y=cx+b.x*outer,cy+b.y*outer
        ringQuad[3].x,ringQuad[3].y=cx+b.x*inner,cy+b.y*inner
        ringQuad[4].x,ringQuad[4].y=cx+a.x*inner,cy+a.y*inner
        surface.DrawPoly(ringQuad)
    end
end
local function overlap(x,y,w,h,boxes,count)
    for i=1,count do
        local b=boxes[i]
        if x<b.x+b.w+3 and x+w+3>b.x and y<b.y+b.h+3 and y+h+3>b.y then return true end
    end
    return false
end
local function nearest_first(a,b)
    if a.distance~=b.distance then return a.distance<b.distance end
    return a.uid<b.uid
end

-- Reuse candidates from the existing overhead render pass. No second
-- player scan or LOS loop in HUDPaint; new state invalidates old frame rows.
hook.Add("HUDPaint",HOOK_ID..".WoundedHUD",function()
    local viewer=current_rescue()
    if not viewer then return end
    local s=marker_scale()
    local maxRange=rescue_range()
    local now=CurTime()
    local bleedout=tonumber(((HVM.Config.Rounds or {}).Downed or {}).BleedoutSeconds) or 30
    if bleedout~=bleedout or bleedout<=0 then bleedout=30 end
    local limit=math.floor(setting("MaxMarkers",12,1,24))
    local urgent=setting("UrgentSeconds",10,0,30)
    local drawn=0
    for i=1,rescueCount do
        if drawn>=limit then break end
        local row=rescueRows[i]
        local valid=row.remote and snapshot_rows() and rescueSample.byID[row.uid]==row.remote and remote_current(row.remote,viewer)
            or not row.remote and wounded_ally(row.target,viewer)
        if valid and row.distance<maxRange then
            local opacity=1-ui.Ease((row.distance-maxRange*.78)/(maxRange*.22))
            local alpha=math.floor(255*opacity+.5)
            if alpha>0 then
                local w,h=(row.near and 138 or 124)*s,(row.near and 46 or 32)*s
                local x=math.Clamp(row.x-w/2,4,ScrW()-w-4)
                local y=math.Clamp(row.y-h-3*s,4,ScrH()-h-4)
                -- Closest bodies win when multiple markers project onto the
                -- same pixels; their through-wall halos still remain visible.
                if not overlap(x,y,w,h,markerBoxes,drawn) then
                    drawn=drawn+1
                    local box=markerBoxes[drawn] or {};markerBoxes[drawn]=box
                    box.x,box.y,box.w,box.h=x,y,w,h
                    local remaining,paused
                    if row.remote then
                        paused=row.remote.paused>=0
                        remaining=paused and row.remote.paused or math.max(0,row.remote.deadline-now)
                    else remaining,paused=wound_time(row.target,now) end
                    local seconds=remaining and math.ceil(remaining) or nil
                    local timeText=seconds and string.format("%02d:%02d",math.floor(seconds/60),seconds%60) or "—"
                    local fraction=remaining and math.Clamp(remaining/bleedout,0,1) or 0
                    local danger=not paused and remaining and urgent>0 and remaining<=urgent
                    local pulse=danger and (.88+.12*math.sin(RealTime()*math.pi*2)) or 1
                    local tint=paused and Color(133,195,247,alpha)
                        or danger and Color(255,103,109,math.floor(alpha*pulse))
                        or Color(247,157,160,alpha)
                    local cx,cy=x+17*s,y+16*s
                    draw.RoundedBox(12*s,x,y,w,h,Color(15,19,25,math.floor(210*opacity)))
                    ring(cx,cy,13*s,10.8*s,1,Color(80,82,92,math.floor(180*opacity)))
                    ring(cx,cy,13*s,10.8*s,fraction,tint)
                    -- Crisp medical cross drawn as geometry, not a resized bitmap.
                    surface.SetDrawColor(tint)
                    surface.DrawRect(cx-2*s,cy-7*s,4*s,14*s)
                    surface.DrawRect(cx-7*s,cy-2*s,14*s,4*s)
                    draw.SimpleText(timeText,rescueFonts..".Timer",x+35*s,y+10*s,
                        Color(244,242,244,alpha),TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
                    local status=(paused and "ПОДЪЁМ" or "РАНЕН").." · "..row.distanceText
                    draw.SimpleText(status,rescueFonts..".Status",x+35*s,y+24*s,tint,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
                    if row.near then
                        draw.SimpleText(marker_name(row.target,w-12*s),rescueFonts..".Name",x+w/2,y+38*s,
                            Color(226,223,227,alpha),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
                    end
                end
            end
        end
    end
end)
-- One faint through-wall halo batch for the closest wounded human allies.
-- Explicit rescue exception; ordinary player names still require LOS.
hook.Add("PreDrawHalos",HOOK_ID..".WoundedGlow",function()
    local rows=snapshot_rows()
    local viewer=LocalPlayer()
    if not rescue_allowed(viewer) or wounded_config().Glow==false or not halo or not halo.Add then return end
    -- PreDrawHalos can precede the translucent render pass. Use the private
    -- snapshot rather than depending on same-frame HUD candidates in that case.
    if not rows and not current_rescue() then return end
    local maxTargets=tonumber(wounded_config().MaxGlowTargets) or 6
    if maxTargets~=maxTargets then maxTargets=6 end
    maxTargets=math.floor(math.Clamp(maxTargets,1,12))
    local nearest,distances={},{}
    local range=rescue_range()
    local function add(target,distance)
        if distance>=range or not wounded_ally(target,viewer) then return end
        local pos=#nearest+1
        while pos>1 and distance<distances[pos-1] do pos=pos-1 end
        if pos<=maxTargets then
            table.insert(nearest,pos,target);table.insert(distances,pos,distance)
            if #nearest>maxTargets then table.remove(nearest);table.remove(distances) end
        end
    end
    if rows then
        local origin=viewer:GetPos()
        for _,row in ipairs(rows) do
            local target,valid=snapshot_target(row)
            if valid and wounded_ally(target,viewer) then add(target,math.sqrt(origin:DistToSqr(target:GetPos()))) end
        end
    else
        for i=1,rescueCount do
            local row=rescueRows[i]
            if not row.remote then add(row.target,row.distance) end
        end
    end
    if #nearest>0 then halo.Add(nearest,rescueGlow,1,1,1,true,true) end
end)
hook.Add("ShutDown",HOOK_ID..".WoundedCleanup",function()rescueSample=nil;clear_rescue()end)

-- This is only a local visual diagnostic for the superadmin's own screen.
-- It never sets another player's typing/speaking state or changes visibility
-- rules, team/distance checks, network traffic or the real voice/chat UI.
concommand.Add("hvm_test_communication_icons",function(_,_,args)
    local viewer=LocalPlayer()
    if not IsValid(viewer) or not viewer:IsSuperAdmin() then return end
    local mode=tonumber(args[1])
    if mode~=0 and mode~=1 and mode~=2 then
        print("hvm_test_communication_icons 0 — показать, 1 — скрыть, 2 — обычный режим")
        return
    end
    communicationTest=mode~=2 and mode or nil
    print(mode==0 and "[HVM] Тест: обе иконки включены."
        or mode==1 and "[HVM] Тест: обе иконки скрыты."
        or "[HVM] Обычные индикаторы восстановлены.")
end)

for _, font in ipairs({
    {"Name",config.FontSize,config.FontWeight,config.FontFamily or "PT Sans"},
    {"Class",config.ClassFontSize,config.ClassFontWeight or 600,config.ClassFontFamily or "PT Sans"},
    {"Level",tonumber(config.LevelFontSize) or 22,500,"Roboto"},
    {"LevelLong",math.floor((tonumber(config.LevelFontSize) or 22)*.85),500,"Roboto"},
}) do
    surface.CreateFont("HVM.PlayerNames."..font[1],{
        font=font[4],size=math.max(12,math.min(128,font[2])),weight=font[3],antialias=true,extended=true
    })
end

local function level_digit(target)
    local public=HVM.PublicProfile
    if config.ShowLevel==false or not public or not public.Level
        or target:GetNW2Bool(KEY.."Downed",false) then return end
    local level=(public.DisplayLevel or public.Level)(target)
    return levelTexts[level]
end

hook.Add("HUDDrawTargetID",HOOK_ID..".HideDefaultTargetID",function() return false end)
-- Remove the old player-only path during AutoRefresh; hidden NPC owners aren't drawn.
hook.Remove("PostPlayerDraw",HOOK_ID..".DrawFriendlyNames")

local nameLayouts=setmetatable({},{__mode="k"})
hook.Add("EntityRemoved",HOOK_ID..".LayoutCache",function(ent) nameLayouts[ent]=nil;rescueNameCache[ent]=nil end)
local function layout_for(target,name,role,admin,key,hasLevel)
    -- If this file refreshes before the shared UI helper, let the old
    -- renderer compute its own layout rather than dropping the whole HUD.
    if type(ui.PrepareNameplate)~="function" then return end
    local row=nameLayouts[target]
    local uid=target:UserID()
    if not row or row.uid~=uid or row.name~=name or row.role~=role or row.admin~=admin or row.key~=key
        or row.hasLevel~=hasLevel then
        row={uid=uid,name=name,role=role,admin=admin,key=key,hasLevel=hasLevel,
            layout=ui.PrepareNameplate(name,role,config,admin,hasLevel)}
        nameLayouts[target]=row
    end
    return row.layout
end
-- The full label (including role/crown/communication icons) is enclosed by
-- a deliberately oversized world cube. Only project corners when the anchor
-- itself is off-screen, and never cull a near-plane or uncertain projection.
local function outside_view(position,view,depth)
    if depth<=view.frustumRadius*1.75 or not position.ToScreen then return false end
    local anchor=position:ToScreen()
    if not anchor or not anchor.visible then return false end
    local left,right,above,below=anchor.x<0,anchor.x>view.screenW,anchor.y<0,anchor.y>view.screenH
    if not (left or right or above or below) then return false end
    local radius=view.frustumRadius
    for x=-1,1,2 do
        for y=-1,1,2 do
            for z=-1,1,2 do
                local corner=Vector(position.x+x*radius,position.y+y*radius,position.z+z*radius):ToScreen()
                if not corner or not corner.visible then return false end
                left=left and corner.x<0
                right=right and corner.x>view.screenW
                above=above and corner.y<0
                below=below and corner.y>view.screenH
                if not (left or right or above or below) then return false end
            end
        end
    end
    return left or right or above or below
end

local function draw_target(viewer, viewerEntity, target, view, testMode, viewerDuty)
    if not IsValid(target) or target==viewer or not target:Alive() then return end
    local teamID=target:Team()
    local side=HVM.Teams.GetConfig(teamID)
    if not side then return end
    local targetDuty=side.IsAdministrative==true
    -- Only authorized staff currently in the administrative team see both
    -- gameplay sides. Rank alone never changes a participant's visibility;
    -- the unchanged distance, target cloak and LOS checks still apply.
    if view.observer then
        local status=target:GetNW2String(KEY.."Status","")
        -- Free observer is deliberately limited to the public participants
        -- of this hunt. Staff in duty, neutral players and disconnected/dead
        -- records never become a camera label, even if an entity is alive.
        if targetDuty or noncombatant(target) or teamID~=HVM.Constants.Team.HUMANS and teamID~=HVM.Constants.Team.MONSTERS
            or not target:GetNW2Bool(KEY.."Participant",false)
            or status~="alive" and status~="downed" then return end
    elseif teamID~=viewer:Team() and not targetDuty and not viewerDuty then return end
    -- SAM cloak applies to the actual Player. A possessed NPC can still be
    -- a separate visible entity, so reject its cloaked owner before resolving
    -- the body. Never reveal a crown, profession, typing or voice icon.
    if type(target.sam_get_nwvar)=="function" and target:sam_get_nwvar("cloaked",false)==true then return end
    local entity=targetDuty and target or ui.PlayerEntity(target)
    if not IsValid(entity) or entity:IsDormant() or entity:GetNoDraw() then return end
    local distance=view.bodyPos:DistToSqr(entity:GetPos())
    local showName=view.namesEnabled and distance<view.maxDistanceSqr
    -- Humans have their own physical bodies; ignore stale NPC owner links.
    local wounded=view.rescue and distance<view.rescueDistanceSqr and entity==target and wounded_ally(target,viewer)
    if not showName and not wounded then return end
    local mins,maxs=entity:WorldSpaceAABB()
    local position=Vector((mins.x+maxs.x)/2,(mins.y+maxs.y)/2,maxs.z+config.HeightOffset)
    local eye,forward=view.eye,view.forward
    if wounded then
        -- The crouched collision hull is taller than the prone animation.
        -- Use a low, model-independent anchor close to the floor without
        -- forcing bone setup or allowing far-behind-camera markers.
        position.z=math.min(maxs.z,mins.z+setting("AnchorHeight",16,6,24))
        local depth=(position.x-eye.x)*forward.x+(position.y-eye.y)*forward.y+(position.z-eye.z)*forward.z
        if depth>0 and position.ToScreen then
            local point=position:ToScreen()
            if point and point.visible and point.x>=0 and point.x<=view.screenW and point.y>=0 and point.y<=view.screenH then
                -- Rescue markers deliberately bypass LOS, unlike ordinary
                -- nameplates. Same-team/participant/duty checks ran above.
                remember_wounded(target,point,math.sqrt(distance),showName)
            end
        end
        return -- never stack on top of a normal nameplate
    end
    -- The billboard is aligned to view yaw. Cull only anchors far behind
    -- the near plane, with generous vertical/scale margin for the full label.
    local depth=(position.x-eye.x)*forward.x+(position.y-eye.y)*forward.y+(position.z-eye.z)*forward.z
    if not showName or depth < -view.behindMargin or outside_view(position,view,depth) then return end
    -- Keep fresh LOS for every potentially visible target each render pass.
    local trace=util.TraceLine({start=eye,endpos=position,
        filter={viewer,viewerEntity,target,entity},mask=MASK_VISIBLE})
    if trace.Hit then return end
    local name=target:Nick()
    if not isstring(name) or name=="" then return end
    local className,npcRole
    if targetDuty then className=side.Name or "Администрация"
    else className,npcRole=HVM.Classes.GetNameplateRole(target) end
    if npcRole and entity==target then return end
    local opacity=1-ui.Ease((math.sqrt(distance)-view.fadeStart)/(view.maxDistance-view.fadeStart))
    local typing=not view.observer and config.ShowTyping~=false and (target:IsTyping() or (target.GetNW2Bool and target:GetNW2Bool("HVM.ChatTyping",false)))
    local speaking=not view.observer and config.ShowVoice~=false and target:IsSpeaking()
    if not view.observer and testMode~=nil then typing,speaking=testMode==0,testMode==0 end
    local admin=not view.observer and config.ShowAdminCrown~=false and (target:IsAdmin()
        or (targetDuty and HVM.AdminDuty and HVM.AdminDuty.HasPermission(target,HVM.AdminDuty.ModePermission)))
    if config.ShowClass==false then className="" end
    className=className or ""
    local digit=level_digit(target)
    local layout=layout_for(target,name,className,admin,view.layoutKey,digit~=nil)
    local accent=ui.Accent(teamID)
    cam.Start3D2D(position,view.angle,config.Scale)
        ui.DrawNameplate(name,className,accent,config,opacity,typing,speaking,admin,layout,digit)
    cam.End3D2D()
end

hook.Add("PostDrawTranslucentRenderables",HOOK_ID..".DrawFriendlyNames",function(depth,skybox,sky3D)
    if depth or skybox or sky3D then return end
    rescueCount,rescueFrame,rescueViewer=0,FrameNumber(),nil
    if HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive() then clear_rescue();return end
    if HVM.TeamPicker and HVM.TeamPicker.IsOpen then clear_rescue();return end
    local viewer=LocalPlayer()
    if not IsValid(viewer) then clear_rescue();return end
    local round=HVM.Round
    local observer=round and round.IsClientFreeObserver and round.IsClientFreeObserver(viewer)
        and not noncombatant(viewer)
    if not observer and (not viewer:Alive() or not HVM.Teams.GetConfig(viewer:Team())) then clear_rescue();return end
    local entity=observer and viewer or ui.PlayerEntity(viewer)
    if not IsValid(entity) then clear_rescue();return end
    local namesEnabled=config.Enabled~=false
    local rescue=not observer and rescue_allowed(viewer) and entity==viewer
    if not namesEnabled and not rescue then clear_rescue();return end
    local rescueDistance=rescue and rescue_range() or 0
    if rescue then rescueViewer=viewer end
    local maxDistance=observer and math.Clamp(tonumber(config.SpectatorMaxDistance) or 850,100,1500)
        or math.max(1,config.MaxDistance)
    local angles=EyeAngles()
    local eye=EyePos()
    local view={maxDistance=maxDistance,maxDistanceSqr=maxDistance*maxDistance,
        observer=observer,namesEnabled=namesEnabled,rescue=rescue,rescueDistanceSqr=rescueDistance*rescueDistance,
        fadeStart=observer and maxDistance*.72 or math.min(config.FadeStart,maxDistance-1),
        bodyPos=observer and eye or entity:GetPos(),eye=eye,forward=angles:Forward(),
        angle=Angle(0,angles.y-90,90),screenW=ScrW(),screenH=ScrH(),
        frustumRadius=math.max(64,math.abs(tonumber(config.Scale) or .05)*
            (math.max(1024,math.abs(config.MaxWidth or 420))+2*math.abs(config.PaddingX or 20)
            +2*math.abs(config.PaddingY or 10)+math.abs(config.LineGap or 6)
            +2*math.abs(config.CommunicationSize or 48)+math.abs(config.CommunicationPadding or 8)
                +math.abs(config.AdminCrownSize or 33)+math.abs(config.AdminCrownGap or 9)
                +(config.ShowLevel~=false and (math.abs(config.LevelBadgeSize or 36)+math.abs(config.LevelBadgeGap or 4)) or 0))),
        behindMargin=math.max(64,math.abs(tonumber(config.Scale) or .05)
            *(768+2*math.abs(config.PaddingY)+math.abs(config.LineGap))),
        layoutKey=table.concat({config.MaxWidth,config.PaddingX,config.PaddingY,config.LineGap,
            config.AdminCrownSize or 33,config.AdminCrownGap or 9,
            config.LevelBadgeSize or 36,config.LevelBadgeGap or 4,
            ui.NameplateLayoutGeneration or 0,ui.TextLayoutRevision or 0},":")}
    if communicationTest~=nil and not viewer:IsSuperAdmin() then communicationTest=nil end
    local duty=HVM.AdminDuty
    local viewerDuty=duty and duty.IsAdministrative(viewer) and duty.CanEnter(viewer)
    for _, target in player.Iterator() do draw_target(viewer,entity,target,view,communicationTest,viewerDuty) end
    if rescue then append_remote(viewer,view) end
    for i=#rescueRows,rescueCount+1,-1 do rescueRows[i]=nil end
    if rescueCount>1 then table.sort(rescueRows,nearest_first) end
end)
