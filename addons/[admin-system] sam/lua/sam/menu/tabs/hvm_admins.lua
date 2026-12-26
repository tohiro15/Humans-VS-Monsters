-- HVM-specific staff roster and read-only activity report. Uses native SAM
-- rows, menu and rank command; server remains the sole roster/ACL authority.
if SAM_LOADED then return end
local PERMISSION="hvm_admin_activity"
local function is_hvm()
    return engine.ActiveGamemode()=="humanvsmonsters"
        or HVM and HVM.Config and HVM.Config.Administration~=nil
end
local function register_permission()
    if is_hvm() and sam.permissions.exists and not sam.permissions.exists(PERMISSION) then
        sam.permissions.add(PERMISSION,"Other","superadmin")
    end
end
register_permission()
hook.Add("Initialize","HVM.AdminActivity.MenuPermission",register_permission)
hook.Add("InitPostEntity","HVM.AdminActivity.MenuPermission",register_permission)
if SERVER then return end

local SUI=sam.SUI
local GetColor=SUI.GetColor
local REQUEST,RESPONSE="HVM.AdminActivity.RequestV3","HVM.AdminActivity.ResponseV3"
local ICON="icon16/shield.png"
local GAME,DUTY,DUTY_ACTIVE,OUTSIDE=Color(80,151,232),Color(241,186,80),Color(95,201,156),Color(154,144,191)
local TEXT,ONLINE,OFFLINE=Color(232,232,232),Color(102,212,153),Color(153,158,168)
local COLUMN_FONT=SUI.CreateFont("HVMAdminColumn","Roboto",16)
local LINE_FONT=SUI.CreateFont("HVMAdminLine","Roboto",16)
local SMALL_FONT=SUI.CreateFont("HVMAdminSmall","Roboto Medium",12)
local VALUE_FONT=SUI.CreateFont("HVMAdminValue","Roboto Bold",17)
local COMPACT_NAME=SUI.CreateFont("HVMAdminCompactName","Roboto Bold",14)
local COMPACT_RANK=SUI.CreateFont("HVMAdminCompactRank","Roboto Bold",11)
local COMPACT_LINE=SUI.CreateFont("HVMAdminCompactLine","Roboto Medium",14)
local COMPACT_COLUMN=SUI.CreateFont("HVMAdminCompactColumn","Roboto Medium",13)
local active_panel,serial,next_request,last_allowed=nil,0,0,false
local function permitted()
    register_permission()
    local ply=LocalPlayer()
    return HVM and HVM.Config and HVM.Config.Administration
        and HVM.Config.Administration.Activity and HVM.Config.Administration.Activity.Enabled==true
        and IsValid(ply) and sam.permissions.exists(PERMISSION)
        and type(ply.HasPermission)=="function" and ply:HasPermission(PERMISSION)==true
end
local function duration(n)
    n=math.max(0,math.floor(n or 0))
    return string.format("%d ч %02d мин",math.floor(n/3600),math.floor(n/60)%60)
end
local function compact_duration(n)
    n=math.max(0,math.floor(n or 0))
    return string.format("%dч %02dм",math.floor(n/3600),math.floor(n/60)%60)
end
local function exact_duration(n)
    n=math.max(0,math.floor(n or 0))
    return string.format("%d ч %02d мин %02d с",math.floor(n/3600),math.floor(n/60)%60,n%60)
end
local function metric_text(row)
    if not row or not row.recorded then return "Нет записей за этот период" end
    return "Игра: "..exact_duration(row.game).."\nДежурство: "..exact_duration(row.duty)
        .."\nАктивно: "..exact_duration(row.active).."\nВне дежурства: "
        ..(row.outsideKnown and exact_duration(row.outside) or (row.outside or 0)>0
            and exact_duration(row.outside).." (неполные данные)" or "нет записи")
end
local function stamp(t)
    return t and t>0 and os.date("!%d.%m.%Y %H:%M",t).." UTC" or "Нет записи"
end
local function expiry_text(t)
    if t==4294967295 or t==nil then return "Неизвестно" end
    if t==0 then return "Бессрочно" end
    local left=t-os.time()
    if left<=0 then return "Истёк" end
    if left<60 then return "<1 мин" end
    if left>=86400 then return math.floor(left/86400).." дн." end
    return duration(left)
end
local DAY=86400
local MONTHS={"Январь","Февраль","Март","Апрель","Май","Июнь","Июль","Август","Сентябрь","Октябрь","Ноябрь","Декабрь"}
local function month_start(t)
    local date=os.date("!*t",t)
    return math.floor(t/DAY)*DAY-(date.day-1)*DAY
end
local function month_days(month)
    local date=os.date("!*t",month)
    local year,n=date.year,date.month
    local leap=year%4==0 and (year%100~=0 or year%400==0)
    return n==2 and (leap and 29 or 28) or (n==4 or n==6 or n==9 or n==11) and 30 or 31
end
local function next_month(month) return month+month_days(month)*DAY end
local function earliest_month(today)
    local cfg=HVM and HVM.Config and HVM.Config.Administration and HVM.Config.Administration.Activity or {}
    local retention=math.max(1,math.min(365,math.floor(tonumber(cfg.RetentionDays) or 90)))
    return month_start(math.max(0,today-(retention-1)*DAY))
end
local function dayname(t) return os.date("!%d.%m",t) end
local function mode_label(row)
    if not row.online then return "Не в сети" end
    return row.mode==3 and "Расширенный режим" or row.mode==2 and "Дежурство" or row.mode==1 and "Игра вне дежурства" or "В сети"
end
local function idle_text(row)
    local idle=row.online and math.min(1441,row.idle or 0) or 0
    if idle<=0 then return "" end
    local minutes=idle-1
    return "Без ввода "..(minutes==0 and "<1 мин" or minutes>=1440 and "24 ч+" or minutes.." мин")
end
local function fit(text,font,width)
    if HVM and HVM.UI and HVM.UI.FitText then return HVM.UI.FitText(text,font,math.max(1,width)) end
    return text
end

-- Keep the native sheet/icon key intact, but render a white, untextured
-- convex shield in that one SAM.Image, matching the native monochrome icons.
local function white_shield(_,w,h)
    local s=math.max(1,math.min(w,h)-SUI.Scale(20))
    local x,y=(w-s)/2,(h-s)/2
    draw.NoTexture()
    surface.SetDrawColor(TEXT)
    surface.DrawPoly({
        {x=x+s*.17,y=y+s*.12},{x=x+s*.83,y=y+s*.12},
        {x=x+s*.92,y=y+s*.19},{x=x+s*.90,y=y+s*.48},
        {x=x+s*.83,y=y+s*.64},{x=x+s*.70,y=y+s*.78},
        {x=x+s*.56,y=y+s*.87},{x=x+s*.50,y=y+s*.89},
        {x=x+s*.44,y=y+s*.87},{x=x+s*.30,y=y+s*.78},
        {x=x+s*.17,y=y+s*.64},{x=x+s*.10,y=y+s*.48},
        {x=x+s*.08,y=y+s*.19}
    })
end
local function style_sheet(sheet)
    if not IsValid(sheet) or type(sheet.tabs)~="table" then return false end
    for _,tab in ipairs(sheet.tabs) do
        if IsValid(tab.img) and tab.img.url==ICON then
            tab.img.Draw=white_shield
            return true
        end
    end
    return false
end
local styled_frame
local function style_sidebar()
    local frame=sam.menu.get and sam.menu.get()
    if not IsValid(frame) or frame==styled_frame then return end
    for _,child in ipairs(frame:GetChildren()) do
        if style_sheet(child) then styled_frame=frame return end
    end
end
local function textlabel(parent,value,font,color)
    local label=parent:Add("SAM.Label")
    label:SetText(value)
    label:SetFont(font or SAM_TAB_DESC_FONT)
    label:SetTextColor(color or GetColor("menu_tabs_title"))
    label:Dock(TOP)
    label:SizeToContentsY(6)
    return label
end
local function button(parent,label,fn,wide)
    local b=parent:Add("SAM.Button")
    b:SetText(label);b:SetFont(SAM_TAB_DESC_FONT)
    b:Dock(RIGHT);b:SetWide(wide or 100);b:DockMargin(5,0,0,0)
    b:On("DoClick",fn)
    return b
end
local function column_label(parent,value,font)
    local label=parent:Add("SAM.Label")
    label:Dock(LEFT);label:SetFont(font or COLUMN_FONT)
    label:SetTextColor(GetColor("player_list_titles"))
    label:SetText(value);label:SetTooltip(value)
    label:SetContentAlignment(4)
    return label
end
local function clear_scroll(scroll)
    if IsValid(scroll) then scroll:GetCanvas():Clear() end
end
local function remove_popup(panel,key)
    if IsValid(panel[key]) then panel[key]:Remove() end
    panel[key]=nil
end
local function active(panel) return IsValid(panel) and active_panel==panel and permitted() end
local function query_queue(panel,request)
    if not active(panel) then return end
    -- A new search/sort must reach the server before its row details.
    if request.mode==1 and panel.queued and panel.queued.mode==0 then return end
    panel.queued=request
    if request.mode==0 then panel.notice:SetText("Загрузка списка…") end
end
local function request_list(panel,reset)
    if not active(panel) then return end
    if reset then panel.page=1 end
    panel.listRevision=(panel.listRevision or 0)+1
    local search=panel.search:GetValue() or ""
    if #search>96 then
        local cut=96
        while cut>0 and search:byte(cut+1) and search:byte(cut+1)>=128 and search:byte(cut+1)<192 do cut=cut-1 end
        search=search:sub(1,cut)
    end
    query_queue(panel,{mode=0,page=math.max(1,panel.page or 1),sort=panel.sort,desc=panel.desc,
        field=panel.field,search=search,revision=panel.listRevision})
end
local function request_history(panel,id)
    if active(panel) and id and panel.today then
        local latest=month_start(panel.today)
        panel.month=math.max(earliest_month(panel.today),math.min(latest,panel.month or latest))
        query_queue(panel,{mode=1,id=id,month=panel.month})
    end
end
local function detail_show(panel,visible)
    local pane=panel.detailsPane
    if not IsValid(pane) then return end
    panel.detailOpen=visible
    pane:SetVisible(visible)
    if not visible then pane:SetWide(0) end
    panel.content:InvalidateLayout(true)
end
local function reset_history(panel,status)
    panel.history,panel.day,panel.selectedDate=nil,nil,nil
    if panel.dailyChart then panel.dailyChart.hover=nil;panel.dailyChart:SetTooltip(nil) end
    if panel.hourlyChart then panel.hourlyChart.hover=nil;panel.hourlyChart:SetTooltip(nil) end
    panel.totals:SetText(panel.selectedRow and ("Записанное время работы: "..duration(panel.selectedRow.duty)) or "")
    panel.detail:SetText(status or "")
    if panel.hoverInfo then panel.hoverInfo:SetText("") end
end
local function clear_detail(panel)
    panel.selected,panel.selectedRow=nil,nil
    reset_history(panel)
    if panel.queued and panel.queued.mode==1 then panel.queued=nil end
    if panel.expected and panel.expected.mode==1 then panel.expected=nil end
    panel.person:SetText("Выберите сотрудника из списка.")
    panel.totals:SetText("");panel.detail:SetText("")
    if panel.hoverInfo then panel.hoverInfo:SetText("") end
    detail_show(panel,false)
end
local function purge(panel)
    if not IsValid(panel) then return end
    remove_popup(panel,"contextMenu");remove_popup(panel,"rankDialog")
    panel.queued,panel.expected,panel.rows=nil,nil,nil
    panel.total,panel.page,panel.pages=0,1,1
    clear_scroll(panel.roster);clear_detail(panel)
    panel.pageLabel:SetText("0/0")
    panel.notice:SetText("Доступ к отчёту отсутствует.")
end
local function set_day(panel,index)
    local day=panel.history and panel.history.days[index]
    if not day then return end
    panel.day=index;panel.selectedDate=day.utc
    if panel.hourlyChart then panel.hourlyChart.hover=nil;panel.hourlyChart:SetTooltip(nil) end
    panel.detail:SetText(os.date("!%d.%m.%Y",day.utc).." UTC · Активность по часам")
    if panel.hoverInfo then
        panel.hoverInfo:SetText(metric_text(day))
    end
end
local function configure_month(panel)
    if not panel.today then return end
    local latest=month_start(panel.today)
    local earliest=earliest_month(panel.today)
    local month=math.max(earliest,math.min(latest,panel.month or latest))
    if panel.month~=month and panel.selected then reset_history(panel,"Загрузка истории…") end
    panel.month=month
    local date=os.date("!*t",panel.month)
    panel.monthLabel:SetText(MONTHS[date.month].." "..date.year.." · UTC")
    panel.monthPrev:SetEnabled(panel.month>earliest)
    panel.monthNext:SetEnabled(panel.month<latest)
end
local function move_month(panel,direction)
    if not active(panel) or not panel.selected or not panel.today then return end
    local month=direction<0 and month_start(panel.month-DAY) or next_month(panel.month)
    if month<earliest_month(panel.today) or month>month_start(panel.today) then return end
    panel.month=month
    reset_history(panel,"Загрузка истории…")
    configure_month(panel)
    request_history(panel,panel.selected)
end
local function select_details(panel,row)
    if not active(panel) then return end
    panel.selected,panel.selectedRow=row.id,row
    reset_history(panel,"Загрузка истории…")
    configure_month(panel)
    panel.person:SetText((row.name~="" and row.name or row.steamid).."  ·  "..row.rank)
    panel.person:SetTooltip(row.steamid)
    panel.totals:SetText("Записанное время работы: "..duration(row.duty))
    panel.detail:SetText("Загрузка истории…")
    detail_show(panel,true)
    request_history(panel,row.id)
end

-- Use only the existing SAM rank-changing command and its native target
-- hierarchy validation. Client filters options, but server authorization
-- remains mandatory (including the offline SteamID argument promise).
local function may_change_rank(panel,row)
    local ply=LocalPlayer()
    return active(panel) and IsValid(ply) and ply:HasPermission("setrankid")
        and type(ply.CanTargetRank)=="function" and ply:CanTargetRank(row.rank)==true
end
local function open_rank_dialog(panel,row)
    if not may_change_rank(panel,row) then return end
    remove_popup(panel,"rankDialog")
    local ply=LocalPlayer()
    local querybox=sam.menu.create_querybox()
    panel.rankDialog=querybox
    querybox:SetTitle("Изменить ранг: "..(row.name~="" and row.name or row.steamid))
    querybox:SetWide(380)
    local ranks=querybox:Add("SAM.ComboBox")
    ranks:SetTall(28)
    local choices={}
    for rank_name in SortedPairsByMemberValue(sam.ranks.get_ranks(),"immunity",true) do
        if rank_name~=row.rank and ply:CanTargetRank(rank_name) then
            local first=next(choices)==nil
            choices[rank_name]=true
            ranks:AddChoice(rank_name,rank_name,first)
        end
    end
    querybox:Done()
    querybox.save:SetEnabled(next(choices)~=nil)
    querybox:SetCallback(function()
        local rank=ranks:GetValue()
        if not may_change_rank(panel,row) or not choices[rank] or not LocalPlayer():CanTargetRank(rank) then return end
        RunConsoleCommand("sam","setrankid",row.steamid,rank)
        timer.Simple(0.65,function() if active(panel) then request_list(panel,false) end end)
    end)
end
local function open_context(panel,buttonPanel,row)
    if not active(panel) then return end
    remove_popup(panel,"contextMenu")
    local menu=vgui.Create("SAM.Menu")
    panel.contextMenu=menu
    menu:SetInternal(buttonPanel)
    menu:SetMinimumWidth(SUI.Scale(260))
    local function copy(label,value)
        menu:AddOption(label,function() if active(panel) then SetClipboardText(value) end end)
    end
    if row.name~="" then copy("Копировать имя",row.name) end
    copy("Копировать SteamID",row.steamid)
    copy("Копировать ранг",row.rank)
    copy("Копировать время работы",duration(row.duty))
    menu:AddSpacer()
    menu:AddOption("Статистика",function() select_details(panel,row) end)
    if may_change_rank(panel,row) then
        menu:AddOption("Изменить ранг",function() open_rank_dialog(panel,row) end)
    end
    menu:SetWide(SUI.Scale(260));menu:InvalidateLayout(true)
    menu:Open()
end
local function detail_icon(self,w,h)
    if self:IsHovered() then draw.RoundedBox(4,2,2,w-4,h-4,Color(53,61,72,200)) end
    local s=math.min(w,h,SUI.Scale(24))
    local x,y=(w-s)/2,(h-s)/2
    -- A single solid clipboard/chart, not overlapping thin glyphs.
    local thick=math.max(2,SUI.Scale(2))
    surface.SetDrawColor(TEXT)
    surface.DrawOutlinedRect(x+s*.18,y+s*.18,s*.64,s*.73,thick)
    draw.RoundedBox(2,x+s*.35,y+s*.08,s*.30,s*.20,TEXT)
    surface.DrawRect(x+s*.32,y+s*.62,s*.09,s*.16)
    surface.DrawRect(x+s*.46,y+s*.51,s*.09,s*.27)
    surface.DrawRect(x+s*.60,y+s*.40,s*.09,s*.38)
end
-- The native PlayerLine uses a fixed information width. Resize its exact
-- inner/container fields for the narrower split view without changing the
-- stock PlayerLine class (Players retains its existing appearance).
local function widths(w)
    local usable=math.max(1,w-SUI.Scale(72))
    local compact=w<SUI.Scale(550)
    local info=math.max(1,math.floor(usable*(compact and .58 or .56)))
    local duty=math.max(1,math.floor(usable*(compact and .20 or .22)))
    return info,duty,math.max(1,usable-info-duty)
end
local function layout_player_row(line,w)
    local infoWidth,dutyWidth,expiryWidth=widths(w)
    local compact=w<SUI.Scale(550)
    local container=line.container
    if IsValid(container) then
        local outer=container:GetParent()
        if IsValid(outer) then outer:SetWide(infoWidth) end
        container:SetWide(infoWidth)
        local rank,name=line.rank,line.name
        local textWidth=math.max(1,infoWidth-SUI.Scale(39))
        local rankWidth=0
        if IsValid(rank) and IsValid(rank.bg) then
            -- Measure the original rank each layout, not its previously
            -- clipped pill width, so closing the split pane restores it.
            rank:SetFont(compact and COMPACT_RANK or line.originalRankFont)
            surface.SetFont(rank:GetFont())
            local natural=surface.GetTextSize(line.row.rank)+SUI.Scale(16)
            -- Prefer the complete rank label when possible, while reserving
            -- actual nickname space; long custom names get their full tooltip.
            local cap=math.max(1,textWidth-SUI.Scale(compact and 38 or 55))
            rankWidth=math.max(1,math.min(natural,cap))
            rank.bg:SetWide(rankWidth)
            rank:SetText(fit(line.row.rank,rank:GetFont(),rankWidth-SUI.Scale(12)))
        end
        if IsValid(name) then
            name:SetFont(compact and COMPACT_NAME or line.originalNameFont)
            local cap=math.max(1,textWidth-rankWidth-SUI.Scale(5))
            local original=line.row.name~="" and line.row.name or "Н/Д"
            local label=fit(original,name:GetFont(),cap)
            surface.SetFont(name:GetFont())
            local natural=surface.GetTextSize(label)
            name:SetWide(math.max(1,math.min(cap,natural+1)))
            name:SetText(label)
        end
    end
    line.dutyCell:SetWide(dutyWidth);line.expiryCell:SetWide(expiryWidth)
    local metricFont=compact and COMPACT_LINE or LINE_FONT
    line.dutyLabel:SetFont(metricFont);line.expiryLabel:SetFont(metricFont)
    line.dutyLabel:SetText(fit(compact and compact_duration(line.row.duty) or duration(line.row.duty),metricFont,dutyWidth-SUI.Scale(4)))
    line.expiryLabel:SetText(fit(expiry_text(line.row.expiry),metricFont,expiryWidth-SUI.Scale(4)))
    local status=line.row.online and "В сети" or "Не в сети"
    line.statusLabel:SetText(fit(status,SMALL_FONT,dutyWidth-SUI.Scale(4)))
end
local function add_row(panel,row)
    local line=panel.roster:Add("SAM.PlayerLine")
    line.row=row;line:DockMargin(0,0,0,8)
    line:SetInfo({steamid=row.steamid,name=row.name,rank=row.rank})
    line.originalNameFont,line.originalRankFont=line.name:GetFont(),line.rank:GetFont()
    line:SetTooltip(row.name.."  |  "..row.steamid.."  |  "..row.rank
        .."\nВремя работы: "..duration(row.duty).."  ·  Срок: "..expiry_text(row.expiry))
    local action=line:Actions()
    line.actionButton=action
    action:On("DoClick",function(self) open_context(panel,self,row) end)
    local details=line:Add("SAM.Button")
    line.detailsButton=details
    details:Dock(RIGHT);details:SetWide(34);details:SetText("");details:ClearPaint()
    details:SetTooltip("Статистика сотрудника")
    details.Paint=detail_icon
    details:On("DoClick",function() select_details(panel,row) end)
    local dutyCell=line:Add("Panel");dutyCell:Dock(LEFT);dutyCell:DockMargin(2,0,0,0)
    line.dutyCell=dutyCell
    line.dutyLabel=textlabel(dutyCell,duration(row.duty),LINE_FONT,GetColor("player_list_data"))
    line.dutyLabel:SetTooltip("Записанное время дежурства с начала наблюдения")
    line.statusLabel=textlabel(dutyCell,row.online and "В сети" or "Не в сети",SMALL_FONT,row.online and ONLINE or OFFLINE)
    line.dutyLabel:SizeToContentsY(0);line.statusLabel:SizeToContentsY(0)
    line:SetTall(math.max(line.size,line.dutyLabel:GetTall()+line.statusLabel:GetTall()+SUI.Scale(2)))
    line.statusLabel:SetTooltip(mode_label(row)..(idle_text(row)~="" and " · "..idle_text(row) or "")
        .." · "..stamp(row.seen))
    local expiryCell=line:Add("Panel");expiryCell:Dock(LEFT)
    line.expiryCell=expiryCell
    line.expiryLabel=textlabel(expiryCell,expiry_text(row.expiry),LINE_FONT,GetColor("player_list_data"))
    line.expiryLabel:SetTooltip(row.expiry>0 and row.expiry~=4294967295 and stamp(row.expiry) or expiry_text(row.expiry))
    local original=line.PerformLayout
    function line:PerformLayout(w,h)
        if original then original(self,w,h) end
        layout_player_row(self,w)
    end
    layout_player_row(line,math.max(1,panel.roster:GetWide()-SUI.Scale(10)))
    panel.roster:Line()
    return line
end
local function list_response(panel,rows,total,page,pageSize,online,limit,today)
    panel.rows,panel.total,panel.page,panel.pageSize,panel.today=rows,total,page,pageSize,today
    panel.pages=math.max(1,math.ceil(total/math.max(1,pageSize)))
    panel.maxdays=limit;configure_month(panel)
    remove_popup(panel,"contextMenu");remove_popup(panel,"rankDialog")
    clear_scroll(panel.roster)
    if panel.roster.VBar then panel.roster.VBar:SetScroll(0) end
    panel.notice:SetText("В сети: "..online.."  ·  Найдено: "..total.."  ·  Текущие сотрудники")
    panel.refreshAt=RealTime()+30
    panel.pageLabel:SetText((total==0 and 0 or page).."/"..(total==0 and 0 or panel.pages))
    panel.previous:SetEnabled(page>1);panel.next:SetEnabled(page<panel.pages)
    local selected
    for _,row in ipairs(rows) do
        add_row(panel,row)
        if row.id==panel.selected then selected=row end
    end
    if not selected then clear_detail(panel)
    else
        panel.selectedRow=selected
        panel.person:SetText((selected.name~="" and selected.name or selected.steamid).."  ·  "..selected.rank)
        -- Refresh selected day range when the roster itself is refreshed.
        request_history(panel,selected.id)
    end
end
local function history_response(panel,id,month,first,days,hours)
    local history={game=0,duty=0,active=0,outside=0,outsideKnown=false,outsideComplete=true,days={},byDate={},recorded=false,month=month,first=first}
    local selected
    for i=1,days do
        local d={utc=first+(i-1)*DAY,game=0,duty=0,active=0,outside=0,outsideKnown=false,outsideComplete=true,hours={},recorded=false}
        for j=1,24 do
            local hour=hours[(i-1)*24+j]
            d.hours[j]=hour
            d.game=d.game+hour.game;d.duty=d.duty+hour.duty;d.active=d.active+hour.active
            d.recorded=d.recorded or hour.recorded
            d.outside=d.outside+(hour.outside or 0)
            d.outsideKnown=d.outsideKnown or hour.outsideKnown
            if hour.recorded and not hour.outsideKnown then d.outsideComplete=false end
        end
        d.outsideKnown=d.outsideKnown and d.outsideComplete
        history.days[i]=d;history.byDate[d.utc]=i;history.recorded=history.recorded or d.recorded
        history.game=history.game+d.game;history.duty=history.duty+d.duty;history.active=history.active+d.active
        history.outside=history.outside+d.outside;history.outsideKnown=history.outsideKnown or d.outsideKnown
        if d.recorded and not d.outsideComplete then history.outsideComplete=false end
        if d.utc==panel.selectedDate then selected=i end
    end
    history.outsideKnown=history.outsideKnown and history.outsideComplete
    panel.history=history
    panel.totals:SetText("Всего записано: "..duration(panel.selectedRow and panel.selectedRow.duty or 0)
        .."  ·  Данные "..dayname(first).."–"..dayname(first+(days-1)*DAY))
    panel.totals:SizeToContentsY(6)
    if panel.dailyChart then panel.dailyChart.hover=nil;panel.dailyChart:SetTooltip(nil) end
    set_day(panel,selected or days)
end
net.Receive(RESPONSE,function()
    local panel=active_panel
    if not active(panel) then if IsValid(panel) then purge(panel) end return end
    local token,mode,ok=net.ReadUInt(16),net.ReadUInt(1),net.ReadBool()
    local expected=panel.expected
    if not expected or expected.token~=token or expected.mode~=mode then return end
    panel.expected=nil
    if mode==0 and expected.revision~=panel.listRevision then return end
    if not ok then
        if mode==1 then
            if expected.id==panel.selected and expected.month==panel.month then
                reset_history(panel,"Не удалось прочитать историю. Обновите список.")
            end
        else
            panel.notice:SetText("Не удалось прочитать список. Обновите.")
        end
        return
    end
    if mode==0 then
        local count,total,page,pageSize,online,limit,today=net.ReadUInt(8),net.ReadUInt(16),net.ReadUInt(16),
            net.ReadUInt(8),net.ReadUInt(16),net.ReadUInt(6),net.ReadUInt(32)
        if count>25 or pageSize<1 or pageSize>25 or count>pageSize or count>total or limit<1 or limit>31 or page<1 then return end
        local rows={}
        for i=1,count do
            rows[i]={id=net.ReadString(),name=net.ReadString(),rank=net.ReadString(),steamid=net.ReadString(),
                online=net.ReadBool(),mode=net.ReadUInt(2),seen=net.ReadUInt(32),idle=net.ReadUInt(11),
                expiry=net.ReadUInt(32),duty=net.ReadUInt(32)}
        end
        list_response(panel,rows,total,page,pageSize,online,limit,today)
    else
        local id,month,first,days=net.ReadString(),net.ReadUInt(32),net.ReadUInt(32),net.ReadUInt(6)
        if id~=expected.id or month~=expected.month or panel.selected~=id or panel.month~=month
            or days<1 or days>math.min(31,panel.maxdays or 31) or first<month or first%DAY~=0
            or first+(days-1)*DAY>=next_month(month) or first+(days-1)*DAY>panel.today then return end
        local hours={}
        for i=1,days*24 do
            hours[i]={game=net.ReadUInt(12),duty=net.ReadUInt(12),active=net.ReadUInt(12),outside=net.ReadUInt(12),
                recorded=net.ReadBool(),outsideKnown=net.ReadBool()}
        end
        history_response(panel,id,month,first,days,hours)
    end
end)

local function chart_area(w,h)
    local left,right,top,bottom=SUI.Scale(37),SUI.Scale(8),SUI.Scale(12),h-SUI.Scale(21)
    return left,right,top,bottom
end
local function chart_index(w,h,count,x,y)
    local left,right,top,bottom=chart_area(w,h)
    if count<1 or w<=left+right or x<left or x>=w-right or y<top or y>bottom then return end
    return math.max(1,math.min(count,math.floor((x-left)/(w-left-right)*count)+1))
end
local function chart_high(rows)
    local peak=0
    for _,row in ipairs(rows) do peak=math.max(peak,row.game,row.duty,row.outside or 0) end
    for _,limit in ipairs({60,120,300,600,900,1800,3600,7200,14400,28800,43200,86400}) do
        if peak<=limit then return limit end
    end
    return peak
end
local function axis_label(seconds)
    if seconds>=3600 then return math.floor(seconds/3600).." ч" end
    return math.floor(seconds/60).." м"
end
local function draw_chart(chart,w,h,rows,daily,selected)
    local left,right,top,bottom=chart_area(w,h)
    draw.RoundedBox(4,0,0,w,h,GetColor("page_switch_bg"))
    if not rows or #rows==0 or bottom<=top or w<=left+right then return end
    local n=#rows
    local step=(w-left-right)/n
    local high=chart_high(rows)
    local scale=(bottom-top)/high
    local function fill(x,y,ww,hh,col)
        if hh<=0 then return end
        surface.SetDrawColor(col);surface.DrawRect(x,y,math.max(1,ww),hh)
    end
    surface.SetDrawColor(Color(117,126,140,95))
    surface.DrawLine(left,top,w-right,top)
    surface.DrawLine(left,bottom,w-right,bottom)
    draw.SimpleText(axis_label(high),SMALL_FONT,left-3,top,TEXT,TEXT_ALIGN_RIGHT,TEXT_ALIGN_CENTER)
    draw.SimpleText("0",SMALL_FONT,left-3,bottom,TEXT,TEXT_ALIGN_RIGHT,TEXT_ALIGN_CENTER)
    surface.SetFont(SMALL_FONT)
    local labelWidth=surface.GetTextSize(daily and "31.12" or "23")+4
    local spacing=math.max(1,math.ceil(labelWidth/math.max(1,step)))
    for i,row in ipairs(rows) do
        local x=left+(i-1)*step
        local barW=math.max(1,step-3)
        -- Active gameplay can overlap extended duty. Plot separate bars,
        -- with active work contained inside total work, never stacked as elapsed time.
        local gameH=row.game*scale;local dutyH=row.duty*scale
        local group=barW/3
        fill(x+1,bottom-gameH,group,gameH,GAME)
        fill(x+1+group,bottom-dutyH,group,dutyH,DUTY)
        local activeH=math.min(dutyH,row.active*scale)
        fill(x+1+group,bottom-activeH,group,activeH,DUTY_ACTIVE)
        if row.outsideKnown or (row.outside or 0)>0 then local outsideH=(row.outside or 0)*scale
            fill(x+1+2*group,bottom-outsideH,group,outsideH,OUTSIDE) end
        if chart.hover==i or daily and i==selected then
            surface.SetDrawColor(chart.hover==i and TEXT or Color(171,182,197))
            surface.DrawOutlinedRect(x,top,math.max(1,step),bottom-top+1,1)
        end
        if (i-1)%spacing==0 then
            local label=daily and dayname(row.utc) or string.format("%02d",i-1)
            draw.SimpleText(label,SMALL_FONT,x+step/2,bottom+1,TEXT,TEXT_ALIGN_CENTER,TEXT_ALIGN_TOP)
        end
    end
end
local function summary(parent,owner)
    local panel=parent:Add("Panel");panel:Dock(TOP);panel:SetTall(SUI.Scale(88))
    panel:SetTooltip("Расширенный режим учитывает работу вне служебной команды. Активная игра может пересекаться с рабочим временем; активное дежурство — часть общего. * Вне дежурства: неполные данные старого периода.")
    function panel:Paint(w,h)
        local history=owner.history
        local items={{GAME,"Активная игра",history and history.game},{DUTY,"Дежурство всего",history and history.duty},
            {DUTY_ACTIVE,"Активное дежурство",history and history.active},
            {OUTSIDE,"Вне дежурства"..(history and not history.outsideKnown and history.outside>0 and " *" or ""),
                history and (history.outsideKnown or history.outside>0) and history.outside}}
        for i,item in ipairs(items) do
            if history and not history.recorded then item[3]=nil end
            local y=(i-1)*h/3;local height=h/3-2
            draw.RoundedBox(3,0,y,w,height,GetColor("page_switch_bg"))
            surface.SetDrawColor(item[1]);surface.DrawRect(3,y+3,3,height-6)
            draw.SimpleText(item[2],SMALL_FONT,12,y+height/2,TEXT,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
            draw.SimpleText(item[3] and duration(item[3]) or "—",VALUE_FONT,w-8,y+height/2,TEXT,TEXT_ALIGN_RIGHT,TEXT_ALIGN_CENTER)
        end
    end
end
local function attach_chart_hover(chart,panel,daily,rows_fn)
    chart:SetMouseInputEnabled(true)
    function chart:OnCursorMoved(x,y)
        local rows=rows_fn()
        local index=rows and chart_index(self:GetWide(),self:GetTall(),#rows,x,y)
        if index==self.hover then return end
        self.hover=index
        if not index then
            self:SetTooltip(nil)
            if panel.day then set_day(panel,panel.day) end
            return
        end
        local row=rows[index]
        local when=daily and os.date("!%d.%m.%Y",row.utc)
            or os.date("!%d.%m.%Y",panel.history.days[panel.day].utc).." "..string.format("%02d:00–%02d:00",index-1,index)
        local values=metric_text(row)
        self:SetTooltip(when.." UTC\n"..values)
        panel.hoverInfo:SetText(when.." UTC\n"..values)
    end
    function chart:OnCursorExited()
        self.hover=nil;self:SetTooltip(nil)
        if panel.day then set_day(panel,panel.day) end
    end
end
local WEEKDAYS={"Пн","Вт","Ср","Чт","Пт","Сб","Вс"}
local function calendar_layout(month,w,h)
    local offset=(os.date("!*t",month).wday+5)%7
    local header=SUI.Scale(19)
    local cols=w/7;local rows=math.ceil((offset+month_days(month))/7)
    return offset,header,cols,math.max(1,(h-header)/rows)
end
local function calendar_date(month,w,h,x,y)
    local offset,header,col,row=calendar_layout(month,w,h)
    if x<0 or x>=w or y<header or y>=h then return end
    local number=math.floor((y-header)/row)*7+math.floor(x/col)-offset+1
    if number<1 or number>month_days(month) then return end
    return month+(number-1)*DAY
end
local function calendar_day(panel,utc)
    local history=panel.history
    if not history or history.month~=panel.month then return end
    local index=history.byDate[utc]
    return index and history.days[index],index
end
local function attach_calendar(calendar,panel)
    calendar:SetMouseInputEnabled(true)
    function calendar:Paint(w,h)
        if not panel.month or not panel.today then return end
        local offset,header,col,row=calendar_layout(panel.month,w,h)
        for i,label in ipairs(WEEKDAYS) do
            draw.SimpleText(label,SMALL_FONT,(i-.5)*col,header/2,OFFLINE,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        end
        local count=month_days(panel.month)
        for n=1,count do
            local utc=panel.month+(n-1)*DAY
            local cell=n-1+offset
            local x=(cell%7)*col+2;local y=header+math.floor(cell/7)*row+2
            local ww,hh=math.max(1,col-4),math.max(1,row-4)
            local day=calendar_day(panel,utc)
            local bg=day and GetColor("page_switch_bg") or Color(35,39,45,140)
            local fg=day and TEXT or OFFLINE
            draw.RoundedBox(4,x,y,ww,hh,bg)
            if day and day.recorded then
                local tint=day.active>0 and DUTY_ACTIVE or day.duty>0 and DUTY
                    or day.outside>0 and OUTSIDE or day.game>0 and GAME or OFFLINE
                draw.RoundedBox(2,x+3,y+hh-5,ww-6,3,tint)
                if hh>SUI.Scale(25) then
                    local minutes=math.floor(day.active/60)
                    local label=day.active>0 and (day.active<60 and "<1м" or minutes.."м") or "0м"
                    draw.SimpleText(label,SMALL_FONT,x+ww-4,y+hh-8,tint,TEXT_ALIGN_RIGHT,TEXT_ALIGN_BOTTOM)
                end
            elseif day and hh>SUI.Scale(25) then
                draw.SimpleText("—",SMALL_FONT,x+ww-4,y+hh-6,OFFLINE,TEXT_ALIGN_RIGHT,TEXT_ALIGN_BOTTOM)
            end
            if utc==panel.selectedDate or utc==self.hover then
                surface.SetDrawColor(utc==self.hover and TEXT or DUTY_ACTIVE)
                surface.DrawOutlinedRect(x,y,ww,hh,1)
            end
            draw.SimpleText(tostring(n),SMALL_FONT,x+5,y+4,fg,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
        end
    end
    function calendar:OnCursorMoved(x,y)
        if not panel.month then return end
        local utc=calendar_date(panel.month,self:GetWide(),self:GetTall(),x,y)
        if utc==self.hover then return end
        self.hover=utc;self:SetTooltip(nil)
        if not utc then if panel.day then set_day(panel,panel.day) end return end
        local day=calendar_day(panel,utc)
        local when=os.date("!%d.%m.%Y",utc).." UTC"
        local values
        if not day then values=utc>panel.today and "Будущая дата" or "Дата вне доступного периода"
        elseif not day.recorded then values="Нет записей за этот день"
        else values=metric_text(day) end
        self:SetTooltip(when.."\n"..values)
        panel.hoverInfo:SetText(when.."\n"..values)
    end
    function calendar:OnCursorExited()
        self.hover=nil;self:SetTooltip(nil)
        if panel.day then set_day(panel,panel.day) end
    end
    function calendar:OnMousePressed(code)
        if code~=MOUSE_LEFT or not active(panel) or not panel.month then return end
        local x,y=self:CursorPos()
        local utc=calendar_date(panel.month,self:GetWide(),self:GetTall(),x,y)
        local _,index=calendar_day(panel,utc)
        if index then set_day(panel,index) end
    end
end
local function choice(parent,wide,entries,selected,callback)
    local box=parent:Add("SAM.ComboBox");box:Dock(RIGHT);box:SetWide(wide);box:DockMargin(4,0,0,0)
    for _,item in ipairs(entries) do box:AddChoice(item[1],item[2],item[2]==selected) end
    box.OnSelect=function(_,_,_,v) if v~=nil then callback(v) end end
    return box
end

sam.menu.add_tab(ICON,function(column_sheet)
    local panel=column_sheet:Add("Panel")
    panel:SetVisible(false);panel:SetAlpha(0)
    panel:Dock(FILL);panel:DockMargin(0,1,0,0);panel:DockPadding(10,10,10,10)
    panel.page=1;panel.sort=3;panel.desc=true;panel.field=1;panel.listRevision=0
    textlabel(panel,"Администраторы",SAM_TAB_TITLE_FONT)
    panel.notice=textlabel(panel,"")
    local toolbar=panel:Add("SAM.Panel");toolbar:Dock(TOP);toolbar:SetTall(30);toolbar:DockMargin(0,6,0,6)
    button(toolbar,"Обновить",function() request_list(panel,false) end,90)
    panel.sortBox=choice(toolbar,127,{{"Время работы",3},{"Имя",0},{"SteamID",1},{"Ранг",2},{"Срок ранга",4},{"Статус",5}},3,
        function(v) panel.sort=v;request_list(panel,true) end)
    -- Native DComboBox:AddChoice drops false data (if data then ...).
    panel.orderBox=choice(toolbar,150,{{"По убыванию","DESC"},{"По возрастанию","ASC"}},"DESC",
        function(v) panel.desc=v=="DESC";request_list(panel,true) end)
    panel.fieldBox=choice(toolbar,135,{{"Поиск (SteamID)",1},{"Имя",2},{"Ранг",3},{"Все поля",0}},1,
        function(v) panel.field=v;request_list(panel,true) end)
    local search=toolbar:Add("SAM.TextEntry");search:Dock(FILL);search:SetNoBar(true);search:SetRadius(4);search:SetPlaceholder("Поиск…")
    search.OnEnter=function() request_list(panel,true) end
    panel.search=search
    local content=panel:Add("Panel");content:Dock(FILL);panel.content=content
    local details=content:Add("SAM.Panel");details:Dock(RIGHT);details:DockMargin(10,0,0,0);details:DockPadding(8,4,0,0)
    details.no_scale=true -- dynamic width is already in actual pixels
    details:SetWide(0);details:SetVisible(false);panel.detailsPane=details
    local detailsHeader=details:Add("Panel");detailsHeader:Dock(TOP);detailsHeader:SetTall(SUI.Scale(28))
    button(detailsHeader,"×",function() clear_detail(panel) end,30)
    local detailTitle=textlabel(detailsHeader,"Статистика",COLUMN_FONT)
    detailTitle:Dock(FILL)
    local detailScroll=details:Add("SAM.ScrollPanel");detailScroll:Dock(FILL);detailScroll:SetVBarPadding(5)
    local detailBody=detailScroll:Add("Panel");detailBody:Dock(TOP)
    detailBody:SetTall(SUI.Scale(545))
    panel.detailScroll=detailScroll
    panel.person=textlabel(detailBody,"Выберите сотрудника из списка.")
    panel.person:SetWrap(true)
    panel.person:SetAutoStretchVertical(true)
    panel.totals=textlabel(detailBody,"");panel.totals:SetWrap(true);panel.totals:SetAutoStretchVertical(true)
    summary(detailBody,panel)
    local rangeBar=detailBody:Add("Panel");rangeBar:Dock(TOP);rangeBar:SetTall(SUI.Scale(30))
    panel.monthNext=button(rangeBar,">",function() move_month(panel,1) end,30)
    panel.monthPrev=button(rangeBar,"<",function() move_month(panel,-1) end,30)
    panel.monthPrev:Dock(LEFT)
    panel.monthLabel=textlabel(rangeBar,"Календарь (UTC)",COLUMN_FONT);panel.monthLabel:Dock(FILL)
    panel.monthLabel:SetContentAlignment(5)
    local daily=detailBody:Add("Panel");daily:Dock(TOP);daily:SetTall(SUI.Scale(170))
    panel.dailyChart=daily
    attach_calendar(daily,panel)
    panel.detail=textlabel(detailBody,"");panel.detail:SetWrap(true);panel.detail:SetAutoStretchVertical(true)
    panel.hoverInfo=textlabel(detailBody,"",SMALL_FONT)
    panel.hoverInfo:SetWrap(true)
    panel.hoverInfo:SetTall(SUI.Scale(77))
    local hourly=detailBody:Add("Panel");hourly:Dock(FILL)
    panel.hourlyChart=hourly
    function hourly:Paint(w,h)
        local day=panel.history and panel.history.days[panel.day]
        draw_chart(self,w,h,day and day.hours,false)
    end
    attach_chart_hover(hourly,panel,false,function()
        local day=panel.history and panel.history.days[panel.day]
        return day and day.hours
    end)
    function content:PerformLayout(w,h)
        local width=panel.detailOpen and math.max(1,math.min(SUI.Scale(560),math.floor(w*(w<SUI.Scale(900) and .45 or .48)))) or 0
        if details:GetWide()~=width then details:SetWide(width) end
        local bodyHeight=math.max(SUI.Scale(545),(h or self:GetTall())-SUI.Scale(35))
        if detailBody:GetTall()~=bodyHeight then detailBody:SetTall(bodyHeight) end
    end

    local list=content:Add("Panel");list:Dock(FILL);panel.listPane=list
    local columns=list:Add("Panel");columns:Dock(TOP);columns:DockMargin(0,3,SUI.Scale(9),4);columns:SetTall(SUI.Scale(24))
    local info=column_label(columns,"Игрок")
    local dutyCol=column_label(columns,"Время работы")
    local expiryCol=column_label(columns,"Срок ранга")
    function columns:PerformLayout(w)
        local a,b,c=widths(w)
        info:SetWide(a);dutyCol:SetWide(b);expiryCol:SetWide(c)
        local compact=w<SUI.Scale(550)
        local font=compact and COMPACT_COLUMN or COLUMN_FONT
        dutyCol:SetFont(font);expiryCol:SetFont(font);info:SetFont(font)
        surface.SetFont(font)
        dutyCol:SetText(surface.GetTextSize("Время работы")>b and "Время\nработы" or "Время работы")
        expiryCol:SetText(surface.GetTextSize("Срок ранга")>c and "Срок\nранга" or "Срок ранга")
        local height=SUI.Scale(compact and 32 or 24)
        if self:GetTall()~=height then self:SetTall(height) end
    end
    local footer=list:Add("SAM.Panel");footer:Dock(BOTTOM);footer:SetTall(30);footer:DockMargin(0,5,0,0)
    footer:Background(GetColor("page_switch_bg"))
    local previous=footer:Add("SAM.Button");previous:Dock(LEFT);previous:SetText("<");previous:SetWide(30);previous:SetEnabled(false)
    previous:On("DoClick",function()
        if panel.page>1 then panel.page=panel.page-1;request_list(panel,false) end
    end)
    panel.previous=previous
    local nextPage=footer:Add("SAM.Button");nextPage:Dock(RIGHT);nextPage:SetText(">");nextPage:SetWide(30);nextPage:SetEnabled(false)
    nextPage:On("DoClick",function()
        if panel.page<(panel.pages or 1) then panel.page=panel.page+1;request_list(panel,false) end
    end)
    panel.next=nextPage
    panel.pageLabel=footer:Add("SAM.Label");panel.pageLabel:Dock(FILL);panel.pageLabel:SetText("0/0")
    panel.pageLabel:SetFont(SAM_TAB_DESC_FONT);panel.pageLabel:SetContentAlignment(5)
    local roster=list:Add("SAM.ScrollPanel");roster:Dock(FILL);roster:SetVBarPadding(6)
    panel.roster=roster
    function panel:Think()
        local now=RealTime()
        local expired=self.expected and now>self.expected.deadline
        local refresh=self:IsVisible() and self.refreshAt and now>=self.refreshAt
            and not self.queued and not self.expected and not IsValid(self.contextMenu) and not IsValid(self.rankDialog)
        local ready=self.queued and not self.expected and now>=next_request
        -- Global permission hook purges a live tab each frame. No duplicate
        -- permission lookup for a panel with no request/timeout/refresh work.
        if not expired and not refresh and not ready then return end
        if not active(self) then return end
        if expired then
            if self.expected.mode==0 then self.notice:SetText("Ответ не получен. Нажмите «Обновить».")
            elseif self.expected.id==self.selected and self.expected.month==self.month then
                reset_history(self,"История не получена. Нажмите «Обновить».")
            end
            self.expected=nil
        end
        if refresh then
            self.refreshAt=now+30;request_list(self,false)
        end
        if self.expected or not self.queued or now<next_request then return end
        local request=self.queued;self.queued=nil
        serial=(serial+1)%65536;next_request=now+0.9
        request.token=serial;request.deadline=now+8;self.expected=request
        net.Start(REQUEST);net.WriteUInt(serial,16);net.WriteUInt(request.mode,1)
        if request.mode==0 then
            net.WriteUInt(request.page,16);net.WriteUInt(request.sort,3);net.WriteBool(request.desc)
            net.WriteUInt(request.field,2);net.WriteString(request.search)
        else net.WriteString(request.id);net.WriteUInt(request.month,32) end
        net.SendToServer()
    end
    local previous_on_remove=panel.OnRemove
    function panel:OnRemove()
        remove_popup(self,"contextMenu");remove_popup(self,"rankDialog")
        self.queued,self.expected,self.rows,self.history=nil,nil,nil,nil
        self.selected,self.selectedRow,self.day=nil,nil,nil
        if active_panel==self then active_panel=nil end
        if previous_on_remove then previous_on_remove(self) end
    end
    if IsValid(active_panel) then purge(active_panel) end
    active_panel=panel;last_allowed=permitted()==true
    style_sheet(column_sheet);request_list(panel,false)
    return panel
end,permitted,2.5)

hook.Add("Think","HVM.AdminActivity.Permission",function()
    style_sidebar()
    -- With no instantiated report, there are no private data to purge.
    -- The SAM tab predicate still checks permission when the menu requests it.
    if not IsValid(active_panel) then last_allowed=false;return end
    local allowed=permitted()==true
    if not allowed and last_allowed then purge(active_panel) end
    if allowed and not last_allowed then request_list(active_panel,false) end
    last_allowed=allowed
end)
local function refresh_rank()
    if active(active_panel) then request_list(active_panel,false) end
end
hook.Add("SAM.ChangedPlayerRank","HVM.AdminActivity.Roster",refresh_rank)
hook.Add("SAM.ChangedSteamIDRank","HVM.AdminActivity.Roster",refresh_rank)
for _,event in ipairs({"SAM.AddedRank","SAM.RemovedRank","SAM.RankNameChanged","SAM.ChangedInheritRank",
    "SAM.RankPermissionGiven","SAM.RankPermissionTaken"}) do
    hook.Add(event,"HVM.AdminActivity.Roster",refresh_rank)
end
