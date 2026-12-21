-- HumanVsMonsters | Custom minimal crosshair

if not CLIENT then return end

local HOOK_ID = "HVM.CustomCrosshair"

-- Hide the built-in Garry's Mod crosshair, without disabling the rest of the HUD.
hook.Add("HUDShouldDraw", HOOK_ID .. ".HideDefault", function(elementName)
    if elementName == "CHudCrosshair" then
        return false
    end
end)

-- Draw our own compact center point during normal gameplay only.
hook.Add("HUDPaint", HOOK_ID .. ".Paint", function()
    if HVM.TeamPicker and HVM.TeamPicker.IsOpen then return end

    local config = HVM.Config
        and HVM.Config.UI
        and HVM.Config.UI.Crosshair

    if not config or not config.Enabled then return end

    local size = math.max(1, math.floor(tonumber(config.Size) or 2))
    local outlineSize = math.max(0, math.floor(tonumber(config.OutlineSize) or 0))

    local x = math.floor(ScrW() * 0.5)
    local y = math.floor(ScrH() * 0.5)

    if outlineSize > 0 then
        surface.SetDrawColor(config.OutlineColor or color_black)
        surface.DrawRect(
            x - size * 0.5 - outlineSize,
            y - size * 0.5 - outlineSize,
            size + outlineSize * 2,
            size + outlineSize * 2
        )
    end

    surface.SetDrawColor(config.Color or color_white)
    surface.DrawRect(
        x - size * 0.5,
        y - size * 0.5,
        size,
        size
    )
end)
