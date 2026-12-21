-- HumanVsMonsters | Minimal health and armor HUD
-- Draws only red/blue angular bars and text. No panel or dark background.

if not CLIENT then return end

local HOOK_ID = "HVM.StatusHUD"

surface.CreateFont("HVM.StatusHUD.Label", {
    font = "Roboto",
    size = 13,
    weight = 700,
    antialias = true,
    extended = true
})

surface.CreateFont("HVM.StatusHUD.Value", {
    font = "Roboto",
    size = 19,
    weight = 800,
    antialias = true,
    extended = true
})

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

local function draw_angular_bar(x, y, width, height, tip, value, maxValue, accent, track)
    width = math.max(1, math.floor(width))
    height = math.max(2, math.floor(height))
    tip = math.Clamp(math.floor(tip), 1, math.floor(width * 0.25))

    local fraction = math.Clamp(
        (tonumber(value) or 0) / math.max(1, tonumber(maxValue) or 1),
        0,
        1
    )

    draw_poly(make_angular_points(x, y, width, height, tip), track)

    local filledWidth = math.floor(width * fraction)
    if filledWidth < 2 then return end

    local fillTip = math.min(tip, filledWidth * 0.35)
    local rightStart = math.max(fillTip, filledWidth - fillTip)
    local fillPoints = {
        { x = x, y = y + height * 0.5 },
        { x = x + fillTip, y = y },
        { x = x + rightStart, y = y },
        { x = x + filledWidth, y = y + height * 0.5 },
        { x = x + rightStart, y = y + height },
        { x = x + fillTip, y = y + height }
    }

    draw_poly(fillPoints, accent)
end

-- Hide the stock health and armor widgets only in this gamemode.
hook.Add("HUDShouldDraw", HOOK_ID .. ".HideDefault", function(elementName)
    if elementName == "CHudHealth" or elementName == "CHudBattery" then
        return false
    end
end)

hook.Add("HUDPaint", HOOK_ID .. ".Paint", function()
    local config = get_config()
    if not config or config.Enabled == false then return end
    if HVM.TeamPicker and HVM.TeamPicker.IsOpen then return end

    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() then return end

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

    local health = math.max(0, tonumber(ply:Health()) or 0)
    local maxHealth = math.max(1, tonumber(ply:GetMaxHealth()) or 100)
    local armor = math.max(0, tonumber(ply:Armor()) or 0)
    local maxArmor = math.max(1, tonumber(config.ArmorMax) or 100)

    local healthColor = config.HealthColor or Color(235, 78, 82, 245)
    local armorColor = config.ArmorColor or Color(73, 166, 235, 245)
    local healthTrack = config.HealthTrackColor or Color(235, 78, 82, 62)
    local armorTrack = config.ArmorTrackColor or Color(73, 166, 235, 62)
    local labelColor = config.LabelColor or Color(225, 232, 241, 240)

    local healthX = x
    local armorX = x + halfWidth + centerGap

    draw.SimpleTextOutlined(
        "ЗДОРОВЬЕ", "HVM.StatusHUD.Label",
        healthX + math.floor(5 * scale), y + math.floor(8 * scale),
        labelColor, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER,
        1, Color(0, 0, 0, 150)
    )
    draw.SimpleTextOutlined(
        tostring(health), "HVM.StatusHUD.Value",
        healthX + halfWidth - math.floor(5 * scale), y + math.floor(8 * scale),
        healthColor, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER,
        1, Color(0, 0, 0, 150)
    )

    draw.SimpleTextOutlined(
        "БРОНЯ", "HVM.StatusHUD.Label",
        armorX + math.floor(5 * scale), y + math.floor(8 * scale),
        labelColor, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER,
        1, Color(0, 0, 0, 150)
    )
    draw.SimpleTextOutlined(
        tostring(armor), "HVM.StatusHUD.Value",
        armorX + halfWidth - math.floor(5 * scale), y + math.floor(8 * scale),
        armorColor, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER,
        1, Color(0, 0, 0, 150)
    )

    draw_angular_bar(
        healthX, barY, halfWidth, barHeight, tip,
        health, maxHealth, healthColor, healthTrack
    )
    draw_angular_bar(
        armorX, barY, halfWidth, barHeight, tip,
        armor, maxArmor, armorColor, armorTrack
    )
end)
