-- Small native UI library. Load after cl_theme; no external dependencies.
local ui, theme = HVM.UI, HVM.UI.Theme

function ui.PlaySound(key)
    local path = HVM.Config.UI.Sounds[key]
    if isstring(path) and path ~= "" then surface.PlaySound(path) end
end

function ui.Label(parent, text, font, color, height)
    local panel = vgui.Create("DLabel", parent)
    panel:Dock(TOP)
    panel:SetTall(height)
    panel:SetFont("HVM.UI." .. font)
    panel:SetText(text)
    panel:SetTextColor(color or theme.Text)
    panel:SetWrap(true)
    panel:SetMouseInputEnabled(false)
    return panel
end

function ui.Button(parent, text, callback, accent)
    local button = vgui.Create("DButton", parent)
    button:SetText("")
    button.Paint = function(self, w, h)
        local enabled = self:IsEnabled()
        local color = accent and (self.HVMAccent or theme.Danger) or theme.Text
        if enabled == false then color = theme.Muted end
        ui.AngularPanel(0,0,w,h,enabled == false and theme.Raised
            or (accent and color or (self:IsHovered() and theme.Raised or theme.Surface)))
        draw.SimpleText(text,"HVM.UI.Body",w/2,h/2,
            enabled ~= false and accent and theme.Background or color,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
    button.DoClick = callback
    return button
end

function ui.Ease(amount)
    amount = math.max(0,math.min(1,amount))
    return amount*amount*(3-2*amount)
end

function ui.EntranceProgress(elapsed, delay, duration)
    return ui.Ease((elapsed-delay)/math.max(0.01,duration))
end

-- Text, not a raster logo: stays sharp at every screen size and during entrance.
function ui.BrandScale(progress)
    local fonts=HVM.Config.UI.Fonts
    return Lerp(progress,1,(fonts.Brand or {16})[1]/(fonts.IntroBrand or {38})[1])
end

function ui.DrawBrand(x, y, font, scale)
    if scale and scale~=1 then
        local matrix=Matrix()
        matrix:Translate(Vector(x,y,0))
        matrix:Scale(Vector(scale,scale,1))
        cam.PushModelMatrix(matrix,true)
        x,y=0,0
    end
    local parts={"ЛЮДИ","  VS  ","МОНСТРЫ"}
    local colors={ui.Accent(HVM.Constants.Team.HUMANS or 1),theme.Text,
        ui.Accent(HVM.Constants.Team.MONSTERS)}
    local widths, total = {},0
    surface.SetFont(font)
    for index,text in ipairs(parts) do
        widths[index]=surface.GetTextSize(text)
        total=total+widths[index]
    end
    local left=x-total/2
    for index,text in ipairs(parts) do
        draw.SimpleText(text,font,left+1,y+1,Color(0,0,0,130),TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        draw.SimpleText(text,font,left,y,colors[index],TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        left=left+widths[index]
    end
    if scale and scale~=1 then cam.PopModelMatrix() end
end

-- Fade by actual position, so a hidden outgoing card is already fully transparent.
function ui.CarouselAlpha(distance, startDistance, endDistance)
    return 255*(1-ui.Ease((math.abs(distance)-startDistance)/math.max(0.01,endDistance-startDistance)))
end

-- A soft edge veil, drawn above children (including 3D portraits), without a
-- fullscreen blur/render-target pass. Keep it outside input handling.
function ui.EdgeVeil(parent, x, y, w, h, width, color)
    local panel = vgui.Create("DPanel",parent)
    panel:SetPos(x,y)
    panel:SetSize(w,h)
    panel:SetMouseInputEnabled(false)
    panel:SetKeyboardInputEnabled(false)
    panel:SetZPos(15)
    panel.Paint = function(_,pw,ph)
        local step = width/24
        for index = 0,23 do
            local alpha = color.a*(1-ui.Ease(index/23))
            surface.SetDrawColor(color.r,color.g,color.b,alpha)
            surface.DrawRect(index*step,0,step+1,ph)
            surface.DrawRect(pw-(index+1)*step,0,step+1,ph)
        end
    end
    return panel
end
