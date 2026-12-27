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
-- Compatibility entry point: both TAB and overhead labels use one crown.
function HVM.UI.DrawAdminCrown(x,y,size,tint)
    HVM.UI.DrawIcon("crown",x,y,size,tint)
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

-- Canonical small glyphs. All normalized geometry is prepared once. A
-- renderer only scales existing clockwise convex polygons; empty pixels
-- remain transparent rather than being painted with a guessed UI background.
local function box(a,b,w,h)
    return {{a,b},{a+w,b},{a+w,b+h},{a,b+h}}
end
local function stroke(a,b,c,d,width)
    local dx,dy=c-a,d-b
    local length=math.sqrt(dx*dx+dy*dy)
    local nx,ny=-dy/length*width/2,dx/length*width/2
    return {{a-nx,b-ny},{c-nx,d-ny},{c+nx,d+ny},{a+nx,b+ny}}
end
local function disc_points(cx,cy,radius,segments)
    segments=segments or 16
    local points={}
    for i=0,segments-1 do local a=i*math.pi*2/segments;points[#points+1]={cx+math.cos(a)*radius,cy+math.sin(a)*radius} end
    return points
end
local function rounded_rect(a,b,w,h,r)
    local points={}
    r=math.min(r,w/2,h/2)
    local centers={{a+w-r,b+r},{a+w-r,b+h-r},{a+r,b+h-r},{a+r,b+r}}
    for corner,center in ipairs(centers) do
        local start=(corner-2)*math.pi/2
        for i=0,4 do
            local angle=start+i*math.pi/8
            points[#points+1]={center[1]+r*math.cos(angle),center[2]+r*math.sin(angle)}
        end
    end
    return points
end
local function capsule(parts,a,b,c,d,width)
    parts[#parts+1]=stroke(a,b,c,d,width)
    parts[#parts+1]=disc_points(a,b,width/2,24)
    parts[#parts+1]=disc_points(c,d,width/2,24)
end
local function arc_band(parts,cx,cy,outer,inner,from,to,segments)
    local step=(to-from)/segments
    for i=0,segments-1 do
        local a,b=math.rad(from+i*step),math.rad(from+(i+1)*step)
        local ca,sa,cb,sb=math.cos(a),math.sin(a),math.cos(b),math.sin(b)
        parts[#parts+1]={{cx+outer*ca,cy+outer*sa},{cx+outer*cb,cy+outer*sb},
            {cx+inner*cb,cy+inner*sb},{cx+inner*ca,cy+inner*sa}}
    end
end
-- Useful for circular level badges: same smooth convex disc at every
-- resolution, no bitmap or per-frame vertex allocation.
local roundDisc=geometry({disc_points(0,0,1,32)},false)
function HVM.UI.DrawDisc(cx,cy,radius,tint)
    if radius<=0 then return end
    draw.NoTexture();surface.SetDrawColor(tint);draw_shape(roundDisc,cx,cy,radius)
end
local crown=geometry({
    {{.07,.23},{.40,.47},{.17,.54}},
    {{.50,.07},{.73,.49},{.27,.49}},
    {{.93,.23},{.83,.54},{.60,.47}},
    {{.14,.43},{.86,.43},{.77,.73},{.23,.73}},
    box(.23,.80,.54,.12),
},false)
-- Rounded skull with actual, curved negative-space eye sockets and a
-- separate condensed jaw. The strip mesh never paints over the eye holes.
local skullParts={}
local dome={}
local eyeY,eyeR=.46,.115
local brow=eyeY-eyeR
for i=0,16 do
    local a=math.pi+i*math.pi/16
    dome[#dome+1]={.5+.385*math.cos(a),brow+.29*math.sin(a)}
end
skullParts[#skullParts+1]=dome
for i=0,9 do
    local a,b=-math.pi/2+i*math.pi/10,-math.pi/2+(i+1)*math.pi/10
    local y1,y2=eyeY+eyeR*math.sin(a),eyeY+eyeR*math.sin(b)
    local d1,d2=eyeR*math.cos(a),eyeR*math.cos(b)
    local l1,l2=.115+.055*i/10,.115+.055*(i+1)/10
    skullParts[#skullParts+1]={{l1,y1},{.33-d1,y1},{.33-d2,y2},{l2,y2}}
    skullParts[#skullParts+1]={{.33+d1,y1},{.67-d1,y1},{.67-d2,y2},{.33+d2,y2}}
    skullParts[#skullParts+1]={{.67+d1,y1},{1-l1,y1},{1-l2,y2},{.67+d2,y2}}
end
skullParts[#skullParts+1]=box(.17,.575,.66,.035)
skullParts[#skullParts+1]={{.17,.61},{.50,.61},{.425,.71},{.24,.71}}
skullParts[#skullParts+1]={{.50,.61},{.83,.61},{.76,.71},{.575,.71}}
skullParts[#skullParts+1]=rounded_rect(.26,.705,.48,.225,.065)
local skull=geometry(skullParts,false)
-- Gavel and striking block communicate moderation/authority without
-- introducing yet another shield or confusing it with a builder's hammer.
local adminAction=geometry({
    stroke(.36,.30,.80,.74,.12),
    stroke(.20,.42,.48,.14,.19),
    stroke(.16,.47,.23,.40,.25),stroke(.45,.17,.52,.10,.25),
    box(.12,.78,.45,.08),box(.08,.88,.53,.06),
},false)
local pistolParts={
    rounded_rect(.08,.20,.83,.21,.045),rounded_rect(.17,.145,.09,.065,.022),rounded_rect(.77,.14,.09,.07,.022),
    rounded_rect(.13,.39,.49,.09,.035),
    {{.15,.45},{.37,.45},{.31,.80},{.27,.86},{.13,.86},{.10,.81}},
}
capsule(pistolParts,.47,.46,.54,.60,.06)
capsule(pistolParts,.54,.60,.47,.65,.06)
capsule(pistolParts,.47,.65,.30,.65,.06)
local pistol=geometry(pistolParts,false)
local hammer=geometry({
    rounded_rect(.09,.16,.83,.26,.055),
    rounded_rect(.07,.125,.22,.33,.045),rounded_rect(.71,.145,.21,.29,.045),
    rounded_rect(.43,.38,.14,.53,.045),rounded_rect(.405,.69,.19,.24,.05),
},false)
local wrenchParts={}
capsule(wrenchParts,.29,.72,.56,.45,.145)
arc_band(wrenchParts,.69,.28,.22,.122,0,270,18)
arc_band(wrenchParts,.23,.78,.145,.072,0,360,24)
local wrench=geometry(wrenchParts,false)
local reloadParts={
    {{.12,.20},{.42,.20},{.43,.30},{.36,.74},{.31,.79},{.10,.79},{.08,.72}},
    rounded_rect(.07,.76,.32,.09,.035),
}
arc_band(reloadParts,.61,.48,.29,.205,-110,100,16)
reloadParts[#reloadParts+1]={{.42,.72},{.65,.78},{.50,.92}}
local reloadMagazine=geometry(reloadParts,false)
-- Rounded glove: all four fingers share one top line, width and spacing.
-- The thumb is short and separate from the fingertip row; a full palm
-- and the cuff distinguish grasping from the compact striking fist.
local grabParts={rounded_rect(.215,.40,.59,.37,.13)}
for i=0,3 do
    grabParts[#grabParts+1]=rounded_rect(.24+i*.145,.135,.115,.405,.0575)
end
grabParts[#grabParts+1]=rounded_rect(.36,.72,.30,.19,.065)
capsule(grabParts,.24,.58,.105,.425,.145)
local grabHand=geometry(grabParts,false)
local trophyParts={
    {{.27,.15},{.73,.15},{.70,.41},{.62,.55},{.50,.62},{.38,.55},{.30,.41}},
    rounded_rect(.44,.55,.12,.22,.035),rounded_rect(.29,.76,.42,.13,.05),
}
arc_band(trophyParts,.25,.31,.15,.083,90,270,12)
arc_band(trophyParts,.75,.31,.15,.083,-90,90,12)
local trophy=geometry(trophyParts,false)
local checkParts={}
capsule(checkParts,.16,.53,.39,.76,.105);capsule(checkParts,.39,.76,.85,.25,.105)
local confirmed=geometry(checkParts,false)
local xpParts={}
capsule(xpParts,.21,.49,.50,.20,.11);capsule(xpParts,.50,.20,.79,.49,.11)
capsule(xpParts,.21,.80,.50,.51,.11);capsule(xpParts,.50,.51,.79,.80,.11)
local experience=geometry(xpParts,false)
local medkit=geometry({
    stroke(.35,.25,.35,.13,.075),stroke(.35,.13,.65,.13,.075),stroke(.65,.13,.65,.25,.075),
    stroke(.13,.30,.87,.30,.085),stroke(.87,.30,.87,.84,.085),
    stroke(.87,.84,.13,.84,.085),stroke(.13,.84,.13,.30,.085),
    box(.455,.40,.09,.34),box(.33,.525,.34,.09),
},false)
-- One person and an adjacent medical cross: immediate self-heal meaning.
local healSelf=geometry({
    disc_points(.31,.26,.15),
    {{.09,.86},{.09,.65},{.14,.55},{.22,.49},{.40,.49},{.48,.55},{.53,.65},{.53,.86}},
    box(.69,.43,.105,.36),box(.56,.557,.36,.106),
},false)
-- The group-heal mark is a two-person emblem in a circular frame, with
-- one separate medical cross centered below their shoulders.
local healGroupParts={}
for i=0,23 do
    local a,b=i*math.pi/12,(i+1)*math.pi/12
    local ca,sa,cb,sb=math.cos(a),math.sin(a),math.cos(b),math.sin(b)
    healGroupParts[#healGroupParts+1]={{.5+.47*ca,.5+.47*sa},{.5+.47*cb,.5+.47*sb},
        {.5+.39*cb,.5+.39*sb},{.5+.39*ca,.5+.39*sa}}
end
healGroupParts[#healGroupParts+1]=disc_points(.34,.32,.10)
healGroupParts[#healGroupParts+1]=disc_points(.66,.32,.10)
healGroupParts[#healGroupParts+1]={{.21,.61},{.21,.50},{.27,.45},{.41,.45},{.47,.50},{.47,.61}}
healGroupParts[#healGroupParts+1]={{.53,.61},{.53,.50},{.59,.45},{.73,.45},{.79,.50},{.79,.61}}
healGroupParts[#healGroupParts+1]=box(.452,.65,.096,.18)
healGroupParts[#healGroupParts+1]=box(.40,.692,.20,.096)
local healGroup=geometry(healGroupParts,false)
local groupHead=geometry({disc_points(0,0,1)},false)
local groupSquareHead=geometry({
    {{-.70,-1},{.70,-1},{.91,-.91},{1,-.70},{1,.70},{.91,.91},{.70,1},
        {-.70,1},{-.91,.91},{-1,.70},{-1,-.70},{-.91,-.91}},
},false)
local groupShoulders=geometry({
    {{-.205,.85},{-.205,.66},{-.174,.565},{-.105,.51},{.105,.51},{.174,.565},{.205,.66},{.205,.85}},
},false)
local function draw_players(x,y,size,tint)
    -- One deliberately round head and one softly squared head, aligned to
    -- the same bounds and integer pixel phase; shoulders remain symmetric.
    draw.NoTexture();surface.SetDrawColor(tint)
    local yy=math.floor(y+.5)
    local cy=math.floor(y+size*.28+.5)
    local radius=math.max(1,math.floor(size*.15+.5))
    for i=1,2 do
        local cx=math.floor(x+size*(i==1 and .265 or .735)+.5)
        draw_shape(i==1 and groupHead or groupSquareHead,cx,cy,radius)
        draw_shape(groupShoulders,cx,yy,size)
    end
end
local cogShapes={}
for i=0,15 do
    local a,b=i*math.pi/8,(i+1)*math.pi/8
    local ca,sa,cb,sb=math.cos(a),math.sin(a),math.cos(b),math.sin(b)
    cogShapes[#cogShapes+1]={{.5+.34*ca,.5+.34*sa},{.5+.34*cb,.5+.34*sb},
        {.5+.20*cb,.5+.20*sb},{.5+.20*ca,.5+.20*sa}}
end
for i=0,7 do
    local a=i*math.pi/4
    cogShapes[#cogShapes+1]=stroke(.5+.29*math.cos(a),.5+.29*math.sin(a),
        .5+.46*math.cos(a),.5+.46*math.sin(a),.15)
end
local cog=geometry(cogShapes,false)
local closeGlyph=geometry({stroke(.26,.26,.74,.74,.10),stroke(.26,.74,.74,.26,.10)},false)
local slashShapes={}
local slash={{.04,.10},{.09,.06},{.15,.10},{.22,.28},{.30,.55},{.365,.83},{.37,.93},
    {.24,.68},{.14,.42},{.07,.23},{.04,.14}}
for finger=0,2 do
    local points={}
    for i,p in ipairs(slash) do points[i]={p[1]+finger*.26,p[2]} end
    slashShapes[#slashShapes+1]=points
end
local claws=geometry(slashShapes,false)
-- These rects are intentionally pixel-for-pixel the approved TAB detail icon.
local chartHeights={.34,.57,.83}
local function draw_profile_chart(x,y,size,tint)
    surface.SetDrawColor(tint)
    local bar=math.max(1,math.floor(size*.18))
    local gap=math.max(1,math.floor(size*.12))
    local base=y+size-2
    for i,height in ipairs(chartHeights) do
        local h=math.floor(size*height)
        surface.DrawRect(x+2+(i-1)*(bar+gap),base-h,bar,h)
    end
    surface.DrawRect(x+1,base+1,math.min(size-1,3*bar+2*gap+2),1)
end
-- Four equally wide bars on one snapped baseline, even at 14/18/21 px.
local function draw_ping(x,y,size,tint)
    surface.SetDrawColor(tint)
    local bar=math.max(1,math.floor(size*.16+.5))
    local gap=math.max(1,math.floor(size*.075+.5))
    local left=math.floor(x+(size-4*bar-3*gap)/2+.5)
    local base=math.floor(y+size*.87+.5)
    local step=math.max(1,math.floor(size*.185+.5))
    for i=1,4 do surface.DrawRect(left+(i-1)*(bar+gap),base-i*step,bar,i*step) end
end
local sharedGeometry={
    crown=crown,skull=skull,deaths=skull,staff=adminAction,admin_action=adminAction,admin_shield=adminAction,
    pistol=pistol,shoot=pistol,medkit=medkit,heal_other=medkit,heal_self=healSelf,heal_group=healGroup,
    settings=cog,cog=cog,claw=claws,claws=claws,close=closeGlyph,
    build=hammer,repair=wrench,reload=reloadMagazine,grab=grabHand,
    score=trophy,xp=experience,experience=experience,check=confirmed,confirm=confirmed,
}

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
    HVM.UI.DrawIcon("claw",x,y,size,tint)
end

-- Native scorecard symbols, scaled from a square; no extra texture assets.
local function draw_scoreboard_legacy(kind,x,y,size,tint)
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
    if kind=="human" then
        disc(.5,.25,.155)
        polygon({{.34,.46},{.66,.46},{.74,.61},{.74,.9},{.26,.9},{.26,.61}})
    elseif kind=="role" then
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
    else
        outline(.15,.15,.7,.7);rect(.34,.45,.32,.1)
    end
end

-- Shared, screen-independent icon API. Native panels retain the legacy
-- wrappers below during incremental adoption; the approved glyphs keep
-- their previous semantics (TAB's monster role symbol remains claw marks).
local combatGlyphs={
    build=true,repair=true,fortify=true,reload=true,focus=true,strike=true,heavy=true,punch=true,
    punch_left=true,punch_right=true,grab=true,jump=true,interaction=true,laugh=true,
    soundwave=true,echolocation=true,["swap-mode"]=true,deactivate=true,stomp=true,locked=true,
}
function HVM.UI.DrawIcon(kind,x,y,size,tint)
    if type(size)~="number" or size<=0 or not tint then return end
    local shapes=sharedGeometry[kind]
    if shapes then
        draw.NoTexture();surface.SetDrawColor(tint);draw_shape(shapes,x,y,size)
    elseif kind=="players" then draw_players(x,y,size,tint)
    elseif kind=="profile_chart" then draw_profile_chart(x,y,size,tint)
    elseif kind=="ping" then draw_ping(x,y,size,tint)
    elseif kind=="monster" then HVM.UI.DrawMonsterRevealIcon(x,y,size,tint)
    elseif kind=="human_reveal" then HVM.UI.DrawHumanRevealIcon(x,y,size,tint)
    elseif kind=="typing" or kind=="voice" then HVM.UI.DrawCommunicationIcon(kind,x,y,size,tint)
    elseif combatGlyphs[kind] and HVM.UI.DrawCombatAbilityIcon then HVM.UI.DrawCombatAbilityIcon(kind,x,y,size,tint)
    else draw_scoreboard_legacy(kind,x,y,size,tint) end
end
function HVM.UI.DrawScoreboardIcon(kind,x,y,size,tint)
    HVM.UI.DrawIcon(kind=="monster" and "claw" or kind,x,y,size,tint)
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
    if sharedGeometry[id] then HVM.UI.DrawIcon(id,x,y,size,tint);return end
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
    elseif id == "fortify" then
        surface.DrawRect(x + size*0.42, y + size*0.28, size*0.16, size*0.6)
        surface.DrawRect(x + size*0.16, y + size*0.12, size*0.68, size*0.23)
    else HVM.UI.DrawClaw(x, y, size, tint) end
end

-- Dedicated live-combat ability glyphs. Single-color, open silhouettes with
-- distinct meanings at 28–42 px. Picker/weapon fallback glyphs stay intact.
function HVM.UI.DrawCombatAbilityIcon(id,x,y,size,tint)
    id=tostring(id or ""):lower()
    if sharedGeometry[id] then HVM.UI.DrawIcon(id,x,y,size,tint);return end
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
    if id=="fortify" then
        -- Shield and centre reinforcement seam.
        stroke(.12,.15,.88,.15,.075);stroke(.88,.15,.82,.58,.075)
        stroke(.82,.58,.50,.90,.075);stroke(.50,.90,.18,.58,.075);stroke(.18,.58,.12,.15,.075)
        stroke(.50,.25,.50,.70,.09);stroke(.31,.44,.69,.44,.09)
    elseif id=="focus" then
        arc(.5,.5,.28,0,360,.065);disc(.5,.5,.075)
        stroke(.5,.08,.5,.25,.07);stroke(.5,.75,.5,.92,.07)
        stroke(.08,.5,.25,.5,.07);stroke(.75,.5,.92,.5,.07)
    elseif id=="strike" or id=="heavy" or id=="punch" or id=="punch_left" or id=="punch_right" then
        -- Fist: visible knuckles, palm/thumb and short wrist.
        for i=0,3 do
            local bx=.20+i*.15
            poly({{bx,.34},{bx,.20},{bx+.035,.15},{bx+.12,.15},{bx+.14,.20},{bx+.14,.34}})
        end
        poly({{.18,.35},{.78,.35},{.78,.58},{.66,.72},{.35,.72},{.21,.60},{.10,.48}})
        box(.36,.73,.30,.15)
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
