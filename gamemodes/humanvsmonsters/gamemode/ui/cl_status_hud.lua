-- HumanVsMonsters | Minimal health and armor HUD
-- Draws only red/blue angular bars and text. No panel or dark background.

if not CLIENT then return end

local HOOK_ID = "HVM.StatusHUD"

-- Russo One gives the angular meters a compact game-display character,
-- with the same Cyrillic font already shipped for the project's identity.
-- Keep the existing IDs; fallback handles config/screen AutoRefresh ordering.
local fonts=HVM.Config and HVM.Config.UI and HVM.Config.UI.Fonts or {}
for _,kind in ipairs({"Label","Value"}) do
    local configured=fonts["Status"..kind] or {kind=="Label" and 14 or 22,400,"Russo One"}
    surface.CreateFont("HVM.StatusHUD."..kind,{
        font=configured[3],size=configured[1],weight=configured[2],
        antialias=true,extended=true
    })
end

local function get_config()
    return HVM.Config
        and HVM.Config.UI
        and HVM.Config.UI.StatusHUD
end

local function draw_poly(points, tint)
    draw.NoTexture()
    surface.SetDrawColor(tint.r, tint.g, tint.b, tint.a)
    surface.DrawPoly(points)
end

local function make_angular_points(x, y, width, height, tip)
    return {
        { x = x, y = y + height * 0.5 },
        { x = x + tip, y = y },
        { x = x + width - tip, y = y },
        { x = x + width, y = y + height * 0.5 },
        { x = x + width - tip, y = y + height },
        { x = x + tip, y = y + height }
    }
end

local healthBar, armorBar = {}, {}

local function draw_meter(bar, label, value, maximum, x, y, width, barY, height, tip,
                          accent, track, trail, config, scale, now)
    local dx, dy = HVM.Client.UpdateBar(bar, value, maximum, now, config.Motion)
    x = x + math.Round(dx * scale)
    local offset = math.Round(dy * scale)
    barY = barY + offset
    local textY = y + offset + math.floor(8 * scale)
    local inset = math.floor(5 * scale)
    local outline = Color(0, 0, 0, 150)
    draw.SimpleTextOutlined(label, "HVM.StatusHUD.Label", x + inset, textY,
        config.LabelColor, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER, 1, outline)
    draw.SimpleTextOutlined(tostring(value), "HVM.StatusHUD.Value", x + width - inset, textY,
        accent, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER, 1, outline)

    draw_poly(make_angular_points(x, barY, width, height, tip), track)
    local fillWidth = math.floor(width * bar.fill)
    local trailWidth = math.floor(width * bar.trail)
    if trailWidth > fillWidth then
        draw_poly(make_angular_points(x, barY, trailWidth, height, math.min(tip, trailWidth * 0.35)), trail)
    end
    if fillWidth > 0 then
        draw_poly(make_angular_points(x, barY, fillWidth, height, math.min(tip, fillWidth * 0.35)), accent)
    end
end

-- Hide the stock health and armor widgets only in this gamemode.
hook.Add("HUDShouldDraw", HOOK_ID .. ".HideDefault", function(elementName)
    if elementName == "CHudHealth" or elementName == "CHudBattery" then
        return false
    end
end)

hook.Add("HUDPaint", HOOK_ID .. ".Paint", function()
    if HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive() then healthBar.maximum,armorBar.maximum=nil,nil return end
    local config = get_config()
    local ply = LocalPlayer()
    if not config or config.Enabled == false or not IsValid(ply) or not ply:Alive()
        or (HVM.AdminDuty and HVM.AdminDuty.IsAdministrative(ply))
        or (HVM.TeamPicker and HVM.TeamPicker.IsOpen) then
        healthBar.maximum, armorBar.maximum = nil, nil
        return
    end

    -- Paint before the visible health/armor text in this same HUD pass.
    if HVM.Fear and HVM.Fear.DrawVignette then HVM.Fear.DrawVignette() end
    local scale = math.Clamp(ScrH() / 1080, 0.78, 1.25)
    local width = math.floor((tonumber(config.Width) or 460) * scale)
    local height = math.floor((tonumber(config.Height) or 42) * scale)
    local bottomOffset = math.floor((tonumber(config.BottomOffset) or 34) * scale)
    local centerGap = math.floor((tonumber(config.CenterGap) or 20) * scale)

    local x = math.floor((ScrW() - width) * 0.5)
    local y = ScrH() - height - bottomOffset
    local halfWidth = math.floor((width - centerGap) * 0.5)
    local barHeight = math.max(7, math.floor((tonumber(config.BarHeight) or 12) * scale))
    local barY = y + height - barHeight
    local tip = math.max(4, math.floor((tonumber(config.TipWidth) or 13) * scale))

    local body = HVM.Monsters.GetBody(ply)
    local source = IsValid(body) and body or ply
    -- A new body starts a new pair of animation states, even at the same HP.
    if healthBar.source ~= source then
        healthBar.maximum, armorBar.maximum = nil, nil
        healthBar.source = source
    end
    local health = math.max(0, tonumber(source:Health()) or 0)
    local maxHealth = math.max(1, tonumber(source:GetMaxHealth()) or 100)
    local class = HVM.Classes.ForPlayer(ply)
    if IsValid(body) and class and class.Backend == "vjbase" then
        health = math.max(0,ply:GetNW2Int("HVM.BodyHealth",0))
        maxHealth = math.max(1,ply:GetNW2Int("HVM.BodyMaxHealth",1))
    end
    local armor = IsValid(body) and math.max(0,ply:GetNW2Int("HVM.BodyArmor",0)) or math.max(0, tonumber(ply:Armor()) or 0)
    local maxArmor = math.max(1, tonumber(config.ArmorMax) or 100)

    local now = RealTime()
    draw_meter(healthBar, "ЗДОРОВЬЕ", health, maxHealth, x, y, halfWidth, barY, barHeight, tip,
        config.HealthColor, config.HealthTrackColor, config.HealthTrailColor, config, scale, now)
    draw_meter(armorBar, "БРОНЯ", armor, maxArmor, x + halfWidth + centerGap, y, halfWidth, barY, barHeight, tip,
        config.ArmorColor, config.ArmorTrackColor, config.ArmorTrailColor, config, scale, now)
end)
