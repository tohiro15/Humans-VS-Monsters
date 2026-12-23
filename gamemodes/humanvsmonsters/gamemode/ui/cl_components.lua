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
    -- VGUI clips text before applying the model matrix. Its centered local
    -- coordinates can be negative even though the transformed logo is on-screen.
    local oldClipping = DisableClipping(true)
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
    DisableClipping(oldClipping)
end

-- Fade by actual position, so a hidden outgoing card is already fully transparent.
function ui.CarouselAlpha(distance, startDistance, endDistance)
    return 255*(1-ui.Ease((math.abs(distance)-startDistance)/math.max(0.01,endDistance-startDistance)))
end

-- Presentation follows the controlled body, independent of its NPC backend.
function ui.PlayerEntity(ply)
    if not IsValid(ply) then return end
    return HVM.Monsters.GetBody(ply) or ply
end

function ui.PlayerModel(ply)
    local source=ui.PlayerEntity(ply)
    if not IsValid(source) then return end
    local class=HVM.Classes.ForPlayer(ply)
    local model=source:GetModel()
    -- A missing/not-yet-networked body must not expose the hidden proxy model.
    if source==ply and class and class.EntityClass then model=HVM.Classes.PreviewModel(class) end
    if isstring(model) and model~="" and model~="models/error.mdl" and util.IsValidModel(model) then
        return model
    end
end

-- Zoom the local image inside its clipped icon, without rebuilding the shared
-- spawnicon texture or changing how the model appears elsewhere in QMenu.
function ui.ModelIcon(parent,model,size,zoom)
    local icon=vgui.Create("SpawnIcon",parent)
    icon:SetSize(size,size)
    icon:SetModel(model)
    icon:SetMouseInputEnabled(false)
    icon:SetKeyboardInputEnabled(false)
    zoom=math.max(1,math.min(3,tonumber(zoom) or 1))
    if zoom>1 then
        icon.PerformLayout=function(self)
            if not IsValid(self.Icon) then return end
            local w,h=self:GetWide(),self:GetTall()
            self.Icon:SetSize(w*zoom,h*zoom)
            self.Icon:SetPos(w*(1-zoom)/2,h*(1-zoom)/2)
        end
    end
    return icon
end

function ui.DrawNameplate(name, className, accent, config, opacity)
    local nameFont,classFont="HVM.PlayerNames.Name","HVM.PlayerNames.Class"
    local paddingX,paddingY=config.PaddingX,config.PaddingY
    local maxWidth=math.max(40,config.MaxWidth)
    name=ui.FitText(name,nameFont,maxWidth)
    className=ui.FitText(className,classFont,maxWidth)
    surface.SetFont(nameFont)
    local nw,nh=surface.GetTextSize(name)
    surface.SetFont(classFont)
    local cw,ch=surface.GetTextSize(className)
    local gap=className~="" and config.LineGap or 0
    if className=="" then ch=0 end
    local w,h=math.max(nw,cw)+paddingX*2,nh+ch+gap+paddingY*2
    ui.AngularPanel(-w/2,-h,w,h,Color(theme.Background.r,theme.Background.g,theme.Background.b,config.BackgroundAlpha*opacity))
    draw.SimpleText(name,nameFont,1,-h+paddingY+nh/2+1,Color(0,0,0,150*opacity),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    draw.SimpleText(name,nameFont,0,-h+paddingY+nh/2,Color(theme.Text.r,theme.Text.g,theme.Text.b,255*opacity),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    if className~="" then
        draw.SimpleText(className,classFont,0,-h+paddingY+nh+gap+ch/2,
            Color(accent.r,accent.g,accent.b,230*opacity),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
    surface.SetDrawColor(accent.r,accent.g,accent.b,170*opacity)
    surface.DrawRect(-w/2+paddingX,-2,w-paddingX*2,2)
end

