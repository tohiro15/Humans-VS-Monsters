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
local TEAMS={"humans","monsters"}
local TIMER_TRACK=Color(73,95,113,125)
local METRICS={
    {"Survival","Время выживания",true},
    {"Points","Очки раунда"},
    {"Kills","Убийства"},
    {"Damage","Урон"},
}
local EXTRA={{"Healing","Лечение"},{"Revives","Подъёмы"},{"Repairs","Ремонт"},{"Deaths","Смерти"}}
local COMBAT_METRICS={
    {"Kills","Убийства"},{"Points","Очки раунда"},{"Damage","Урон"},{"Deaths","Смерти"},
}
local NO_EXTRA={}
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

function ui.ResultPendingVisible()
    if not ui.CanUse("finished") or ui.Blocked() then return false end
    local current=HVM.Round.GetState();local ply=LocalPlayer()
    if not IsValid(ply) or not ply:GetNW2Bool("HVM.Round.Participant",false) or not current.EndsAt or current.EndsAt<=CurTime() then return false end
    if IsValid(ui.ResultFrame) and ui.ResultFrame.HVMRoundVisible then return false end
    return true,current
end
hook.Add("PostDrawHUD",HOOK..".Pending",function()
    local visible,state=ui.ResultPendingVisible()
    if not visible then return end
    local w,h=ScrW(),ScrH();local s=ui.LayoutScale()
    ui.Backdrop(w,h)
    draw.SimpleText("РАУНД "..tostring(ui.Number(state.Round) or 0).." · ЗАВЕРШЁН",ui.Font("ResultLabel"),w/2,h/2-45*s,ui.Muted,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    draw.SimpleText("Раунд завершён",ui.Font("Winner"),w/2,h/2,ui.Text,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
end)

-- V5 carries the role in the result itself. For a legacy payload only a
-- matching immutable result row may identify the role; never ask ply:Team().
local function personal_team(data)
    if data.PersonalTeam=="humans" or data.PersonalTeam=="monsters" then return data.PersonalTeam end
    local ply=LocalPlayer()
    local id=IsValid(ply) and ply.SteamID64 and ply:SteamID64()
    if type(id)~="string" or #id~=17 then return end
    local function match(row)
        if type(row)=="table" and row.SteamID64==id and (row.Team=="humans" or row.Team=="monsters") then return row.Team end
    end
    local team=match(data.MVP)
    if team then return team end
    for _,rows in ipairs({data.Top or {},data.Awards or {}}) do
        if type(rows)=="table" then for _,row in ipairs(rows) do team=match(row);if team then return team end end end
    end
end
local function describe(data)
    local p={tostring(data.Round),tostring(data.EndsAt),tostring(data.Winner),tostring(data.HumanScore),tostring(data.MonsterScore),tostring(data.MatchFinal),tostring(personal_team(data))}
    for _,m in ipairs(METRICS) do p[#p+1]=tostring(value_of(data.Personal,m[1])) end
    for _,m in ipairs(EXTRA) do p[#p+1]=tostring(value_of(data.Personal,m[1])) end
    for _,receipt in ipairs({data.XP or {},data.MatchXP or {}}) do
        p[#p+1]=tostring(receipt.Amount);p[#p+1]=tostring(receipt.LevelBefore);p[#p+1]=tostring(receipt.LevelAfter)
    end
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
    local header=f.IsMatchFinal and 176 or 154
    local base=#f.PersonalExtra>0 and 168 or 140
    local personal=base+(f.XPLabel and 31 or 0)
    f.PersonalXPY=base-10
    local total=header+personal+(f.MVP and 96 or 0)+(#f.Awards>0 and 112 or 0)+168+72
    local top=math.max(22*s,(h-total*s)*.43)
    f.S,f.W,f.H,f.Left,f.ContentW,f.Top,f.Header=s,w,h,left,cw,top,header
    f.PersonalY=top+header*s
    f.PersonalHeight=personal
    f.MVPY=f.PersonalY+personal*s
    if f.XPLabel then
        local width=f.XPLevelLabel and cw*.62 or cw
        f.XPDisplay=ui.Fit(f.XPLabel,"ResultMeta",width-8*s)
        f.XPLevelDisplay=f.XPLevelLabel and ui.Fit(f.XPLevelLabel,"ResultMeta",cw*.38-8*s) or nil
    end
    f.AwardsY=f.MVPY+(f.MVP and 96*s or 0)
    f.LeadersY=f.AwardsY+(#f.Awards>0 and 112*s or 0)
    f.FooterY=math.min(f.LeadersY+168*s,h-67*s)
    f.MVPDelay=2.35
    f.AwardDelay=f.MVP and 3.30 or 2.45
    f.LeadersDelay=#f.Awards>0 and f.AwardDelay+.95 or (f.MVP and 3.35 or 2.45)
    f.RevealEnd=f.LeadersDelay+.42
    local skip=f.SkipButton
    if IsValid(skip) then skip:SetSize(205*s,38*s);skip:SetPos(left,f.FooterY) end
    if IsValid(f.ClassButton) then f.ClassButton:SetSize(185*s,38*s);f.ClassButton:SetPos(left,f.FooterY) end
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
    f.RoundHeading=f.IsMatchFinal and "МАТЧ · ЗАВЕРШЁН" or "РАУНД "..tostring(ui.Number(data.Round) or 0).." · ЗАВЕРШЁН"
    local humanScore,monsterScore=ui.Number(data.HumanScore),ui.Number(data.MonsterScore)
    f.HumanScoreText=humanScore and string.format("%02d",humanScore) or nil
    f.MonsterScoreText=monsterScore and string.format("%02d",monsterScore) or nil
    f.LastRoundText="Последний раунд: "..f.RoundTitle
    f.TimerFill=Color(f.Accent.r,f.Accent.g,f.Accent.b,235)
    f.Personal=type(data.Personal)=="table" and data.Personal or nil
    f.PersonalTeam=personal_team(data)
    -- If a legacy snapshot cannot identify the role, only present metrics
    -- common to both sides. A monster never has a survival-time card.
    f.PersonalMetrics=f.PersonalTeam=="humans" and METRICS or COMBAT_METRICS
    f.PersonalExtra=f.PersonalTeam=="humans" and EXTRA or NO_EXTRA
    f.MetricValues,f.MetricText,f.ExtraText={},{},{}
    for i,m in ipairs(f.PersonalMetrics) do
        local val=value_of(f.Personal,m[1]);f.MetricValues[i]=val;f.MetricText[i]=num(val,m[3] and "time",1)
    end
    for i,m in ipairs(f.PersonalExtra) do
        local val=value_of(f.Personal,m[1]);if val~=nil then f.ExtraText[i]=m[2]..": "..val end
    end
    f.XPLabel,f.XPLevelLabel,f.XPDisplay,f.XPLevelDisplay=nil,nil,nil,nil
    local function award(receipt)
        if type(receipt)~="table" then return end
        return ui.Number(receipt.Amount)
    end
    local roundXP,matchXP=award(data.XP),data.MatchFinal and award(data.MatchXP) or nil
    if roundXP~=nil or matchXP~=nil then
        local labels={}
        if roundXP~=nil then labels[#labels+1]="+"..roundXP.." XP за раунд" end
        if matchXP~=nil then labels[#labels+1]="+"..matchXP.." XP за матч" end
        f.XPLabel=table.concat(labels,"   ·   ")
        -- Both endpoints must be authoritative; do not infer missing levels.
        local first=roundXP~=nil and data.XP or data.MatchXP
        local last=matchXP~=nil and data.MatchXP or data.XP
        local before,after=ui.Number(first and first.LevelBefore),ui.Number(last and last.LevelAfter)
        if before and after and before<=100 and after<=100 and after>=before then
            f.XPLevelLabel="Уровень "..before..(after>before and " → "..after or "")
        end
    end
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
                f.Awards[#f.Awards+1]={Kind=row.Kind,Name=ui.SafeText(row.Name),SteamID64=row.SteamID64,Team=row.Team,
                    Title=kind[row.Team],Value=kind.unit=="time" and ui.Time(actual) or (actual.." "..kind.suffix)}
            end
        end
    end
    layout(f,ScrW(),ScrH())
    local half=f.ContentW/2
    f.SteamAvatars=f.SteamAvatars or {}
    local used={}
    local function face(slot,row,x,y,r,size)
        used[slot]=true
        local geometry=ui.PortraitGeometry(x,y,r,row.Name)
        f.SteamAvatars[slot]=ui.SyncSteamAvatar(f,f.SteamAvatars[slot],row.SteamID64,geometry,size)
        return geometry
    end
    local ply=LocalPlayer()
    local ownID=IsValid(ply) and ply.SteamID64 and ply:SteamID64() or nil
    local s=f.S
    for i,team in ipairs(TEAMS) do
        local rows=f.TeamRows[team]
        local cell=half/math.max(1,#rows)
        for n,r in ipairs(rows) do
            r.Own=ownID and ownID~="" and r.SteamID64==ownID or false
            r.DisplayName=ui.Fit(r.Name..(r.Own and " (ты)" or ""),"Body",cell-14*s)
            local val=r.Points~=nil and r.Points.." очк." or "—"
            if team=="humans" and r.Survival~=nil then val=ui.Time(r.Survival).."  ·  "..val end
            if team=="monsters" and r.Kills~=nil then val=r.Kills.." уб.  ·  "..val end
            r.DisplayValue=ui.Fit(val,"Tiny",cell-14*s)
            local cx=f.Left+(i-1)*half+(n-.5)*cell
            r.Face=face(team..n,r,cx,f.LeadersY+78*s,20*s,64)
        end
    end
    if f.MVP then
        f.MVP.Own=ownID and ownID~="" and f.MVP.SteamID64==ownID or false
        local m=f.MVP
        m.DisplayName=ui.Fit(m.Name,"Subhead",f.ContentW*.50)
        local parts={}
        if m.Points~=nil then parts[#parts+1]=m.Points.." очк." end
        if m.Kills~=nil then parts[#parts+1]=m.Kills.." убийств" end
        if m.Team=="humans" and m.Survival~=nil then parts[#parts+1]=ui.Time(m.Survival).." выживания" end
        m.DisplayMeta=#parts>0 and ui.Fit(table.concat(parts,"   ·   "),"Body",f.ContentW-96*s) or nil
        f.MVP.Face=face("mvp",f.MVP,f.Left+36*s,f.MVPY+41*s,32*s,184)
    end
    local awardCell=f.ContentW/math.max(1,#f.Awards)
    for i,r in ipairs(f.Awards) do
        r.Own=ownID and ownID~="" and r.SteamID64==ownID or false
        local cx=f.Left+(i-.5)*awardCell
        local group=math.min(awardCell-14*s,230*s)
        local radius=math.min(18*s,group*.15)
        local left=cx-group/2
        local textLeft=left+radius*2+9*s
        local width=math.max(1,left+group-textLeft)
        r.TextX=textLeft+width/2
        r.Face=face("award:"..r.Kind,r,left+radius,f.AwardsY+73*s,radius,64)
        r.DisplayTitle=ui.Fit(r.Title,"ResultLabel",awardCell-14*s)
        r.DisplayName=ui.Fit(r.Name..(r.Own and " (ты)" or ""),"Body",width)
        r.DisplayValue=ui.Fit(r.Value,"ResultLabel",width)
    end
    for slot,avatar in pairs(f.SteamAvatars) do
        if not used[slot] then if IsValid(avatar) then avatar:Remove() end;f.SteamAvatars[slot]=nil end
    end
end
local function stats(f,y,a)
    local s,cw,x=f.S,f.ContentW,f.Left
    text(f.IsMatchFinal and "ТВОИ РЕЗУЛЬТАТЫ ПОСЛЕДНЕГО РАУНДА" or "ТВОИ РЕЗУЛЬТАТЫ","Heading",x,y,WHITE,a)
    if not f.Personal then
        text("Личные данные раунда недоступны.","Body",x,y+50*s,GRAY,a)
        rule(x,y+(f.PersonalHeight-12)*s,cw,a);return
    end
    local pointAnim=1
    if not f.SkipVisual and not ui.Reduced() and f.AnimScale>0 then
        pointAnim=ease((RealTime()-f.Opened-1.10*f.AnimScale)/(.60*f.AnimScale))
    end
    local cell=cw/4
    for i,m in ipairs(f.PersonalMetrics) do
        local cx=x+(i-.5)*cell
        if i>1 then vertical(x+(i-1)*cell,y+47*s,67*s,a) end
        text(pointAnim>=1 and f.MetricText[i] or num(f.MetricValues[i],m[3] and "time",pointAnim),"Metric",cx,y+40*s,
            (i==1 or i==2) and f.Accent or WHITE,a,TEXT_ALIGN_CENTER)
        text(m[2],"Body",cx,y+98*s,GRAY,a,TEXT_ALIGN_CENTER)
    end
    for i,m in ipairs(f.PersonalExtra) do
        if f.ExtraText[i] then text(f.ExtraText[i],"ResultMeta",x+(i-.5)*cell,y+130*s,GRAY,a,TEXT_ALIGN_CENTER) end
    end
    if f.XPDisplay then
        text(f.XPDisplay,"ResultMeta",x,y+f.PersonalXPY*s,f.Accent,a)
        if f.XPLevelDisplay then text(f.XPLevelDisplay,"ResultMeta",x+cw,y+f.PersonalXPY*s,WHITE,a,TEXT_ALIGN_RIGHT) end
    end
    rule(x,y+(f.PersonalHeight-12)*s,cw,a)
end

local function mvp(f,y,a)
    local s,cw,x=f.S,f.ContentW,f.Left
    if not f.MVP then return end
    local m=f.MVP
    local color=ui.TeamColor(m.Team)
    ui.DrawPortrait(m.Face,color,a)
    local contentX=x+84*s
    text("ИГРОК РАУНДА","ResultMeta",contentX,y,color,a)
    text(m.DisplayName,"Subhead",contentX,y+23*s,WHITE,a)
    if m.DisplayMeta then text(m.DisplayMeta,"Body",contentX,y+55*s,GRAY,a) end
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
        text(r.DisplayTitle,"ResultLabel",cx,y+33*s,ui.TeamColor(r.Team),a,TEXT_ALIGN_CENTER)
        ui.DrawPortrait(r.Face,ui.TeamColor(r.Team),a)
        text(r.DisplayName,"Body",r.TextX,y+55*s,r.Own and ui.TeamColor(r.Team) or WHITE,a,TEXT_ALIGN_CENTER)
        text(r.DisplayValue,"ResultLabel",r.TextX,y+80*s,GRAY,a,TEXT_ALIGN_CENTER)
    end
    rule(x,y+104*s,cw,a)
end

local function leaders(f,y,a)
    local s,cw,x=f.S,f.ContentW,f.Left
    text("Лидеры команд","Subhead",x,y,WHITE,a)
    local half=cw/2
    vertical(x+half,y+31*s,96*s,a)
    for side,team in ipairs(TEAMS) do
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
                text(r.DisplayValue,"Tiny",cx,y+124*s,GRAY,a,TEXT_ALIGN_CENTER)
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
    f.CountdownDuration=math.max(1,data.EndsAt-CurTime())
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
    prepare(f,data)

    f.Paint=function(self,w,h)
        ui.Backdrop(w,h)
        local s,x,cw,top=self.S,self.Left,self.ContentW,self.Top
        local a,off=1,0
        if a>0 then
            local centerShift=0
            if not self.SkipVisual and not ui.Reduced() and self.AnimScale>0 then
                centerShift=math.max(0,h/2-top-50*s)*(1-ease((RealTime()-self.Opened-.57*self.AnimScale)/(.53*self.AnimScale)))
            end
            text(self.RoundHeading,"ResultLabel",w/2,top+centerShift,self.Accent,a,TEXT_ALIGN_CENTER)
            text(self.WinTitle,"Winner",w/2,top+18*s+centerShift+off,self.Accent,a,TEXT_ALIGN_CENTER)
            if centerShift<1 then
                if self.HumanScoreText and self.MonsterScoreText then
                    local cx=w/2
                    text(self.IsMatchFinal and "ИТОГОВЫЙ СЧЁТ" or "СЧЁТ СЕРИИ","ResultLabel",cx,top+87*s,GRAY,a,TEXT_ALIGN_CENTER)
                    text("ЛЮДИ","ResultLabel",cx-112*s,top+118*s,ui.Human,a,TEXT_ALIGN_RIGHT)
                    text(self.HumanScoreText,"Heading",cx-48*s,top+105*s,ui.Human,a,TEXT_ALIGN_CENTER)
                    text(":","Heading",cx,top+105*s,WHITE,a,TEXT_ALIGN_CENTER)
                    text(self.MonsterScoreText,"Heading",cx+48*s,top+105*s,ui.Monster,a,TEXT_ALIGN_CENTER)
                    text("МОНСТРЫ","ResultLabel",cx+112*s,top+118*s,ui.Monster,a)
                    if self.IsMatchFinal then text(self.LastRoundText,"ResultLabel",cx,top+145*s,GRAY,a,TEXT_ALIGN_CENTER) end
                end
                rule(x+cw*.20,top+(self.Header-4)*s,cw*.60,a)
            end
        end
        a,off=part(self,1.10);if a>0 then stats(self,self.PersonalY+off,a) end
        a,off=part(self,self.MVPDelay);if a>0 then mvp(self,self.MVPY+off,a) end
        a,off=part(self,self.AwardDelay);if a>0 then nominations(self,self.AwardsY+off,a) end
        a,off=part(self,self.LeadersDelay);if a>0 then leaders(self,self.LeadersY+off,a) end
        local remaining=math.max(0,self.Data.EndsAt-CurTime())
        local remain=math.ceil(remaining)
        if self.TimerSecond~=remain then self.TimerSecond,self.TimerText=remain,ui.Time(remain) end
        local boxW=math.min(self.IsMatchFinal and 500*s or 370*s,cw-(self.IsMatchFinal and 0 or 210*s))
        local boxX=x+cw-boxW
        local boxY=self.FooterY
        -- Use the same light rule, type hierarchy and panel breathing room
        -- as the result sections; this is a timer, not a clickable button.
        local fraction=remaining/self.CountdownDuration
        rule(boxX,boxY,boxW,1)
        text(self.IsMatchFinal and "ГОЛОСОВАНИЕ ЗА КАРТУ" or "СЛЕДУЮЩИЙ ЭТАП","Body",boxX,boxY+8*s,WHITE,1)
        text("Начнётся через", "Small",boxX,boxY+31*s,GRAY,1)
        text(self.TimerText,"Heading",boxX+boxW,boxY+10*s,self.Accent,1,TEXT_ALIGN_RIGHT)
        if HVM.UI.ProgressMeter then HVM.UI.ProgressMeter(boxX,boxY+57*s,boxW,2*s,fraction,self.TimerFill,TIMER_TRACK)
        else
            surface.SetDrawColor(73,95,113,125);surface.DrawRect(boxX,boxY+57*s,boxW,2*s)
            surface.SetDrawColor(self.Accent.r,self.Accent.g,self.Accent.b,235);surface.DrawRect(boxX,boxY+57*s,boxW*math.Clamp(fraction,0,1),2*s)
        end
    end
    ui.ResultFrame=f
    return f
end

local nextPoll=0
hook.Add("Think",HOOK..".Poll",function()
    local now=RealTime()
    if now<nextPoll and (IsValid(frame) or not ui.CanUse("finished")) then return end
    nextPoll=now+.10
    local data=actual_payload()
    if not data then if IsValid(frame) then close() end return end
    local id=tostring(data.Round)..":"..tostring(data.EndsAt)
    local sig=describe(data)
    if IsValid(frame) and id~=key and frame.Data.Round==data.Round and not frame.IsMatchFinal and data.MatchFinal then
        -- Admin promotion of the same finished round may change its deadline.
        -- Keep the existing animation clock and cached award presentation.
        key=id;signature=sig;frame.CountdownDuration=math.max(1,data.EndsAt-CurTime());prepare(frame,data)
    elseif not IsValid(frame) or id~=key then
        close();key=id;signature=sig;frame=make(data)
    elseif frame.W~=ScrW() or frame.H~=ScrH() then
        prepare(frame,data);signature=sig
    elseif sig~=signature then prepare(frame,data);signature=sig end
    local finished=frame.SkipVisual or ui.Reduced() or RealTime()-frame.Opened>=frame.RevealEnd*frame.AnimScale
    frame.SkipButton:SetVisible(not finished)
    local cta=finished and not frame.IsMatchFinal and HVM.TeamPicker and HVM.TeamPicker.OpenDeferred
    if IsValid(frame.ClassButton) then frame.ClassButton:SetVisible(cta==true) end
    ui.Visibility(frame,not ui.Blocked())
end)
hook.Add("ShutDown",HOOK..".Close",close)