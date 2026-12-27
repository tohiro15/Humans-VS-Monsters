-- Construction HUD: private authoritative slots, compact cached presentation.
local config=HVM.Config.Building
local slots,changedAt={},{}
local ui,theme=HVM.UI,HVM.UI.Theme
local PANEL=Color(15,24,34,238)
local SLOT=Color(29,43,57,225)
local FREE=Color(65,79,94,220)
local RECOVERY=Color(250,177,116,255)
local used,occupied,recovering,count=0,0,0,0
local earliestRecovery
local initialized=false
local layoutVersion,layoutCache=0,nil
local function max_slots()
    return math.Clamp(math.floor(tonumber(config.MaxProps) or 10),1,63)
end
local function reduced()
    return HVM.Config.UI and HVM.Config.UI.ReducedMotion==true
end
local usage,summary="",""
local function recount(newCount)
    count,occupied,recovering=newCount,0,0
    earliestRecovery=nil
    for i=1,count do
        local slot=slots[i]
        if slot then
            if slot.untilTime then
                recovering=recovering+1
                earliestRecovery=math.min(earliestRecovery or slot.untilTime,slot.untilTime)
            else occupied=occupied+1 end
        end
    end
    used=occupied+recovering
    usage=used.." / "..count
    summary="Свободно: "..(count-used)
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
local function is_builder(ply)
    if not config.Enabled then return false end
    local class=HVM.Classes.ForPlayer(ply)
    return class and class.CanBuild==true
end
local function active(ply)
    ply=ply or LocalPlayer()
    return can_show(ply) and is_builder(ply)
end
local function active_tool(ply)
    local weapon=ply.GetActiveWeapon and ply:GetActiveWeapon()
    if not IsValid(weapon) or not weapon.GetClass then return false end
    local name=weapon:GetClass()
    return name=="gmod_tool" or name=="weapon_physgun"
end
local function same(a,b)
    if a==nil or b==nil then return a==b end
    return a.model==b.model and a.hp==b.hp and a.maxHealth==b.maxHealth and a.untilTime==b.untilTime
end
local function update_slot(index,slot,old,at)
    if slot and slot.model then
        slot.fraction=slot.maxHealth>0 and math.Clamp(slot.hp/slot.maxHealth,0,1) or 0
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
    recount(max_slots())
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
    if n~=count then recount(n) end
    local s=math.Clamp(math.min(sh/900,sw/1180),.6,1.3)
    local width=math.min(math.Clamp(205*s,164,210),sw-24)
    local cols=math.min(n,12)
    local gap=math.max(2,3*s)
    local inset=math.max(8,10*s)
    local cellW=(width-2*inset-(cols-1)*gap)/cols
    local cellH=math.max(7,9*s)
    local rows=math.ceil(n/cols)
    local header=math.max(27,26*s)
    local height=header+rows*cellH+(rows-1)*gap+inset
    local y=math.max(70*s,math.min(sh*.27,sh-height-110*s))
    local x=sw-width-18*s
    cached={sw=sw,sh=sh,n=n,s=s,x=x,y=y,w=width,h=height,cells={},header=header,inset=inset,revision=ui.TextLayoutRevision}
    layoutVersion=layoutVersion+1;cached.version=layoutVersion
    for i=1,n do
        local row,col=math.floor((i-1)/cols),(i-1)%cols
        cached.cells[i]={x=x+inset+col*(cellW+gap),y=y+header+row*(cellH+gap),w=cellW,h=cellH}
    end
    layoutCache=cached
    return cached
end
local detailCache,detailSecond,detailSummary,detailVersion
local function panel(ply)
    local l=layout();local s=l.s;local now,gameNow=RealTime(),CurTime()
    local x,y,w=l.x,l.y,l.w
    local accent=ui.Accent(ply:Team())
    local motion=not reduced()
    -- Only tools expose extra slot detail; the default is one compact count
    -- and tiny status segments. Exact target HP remains by the crosshair.
    local detail=active_tool(ply)
    local extra=detail and math.max(17,19*s) or 0
    draw.RoundedBox(6*s,x,y,w,l.h+extra,PANEL)
    draw.SimpleText("ПОСТРОЙКИ","HVM.UI.Small",x+l.inset,y+l.header/2,theme.Muted,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
    draw.SimpleText(usage,"HVM.UI.Body",x+w-l.inset,y+l.header/2,theme.Text,TEXT_ALIGN_RIGHT,TEXT_ALIGN_CENTER)
    local recoveryDuration=math.max(.1,tonumber(config.RecoverySeconds) or 30)
    for i,cell in ipairs(l.cells) do
        local slot=slots[i]
        local cx,cy,cw,ch=cell.x,cell.y,cell.w,cell.h
        local tint=not slot and FREE or slot.untilTime and RECOVERY or slot.flashUntil and slot.flashUntil>gameNow and theme.Danger or accent
        draw.RoundedBox(2*s,cx,cy,cw,ch,not slot and FREE or SLOT)
        if slot then
            local fraction=slot.untilTime and math.Clamp((slot.untilTime-gameNow)/recoveryDuration,0,1) or slot.fraction or 0
            -- Health fills the blue segment; recovery uses a distinct amber
            -- track/edge even at zero while waiting for the server delta.
            if fraction>0 then draw.RoundedBox(2*s,cx,cy,cw*fraction,ch,tint) end
            surface.SetDrawColor(tint);surface.DrawRect(cx,cy+ch-2,math.min(2,cw),2)
        end
        local at=changedAt[i]
        if at then
            local pulse=motion and math.Clamp(1-(now-at)/.38,0,1) or 0
            if pulse>0 then surface.SetDrawColor(tint.r,tint.g,tint.b,math.floor(60*pulse));surface.DrawRect(cx,cy,cw,ch)
            else changedAt[i]=nil end
        end
    end
    if detail then
        local second=earliestRecovery and math.max(0,math.ceil(earliestRecovery-gameNow)) or nil
        if detailSummary~=summary or detailSecond~=second or detailVersion~=l.version then
            detailSummary,detailSecond,detailVersion=summary,second,l.version
            local value=summary..(second and " · Возврат: "..second.." с" or "")
            detailCache=ui.FitText(value,"HVM.UI.Small",w-2*l.inset)
        end
        draw.SimpleText(detailCache,"HVM.UI.Small",x+l.inset,y+l.h+extra/2-2,earliestRecovery and RECOVERY or theme.Muted,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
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
    if not IsValid(target) then targetCache.ent=nil;return end
    local maximum=target:GetNW2Int("HVM.PropMaxHP",0)
    if maximum<=0 then targetCache.ent=nil;return end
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
    if is_builder(ply) then panel(ply) end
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
