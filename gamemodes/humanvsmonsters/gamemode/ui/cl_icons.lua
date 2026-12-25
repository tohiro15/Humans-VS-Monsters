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

-- Native scorecard symbols, scaled from a square; no extra texture assets.
function HVM.UI.DrawScoreboardIcon(kind,x,y,size,tint)
    draw.NoTexture()
    surface.SetDrawColor(tint)
    local function snap(value) return math.floor(value+0.5) end
    local stroke=math.max(1.6,size*.085)
    local function rect(a,b,w,h)
        local left,top=snap(x+a*size),snap(y+b*size)
        surface.DrawRect(left,top,math.max(1,snap(x+(a+w)*size)-left),math.max(1,snap(y+(b+h)*size)-top))
    end
    local function outline(a,b,w,h)
        surface.DrawOutlinedRect(snap(x+a*size),snap(y+b*size),snap(w*size),snap(h*size),math.max(2,snap(stroke)))
    end
    -- Thick, consistent diagonal strokes instead of one-pixel lines.
    local function line(a,b,c,d)
        local ax,ay,bx,by=x+a*size,y+b*size,x+c*size,y+d*size
        local dx,dy=bx-ax,by-ay
        local length=math.sqrt(dx*dx+dy*dy)
        if length<0.01 then return end
        local nx,ny=-dy/length*stroke/2,dx/length*stroke/2
        surface.DrawPoly({{x=ax-nx,y=ay-ny},{x=bx-nx,y=by-ny},
            {x=bx+nx,y=by+ny},{x=ax+nx,y=ay+ny}})
    end
    local function circle(a,b,r)
        local radius=r*size
        for offset=0,math.max(1,snap(stroke)-1) do
            surface.DrawCircle(x+a*size,y+b*size,math.max(1,radius-offset),tint)
        end
    end
    local function polygon(points)
        local vertices={}
        for _,p in ipairs(points) do vertices[#vertices+1]={x=x+p[1]*size,y=y+p[2]*size} end
        surface.DrawPoly(vertices)
    end
    if kind=="players" or kind=="human" then
        if kind=="players" then
            rect(.08,.27,.25,.23);rect(.03,.54,.32,.28)
            rect(.67,.27,.25,.23);rect(.65,.54,.32,.28)
        end
        draw.RoundedBox(size*.12,x+size*.35,y+size*.08,size*.3,size*.3,tint)
        draw.RoundedBox(size*.12,x+size*.24,y+size*.43,size*.52,size*.46,tint)
    elseif kind=="monster" then
        HVM.UI.DrawClaw(x,y,size,tint)
    elseif kind=="role" or kind=="staff" then
        polygon({{.12,.12},{.88,.12},{.83,.58},{.5,.9},{.17,.58}})
        surface.SetDrawColor(Color(28,40,55))
        rect(.45,.28,.1,.36);rect(.32,.41,.36,.1)
    elseif kind=="id" then
        outline(.07,.18,.86,.64)
        rect(.17,.3,.2,.2);rect(.14,.55,.26,.12)
        rect(.49,.36,.32,.08);rect(.49,.57,.24,.08)
    elseif kind=="copy" then
        outline(.12,.12,.58,.64);outline(.32,.27,.56,.64)
    elseif kind=="ping" then
        for i=0,3 do rect(.08+i*.23,.84-(i+1)*.18,.16,(i+1)*.18) end
    elseif kind=="goto" or kind=="bring" then
        outline(.12,.19,.3,.62);outline(.58,.19,.3,.62)
        if kind=="goto" then
            rect(.26,.46,.42,.09);polygon({{.59,.32},{.82,.5},{.59,.68}})
        else
            rect(.32,.46,.42,.09);polygon({{.41,.32},{.18,.5},{.41,.68}})
        end
    elseif kind=="freeze" or kind=="unfreeze" then
        if kind=="freeze" then
            line(.5,.08,.5,.92);line(.12,.28,.88,.72);line(.12,.72,.88,.28)
            line(.36,.2,.5,.34);line(.64,.2,.5,.34);line(.36,.8,.5,.66);line(.64,.8,.5,.66)
        else
            circle(.5,.5,.23)
            for i=0,7 do
                local a=i*math.pi/4
                line(.5+math.cos(a)*.32,.5+math.sin(a)*.32,.5+math.cos(a)*.46,.5+math.sin(a)*.46)
            end
        end
    elseif kind=="kick" then
        outline(.08,.12,.52,.76);rect(.35,.46,.45,.09)
        polygon({{.69,.31},{.94,.5},{.69,.69}})
    elseif kind=="ban" then
        circle(.5,.5,.4);line(.23,.23,.77,.77);line(.27,.23,.8,.76)
    elseif kind=="mute" or kind=="unmute" then
        polygon({{.08,.38},{.28,.38},{.52,.17},{.52,.83},{.28,.62},{.08,.62}})
        if kind=="mute" then line(.63,.35,.92,.66);line(.92,.35,.63,.66)
        else line(.65,.35,.74,.5);line(.74,.5,.65,.65);line(.78,.2,.92,.5);line(.92,.5,.78,.8) end
    elseif kind=="kills" then
        circle(.5,.5,.28);rect(.47,.08,.06,.22);rect(.47,.7,.06,.22)
        rect(.08,.47,.22,.06);rect(.7,.47,.22,.06)
    elseif kind=="deaths" then
        outline(.16,.12,.68,.58);rect(.31,.72,.38,.16);rect(.28,.29,.12,.14);rect(.6,.29,.12,.14)
    elseif kind=="score" then
        polygon({{.5,.08},{.92,.5},{.5,.92},{.08,.5}})
        surface.SetDrawColor(Color(28,40,55))
        rect(.46,.29,.08,.42);rect(.29,.46,.42,.08)
    elseif kind=="check" then
        line(.14,.53,.39,.78);line(.39,.78,.87,.23)
    else
        outline(.15,.15,.7,.7);rect(.34,.45,.32,.1)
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
