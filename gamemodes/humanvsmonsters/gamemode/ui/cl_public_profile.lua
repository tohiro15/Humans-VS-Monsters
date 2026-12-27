-- One native VGUI profile over TAB. On demand only; no F4 browser or personal
-- information is shared with this view. Closing TAB invalidates requests.
if not CLIENT then return end
local public=HVM.PublicProfile
local ui=HVM.UI
if IsValid(public.Frame) then public.Frame:Remove() end
public.Frame=nil
local pending,data,status,tab,headerLevel,nextPoll
local sequence,nextRequest=0,0
local cache={}
local cacheSeconds,pollSeconds,requestTimeout=12,8,4
local levelFont="HVM.PublicProfile.Level"
surface.CreateFont(levelFont,{font="Roboto",size=32,weight=600,antialias=true,extended=true})
local tabs={
    {name="Общая",prefix="overall",color=Color(164,190,224),cards={
        {"УБИЙСТВА","overall.kills"},{"СМЕРТИ","overall.deaths"},{"К/Д","overall.kd"},
        {"НАНЕСЕНО УРОНА","overall.damage"},{"ВСЕГО ОЧКОВ","overall.points"},{"ЛУЧШИЙ СЧЁТ","overall.bestPoints"},
        {"ПОБЕДЫ В РАУНДАХ","overall.rounds.won"},{"ПОРАЖЕНИЯ","overall.rounds.lost"},{"НИЧЬИ","overall.rounds.drawn"},
        {"ПОБЕДЫ В МАТЧАХ","overall.matches.won"},{"ПОРАЖЕНИЯ В МАТЧАХ","overall.matches.lost"},{"НИЧЬИ В МАТЧАХ","overall.matches.drawn"},
    }},
    {name="Люди",prefix="human",color=Color(127,187,255),cards={
        {"РАУНДОВ НАЧАТО","human.starts"},{"ПОБЕДЫ","human.won"},{"ПОРАЖЕНИЯ","human.lost"},
        {"НИЧЬИ","human.drawn"},{"УБИЙСТВА","human.kills"},{"СМЕРТИ","human.deaths"},
        {"К/Д","human.kd"},{"НАНЕСЕНО УРОНА","human.damage"},{"ОЧКИ","human.points"},
        {"ЛУЧШИЙ СЧЁТ","human.bestPoints"},{"ПОСТРОЙКИ","human.propsBuilt"},{"РЕМОНТ (HP)","human.repairs"},
        {"ПОДНЯТО СОЮЗНИКОВ","human.revives"},{"ВОССТАНОВЛЕНО HP","human.healed"},{"ВЫЖИВАНИЯ","human.survived"},
    }},
    {name="Монстры",prefix="monster",color=Color(255,154,142),cards={
        {"РАУНДОВ НАЧАТО","monster.starts"},{"ПОБЕДЫ","monster.won"},{"ПОРАЖЕНИЯ","monster.lost"},
        {"НИЧЬИ","monster.drawn"},{"УБИЙСТВА","monster.kills"},{"СМЕРТИ","monster.deaths"},
        {"К/Д","monster.kd"},{"НАНЕСЕНО УРОНА","monster.damage"},{"ОЧКИ","monster.points"},
        {"ЛУЧШИЙ СЧЁТ","monster.bestPoints"},{"ПОСТРОЕК УНИЧТОЖЕНО","monster.propsDestroyed"},
    }},
}
local function sound(key)if ui.PlaySound then ui.PlaySound(key) end end
local function fit(text,font,w)return ui.FitText and ui.FitText(text,font,math.max(w,1)) or text end
local function valid_target(ply,uid,id)
    return public.IsTarget(ply) and ply:UserID()==uid and ply:SteamID64()==id
end
function public.Close()
    local old=public.Frame
    -- Retire before Remove: VGUI can invoke child Paint/Think callbacks in
    -- the closing frame, or after a new profile has already been opened.
    public.Frame,pending,data,status,tab,headerLevel,nextPoll=nil,nil,nil,nil,nil,nil,nil
    if IsValid(old) then old:Remove() end
end
local function trim_cache()
    local oldestKey,oldest,count
    count=0
    for key,entry in pairs(cache) do
        if RealTime()>=entry.expires or not valid_target(entry.ply,entry.uid,key) then cache[key]=nil
        else count=count+1;if not oldest or entry.expires<oldest then oldestKey,oldest=key,entry.expires end end
    end
    if count>=8 then cache[oldestKey]=nil end
end
local function cached(ply,uid,id)
    local entry=cache[id]
    if entry and entry.ply==ply and entry.uid==uid and RealTime()<entry.expires then return entry end
end
local function queue_request(ply,uid,id)
    sequence=sequence%65535+1
    pending={ply=ply,uid=uid,id=id,token=sequence,index=ply:EntIndex()}
    if not data then status="Загрузка статистики…" end
end
local function visibly_open()
    local frame=public.Frame
    local parent=HVM.Scoreboard and HVM.Scoreboard.Frame
    return IsValid(frame) and IsValid(parent)
        and (not frame.IsVisible or frame:IsVisible())
        and (not parent.IsVisible or parent:IsVisible())
        and not (gui and gui.IsGameUIVisible and gui.IsGameUIVisible())
end
local function maybe_send()
    if not pending or pending.sent or RealTime()<nextRequest or not visibly_open() then return end
    if not valid_target(pending.ply,pending.uid,pending.id) then public.Close();return end
    nextRequest=RealTime()+1.05;pending.sent=RealTime()
    net.Start(public.Request);net.WriteUInt(pending.token,16);net.WriteUInt(pending.index,16)
    net.WriteUInt(pending.uid,32);net.WriteString(pending.id);net.SendToServer()
end
net.Receive(public.Response,function(length)
    if length~=72 and length~=72+#public.Fields*32 then return end
    local token,index,uid=net.ReadUInt(16),net.ReadUInt(16),net.ReadUInt(32)
    local level,ready=net.ReadUInt(7),net.ReadBool()
    if not pending or not IsValid(public.Frame) or pending.token~=token or pending.index~=index or pending.uid~=uid
        or not valid_target(pending.ply,uid,pending.id) or length~=(ready and 72+#public.Fields*32 or 72) then return end
    -- The public roster scalar may have updated while the request was in flight.
    headerLevel=public.Level(pending.ply) or (level<=100 and level or nil)
    local now=RealTime()
    if ready then
        local values,changed={},not data
        for _,field in ipairs(public.Fields) do
            local value=net.ReadUInt(32)
            values[field]=value
            if not changed and data[field]~=value then changed=true end
        end
        -- Repeated identical responses keep the existing grid layout and text
        -- cache. Updating statistics does not replay the entrance animation.
        if changed then data=values end
        status=nil
        trim_cache()
        cache[pending.id]={ply=pending.ply,uid=pending.uid,data=data,updated=now,expires=now+cacheSeconds}
    else
        status=data and "Данные временно не обновляются" or "Статистика пока недоступна"
    end
    nextPoll=now+pollSeconds
    pending=nil
end)
local function value_of(field,prefix)
    if not data then return "—" end
    if field==prefix..".kd" then
        local kills,deaths=data[prefix..".kills"] or 0,data[prefix..".deaths"] or 0
        return deaths>0 and string.format("%.2f",kills/deaths):gsub("%.",",") or tostring(kills)
    end
    local value=data[field]
    if value==nil then return "—" end
    local digits=string.format("%.0f",value):reverse():gsub("(%d%d%d)","%1 "):reverse():gsub("^ ","")
    return digits
end
local function button(parent,label,click,paint,owns)
    local b=vgui.Create("DButton",parent)
    b:SetText("");b:SetCursor("hand")
    b.Paint=function(self,w,h)
        if not owns() then return end
        if paint then paint(self,w,h);return end
        draw.RoundedBox(6,0,0,w,h,self:IsHovered() and ui.Theme.Raised or ui.Theme.Surface)
        draw.SimpleText(label,"HVM.UI.ScoreboardRole",w/2,h/2,ui.Theme.Text,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
    b.OnCursorEntered=function()if owns() then sound("ScoreboardPlayerHover") end end
    b.DoClick=function()if owns() then sound("ScoreboardPlayerSelect");click() end end
    return b
end
function public.Open(ply)
    local scoreboard=HVM.Scoreboard
    if not scoreboard or not IsValid(scoreboard.Frame) or not public.IsTarget(ply) then return false end
    local uid,id=ply:UserID(),ply:SteamID64()
    if type(id)~="string" or #id~=17 or not id:match("^%d+$") then return false end
    public.Close();tab=1;headerLevel=public.Level(ply)
    local lastPublicLevel=headerLevel
    local entry=cached(ply,uid,id)
    if entry then data=entry.data;nextPoll=math.max(RealTime(),entry.updated+pollSeconds)
    else queue_request(ply,uid,id) end
    local parent=scoreboard.Frame
    local layer=vgui.Create("DPanel",parent)
    public.Frame=layer
    -- Every callback belongs to one concrete opening, not merely a global
    -- tab index. An obsolete layer cannot paint, close or change a new one.
    local function owns()
        return public.Frame==layer and scoreboard.Frame==parent and IsValid(layer) and IsValid(parent)
    end
    layer:SetPos(0,0);layer:SetSize(parent:GetWide(),parent:GetTall());layer:SetZPos(31000)
    layer:SetMouseInputEnabled(true);layer:SetKeyboardInputEnabled(false)
    local scrim=Color(5,9,15,222)
    layer.Paint=function(_,w,h)if owns() then draw.RoundedBox(12,0,0,w,h,scrim) end end
    if layer.SetAlpha and layer.AlphaTo then layer:SetAlpha(0);layer:AlphaTo(255,.18,0) end
    local w,h=math.min(880,parent:GetWide()-20),parent:GetTall()-20
    local card=vgui.Create("DPanel",layer);card:SetPos((parent:GetWide()-w)/2,10);card:SetSize(w,h)
    local nickname,revision=ply:Nick(),ui.TextLayoutRevision
    local function fit_name(name) return fit(name,"HVM.Scoreboard.ProfileName",math.max(40,w-202)) end
    local displayName=fit_name(nickname)
    local bannerColor=Color(7,10,14)
    local closeTint,closeHover=Color(255,108,115),Color(255,159,165)
    local statusKey,statusCaption
    card.Paint=function(_,cw,ch)
        if not owns() then return end
        draw.RoundedBox(12,0,0,cw,ch,ui.Theme.Border)
        draw.RoundedBox(10,1,1,cw-2,ch-2,ui.Theme.Background)
        local accent=tabs[tab].color
        -- Separate toolbar and an intentionally neutral banner. This
        -- reserves the exact future customization area without artwork.
        draw.SimpleText("СТАТИСТИКА ИГРОКА","HVM.Scoreboard.Section",17,26,ui.Theme.Muted,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        draw.RoundedBox(8,12,52,cw-24,72,bannerColor)
        draw.RoundedBox(2,12,52,3,72,accent)
        draw.SimpleText(displayName,"HVM.Scoreboard.ProfileName",78,88,ui.Theme.Text,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        if data and status then
            if statusKey~=status then
                statusKey=status;statusCaption=fit(status,"HVM.Scoreboard.Meta",cw-202)
            end
            draw.SimpleText(statusCaption,"HVM.Scoreboard.Meta",78,110,ui.Theme.Muted,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        end
        -- The larger level tile has its own dark background and team accent.
        local bx=cw-110
        local levelAccent=headerLevel~=nil and accent or ui.Theme.Muted
        draw.RoundedBox(8,bx,57,89,61,Color(levelAccent.r,levelAccent.g,levelAccent.b,95))
        draw.RoundedBox(7,bx+1,58,87,59,ui.Theme.Background)
        draw.SimpleText("УРОВЕНЬ","HVM.Scoreboard.Section",bx+44,70,ui.Theme.Muted,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        draw.SimpleText(headerLevel==nil and "—" or tostring(headerLevel),levelFont,bx+44,95,levelAccent,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
    local avatar=vgui.Create("AvatarImage",card);avatar:SetPos(21,64);avatar:SetSize(48,48);avatar:SetMouseInputEnabled(false)
    if avatar.SetPlayer then avatar:SetPlayer(ply,64) end
    local close=button(card,"",public.Close,function(self,bw,bh)
        local hover=self:IsHovered()
        local tint=hover and closeHover or closeTint
        draw.RoundedBox(7,0,0,bw,bh,Color(tint.r,tint.g,tint.b,hover and 68 or 35))
        if ui.DrawIcon then ui.DrawIcon("close",(bw-25)/2,(bh-25)/2,25,tint)
        else
            surface.SetDrawColor(tint)
            local x,y=bw/2,bh/2
            surface.DrawLine(x-6,y-6,x+6,y+6);surface.DrawLine(x-6,y-5,x+6,y+7)
            surface.DrawLine(x-6,y+6,x+6,y-6);surface.DrawLine(x-6,y+7,x+6,y-5)
        end
    end,owns);close:SetPos(w-51,8);close:SetSize(36,36)
    if close.SetTooltip then close:SetTooltip("Закрыть") end
    local scroll=vgui.Create("DScrollPanel",card);scroll:SetPos(16,181);scroll:SetSize(w-32,math.max(1,h-197))
    local grid=vgui.Create("DPanel",scroll);grid:Dock(TOP)
    local columns= w>=520 and 3 or 2
    local cardHeight,gap=70,9
    local paintCache={}
    local function resize_grid()
        if not owns() then return end
        grid:SetTall(math.max(cardHeight,math.ceil(#tabs[tab].cards/columns)*(cardHeight+gap)))
        if scroll.GetVBar then local bar=scroll:GetVBar();if IsValid(bar) and bar.SetScroll then bar:SetScroll(0) end end
    end
    grid.Paint=function(_,gw,gh)
        if not owns() then return end
        if not data then
            if paintCache.status~=status or paintCache.statusWidth~=gw then
                paintCache.status,paintCache.statusWidth=status,gw
                paintCache.statusText=fit(status or "Статистика недоступна","HVM.Scoreboard.Meta",gw-12)
            end
            draw.SimpleText(paintCache.statusText,"HVM.Scoreboard.Meta",gw/2,30,ui.Theme.Muted,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
            return
        end
        local spec=tabs[tab]
        local each=math.max(1,(gw-(columns-1)*gap)/columns)
        if paintCache.data~=data or paintCache.tab~=tab or paintCache.width~=gw then
            paintCache.data,paintCache.tab,paintCache.width=data,tab,gw
            paintCache.cards={}
            for i,item in ipairs(spec.cards) do
                paintCache.cards[i]={title=fit(item[1],"HVM.Scoreboard.Section",each-26),value=fit(value_of(item[2],spec.prefix),"HVM.Scoreboard.StatValue",each-26)}
            end
        end
        for i,item in ipairs(paintCache.cards) do
            local x=((i-1)%columns)*(each+gap);local y=math.floor((i-1)/columns)*(cardHeight+gap)
            draw.RoundedBox(8,x,y,each,cardHeight,ui.Theme.Border)
            draw.RoundedBox(7,x+1,y+1,each-2,cardHeight-2,ui.Theme.Surface)
            draw.RoundedBox(2,x+7,y+11,2,cardHeight-22,spec.color)
            draw.SimpleText(item.title,"HVM.Scoreboard.Section",x+15,y+20,ui.Theme.Muted,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
            draw.SimpleText(item.value,"HVM.Scoreboard.StatValue",x+15,y+46,ui.Theme.Text,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        end
    end
    local tabGap=10
    local buttonWidth=(w-32-2*tabGap)/3
    for i,spec in ipairs(tabs) do
        local index=i
        local selectedBorder=Color(spec.color.r,spec.color.g,spec.color.b,95)
        local b=button(card,spec.name,function()
            if tab==index then return end
            tab=index;resize_grid()
            if grid.SetAlpha and grid.AlphaTo then grid:SetAlpha(155);grid:AlphaTo(255,.15,0) end
        end,function(self,bw,bh)
            local selected=tab==index
            draw.RoundedBox(7,0,0,bw,bh,selected and selectedBorder or ui.Theme.Border)
            draw.RoundedBox(6,1,1,bw-2,bh-2,(selected or self:IsHovered()) and ui.Theme.Raised or ui.Theme.Surface)
            if selected then draw.RoundedBox(2,8,bh-4,bw-16,3,spec.color) end
            draw.SimpleText(spec.name,"HVM.UI.ScoreboardRole",bw/2,bh/2,selected and spec.color or ui.Theme.Text,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        end,owns)
        b:SetPos(16+(i-1)*(buttonWidth+tabGap),134);b:SetSize(buttonWidth,36)
    end
    resize_grid()
    local escapeHeld=input and input.IsKeyDown and KEY_ESCAPE and input.IsKeyDown(KEY_ESCAPE)
    layer.Think=function()
        if public.Frame~=layer then return end
        if not owns() or not valid_target(ply,uid,id) then public.Close();return end
        local escape=input and input.IsKeyDown and KEY_ESCAPE and input.IsKeyDown(KEY_ESCAPE)
        if escape and not escapeHeld then public.Close();return end
        escapeHeld=escape
        if not visibly_open() then return end
        local currentName=ply:Nick()
        if revision~=ui.TextLayoutRevision then
            -- Font reloads invalidate fitted strings even at the same panel width.
            revision=ui.TextLayoutRevision
            paintCache,statusKey,nickname={},nil,nil
        end
        if nickname~=currentName then nickname=currentName;displayName=fit_name(nickname) end
        local currentLevel=public.Level(ply)
        if currentLevel~=lastPublicLevel then lastPublicLevel=currentLevel;headerLevel=currentLevel end
        local now=RealTime()
        if pending and pending.sent and now-pending.sent>requestTimeout then
            pending=nil;nextPoll=now+pollSeconds
            status=data and "Данные временно не обновляются" or "Ответ не получен. Повторим автоматически."
        end
        if not pending and nextPoll and now>=nextPoll then queue_request(ply,uid,id) end
        maybe_send()
    end
    maybe_send()
    return true
end
