-- Construction HUD: private authoritative slots, compact cached presentation.
local config=HVM.Config.Building
local slots,changedAt={},{}
local ui,theme=HVM.UI,HVM.UI.Theme
local PANEL=Color(15,24,34,238)
local SLOT=Color(29,43,57,225)
local TRACK=Color(12,21,30,220)
local FREE=Color(141,157,174,255)
local RECOVERY=Color(250,177,116,255)
local used,occupied,recovering,count=0,0,0,0
local initialized=false
local headerAt,headerFrom=0,0
local layoutVersion,layoutCache=0,nil
local function max_slots()
    return math.Clamp(math.floor(tonumber(config.MaxProps) or 10),1,63)
end
local function reduced()
    return HVM.Config.UI and HVM.Config.UI.ReducedMotion==true
end
local function fill(now)
    local t=reduced() and 1 or math.Clamp((now-headerAt)/.28,0,1)
    return headerFrom+(used-headerFrom)*(1-(1-t)^3)
end
local summary,usage="",""
local function recount(newCount,now,animate)
    local prior=fill(now)
    local prevUsed=used
    count,occupied,recovering=newCount,0,0
    for i=1,count do
        local slot=slots[i]
        if slot then
            if slot.untilTime then recovering=recovering+1 else occupied=occupied+1 end
        end
    end
    used=occupied+recovering
    if animate and used~=prevUsed then headerFrom,headerAt=prior,now
    elseif not animate then headerFrom,headerAt=used,now-.28 end
    usage=used.." / "..count
    summary="Свободно: "..(count-used)..(recovering>0 and "  ·  Восст.: "..recovering or "")
end
local function can_show(ply)
    if not IsValid(ply) or not ply:Alive() then return false end
    if ply:GetNW2Bool("HVM.Round.Downed",false) or ply:GetNW2Bool("HVM.Round.Reviving",false) then return false end
    if HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive() then return false end
    if ui.HumanRevealVisible and ui.HumanRevealVisible() then return false end
    if HVM.TeamPicker and HVM.TeamPicker.IsOpen or HVM.Scoreboard and IsValid(HVM.Scoreboard.Frame)
        or HVM.Profile and HVM.Profile.IsOpen and HVM.Profile.IsOpen() then return false end
    if gui.IsGameUIVisible and gui.IsGameUIVisible() then return false end
    local hud=GetConVar and GetConVar("cl_drawhud")
    return not hud or hud:GetBool()
end
local function active(ply)
    ply=ply or LocalPlayer()
    if not config.Enabled or not can_show(ply) then return false end
    local class=HVM.Classes.ForPlayer(ply)
    return class and class.CanBuild==true
end
local function same(a,b)
    if a==nil or b==nil then return a==b end
    return a.model==b.model and a.hp==b.hp and a.maxHealth==b.maxHealth and a.untilTime==b.untilTime
end
local function update_slot(index,slot,old,at)
    if slot and slot.model then
        local name=slot.model:match("([^/\\]+)%.mdl$") or slot.model
        slot.modelName=name:gsub("[%z\1-\31\127]"," "):sub(1,128):gsub("_"," ")
        slot.hpText=slot.maxHealth>0 and ("%d/%d HP"):format(slot.hp,slot.maxHealth) or "Без HP"
        slot.fraction=slot.maxHealth>0 and math.Clamp(slot.hp/slot.maxHealth,0,1) or 0
        if old and old.model==slot.model then slot.fitName,slot.fitVersion=old.fitName,old.fitVersion end
        if old and old.hpText==slot.hpText then slot.fitHP,slot.hpFitVersion=old.fitHP,old.hpFitVersion end
    end
    if initialized and not same(old,slot) then changedAt[index]=at end
end
net.Receive("HVM.BuildingSlots",function()
    local full=net.ReadBool()
    local old=slots
    if full then slots={} end
    local now=RealTime()
    for _=1,net.ReadUInt(6) do
        local index,kind=net.ReadUInt(6),net.ReadUInt(2)
        local slot
        if kind==1 then
            slot={ent=net.ReadEntity(),model=net.ReadString(),hp=net.ReadUInt(16),maxHealth=net.ReadUInt(16),flashUntil=net.ReadFloat()}
        elseif kind==2 then slot={untilTime=net.ReadFloat()} end
        if index>=1 and index<=63 then
            update_slot(index,slot,old[index],now)
            slots[index]=slot
        end
    end
    if full then
        for index in pairs(old) do if not slots[index] and initialized then changedAt[index]=now end end
    end
    recount(max_slots(),now,initialized)
    initialized=true
end)
local function request()
    net.Start("HVM.BuildingRequest")
    net.SendToServer()
end
hook.Add("InitPostEntity","HVM.Building.Snapshot",request)

local function layout()
    local sw,sh=ScrW(),ScrH();local n=max_slots()
    local cached=layoutCache
    if cached and cached.sw==sw and cached.sh==sh and cached.n==n and cached.revision==ui.TextLayoutRevision then return cached end
    if n~=count then recount(n,RealTime(),false) end
    local s=math.Clamp(math.min(sh/900,sw/1180),.6,1.3)
    local width=math.min(math.max(238,280*s),sw*.32)
    local detail=n<=12
    local cols=detail and 2 or math.min(8,math.max(3,math.ceil(n/8)))
    local gap=5*s
    local cellW=(width-22*s-(cols-1)*gap)/cols
    local cellH=detail and math.max(35,43*s) or math.max(20,25*s)
    local rows=math.ceil(n/cols)
    local header=math.max(49,54*s)
    local height=header+rows*cellH+(rows-1)*gap+10*s
    local y=math.max(70*s,math.min(sh*.27,sh-height-110*s))
    local x=sw-width-18*s
    cached={sw=sw,sh=sh,n=n,s=s,x=x,y=y,w=width,h=height,detail=detail,cells={},header=header,revision=ui.TextLayoutRevision}
    layoutVersion=layoutVersion+1;cached.version=layoutVersion
    for i=1,n do
        local row,col=math.floor((i-1)/cols),(i-1)%cols
        cached.cells[i]={x=x+11*s+col*(cellW+gap),y=y+header+row*(cellH+gap),w=cellW,h=cellH,index=string.format("%02d",i)}
    end
    cached.freeLabel=ui.FitText("Свободно","HVM.UI.Small",cellW-12*s)
    cached.recoveryLabel=ui.FitText("Восстановление","HVM.UI.Small",cellW-12*s)
    surface.SetFont("HVM.UI.Small")
    cached.hpWidth=math.max(1,cellW-12*s-surface.GetTextSize("00")-5)
    layoutCache=cached
    return cached
end
local summaryCache,summaryLayout
local function panel(ply)
    local l=layout();local s=l.s;local now,gameNow=RealTime(),CurTime()
    local x,y,w=l.x,l.y,l.w
    local accent=ui.Accent(ply:Team())
    draw.RoundedBox(8*s,x,y,w,l.h,PANEL)
    draw.SimpleText("ПОСТРОЙКИ","HVM.UI.Small",x+11*s,y+10*s,theme.Muted,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
    draw.SimpleText(usage,w>260 and "HVM.UI.Heading" or "HVM.UI.Body",x+w-11*s,y+7*s,theme.Text,TEXT_ALIGN_RIGHT,TEXT_ALIGN_TOP)
    if summaryCache~=summary or summaryLayout~=l.version then
        summaryCache,summaryLayout=summary,l.version
        l.summary=ui.FitText(summary,"HVM.UI.Small",w-22*s)
    end
    draw.SimpleText(l.summary,"HVM.UI.Small",x+11*s,y+l.header-25,theme.Text,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
    local barW=w-22*s
    draw.RoundedBox(2*s,x+11*s,y+l.header-8,barW,3*s,TRACK)
    local amount=math.Clamp(fill(now)/math.max(1,count),0,1)
    if amount>0 then draw.RoundedBox(2*s,x+11*s,y+l.header-8,barW*amount,3*s,used==count and RECOVERY or accent) end
    for i,cell in ipairs(l.cells) do
        local slot=slots[i]
        local cx,cy,cw,ch=cell.x,cell.y,cell.w,cell.h
        local tint=not slot and FREE or slot.untilTime and RECOVERY or slot.flashUntil and slot.flashUntil>gameNow and theme.Danger or accent
        draw.RoundedBox(4*s,cx,cy,cw,ch,SLOT)
        if slot then
            surface.SetDrawColor(tint);surface.DrawRect(cx,cy+4*s,2*s,ch-8*s)
        end
        local pulse=not reduced() and changedAt[i] and math.Clamp(1-(now-changedAt[i])/.38,0,1) or 0
        if pulse>0 then surface.SetDrawColor(tint.r,tint.g,tint.b,math.floor(60*pulse));surface.DrawRect(cx+2,cy+1,cw-3,ch-2) end
        if not l.detail then
            draw.SimpleText(cell.index,"HVM.UI.Small",cx+cw/2,cy+ch/2,tint,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        else
            draw.SimpleText(cell.index,"HVM.UI.Small",cx+6*s,cy+4*s,tint,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
            local label=l.freeLabel
            if slot and slot.untilTime then
                local seconds=math.max(0,math.ceil(slot.untilTime-gameNow))
                if slot.lastSeconds~=seconds then slot.lastSeconds=seconds;slot.timeText=seconds.." с" end
                draw.SimpleText(slot.timeText,"HVM.UI.Small",cx+cw-5*s,cy+4*s,tint,TEXT_ALIGN_RIGHT,TEXT_ALIGN_TOP)
                label=l.recoveryLabel
            elseif slot then
                if slot.hpFitVersion~=l.version then
                    slot.fitHP=ui.FitText(slot.hpText,"HVM.UI.Small",l.hpWidth)
                    slot.hpFitVersion=l.version
                end
                draw.SimpleText(slot.fitHP,"HVM.UI.Small",cx+cw-5*s,cy+4*s,tint,TEXT_ALIGN_RIGHT,TEXT_ALIGN_TOP)
                if slot.fitVersion~=l.version then
                    slot.fitName=ui.FitText(slot.modelName or "Постройка","HVM.UI.Small",cw-12*s)
                    slot.fitVersion=l.version
                end
                label=slot.fitName
                draw.RoundedBox(2*s,cx+6*s,cy+ch-5*s,cw-12*s,2*s,TRACK)
                if slot.fraction>0 then draw.RoundedBox(2*s,cx+6*s,cy+ch-5*s,(cw-12*s)*slot.fraction,2*s,tint) end
            end
            draw.SimpleText(label,"HVM.UI.Small",cx+6*s,cy+ch-math.max(18,19*s),slot and theme.Text or FREE,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
        end
    end
end
local lastBody,lastTarget,nextTrace=nil,nil,0
local targetCache={}
local function target_health(ply)
    local body=HVM.Monsters.GetBody(ply)
    local target
    if IsValid(body) then
        local now=RealTime()
        if lastBody~=body or now>=nextTrace then
            local eye=body:EyePos()
            lastTarget=util.TraceLine({start=eye,endpos=eye+ply:GetAimVector()*250,filter={ply,body},mask=MASK_SHOT}).Entity
            lastBody,nextTrace=body,now+.05
        end
        target=lastTarget
    else lastBody,lastTarget=nil,nil;target=ply:GetEyeTrace().Entity end
    if not IsValid(target) then return end
    local maximum=target:GetNW2Int("HVM.PropMaxHP",0)
    if maximum<=0 then return end
    local hp=target:GetNW2Int("HVM.PropHP",0)
    if targetCache.ent~=target or targetCache.hp~=hp or targetCache.max~=maximum then
        targetCache.ent,targetCache.hp,targetCache.max=target,hp,maximum
        targetCache.label=("%d / %d HP"):format(hp,maximum)
    end
    draw.SimpleText(targetCache.label,"HVM.UI.Body",ScrW()/2,ScrH()/2+25,theme.Text,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    if target:GetNW2Bool("HVM.PropRemovalLocked",false) then
        draw.SimpleText("Повреждена · удалить нельзя","HVM.UI.Small",ScrW()/2,ScrH()/2+43,theme.Danger,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
end
hook.Add("HUDPaint","HVM.Building.HUD",function()
    local ply=LocalPlayer()
    if not can_show(ply) then return end
    if active(ply) then panel(ply) end
    target_health(ply)
end)
local damaged={}
hook.Add("PreDrawHalos","HVM.Building.DamageHighlight",function()
    if not active() then return end
    local n,now=0,CurTime()
    for _,slot in pairs(slots) do
        if slot.flashUntil and slot.flashUntil>now and IsValid(slot.ent) then n=n+1;damaged[n]=slot.ent end
    end
    for i=#damaged,n+1,-1 do damaged[i]=nil end
    if n>0 then halo.Add(damaged,theme.Danger,2,2,1,true,false) end
end)
