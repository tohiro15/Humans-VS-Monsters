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

for _, font in ipairs({{"Name",config.FontSize,config.FontWeight},{"Class",config.ClassFontSize,500}}) do
    surface.CreateFont("HVM.PlayerNames."..font[1],{
        font="Roboto",size=math.max(12,math.min(128,font[2])),weight=font[3],antialias=true,extended=true
    })
end

hook.Add("HUDDrawTargetID",HOOK_ID..".HideDefaultTargetID",function() return false end)
-- Remove the old player-only path during AutoRefresh; hidden NPC owners aren't drawn.
hook.Remove("PostPlayerDraw",HOOK_ID..".DrawFriendlyNames")

local function draw_target(viewer, viewerEntity, target, maxDistance, testMode)
    if not IsValid(target) or target==viewer or not target:Alive() or target:Team()~=viewer:Team() then return end
    local entity=ui.PlayerEntity(target)
    local class=HVM.Classes.ForPlayer(target)
    if not IsValid(entity) or entity:IsDormant() or entity:GetNoDraw() then return end
    if class and class.EntityClass and entity==target then return end
    local distance=viewerEntity:GetPos():DistToSqr(entity:GetPos())
    if distance>=maxDistance*maxDistance then return end
    local name=target:Nick()
    if not isstring(name) or name=="" then return end
    local mins,maxs=entity:WorldSpaceAABB()
    local position=Vector((mins.x+maxs.x)/2,(mins.y+maxs.y)/2,maxs.z+config.HeightOffset)
    -- Test from the active render camera, including third-person monster cameras.
    local trace=util.TraceLine({start=EyePos(),endpos=position,
        filter={viewer,viewerEntity,target,entity},mask=MASK_VISIBLE})
    if trace.Hit then return end
    local fadeStart=math.min(config.FadeStart,maxDistance-1)
    local opacity=1-ui.Ease((math.sqrt(distance)-fadeStart)/(maxDistance-fadeStart))
    local angles=EyeAngles()
    local typing=config.ShowTyping~=false and (target:IsTyping() or (target.GetNW2Bool and target:GetNW2Bool("HVM.ChatTyping",false)))
    local speaking=config.ShowVoice~=false and target:IsSpeaking()
    if testMode~=nil then typing,speaking=testMode==0,testMode==0 end
    cam.Start3D2D(position,Angle(0,angles.y-90,90),config.Scale)
        ui.DrawNameplate(name,class and class.Name or "",ui.Accent(target:Team()),config,opacity,typing,speaking)
    cam.End3D2D()
end

hook.Add("PostDrawTranslucentRenderables",HOOK_ID..".DrawFriendlyNames",function(depth,skybox,sky3D)
    if depth or skybox or sky3D or config.Enabled==false then return end
    if HVM.TeamPicker and HVM.TeamPicker.IsOpen then return end
    local viewer=LocalPlayer()
    if not IsValid(viewer) or not viewer:Alive() or not HVM.Teams.GetConfig(viewer:Team()) then return end
    local entity=ui.PlayerEntity(viewer)
    if not IsValid(entity) then return end
    local maxDistance=math.max(1,config.MaxDistance)
    if communicationTest~=nil and not viewer:IsSuperAdmin() then communicationTest=nil end
    for _, target in player.Iterator() do draw_target(viewer,entity,target,maxDistance,communicationTest) end
end)
