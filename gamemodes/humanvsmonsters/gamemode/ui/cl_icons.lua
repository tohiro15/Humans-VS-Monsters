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
-- Three pointed solid crown with a separate flat base; readable at a
-- small 3D2D scale, without an emoji/font fallback or fuzzy texture.
function HVM.UI.DrawAdminCrown(x,y,size,tint)
    draw.NoTexture()
    surface.SetDrawColor(tint)
    -- Draw convex pieces: surface.DrawPoly does not support a concave crown.
    local function poly(points)
        local vertices={}
        for i,p in ipairs(points) do vertices[i]={x=x+p[1]*size,y=y+p[2]*size} end
        surface.DrawPoly(vertices)
    end
    poly({{.06,.25},{.37,.50},{.13,.50}})
    poly({{.50,.07},{.69,.50},{.31,.50}})
    poly({{.94,.25},{.87,.50},{.63,.50}})
    poly({{.13,.50},{.87,.50},{.79,.76},{.21,.76}})
    surface.DrawRect(x+size*.21,y+size*.82,size*.58,size*.11)
end

-- Original monarch mask. Triangles avoid concave surface.DrawPoly input;
-- shared by large role reveal and the small world marker.
local monsterShape={
    {{.05,.07},{.09,.12},{.16,.22},{.25,.25},{.18,.43},{.10,.34},{.06,.22}},
    {{.95,.07},{.94,.22},{.90,.34},{.82,.43},{.75,.25},{.84,.22},{.91,.12}},
    {{.36,.27},{.35,.20},{.42,.09},{.50,.04},{.58,.09},{.65,.20},{.64,.27}},
    {{.18,.35},{.25,.25},{.39,.19},{.50,.21},{.61,.19},{.75,.25},{.82,.35},{.83,.56},{.76,.70},{.65,.82},{.50,.94},{.35,.82},{.24,.70},{.17,.56}},
}
local monsterEyes={
    {{.26,.45},{.31,.43},{.46,.49},{.43,.54},{.38,.56},{.30,.52}},
    {{.74,.45},{.70,.52},{.62,.56},{.57,.54},{.54,.49},{.69,.43}},
}
-- Precompute triangulation and reusable mutable draw vertices once, never
-- allocate per-frame geometry. Keep a compact five-piece silhouette for HUD.
local function geometry(shapes,triangulate)
    local out={}
    local function add(points)
        local verts={}
        for i=1,#points do verts[i]={x=0,y=0} end
        out[#out+1]={points=points,verts=verts}
    end
    for _,points in ipairs(shapes) do
        if not triangulate then add(points)
        else
            local cx,cy=0,0
            for _,p in ipairs(points) do cx=cx+p[1];cy=cy+p[2] end
            cx,cy=cx/#points,cy/#points
            for i,p in ipairs(points) do add({{cx,cy},p,points[i%#points+1]}) end
        end
    end
    return out
end
local function draw_shape(shapes,x,y,size)
    for _,part in ipairs(shapes) do
        for i,p in ipairs(part.points) do local v=part.verts[i];v.x=x+p[1]*size;v.y=y+p[2]*size end
        surface.DrawPoly(part.verts)
    end
end
local largeMonster=geometry(monsterShape,true)
local largeEyes=geometry(monsterEyes,true)
local compactMonster=geometry({
    {{.07,.08},{.34,.27},{.18,.43}},{{.93,.08},{.82,.43},{.66,.27}},
    {{.36,.27},{.50,.06},{.64,.27}},
    {{.16,.33},{.34,.23},{.66,.23},{.84,.33},{.81,.61},{.68,.78},{.50,.93},{.32,.78},{.19,.61}},
},false)
local compactEyes=geometry({{{.27,.43},{.46,.49},{.36,.56}},{{.73,.43},{.64,.56},{.54,.49}}},false)
function HVM.UI.DrawMonsterRevealIcon(x,y,size,tint)
    draw.NoTexture();surface.SetDrawColor(tint)
    draw_shape(size<=48 and compactMonster or largeMonster,x,y,size)
    surface.SetDrawColor(11,7,10,tint.a or 255)
    draw_shape(size<=48 and compactEyes or largeEyes,x,y,size)
end
local human=geometry({
    {{.38,.08},{.62,.08},{.70,.20},{.70,.36},{.60,.46},{.40,.46},{.30,.36},{.30,.20}},
    {{.28,.49},{.40,.53},{.60,.53},{.72,.49},{.86,.64},{.94,.84},{.06,.84},{.14,.64}},
},true)
function HVM.UI.DrawHumanRevealIcon(x,y,size,tint)
    draw.NoTexture();surface.SetDrawColor(tint);draw_shape(human,x,y,size)
end

-- Shared role introduction visual: no asset loading, no world rendering.
function HVM.UI.DrawRoleReveal(monster,w,h,elapsed,duration)
    local t=math.max(0,elapsed/math.max(.1,duration)*3)
    local function smooth(v) v=math.Clamp(v,0,1);return v*v*(3-2*v) end
    local reduced=HVM.Config.UI.ReducedMotion==true
    local fade=smooth((t-.20)/1.15)
    local motion=smooth((t-.28)/1.1)
    local scale=reduced and 1 or .58+.42*motion+.12*math.sin(math.pi*motion)
    local size=math.min(190,h*.28,w*.30)*scale
    local tint=monster and Color(215,55,66,255*fade) or Color(91,179,237,255*fade)
    surface.SetDrawColor(monster and 9 or 7,monster and 5 or 14,monster and 11 or 26,255)
    surface.DrawRect(0,0,w,h)
    local y=h*(monster and .37 or .40)
    if monster then HVM.UI.DrawMonsterRevealIcon(w/2-size/2,y-size/2,size,tint)
    else HVM.UI.DrawHumanRevealIcon(w/2-size/2,y-size/2,size,tint) end
    local heading=smooth((t-.9)/.75)
    draw.SimpleText(monster and "ТЬМА ВЫБРАЛА ТЕБЯ" or "ТВОЯ РОЛЬ: ЧЕЛОВЕК","HVM.UI.RoleRevealTitle",w/2,h*.57,Color(tint.r,tint.g,tint.b,255*heading),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    -- The monster CTA already states the role; don't repeat the same idea in
    -- a second subtitle. Humans retain the single brief survival instruction.
    if not monster then
        local sub=smooth((t-1.4)/.8)
        draw.SimpleText("ПОСТАРАЙТЕСЬ ВЫЖИТЬ","HVM.UI.ClassBody",w/2,h*.57+42*math.min(1,h/780),Color(232,237,245,255*sub),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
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
    local function disc(cx,cy,r)
        local points={}
        for i=0,15 do
            local angle=i*math.pi/8
            points[#points+1]={cx+math.cos(angle)*r,cy+math.sin(angle)*r}
        end
        polygon(points)
    end
    local function thin_outline(a,b,w,h)
        surface.DrawOutlinedRect(snap(x+a*size),snap(y+b*size),snap(w*size),snap(h*size),1)
    end
    if kind=="players" then
        -- Two readable profiles: large round heads, curved shoulders and
        -- negative space. No strokes or layered detail at this tiny size.
        for _,cx in ipairs({.265,.735}) do
            disc(cx,.28,.15)
            polygon({{cx-.205,.85},{cx-.205,.66},{cx-.174,.565},
                {cx-.105,.51},{cx+.105,.51},{cx+.174,.565},
                {cx+.205,.66},{cx+.205,.85}})
        end
    elseif kind=="human" then
        disc(.5,.25,.155)
        polygon({{.34,.46},{.66,.46},{.74,.61},{.74,.9},{.26,.9},{.26,.61}})
    elseif kind=="monster" then
        HVM.UI.DrawClaw(x,y,size,tint)
    elseif kind=="role" or kind=="staff" then
        polygon({{.12,.12},{.88,.12},{.83,.58},{.5,.9},{.17,.58}})
        surface.SetDrawColor(Color(28,40,55))
        rect(.45,.28,.1,.36);rect(.32,.41,.36,.1)
    elseif kind=="id" then
        thin_outline(.06,.17,.88,.66)
        disc(.26,.39,.09)
        polygon({{.17,.52},{.35,.52},{.40,.69},{.12,.69}})
        rect(.53,.36,.27,.075);rect(.53,.57,.2,.075)
    elseif kind=="copy" then
        -- Rear paper is only shown where it isn't covered by the front paper.
        rect(.12,.12,.53,.055);rect(.12,.12,.055,.55);rect(.12,.64,.12,.055)
        thin_outline(.32,.32,.56,.56)
    elseif kind=="ping" then
        for i=0,3 do rect(.08+i*.23,.84-(i+1)*.18,.16,(i+1)*.18) end
    elseif kind=="goto" or kind=="bring" then
        -- One legible arrow and a separated destination bar.
        if kind=="goto" then
            rect(.09,.45,.45,.10)
            polygon({{.50,.27},{.76,.50},{.50,.73}})
            rect(.86,.25,.07,.50)
        else
            rect(.46,.45,.45,.10)
            -- Clockwise winding is required by surface.DrawPoly.
            polygon({{.50,.27},{.50,.73},{.24,.50}})
            rect(.07,.25,.07,.50)
        end
    elseif kind=="freeze" or kind=="unfreeze" then
        if kind=="freeze" then
            -- Six equal snowflake rays, each with a matching pair of twigs.
            for i=0,5 do
                local angle=-math.pi/2+i*math.pi/3
                local dx,dy=math.cos(angle),math.sin(angle)
                line(.5,.5,.5+dx*.44,.5+dy*.44)
                local sx,sy=.5+dx*.25,.5+dy*.25
                for _,turn in ipairs({-math.pi/4,math.pi/4}) do
                    line(sx,sy,sx+math.cos(angle+turn)*.16,sy+math.sin(angle+turn)*.16)
                end
            end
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
        circle(.5,.5,.4);line(.23,.23,.77,.77)
    elseif kind=="mute" or kind=="unmute" then
        -- Two convex pieces form a crisp speaker, avoiding a concave DrawPoly.
        rect(.08,.38,.20,.24)
        polygon({{.28,.38},{.52,.17},{.52,.83},{.28,.62}})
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

-- Dedicated live-combat ability glyphs. Single-color, open silhouettes with
-- distinct meanings at 28–42 px. Picker/weapon fallback glyphs stay intact.
function HVM.UI.DrawCombatAbilityIcon(id,x,y,size,tint)
    id=tostring(id or ""):lower()
    draw.NoTexture()
    surface.SetDrawColor(tint)
    local function poly(points)
        local vertices={}
        for _,p in ipairs(points) do vertices[#vertices+1]={x=x+p[1]*size,y=y+p[2]*size} end
        surface.DrawPoly(vertices)
    end
    local function box(a,b,w,h) surface.DrawRect(x+a*size,y+b*size,w*size,h*size) end
    local function outline(a,b,w,h) surface.DrawOutlinedRect(x+a*size,y+b*size,w*size,h*size,math.max(1,size*.055)) end
    local function stroke(a,b,c,d,width)
        local dx,dy=c-a,d-b
        local length=math.sqrt(dx*dx+dy*dy)
        if length<0.001 then return end
        local half=(width or .07)/2
        local nx,ny=-dy/length*half,dx/length*half
        poly({{a-nx,b-ny},{c-nx,d-ny},{c+nx,d+ny},{a+nx,b+ny}})
    end
    local function disc(a,b,r)
        local points={}
        for i=0,15 do local angle=i*math.pi/8;points[#points+1]={a+math.cos(angle)*r,b+math.sin(angle)*r} end
        poly(points)
    end
    local function arc(cx,cy,r,from,to,width)
        local steps=math.max(4,math.ceil(math.abs(to-from)/15))
        for i=0,steps-1 do
            local a,b=math.rad(from+(to-from)*i/steps),math.rad(from+(to-from)*(i+1)/steps)
            stroke(cx+math.cos(a)*r,cy+math.sin(a)*r,cx+math.cos(b)*r,cy+math.sin(b)*r,width)
        end
    end
    local function plus(cx,cy,r,w)
        box(cx-w/2,cy-r,w,2*r)
        box(cx-r,cy-w/2,2*r,w)
    end
    if id=="build" then
        -- Hammer: head and angled handle.
        stroke(.47,.35,.76,.88,.15)
        poly({{.10,.18},{.61,.18},{.72,.27},{.72,.42},{.10,.42}})
        box(.11,.12,.19,.34)
    elseif id=="repair" then
        -- Open-ended wrench; empty jaw is visually separate from handle.
        stroke(.54,.44,.18,.81,.16)
        arc(.65,.31,.22,-10,250,.13)
    elseif id=="fortify" then
        -- Shield and centre reinforcement seam.
        stroke(.12,.15,.88,.15,.075);stroke(.88,.15,.82,.58,.075)
        stroke(.82,.58,.50,.90,.075);stroke(.50,.90,.18,.58,.075);stroke(.18,.58,.12,.15,.075)
        stroke(.50,.25,.50,.70,.09);stroke(.31,.44,.69,.44,.09)
    elseif id=="shoot" then
        -- Compact side silhouette with a clean grip and front sight.
        box(.10,.24,.77,.17);box(.73,.18,.08,.08)
        box(.14,.41,.42,.09)
        poly({{.23,.46},{.47,.46},{.38,.83},{.16,.83}})
        stroke(.53,.50,.59,.63,.055);stroke(.59,.63,.43,.63,.055)
    elseif id=="reload" then
        -- Magazine and circular movement cue.
        poly({{.18,.19},{.48,.19},{.43,.77},{.14,.77}})
        box(.13,.78,.32,.075)
        arc(.57,.48,.30,-120,100,.07)
        poly({{.48,.76},{.66,.78},{.55,.93}})
    elseif id=="focus" then
        arc(.5,.5,.28,0,360,.065);disc(.5,.5,.075)
        stroke(.5,.08,.5,.25,.07);stroke(.5,.75,.5,.92,.07)
        stroke(.08,.5,.25,.5,.07);stroke(.75,.5,.92,.5,.07)
    elseif id=="heal_other" then
        outline(.13,.27,.74,.57);outline(.35,.15,.30,.15)
        plus(.5,.55,.18,.10)
    elseif id=="heal_self" then
        -- Bandage with an outlined pad and two short seam marks.
        stroke(.15,.64,.64,.15,.075);stroke(.64,.15,.85,.36,.075)
        stroke(.85,.36,.36,.85,.075);stroke(.36,.85,.15,.64,.075)
        stroke(.32,.54,.46,.68,.055);stroke(.54,.32,.68,.46,.055)
        disc(.5,.5,.06)
    elseif id=="heal_group" then
        for _,cx in ipairs({.25,.75}) do
            disc(cx,.25,.13)
            poly({{cx-.19,.76},{cx-.19,.52},{cx-.10,.43},{cx+.10,.43},{cx+.19,.52},{cx+.19,.76}})
        end
        plus(.5,.81,.13,.075)
    elseif id=="strike" or id=="heavy" or id=="punch" or id=="punch_left" or id=="punch_right" then
        -- Fist: visible knuckles, palm/thumb and short wrist.
        for i=0,3 do
            local bx=.20+i*.15
            poly({{bx,.34},{bx,.20},{bx+.035,.15},{bx+.12,.15},{bx+.14,.20},{bx+.14,.34}})
        end
        poly({{.18,.35},{.78,.35},{.78,.58},{.66,.72},{.35,.72},{.21,.60},{.10,.48}})
        box(.36,.73,.30,.15)
    elseif id=="grab" then
        -- Open palm with separate spread fingers, unlike the closed fist.
        for i,h in ipairs({.22,.11,.08,.18}) do
            local bx=.24+(i-1)*.15
            box(bx,h,.105,.48-h)
        end
        box(.22,.46,.57,.30)
        stroke(.22,.59,.10,.41,.115)
        box(.36,.73,.31,.14)
    elseif id=="jump" then
        box(.44,.34,.12,.46)
        poly({{.23,.37},{.50,.08},{.77,.37}})
        box(.17,.85,.66,.07);box(.29,.72,.10,.06);box(.61,.72,.10,.06)
    elseif id=="interaction" then
        outline(.18,.12,.60,.78)
        stroke(.30,.23,.30,.77,.055);disc(.65,.50,.055)
    elseif id=="laugh" or id=="soundwave" or id=="echolocation" then
        poly({{.08,.38},{.28,.38},{.50,.18},{.50,.82},{.28,.62},{.08,.62}})
        arc(.52,.5,.22,-46,46,.065);arc(.52,.5,.37,-48,48,.065)
    elseif id=="swap-mode" then
        box(.18,.26,.56,.09);poly({{.66,.13},{.88,.305},{.66,.48}})
        box(.26,.64,.56,.09);poly({{.34,.51},{.34,.86},{.12,.685}})
    elseif id=="deactivate" then
        arc(.5,.5,.34,-55,235,.10)
        stroke(.50,.08,.50,.48,.11)
    elseif id=="stomp" then
        box(.31,.10,.30,.45)
        poly({{.25,.53},{.61,.53},{.80,.58},{.89,.72},{.89,.79},{.25,.79}})
        box(.20,.84,.72,.07)
        stroke(.10,.75,.03,.64,.06);stroke(.90,.77,.97,.66,.06)
    elseif id=="locked" then
        arc(.5,.34,.21,180,360,.08)
        outline(.19,.34,.62,.50);disc(.5,.54,.065);box(.47,.58,.06,.12)
    else
        HVM.UI.DrawAbilityIcon(id,x,y,size,tint)
    end
end
