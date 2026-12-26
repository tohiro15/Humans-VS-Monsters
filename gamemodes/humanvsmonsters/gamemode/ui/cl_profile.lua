-- F4 self-only profile snapshot. Local browser consumes validated cached data;
-- no SQL, external URLs, arbitrary JS eval or arbitrary clipboard access.
if not CLIENT then return end
HVM.Profile=HVM.Profile or {}
local profile=HVM.Profile
if IsValid(profile.Frame) then profile.Frame:Remove() end
profile.Frame,profile.Browser,profile.Opened,profile.Pending=nil,nil,false,false
local documentCache
local nextToggle,nextRequest=0,0
local cached,encodedSnapshot
local requestName,snapshotName="HVM.Profile.RequestV1","HVM.Profile.SnapshotV1"
local xpBaseline,xpNotice
-- A browser can be created after the player has already earned XP. Retain the
-- first known / last presented baseline independently of its document lifecycle.
local visualSeed,visualSeedReset
local function play(key)
    if HVM.UI and HVM.UI.PlaySound then HVM.UI.PlaySound(key) end
end
local function xp_motion_reduced()
    local cfg=HVM.Config or {}
    local hud=(cfg.Rounds or {}).HUD or {}
    return (cfg.UI or {}).ReducedMotion==true or hud.ReducedMotion==true or hud.ReduceMotion==true
end
local function formatted_xp(value)
    return string.format("%.0f",value):reverse():gsub("(%d%d%d)","%1 "):reverse():gsub("^ ","")
end
local function observe_xp(snapshot)
    local p=snapshot.profile
    local id=p.steamID64
    if not snapshot.ready or type(p.xp)~="number" or type(id)~="string" or #id~=17 then
        xpBaseline,xpNotice=nil,nil
        return
    end
    local previous=xpBaseline
    xpBaseline={ID=id,XP=p.xp,Level=p.level,MaxLevel=p.maxLevel}
    if not previous or previous.ID~=id then xpNotice=nil;return end
    if p.xp<previous.XP then xpNotice=nil;return end
    if p.level~=nil and previous.Level~=nil and p.level<previous.Level and xpNotice then
        xpNotice.From,xpNotice.To,xpNotice.LevelText=nil,nil,nil
    end
    if p.xp==previous.XP then return end
    local now=RealTime()
    local delta=p.xp-previous.XP
    local notice=xpNotice
    if not notice or notice.ID~=id or now-(notice.At or now)>90 or notice.Ends and now>=notice.Ends then
        notice={ID=id,Gain=0,At=now}
        xpNotice=notice
    end
    notice.Gain=math.min(9007199254740991,notice.Gain+delta)
    notice.GainText="+"..formatted_xp(notice.Gain).." XP"
    notice.At=now
    if previous.Level~=nil and p.level~=nil and p.maxLevel==previous.MaxLevel and p.level>previous.Level then
        notice.From=notice.From or previous.Level
        notice.To=p.level
        notice.LevelText="Уровень "..notice.From.." → "..notice.To
        notice.Flash=now
    end
    if notice.Start then notice.Ends=math.min(notice.Start+8,now+4.5) end
end
local function uint(v)
    if type(v)~="number" or v~=v or v<0 or v>4294967295 or v%1~=0 then return end
    return v
end
local function xp_uint(v)
    if type(v)~="number" or v~=v or v<0 or v>9007199254740991 or v%1~=0 then return end
    return v
end
local function bounded_text(v,max)
    if type(v)~="string" or #v>max or v:find("[%z\1-\31\127]") then return end
    return v
end
local function numeric_group(raw,fields,ready)
    if type(raw)~="table" then if ready then return end;raw={} end
    local out={}
    for _,field in ipairs(fields) do
        local n=uint(raw[field]);if ready and n==nil then return end
        out[field]=n
    end
    return out
end
local resultFields={"won","lost","drawn"}
local commonFields={"starts","won","lost","drawn","kills","deaths","damage","points","bestPoints"}
local humanFields={"propsBuilt","repairs","revives","healed","survived"}
local function merge(dst,src) for key,value in pairs(src) do dst[key]=value end end
local function clean_snapshot(raw)
    if type(raw)~="table" or raw.v~=1 or uint(raw.revision)==nil or type(raw.ready)~="boolean" or type(raw.profile)~="table" then return end
    local p=raw.profile;local identity={}
    for _,key in ipairs({"nickname","rank","team","className","steamID","steamID64"}) do identity[key]=bounded_text(p[key],key=="steamID64" and 20 or key=="steamID" and 32 or 128) or "" end
    if identity.steamID64~="" and not identity.steamID64:match("^%d+$") then return end
    local ply=LocalPlayer()
    if IsValid(ply) and ply.SteamID64 and identity.steamID64~="" and ply:SteamID64()~=identity.steamID64 then return end
    identity.playSeconds=uint(p.playSeconds);identity.xp=xp_uint(p.xp)
    if raw.ready and identity.playSeconds==nil or p.xp~=nil and identity.xp==nil then return end
    -- Older servers sent cumulative XP with a hard-coded level 0. Keep XP,
    -- but only display a level when the complete progression tuple is valid.
    if p.maxLevel~=nil or p.levelXP~=nil or p.nextLevelXP~=nil then
        local level,maxLevel,levelXP,nextLevelXP=uint(p.level),uint(p.maxLevel),xp_uint(p.levelXP),xp_uint(p.nextLevelXP)
        if identity.xp==nil or level==nil or maxLevel==nil or maxLevel<1 or maxLevel>100 or level>maxLevel
            or levelXP==nil or nextLevelXP==nil or levelXP>identity.xp
            or level==maxLevel and (levelXP~=0 or nextLevelXP~=0)
            or level<maxLevel and (nextLevelXP==0 or levelXP>=nextLevelXP) then return end
        identity.level,identity.maxLevel,identity.levelXP,identity.nextLevelXP=level,maxLevel,levelXP,nextLevelXP
    end
    local o=numeric_group(raw.overall,{"kills","deaths","damage","points","bestPoints"},raw.ready)
    local h=numeric_group(raw.human,commonFields,raw.ready);local m=numeric_group(raw.monster,commonFields,raw.ready)
    if not o or not h or not m then return end
    local hr=numeric_group(raw.human,humanFields,raw.ready);local mr=numeric_group(raw.monster,{"propsDestroyed"},raw.ready)
    local rawOverall=type(raw.overall)=="table" and raw.overall or {}
    local rounds=numeric_group(rawOverall.rounds,resultFields,raw.ready);local matches=numeric_group(rawOverall.matches,resultFields,raw.ready)
    if not hr or not mr or not rounds or not matches then return end
    merge(h,hr);merge(m,mr);o.rounds=rounds;o.matches=matches
    local c=type(raw.chance)=="table" and raw.chance or {};local chance={state="unavailable",waitRounds=uint(c.waitRounds) or 0}
    if raw.ready and c.state=="assigned" then chance.state="assigned"
    elseif raw.ready and c.state=="estimate" and type(c.percent)=="number" and c.percent==c.percent and c.percent>=0 and c.percent<=100 then chance.state="estimate";chance.percent=c.percent end
    return {v=1,revision=raw.revision,ready=raw.ready,profile=identity,chance=chance,overall=o,human=h,monster=m}
end
local function send_data()
    local frame,browser=profile.Frame,profile.Browser
    if not profile.Opened or not IsValid(frame) or not IsValid(browser) or not cached or not encodedSnapshot or frame.HVMDataRevision==cached.revision then return end
    if visualSeed and (frame.HVMDataRevision<0 or visualSeedReset) then
        browser:QueueJavascript("if (typeof window.HVMProfilePrimeXP === 'function') window.HVMProfilePrimeXP('"..visualSeed.."');")
    end
    frame.HVMDataRevision=cached.revision
    browser:QueueJavascript("if (typeof window.HVMProfileSetData === 'function') window.HVMProfileSetData('"..encodedSnapshot.."');")
    visualSeed=cached.ready and type(cached.profile.xp)=="number" and encodedSnapshot or nil
    visualSeedReset=false
end
local function request_data()
    if RealTime()<nextRequest or not net then return end
    nextRequest=RealTime()+2
    net.Start(requestName);net.SendToServer()
end
if net and net.Receive then net.Receive(snapshotName,function()
    local size=net.ReadUInt(16)
    if size<1 or size>8192 then return end
    local bytes=net.ReadData(size)
    if type(bytes)~="string" or #bytes~=size then return end
    local ok,raw=pcall(util.JSONToTable,bytes,false,true)
    if not ok then return end
    local snapshot=clean_snapshot(raw)
    if not snapshot or cached and snapshot.revision<=cached.revision then return end
    local compact=util.TableToJSON(snapshot,false)
    if type(compact)~="string" or #compact>8192 then return end
    local encoded=util.Base64Encode(compact,true)
    if type(encoded)~="string" or #encoded>12000 or encoded:find("[^A-Za-z0-9+/=]") then return end
    local old=cached and cached.profile
    local current=snapshot.profile
    local known=snapshot.ready and type(current.xp)=="number"
    -- Hidden corrections/identity changes must not turn a later baseline into
    -- a fictitious gain; prime the corrected baseline before a future opening.
    if not known then visualSeed=nil;visualSeedReset=true
    elseif not old or not cached.ready or type(old.xp)~="number" or old.steamID64~=current.steamID64
        or current.xp<old.xp or current.level~=nil and old.level~=nil and current.level<old.level then
        visualSeed=encoded;visualSeedReset=true
    elseif not visualSeed then visualSeed=encoded end
    cached,encodedSnapshot=snapshot,encoded
    -- Only a validated, newer, self-only server snapshot can create a toast.
    -- Opening F4 merely reuses cached data, and first/unknown baselines are silent.
    observe_xp(snapshot)
    send_data()
end) end

local function warning(message)
    if HVM.Log and HVM.Log.Warn then HVM.Log.Warn("[F4] "..message) end
end
local function visible(panel)
    return IsValid(panel) and (not panel.IsVisible or panel:IsVisible())
end
local function blocked(checkFocus,allowChat)
    if HVM.TeamPicker and HVM.TeamPicker.IsOpen or not allowChat and HVM.Chat and HVM.Chat.IsOpen
        or HVM.Scoreboard and visible(HVM.Scoreboard.Frame)
        or HVM.Onboarding and HVM.Onboarding.ManualOpen and visible(HVM.Onboarding.Frame) then return true end
    local adminPanel=sam and sam.menu and sam.menu.get and sam.menu.get()
    if visible(adminPanel) then return true end
    if gui.IsGameUIVisible and gui.IsGameUIVisible() or gui.IsConsoleVisible and gui.IsConsoleVisible() then return true end
    local ply=LocalPlayer()
    if not IsValid(ply) then return true end
    if ply:GetNW2Bool("HVM.Round.Blackout",false) or ply:GetNW2String("HVM.Round.Status","")=="selecting_monster" then return true end
    local state=HVM.Round and HVM.Round.GetState and HVM.Round.GetState()
    if state and (state.Phase=="finished" or state.Phase=="mapvote" or state.Phase=="preparation" and state.PrepStage=="reveal") then return true end
    if checkFocus and vgui.GetKeyboardFocus then
        local focus=vgui.GetKeyboardFocus()
        if IsValid(focus) and (focus.IsTextEntry and focus:IsTextEntry()
            or focus.GetClassName and focus:GetClassName()=="DTextEntry") then return true end
    end
    return false
end
local toastScale
local toastFonts="HVM.Profile.XPToast"
local function toast_layout()
    local s=math.Clamp(math.min(ScrH()/1080,ScrW()/1280),.78,1.35)
    if toastScale~=s then
        toastScale=s
        surface.CreateFont(toastFonts..".Main",{font="Russo One",size=math.floor(24*s+.5),weight=400,extended=true})
        surface.CreateFont(toastFonts..".MainSmall",{font="Russo One",size=math.floor(17*s+.5),weight=400,extended=true})
        surface.CreateFont(toastFonts..".Label",{font="PT Sans",size=math.floor(14*s+.5),weight=700,extended=true})
        surface.CreateFont(toastFonts..".Detail",{font="PT Sans",size=math.floor(15*s+.5),weight=600,extended=true})
    end
    return s
end
local function toast_ease(n) n=math.Clamp(n,0,1);return n*n*(3-2*n) end
hook.Add("HUDPaint","HVM.Profile.XPGain",function()
    local notice=xpNotice
    if not notice then return end
    local now=RealTime()
    if now-notice.At>90 or notice.Ends and now>=notice.Ends then xpNotice=nil;return end
    if profile.Opened or profile.Pending or blocked(false)
        or HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive() then return end
    local ply=LocalPlayer()
    if not IsValid(ply) or not ply.SteamID64 or ply:SteamID64()~=notice.ID then xpNotice=nil;return end
    if not notice.Start then notice.Start,notice.Ends=now,now+4.5;notice.Flash=now end
    local reduced=xp_motion_reduced()
    local a=reduced and 1 or math.min(toast_ease((now-notice.Start)/.28),toast_ease((notice.Ends-now)/.4))
    if a<=0 then return end
    local s=toast_layout()
    local baseW=math.min(300*s,ScrW()-30)
    -- Fit unusually large (but valid) lifetime XP deltas once, not every frame.
    if notice.FitText~=notice.GainText or notice.FitScale~=s or notice.FitWidth~=baseW then
        notice.FitText,notice.FitScale,notice.FitWidth=notice.GainText,s,baseW
        notice.Font=toastFonts..".Main";surface.SetFont(notice.Font)
        local width=surface.GetTextSize(notice.GainText)
        if width>baseW-26*s then
            notice.Font=toastFonts..".MainSmall";surface.SetFont(notice.Font)
            width=surface.GetTextSize(notice.GainText)
        end
        notice.Width=math.min(ScrW()-30,math.max(baseW,width+26*s))
    end
    local w,h=notice.Width,notice.LevelText and 82*s or 63*s
    local x=ScrW()-w-22*s+(reduced and 0 or 18*s*(1-a))
    local y=math.floor(ScrH()*.61-h/2)
    local alpha=math.floor(a*255+.5)
    local shine=not reduced and notice.LevelText and math.max(0,1-(now-(notice.Flash or now))/.6) or 0
    local accent=Color(121+134*shine,190+65*shine,220+35*shine,alpha)
    draw.RoundedBox(7*s,x,y,w,h,Color(15,26,38,math.floor(231*a)))
    draw.RoundedBox(2*s,x,y,3*s,h,accent)
    draw.SimpleText(notice.LevelText and "УРОВЕНЬ ПОВЫШЕН" or "ПОЛУЧЕН ОПЫТ",
        toastFonts..".Label",x+13*s,y+8*s,accent,TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
    draw.SimpleText(notice.GainText,notice.Font,x+13*s,y+25*s,
        Color(238,247,252,alpha),TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
    if notice.LevelText then
        draw.SimpleText(notice.LevelText,toastFonts..".Detail",x+13*s,y+57*s,
            Color(223,240,249,alpha),TEXT_ALIGN_LEFT,TEXT_ALIGN_TOP)
    end
end)
local function font_url(path)
    -- Fonts are already packaged/registered by sv_resources. Inline once at
    -- the client to preserve the browser preview exactly; asset URL fallback
    -- works on a client that exposes resources but cannot read raw font bytes.
    if file and file.Read and util and util.Base64Encode then
        local ok,bytes=pcall(file.Read,path,"GAME")
        if ok and type(bytes)=="string" and #bytes>0 and #bytes<=1024*1024 then
            local encoded=util.Base64Encode(bytes,true)
            if type(encoded)=="string" and #encoded>0 then return "data:font/ttf;base64,"..encoded end
        end
    end
    return "asset://garrysmod/"..path
end
local function get_document()
    if documentCache then return documentCache end
    local ok,source=pcall(include,HVM.LuaRoot.."ui/cl_profile_markup.lua")
    if not ok or type(source)~="string" or #source==0 or #source>65536 then
        warning("Локальный макет недоступен.");return
    end
    local russo=font_url("resource/fonts/RussoOne-Regular.ttf")
    local pt=font_url("resource/fonts/PT_Sans-Web-Regular.ttf")
    source=source:gsub("__HVM_RUSSO_FONT__",function()return russo end)
    source=source:gsub("__HVM_PT_FONT__",function()return pt end)
    documentCache=source
    return documentCache
end
function profile.IsOpen() return profile.Opened==true or profile.Pending==true end
local function destroy(frame)
    if frame and profile.Frame~=frame then return end
    local old=profile.Frame
    profile.Frame,profile.Browser,profile.Opened,profile.Pending=nil,nil,false,false
    if IsValid(old) then old:SetKeyboardInputEnabled(false);old:SetMouseInputEnabled(false);old:Remove() end
end
local function close(frame,sound)
    if frame and profile.Frame~=frame then return false end
    if not profile.IsOpen() then return false end
    local old=profile.Frame;profile.Opened,profile.Pending=false,false
    nextToggle=RealTime()+.18
    if sound then play("TeamPickerSelect") end
    if IsValid(old) then
        old:SetKeyboardInputEnabled(false);old:SetMouseInputEnabled(false)
        if IsValid(profile.Browser) then
            local browser=profile.Browser
            local script="if (typeof window.HVMProfileHide === 'function') window.HVMProfileHide("..(old.HVMEpoch or 0)..");"
            if browser.RunJavascript then browser:RunJavascript(script) else browser:QueueJavascript(script) end
            browser:SetKeyboardInputEnabled(false);browser:SetMouseInputEnabled(false)
        end
        if IsValid(old.HVMAvatar) then old.HVMAvatar:SetVisible(false);old.HVMAvatarRect=nil end
        if old.HVMDocumentReady then old:SetVisible(false) end
    end
    return true
end
function profile.Close()return close(nil,false)end
local function show_ready(frame)
    if not IsValid(frame) or frame~=profile.Frame or not frame.HVMDocumentReady or not profile.Pending then return false end
    if blocked(false) then close(frame,false);return false end
    profile.Opened,profile.Pending=true,false
    frame.HVMEpoch=(frame.HVMEpoch or 0)+1
    frame:SetPos(0,0);frame:SetVisible(true);frame:MakePopup()
    frame:SetKeyboardInputEnabled(true);frame:SetMouseInputEnabled(true)
    local browser=profile.Browser
    browser:SetKeyboardInputEnabled(true);browser:SetMouseInputEnabled(true);browser:RequestFocus()
    -- Prime/queue the authoritative snapshot before the visible entry; JS
    -- retains the last viewed progress until Show starts the animation.
    send_data()
    browser:QueueJavascript("if (typeof window.HVMProfileShow === 'function') window.HVMProfileShow("..frame.HVMEpoch..","..tostring(xp_motion_reduced())..");")
    if not cached or not cached.ready then request_data() end
    play("TeamPickerOpen")
    return true
end
local function prepare()
    if IsValid(profile.Frame) then return true end
    local source=get_document()
    if not source then return false end
    local frame=vgui.Create("DFrame")
    if not IsValid(frame) then return false end
    frame:SetTitle("");frame:ShowCloseButton(false);frame:SetDraggable(false)
    frame:SetSizable(false);frame:SetDeleteOnClose(true);frame:DockPadding(0,0,0,0)
    frame:SetPos(-ScrW()-32,-ScrH()-32);frame:SetSize(ScrW(),ScrH())
    frame.Paint=function(_,w,h)surface.SetDrawColor(16,26,39,255);surface.DrawRect(0,0,w,h)end
    local browser=vgui.Create("DHTML",frame)
    if not IsValid(browser) then frame:Remove();warning("DHTML недоступен.");return false end
    profile.Frame,profile.Browser=frame,browser
    frame.HVMLoadDeadline=RealTime()+5
    frame.HVMDocumentReady=false;frame.HVMEpoch=0;frame.HVMDataRevision=-1
    frame.HVMF4Down=input and input.IsKeyDown and input.IsKeyDown(KEY_F4) or false
    frame.HVMEscapeDown=input and input.IsKeyDown and input.IsKeyDown(KEY_ESCAPE) or false
    frame.HVMNextHover=0;frame.HVMNextClick=0;frame.HVMNextCopy=0
    browser:SetPos(0,0);browser:SetSize(ScrW(),ScrH())
    browser:SetAllowLua(false)
    local avatar=vgui.Create("AvatarImage",frame)
    if IsValid(avatar) then
        frame.HVMAvatar=avatar;avatar:SetZPos(100);avatar:SetMouseInputEnabled(false);avatar:SetKeyboardInputEnabled(false);avatar:SetVisible(false)
        avatar:SetPlayer(LocalPlayer(),184)
    end
    local function owns_panel()
        return IsValid(frame) and IsValid(browser) and profile.Frame==frame and profile.Browser==browser
    end
    frame.OnRemove=function(self)
        if profile.Frame==self then profile.Frame,profile.Browser,profile.Opened,profile.Pending=nil,nil,false,false;nextToggle=RealTime()+.18 end
    end
    frame.OnKeyCodePressed=function(_,key)
        if key==KEY_ESCAPE or KEY_F4 and key==KEY_F4 then close(frame,true);return true end
    end
    browser.OnBeginLoadingDocument=function(_,url)
        -- No navigable remote or file page is part of this local markup.
        local lower=string.lower(tostring(url or ""))
        if owns_panel() and (lower:match("^https?:") or lower:match("^file:") or lower:match("^ftp:")) then destroy(frame) end
    end
    browser.OnChildViewCreated=function() if owns_panel() then destroy(frame) end end
    browser.OnDocumentReady=function(self)
        if not owns_panel() then return end
        -- GMod requires AddFunction to be registered after the page loads.
        self:SetAllowLua(false)
        self:AddFunction("hvmProfile","sound",function(key,epoch)
            if not owns_panel() or not profile.Opened or tonumber(epoch)~=frame.HVMEpoch then return end
            local at=RealTime()
            if key=="hover" and at>=frame.HVMNextHover then
                frame.HVMNextHover=at+.09;play("TeamPickerHover")
            elseif key=="click" and at>=frame.HVMNextClick then
                frame.HVMNextClick=at+.07;play("TeamPickerSelect")

            end
        end)
        self:AddFunction("hvmProfile","close",function(epoch)if owns_panel() and profile.Opened and tonumber(epoch)==frame.HVMEpoch then close(frame,false) end end)
        self:AddFunction("hvmProfile","copySteamID",function(epoch)
            if not owns_panel() or not profile.Opened or tonumber(epoch)~=frame.HVMEpoch or RealTime()<frame.HVMNextCopy then return end
            local ply=LocalPlayer();local id=cached and cached.profile.steamID
            if IsValid(ply) and ply.SteamID and type(id)=="string" and id:match("^STEAM_%d:[01]:%d+$") and ply:SteamID()==id and SetClipboardText then
                if not pcall(SetClipboardText,id) then return end
                frame.HVMNextCopy=RealTime()+.25
                play("TeamPickerSelect")
                -- Confirm only after the native, identity-checked clipboard call.
                self:QueueJavascript("if (typeof window.HVMProfileCopied === 'function') window.HVMProfileCopied("..frame.HVMEpoch..");")
            end
        end)
        self:AddFunction("hvmProfile","avatarRect",function(epoch,x,y,w,h,vw,vh)
            if not owns_panel() or not profile.Opened or tonumber(epoch)~=frame.HVMEpoch or not IsValid(avatar) then return end
            local function finite(v)return type(v)=="number" and v==v and math.abs(v)<=8192 end
            local function hide_avatar()
                if frame.HVMAvatarRect then avatar:SetVisible(false);frame.HVMAvatarRect=nil end
            end
            if not finite(x) or not finite(y) or not finite(w) or not finite(h) or not finite(vw) or not finite(vh) or vw<=0 or vh<=0 or w<=0 or h<=0 then hide_avatar();return end
            local sx,sy=ScrW()/vw,ScrH()/vh;x,y,w,h=x*sx,y*sy,w*sx,h*sy
            if x<0 or y<0 or x+w>ScrW() or y+h>ScrH() or w<24 or h<24 or w>192 or h>192 or math.abs(w-h)>8 then hide_avatar();return end
            local size=math.floor(math.min(w,h)-4+.5)
            local left,top=math.floor(x+(w-size)/2+.5),math.floor(y+(h-size)/2+.5)
            local old=frame.HVMAvatarRect
            if old and old.X==left and old.Y==top and old.Size==size then return end
            frame.HVMAvatarRect={X=left,Y=top,Size=size}
            avatar:SetPos(left,top);avatar:SetSize(size,size)
            if not old then avatar:SetVisible(true) end
        end)
        self:AddFunction("hvmProfile","ready",function()
            if not owns_panel() then return end
            if frame.HVMDocumentReady then return end
            frame.HVMDocumentReady=true
            if profile.Pending then show_ready(frame) else frame:SetVisible(false) end
        end)
        -- The browser can emit readiness for its initial blank document. Only
        -- the actual local markup exposes the initialized handshake.
        self:QueueJavascript("if (typeof window.HVMProfileReady === 'function') window.HVMProfileReady();")
    end
    -- Offscreen and noninteractive while CEF builds/loads local fonts. A
    -- hidden DHTML cannot process its queued JS on some GMod client branches.
    frame:SetKeyboardInputEnabled(false);frame:SetMouseInputEnabled(false)
    browser:SetKeyboardInputEnabled(false);browser:SetMouseInputEnabled(false)
    local ok=pcall(browser.SetHTML,browser,source)
    if not ok then destroy(frame);warning("Локальный макет не загрузился.");return false end
    return owns_panel()
end
function profile.Open()
    if profile.IsOpen() or blocked(true) then return false end
    profile.Pending=true
    if not prepare() then profile.Pending=false;return false end
    local frame=profile.Frame
    frame.HVMF4Down=input and input.IsKeyDown and input.IsKeyDown(KEY_F4) or false
    frame.HVMEscapeDown=input and input.IsKeyDown and input.IsKeyDown(KEY_ESCAPE) or false
    if frame.HVMDocumentReady then show_ready(frame) end
    return true
end
-- Prewarm once after a stable local spawn, never open a modal automatically.
-- Retries are bounded and spaced, not a hidden per-frame browser poll.
local function schedule_prewarm(attempt,generation)
    if not timer or not timer.Simple then return end
    timer.Simple(attempt==1 and 2 or 3,function()
        if HVM.Profile~=profile or generation~=profile.Generation then return end
        if IsValid(profile.Frame) then return end
        if not blocked(true) then prepare();return end
        if attempt<8 then schedule_prewarm(attempt+1,generation) end
    end)
end
profile.Generation=(profile.Generation or 0)+1
profile.PrewarmGeneration=profile.Generation
if timer and timer.Simple then schedule_prewarm(1,profile.Generation) end
function profile.Toggle()
    if RealTime()<nextToggle then return false end
    if profile.IsOpen() then return close(nil,true) end
    nextToggle=RealTime()+.18
    return profile.Open()
end
-- Native default F4. No duplicate server ShowSpare2 handler.
hook.Add("PlayerBindPress","HVM.Profile.F4",function(ply,bind,pressed)
    if ply~=LocalPlayer() or bind~="gm_showspare2" then return end
    if pressed then profile.Toggle() end
    return true
end)
hook.Add("Think","HVM.Profile.Lifetime",function()
    local frame=profile.Frame
    if not IsValid(frame) then return end
    if profile.IsOpen() and blocked(false) then close(frame,false);return end
    if profile.IsOpen() and input and input.IsKeyDown then
        local f4=input.IsKeyDown(KEY_F4);local esc=input.IsKeyDown(KEY_ESCAPE)
        if f4 and not frame.HVMF4Down or esc and not frame.HVMEscapeDown then close(frame,true);return end
        frame.HVMF4Down,frame.HVMEscapeDown=f4,esc
    end
    if not frame.HVMDocumentReady and RealTime()>=frame.HVMLoadDeadline then
        destroy(frame);warning("Истекло время загрузки макета.")
    end
end)
hook.Add("OnScreenSizeChanged","HVM.Profile.Resize",function()
    if not IsValid(profile.Frame) then return end
    if not profile.Opened then profile.Frame:SetPos(-ScrW()-32,-ScrH()-32) end
    profile.Frame:SetSize(ScrW(),ScrH())
    if IsValid(profile.Browser) then
        profile.Browser:SetSize(ScrW(),ScrH())
        if profile.Opened then
            if IsValid(profile.Frame.HVMAvatar) then profile.Frame.HVMAvatar:SetVisible(false);profile.Frame.HVMAvatarRect=nil end
            profile.Browser:QueueJavascript("if (typeof window.HVMProfileRefreshAvatar === 'function') window.HVMProfileRefreshAvatar();")
        end
    end
end)
hook.Add("HUDPaint","HVM.Profile.Pending",function()
    if not profile.Pending or profile.Opened then return end
    draw.SimpleText("Загружаем статистику…","HVM.UI.Body",ScrW()/2,36,Color(232,237,245),TEXT_ALIGN_CENTER,TEXT_ALIGN_TOP)
end)
hook.Add("ShutDown","HVM.Profile.Close",function()profile.Generation=profile.Generation+1;destroy()end)

-- One horizontal shortcut strip. The left toggle is always accessible during
-- gameplay, without creating a popup, changing cursor state or taking focus.
local shortcuts={{Key="F1",Label="Памятка",Short="Памятка"},{Key="F2 / M",Label="Выбор класса",Short="Класс"},{Key="F4",Label="Статистика",Short="Профиль"},{Key="Y",Label="Чат",Short="Чат"}}
local keyFont,labelFont="HVM.Profile.HintKey","HVM.Profile.HintLabel"
local border,fill,keyText,labelText,shadow=Color(92,118,144,210),Color(37,56,75,225),Color(235,241,245),Color(183,200,215),Color(5,9,15,160)
local hintLayout,nextLookup=nil,0
local expanded=not cookie or not cookie.GetString or cookie.GetString("hvm_hints_visible","1")~="0"
local amount=expanded and 1 or 0
local animationTime,toggleAt=RealTime(),0
local clickRect,mouseWasDown
local toggleKey="F3"
local function binding(command,fallback)
    if not input or not input.LookupBinding then return fallback end
    local key=input.LookupBinding(command)
    if type(key)~="string" or key=="" then return "—" end
    key=string.upper(key:gsub("[%c]",""))
    return #key>12 and key:sub(1,11).."…" or key
end
local function hint_visible()
    if profile.IsOpen() or blocked(false,true) then return false end
    local ply=LocalPlayer()
    return IsValid(ply) and ply:Alive()
        and not (HVM.AdminDuty and HVM.AdminDuty.IsAdministrative and HVM.AdminDuty.IsAdministrative(ply))
        and not (HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive())
end
local function toggle_hints()
    if not hint_visible() or RealTime()<toggleAt then return end
    toggleAt=RealTime()+.18;expanded=not expanded
    if cookie and cookie.Set then cookie.Set("hvm_hints_visible",expanded and "1" or "0") end
end
if concommand and concommand.Add then concommand.Add("hvm_hints",toggle_hints) end
hook.Add("PlayerBindPress","HVM.Profile.HintsToggle",function(ply,bind,pressed)
    if ply~=LocalPlayer() or bind~="gm_showspare1" then return end
    if pressed then toggle_hints() end
    return true
end)
local function hint_layout(w,h)
    local now=RealTime()
    if not hintLayout or now>=nextLookup then
        nextLookup=now+2
        local key,nextToggleKey=binding("messagemode","Y"),binding("gm_showspare1","F3")
        if shortcuts[4].Key~=key or toggleKey~=nextToggleKey then shortcuts[4].Key=key;toggleKey=nextToggleKey;hintLayout=nil end
    end
    if hintLayout and hintLayout.W==w and hintLayout.H==h then return hintLayout end
    local scale=math.Clamp(math.min(h/1080,w/1240),.55,1.15)
    local keySize=math.max(10,math.floor(14*scale+.5));local labelSize=math.max(11,math.floor(16*scale+.5))
    surface.CreateFont(keyFont,{font="Russo One",size=keySize,weight=400,extended=true,antialias=true})
    surface.CreateFont(labelFont,{font="PT Sans",size=labelSize,weight=600,extended=true,antialias=true})
    local pad=6*scale;local gap=6*scale;local height=math.max(18,math.floor(24*scale+.5));local colGap=16*scale
    local margin=math.max(8,18*scale)
    local function key_width(value)surface.SetFont(keyFont);return math.max(height,math.ceil(surface.GetTextSize(value)+pad*2))end
    local function label_width(value)surface.SetFont(labelFont);return surface.GetTextSize(value)end
    local toggleW=key_width(toggleKey)
    local longOn,longOff="Скрыть подсказки","Показать подсказки"
    local toggleLabel=math.max(label_width(longOn),label_width(longOff))
    local total=toggleW+gap+toggleLabel+colGap
    for _,entry in ipairs(shortcuts) do
        entry.KeyWidth=key_width(entry.Key);entry.Display=entry.Label;entry.Width=entry.KeyWidth+gap+label_width(entry.Display);total=total+entry.Width+colGap
    end
    if total>w-2*margin then
        longOn,longOff="Скрыть","Показать";toggleLabel=math.max(label_width(longOn),label_width(longOff));total=toggleW+gap+toggleLabel+colGap
        for _,entry in ipairs(shortcuts) do entry.Display=entry.Short;entry.Width=entry.KeyWidth+gap+label_width(entry.Display);total=total+entry.Width+colGap end
    end
    -- Keep every shortcut in a single row even at exceptionally small sizes.
    if total>w-2*margin then
        longOn,longOff="−","+";toggleLabel=math.max(label_width(longOn),label_width(longOff));total=toggleW+gap+toggleLabel+colGap
        for _,entry in ipairs(shortcuts) do entry.Display="";entry.Width=entry.KeyWidth;total=total+entry.Width+colGap end
    end
    local toggleWidth=toggleW+gap+toggleLabel
    hintLayout={W=w,H=h,Scale=scale,Margin=margin,Height=height,Gap=gap,ColGap=colGap,Pad=pad,ToggleKeyWidth=toggleW,
        ToggleWidth=toggleWidth,On=longOn,Off=longOff,Width=total-colGap,ContentWidth=total-toggleWidth-colGap}
    return hintLayout
end
local function hint_anchor(layout)
    local w,h=layout.W,layout.H;local margin=layout.Margin
    local x,y=margin,h-layout.Height-5
    local chat=HVM.Chat and HVM.Chat.IsOpen and HVM.Chat.Frame
    if visible(chat) and chat.GetPos and chat.GetWide and chat.GetTall then
        local cx,cy=chat:GetPos();local cw,ch=chat:GetWide(),chat:GetTall()
        local gap=4*layout.Scale
        if x<cx+cw+gap and x+layout.Width+gap>cx and y<cy+ch and y+layout.Height>cy then
            if h-cy-ch>=layout.Height+gap then y=cy+ch+gap
            elseif cy-layout.Height-gap>=margin then y=cy-layout.Height-gap
            elseif cx+cw+layout.Width+gap<=w-margin then x=cx+cw+gap
            else y=math.max(0,cy-layout.Height) end
        end
    end
    return x,y
end
local function keycap(key,x,y,w,h,edge,bg)
    draw.RoundedBox(4,x,y,w,h,edge);draw.RoundedBox(3,x+1,y+1,w-2,h-2,bg)
    draw.SimpleText(key,keyFont,x+w/2,y+h/2,keyText,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
end
hook.Add("Think","HVM.Profile.HintsClick",function()
    if not input or not input.IsMouseDown or not MOUSE_LEFT then return end
    local down=input.IsMouseDown(MOUSE_LEFT);local changed=down and not mouseWasDown;mouseWasDown=down
    if not changed or not clickRect or not hint_visible() or not vgui.CursorVisible or not vgui.CursorVisible() or not gui.MousePos then return end
    local x,y=gui.MousePos();local r=clickRect
    if x>=r.x and x<=r.x+r.w and y>=r.y and y<=r.y+r.h then toggle_hints() end
end)
hook.Add("HUDPaint","HVM.Profile.Shortcuts",function()
    local now=RealTime();local dt=math.max(0,math.min(.1,now-animationTime));animationTime=now
    if not hint_visible() then clickRect=nil;return end
    local target=expanded and 1 or 0
    if HVM.Config and HVM.Config.UI and HVM.Config.UI.ReducedMotion then amount=target
    elseif amount<target then amount=math.min(target,amount+dt/.24)
    elseif amount>target then amount=math.max(target,amount-dt/.24) end
    local layout=hint_layout(ScrW(),ScrH());local x,y=hint_anchor(layout)
    local height=layout.Height;local toggleW=layout.ToggleWidth
    if not clickRect then clickRect={} end
    clickRect.x,clickRect.y,clickRect.w,clickRect.h=x,y,toggleW,height
    keycap(toggleKey,x,y,layout.ToggleKeyWidth,height,border,fill)
    draw.SimpleTextOutlined(expanded and layout.On or layout.Off,labelFont,x+layout.ToggleKeyWidth+layout.Gap,y+height/2,labelText,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER,1,shadow)
    local divider=x+toggleW+layout.ColGap/2
    surface.SetDrawColor(border);surface.DrawRect(divider,y+3,1,height-6)
    if amount<=0 then return end
    local progress=amount*amount*(3-2*amount)
    local start=x+toggleW+layout.ColGap
    local width=layout.ContentWidth;local xx=start-(1-progress)*width
    local clipEnd=math.min(layout.W,start+width*progress)
    if render and render.SetScissorRect then render.SetScissorRect(math.floor(start),math.floor(y),math.ceil(clipEnd),math.ceil(y+height+1),true) end
    for _,entry in ipairs(shortcuts) do
        if render and render.SetScissorRect or xx>=start and xx+entry.Width<=clipEnd then
            keycap(entry.Key,xx,y,entry.KeyWidth,height,border,fill)
            if entry.Display~="" then draw.SimpleTextOutlined(entry.Display,labelFont,xx+entry.KeyWidth+layout.Gap,y+height/2,labelText,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER,1,shadow) end
        end
        xx=xx+entry.Width+layout.ColGap
    end
    if render and render.SetScissorRect then render.SetScissorRect(0,0,0,0,false) end
end)
