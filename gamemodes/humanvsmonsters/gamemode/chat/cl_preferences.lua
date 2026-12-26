-- Lifecycle follows the chat window generation. Disabled chat never creates
-- ConVars or exposes callbacks belonging to a previous generation.
local hvm=HVM.Chat
function hvm.CreatePreferences(previousPosition)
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
    local function typing_preferences()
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
    local function chat_preferences()
        local typing=typing_preferences()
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
    return {
        Typing=typing_preferences, All=chat_preferences,
        SoundEnabled=sound_enabled, AllOrdinary=all_ordinary,
        SetDuration=set_duration, Reset=reset_preferences,
        SavedPosition=saved_position, StorePosition=store_position,
        SetToggle=function(key,enabled)
            if key=="Enabled" or soundDefaultKeys[key] then write_option(key,enabled and "1" or "0") end
        end,
        ToggleOrdinary=function()
            local value=not all_ordinary() and "1" or "0"
            for _,key in ipairs(ordinaryKeys) do write_option(key,value) end
        end
    }
end
