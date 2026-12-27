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

-- Reuse each meter's polygon and temporary text colors. DrawPoly consumes
-- the vertices synchronously; the next strip can safely reuse the same table.
local function new_meter()
    return {points={{},{},{},{},{},{}}, labelTint=Color(0,0,0), valueTint=Color(0,0,0),outline=Color(0,0,0,150)}
end

local function draw_poly(points, x, y, width, height, tip, tint, opacity)
    points[1].x,points[1].y=x,y+height*0.5
    points[2].x,points[2].y=x+tip,y
    points[3].x,points[3].y=x+width-tip,y
    points[4].x,points[4].y=x+width,y+height*0.5
    points[5].x,points[5].y=x+width-tip,y+height
    points[6].x,points[6].y=x+tip,y+height
    draw.NoTexture()
    surface.SetDrawColor(tint.r,tint.g,tint.b,math.floor(tint.a*opacity+0.5))
    surface.DrawPoly(points)
end

local healthBar, armorBar = new_meter(),new_meter()
local layout={progress=0,target=0}
local function reset_meters()
    healthBar.maximum,armorBar.maximum=nil,nil
    layout.at=nil
end

local function armor_progress(armor,now)
    local target=armor>0 and 1 or 0
    if not layout.at then
        layout.progress,layout.target=target,target
    else
        local dt=math.Clamp(now-layout.at,0,0.1)/0.28
        -- Sample the old trajectory before changing its direction, including
        -- a pickup during a disappearing animation.
        layout.progress=math.Clamp(layout.progress+(layout.target==1 and dt or -dt),0,1)
        layout.target=target
    end
    layout.at=now
    local t=layout.progress
    return t*t*(3-2*t)
end

local function fade_color(out,tint,opacity)
    out.r,out.g,out.b,out.a=tint.r,tint.g,tint.b,math.floor(tint.a*opacity+0.5)
    return out
end

local function draw_meter(bar, label, value, maximum, x, y, width, barY, height, tip,
                          accent, track, trail, config, scale, now, opacity)
    local dx, dy = HVM.Client.UpdateBar(bar, value, maximum, now, config.Motion)
    x = x + math.Round(dx * scale)
    local offset = math.Round(dy * scale)
    barY = barY + offset
    local textY = y + offset + math.floor(8 * scale)
    local inset = math.floor(5 * scale)
    if bar.textValue~=value then bar.textValue,bar.text=value,tostring(value) end
    bar.outline.a=math.floor(150*opacity+0.5)
    draw.SimpleTextOutlined(label, "HVM.StatusHUD.Label", x + inset, textY,
        fade_color(bar.labelTint,config.LabelColor,opacity), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER, 1, bar.outline)
    draw.SimpleTextOutlined(bar.text, "HVM.StatusHUD.Value", x + width - inset, textY,
        fade_color(bar.valueTint,accent,opacity), TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER, 1, bar.outline)

    draw_poly(bar.points,x,barY,width,height,tip,track,opacity)
    local fillWidth = math.floor(width * bar.fill)
    local trailWidth = math.floor(width * bar.trail)
    if trailWidth > fillWidth then
        draw_poly(bar.points,x,barY,trailWidth,height,math.min(tip,trailWidth*0.35),trail,opacity)
    end
    if fillWidth > 0 then
        draw_poly(bar.points,x,barY,fillWidth,height,math.min(tip,fillWidth*0.35),accent,opacity)
    end
end

-- Hide the stock health and armor widgets only in this gamemode.
hook.Add("HUDShouldDraw", HOOK_ID .. ".HideDefault", function(elementName)
    if elementName == "CHudHealth" or elementName == "CHudBattery" then
        return false
    end
end)

hook.Add("HUDPaint", HOOK_ID .. ".Paint", function()
    if HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive() then reset_meters() return end
    local config = get_config()
    local ply = LocalPlayer()
    if not config or config.Enabled == false or not IsValid(ply) or not ply:Alive()
        or (HVM.AdminDuty and HVM.AdminDuty.IsAdministrative(ply))
        or (HVM.TeamPicker and HVM.TeamPicker.IsOpen) then
        reset_meters()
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
        reset_meters()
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
    local progress=armor_progress(armor,now)
    local centerSoon=(ScrW()-halfWidth)*0.5
    local healthX=math.floor(Lerp(progress,centerSoon,x)+0.5)
    local armorX=math.floor(Lerp(progress,centerSoon,x+halfWidth+centerGap)+0.5)
    -- Draw armor first so it emerges from behind the health meter. Its fade
    -- prevents double text while the two meters overlap near the center.
    if progress>0 then
        draw_meter(armorBar, "БРОНЯ", armor, maxArmor, armorX, y, halfWidth, barY, barHeight, tip,
            config.ArmorColor, config.ArmorTrackColor, config.ArmorTrailColor, config, scale, now, progress)
    else
        armorBar.maximum=nil
    end
    draw_meter(healthBar, "ЗДОРОВЬЕ", health, maxHealth, healthX, y, halfWidth, barY, barHeight, tip,
        config.HealthColor, config.HealthTrackColor, config.HealthTrailColor, config, scale, now, 1)
end)
