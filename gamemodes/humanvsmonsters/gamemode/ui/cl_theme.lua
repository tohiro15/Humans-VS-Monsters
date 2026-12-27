-- Shared visual vocabulary for new MVP screens.
HVM.UI = HVM.UI or {}
HVM.UI.Theme = HVM.Config.UI.Theme
-- Cached layouts compare this revision after shared fonts are recreated by
-- AutoRefresh. No per-frame font recreation or unbounded string cache.
HVM.UI.TextLayoutRevision=(HVM.UI.TextLayoutRevision or 0)+1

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

-- Explicit wrapping gives carousel titles a measured height, including long names.
function HVM.UI.WrapText(text, font, maxWidth)
    surface.SetFont(font)
    local lines, line = {}, ""
    -- Lua 5.1's locale-sensitive %S may classify UTF-8 continuation bytes
    -- as whitespace (e.g. D0 A0, Cyrillic capital R). Only split ASCII space.
    for word in text:gmatch("[^ \t\r\n\f\v]+") do
        local candidate = line == "" and word or line .. " " .. word
        if line ~= "" and surface.GetTextSize(candidate) > maxWidth then
            lines[#lines+1], line = line, ""
        end
        -- Also handle a single word wider than the card, without clipping UTF-8.
        for index = 1, utf8.len(word) or 0 do
            local character = utf8.sub(word, index, index)
            if index == 1 and line ~= "" then line = line .. " " end
            if line ~= "" and surface.GetTextSize(line .. character) > maxWidth then
                lines[#lines+1], line = line, ""
            end
            line = line .. character
        end
    end
    if line ~= "" then lines[#lines+1] = line end
    local _, height = surface.GetTextSize("Аg")
    return table.concat(lines, "\n"), math.max(1,#lines) * (height or 24)
end

-- An untextured convex polygon has real cut-out corners. RoundedBox's corner
-- textures contain transparent pixels which can still write rectangular stencil.
function HVM.UI.RoundedVertices(radius, x, y, w, h)
    radius = math.max(0, math.min(radius, w/2, h/2))
    local vertices = {}
    for corner, center in ipairs({{x+w-radius,y+radius},{x+w-radius,y+h-radius},
        {x+radius,y+h-radius},{x+radius,y+radius}}) do
        for step = 0, 8 do
            local angle = math.rad((corner-2)*90 + step*90/8)
            vertices[#vertices+1] = {x=center[1]+math.cos(angle)*radius,
                y=center[2]+math.sin(angle)*radius}
        end
    end
    return vertices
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
    draw.NoTexture()
    surface.SetDrawColor(color_white)
    surface.DrawPoly(HVM.UI.RoundedVertices(radius, x, y, w, h))
    render.OverrideColorWriteEnable(false)
    render.SetStencilCompareFunction(STENCIL_EQUAL)
    render.SetStencilPassOperation(STENCIL_KEEP)
    paint()
    render.SetStencilEnable(false)
end
for name, data in pairs(HVM.Config.UI.Fonts) do
    surface.CreateFont("HVM.UI." .. name, {
        font = data[3] or "Roboto", size = data[1], weight = data[2], extended = true, antialias = true
    })
end

local fonts = HVM.Config.UI.Fonts
local activeSize = (fonts.CardTitle or {18})[1]
local sideSize = (fonts.CardSideTitle or {21})[1]
for size = math.min(activeSize,sideSize), math.max(activeSize,sideSize) do
    surface.CreateFont("HVM.UI.CardTitle." .. size, {
        font=(fonts.CardTitle or {})[3] or "Roboto", size=size,
        weight=(fonts.CardTitle or {18,700})[2], extended=true, antialias=true
    })
end
function HVM.UI.CardTitleFont(open)
    return "HVM.UI.CardTitle." .. math.floor(Lerp(open,sideSize,activeSize)+0.5)
end
