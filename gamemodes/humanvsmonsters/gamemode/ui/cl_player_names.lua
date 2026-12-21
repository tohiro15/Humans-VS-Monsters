-- HumanVsMonsters | Minimal friendly overhead nameplates
-- Draws only living teammates. Enemy names are never shown.

if not CLIENT then return end

local HOOK_ID = "HVM.PlayerNames"
local FONT_NAME = "HVM.PlayerNames.Badge"

local function get_config()
    return HVM.Config
        and HVM.Config.UI
        and HVM.Config.UI.PlayerNames
end

local function get_team_settings(teamID)
    local teams = HVM.Config and HVM.Config.Teams
    if not teams then return nil end

    if teams.Humans and teams.Humans.ID == teamID then
        return teams.Humans
    end

    if teams.Monsters and teams.Monsters.ID == teamID then
        return teams.Monsters
    end

    return nil
end

local function make_color_with_alpha(color, alpha)
    color = color or Color(255, 255, 255)
    return Color(color.r, color.g, color.b, alpha)
end

local fontConfig = get_config() or {}
surface.CreateFont(FONT_NAME, {
    font = "Roboto",
    size = math.max(1, tonumber(fontConfig.FontSize) or 96),
    weight = math.max(1, tonumber(fontConfig.FontWeight) or 650),
    antialias = true,
    extended = true
})

-- Garry's Mod paints the default name + health display through
-- HUDDrawTargetID. CTargetID is not a HUDShouldDraw element, so hiding
-- "CHudTargetID" there does not suppress the stock hover label.
-- Returning false here stops the inherited Sandbox target-ID drawing.
hook.Add("HUDDrawTargetID", HOOK_ID .. ".HideDefaultTargetID", function()
    return false
end)

local function get_nameplate_position(target, heightOffset)
    -- World-space AABB keeps the label centered over the actual model bounds,
    -- instead of assuming the entity origin is the horizontal center.
    local worldMins, worldMaxs = target:WorldSpaceAABB()
    local centerX = (worldMins.x + worldMaxs.x) * 0.5
    local centerY = (worldMins.y + worldMaxs.y) * 0.5

    return Vector(centerX, centerY, worldMaxs.z + heightOffset)
end

hook.Add("PostPlayerDraw", HOOK_ID .. ".DrawFriendlyNames", function(target)
    local config = get_config()
    if not config or config.Enabled == false then return end
    if HVM.TeamPicker and HVM.TeamPicker.IsOpen then return end

    local viewer = LocalPlayer()
    if not IsValid(viewer) or not viewer:Alive() then return end
    if not IsValid(target) or target == viewer or not target:IsPlayer() then return end
    if not target:Alive() then return end

    local viewerTeam = viewer:Team()
    local teamSettings = get_team_settings(viewerTeam)
    if not teamSettings or viewerTeam ~= target:Team() then return end

    local maxDistance = math.max(1, tonumber(config.MaxDistance) or 650)
    if viewer:GetPos():DistToSqr(target:GetPos()) > maxDistance * maxDistance then
        return
    end

    local playerName = target:Nick()
    if not isstring(playerName) or playerName == "" then return end

    local fontScale = math.Clamp(tonumber(config.Scale) or 0.045, 0.02, 0.08)
    local paddingX = math.Clamp(tonumber(config.PaddingX) or 13, 4, 32)
    local paddingY = math.Clamp(tonumber(config.PaddingY) or 7, 2, 20)
    local cornerRadius = math.Clamp(tonumber(config.CornerRadius) or 12, 2, 24)
    local heightOffset = tonumber(config.HeightOffset) or 5

    surface.SetFont(FONT_NAME)
    local textWidth, textHeight = surface.GetTextSize(playerName)
    local badgeWidth = textWidth + paddingX * 2
    local badgeHeight = textHeight + paddingY * 2

    local teamColor = teamSettings.Color or Color(220, 220, 220)
    local textColor = teamSettings.TextColor or teamColor
    local borderColor = make_color_with_alpha(teamColor, tonumber(config.BorderAlpha) or 135)
    local backgroundColor = config.BackgroundColor or Color(8, 13, 20, 218)

    local position = get_nameplate_position(target, heightOffset)
    local viewAngles = viewer:EyeAngles()
    local billboardAngle = Angle(0, viewAngles.y - 90, 90)

    cam.Start3D2D(position, billboardAngle, fontScale)
        -- A thin team-coloured rim around a compact dark pill.
        draw.RoundedBox(
            cornerRadius,
            -badgeWidth * 0.5,
            -badgeHeight * 0.5,
            badgeWidth,
            badgeHeight,
            borderColor
        )
        draw.RoundedBox(
            math.max(1, cornerRadius - 1),
            -badgeWidth * 0.5 + 1,
            -badgeHeight * 0.5 + 1,
            badgeWidth - 2,
            badgeHeight - 2,
            backgroundColor
        )
        draw.SimpleText(
            playerName,
            FONT_NAME,
            0,
            0,
            textColor,
            TEXT_ALIGN_CENTER,
            TEXT_ALIGN_CENTER
        )
    cam.End3D2D()
end)
