-- Native VGUI chat. DHTML required a browser document/focus bridge and did
-- not work reliably on the actual client. Reuse the prototype's visual style
-- while keeping input, dragging, copy and network submission in GLua.
local cfg,hvm=HVM.Config.Chat,HVM.Chat
-- Remove the previous implementation before checking Enabled. AutoRefresh
-- otherwise leaves the old hooks hiding the stock chat indefinitely.
if hvm.CloseUI then hvm.CloseUI() end
local oldWrapper=hvm.AddTextWrapper
if hvm.NativeAddText and (not oldWrapper or chat.AddText==oldWrapper) then
    chat.AddText=hvm.NativeAddText
end
hvm.AddTextWrapper,hvm.CloseUI,hvm.Frame=nil,nil,nil
hvm.IsOpen=false
for event,id in pairs({
    PlayerBindPress="HVM.Chat.Key", StartChat="HVM.Chat.NativeOpen",
    OnPauseMenuShow="HVM.Chat.CloseOnEscape", OnScreenSizeChanged="HVM.Chat.Resize",
    HUDShouldDraw="HVM.Chat.HideStock", HUDPaint="HVM.Chat.ClosedHUD",
    ShutDown="HVM.Chat.Close"
}) do hook.Remove(event,id) end
timer.Remove("HVM.Chat.OpenTick")
net.Receive(hvm.MessageNet,function() end)
local generation=(hvm.UIGeneration or 0)+1
hvm.UIGeneration=generation
if not cfg.Enabled then hvm.NativeAddText=nil return end
local function current() return generation==hvm.UIGeneration and HVM.Config.Chat.Enabled end
local ui,theme=HVM.UI,HVM.UI.Theme
local limit=math.Clamp(cfg.MaxCharacters or 280,1,1000)
local historyLimit=math.Clamp(cfg.HistoryLimit or 100,1,300)
local messages,ids,rows={}, {}, {}
local history,historyAt,draft={},1,""
local filter="all"
local tabs,commands,matches={}, {}, {}
local active,dismissed=1,false
local frame,entry,log,suggestions,suggestionList,counter,notice,announce,contextMenu
local savedX,savedY
local open,updating=false,false
local localID,lastStaffKey=0,nil
hvm.IsOpen=false

local blue=Color(139,201,250)
local channels={["local"]="ЛОКАЛЬНЫЙ",global="ГЛОБАЛЬНЫЙ",announce="ОБЪЯВЛЕНИЕ",system="СИСТЕМА"}
local channelColors={["local"]=Color(153,219,178),global=blue,announce=theme.Danger,system=theme.Muted}
local argLabels={player="игрок",players="игроки",length="срок",amount="количество",number="число",
    reason="причина",text="текст",message="сообщение",seconds="секунды",damage="урон",rank="ранг",
    steamid="SteamID",model="модель",minutes="минуты"}
local function valid(panel) return IsValid(panel) end
local function visible(m) return filter=="all" or m.channel==filter or m.channel=="system" end
local function focus_input()
    if open and valid(entry) then entry:RequestFocus() end
end
local function copy_menu(m)
    if not open then return end
    if valid(contextMenu) then contextMenu:Remove() end
    contextMenu=DermaMenu(false,frame)
    contextMenu:AddOption("Скопировать",function()
        SetClipboardText("["..m.time.."] ["..(channels[m.channel] or "").."] "..m.nick..": "..m.text)
        focus_input()
    end)
    contextMenu:Open()
end
local function scroll_bottom()
    if not valid(log) then return end
    log:InvalidateLayout(true)
    local bar=log:GetVBar()
    if valid(bar) then bar:SetScroll(bar.CanvasSize or 0) end
end
local function create_row(m)
    if not valid(log) or not visible(m) then return end
    local row=vgui.Create("DPanel",log:GetCanvas())
    row:Dock(TOP)
    row:DockMargin(2,1,2,4)
    row:SetMouseInputEnabled(true)
    local width=math.max(100,log:GetWide()-21)
    local wrapped,height=ui.WrapText(m.text,"HVM.UI.Small",width-22)
    row:SetTall(math.max(43,height+33))
    row.Paint=function(_,w,h)
        local announcement=m.channel=="announce"
        draw.RoundedBox(7,0,0,w,h,announcement and Color(255,156,127,17) or Color(49,67,86,75))
        local tint=m.monster and theme.Danger or blue
        if m.channel=="system" then tint=theme.Muted end
        local tag=channels[m.channel] or ""
        surface.SetFont("HVM.UI.Small")
        local tagWidth=surface.GetTextSize(tag)
        surface.SetFont("HVM.UI.Small")
        local timeWidth=surface.GetTextSize(m.time)
        draw.SimpleText(ui.FitText(m.nick,"HVM.UI.Body",math.max(45,w-tagWidth-timeWidth-40)),
            "HVM.UI.Body",9,12,tint,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        draw.SimpleText(tag,"HVM.UI.Small",w-timeWidth-21-tagWidth,12,
            announcement and theme.Danger or theme.Muted,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        draw.SimpleText(m.time,"HVM.UI.Small",w-8,12,theme.Muted,TEXT_ALIGN_RIGHT,TEXT_ALIGN_CENTER)
    end
    row.OnMousePressed=function(_,key) if key==MOUSE_RIGHT then copy_menu(m) end end
    local body=vgui.Create("RichText",row)
    body:SetPos(8,24)
    body:SetSize(width-16,height+7)
    body:SetVerticalScrollbarEnabled(false)
    body:SetMouseInputEnabled(true)
    body:SetKeyboardInputEnabled(true)
    body.PerformLayout=function(self)
        self:SetFontInternal("HVM.UI.Small")
        if self.SetBGColor then self:SetBGColor(Color(0,0,0,0)) end
    end
    body:InsertColorChange(theme.Text.r,theme.Text.g,theme.Text.b,255)
    body:AppendText(m.text)
    local basePressed=body.OnMousePressed
    body.OnMousePressed=function(self,key)
        if key==MOUSE_RIGHT then copy_menu(m) return end
        if basePressed then basePressed(self,key) end
    end
    rows[m.id]=row
end
local function rebuild_messages()
    if not valid(log) then return end
    for _,row in pairs(rows) do if valid(row) then row:Remove() end end
    rows={}
    for _,m in ipairs(messages) do create_row(m) end
    scroll_bottom()
end
local function add_message(m)
    if not current() or ids[m.id] then return end
    m.arrived=RealTime()
    messages[#messages+1]=m
    ids[m.id]=true
    if #messages>historyLimit then
        local old=table.remove(messages,1)
        ids[old.id]=nil
        if valid(rows[old.id]) then rows[old.id]:Remove() end
        rows[old.id]=nil
    end
    if open and valid(log) and visible(m) then
        local bar=log:GetVBar()
        local follow=not valid(bar) or (bar.CanvasSize or 0)-bar:GetScroll()<30
        create_row(m)
        if follow then scroll_bottom() end
    end
    if m.channel=="announce" then surface.PlaySound(cfg.AnnouncementSound or "buttons/button9.wav") end
end
net.Receive(hvm.MessageNet,function()
    local id,nick,teamID=net.ReadString(),net.ReadString(),net.ReadUInt(16)
    local channel,text,time=net.ReadString(),net.ReadString(),net.ReadString()
    add_message({id=id,nick=nick,monster=teamID==HVM.Constants.Team.MONSTERS,channel=channel,text=text,time=time})
end)

-- Retain standard SAM/private/system chat output, including the console.
local native=chat.AddText
hvm.NativeAddText=native
hvm.AddTextWrapper=function(...)
    native(...)
    if not current() then return end
    local parts={}
    for i=1,select("#",...) do
        local value=select(i,...)
        if isstring(value) then parts[#parts+1]=value
        elseif IsValid(value) and value.IsPlayer and value:IsPlayer() then parts[#parts+1]=value:Nick() end
    end
    if #parts==0 then return end
    localID=localID+1
    add_message({id="native:"..localID,nick="Сервер",channel="system",
        text=table.concat(parts),time=os.date("%H:%M")})
end
chat.AddText=hvm.AddTextWrapper

local function set_typing(value)
    net.Start(hvm.TypingNet)
    net.WriteBool(value)
    net.SendToServer()
end

local function close()
    if not open then return end
    open,hvm.IsOpen=false,false
    timer.Remove("HVM.Chat.OpenTick")
    set_typing(false)
    if valid(entry) then draft=entry:GetText();entry:KillFocus() end
    if valid(contextMenu) then contextMenu:Remove() end
    contextMenu=nil
    local old=frame
    frame,entry,log,suggestions,suggestionList,counter,notice,announce=nil,nil,nil,nil,nil,nil,nil,nil
    hvm.Frame=nil
    rows,tabs={},{}
    if valid(old) then
        savedX,savedY=old:GetPos()
        old:MouseCapture(false)
        old:SetKeyboardInputEnabled(false)
        old:SetMouseInputEnabled(false)
        old:SetVisible(false)
        old:Remove()
    end
    -- Do not interfere with another deliberately open interface.
    if not (HVM.TeamPicker and HVM.TeamPicker.IsOpen)
        and not (HVM.Scoreboard and valid(HVM.Scoreboard.Frame)) then gui.EnableScreenClicker(false) end
end

hvm.CloseUI=close
local refresh_suggestions
local function set_input(text)
    if not valid(entry) then return end
    updating=true
    entry:SetText(text)
    entry:SetCaretPos(utf8.len(text) or 0)
    updating=false
    refresh_suggestions()
end
local function choose(index)
    local choice=matches[index]
    if not choice then return end
    dismissed=false
    set_input("!"..choice.name.." ")
    focus_input()
end
refresh_suggestions=function()
    if not valid(entry) or not valid(suggestions) then return end
    local text=entry:GetText()
    local length=utf8.len(text) or 0
    counter:SetText(length.." / "..limit)
    local prefix=not dismissed and text:match("^!(%S*)$")
    local selected=not dismissed and text:match("^!(%S+)%s")
    local syntax
    matches={}
    for _,cmd in ipairs(commands) do
        if prefix and cmd.name:sub(1,#prefix)==prefix:lower() then matches[#matches+1]=cmd end
        if selected and cmd.name==selected:lower() and cmd.args~="" then syntax=cmd end
    end
    active=math.Clamp(active,1,math.max(1,#matches))
    suggestionList:Clear()
    suggestions:SetVisible(#matches>0 or syntax~=nil)
    if #matches==0 and not syntax then return end

    local _,inputY=entry:GetPos()
    local innerWidth=suggestions:GetWide()-8
    local maxHeight=math.max(44,inputY-61)
    -- Fixed, keyboard/clickable pages rather than a scrollbar. Keep the
    -- complete permitted registry reachable, even for superadmins.
    local pageSize=math.max(1,math.min(5,math.floor((maxHeight-34)/40)))
    local page=math.floor((active-1)/pageSize)
    local first=page*pageSize+1
    local last=math.min(#matches,first+pageSize-1)
    local paged=#matches>pageSize
    local shown={}
    if syntax then shown[1]={cmd=syntax}
    else for i=first,last do shown[#shown+1]={cmd=matches[i],index=i} end end
    local y=0
    for _,item in ipairs(shown) do
        local cmd,index=item.cmd,item.index
        local rowHeight=cmd.args=="" and 28 or 40
        local b=vgui.Create(index and "DButton" or "DPanel",suggestionList)
        b:SetPos(0,y);b:SetSize(innerWidth,rowHeight)
        if index then b:SetText("");b.DoClick=function() choose(index) end end
        b.Paint=function(self,w,h)
            if index and (active==index or self:IsHovered()) then draw.RoundedBox(5,0,0,w,h,theme.Raised) end
            draw.SimpleText("!"..cmd.name,"HVM.UI.Small",8,5,blue,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
            if cmd.args~="" then
                draw.SimpleText(ui.FitText(cmd.args,"HVM.UI.Small",w-16),"HVM.UI.Small",8,21,theme.Text,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
            end
        end
        if cmd.args~="" then b:SetTooltip(cmd.args) end
        y=y+rowHeight
    end
    if paged then
        local function page_button(label,x,target)
            local b=vgui.Create("DButton",suggestionList)
            b:SetPos(x,y);b:SetSize(28,24);b:SetText(label)
            b:SetFont("HVM.UI.Body");b:SetTextColor(blue)
            b.Paint=function(self,w,h)
                if self:IsHovered() then draw.RoundedBox(5,0,0,w,h,theme.Raised) end
            end
            b.DoClick=function()
                active=target;refresh_suggestions();focus_input()
            end
        end
        page_button("‹",0,math.max(1,first-pageSize))
        page_button("›",innerWidth-28,math.min(#matches,last+1))
        local pagination=vgui.Create("DLabel",suggestionList)
        pagination:SetPos(32,y);pagination:SetSize(innerWidth-64,24)
        pagination:SetContentAlignment(5);pagination:SetFont("HVM.UI.Small")
        pagination:SetTextColor(theme.Muted)
        pagination:SetText((page+1).." / "..math.ceil(#matches/pageSize).."   ·   ↑ ↓   ·   Tab")
        y=y+24
    end
    suggestions:SetTall(y+8)
    suggestions:SetPos(10,inputY-suggestions:GetTall()-5)
    suggestionList:SetSize(innerWidth,y)
end

local function update_staff()
    if not open or not valid(entry) then return end
    local ply=LocalPlayer()
    local list={}
    if IsValid(ply) and sam and sam.command and sam.command.get_commands then
        for _,cmd in ipairs(sam.command.get_commands()) do
            if not cmd.permission or (ply.HasPermission and ply:HasPermission(cmd.permission)) then
                local args={}
                for _,arg in ipairs(cmd.args or {}) do
                    local name=tostring(arg.hint or arg.name or "")
                    name=argLabels[name] or name
                    if name~="" then args[#args+1]=arg.optional and "["..name.."]" or "<"..name..">" end
                end
                list[#list+1]={name=cmd.name,args=table.concat(args," ")}
            end
        end
        table.sort(list,function(a,b) return a.name<b.name end)
    end
    local signature={}
    for _,cmd in ipairs(list) do signature[#signature+1]=cmd.name..":"..cmd.args end
    local allowed=hvm.CanAnnounce(ply)
    local key=tostring(allowed).."|"..table.concat(signature,"|")
    if lastStaffKey~=key then
        lastStaffKey=key
        commands=list
        announce:SetVisible(allowed)
        refresh_suggestions()
    end
end
local function select_filter(value)
    filter=value
    if valid(entry) then
        entry:SetPlaceholderText(value=="global" and "Сообщение всему серверу…" or "Напишите тем, кто рядом…")
    end
    if valid(notice) then notice:SetText("") end
    rebuild_messages()
    focus_input()
end
local function submit()
    if not current() then close() return end
    if not open or not valid(entry) then return end
    local text=string.Trim(entry:GetText())
    local parsed=hvm.Parse(text,filter=="global" and "global" or "local")
    if not parsed then focus_input() return end
    net.Start(hvm.SubmitNet)
    net.WriteUInt(filter=="global" and 1 or 0,2)
    net.WriteString(text)
    net.SendToServer()
    history[#history+1]=text
    if #history>50 then table.remove(history,1) end
    historyAt=#history+1
    draft=""
    active,dismissed=1,false
    set_input("")
    if cfg.CloseAfterSend then close() return end
    if filter=="announce" and not text:match("^/announce%s") then
        notice:SetText("Обычный текст отправляется в локальный канал.")
    else notice:SetText("") end
    focus_input()
end

local function create()
    frame=vgui.Create("DFrame")
    hvm.Frame=frame
    frame:SetTitle("")
    frame:ShowCloseButton(false)
    frame:SetDraggable(true)
    frame:SetScreenLock(true)
    frame:SetSizable(false)
    frame:SetPaintShadow(false)
    frame:SetBackgroundBlur(false)
    frame:SetDeleteOnClose(false)
    local w,h=math.min(535,ScrW()-30),math.min(390,ScrH()-55)
    frame:SetSize(w,h)
    frame:SetPos(math.Clamp(savedX or 16,0,math.max(0,ScrW()-w)),
        math.Clamp(savedY or (ScrH()-h-28),0,math.max(0,ScrH()-h)))
    if valid(frame.lblTitle) then frame.lblTitle:SetMouseInputEnabled(false) end
    -- Crucial: keep DFrame's native Think/OnMousePressed; it implements drag.
    frame.Paint=function(_,width,height)
        draw.RoundedBox(10,0,0,width,height,Color(25,36,49,245))
        draw.RoundedBox(8,1,1,width-2,height-2,theme.Background)
        surface.SetDrawColor(123,147,171,180)
        surface.DrawRect(width/2-16,9,32,2)
    end
    frame.OnClose=close
    frame.OnRemove=function(self)
        if frame==self then
            savedX,savedY=self:GetPos()
            -- External removal has already begun; don't recursively remove it.
            frame=nil
            close()
        end
    end
    frame.OnKeyCodePressed=function(_,key) if key==KEY_ESCAPE then close() end end
    local x=vgui.Create("DButton",frame)
    x:SetPos(w-25,2);x:SetSize(22,20);x:SetText("×");x:SetFont("HVM.UI.Body")
    x:SetTextColor(theme.Muted);x.Paint=function() end;x.DoClick=close
    local tabData={{"all","Все"},{"local","Локальный"},{"global","Глобальный"},{"announce","Объявления"}}
    local tabW=(w-20)/#tabData
    for i,data in ipairs(tabData) do
        local id,label=data[1],data[2]
        local tab=vgui.Create("DButton",frame)
        tab:SetPos(10+(i-1)*tabW,24);tab:SetSize(tabW,33);tab:SetText("")
        tab.Paint=function(self,width,height)
            draw.SimpleText(label,"HVM.UI.Small",width/2,height/2,
                filter==id and blue or theme.Muted,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
            if filter==id then surface.SetDrawColor(blue);surface.DrawRect(5,height-2,width-10,2) end
        end
        tab.DoClick=function() select_filter(id) end
        tabs[id]=tab
    end
    log=vgui.Create("DScrollPanel",frame)
    log:SetPos(10,59);log:SetSize(w-20,math.max(60,h-145))
    log.Paint=function(_,width,height) draw.RoundedBox(7,0,0,width,height,Color(23,34,47,105)) end
    local bar=log:GetVBar()
    if valid(bar) then bar:SetWide(5);bar:SetHideButtons(true) end
    local inputY=h-78
    entry=vgui.Create("DTextEntry",frame)
    entry:SetPos(10,inputY);entry:SetSize(w-110,34)
    entry:SetFont("HVM.UI.Body");entry:SetTextColor(theme.Text)
    entry:SetPlaceholderColor(theme.Muted);entry:SetPlaceholderText("Напишите тем, кто рядом…")
    entry:SetDrawBackground(false)
    entry.Paint=function(self,width,height)
        draw.RoundedBox(7,0,0,width,height,theme.Raised)
        self:DrawTextEntryText(theme.Text,blue,theme.Text)
        if self:GetText()=="" and not self:HasFocus() then
            draw.SimpleText(self:GetPlaceholderText(),"HVM.UI.Small",7,height/2,theme.Muted,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        end
    end
    local send=ui.Button(frame,"Отправить",submit,true)
    send.HVMAccent=blue;send:SetPos(w-94,inputY);send:SetSize(84,34)
    counter=vgui.Create("DLabel",frame)
    counter:SetPos(w-90,h-41);counter:SetSize(80,17);counter:SetFont("HVM.UI.Small")
    counter:SetTextColor(theme.Muted);counter:SetContentAlignment(6)
    notice=vgui.Create("DLabel",frame)
    notice:SetPos(12,h-23);notice:SetSize(math.max(40,w-136),18);notice:SetFont("HVM.UI.Small")
    notice:SetTextColor(blue);notice:SetText("")
    local hint=vgui.Create("DLabel",frame)
    hint:SetPos(12,h-41);hint:SetSize(w*0.43,17);hint:SetFont("HVM.UI.Small")
    hint:SetTextColor(theme.Muted);hint:SetText("! команды · ↑ ↓ история")
    announce=ui.Button(frame,"Объявление",function()
        local text=entry:GetText()
        if not text:match("^/announce%s") then set_input("/announce "..text) end
        focus_input()
    end)
    announce:SetPos(w-118,h-25);announce:SetSize(108,21);announce:SetVisible(false)
    suggestions=vgui.Create("DPanel",frame)
    suggestions:SetWide(w-20);suggestions:SetZPos(150);suggestions:SetVisible(false)
    suggestions.Paint=function(_,width,height) draw.RoundedBox(8,0,0,width,height,theme.Surface) end
    suggestionList=vgui.Create("DPanel",suggestions)
    suggestionList:SetPos(4,4)
    entry.OnChange=function(self)
        if updating then return end
        local text=self:GetText()
        local length=utf8.len(text) or 0
        if length>limit then set_input(utf8.sub(text,1,limit));text=self:GetText() end
        draft=text
        historyAt=#history+1
        active,dismissed=1,false
        refresh_suggestions()
    end
    local nativeTyped=entry.OnKeyCodeTyped
    entry.OnKeyCodeTyped=function(self,key)
        if key==KEY_ENTER or key==KEY_PAD_ENTER then submit() return end
        if key==KEY_ESCAPE then
            if valid(suggestions) and suggestions:IsVisible() then dismissed=true;refresh_suggestions()
            else close() end
            return
        end
        if #matches>0 and (key==KEY_UP or key==KEY_DOWN or key==KEY_TAB) then
            if key==KEY_TAB then choose(active) return end
            active=(active-1+(key==KEY_UP and -1 or 1))%#matches+1
            refresh_suggestions();return
        elseif key==KEY_UP or key==KEY_DOWN then
            if historyAt==#history+1 then draft=self:GetText() end
            historyAt=math.Clamp(historyAt+(key==KEY_UP and -1 or 1),1,#history+1)
            dismissed=false;active=1
            set_input(historyAt==#history+1 and draft or history[historyAt] or "")
            return
        elseif key==KEY_TAB then return end
        if nativeTyped then nativeTyped(self,key) end
    end
    entry.OnEnter=submit
    lastStaffKey=nil
    set_input(draft)
    select_filter(filter)
end

local function show(global)
    if not current() then return end
    if HVM.TeamPicker and HVM.TeamPicker.IsOpen then return end
    if open and valid(frame) then focus_input() return end
    open,hvm.IsOpen=true,true
    if global then filter="global" end
    historyAt=#history+1;active,dismissed=1,false
    create()
    frame:MakePopup()
    frame:SetMouseInputEnabled(true)
    frame:SetKeyboardInputEnabled(true)
    focus_input()
    timer.Simple(0,focus_input)
    set_typing(true)
    update_staff()
    timer.Create("HVM.Chat.OpenTick",1,0,function()
        if not current() or not open or not valid(frame) then close() return end
        update_staff()
        set_typing(true)
    end)
end
hook.Add("PlayerBindPress","HVM.Chat.Key",function(_,bind,pressed)
    if not current() or not pressed then return end
    if input.TranslateAlias then bind=input.TranslateAlias(bind) or bind end
    bind=string.lower(string.Trim(bind))
    if bind=="messagemode" or bind=="messagemode2" then
        show(bind=="messagemode2")
        return true
    end
end)
hook.Add("StartChat","HVM.Chat.NativeOpen",function(teamOnly)
    if not current() then return end
    -- StartChat=true hides the engine chat but does NOT stop it grabbing focus.
    -- Close that native window after the engine's open tick before making the
    -- custom panel a popup. The normal key bind is intercepted above instead.
    timer.Simple(0,function()
        if not current() then return end
        chat.Close()
        show(teamOnly)
        focus_input()
    end)
    return true
end)
hook.Add("OnPauseMenuShow","HVM.Chat.CloseOnEscape",function()
    if open then close();return false end
end)
hook.Add("OnScreenSizeChanged","HVM.Chat.Resize",function()
    if open then close();timer.Simple(0,function() show(false) end) end
end)
hook.Add("HUDShouldDraw","HVM.Chat.HideStock",function(name)
    if current() and name=="CHudChat" then return false end
end)
hook.Add("HUDPaint","HVM.Chat.ClosedHUD",function()
    if not current() or open or not GetConVar("cl_drawhud"):GetBool() or (HVM.TeamPicker and HVM.TeamPicker.IsOpen) then return end
    local x,y=18,ScrH()-95
    local width=math.max(140,math.min(440,math.floor(ScrW()*0.34),ScrW()-36))
    local top=math.max(22,y-math.floor(ScrH()*0.44))
    local now=RealTime()
    for i=#messages,math.max(1,#messages-5),-1 do
        local m=messages[i]
        local age=now-m.arrived
        if age>=9 then break end
        local alpha=math.floor(255*math.Clamp(9-age,0,1))
        local function faded(c,opacity) return Color(c.r,c.g,c.b,math.floor(alpha*(opacity or 1))) end
        if m.hudWidth~=width then
            m.hudWidth=width
            m.hudWrapped,m.hudHeight=ui.WrapText(m.text,"HVM.UI.Small",width-22)
        end
        local height=m.hudHeight+34
        if y-height<top and i<#messages then break end
        y=y-height
        local tint=channelColors[m.channel] or theme.Muted
        local label=channels[m.channel] or channels.system
        local nickTint=m.channel=="system" and theme.Muted or m.monster and theme.Danger or blue
        surface.SetFont("HVM.UI.Small")
        local tagWidth=surface.GetTextSize(label)+14
        draw.RoundedBox(7,x,y,width,height,faded(theme.Background,0.84))
        draw.RoundedBox(4,x+7,y+6,tagWidth,19,faded(tint,0.22))
        draw.SimpleText(label,"HVM.UI.Small",x+7+tagWidth/2,y+15,faded(tint),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        draw.SimpleText(ui.FitText(m.nick,"HVM.UI.Small",math.max(10,width-tagWidth-26)),
            "HVM.UI.Small",x+14+tagWidth,y+15,faded(nickTint),TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        draw.DrawText(m.hudWrapped,"HVM.UI.Small",x+10,y+28,faded(theme.Text),TEXT_ALIGN_LEFT)
        y=y-5
    end
end)
hook.Add("ShutDown","HVM.Chat.Close",close)
