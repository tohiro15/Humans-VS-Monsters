-- Shared visual vocabulary for new MVP screens.
HVM.UI = HVM.UI or {}
HVM.UI.Theme = HVM.Config.UI.Theme

function HVM.UI.Accent(teamID)
    local side = HVM.Teams.GetConfig(teamID)
    return side and (side.TextColor or side.Color) or HVM.UI.Theme.Text
end

-- Angular, lightly backed surfaces echo the health/armor silhouettes.
function HVM.UI.AngularPanel(x, y, w, h, color)
    local cut = math.min(8, h/4, w/4)
    draw.NoTexture()
    surface.SetDrawColor(color)
    surface.DrawPoly({{x=x+cut,y=y},{x=x+w,y=y},{x=x+w,y=y+h-cut},
        {x=x+w-cut,y=y+h},{x=x,y=y+h},{x=x,y=y+cut}})
end

function HVM.UI.FitText(text, font, maxWidth)
    surface.SetFont(font)
    if surface.GetTextSize(text) <= maxWidth then return text end
    for length = (utf8.len(text) or 0)-1, 1, -1 do
        local clipped = utf8.sub(text, 1, length) .. "…"
        if surface.GetTextSize(clipped) <= maxWidth then return clipped end
    end
    return "…"
end

-- Cover crop anchored to the image's top, preserving faces on wide cards.
function HVM.UI.ArtUV(w, h, iw, ih, zoom)
    local u, v = 1, 1
    if iw > 0 and ih > 0 then
        local ratio = iw/ih
        if w/h < ratio then u=w/h/ratio else v=ratio/(w/h) end
    end
    u, v = u/(zoom or 1), v/(zoom or 1)
    return (1-u)/2, 0, (1+u)/2, v
end

-- Mask the material itself, rather than placing a square image on a rounded base.
-- Used only in panel Paint (never around DModelPanel's separate 3D pass).
function HVM.UI.RoundedImage(radius, x, y, w, h, paint)
    render.ClearStencil()
    render.SetStencilEnable(true)
    render.SetStencilWriteMask(255)
    render.SetStencilTestMask(255)
    render.SetStencilReferenceValue(1)
    render.SetStencilCompareFunction(STENCIL_ALWAYS)
    render.SetStencilPassOperation(STENCIL_REPLACE)
    render.SetStencilFailOperation(STENCIL_KEEP)
    render.SetStencilZFailOperation(STENCIL_KEEP)
    render.OverrideColorWriteEnable(true, false)
    draw.RoundedBox(radius, x, y, w, h, color_white)
    render.OverrideColorWriteEnable(false)
    render.SetStencilCompareFunction(STENCIL_EQUAL)
    render.SetStencilPassOperation(STENCIL_KEEP)
    paint()
    render.SetStencilEnable(false)
end
for name, data in pairs(HVM.Config.UI.Fonts) do
    surface.CreateFont("HVM.UI." .. name, {
        font = "Roboto", size = data[1], weight = data[2], extended = true, antialias = true
    })
end
