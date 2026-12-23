-- Small deterministic vector icons shared by reticle, killfeed and ability HUD.
HVM.UI = HVM.UI or {}

-- Status glyphs share the same vector/color system as ability icons. Both fit
-- inside a square so nameplates can measure their row without overlapping text.
function HVM.UI.DrawCommunicationIcon(kind,x,y,size,tint)
    draw.NoTexture()
    surface.SetDrawColor(tint)
    if kind=="typing" then
        surface.DrawOutlinedRect(x+size*.08,y+size*.12,size*.84,size*.58,math.max(1,size*.055))
        surface.DrawPoly({{x=x+size*.24,y=y+size*.66},{x=x+size*.49,y=y+size*.66},{x=x+size*.24,y=y+size*.9}})
        for i=0,2 do surface.DrawRect(x+size*(.25+i*.21),y+size*.36,size*.08,size*.08) end
    elseif kind=="voice" then
        surface.DrawPoly({{x=x+size*.35,y=y+size*.12},{x=x+size*.41,y=y+size*.06},
            {x=x+size*.59,y=y+size*.06},{x=x+size*.65,y=y+size*.12},
            {x=x+size*.65,y=y+size*.5},{x=x+size*.59,y=y+size*.56},
            {x=x+size*.41,y=y+size*.56},{x=x+size*.35,y=y+size*.5}})
        surface.DrawRect(x+size*.22,y+size*.4,size*.06,size*.26)
        surface.DrawRect(x+size*.72,y+size*.4,size*.06,size*.26)
        surface.DrawRect(x+size*.22,y+size*.63,size*.56,size*.06)
        surface.DrawRect(x+size*.47,y+size*.69,size*.06,size*.19)
        surface.DrawRect(x+size*.32,y+size*.88,size*.36,size*.06)
    end
end
function HVM.UI.DrawClaw(x, y, size, tint)
    draw.NoTexture()
    surface.SetDrawColor(tint)
    for finger = 0, 2 do
        local function point(t, edge)
            local px = 0.1 + finger * 0.24 + 0.34 * t - 0.1 * t * t
            local py = 0.08 + 0.84 * t
            local thickness = (0.055 * (1 - t) + 0.004) * edge
            return { x = x + (px + thickness) * size, y = y + py * size }
        end
        for segment = 0, 5 do
            local a, b = segment / 6, (segment + 1) / 6
            surface.DrawPoly({ point(a, -1), point(a, 1), point(b, 1), point(b, -1) })
        end
    end
end

function HVM.UI.DrawWeaponIcon(weapon, x, y, w, h, alpha)
    local class = weapon:GetClass()
    if killicon.Exists(class) then
        local iw, ih = killicon.GetSize(class, true)
        if iw and ih and iw > 0 and ih > 0 then
            local scale = math.min(w/iw,h/ih)
            local transform = Matrix()
            transform:Translate(Vector(x+(w-iw*scale)/2,y+(h-ih*scale)/2,0))
            transform:Scale(Vector(scale,scale,1))
            cam.PushModelMatrix(transform)
            killicon.Render(0,0,class,alpha,true)
            cam.PopModelMatrix()
            return
        end
    end
    if isnumber(weapon.WepSelectIcon) then
        local iw,ih = surface.GetTextureSize(weapon.WepSelectIcon)
        if not iw or not ih or iw<=0 or ih<=0 then iw,ih=1,1 end
        local scale = math.min(w/iw,h/ih)
        local dw,dh = iw*scale,ih*scale
        surface.SetTexture(weapon.WepSelectIcon)
        surface.SetDrawColor(235,241,245,alpha)
        surface.DrawTexturedRect(x+(w-dw)/2,y+(h-dh)/2,dw,dh)
        return
    end
    local icon = class:find("medkit",1,true) and "heal_other"
        or ((class:find("physgun",1,true) or class == "gmod_tool") and "build")
        or (class == "weapon_fists" and "heavy") or "shoot"
    local size = math.min(w,h)
    HVM.UI.DrawAbilityIcon(icon,x+(w-size)/2,y+(h-size)/2,size,Color(235,241,245,alpha))
end

function HVM.UI.DrawAbilityIcon(id, x, y, size, tint)
    draw.NoTexture()
    surface.SetDrawColor(tint)
    if id == "locked" then
        surface.DrawCircle(x+size*.5,y+size*.34,size*.23,tint)
        surface.DrawRect(x+size*.17,y+size*.38,size*.66,size*.52)
    elseif id == "stomp" then
        -- A boot silhouette with heel and sole, distinct from a hand attack.
        surface.DrawPoly({{x=x+size*.35,y=y+size*.08},{x=x+size*.66,y=y+size*.08},
            {x=x+size*.63,y=y+size*.56},{x=x+size*.9,y=y+size*.69},
            {x=x+size*.9,y=y+size*.87},{x=x+size*.23,y=y+size*.87},
            {x=x+size*.23,y=y+size*.6},{x=x+size*.35,y=y+size*.5}})
        surface.DrawRect(x+size*.18,y+size*.93,size*.76,size*.055)
    elseif id == "heavy" or id == "punch" then
        surface.DrawPoly({{x=x+size*.18,y=y+size*.13},{x=x+size*.73,y=y+size*.13},
            {x=x+size*.85,y=y+size*.38},{x=x+size*.73,y=y+size*.64},
            {x=x+size*.62,y=y+size*.64},{x=x+size*.62,y=y+size*.91},
            {x=x+size*.32,y=y+size*.91},{x=x+size*.32,y=y+size*.64},
            {x=x+size*.12,y=y+size*.5}})
    elseif id == "soundwave" or id == "echolocation" then
        for index = 1, 3 do surface.DrawCircle(x + size / 2, y + size / 2, size * index / 7, tint) end
    elseif id == "shoot" then
        surface.DrawRect(x + size*0.1, y + size*0.25, size*0.8, size*0.22)
        surface.DrawRect(x + size*0.22, y + size*0.42, size*0.2, size*0.4)
        surface.DrawOutlinedRect(x + size*0.4, y + size*0.43, size*0.25, size*0.2)
    elseif id == "reload" then
        for index = 0, 2 do
            local bx = x + size*(0.15 + index*0.27)
            surface.DrawRect(bx, y + size*0.3, size*0.16, size*0.5)
            surface.DrawPoly({{x=bx,y=y+size*0.3},{x=bx+size*0.08,y=y+size*0.12},{x=bx+size*0.16,y=y+size*0.3}})
        end
    elseif id == "build" or id == "repair" or id == "fortify" then
        surface.DrawRect(x + size*0.42, y + size*0.28, size*0.16, size*0.6)
        surface.DrawRect(x + size*0.16, y + size*0.12, size*0.68, size*0.23)
    elseif id == "heal_other" or id == "heal_self" or id == "heal_group" then
        surface.SetDrawColor(tint)
        surface.DrawRect(x + size * 0.4, y + size * 0.1, size * 0.2, size * 0.8)
        surface.DrawRect(x + size * 0.1, y + size * 0.4, size * 0.8, size * 0.2)
    else HVM.UI.DrawClaw(x, y, size, tint) end
end
