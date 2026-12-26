-- HumanVsMonsters | Native map vote, one spatial vote marker per eligible player.
-- Counts, candidates, membership and shortened deadline always come from server.
if not CLIENT then return end
local ui=HVM.RoundUI
if not ui then return end
local HOOK="HVM.RoundMapVoteUI"
local frame,signature,voteID,pending
local nextSend=0
local nextPoll=0
if IsValid(ui.VoteFrame) then ui.Remove(ui.VoteFrame) end
ui.VoteFrame=nil

local WHITE,GRAY=ui.Text,ui.Muted
local EDGE=ui.Edge
local HUMAN,MONSTER=ui.Human,ui.Monster
local materialCache={}
local function material(path)
    if type(path)~="string" or path=="" then return end
    if materialCache[path]==nil then
        local m=Material(path,"smooth")
        materialCache[path]=m and not m:IsError() and m or false
    end
    return materialCache[path] or nil
end
local function coordinate(n)
    if type(n)~="number" or n~=n or math.abs(n)==math.huge then return end
    return math.Clamp(n,0,1)
end
local function safe_map(name) return type(name)=="string" and name:match("^[%w_%-]+$")~=nil and #name<=64 end

local function actual()
    if not ui.CanUse("mapvote") then return end
    local api=HVM.Round and HVM.Round.MapVote
    local data=api and api.GetState and api.GetState()
    if type(data)~="table" or type(data.VoteID)~="number" or type(data.EndsAt)~="number"
        or data.EndsAt~=data.EndsAt or data.EndsAt>=math.huge or data.EndsAt<=CurTime()
        or type(data.Options)~="table" or #data.Options<1 or #data.Options>3 then return end
    local totalStamps=0
    for _,row in ipairs(data.Options) do
        if type(row)~="table" or not safe_map(row.Map) or type(row.Stamps)~="table" then return end
        totalStamps=totalStamps+#row.Stamps;if totalStamps>128 then return end
        if game and game.GetMap and row.Map:lower()==game.GetMap():lower() then return end
    end
    return data
end
local function describe(data)
    local parts={tostring(data.VoteID),tostring(data.EndsAt),tostring(data.AllVoted),
        tostring(data.Eligible),tostring(data.OwnChoice),tostring(data.OwnX),tostring(data.OwnY)}
    for _,o in ipairs(data.Options) do
        parts[#parts+1]=o.Map;parts[#parts+1]=ui.SafeText(o.Title);parts[#parts+1]=tostring(o.Votes)
        for i,r in ipairs(o.Stamps or {}) do
            if i>128 then break end
            parts[#parts+1]=tostring(r.SteamID64)
            parts[#parts+1]=ui.SafeText(r.Name);parts[#parts+1]=tostring(r.Team)
            parts[#parts+1]=tostring(r.X);parts[#parts+1]=tostring(r.Y)
        end
    end
    return table.concat(parts,"\30")
end
local function close()
    ui.Remove(frame);frame,signature,voteID,pending=nil,nil,nil,nil
    ui.VoteFrame=nil;nextSend=0
end
local function local_id()
    local ply=LocalPlayer()
    return IsValid(ply) and ply.SteamID64 and ply:SteamID64() or nil
end
local function local_team()
    local ply=LocalPlayer();local teams=HVM.Constants and HVM.Constants.Team
    if IsValid(ply) and teams and ply:Team()==teams.MONSTERS then return "monsters" end
    if IsValid(ply) and teams and ply:Team()==teams.HUMANS then return "humans" end
    -- A spectator's former team is taken from its last authoritative stamp.
    if frame and frame.OwnTeam then return frame.OwnTeam end
end
local function own_row()
    local ply=LocalPlayer()
    local id=local_id()
    if not id or not IsValid(ply) then return end
    return {SteamID64=id,Name=ui.SafeText(ply:Nick()),Team=local_team()}
end
local function stamp_size(panel,face,labelW,labelH)
    local w,h=labelW,face+labelH
    if panel.Face==face and panel.Width==w and panel.Height==h then return end
    panel.Face,panel.Width,panel.Height=face,w,h
    panel:SetSize(w,h)
    local r=face/2
    panel.Halo=ui.Circle(w/2,r,r)
    panel.Portrait=ui.PortraitGeometry(w/2,r,math.max(1,r-2),panel.Name)
    panel.LabelY=face+1
end
local function stamp_panel(card)
    local p=vgui.Create("DPanel",card)
    p:SetMouseInputEnabled(false);p:SetKeyboardInputEnabled(false)
    p.Paint=function(self,w,h)
        local tint=ui.TeamColor(self.Side)
        local pulse=0
        if self.PulseUntil and not ui.Reduced() then
            pulse=math.Clamp((self.PulseUntil-RealTime())/.22,0,1)
            if pulse<=0 then self.PulseUntil=nil end
        end
        draw.NoTexture()
        if self.Own then
            surface.SetDrawColor(tint.r,tint.g,tint.b,math.floor(60+100*pulse))
            surface.DrawPoly(self.Halo)
        end
        ui.DrawPortrait(self.Portrait,tint,1)
        local label=self.DisplayName or "—"
        surface.SetDrawColor(8,15,22,215)
        surface.DrawRect(1,self.LabelY,w-2,h-self.LabelY)
        draw.SimpleText(label,ui.Font("Tiny"),w/2,self.LabelY+1,
            self.Own and tint or WHITE,TEXT_ALIGN_CENTER,TEXT_ALIGN_TOP)
    end
    return p
end
local function stamp_row(panel,row,face,labelW,labelH)
    stamp_size(panel,face,labelW,labelH)
    panel.Side=row.Team;panel.Own=row.Own==true
    -- Keep the same native avatar across movement, label and size updates.
    panel.Avatar=ui.SyncSteamAvatar(panel,panel.Avatar,row.SteamID64,panel.Portrait,64)
    local name=ui.SafeText(row.Name)
    if panel.Name~=name or panel.LabelW~=labelW then
        panel.Name,panel.LabelW=name,labelW
        panel.DisplayName=ui.Fit(name,"Tiny",labelW-5)
        panel.Portrait.Initial=utf8 and utf8.sub and utf8.sub(name,1,1) or "?"
    end
    local z=panel.Own and 512 or 3
    if panel.RoundZ~=z then panel.RoundZ=z;panel:SetZPos(z) end
end

local function clamp_position(x,y,w,h,face,labelW,labelH,s)
    local px=math.Clamp(x*w,labelW/2,math.max(labelW/2,w-labelW/2))
    -- Keep the card title and vote count legible. The server still receives
    -- the original normalized click; only the marker display is clamped.
    local high=math.max(face/2,h-53*s-face/2-labelH)
    local low=math.min(high,91*s+face/2)
    local py=math.Clamp(y*h,low,high)
    return px,py
end
local function layout_stamps(card,rows,s,animate,pulseOwn)
    local w,h=card:GetWide(),card:GetTall()
    local face=math.floor(math.Clamp(math.sqrt(w*h/math.max(1,#rows))*.56,18*s,45*s))
    face=math.max(14,face)
    local labelW=math.min(w,math.max(face+14*s,57*s))
    local labelH=math.max(12,math.floor(15*s))
    local occupied,seen={},{}
    local function collision(x,y)
        for _,p in ipairs(occupied) do
            if math.abs(p[1]-x)<face*.80 and math.abs(p[2]-y)<(face+labelH)*.70 then return true end
        end
        return false
    end
    local function draw_one(row)
        local id=row.SteamID64
        if not id or seen[id] then return end
        local cx,cy=clamp_position(row.X,row.Y,w,h,face,labelW,labelH,s)
        -- Own sticker remains at the requested point. Resolve dense remote
        -- overlaps with small, deterministic nudges; never touch server coords.
        if not row.Own and collision(cx,cy) then
            local offsets={{1,0},{-1,0},{0,1},{0,-1},{1,1},{-1,1},{1,-1},{-1,-1}}
            for _,off in ipairs(offsets) do
                local x,y=clamp_position((cx+off[1]*face*.86)/w,(cy+off[2]*(face+labelH)*.85)/h,w,h,face,labelW,labelH,s)
                if not collision(x,y) then cx,cy=x,y;break end
            end
        end
        occupied[#occupied+1]={cx,cy}
        seen[id]=true
        local panel=card.Stamps[id]
        local created=not IsValid(panel)
        if created then panel=stamp_panel(card);card.Stamps[id]=panel end
        stamp_row(panel,row,face,labelW,labelH)
        local px,py=math.floor(cx-labelW/2+.5),math.floor(cy-face/2+.5)
        if panel.TargetX~=px or panel.TargetY~=py then
            if not created and animate and not row.Own and not ui.Reduced() then
                local sx,sy=panel:GetPos();local began=RealTime()
                panel.Think=function(self)
                    local t=math.Clamp((RealTime()-began)/.16,0,1)
                    local eased=t*t*(3-2*t)
                    self:SetPos(sx+(px-sx)*eased,sy+(py-sy)*eased)
                    if t>=1 then self.Think=nil end
                end
            else panel.Think=nil;panel:SetPos(px,py) end
            panel.TargetX,panel.TargetY=px,py
        end
        if row.Own and pulseOwn then panel.PulseUntil=RealTime()+.22 end
    end
    -- Place the viewer first for collision avoidance, then other players.
    for _,row in ipairs(rows) do if row.Own then draw_one(row) end end
    for _,row in ipairs(rows) do if not row.Own then draw_one(row) end end
    for id,panel in pairs(card.Stamps) do
        if not seen[id] then if IsValid(panel) then panel:Remove() end;card.Stamps[id]=nil end
    end
end

local function prepared_rows(data,index)
    local ownId=local_id()
    local list={}
    local option=data.Options[index]
    for i,row in ipairs(option.Stamps or {}) do
        if i>128 then break end
        local x,y=coordinate(row.X),coordinate(row.Y)
        if x and y and type(row.SteamID64)=="string" then
            if row.SteamID64==ownId then
                if frame then frame.OwnTeam=row.Team end
                if not pending then list[#list+1]={SteamID64=row.SteamID64,Name=row.Name,Team=row.Team,X=x,Y=y,Own=true} end
            else list[#list+1]={SteamID64=row.SteamID64,Name=row.Name,Team=row.Team,X=x,Y=y} end
        end
    end
    -- The temporary marker is feedback only; authoritative votes/counts below
    -- are never increased on the client. A rejection reverts on timeout.
    if pending and pending.index==index then
        local row=own_row()
        if row then row.X,row.Y,row.Own=pending.x,pending.y,true;list[#list+1]=row end
    end
    return list
end

local function update_stamps(f,animate,pulseOwn)
    for i,card in ipairs(f.Cards) do layout_stamps(card,prepared_rows(f.Data,i),f.S,animate,pulseOwn) end
end
local function update_cards(f,data,animate)
    f.Data=data
    f.Total=0
    for _,option in ipairs(data.Options) do f.Total=f.Total+(ui.Number(option.Votes) or 0) end
    for i,card in ipairs(f.Cards) do
        card.Option=data.Options[i]
        card.MapTitle=ui.Fit(card.Option.Title,"MapTitle",card:GetWide()-22*f.S)
        card.MapID=ui.Fit(card.Option.Map,"Small",card:GetWide()-22*f.S)
        card.Count=ui.Number(card.Option.Votes) or 0
        card.Percent=f.Total>0 and math.floor(card.Count/f.Total*100+.5) or 0
        card.CountText,card.PercentText=tostring(card.Count),card.Percent.."%"
        card.Selected=data.OwnChoice==i
    end
    update_stamps(f,animate)
    local ownTint=local_team()=="monsters" and MONSTER or HUMAN
    for _,card in ipairs(f.Cards) do card.SelectedTint=ownTint end
    f.Eligible=ui.Number(data.Eligible) or 0
    f.TurnoutText="Проголосовали: "..f.Total.." из "..f.Eligible
end

local function submit()
    if not pending or pending.sent or RealTime()<nextSend then return end
    local data=actual()
    if not data or data.VoteID~=pending.id or pending.index>#data.Options then pending=nil;return end
    local api=HVM.Round.MapVote
    local cooldown=math.Clamp(tonumber((ui.Config().Vote or {}).SubmitCooldown) or .2,.05,2)
    if api.Choose and api.Choose(pending.index,pending.x,pending.y)==true then
        pending.sent=true
        pending.expires=RealTime()+math.max(.9,cooldown+0.65)
        nextSend=RealTime()+cooldown+.025
    else pending.expires=RealTime()+.25;pending.sent=true end
end
local function click(card)
    if not IsValid(frame) or ui.Blocked() then return end
    local data=actual()
    if not data or data.VoteID~=voteID or card.Index>#data.Options then return end
    local x,y=card:LocalCursorPos()
    if not x or not y then x,y=card:GetWide()/2,card:GetTall()/2 end
    local nx=coordinate(x/math.max(1,card:GetWide()))
    local ny=coordinate(y/math.max(1,card:GetTall()))
    if not nx or not ny then return end
    pending={id=voteID,index=card.Index,x=nx,y=ny,sent=false,expires=RealTime()+2.5}
    submit()
    update_stamps(frame,true,true)
end

local function card_paint(self,w,h)
    local s=frame and frame.S or 1
    local accent=self.Selected and (self.SelectedTint or HUMAN) or EDGE
    local hovered=self:IsHovered()
    surface.SetDrawColor(19,31,42,242);surface.DrawRect(0,0,w,h)
    if self.Art then
        surface.SetMaterial(self.Art);surface.SetDrawColor(hovered and 205 or 165,hovered and 205 or 165,hovered and 205 or 165,255)
        if self.ArtU1 then
            surface.DrawTexturedRectUV(0,0,w,h,self.ArtU1,self.ArtV1,self.ArtU2,self.ArtV2)
        else surface.DrawTexturedRect(0,0,w,h) end
    else
        -- Neutral geometrical placeholder, not a fictional screenshot of the map.
        surface.SetDrawColor(44,63,78,180)
        surface.DrawRect(w*.08,h*.36,w*.84,1);surface.DrawRect(w*.08,h*.64,w*.84,1)
        draw.SimpleText("Нет превью",ui.Font("Small"),w/2,h*.50,GRAY,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
    surface.SetDrawColor(6,14,23,175);surface.DrawRect(0,0,w,88*s)
    surface.SetDrawColor(6,14,23,182);surface.DrawRect(0,h-50*s,w,50*s)
    local inset=2*s
    surface.SetDrawColor(accent.r,accent.g,accent.b,self.Selected and 240 or hovered and 190 or 100)
    surface.DrawOutlinedRect(0,0,w,h,math.max(1,math.floor(inset)))
    local status=self.Selected and "Твой голос" or "Кандидат"
    if pending and pending.index==self.Index and not self.Selected then status="Отправка голоса…" end
    draw.SimpleText(status,ui.Font("Small"),11*s,9*s,self.Selected and accent or GRAY,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
    draw.SimpleText(self.MapTitle or "",ui.Font("MapTitle"),11*s,33*s,WHITE,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
    draw.SimpleText(self.MapID or "",ui.Font("Small"),11*s,68*s,GRAY,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
    draw.SimpleText(self.CountText or "0",ui.Font("Metric"),12*s,h-45*s,WHITE,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
    draw.SimpleText(self.PercentText or "0%",ui.Font("Small"),w-12*s,h-28*s,GRAY,TEXT_ALIGN_RIGHT,TEXT_ALIGN_TOP)
    surface.SetDrawColor(82,104,121,125);surface.DrawRect(10*s,h-5*s,w-20*s,2*s)
    surface.SetDrawColor(accent.r,accent.g,accent.b,220)
    surface.DrawRect(10*s,h-5*s,(w-20*s)*(self.Percent or 0)/100,2*s)
end

local function layout(f,w,h)
    f:SetPos(0,0);f:SetSize(w,h)
    local s=ui.LayoutScale()
    local cw=math.min(w-32*s,1160*s)
    local x=(w-cw)/2
    local top=math.max(h*.105,32*s)
    local cardY=top+114*s
    local cardH=math.min(405*s,h-cardY-95*s)
    cardH=math.max(170*s,cardH)
    local gap=13*s
    local cardW=(cw-gap*2)/3
    local rowW=cardW*#f.Cards+gap*(#f.Cards-1)
    local rowX=(w-rowW)/2
    f.W,f.H,f.S,f.Left,f.ContentW,f.Top,f.CardY,f.CardH=w,h,s,x,cw,top,cardY,cardH
    f.BackdropTop=math.floor(h*.032+66*math.Clamp(math.min(h/1080,w/560),.60,1.60)+7)
    for i,card in ipairs(f.Cards) do
        card:SetPos(rowX+(i-1)*(cardW+gap),cardY);card:SetSize(cardW,cardH)
        if card.Art and HVM.UI and HVM.UI.ArtUV then
            card.ArtU1,card.ArtV1,card.ArtU2,card.ArtV2=HVM.UI.ArtUV(cardW,cardH,card.Art:Width(),card.Art:Height(),1)
        end
    end
end
local function fitted(f,key,value,font,width)
    if HVM.UI.CachedFitText then return HVM.UI.CachedFitText(f,key,value,ui.Font(font),width) end
    -- Keep standalone overlays/test fixtures usable without the full library.
    f.LocalFit=f.LocalFit or {};local row=f.LocalFit[key]
    if not row or row.Text~=value or row.Width~=width then
        row={Text=value,Width=width,Value=ui.Fit(value,font,width)};f.LocalFit[key]=row
    end
    return row.Value
end
local function make(data)
    local f=ui.CreateFrame()
    f.Cards={}
    for i,option in ipairs(data.Options) do
        local card=vgui.Create("DButton",f)
        card.Index=i;card.Stamps={};card:SetText("")
        card:SetKeyboardInputEnabled(false)
        card:SetDoubleClickingEnabled(false)
        card.Art=material("maps/thumb/"..option.Map..".png")
        card.Paint=card_paint
        -- Cursor coordinates are read at the click; the button's entire
        -- artwork/header/footer is the same hit area.
        card.DoClick=function(self) click(self) end
        f.Cards[i]=card
    end
    layout(f,ScrW(),ScrH())
    frame=f;update_cards(f,data,false)
    f.Paint=function(self,w,h)
        ui.Backdrop(w,h)
        local s,x,cw,top=self.S,self.Left,self.ContentW,self.Top
        local left=math.max(0,math.ceil(self.Data.EndsAt-CurTime()))
        if self.TimerSecond~=left or self.TimerAllVoted~=self.Data.AllVoted then
            self.TimerSecond,self.TimerAllVoted=left,self.Data.AllVoted
            self.TimerText=ui.Time(left)
            self.Notice=self.Data.AllVoted and ("Все проголосовали · смена карты через "..left.." с") or "Можно изменить выбор до конца голосования."
        end
        local accent=self.Data.AllVoted and HUMAN or WHITE
        -- Header and footer are presentation only; map cards remain the sole hit targets.
        draw.RoundedBox(9*s,x,top,cw,101*s,Color(24,38,51,230))
        surface.SetDrawColor(92,118,140,130);surface.DrawRect(x+14*s,top+67*s,cw-28*s,1*s)
        local timerW=124*s
        draw.RoundedBox(7*s,x+cw-timerW-12*s,top+8*s,timerW,54*s,Color(13,23,34,255))
        draw.SimpleText("ОСТАЛОСЬ",ui.Font("Small"),x+cw-timerW/2-12*s,top+14*s,GRAY,TEXT_ALIGN_CENTER,TEXT_ALIGN_TOP)
        draw.SimpleText(self.TimerText,ui.Font("Heading"),x+cw-timerW/2-12*s,top+29*s,accent,TEXT_ALIGN_CENTER,TEXT_ALIGN_TOP)
        draw.SimpleText(fitted(self,"Title","Выберите карту","Winner",cw-timerW-44*s),ui.Font("Winner"),x+14*s,top+3*s,WHITE,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
        draw.SimpleText(fitted(self,"Instruction","Нажмите в любом месте карточки. Один игрок — один голос.","Body",cw-28*s),
            ui.Font("Body"),x+14*s,top+76*s,GRAY,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
        local bottom=self.CardY+self.CardH+12*s
        draw.RoundedBox(7*s,x,bottom,cw,62*s,Color(24,38,51,230))
        draw.SimpleText(fitted(self,"Notice",self.Notice,"Body",cw-28*s),ui.Font("Body"),x+14*s,bottom+7*s,accent,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
        local eligible=self.Eligible or 0
        draw.SimpleText(self.TurnoutText,
            ui.Font("Small"),x+14*s,bottom+31*s,GRAY,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
        draw.SimpleText("Люди",ui.Font("Small"),x+cw-112*s,bottom+31*s,HUMAN,TEXT_ALIGN_RIGHT,TEXT_ALIGN_TOP)
        draw.SimpleText("Монстры",ui.Font("Small"),x+cw-14*s,bottom+31*s,MONSTER,TEXT_ALIGN_RIGHT,TEXT_ALIGN_TOP)
        local fraction=eligible>0 and self.Total/eligible or 0
        if HVM.UI.ProgressMeter then HVM.UI.ProgressMeter(x+14*s,bottom+55*s,cw-28*s,2*s,fraction,Color(HUMAN.r,HUMAN.g,HUMAN.b,230),Color(70,92,111,160))
        else
            surface.SetDrawColor(70,92,111,160);surface.DrawRect(x+14*s,bottom+55*s,cw-28*s,2*s)
            surface.SetDrawColor(HUMAN.r,HUMAN.g,HUMAN.b,230);surface.DrawRect(x+14*s,bottom+55*s,(cw-28*s)*math.Clamp(fraction,0,1),2*s)
        end
    end
    ui.VoteFrame=f
    return f
end

local function pending_ack(data)
    if not pending then return false end
    if pending.id~=data.VoteID or RealTime()>=pending.expires then pending=nil;return true end
    local x,y=coordinate(data.OwnX),coordinate(data.OwnY)
    if pending.sent and data.OwnChoice==pending.index and x and y
        and math.abs(x-pending.x)<=1/255+.001 and math.abs(y-pending.y)<=1/255+.001 then
        pending=nil;return true
    end
    return false
end

hook.Add("Think",HOOK..".Poll",function()
    local now=RealTime()
    if now<nextPoll then return end
    nextPoll=now+.10
    local data=actual()
    if not data then if IsValid(frame) then close() end return end
    local sig=describe(data)
    local newVote=not IsValid(frame) or data.VoteID~=voteID or #frame.Cards~=#data.Options
    if not newVote then
        for i,card in ipairs(frame.Cards) do
            if not card.Option or card.Option.Map~=data.Options[i].Map then newVote=true;break end
        end
    end
    if newVote then
        close();voteID=data.VoteID;signature=sig;frame=make(data)
    else
        local changed=pending_ack(data)
        if frame.W~=ScrW() or frame.H~=ScrH() then
            layout(frame,ScrW(),ScrH());changed=true
        end
        if sig~=signature or changed then signature=sig;update_cards(frame,data,true) end
        if pending and not pending.sent and not ui.Blocked() then submit() end
    end
    ui.Visibility(frame,not ui.Blocked())
end)
hook.Add("ShutDown",HOOK..".Close",close)