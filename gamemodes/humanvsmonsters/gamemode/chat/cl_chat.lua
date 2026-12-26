-- Native VGUI chat. DHTML required a browser document/focus bridge and did
-- not work reliably on the actual client. Reuse the prototype's visual style
-- while keeping input, dragging, copy and network submission in GLua.
local cfg,hvm=HVM.Config.Chat,HVM.Chat
-- Preserve the visible old window position even when this version is first
-- hot-loaded over the earlier, session-only placement implementation.
local previousPosition
if IsValid(hvm.Frame) then
    local x,y=hvm.Frame:GetPos()
    previousPosition={x=x,y=y,w=hvm.Frame:GetWide(),h=hvm.Frame:GetTall(),sw=ScrW(),sh=ScrH()}
end
-- Remove the previous implementation before checking Enabled. AutoRefresh
-- otherwise leaves the old hooks hiding the stock chat indefinitely.
if hvm.CloseUI then hvm.CloseUI() end
local oldWrapper=hvm.AddTextWrapper
if hvm.NativeAddText and (not oldWrapper or chat.AddText==oldWrapper) then
    chat.AddText=hvm.NativeAddText
end
hvm.AddTextWrapper,hvm.CloseUI,hvm.Frame,hvm.GetTypingMotionStatus=nil,nil,nil,nil
hvm.SettingsPanel,hvm.GetChatPreferences,hvm.GetTypingPreferences=nil,nil,nil
hvm.IsOpen=false
for event,id in pairs({
    PlayerBindPress="HVM.Chat.Key", StartChat="HVM.Chat.NativeOpen",
    OnPauseMenuShow="HVM.Chat.CloseOnEscape", OnScreenSizeChanged="HVM.Chat.Resize",
    HUDShouldDraw="HVM.Chat.HideStock", HUDPaint="HVM.Chat.ClosedHUD",
    Think="HVM.Chat.AnnouncementAudio", ShutDown="HVM.Chat.Close",
    ChatText="HVM.Chat.ServerText", OnPlayerChat="HVM.Chat.ServerPlayerChat"
}) do hook.Remove(event,id) end
timer.Remove("HVM.Chat.OpenTick")
net.Receive(hvm.MessageNet,function() end)
local generation=(hvm.UIGeneration or 0)+1
hvm.UIGeneration=generation
if not cfg.Enabled then hvm.NativeAddText=nil return end
local function current() return generation==hvm.UIGeneration and HVM.Config.Chat.Enabled end

-- Local saved preferences only. -1 is an explicit inherit sentinel, not a
-- copy of today's defaults, so reset/future server config updates stay live.
local optionNames={Enabled="hvm_chat_typing_animation",Duration="hvm_chat_typing_duration",
    MessageSounds="hvm_chat_message_sounds", -- old aggregate override, migrate as fallback
    LocalSounds="hvm_chat_sound_local",GlobalSounds="hvm_chat_sound_global",
    AdminSounds="hvm_chat_sound_admin",SystemSounds="hvm_chat_sound_system",
    TypingSounds="hvm_chat_sound_typing",AnnouncementSounds="hvm_chat_sound_announce",
    PosX="hvm_chat_pos_x",PosY="hvm_chat_pos_y"}
local options={}
hvm.PreferenceFallback=hvm.PreferenceFallback or {}
for key,name in pairs(optionNames) do
    -- CreateClientConVar can fail if the name already exists, e.g. after
    -- AutoRefresh. Reuse its real archived client ConVar instead of falling
    -- back to an unrelated in-memory value on every script refresh.
    local cv=GetConVar and GetConVar(name)
    if not cv or not cv.GetString then
        cv=CreateClientConVar and CreateClientConVar(name,"-1",true,false,"HVM local chat preference (-1 = server default)")
    end
    if cv and cv.GetString then
        options[key]=cv
        -- A previous hot-refreshed version may have stored the user's last
        -- action only in its fallback table. Save it once, then use real CVar.
        if hvm.PreferenceFallback[key]~=nil and cv.SetString then
            cv:SetString(tostring(hvm.PreferenceFallback[key]))
            hvm.PreferenceFallback[key]=nil
        end
    end
end
local function read_option(key)
    local cv=options[key]
    return cv and cv:GetString() or hvm.PreferenceFallback[key] or "-1"
end
local function write_option(key,value)
    value=tostring(value)
    if read_option(key)==value then return end
    local cv=options[key]
    if cv and cv.SetString then
        -- Lua-created client ConVar: direct synchronous write, so this exact
        -- mouse action changes rendering before the next Paint/typed glyph.
        cv:SetString(value)
    elseif cv and RunConsoleCommand then RunConsoleCommand(optionNames[key],value)
    else hvm.PreferenceFallback[key]=value end
end
local function read_bool(key,default)
    local value=tonumber(read_option(key))
    if value==1 then return true end
    if value==0 then return false end
    return default~=false
end
local function clamp_duration(value)
    local n=tonumber(value)
    if not n or n~=n then n=.15 end
    return math.Clamp(n,.08,.35)
end
local effective,typingEffective={},{}
local soundDefaultKeys={LocalSounds="Local",GlobalSounds="Global",AdminSounds="Admin",
    SystemSounds="System",TypingSounds="Typing",AnnouncementSounds="Announcement"}
local ordinaryKeys={"LocalSounds","GlobalSounds","AdminSounds","SystemSounds"}
function hvm.GetTypingPreferences()
    local motion=(HVM.Config.Chat or {}).TypingAnimation or {}
    local duration=tonumber(read_option("Duration"))
    if not duration or duration~=duration or duration<=0 then duration=motion.Duration end
    typingEffective.Enabled=read_bool("Enabled",motion.Enabled)
    typingEffective.Duration=clamp_duration(duration)
    typingEffective.MaxGlyphs=motion.MaxGlyphs or 4
    return typingEffective
end
local function sound_enabled(key)
    local base=HVM.Config.Chat or {}
    local defaults=base.SoundPreferences or {}
    local preset=defaults[soundDefaultKeys[key]]
    if key~="TypingSounds" and key~="AnnouncementSounds" then
        -- Previous aggregate ordinary override remains a fallback until the
        -- individual channel is chosen. No writes merely opening settings.
        local legacy=tonumber(read_option("MessageSounds"))
        if legacy==0 or legacy==1 then preset=legacy==1
        elseif preset==nil then preset=base.MessageSounds end
    end
    return read_bool(key,preset)
end
local function all_ordinary()
    for _,key in ipairs(ordinaryKeys) do if not sound_enabled(key) then return false end end
    return true
end
function hvm.GetChatPreferences()
    local typing=hvm.GetTypingPreferences()
    effective.Enabled,effective.Duration,effective.MaxGlyphs=typing.Enabled,typing.Duration,typing.MaxGlyphs
    for key in pairs(soundDefaultKeys) do effective[key]=sound_enabled(key) end
    effective.MessageSounds=effective.LocalSounds and effective.GlobalSounds and effective.AdminSounds and effective.SystemSounds
    return effective
end
local function set_duration(value)
    local duration=math.floor(clamp_duration(value)*100+.5)/100
    write_option("Duration",string.format("%.2f",duration))
    return duration
end
local function reset_preferences()
    for key in pairs(optionNames) do
        if key~="PosX" and key~="PosY" then write_option(key,"-1") end
    end
end

local function chat_dimensions(sw,sh)
    return math.max(80,math.min(570,sw-30)),math.max(86,math.min(410,sh-55))
end
local function saved_position(w,h,sw,sh)
    local mx,my=math.max(0,sw-w),math.max(0,sh-h)
    local fx,fy=tonumber(read_option("PosX")),tonumber(read_option("PosY"))
    local x=fx and fx==fx and fx>=0 and math.floor(math.Clamp(fx,0,1)*mx+.5) or 16
    local y=fy and fy==fy and fy>=0 and math.floor(math.Clamp(fy,0,1)*my+.5) or sh-h-28
    return math.Clamp(x,0,mx),math.Clamp(y,0,my)
end
local function store_position(x,y,w,h,sw,sh)
    local mx,my=math.max(0,sw-w),math.max(0,sh-h)
    -- Normalized placement stays on the same side of the screen when the
    -- player changes resolution, and never saves an out-of-bounds offset.
    if mx>0 then write_option("PosX",string.format("%.6f",math.Clamp(x/mx,0,1))) end
    if my>0 then write_option("PosY",string.format("%.6f",math.Clamp(y/my,0,1))) end
end
if previousPosition and read_option("PosX")=="-1" and read_option("PosY")=="-1" then
    local p=previousPosition
    store_position(p.x,p.y,p.w,p.h,p.sw,p.sh)
end
local ui,theme=HVM.UI,HVM.UI.Theme
if ui.RefreshSoundConfig then ui.RefreshSoundConfig() end
local limit=math.Clamp(cfg.MaxCharacters or 280,1,1000)
local historyLimit=math.Clamp(cfg.HistoryLimit or 100,1,300)
local messages,ids,rows={}, {}, {}
local publicHistory,adminHistory,announcementHistory={}, {}, {}
local history,historyAt,draft=publicHistory,1,""
local filter="all"
local tabs,commands,matches={}, {}, {}
local active,dismissed=1,false
local frame,entry,log,suggestions,suggestionList,counter,notice,contextMenu,settingsPanel
local typingMotion
hvm.GetTypingMotionStatus=function()
    if not IsValid(entry) or not typingMotion then return end
    local scroll=entry.GetScrollStartIndexes and entry:GetScrollStartIndexes() or 0
    return typingMotion.Version or "legacy",#typingMotion.Active,scroll
end
local motionWasEnabled
local open,updating=false,false
local localID,lastStaffKey=0,nil
hvm.IsOpen=false

local font={Title="HVM.UI.ChatTitle",Body="HVM.UI.ChatBody",Name="HVM.UI.ChatName",
    Meta="HVM.UI.ChatMeta",Tab="HVM.UI.ChatTab",ChannelTab="HVM.UI.ChatChannelTab",ChannelTag="HVM.UI.ChatChannelTag",
    OpenBody="HVM.UI.ChatOpenBody",OpenTime="HVM.UI.ChatOpenTime"}
-- Keep the same font families in both chat views: Russo One establishes
-- hierarchy for names/labels, Roboto Medium makes message text readable.
-- Recreate these fonts here so a live Lua refresh doesn't retain the old set.
local channelFonts=HVM.Config.UI.Fonts or {}
local themePath=HVM.LuaRoot and HVM.LuaRoot.."config/ui/theme.lua"
if (not channelFonts.ChatName or channelFonts.ChatName[3]~="Russo One"
    or not channelFonts.ChatBody or channelFonts.ChatBody[3]~="Roboto")
    and themePath and include and file and file.Exists and file.Exists(themePath,"LUA") then
    local latest=include(themePath)
    if istable(latest) and istable(latest.Fonts) then channelFonts=latest.Fonts end
end
for key,fallback in pairs({ChatChannelTab={14,400,"Russo One"},ChatChannelTag={12,400,"Russo One"},
    ChatName={16,400,"Russo One"},ChatBody={17,500,"Roboto"},ChatMeta={13,500,"Roboto"},
    ChatOpenBody={18,500,"Roboto"},ChatOpenTime={14,500,"Roboto"}}) do
    local data=channelFonts[key] or fallback
    surface.CreateFont("HVM.UI."..key,{font=data[3],size=data[1],weight=data[2],extended=true,antialias=true})
end
local hudBlue=theme.ChatGlobal or Color(139,201,250)
local blue=theme.ChatOpenGlobal or Color(159,190,218)
local channels={["local"]="ЛОКАЛЬНЫЙ",global="ГЛОБАЛЬНЫЙ",announce="ОБЪЯВЛЕНИЕ",admin="АДМИНЫ",system="СИСТЕМА"}
local hudChannelColors={["local"]=theme.ChatLocal or Color(153,219,178),global=hudBlue,
    announce=theme.ChatAnnouncement or theme.Danger,admin=theme.ChatAdmin or Color(255,103,114),system=theme.Muted}
local channelColors={["local"]=theme.ChatOpenLocal or Color(171,201,194),global=blue,
    announce=theme.ChatOpenAnnouncement or Color(220,188,140),
    admin=theme.ChatOpenAdmin or Color(224,149,154),system=theme.Muted}
local tabData={{"all","Все"},{"local","Локальный"},{"global","Глобальный"},{"announce","Объявления"},{"admin","Админы"}}
local palette={Window=theme.ChatWindow or theme.Background,Header=theme.ChatHeader or theme.Surface,
    Log=theme.ChatLog or theme.Background,Card=theme.ChatCard or theme.Surface,
    Input=theme.ChatInput or theme.Raised}
local function opacity(c,a) return Color(c.r,c.g,c.b,a) end
local function staff() return hvm.CanAdmin(LocalPlayer())==true end
local function default_channel()
    return filter=="all" and "local" or filter
end
local function history_for(channel)
    return channel=="admin" and adminHistory or channel=="announce" and announcementHistory or publicHistory
end
local function update_channel_hint()
    if not IsValid(entry) then return end
    local readOnly=filter=="announce" and not hvm.CanAnnounce(LocalPlayer())
    entry:SetPlaceholderText(readOnly and "Только чтение · нет права на объявления"
        or filter=="announce" and "Объявление всему серверу…"
        or filter=="admin" and "Сообщение только администраторам…"
        or filter=="global" and "Сообщение всему серверу…" or "Напишите тем, кто рядом…")
end
local function send_tint()
    local text=IsValid(entry) and string.Trim(entry:GetText()) or ""
    local alias=hvm.ChannelAlias(text:match("^(%S+)"))
    return channelColors[alias or default_channel()]
end
local nextSoundTime,nextAnnouncementSound=0,0
local soundChannels={["local"]="LocalSounds",global="GlobalSounds",admin="AdminSounds",system="SystemSounds"}
local function chat_sound(key,channel)
    if key=="ChatSend" or key=="ChatReceive" then
        local option=soundChannels[channel]
        if not option or not sound_enabled(option) then return end
    elseif key=="ChatAnnouncement" and not sound_enabled("AnnouncementSounds") then return
    elseif key=="ChatKey" and not sound_enabled("TypingSounds") then return end
    local sounds=HVM.Config.UI.Sounds or {}
    local path=sounds[key]
    local volume=math.Clamp(tonumber(sounds[key.."Volume"]) or 0,0,0.2)
    local notice=key=="ChatSend" or key=="ChatReceive" or key=="ChatAnnouncement"
    if not current() or (not open and not notice) or not isstring(path) or path=="" or volume==0 then return end
    if path:sub(1,4)=="hvm/" and file and file.Exists and not file.Exists("sound/"..path,"GAME") then return end
    local now=RealTime()
    if key=="ChatAnnouncement" then
        -- The queue only calls this when the previous chime has finished.
        local duration=SoundDuration and tonumber(SoundDuration(path)) or 0.42
        nextAnnouncementSound=now+math.max(0.45,(duration or 0.42)+0.03)
    elseif not notice then
        -- Only UI interactions are rate-limited. Each distinct accepted
        -- chat message gets one notification, independently of typing.
        if now<nextSoundTime then return end
        nextSoundTime=now+0.08
    end
    sound.Play(path,EyePos(),0,100,volume)
    return true
end
-- Distinct accepted messages from two moderators may arrive together.
-- Keep one chime for each unique ID, serialized to avoid stacking sounds.
local pendingAnnouncementSounds=0
local function flush_announcement_sound()
    if not current() or not sound_enabled("AnnouncementSounds") then pendingAnnouncementSounds=0 return end
    if pendingAnnouncementSounds==0 or RealTime()<nextAnnouncementSound then return end
    pendingAnnouncementSounds=pendingAnnouncementSounds-1
    if not chat_sound("ChatAnnouncement") then pendingAnnouncementSounds=0 end
end
hook.Add("Think","HVM.Chat.AnnouncementAudio",flush_announcement_sound)
local function sound_button(button,hoverOnly)
    local enter,click=button.OnCursorEntered,button.DoClick
    button.OnCursorEntered=function(self)
        if enter then enter(self) end
        chat_sound("ChatHover")
    end
    button.DoClick=function(self,...)
        if not hoverOnly then chat_sound("ChatClick") end
        if click then return click(self,...) end
    end
end
local argLabels={player="игрок",players="игроки",length="срок",amount="количество",number="число",
    reason="причина",text="текст",message="сообщение",seconds="секунды",damage="урон",rank="ранг",
    steamid="SteamID",model="модель",minutes="минуты"}
local function valid(panel) return IsValid(panel) end
local function visible(m)
    if m.channel=="admin" then return filter=="admin" and staff() end
    return m.channel=="system" or filter=="all" or m.channel==filter
end
local function focus_input()
    if open and valid(entry) then entry:RequestFocus() end
    -- On small screens the auxiliary panel may overlap the chat. Restoring
    -- input focus must not bury the separate controls under that popup.
    if open and valid(settingsPanel) and settingsPanel.MoveToFront then settingsPanel:MoveToFront() end
end
local function close_settings()
    local old=settingsPanel
    settingsPanel,hvm.SettingsPanel=nil,nil
    if valid(old) then
        local slider=old.HVMControls and old.HVMControls.duration
        if valid(slider) then
            slider:SetDragging(false)
            slider:MouseCapture(false)
            if valid(slider.Knob) then slider.Knob:MouseCapture(false) end
        end
        old:Remove()
    end
    focus_input()
end
local function copy_menu(m)
    if not open or (m.channel=="admin" and not staff()) then return end
    if valid(contextMenu) then contextMenu:Remove() end
    contextMenu=DermaMenu(false,frame)
    contextMenu:AddOption("Скопировать",function()
        if m.channel=="admin" and not staff() then return end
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
-- Message header geometry is static until its available width or font
-- revision changes. Open rows and the closed feed share this one calculation
-- while retaining separate padding/time-label style.
local function message_header(m,width,opened)
    local key=opened and "openHeader" or "closedHeader"
    local revision=ui.TextLayoutRevision or 0
    local old=m[key]
    if old and old.width==width and old.revision==revision then return old end
    local tag=channels[m.channel] or channels.system
    surface.SetFont(font.ChannelTag)
    local tagWidth=surface.GetTextSize(tag)+(opened and 12 or 14)
    local tagX
    if opened then
        surface.SetFont(font.OpenTime)
        tagX=width-surface.GetTextSize(m.time)-tagWidth-16
    end
    local nick=ui.FitText(m.nick,font.Name,math.max(10,opened and tagX-24 or width-tagWidth-26))
    old={width=width,revision=revision,tag=tag,tagWidth=tagWidth,tagX=tagX,nick=nick}
    m[key]=old
    return old
end
local function create_row(m)
    if not valid(log) or not visible(m) then return end
    local row=vgui.Create("DPanel",log:GetCanvas())
    row:Dock(TOP)
    row:DockMargin(2,1,2,4)
    row:SetMouseInputEnabled(true)
    local width=math.max(100,log:GetWide()-21)
    local _,height=ui.WrapText(m.text,font.OpenBody,width-27)
    row:SetTall(math.max(53,height+38))
    row.Paint=function(_,w,h)
        local accent=channelColors[m.channel] or theme.Muted
        local announcement=m.channel=="announce"
        draw.RoundedBox(7,0,0,w,h,opacity(palette.Card,announcement and 225 or 155))
        if announcement then draw.RoundedBox(7,0,0,w,h,opacity(accent,17)) end
        draw.RoundedBox(2,0,5,3,h-10,opacity(accent,announcement and 175 or 110))
        local tint=m.monster and (theme.ChatOpenMonsterName or Color(214,172,165))
            or (theme.ChatOpenHumanName or Color(200,218,233))
        if m.channel=="system" then tint=theme.Muted end
        local header=message_header(m,w,true)
        local tagX,tagWidth=header.tagX,header.tagWidth
        draw.RoundedBox(4,tagX,7,tagWidth,19,opacity(accent,17))
        draw.SimpleText(header.tag,font.ChannelTag,tagX+tagWidth/2,16,accent,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        draw.SimpleText(header.nick,
            font.Name,12,16,tint,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        draw.SimpleText(m.time,font.OpenTime,w-8,16,theme.Muted,TEXT_ALIGN_RIGHT,TEXT_ALIGN_CENTER)
    end
    row.OnMousePressed=function(_,key) if key==MOUSE_RIGHT then copy_menu(m) end end
    local body=vgui.Create("RichText",row)
    body:SetPos(12,30)
    body:SetSize(width-22,height+7)
    body:SetVerticalScrollbarEnabled(false)
    body:SetMouseInputEnabled(true)
    body:SetKeyboardInputEnabled(true)
    body.PerformLayout=function(self)
        self:SetFontInternal(font.OpenBody)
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
    if not current() or ids[m.id] or (m.channel=="admin" and not staff()) then return end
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
    if m.channel=="announce" then
        if sound_enabled("AnnouncementSounds") then
            pendingAnnouncementSounds=pendingAnnouncementSounds+1
            flush_announcement_sound()
        end
    elseif m.serverChat then
        chat_sound("ChatReceive","system")
    elseif m.channel=="local" or m.channel=="global" or m.channel=="admin" then
        -- Only the authoritative accepted message triggers the sound, even
        -- after the sender's chat closes or the recipient is not viewing it.
        -- Old servers without a sender suffix show text without guessing.
        local sender=tonumber(m.id:match(":u(%d+)$"))
        local ply=LocalPlayer()
        if sender and sender>=0 and IsValid(ply) then
            chat_sound(sender==ply:UserID() and "ChatSend" or "ChatReceive",m.channel)
        end
    end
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

-- The engine may deliver dedicated-console say via ChatText("chat") or
-- OnPlayerChat with a NULL speaker (see native base gamemode). Neither is
-- an ordinary chat.AddText/SAM/system log. Use the genuine server event,
-- no invented player ID, keep the same recipient notification and avoid
-- duplicating the message if both engine paths report it.
local unmatchedServerChat={}
local function server_chat(text,source)
    if not current() or not isstring(text) or not utf8.len(text) then return end
    -- Match Sandbox's native filtering for console speech when available.
    if util and util.FilterText and TEXT_FILTER_GAME_CONTENT then
        local context=TEXT_FILTER_GAME_CONTENT
        if bit and GetConVarNumber and TEXT_FILTER_CHAT and bit.band(GetConVarNumber("cl_chatfilters"),64)~=0 then
            context=TEXT_FILTER_CHAT
        end
        text=util.FilterText(text,context,nil)
    end
    text=string.Trim(text:gsub("[%c]"," "))
    if text=="" then return true end
    local now=RealTime()
    -- Consume a cross-source pair exactly once. Keep unmatched occurrences
    -- independently, so two equal messages or interleaved A/B engine events
    -- cannot silence a later actual message.
    local matched,index=false,1
    while index<=#unmatchedServerChat do
        local previous=unmatchedServerChat[index]
        if now-previous.time>=0.15 then
            table.remove(unmatchedServerChat,index)
        elseif not matched and previous.source~=source and previous.text==text then
            table.remove(unmatchedServerChat,index)
            matched=true
        else
            index=index+1
        end
    end
    if matched then return true end
    unmatchedServerChat[#unmatchedServerChat+1]={text=text,source=source,time=now}
    localID=localID+1
    -- Use the original AddText only for stock console output; our own
    -- wrapper must not reclassify this as another generic system entry.
    native(theme.Muted,"Сервер: ",theme.Text,text)
    add_message({id="server-chat:"..localID,nick="Сервер",channel="system",serverChat=true,
        text=text,time=os.date("%H:%M")})
    return true
end
hook.Add("ChatText","HVM.Chat.ServerText",function(index,_,text,kind)
    if kind=="chat" and isnumber(index) and index<=0 then return server_chat(text,"ChatText") end
end)
hook.Add("OnPlayerChat","HVM.Chat.ServerPlayerChat",function(ply,text)
    if IsValid(ply) then return end -- HVM/SAM/normal player routing unchanged
    return server_chat(text,"OnPlayerChat")
end)

local function set_typing(value)
    net.Start(hvm.TypingNet)
    net.WriteBool(value)
    net.SendToServer()
end

local function save_frame_position(target)
    if not IsValid(target) then return end
    local x,y=target:GetPos()
    if x==target.HVMInitialX and y==target.HVMInitialY then return end
    store_position(x,y,target:GetWide(),target:GetTall(),target.HVMViewportW or ScrW(),target.HVMViewportH or ScrH())
    target.HVMInitialX,target.HVMInitialY=x,y
end

local function close()
    if not open then return end
    open,hvm.IsOpen=false,false
    timer.Remove("HVM.Chat.OpenTick")
    set_typing(false)
    if valid(entry) then draft=entry:GetText();entry:KillFocus() end
    if valid(contextMenu) then contextMenu:Remove() end
    contextMenu=nil
    close_settings()
    local old=frame
    frame,entry,log,suggestions,suggestionList,counter,notice=nil,nil,nil,nil,nil,nil,nil
    typingMotion=nil
    motionWasEnabled=nil
    hvm.Frame=nil
    rows,tabs={},{}
    if valid(old) then
        save_frame_position(old)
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
    if typingMotion then typingMotion:Reset(text) end
    entry:SetText(text)
    entry:SetCaretPos(utf8.len(text) or 0)
    updating=false
    refresh_suggestions()
end
local function choose(index)
    local choice=matches[index]
    if not choice then return end
    dismissed=false
    local sigil=entry:GetText():sub(1,1)
    set_input((sigil=="/" and "/" or "!")..choice.name.." ")
    focus_input()
    local target=entry
    timer.Simple(0,function()
        if current() and open and entry==target and valid(target) then target:RequestFocus() end
    end)
end
refresh_suggestions=function()
    if not valid(entry) or not valid(suggestions) then return end
    local text=entry:GetText()
    local length=utf8.len(text) or 0
    counter:SetText(length.." / "..limit)
    local sigil,prefix,selected
    if not dismissed then
        sigil,prefix=text:match("^([!/])(%S*)$")
        if not sigil then sigil,selected=text:match("^([!/])(%S+)%s") end
    end
    local syntax
    matches={}
    for _,cmd in ipairs(commands) do
        if not cmd.onlySlash or sigil=="/" then
            if prefix and cmd.name:sub(1,#prefix)==prefix:lower() then matches[#matches+1]=cmd end
            if selected and cmd.name==selected:lower() and cmd.args~="" then syntax=cmd end
        end
    end
    active=math.Clamp(active,1,math.max(1,#matches))
    suggestionList:Clear()
    suggestions:SetVisible(#matches>0 or syntax~=nil)
    if #matches==0 and not syntax then return end

    local _,inputY=entry:GetPos()
    local innerWidth=suggestions:GetWide()-8
    local headerHeight=25
    local maxHeight=math.max(44,inputY-78)
    -- Room for the small command header, the paging footer and separated rows.
    -- The complete permitted registry remains accessible with ↑/↓ or clicks.
    local pageSize=math.max(1,math.min(5,math.floor((maxHeight-headerHeight-32)/44)))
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
        local rowHeight=cmd.args=="" and 29 or 41
        local b=vgui.Create(index and "DButton" or "DPanel",suggestionList)
        b:SetPos(0,y);b:SetSize(innerWidth,rowHeight);b:SetPaintBackground(false)
        if index then b:SetText("");b.DoClick=function() choose(index) end;sound_button(b) end
        b.Paint=function(self,w,h)
            local selected=not index or active==index
            local hovered=index and self:IsHovered()
            draw.RoundedBox(6,0,0,w,h,opacity(palette.Input,255))
            if selected or hovered then
                draw.RoundedBox(6,0,0,w,h,opacity(blue,selected and 45 or 23))
                draw.RoundedBox(2,0,5,3,h-10,opacity(blue,selected and 220 or 105))
            end
            draw.SimpleText((sigil or "!")..cmd.name,font.Name,12,cmd.args=="" and h/2 or 4,
                selected and blue or theme.Text,TEXT_ALIGN_LEFT,cmd.args=="" and TEXT_ALIGN_CENTER or TEXT_ALIGN_TOP)
            if cmd.args~="" then
                draw.SimpleText(ui.FitText(cmd.args,font.Meta,w-24),font.Meta,12,24,theme.Muted,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
            end
        end
        if cmd.args~="" then b:SetTooltip(cmd.args) end
        y=y+rowHeight+3
    end
    if paged then
        local function page_button(label,x,target)
            local b=vgui.Create("DButton",suggestionList)
            b:SetPos(x,y);b:SetSize(28,24);b:SetText("")
            b:SetPaintBackground(false)
            b.Paint=function(self,w,h)
                draw.RoundedBox(5,0,0,w,h,opacity(blue,self:IsHovered() and 48 or 24))
                draw.SimpleText(label,font.Name,w/2,h/2,blue,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
            end
            b.DoClick=function()
                active=target;refresh_suggestions();focus_input()
            end
            sound_button(b)
        end
        page_button("‹",0,math.max(1,first-pageSize))
        page_button("›",innerWidth-28,math.min(#matches,last+1))
        local pagination=vgui.Create("DLabel",suggestionList)
        pagination:SetPos(32,y);pagination:SetSize(innerWidth-64,24)
        pagination:SetContentAlignment(5);pagination:SetFont(font.Meta)
        pagination:SetTextColor(theme.Muted)
        pagination:SetText((page+1).." / "..math.ceil(#matches/pageSize).."   ·   ↑ ↓   ·   Tab")
        y=y+24
    end
    suggestions:SetTall(y+headerHeight+5)
    suggestions:SetPos(10,inputY-suggestions:GetTall()-5)
    suggestionList:SetPos(4,headerHeight)
    suggestionList:SetSize(innerWidth,y)
end

local select_filter
local function layout_tabs(allowed)
    if not valid(frame) then return end
    local count=allowed and #tabData or #tabData-1
    local gap=4
    local width=(frame:GetWide()-20-gap*(count-1))/count
    for i,data in ipairs(tabData) do
        local tab=tabs[data[1]]
        if valid(tab) then
            tab:SetVisible(i<=count)
            if i<=count then tab:SetPos(10+(i-1)*(width+gap),40);tab:SetSize(width,31) end
        end
    end
end
local function purge_admin()
    for i=#adminHistory,1,-1 do adminHistory[i]=nil end
    for i=#messages,1,-1 do
        local m=messages[i]
        if m.channel=="admin" then
            ids[m.id]=nil
            if valid(rows[m.id]) then rows[m.id]:Remove() end
            rows[m.id]=nil
            table.remove(messages,i)
        end
    end
    if valid(contextMenu) then contextMenu:Remove();contextMenu=nil end
end
local function update_staff()
    if not open or not valid(entry) then return end
    local ply=LocalPlayer()
    local admin,allowed=staff(),hvm.CanAnnounce(ply)
    local list={{name="g",args="<сообщение>"},{name="b",args="<сообщение>",onlySlash=true}}
    if admin then list[#list+1]={name="a",args="<сообщение>"} end
    if allowed then list[#list+1]={name="announce",args="<сообщение>"} end
    if IsValid(ply) and sam and sam.command and sam.command.get_commands then
        for _,cmd in ipairs(sam.command.get_commands()) do
            if not hvm.ChannelAlias("!"..cmd.name) and not hvm.ChannelAlias("/"..cmd.name)
                and (not cmd.permission or (ply.HasPermission and ply:HasPermission(cmd.permission))) then
                local args={}
                for _,arg in ipairs(cmd.args or {}) do
                    local name=tostring(arg.hint or arg.name or "")
                    name=argLabels[name] or name
                    if name~="" then args[#args+1]=arg.optional and "["..name.."]" or "<"..name..">" end
                end
                list[#list+1]={name=cmd.name,args=table.concat(args," ")}
            end
        end
    end
    table.sort(list,function(a,b) return a.name<b.name end)
    local signature={}
    for _,cmd in ipairs(list) do signature[#signature+1]=cmd.name..":"..cmd.args end
    local key=tostring(allowed).."|"..tostring(admin).."|"..table.concat(signature,"|")
    if lastStaffKey~=key then
        lastStaffKey=key
        commands=list
        layout_tabs(admin)
        if not admin then
            purge_admin()
            if filter=="admin" then select_filter("admin") end
        end
        if not allowed then
            for i=#announcementHistory,1,-1 do announcementHistory[i]=nil end
            if filter=="announce" then
                draft="";set_input("");historyAt=#history+1
            end
        end
        update_channel_hint()
        refresh_suggestions()
    end
end
select_filter=function(value)
    if value=="admin" and not staff() then
        -- Never reinterpret a private draft as local/global on rank loss.
        if filter=="admin" then draft="";set_input("") end
        value="all"
    end
    -- Do not carry a private or public announcement draft across tabs, or
    -- repurpose a draft aimed at someone else when entering a staff channel.
    if filter~=value and (filter=="admin" or filter=="announce" or value=="admin" or value=="announce") then
        draft="";set_input("")
    end
    filter=value
    history=history_for(value)
    historyAt=#history+1
    update_channel_hint()
    if valid(notice) then notice:SetText("") end
    rebuild_messages()
    focus_input()
end
local function submit(closeEmpty)
    if not current() then close() return end
    if not open or not valid(entry) then return end
    local text=string.Trim(entry:GetText())
    if text=="" then
        if closeEmpty then set_input("");close() else focus_input() end
        return
    end
    local parsed,channel,explicit=hvm.Parse(text,default_channel())
    if not parsed then focus_input() return end
    local command=not explicit and hvm.SAMCommand(parsed)
    if not command and channel=="admin" and not staff() then
        notice:SetText("Нет доступа к чату администрации.");focus_input();return
    end
    if not command and channel=="announce" and not hvm.CanAnnounce(LocalPlayer()) then
        notice:SetText("Только чтение: нет права на объявления.");focus_input();return
    end
    net.Start(hvm.SubmitNet)
    net.WriteUInt(hvm.ChannelID[default_channel()],2)
    net.WriteString(text)
    net.SendToServer()
    -- No optimistic send sound: muted, rejected, command and empty messages
    -- must not appear accepted. add_message handles the server's actual echo.
    local bucket=history_for(channel)
    bucket[#bucket+1]=text
    if #bucket>50 then table.remove(bucket,1) end
    historyAt=#history+1
    draft=""
    active,dismissed=1,false
    set_input("")
    if cfg.CloseAfterSend then close() return end
    notice:SetText("")
    focus_input()
end

-- Prefer the right of the chat; choose the left/another safe edge only
-- when the actual screen cannot fit it there. No movement of the chat itself.
local function layout_settings()
    if not valid(settingsPanel) or not valid(frame) then return end
    local x,y=frame:GetPos()
    local w,h=frame:GetWide(),frame:GetTall()
    local pw,ph=settingsPanel:GetWide(),settingsPanel:GetTall()
    local sw,sh=ScrW(),ScrH()
    local gap=8
    local px,py=x+w+gap,y
    if px+pw>sw-gap then
        if x-gap-pw>=gap then px=x-gap-pw
        elseif y-gap-ph>=gap then px=x+w-pw;py=y-gap-ph
        elseif y+h+gap+ph<=sh-gap then px=x+w-pw;py=y+h+gap
        else px=sw-pw-gap end
    end
    px=math.Clamp(px,0,math.max(0,sw-pw))
    py=math.Clamp(py,0,math.max(0,sh-ph))
    local bx,by=settingsPanel:GetPos()
    if bx~=px or by~=py then settingsPanel:SetPos(px,py) end
end

local function open_settings()
    if not open or not valid(frame) then return end
    if valid(settingsPanel) then close_settings();return end
    local panel=vgui.Create("EditablePanel")
    if not valid(panel) then return end
    panel.HVMControls={}
    settingsPanel,hvm.SettingsPanel=panel,panel
    local pw=math.min(266,math.max(210,ScrW()-16))
    panel:SetSize(pw,389)
    panel:SetMouseInputEnabled(true)
    panel:SetKeyboardInputEnabled(false)
    panel.Paint=function(_,w,h)
        draw.RoundedBox(10,0,0,w,h,opacity(theme.Border,145))
        draw.RoundedBox(9,1,1,w-2,h-2,opacity(palette.Window,250))
        draw.RoundedBox(8,2,2,w-4,33,palette.Header)
        draw.SimpleText("НАСТРОЙКИ ЧАТА",font.Title,12,17,theme.Text,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        local pref=hvm.GetTypingPreferences()
        draw.SimpleText("Длительность",font.ChannelTab,14,92,theme.Text,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        draw.SimpleText(string.format("%.2f с",pref.Duration),font.Meta,w-14,92,blue,TEXT_ALIGN_RIGHT,TEXT_ALIGN_CENTER)
        draw.SimpleText("Быстрее",font.Meta,14,133,theme.Muted,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        draw.SimpleText("Дольше",font.Meta,w-14,133,theme.Muted,TEXT_ALIGN_RIGHT,TEXT_ALIGN_CENTER)
        draw.SimpleText("ЗВУКИ",font.ChannelTag,12,154,blue,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
    end
    panel.OnRemove=function(self)
        if settingsPanel==self then settingsPanel,hvm.SettingsPanel=nil,nil;focus_input() end
    end
    local function button(id,text,x,y,w,h,action)
        local b=vgui.Create("DButton",panel)
        b.HVMChatSetting=id
        b:SetPos(x,y);b:SetSize(w,h);b:SetText("")
        b:SetTooltip(text)
        b:SetKeyboardInputEnabled(false)
        b.Paint=function(self,bw,bh)
            draw.RoundedBox(5,0,0,bw,bh,opacity(palette.Card,self:IsHovered() and 240 or 160))
            draw.SimpleText(text,font.ChannelTab,bw/2,bh/2,theme.Text,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        end
        b.DoClick=function()
            action()
            focus_input()
        end
        sound_button(b)
        panel.HVMControls[id]=b
        return b
    end
    local dismiss=button("close","×",pw-29,4,25,25,close_settings)
    dismiss:SetTooltip("Закрыть настройки")

    local slider,sync_slider
    local function reset_motion()
        motionWasEnabled=hvm.GetTypingPreferences().Enabled
        if typingMotion and valid(entry) then typingMotion:Cancel();typingMotion:Reset(entry:GetText()) end
    end
    local green,gray,dark=Color(110,215,149),Color(100,111,125),Color(14,32,24)
    local function on_state(key)
        if key=="Enabled" then return hvm.GetTypingPreferences().Enabled end
        return sound_enabled(key)
    end
    local function toggle(id,label,y,key,tooltip,rowH)
        local b=button(id,label,10,y,pw-20,rowH or 28,function()
            local enabled=not on_state(key)
            write_option(key,enabled and "1" or "0")
            if key=="Enabled" then reset_motion() end
            if key=="AnnouncementSounds" and not enabled then pendingAnnouncementSounds=0 end
        end)
        b:SetTooltip(tooltip)
        b.Paint=function(self,w,h)
            local on=on_state(key)
            local fill=on and green or gray
            draw.RoundedBox(6,0,0,w,h,opacity(palette.Card,self:IsHovered() and 235 or 160))
            draw.SimpleText(label,font.ChannelTab,10,h/2,theme.Text,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
            -- Opaque green/gray pills with a contrasting, explicit state.
            draw.RoundedBox(5,w-56,4,48,h-8,fill)
            draw.SimpleText(on and "ВКЛ" or "ВЫКЛ",font.Meta,w-32,h/2,
                on and dark or theme.Text,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        end
    end
    toggle("animation","Анимация ввода",42,"Enabled","Рост новых букв и цифр при наборе (Alt+A)",34)

    slider=vgui.Create("DSlider",panel)
    slider.HVMChatSetting="duration"
    panel.HVMControls.duration=slider
    slider:SetPos(42,104);slider:SetSize(pw-84,22)
    slider:SetLockY(.5);slider:SetTrapInside(true)
    slider:SetTooltip("Длительность анимации: 0.08–0.35 секунды")
    slider:SetKeyboardInputEnabled(false)
    slider.Paint=function(self,w,h)
        draw.RoundedBox(3,3,h/2-2,w-6,4,opacity(theme.Muted,58))
        local fraction=(hvm.GetTypingPreferences().Duration-.08)/.27
        draw.RoundedBox(3,3,h/2-2,math.max(2,(w-6)*fraction),4,blue)
    end
    slider.TranslateValues=function(_,x,y)
        local duration=set_duration(.08+math.Clamp(x,0,1)*.27)
        return (duration-.08)/.27,.5
    end
    sync_slider=function()
        if not valid(slider) then return end
        local fraction=(hvm.GetTypingPreferences().Duration-.08)/.27
        if not slider.GetSlideX or math.abs((slider:GetSlideX() or 0)-fraction)>.0001 then slider:SetSlideX(fraction) end
    end
    local function slider_sound(control)
        local entered,pressed,released=control.OnCursorEntered,control.OnMousePressed,control.OnMouseReleased
        control.OnCursorEntered=function(self)
            if entered then entered(self) end
            chat_sound("ChatHover")
        end
        control.OnMousePressed=function(self,key)
            if key~=MOUSE_LEFT then return end
            chat_sound("ChatClick")
            if pressed then return pressed(self,key) end
        end
        control.OnMouseReleased=function(self,key)
            if released then released(self,key) end
            focus_input()
        end
    end
    slider_sound(slider)
    if valid(slider.Knob) then
        slider.Knob:SetSize(13,16);slider.Knob:SetKeyboardInputEnabled(false)
        slider.Knob.Paint=function(self,w,h)
            draw.RoundedBox(4,0,0,w,h,self:IsHovered() and theme.Text or blue)
        end
        slider_sound(slider.Knob)
    end
    local function adjust(delta)
        set_duration(hvm.GetTypingPreferences().Duration+delta)
        sync_slider()
    end
    slider.OnMouseWheeled=function(_,delta)
        if delta~=0 then adjust(delta>0 and -.01 or .01) end
        return true
    end
    button("faster","−",10,104,27,22,function() adjust(-.01) end):SetTooltip("Быстрее на 0.01 с (Alt+←)")
    button("slower","+",pw-37,104,27,22,function() adjust(.01) end):SetTooltip("Медленнее на 0.01 с (Alt+→)")
    sync_slider()
    local all=button("messages","Все",pw-69,144,59,20,function()
        local value=not all_ordinary() and "1" or "0"
        for _,key in ipairs(ordinaryKeys) do write_option(key,value) end
    end)
    all:SetTooltip("Включить/выключить все обычные сообщения (Alt+M), не затрагивая набор и объявления")
    all.Paint=function(self,w,h)
        local on=all_ordinary()
        draw.RoundedBox(5,0,0,w,h,on and opacity(green,200) or opacity(gray,235))
        draw.SimpleText("Все",font.Meta,w/2,h/2,on and dark or theme.Text,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
    toggle("local","Локальный чат",170,"LocalSounds","Звуки отправки и получения локальных сообщений")
    toggle("global","Глобальный чат",200,"GlobalSounds","Звуки отправки и получения глобальных сообщений")
    toggle("admin","Чат администрации",230,"AdminSounds","Звуки разрешённых сообщений администраторов")
    toggle("system","Системный чат",260,"SystemSounds","Звук настоящих сообщений с серверной консоли; служебные логи остаются без звука")
    toggle("typing","Набор текста",290,"TypingSounds","Звуки клавиш набора и навигации по подсказкам")
    toggle("announcements","Объявления",320,"AnnouncementSounds","Отдельный сигнал объявления, без обычного звука отправки")
    button("reset","Сбросить настройки",10,356,pw-20,27,function()
        reset_preferences()
        if not sound_enabled("AnnouncementSounds") then pendingAnnouncementSounds=0 end
        reset_motion()
        sync_slider()
    end):SetTooltip("Вернуть текущие настройки сервера, не старые значения (Alt+R)")
    panel.Think=function()
        if not open or not valid(frame) then close_settings();return end
        layout_settings()
        -- Native track drag and knob depression both count as editing.
        local editing=(slider.IsEditing and slider:IsEditing()) or (slider.GetDragging and slider:GetDragging())
        if not editing then sync_slider() end
    end
    layout_settings()
    panel:MakePopup()
    panel:SetKeyboardInputEnabled(false)
    panel:SetMouseInputEnabled(true)
    focus_input()
end

-- One solid symmetric cog, hole made of absent geometry rather than a
-- translucent overdraw. Vertices are cached for the fixed 25px button.
local gearQuads={}
do
    local outer,inner={},{}
    local offsets={-.5,-.21,.21,.5}
    local radii={6.8,8.8,8.8,6.8}
    for i=0,7 do
        for j=1,4 do
            local angle=-math.pi/2+(i+offsets[j])*math.pi/4
            local c,s=math.cos(angle),math.sin(angle)
            outer[#outer+1]={x=12.5+c*radii[j],y=12.5+s*radii[j]}
            inner[#inner+1]={x=12.5+c*3.1,y=12.5+s*3.1}
        end
    end
    for i=1,#outer do
        local nextIndex=i%#outer+1
        local a,b=outer[i],outer[nextIndex]
        if math.abs(a.x-b.x)+math.abs(a.y-b.y)>.001 then
            gearQuads[#gearQuads+1]={a,b,inner[nextIndex],inner[i]}
        end
    end
end
local function gear_icon(w,h,tint)
    if not surface.DrawPoly or not draw.NoTexture then
        draw.SimpleText("⚙",font.Name,w/2,h/2,tint,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        return
    end
    draw.NoTexture()
    surface.SetDrawColor(tint)
    for _,quad in ipairs(gearQuads) do surface.DrawPoly(quad) end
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
    local sw,sh=ScrW(),ScrH()
    local w,h=chat_dimensions(sw,sh)
    frame:SetSize(w,h)
    local x,y=saved_position(w,h,sw,sh)
    frame:SetPos(x,y)
    frame.HVMInitialX,frame.HVMInitialY=x,y
    frame.HVMViewportW,frame.HVMViewportH=sw,sh
    local released=frame.OnMouseReleased
    frame.OnMouseReleased=function(self,key)
        if released then released(self,key) end
        save_frame_position(self)
    end
    if valid(frame.lblTitle) then frame.lblTitle:SetMouseInputEnabled(false) end
    -- Crucial: keep DFrame's native Think/OnMousePressed; it implements drag.
    frame.Paint=function(_,width,height)
        draw.RoundedBox(10,0,0,width,height,opacity(theme.Border,125))
        draw.RoundedBox(9,1,1,width-2,height-2,palette.Window)
        draw.RoundedBox(8,2,2,width-4,33,palette.Header)
        -- Small game-HUD badge rather than a web-style title bar.
        draw.RoundedBox(6,10,6,25,23,opacity(blue,34))
        draw.RoundedBox(3,14,10,17,12,blue)
        draw.RoundedBox(1,16,20,4,5,blue)
        for i=0,2 do draw.RoundedBox(1,17+i*4,15,2,2,palette.Header) end
        draw.SimpleText("ЧАТ",font.Title,43,17,theme.Text,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        draw.RoundedBox(2,width/2-16,8,32,3,opacity(theme.Muted,125))
        local ply=LocalPlayer()
        local quality,tint=0,theme.Muted
        if IsValid(ply) then
            local ping=ply:Ping()
            if ui.PingQuality then quality,tint=ui.PingQuality(ping)
            elseif ping<=(tonumber(theme.PingGoodMax) or 80) then
                quality,tint=3,theme.PingGood or Color(145,224,190)
            elseif ping<=(tonumber(theme.PingMediumMax) or 150) then
                quality,tint=2,theme.PingMedium or Color(255,201,125)
            else quality,tint=1,theme.PingPoor or Color(255,103,114) end
        end
        for i=0,2 do
            draw.RoundedBox(1,width-92+i*7,20-i*4,4,3+i*4,
                i<quality and tint or opacity(theme.Muted,42))
        end
    end
    frame.OnClose=close
    frame.OnRemove=function(self)
        if frame==self then
            save_frame_position(self)
            -- External removal has already begun; don't recursively remove it.
            frame=nil
            close()
        end
    end
    frame.OnKeyCodePressed=function(_,key)
        if key==KEY_ESCAPE then
            if valid(settingsPanel) then close_settings() else close() end
        elseif (key==KEY_ENTER or key==KEY_PAD_ENTER) and valid(entry) and string.Trim(entry:GetText())=="" then
            submit(true)
        end
    end
    local x=vgui.Create("DButton",frame)
    x:SetPos(w-30,4);x:SetSize(25,25);x:SetText("")
    x.Paint=function(self,width,height)
        local red=channelColors.admin
        draw.RoundedBox(5,0,0,width,height,opacity(red,self:IsHovered() and 78 or 35))
        draw.SimpleText("×",font.Name,width/2,height/2,red,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
    x.DoClick=close
    sound_button(x)
    local gear=vgui.Create("DButton",frame)
    gear.HVMChatSetting="gear"
    gear:SetPos(w-59,4);gear:SetSize(25,25);gear:SetText("")
    gear:SetTooltip("Настройки чата (F2)")
    gear:SetKeyboardInputEnabled(false)
    gear.Paint=function(self,width,height)
        local active=valid(settingsPanel)
        draw.RoundedBox(5,0,0,width,height,opacity(blue,active and 80 or (self:IsHovered() and 45 or 22)))
        gear_icon(width,height,active and theme.Text or blue)
    end
    gear.DoClick=open_settings
    sound_button(gear)
    for _,data in ipairs(tabData) do
        local id,label=data[1],data[2]
        local tab=vgui.Create("DButton",frame)
        tab:SetText("")
        tab.Paint=function(self,width,height)
            local accent=channelColors[id] or blue
            local selected=filter==id
            draw.RoundedBox(6,0,0,width,height,selected and opacity(accent,38)
                or opacity(palette.Card,self:IsHovered() and 200 or 120))
            if id=="admin" and not selected then
                draw.RoundedBox(6,0,0,width,height,opacity(accent,self:IsHovered() and 30 or 14))
            end
            draw.SimpleText(ui.FitText(label,font.ChannelTab,width-10),font.ChannelTab,width/2,height/2,
                (selected or id=="admin") and accent or theme.Muted,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
            if selected then draw.RoundedBox(2,8,height-3,width-16,2,accent) end
        end
        tab.DoClick=function() select_filter(id) end
        sound_button(tab)
        tab.HVMChatChannel=id
        tabs[id]=tab
    end
    layout_tabs(staff())
    log=vgui.Create("DScrollPanel",frame)
    log:SetPos(10,78);log:SetSize(w-20,math.max(60,h-164))
    log.Paint=function(_,width,height) draw.RoundedBox(7,0,0,width,height,palette.Log) end
    local bar=log:GetVBar()
    if valid(bar) then bar:SetWide(5);bar:SetHideButtons(true) end
    local inputY=h-78
    entry=vgui.Create("DTextEntry",frame)
    entry:SetPos(10,inputY);entry:SetSize(w-110,34)
    entry:SetFont(font.OpenBody);entry:SetTextColor(theme.Text)
    entry:SetPlaceholderColor(theme.Muted);entry:SetPlaceholderText("Напишите тем, кто рядом…")
    entry:SetDrawBackground(false)
    entry:SetTabbingDisabled(true)
    typingMotion=hvm.CreateTypingMotion and hvm.CreateTypingMotion(font.OpenBody) or nil
    motionWasEnabled=hvm.GetTypingPreferences().Enabled
    entry.Paint=function(self,width,height)
        -- The helper can refresh independently while this native entry is
        -- open. Adopt the new renderer without changing its text or caret.
        if hvm.CreateTypingMotion and (not typingMotion or typingMotion.Version~=hvm.TypingMotionVersion) then
            typingMotion=hvm.CreateTypingMotion(font.OpenBody)
            typingMotion:Reset(self:GetText())
        end
        local border=self:HasFocus() and (theme.ChatInputFocus or Color(145,174,201,235))
            or (theme.ChatInputBorder or Color(81,103,127,185))
        draw.RoundedBox(7,0,0,width,height,border)
        draw.RoundedBox(6,1,1,width-2,height-2,palette.Input)
        local selection=theme.ChatInputSelection or Color(111,145,179)
        local enabled=hvm.GetTypingPreferences().Enabled
        if typingMotion and motionWasEnabled~=enabled then
            typingMotion:Reset(self:GetText())
        end
        motionWasEnabled=enabled
        if not enabled or not typingMotion or not typingMotion:Paint(self,width,height,theme.Text,selection,theme.Text) then
            self:DrawTextEntryText(theme.Text,selection,theme.Text)
        end
        if self:GetText()=="" and not self:HasFocus() then
            draw.SimpleText(self:GetPlaceholderText(),font.OpenBody,7,height/2,theme.Muted,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        end
    end
    local send=ui.Button(frame,"Отправить",function() submit(false) end,true)
    send:SetPos(w-94,inputY);send:SetSize(84,34)
    sound_button(send,true)
    send.Paint=function(self,width,height)
        local accent=send_tint()
        draw.RoundedBox(7,0,0,width,height,opacity(accent,self:IsHovered() and 245 or 210))
        draw.SimpleText("Отправить",font.Tab,width/2,height/2,palette.Window,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
    counter=vgui.Create("DLabel",frame)
    counter:SetPos(w-90,h-41);counter:SetSize(80,17);counter:SetFont(font.Meta)
    counter:SetTextColor(theme.Muted);counter:SetContentAlignment(6)
    notice=vgui.Create("DLabel",frame)
    notice:SetPos(12,h-23);notice:SetSize(math.max(40,w-24),18);notice:SetFont(font.Meta)
    notice:SetTextColor(blue);notice:SetText("")
    local hint=vgui.Create("DLabel",frame)
    hint:SetPos(12,h-41);hint:SetSize(w*0.43,17);hint:SetFont(font.Meta)
    hint:SetTextColor(theme.Muted);hint:SetText("! / команды · ↑ ↓ история")
    suggestions=vgui.Create("DPanel",frame)
    suggestions:SetWide(w-20);suggestions:SetZPos(150);suggestions:SetVisible(false)
    suggestions:SetPaintBackground(false)
    suggestions.Paint=function(_,width,height)
        draw.RoundedBox(8,0,0,width,height,opacity(blue,105))
        draw.RoundedBox(7,1,1,width-2,height-2,opacity(palette.Header,255))
        draw.SimpleText("КОМАНДЫ",font.Meta,12,12,blue,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        if #matches>0 then
            draw.SimpleText("↑ ↓ · TAB",font.Meta,width-12,12,theme.Muted,TEXT_ALIGN_RIGHT,TEXT_ALIGN_CENTER)
        end
    end
    suggestionList=vgui.Create("DPanel",suggestions)
    -- DPanel's default Derma skin paints a light background over the
    -- parent; the list is a transparent layout container only.
    suggestionList:SetPaintBackground(false)
    suggestionList.Paint=function() end
    suggestionList:SetPos(4,25)
    entry.OnChange=function(self)
        if updating then return end
        chat_sound("ChatKey")
        local text=self:GetText()
        local length=utf8.len(text) or 0
        if length>limit then set_input(utf8.sub(text,1,limit));text=self:GetText() end
        -- Explicitly bypass the renderer when local animation is disabled;
        -- never leave a stale active record from the previously enabled mode.
        local enabled=hvm.GetTypingPreferences().Enabled
        if typingMotion then
            if enabled and motionWasEnabled~=false then typingMotion:Changed(self,text)
            else typingMotion:Reset(text) end
        end
        motionWasEnabled=enabled
        draft=text
        historyAt=#history+1
        active,dismissed=1,false
        refresh_suggestions()
    end
    local nativeMouse=entry.OnMousePressed
    entry.OnMousePressed=function(self,key)
        if typingMotion then typingMotion:Cancel() end
        if nativeMouse then return nativeMouse(self,key) end
    end
    local nativeTyped=entry.OnKeyCodeTyped
    entry.OnKeyCodeTyped=function(self,key)
        -- Keep the actual chat field focused. These explicit shortcuts make
        -- the auxiliary settings usable without dragging focus through it.
        if KEY_F2 and key==KEY_F2 then
            chat_sound("ChatClick");open_settings();return true
        end
        if valid(settingsPanel) then
            if key==KEY_ESCAPE then close_settings();return true end
            local alt=input and input.IsKeyDown and
                ((KEY_LALT and input.IsKeyDown(KEY_LALT)) or (KEY_RALT and input.IsKeyDown(KEY_RALT)))
            if alt then
                local id=key==KEY_A and "animation" or key==KEY_M and "messages"
                    or key==KEY_LEFT and "faster" or key==KEY_RIGHT and "slower"
                    or key==KEY_R and "reset"
                local control=id and settingsPanel.HVMControls[id]
                if valid(control) then control:DoClick();return true end
            end
        end
        if typingMotion and (key==KEY_LEFT or key==KEY_RIGHT or key==KEY_HOME or key==KEY_END
            or key==KEY_BACKSPACE or key==KEY_DELETE) then typingMotion:Cancel() end
        if key==KEY_ENTER or key==KEY_PAD_ENTER then submit(true);return true end
        if key==KEY_ESCAPE then
            if valid(suggestions) and suggestions:IsVisible() then dismissed=true;refresh_suggestions()
            else close() end
            return true
        end
        if key==KEY_TAB then
            chat_sound("ChatClick")
            if #matches>0 then choose(active) else focus_input() end
            return true
        end
        if #matches>0 and (key==KEY_UP or key==KEY_DOWN) then
            chat_sound("ChatKey")
            active=(active-1+(key==KEY_UP and -1 or 1))%#matches+1
            refresh_suggestions();return true
        elseif key==KEY_UP or key==KEY_DOWN then
            chat_sound("ChatKey")
            if historyAt==#history+1 then draft=self:GetText() end
            historyAt=math.Clamp(historyAt+(key==KEY_UP and -1 or 1),1,#history+1)
            dismissed=false;active=1
            set_input(historyAt==#history+1 and draft or history[historyAt] or "")
            return true
        end
        if nativeTyped then return nativeTyped(self,key) end
    end
    entry.OnEnter=function() submit(true) end
    lastStaffKey=nil
    set_input(draft)
    select_filter(filter)
end

local function show(global)
    if not current() then return end
    if HVM.TeamPicker and HVM.TeamPicker.IsOpen then return end
    if open and valid(frame) then focus_input() return end
    open,hvm.IsOpen=true,true
    if global then
        if filter=="admin" or filter=="announce" then draft="" end
        filter="global"
    end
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
    if open then
        if valid(settingsPanel) then close_settings() else close() end
        return false
    end
end)
hook.Add("OnScreenSizeChanged","HVM.Chat.Resize",function()
    if open then
        local wasSettings=valid(settingsPanel)
        local caret=valid(entry) and entry:GetCaretPos()
        close()
        timer.Simple(0,function()
            show(false)
            if open and valid(entry) and type(caret)=="number" then
                entry:SetCaretPos(math.Clamp(caret,0,utf8.len(entry:GetText()) or 0))
            end
            if wasSettings and open then open_settings() end
        end)
    end
end)
hook.Add("HUDShouldDraw","HVM.Chat.HideStock",function(name)
    if current() and name=="CHudChat" then return false end
end)
hook.Add("HUDPaint","HVM.Chat.ClosedHUD",function()
    if HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive() then return end
    if not current() or open or not GetConVar("cl_drawhud"):GetBool() or (HVM.TeamPicker and HVM.TeamPicker.IsOpen) then return end
    local sw,sh=ScrW(),ScrH()
    local chatW,chatH=chat_dimensions(sw,sh)
    local chatX,chatY=saved_position(chatW,chatH,sw,sh)
    local width=math.min(440,math.max(140,math.floor(sw*.34)),math.max(1,chatW-4),math.max(1,sw-8))
    -- Align the compact feed to the saved window's lower input edge. At the
    -- default position this is the same old (18, screen height - 95) anchor.
    local x=math.Clamp(chatX+2,4,math.max(4,sw-width-4))
    local y=math.Clamp(chatY+chatH-67,22,math.max(22,sh-8))
    local top=math.max(22,y-math.floor(sh*.44))
    local now=RealTime()
    local shown,admin=0,staff()
    for i=#messages,1,-1 do
        local m=messages[i]
        local age=now-m.arrived
        if age>=9 or shown>=6 then break end
        if m.channel~="admin" or admin then
        local alpha=math.floor(255*math.Clamp(9-age,0,1))
        local function faded(c,opacity) return Color(c.r,c.g,c.b,math.floor(alpha*(opacity or 1))) end
        local revision=ui.TextLayoutRevision or 0
        if m.hudWidth~=width or m.hudRevision~=revision then
            m.hudWidth,m.hudRevision=width,revision
            m.hudWrapped,m.hudHeight=ui.WrapText(m.text,font.Body,width-22)
        end
        local wrapped,height=m.hudWrapped,m.hudHeight+34
        local available=y-top
        if height>available then
            -- A very long newest card at the screen's upper edge must not
            -- extend off screen. Older cards are simply omitted as before;
            -- shorten only the newest visible preview to complete lines.
            if shown>0 or available<=34 then break end
            local budget=available-34
            if m.hudBoundedWidth~=width or m.hudBoundedBudget~=budget or m.hudBoundedRevision~=revision then
                m.hudBoundedWidth,m.hudBoundedBudget,m.hudBoundedRevision=width,budget,revision
                m.hudBounded=ui.BoundedText(m.text,font.Body,width-22,budget)
                surface.SetFont(font.Body)
                local _,lineH=surface.GetTextSize("Аg")
                local _,breaks=m.hudBounded:gsub("\n","")
                m.hudBoundedHeight=(breaks+1)*math.max(1,lineH)
            end
            if m.hudBounded=="" then break end
            wrapped,height=m.hudBounded,m.hudBoundedHeight+34
            if height>available then break end
        end
        y=y-height
        local tint=hudChannelColors[m.channel] or theme.Muted
        local header=message_header(m,width,false)
        local label,tagWidth=header.tag,header.tagWidth
        local nickTint=m.channel=="system" and theme.Muted or m.monster and theme.Danger or hudBlue
        draw.RoundedBox(7,x,y,width,height,faded(palette.Window,0.88))
        draw.RoundedBox(2,x,y+5,3,height-10,faded(tint,0.88))
        draw.RoundedBox(4,x+7,y+6,tagWidth,19,faded(tint,0.22))
        draw.SimpleText(label,font.ChannelTag,x+7+tagWidth/2,y+15,faded(tint),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        draw.SimpleText(header.nick,
            font.Name,x+14+tagWidth,y+15,faded(nickTint),TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        draw.DrawText(wrapped,font.Body,x+10,y+28,faded(theme.Text),TEXT_ALIGN_LEFT)
        y=y-5
        shown=shown+1
        end
    end
end)
hook.Add("ShutDown","HVM.Chat.Close",close)
