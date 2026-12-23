-- Gamemode content is mounted locally; resource files support ordinary downloads.
-- For public servers, package content into Workshop as described in ASSETS.md.
for _, name in ipairs({ "faction_humans", "faction_monsters", "builder", "fighter", "medic" }) do
    resource.AddFile("materials/hvm/art/" .. name .. ".png")
end
resource.AddFile("resource/fonts/RussoOne-Regular.ttf")
resource.AddFile("resource/fonts/PT_Sans-Web-Regular.ttf")
