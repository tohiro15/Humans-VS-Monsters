-- One native VGUI profile over TAB. On demand only; no F4 browser or personal
-- information is shared with this view. Closing TAB invalidates requests.
if not CLIENT then return end
local public=HVM.PublicProfile
local ui=HVM.UI
if IsValid(public.Frame) then public.Frame:Remove() end
public.Frame=nil
local pending,data,target,status,tab,headerLevel
local sequence,nextRequest=0,0
local cache={}
local cacheSeconds=12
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
    public.Frame,pending,data,target,status,tab,headerLevel=nil,nil,nil,nil,nil,nil,nil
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
    status="Загрузка статистики…"
end
local function maybe_send()
    if not pending or pending.sent or RealTime()<nextRequest then return end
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
    if level<=100 then headerLevel=level else headerLevel=nil end
    if ready then
        local values={}
        for _,field in ipairs(public.Fields) do values[field]=net.ReadUInt(32) end
        data=values;status=nil
        trim_cache()
        cache[pending.id]={ply=pending.ply,uid=pending.uid,data=data,level=headerLevel,expires=RealTime()+cacheSeconds}
    else data=nil;status="Статистика пока недоступна. Попробуйте обновить." end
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
    public.Close();target=ply;tab=1;headerLevel=public.Level(ply)
    local lastPublicLevel=headerLevel
    local entry=cached(ply,uid,id)
    if entry then data=entry.data else queue_request(ply,uid,id) end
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
    layer.Paint=function(_,w,h)if owns() then draw.RoundedBox(12,0,0,w,h,Color(5,9,15,222)) end end
    local w,h=math.min(880,parent:GetWide()-20),parent:GetTall()-20
    local card=vgui.Create("DPanel",layer);card:SetPos((parent:GetWide()-w)/2,10);card:SetSize(w,h)
    local displayName=fit(ply:Nick(),"HVM.Scoreboard.ProfileName",math.max(40,w-264))
    card.Paint=function(_,cw,ch)
        if not owns() then return end
        draw.RoundedBox(12,0,0,cw,ch,ui.Theme.Border)
        draw.RoundedBox(10,1,1,cw-2,ch-2,ui.Theme.Background)
        draw.RoundedBox(2,14,9,cw-28,2,tabs[tab].color)
        draw.SimpleText("СТАТИСТИКА ИГРОКА","HVM.Scoreboard.Section",76,23,ui.Theme.Muted,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        draw.SimpleText(displayName,"HVM.Scoreboard.ProfileName",76,44,ui.Theme.Text,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        -- A dedicated level tile rather than a tiny line underneath the name.
        local bx=cw-182
        local accent=headerLevel~=nil and tabs[tab].color or ui.Theme.Muted
        draw.RoundedBox(7,bx,17,84,61,ui.Theme.Surface)
        draw.RoundedBox(2,bx+7,27,2,41,accent)
        draw.SimpleText("УРОВЕНЬ","HVM.Scoreboard.Section",bx+45,31,ui.Theme.Muted,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        draw.SimpleText(headerLevel==nil and "—" or tostring(headerLevel),"HVM.Scoreboard.ProfileName",bx+45,54,accent,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
    local avatar=vgui.Create("AvatarImage",card);avatar:SetPos(17,19);avatar:SetSize(48,48);avatar:SetMouseInputEnabled(false)
    if avatar.SetPlayer then avatar:SetPlayer(ply,64) end
    local close=button(card,"Закрыть",public.Close,nil,owns);close:SetPos(w-87,17);close:SetSize(72,28)
    local refresh=button(card,"Обновить",function()
        if not pending and valid_target(ply,uid,id) then queue_request(ply,uid,id);maybe_send() end
    end,nil,owns);refresh:SetPos(w-87,50);refresh:SetSize(72,28)
    local scroll=vgui.Create("DScrollPanel",card);scroll:SetPos(16,123);scroll:SetSize(w-32,math.max(1,h-139))
    local grid=vgui.Create("DPanel",scroll);grid:Dock(TOP)
    local columns= w>=520 and 3 or 2
    local cardHeight,gap=66,7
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
            draw.RoundedBox(7,x,y,each,cardHeight,ui.Theme.Surface)
            draw.RoundedBox(2,x+7,y+10,2,cardHeight-20,spec.color)
            draw.SimpleText(item.title,"HVM.Scoreboard.Section",x+15,y+18,ui.Theme.Muted,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
            draw.SimpleText(item.value,"HVM.Scoreboard.StatValue",x+15,y+43,ui.Theme.Text,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        end
    end
    local buttonWidth=(w-32-12)/3
    for i,spec in ipairs(tabs) do
        local index=i
        local b=button(card,spec.name,function()if tab~=index then tab=index;resize_grid() end end,function(self,bw,bh)
            local selected=tab==index
            draw.RoundedBox(6,0,0,bw,bh,(selected or self:IsHovered()) and ui.Theme.Raised or ui.Theme.Surface)
            if selected then draw.RoundedBox(2,8,bh-3,bw-16,2,spec.color) end
            draw.SimpleText(spec.name,"HVM.UI.ScoreboardRole",bw/2,bh/2,selected and spec.color or ui.Theme.Text,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        end,owns)
        b:SetPos(16+(i-1)*(buttonWidth+6),84);b:SetSize(buttonWidth,30)
    end
    resize_grid()
    layer.Think=function()
        if public.Frame~=layer then return end
        if not owns() or not valid_target(ply,uid,id) then public.Close();return end
        local currentLevel=public.Level(ply)
        if currentLevel~=lastPublicLevel then lastPublicLevel=currentLevel;headerLevel=currentLevel end
        if pending and pending.sent and RealTime()-pending.sent>4 then pending=nil;status="Ответ не получен. Нажмите «Обновить»." end
        maybe_send()
    end
    maybe_send()
    return true
end
