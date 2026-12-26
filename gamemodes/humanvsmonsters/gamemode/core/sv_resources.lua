-- Gamemode content is mounted locally; resource files support ordinary downloads.
-- For public servers, package content into Workshop as described in ASSETS.md.
for _,path in ipairs(HVM.Assets.PortraitPaths()) do
    resource.AddFile("materials/"..path)
end
resource.AddFile("resource/fonts/RussoOne-Regular.ttf")
resource.AddFile("resource/fonts/PT_Sans-Web-Regular.ttf")
resource.AddFile("resource/fonts/Roboto-Medium.ttf")
resource.AddFile("resource/fonts/Oswald-SemiBold.ttf")
resource.AddFile("sound/hvm/ui/onboarding_whoosh.wav")
for _,name in ipairs({"kenney_hover","tactile_click","typing_tick","message_knock","bubble_send","announcement_chime","weapon_scroll","weapon_select","weapon_deny","message_pop","weapon_reject","chat_send_pop","chat_receive_pop"}) do
    resource.AddFile("sound/hvm/ui/"..name..".wav")
end
resource.AddFile("sound/hvm/heartbeat_single.wav")
resource.AddFile("materials/hvm/ui/fear_vignette_round.png")

-- Official external Workshop dependencies only. The original L4D GMA may be
-- mounted as a local server addon, so a collection-only auto downloader can
-- miss its ID. Never send individual third-party animation assets ourselves.
local rounds=(HVM.Config or {}).Rounds or {}
local downed=rounds.Downed or {}
if rounds.Enabled==true and downed.Enabled==true and downed.Animation and downed.Animation.Enabled==true then
    local mounted=file.Exists("models/player/wiltos/anim_extension_l4d.mdl","GAME")
    local state,message,level
    if mounted then
        if not HVM.Assets._DownedWorkshopSent then
            for _,id in ipairs({"2916561591","2917050373","1540221855"}) do resource.AddWorkshop(id) end
            HVM.Assets._DownedWorkshopSent=true
        end
        local dynabase=wOS and wOS.DynaBase
        if not dynabase or not dynabase.GetSource or not dynabase:GetSource("L4D Extension") then
            state,level,message="unregistered","Warn","[Downed Animation] L4D model mounted, DynaBase L4D Extension source not registered; check original dependencies and restart."
        else
            state,level,message="registered","Info","[Downed Animation] Original wOS L4D source registered; client Workshop dependencies requested. Player model sequences will be validated at runtime."
        end
    else
        state,level,message="missing","Warn","[Downed Animation] Original Workshop 1540221855 is not mounted; native animation fallback is active (install with DynaBase 2916561591 and Legacy 2917050373)."
    end
    if HVM.Assets._DownedWorkshopStatus~=state then
        HVM.Assets._DownedWorkshopStatus=state
        HVM.Log[level](message)
    end
else
    HVM.Assets._DownedWorkshopStatus="disabled"
end
