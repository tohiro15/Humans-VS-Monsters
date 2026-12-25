-- Gamemode content is mounted locally; resource files support ordinary downloads.
-- For public servers, package content into Workshop as described in ASSETS.md.
for _, name in ipairs({ "faction_humans", "faction_monsters", "builder", "fighter", "medic" }) do
    resource.AddFile("materials/hvm/art/" .. name .. ".png")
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
