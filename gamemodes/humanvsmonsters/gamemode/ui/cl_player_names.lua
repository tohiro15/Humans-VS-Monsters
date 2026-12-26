-- Friendly overhead labels follow either a player or their controlled NPC body.
if not CLIENT then return end
local HOOK_ID="HVM.PlayerNames"
local config=HVM.Config.UI.PlayerNames
local ui=HVM.UI
local communicationTest -- nil = real player status; 0 = show, 1 = hide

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
}) do
    surface.CreateFont("HVM.PlayerNames."..font[1],{
        font=font[4],size=math.max(12,math.min(128,font[2])),weight=font[3],antialias=true,extended=true
    })
end

hook.Add("HUDDrawTargetID",HOOK_ID..".HideDefaultTargetID",function() return false end)
-- Remove the old player-only path during AutoRefresh; hidden NPC owners aren't drawn.
hook.Remove("PostPlayerDraw",HOOK_ID..".DrawFriendlyNames")

local nameLayouts=setmetatable({},{__mode="k"})
hook.Add("EntityRemoved",HOOK_ID..".LayoutCache",function(ent) nameLayouts[ent]=nil end)
local function layout_for(target,name,role,admin,key)
    -- If this file refreshes before the shared UI helper, let the old
    -- renderer compute its own layout rather than dropping the whole HUD.
    if type(ui.PrepareNameplate)~="function" then return end
    local row=nameLayouts[target]
    local uid=target:UserID()
    if not row or row.uid~=uid or row.name~=name or row.role~=role or row.admin~=admin or row.key~=key then
        row={uid=uid,name=name,role=role,admin=admin,key=key,layout=ui.PrepareNameplate(name,role,config,admin)}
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
    local side=HVM.Teams.GetConfig(target:Team())
    if not side then return end
    local targetDuty=side.IsAdministrative==true
    -- Only authorized staff currently in the administrative team see both
    -- gameplay sides. Rank alone never changes a participant's visibility;
    -- the unchanged distance, target cloak and LOS checks still apply.
    if target:Team()~=viewer:Team() and not targetDuty and not viewerDuty then return end
    -- SAM cloak applies to the actual Player. A possessed NPC can still be
    -- a separate visible entity, so reject its cloaked owner before resolving
    -- the body. Never reveal a crown, profession, typing or voice icon.
    if type(target.sam_get_nwvar)=="function" and target:sam_get_nwvar("cloaked",false)==true then return end
    local entity=targetDuty and target or ui.PlayerEntity(target)
    if not IsValid(entity) or entity:IsDormant() or entity:GetNoDraw() then return end
    local distance=view.bodyPos:DistToSqr(entity:GetPos())
    if distance>=view.maxDistanceSqr then return end
    local mins,maxs=entity:WorldSpaceAABB()
    local position=Vector((mins.x+maxs.x)/2,(mins.y+maxs.y)/2,maxs.z+config.HeightOffset)
    -- The billboard is aligned to view yaw. Cull only anchors far behind
    -- the near plane, with generous vertical/scale margin for the full label.
    local eye,forward=view.eye,view.forward
    local depth=(position.x-eye.x)*forward.x+(position.y-eye.y)*forward.y+(position.z-eye.z)*forward.z
    if depth < -view.behindMargin or outside_view(position,view,depth) then return end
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
    local typing=config.ShowTyping~=false and (target:IsTyping() or (target.GetNW2Bool and target:GetNW2Bool("HVM.ChatTyping",false)))
    local speaking=config.ShowVoice~=false and target:IsSpeaking()
    if testMode~=nil then typing,speaking=testMode==0,testMode==0 end
    local admin=config.ShowAdminCrown~=false and (target:IsAdmin()
        or (targetDuty and HVM.AdminDuty and HVM.AdminDuty.HasPermission(target,HVM.AdminDuty.ModePermission)))
    if config.ShowClass==false then className="" end
    className=className or ""
    local layout=layout_for(target,name,className,admin,view.layoutKey)
    cam.Start3D2D(position,view.angle,config.Scale)
        ui.DrawNameplate(name,className,ui.Accent(target:Team()),config,opacity,typing,speaking,admin,layout)
    cam.End3D2D()
end

hook.Add("PostDrawTranslucentRenderables",HOOK_ID..".DrawFriendlyNames",function(depth,skybox,sky3D)
    if HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive() then return end
    if depth or skybox or sky3D or config.Enabled==false then return end
    if HVM.TeamPicker and HVM.TeamPicker.IsOpen then return end
    local viewer=LocalPlayer()
    if not IsValid(viewer) or not viewer:Alive() or not HVM.Teams.GetConfig(viewer:Team()) then return end
    local entity=ui.PlayerEntity(viewer)
    if not IsValid(entity) then return end
    local maxDistance=math.max(1,config.MaxDistance)
    local angles=EyeAngles()
    local view={maxDistance=maxDistance,maxDistanceSqr=maxDistance*maxDistance,
        fadeStart=math.min(config.FadeStart,maxDistance-1),bodyPos=entity:GetPos(),eye=EyePos(),forward=angles:Forward(),
        angle=Angle(0,angles.y-90,90),screenW=ScrW(),screenH=ScrH(),
        frustumRadius=math.max(64,math.abs(tonumber(config.Scale) or .05)*
            (math.max(1024,math.abs(config.MaxWidth or 420))+2*math.abs(config.PaddingX or 20)
            +2*math.abs(config.PaddingY or 10)+math.abs(config.LineGap or 6)
            +2*math.abs(config.CommunicationSize or 48)+math.abs(config.CommunicationPadding or 8)
            +math.abs(config.AdminCrownSize or 33)+math.abs(config.AdminCrownGap or 9))),
        behindMargin=math.max(64,math.abs(tonumber(config.Scale) or .05)
            *(768+2*math.abs(config.PaddingY)+math.abs(config.LineGap))),
        layoutKey=table.concat({config.MaxWidth,config.PaddingX,config.PaddingY,config.LineGap,
            config.AdminCrownSize or 33,config.AdminCrownGap or 9,ui.NameplateLayoutGeneration or 0,ui.TextLayoutRevision or 0},":")}
    if communicationTest~=nil and not viewer:IsSuperAdmin() then communicationTest=nil end
    local duty=HVM.AdminDuty
    local viewerDuty=duty and duty.IsAdministrative(viewer) and duty.CanEnter(viewer)
    for _, target in player.Iterator() do draw_target(viewer,entity,target,view,communicationTest,viewerDuty) end
end)
