-- HumanVsMonsters | Native, server-owned end-of-round presentation.
-- Visual skip never submits a request or advances the server's phase.
if not CLIENT then return end
local ui=HVM.RoundUI
if not ui then return end
local HOOK="HVM.RoundResultsUI"
local frame,key,signature
if IsValid(ui.ResultFrame) then ui.Remove(ui.ResultFrame) end
ui.ResultFrame=nil

local WHITE,GRAY=ui.Text,ui.Muted
local EDGE=ui.Edge
local METRICS={
    {"Survival","Время выживания",true},
    {"Points","Очки раунда"},
    {"Kills","Убийства"},
    {"Damage","Урон"},
}
local EXTRA={{"Healing","Лечение"},{"Revives","Подъёмы"},{"Repairs","Ремонт"},{"Deaths","Смерти"}}
local AWARDS={
    survival={humans="Стойкий выживший",unit="time"},
    revives={humans="Сердце команды",suffix="подъёмов"},
    healing={humans="Лучший помощник",suffix="HP"},
    damage={humans="Охотник на монстров",monsters="Самый опасный монстр",suffix="HP"},
    kills={humans="Лучший боец",monsters="Клык стаи",suffix="убийств"},
}

local function value_of(data,field)
    -- Lua distinguishes returning no values from returning one nil. The
    -- signature calls tostring(value_of(...)); awards deliberately omit
    -- Points/Kills/Survival. Always return exactly one value.
    if type(data)~="table" then return nil end
    if field=="Points" then
        local n=tonumber(data[field])
        if n and n==n and math.abs(n)<math.huge then
            return math.Clamp(math.floor(n),-4294967295,4294967295)
        end
        return nil
    end
    return (ui.Number(data[field]))
end

local function actual_payload()
    if not ui.CanUse("finished") then return end
    local result=HVM.Round and HVM.Round.Results
    local data=result and result.GetState and result.GetState()
    if type(data)~="table" or type(data.EndsAt)~="number" or data.EndsAt~=data.EndsAt
        or data.EndsAt<=CurTime() or data.EndsAt>=math.huge then return end
    local round=HVM.Round.GetState()
    if data.Round~=round.Round then return end
    if round.EndsAt and round.EndsAt>0 and math.abs(data.EndsAt-round.EndsAt)>1 then return end
    return data
end

local function describe(data)
    local p={tostring(data.Round),tostring(data.EndsAt),tostring(data.Winner),tostring(data.HumanScore),tostring(data.MonsterScore),tostring(data.MatchFinal)}
    for _,m in ipairs(METRICS) do p[#p+1]=tostring(value_of(data.Personal,m[1])) end
    for _,m in ipairs(EXTRA) do p[#p+1]=tostring(value_of(data.Personal,m[1])) end
    local function row(r)
        if type(r)~="table" then return end
        p[#p+1]=ui.SafeText(r.Name);p[#p+1]=tostring(r.Team);p[#p+1]=tostring(r.SteamID64)
        p[#p+1]=tostring(value_of(r,"Points"));p[#p+1]=tostring(value_of(r,"Kills"))
        p[#p+1]=tostring(value_of(r,"Survival"))
    end
    row(data.MVP)
    local top=type(data.Top)=="table" and data.Top or {}
    for i=1,math.min(#top,6) do row(top[i]) end
    local awards=type(data.Awards)=="table" and data.Awards or {}
    for i=1,math.min(#awards,5) do local r=awards[i];if type(r)=="table" then row(r);p[#p+1]=tostring(r.Kind);p[#p+1]=tostring(value_of(r,"Value")) end end
    return table.concat(p,"\30")
end

local function close()
    ui.Remove(frame);frame,key,signature=nil,nil,nil
    ui.ResultFrame=nil
end

local function text(value,kind,x,y,tint,alpha,align)
    draw.SimpleText(value,ui.Font(kind),x,y,ui.Tint(tint,alpha),align or TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
end
local function rule(x,y,w,alpha)
    surface.SetDrawColor(EDGE.r,EDGE.g,EDGE.b,math.floor(EDGE.a*alpha))
    surface.DrawRect(x,y,w,1)
end
local function vertical(x,y,h,alpha)
    surface.SetDrawColor(EDGE.r,EDGE.g,EDGE.b,math.floor(EDGE.a*alpha))
    surface.DrawRect(x,y,1,h)
end
local function ease(t) t=math.Clamp(t,0,1);return t*t*(3-2*t) end
local function part(f,delay)
    if f.SkipVisual or ui.Reduced() or f.AnimScale<=0 then return 1,0 end
    local elapsed=RealTime()-f.Opened
    local a=ease((elapsed-delay*f.AnimScale)/(.36*f.AnimScale))
    return a,8*f.S*(1-a)
end
local function num(value,kind,progress)
    if value==nil then return "—" end
    local n=math.floor(value*progress+(value>=0 and .5 or 0))
    return kind=="time" and ui.Time(math.max(n,0)) or tostring(n)
end

local function layout(f,w,h)
    f:SetPos(0,0);f:SetSize(w,h)
    local s=ui.LayoutScale()
    local cw=math.min(w*.78,h*1.62,1400*s)
    local left=(w-cw)/2
    local total=108+168+(f.MVP and 96 or 0)+(#f.Awards>0 and 112 or 0)+140+50
    local top=math.max(22*s,(h-total*s)*.43)
    f.S,f.W,f.H,f.Left,f.ContentW,f.Top=s,w,h,left,cw,top
    f.PersonalY=top+108*s
    f.MVPY=f.PersonalY+168*s
    f.AwardsY=f.MVPY+(f.MVP and 96*s or 0)
    f.LeadersY=f.AwardsY+(#f.Awards>0 and 112*s or 0)
    f.FooterY=math.min(f.LeadersY+140*s,h-45*s)
    f.MVPDelay=2.35
    f.AwardDelay=f.MVP and 3.30 or 2.45
    f.LeadersDelay=#f.Awards>0 and f.AwardDelay+.95 or (f.MVP and 3.35 or 2.45)
    f.RevealEnd=f.LeadersDelay+.42
    local skip=f.SkipButton
    if IsValid(skip) then skip:SetSize(205*s,38*s);skip:SetPos(left+cw-205*s,f.FooterY) end
    if IsValid(f.SideButton) then f.SideButton:SetSize(265*s,38*s);f.SideButton:SetPos(left+cw-265*s,f.FooterY) end
    if IsValid(f.ClassButton) then f.ClassButton:SetSize(185*s,38*s);f.ClassButton:SetPos(left+cw-459*s,f.FooterY) end
end

local function prepare(f,data)
    f.Data=data
    f.IsMatchFinal=data.MatchFinal==true
    f.RoundTitle=data.Winner=="humans" and "Победа людей" or
        data.Winner=="monsters" and "Победа монстров" or "Раунд завершён"
    f.WinTitle=f.RoundTitle
    f.Accent=ui.TeamColor(data.Winner)
    if f.IsMatchFinal then
        local human,monster=ui.Number(data.HumanScore) or 0,ui.Number(data.MonsterScore) or 0
        local winner=human>monster and "humans" or monster>human and "monsters" or "none"
        f.WinTitle=winner=="humans" and "Люди победили в матче" or
            winner=="monsters" and "Монстры победили в матче" or "Матч: ничья"
        f.Accent=ui.TeamColor(winner)
    end
    f.Personal=type(data.Personal)=="table" and data.Personal or nil
    f.TeamRows={humans={},monsters={}}
    local list=type(data.Top)=="table" and data.Top or {}
    for i=1,math.min(#list,6) do
        local r=list[i]
        if type(r)=="table" and f.TeamRows[r.Team] and #f.TeamRows[r.Team]<3 then
            f.TeamRows[r.Team][#f.TeamRows[r.Team]+1]={
                Name=ui.SafeText(r.Name),SteamID64=r.SteamID64,Points=value_of(r,"Points"),
                Kills=value_of(r,"Kills"),Survival=value_of(r,"Survival"),Team=r.Team}
        end
    end
    local mvp=data.MVP
    f.MVP=type(mvp)=="table" and type(mvp.Name)=="string" and {
        Name=ui.SafeText(mvp.Name),SteamID64=mvp.SteamID64,Team=mvp.Team,Points=value_of(mvp,"Points"),
        Survival=value_of(mvp,"Survival"),Kills=value_of(mvp,"Kills")} or nil

    f.Awards={}
    local awards=type(data.Awards)=="table" and data.Awards or {}
    local seen={}
    for i=1,math.min(#awards,5) do
        local row=awards[i]
        if type(row)=="table" then
            local kind=AWARDS[row.Kind]
            local actual=value_of(row,"Value")
            if kind and not seen[row.Kind] and actual and actual>0 and kind[row.Team] and type(row.Name)=="string" then
                seen[row.Kind]=true
                f.Awards[#f.Awards+1]={Name=ui.SafeText(row.Name),SteamID64=row.SteamID64,Team=row.Team,
                    Title=kind[row.Team],Value=kind.unit=="time" and ui.Time(actual) or (actual.." "..kind.suffix)}
            end
        end
    end
    layout(f,ScrW(),ScrH())
    local half=f.ContentW/2
    local players=ui.PlayersByID()
    local ply=LocalPlayer()
    local ownID=IsValid(ply) and ply.SteamID64 and ply:SteamID64() or nil
    local s=f.S
    for i,team in ipairs({"humans","monsters"}) do
        local rows=f.TeamRows[team]
        local cell=half/math.max(1,#rows)
        for n,r in ipairs(rows) do
            r.Own=ownID and ownID~="" and r.SteamID64==ownID or false
            r.DisplayName=ui.Fit(r.Name..(r.Own and " (ты)" or ""),"Body",cell-14*s)
            local cx=f.Left+(i-1)*half+(n-.5)*cell
            r.Face=ui.PortraitGeometry(cx,f.LeadersY+78*s,20*s,ui.PortraitMaterial(r,players))
        end
    end
    if f.MVP then
        f.MVP.Own=ownID and ownID~="" and f.MVP.SteamID64==ownID or false
        f.MVP.DisplayName=ui.Fit(f.MVP.Name,"Subhead",f.ContentW*.50)
        f.MVP.Face=ui.PortraitGeometry(f.Left+36*s,f.MVPY+41*s,32*s,ui.PortraitMaterial(f.MVP,players))
    end
    for _,r in ipairs(f.Awards) do
        r.Own=ownID and ownID~="" and r.SteamID64==ownID or false
        local width=f.ContentW/math.max(1,#f.Awards)-14*s
        r.DisplayTitle=ui.Fit(r.Title,"Small",width)
        r.DisplayName=ui.Fit(r.Name..(r.Own and " (ты)" or ""),"Body",width)
    end
end
local function stats(f,y,a)
    local s,cw,x=f.S,f.ContentW,f.Left
    text(f.IsMatchFinal and "ТВОИ РЕЗУЛЬТАТЫ ПОСЛЕДНЕГО РАУНДА" or "ТВОИ РЕЗУЛЬТАТЫ","Heading",x,y,WHITE,a)
    if not f.Personal then
        text("Личные данные раунда недоступны.","Body",x,y+50*s,GRAY,a)
        rule(x,y+156*s,cw,a);return
    end
    local pointAnim=1
    if not f.SkipVisual and not ui.Reduced() and f.AnimScale>0 then
        pointAnim=ease((RealTime()-f.Opened-1.10*f.AnimScale)/(.60*f.AnimScale))
    end
    local cell=cw/4
    for i,m in ipairs(METRICS) do
        local cx=x+(i-.5)*cell
        if i>1 then vertical(x+(i-1)*cell,y+47*s,67*s,a) end
        local val=value_of(f.Personal,m[1])
        text(num(val,m[3] and "time",pointAnim),"Metric",cx,y+40*s,
            (i==1 or i==2) and f.Accent or WHITE,a,TEXT_ALIGN_CENTER)
        text(m[2],"Body",cx,y+98*s,GRAY,a,TEXT_ALIGN_CENTER)
    end
    for i,m in ipairs(EXTRA) do
        local val=value_of(f.Personal,m[1])
        if val~=nil then text(m[2]..": "..val,"Small",x+(i-.5)*cell,y+130*s,GRAY,a,TEXT_ALIGN_CENTER) end
    end
    rule(x,y+156*s,cw,a)
end

local function mvp(f,y,a)
    local s,cw,x=f.S,f.ContentW,f.Left
    if not f.MVP then return end
    local m=f.MVP
    local color=ui.TeamColor(m.Team)
    ui.DrawPortrait(m.Face,color,a)
    local contentX=x+84*s
    text("ИГРОК РАУНДА","Small",contentX,y,color,a)
    text(m.DisplayName,"Subhead",contentX,y+23*s,WHITE,a)
    local parts={}
    if m.Points~=nil then parts[#parts+1]=m.Points.." очк." end
    if m.Kills~=nil then parts[#parts+1]=m.Kills.." убийств" end
    if m.Survival~=nil then parts[#parts+1]=ui.Time(m.Survival).." выживания" end
    if #parts>0 then text(table.concat(parts,"   ·   "),"Body",contentX,y+55*s,GRAY,a) end
    if m.Own then
        text("Это ты!","Subhead",x+cw,y+26*s,color,a,TEXT_ALIGN_RIGHT)
    elseif m.Team=="humans" or m.Team=="monsters" then
        text(m.Team=="humans" and "Люди" or "Монстры","Body",x+cw,y+26*s,color,a,TEXT_ALIGN_RIGHT)
    end
    rule(x,y+88*s,cw,a)
end

local function nominations(f,y,a)
    local s,cw,x=f.S,f.ContentW,f.Left
    local count=#f.Awards
    if count==0 then return end
    text("Номинации раунда","Subhead",x,y,WHITE,a)
    local cell=cw/count
    for i,r in ipairs(f.Awards) do
        local cx=x+(i-.5)*cell
        if i>1 then vertical(x+(i-1)*cell,y+36*s,60*s,a) end
        text(r.DisplayTitle,"Small",cx,y+33*s,ui.TeamColor(r.Team),a,TEXT_ALIGN_CENTER)
        text(r.DisplayName,"Body",cx,y+55*s,r.Own and ui.TeamColor(r.Team) or WHITE,a,TEXT_ALIGN_CENTER)
        text(r.Value,"Small",cx,y+80*s,GRAY,a,TEXT_ALIGN_CENTER)
    end
    rule(x,y+104*s,cw,a)
end

local function leaders(f,y,a)
    local s,cw,x=f.S,f.ContentW,f.Left
    text("Лидеры команд","Subhead",x,y,WHITE,a)
    local half=cw/2
    vertical(x+half,y+31*s,96*s,a)
    for side,team in ipairs({"humans","monsters"}) do
        local bx=x+(side-1)*half
        text(team=="humans" and "ЛЮДИ" or "МОНСТРЫ","Small",bx+half/2,y+32*s,ui.TeamColor(team),a,TEXT_ALIGN_CENTER)
        local rows=f.TeamRows[team]
        if #rows==0 then
            text("Нет данных","Small",bx+half/2,y+70*s,GRAY,a,TEXT_ALIGN_CENTER)
        else
            local cell=half/#rows
            for i,r in ipairs(rows) do
                local cx=bx+(i-.5)*cell
                ui.DrawPortrait(r.Face,ui.TeamColor(team),a)
                text(r.DisplayName,"Body",cx,y+102*s,r.Own and ui.TeamColor(team) or WHITE,a,TEXT_ALIGN_CENTER)
                local val=r.Points~=nil and r.Points.." очк." or "—"
                if team=="humans" and r.Survival~=nil then val=ui.Time(r.Survival).."  ·  "..val end
                if team=="monsters" and r.Kills~=nil then val=r.Kills.." уб.  ·  "..val end
                text(val,"Tiny",cx,y+124*s,GRAY,a,TEXT_ALIGN_CENTER)
            end
        end
    end
end
local function next_round_button(f,title,mode)
    local button=vgui.Create("DButton",f)
    button:SetText("");button:SetKeyboardInputEnabled(false);button:SetVisible(false)
    button.Paint=function(self,w,h)
        local tint=self:IsHovered() and WHITE or GRAY
        surface.SetDrawColor(31,45,57,235);surface.DrawRect(0,0,w,h)
        surface.SetDrawColor(112,141,166,self:IsHovered() and 210 or 120);surface.DrawOutlinedRect(0,0,w,h)
        draw.SimpleText(title,ui.Font("Button"),w/2,h/2,tint,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
    button.DoClick=function()
        if not actual_payload() or ui.Blocked() then return end
        local picker=HVM.TeamPicker
        if picker and picker.OpenDeferred then picker.OpenDeferred(mode) end
    end
    return button
end
local function make(data)
    local f=ui.CreateFrame()
    f.Opened=RealTime()
    f.AnimScale=math.Clamp((data.EndsAt-CurTime()-.8)/5.25,0,1)
    f.SkipVisual=false
    f.SkipButton=vgui.Create("DButton",f)
    f.SkipButton:SetText("")
    f.SkipButton:SetKeyboardInputEnabled(false)
    f.SkipButton.Paint=function(button,w,h)
        local tint=button:IsHovered() and WHITE or GRAY
        surface.SetDrawColor(88,110,128,100);surface.DrawOutlinedRect(0,0,w,h)
        draw.SimpleText("Пропустить показ",ui.Font("Button"),w/2,h/2,tint,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
    f.SkipButton.DoClick=function()
        if IsValid(f) and actual_payload() then f.SkipVisual=true;f.SkipButton:SetVisible(false) end
    end
    f.ClassButton=next_round_button(f,"Сменить класс","class")
    f.SideButton=next_round_button(f,"Сменить сторону / очередь","side")
    prepare(f,data)

    f.Paint=function(self,w,h)
        ui.Backdrop(w,h)
        local s,x,cw,top=self.S,self.Left,self.ContentW,self.Top
        local a,off=part(self,0)
        if a>0 then
            local centerShift=0
            if not self.SkipVisual and not ui.Reduced() and self.AnimScale>0 then
                centerShift=math.max(0,h/2-top-50*s)*(1-ease((RealTime()-self.Opened-.57*self.AnimScale)/(.53*self.AnimScale)))
            end
            local heading=self.IsMatchFinal and "МАТЧ · ЗАВЕРШЁН" or
                "РАУНД "..tostring(ui.Number(self.Data.Round) or 0).." · ЗАВЕРШЁН"
            text(heading,"Small",w/2,top+centerShift,self.Accent,a,TEXT_ALIGN_CENTER)
            text(self.WinTitle,"Winner",w/2,top+18*s+centerShift+off,self.Accent,a,TEXT_ALIGN_CENTER)
            if centerShift<1 then
                local humans,monsters=ui.Number(self.Data.HumanScore),ui.Number(self.Data.MonsterScore)
                if humans and monsters then
                    local score=self.IsMatchFinal and string.format("Итоговый счёт: %02d : %02d  ·  Последний раунд: %s",humans,monsters,self.RoundTitle)
                        or string.format("Счёт серии: %02d : %02d",humans,monsters)
                    text(score,"Small",w/2,top+88*s,GRAY,a,TEXT_ALIGN_CENTER)
                end
                rule(x+cw*.20,top+105*s,cw*.60,a)
            end
        end
        a,off=part(self,1.10);if a>0 then stats(self,self.PersonalY+off,a) end
        a,off=part(self,self.MVPDelay);if a>0 then mvp(self,self.MVPY+off,a) end
        a,off=part(self,self.AwardDelay);if a>0 then nominations(self,self.AwardsY+off,a) end
        a,off=part(self,self.LeadersDelay);if a>0 then leaders(self,self.LeadersY+off,a) end
        local remain=math.max(0,math.ceil(self.Data.EndsAt-CurTime()))
        text((self.IsMatchFinal and "Голосование за карту через " or "Следующий этап через ")..ui.Time(remain),"Body",x,self.FooterY+9*s,GRAY,1)
    end
    ui.ResultFrame=f
    return f
end

local nextPoll=0
hook.Add("Think",HOOK..".Poll",function()
    local now=RealTime()
    if now<nextPoll then return end
    nextPoll=now+.10
    local data=actual_payload()
    if not data then if IsValid(frame) then close() end return end
    local id=tostring(data.Round)..":"..tostring(data.EndsAt)
    local sig=describe(data)
    if not IsValid(frame) or id~=key then
        close();key=id;signature=sig;frame=make(data)
    elseif frame.W~=ScrW() or frame.H~=ScrH() then
        prepare(frame,data);signature=sig
    elseif sig~=signature then prepare(frame,data);signature=sig end
    local finished=frame.SkipVisual or ui.Reduced() or RealTime()-frame.Opened>=frame.RevealEnd*frame.AnimScale
    frame.SkipButton:SetVisible(not finished)
    local cta=finished and not frame.IsMatchFinal and HVM.TeamPicker and HVM.TeamPicker.OpenDeferred and HVM.Round.Queue~=nil
    if IsValid(frame.ClassButton) then frame.ClassButton:SetVisible(cta==true) end
    if IsValid(frame.SideButton) then frame.SideButton:SetVisible(cta==true) end
    ui.Visibility(frame,not ui.Blocked())
end)
hook.Add("ShutDown",HOOK..".Close",close)