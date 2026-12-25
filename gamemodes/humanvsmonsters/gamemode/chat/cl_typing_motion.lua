-- Native DTextEntry remains responsible for actual editing, caret, selection,
-- horizontal scrolling and IME. For a simple append only, render the visible
-- text in cached stationary runs and scaled individual glyphs exactly once.
-- Native text is transparent for that one pass; caret/selection stay native.
-- No alpha mask or repeated native text paint (which some VGUI branches can
-- render outside external scissor and create visible ghosting).
local chat=HVM.Chat
local rendererVersion="single-pass-v3-bottom-nativeclip"
chat.TypingMotionVersion=rendererVersion
local function settings()
    -- The chat preference layer returns effective local overrides without
    -- changing shared config; standalone/render reload uses server defaults.
    if chat.GetTypingPreferences then return chat.GetTypingPreferences() end
    if chat.GetChatPreferences then return chat.GetChatPreferences() end
    return (HVM.Config.Chat or {}).TypingAnimation or {}
end
local function enabled() return settings().Enabled~=false end
local function classic(glyph)
    local a,b=glyph:byte(1,2)
    if not a then return false,false end
    if #glyph==1 then
        local printable=a>=32 and a<=126
        return printable, printable and ((a>=48 and a<=57) or (a>=65 and a<=90) or (a>=97 and a<=122))
    end
    if #glyph==2 and a>=208 and a<=212 and b and b>=128 and b<=191 then
        local cp=(a-192)*64+b-128
        if cp>=0x400 and cp<=0x52F and not (cp>=0x483 and cp<=0x489) then return true,true end
    end
    -- No per-character rendering of composed/RTL/emoji/fallback-font text.
    return false,false
end
local function scroll_index(panel,expectedLength)
    if not IsValid(panel) or not panel:HasFocus() or not panel.GetCaretPos
        or not panel.GetSelectedTextRange or not panel.GetScrollStartIndexes then return end
    if panel:GetCaretPos()~=expectedLength or (panel.IsProportional and panel:IsProportional()) then return end
    local from,to=panel:GetSelectedTextRange()
    if type(from)~="number" or type(to)~="number" then return end
    if from>=0 and to>=0 and from~=to then return end
    -- Facepunch API: first result is horizontal character index, second is
    -- vertical line index. Zero-based; never treat it as a pixel/byte offset.
    local x,y=panel:GetScrollStartIndexes()
    if type(x)~="number" or x<0 or x>expectedLength or x~=math.floor(x) or y~=0 then return end
    return x
end
local function ctrl_down()
    return input and input.IsKeyDown and
        ((KEY_LCONTROL and input.IsKeyDown(KEY_LCONTROL)) or (KEY_RCONTROL and input.IsKeyDown(KEY_RCONTROL)))
end
local function smooth(t) return t*t*(3-2*t) end
local function scale_at(t)
    -- Keep the point visibly small during the first third of the animation,
    -- instead of the old back-easing reaching almost full size immediately.
    -- Peak late in the motion, at +18%, then settle to exactly 1 over
    -- the final fifth. The bottom anchor makes this feel like rising text,
    -- rather than expanding from the middle or moving the whole line.
    if t<.80 then return .08+1.10*smooth(t/.80) end
    return 1.18-.18*smooth((t-.80)/.20)
end

function chat.CreateTypingMotion(font)
    local motion={Version=rendererVersion,Text="",Length=0,Width=0,Height=0,Simple=true,Active={},Widths={},
        Positions={[0]=0},ByteEnds={[0]=0},Visible={},Runs={},Epoch=0}
    local transparent=Color and Color(255,255,255,0) or {r=255,g=255,b=255,a=0}
    -- VGUI single-line TextEntry has a 3 px draw offset. Keep cumulative
    -- character metrics at edit time so scroll index -> x is O(1).
    local inset=3
    local matrix=Matrix and Matrix()
    local grow=Vector and Vector(1,1,1)
    local center=Vector and Vector(0,0,0)
    local inverse=Vector and Vector(0,0,0)
    function motion:Cancel()
        for i=#self.Active,1,-1 do self.Active[i]=nil end
        self.Epoch=self.Epoch+1
    end
    local function measure(glyph)
        local cached=motion.Widths[glyph]
        if cached then return cached[1],cached[2] end
        surface.SetFont(font)
        local w,h=surface.GetTextSize(glyph)
        motion.Widths[glyph]={w,h}
        return w,h
    end
    function motion:Reset(text)
        self:Cancel()
        self.Text=text or ""
        self.Length=utf8.len(self.Text) or 0
        self.Width,self.Height,self.Simple=0,0,true
        self.Positions,self.ByteEnds={[0]=0},{[0]=0}
        if not enabled() or not utf8.len(self.Text) then self.Simple=false return end
        local index,bytes=0,0
        -- Reset only on edits that require it (paste, delete, history, focus);
        -- no UTF-8 splitting/measurement is performed during steady Paint.
        for glyph in self.Text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
            local safe=classic(glyph)
            if not safe then self.Simple=false break end
            local w,h=measure(glyph)
            self.Width=self.Width+w
            self.Height=math.max(self.Height,h)
            index=index+1
            bytes=bytes+#glyph
            self.Positions[index],self.ByteEnds[index]=self.Width,bytes
        end
    end
    function motion:Changed(panel,text)
        if text==self.Text then return end
        local previous=self.Text
        local glyph=text:sub(#previous+1)
        if not enabled() or not self.Simple or ctrl_down() or #text<=#previous
            or text:sub(1,#previous)~=previous or utf8.len(glyph)~=1 then self:Reset(text) return end
        local safe,animate=classic(glyph)
        if not safe then self:Reset(text) return end
        local w,h=measure(glyph)
        local left=self.Width
        self.Text,self.Length,self.Width=text,self.Length+1,self.Width+w
        self.Height=math.max(self.Height,h)
        self.Positions[self.Length],self.ByteEnds[self.Length]=self.Width,#text
        self.Epoch=self.Epoch+1
        if not animate or w<=0 or h<=0 then return end
        local cfg=settings()
        local duration=math.Clamp(tonumber(cfg.Duration) or 0.18,0.08,0.35)
        local cap=math.Clamp(math.floor(tonumber(cfg.MaxGlyphs) or 4),1,6)
        local now=RealTime()
        for i=#self.Active,1,-1 do
            if now-self.Active[i].start>=self.Active[i].duration then table.remove(self.Active,i) end
        end
        while #self.Active>=cap do table.remove(self.Active,1) end
        self.Active[#self.Active+1]={glyph=glyph,index=self.Length,x=left,w=w,h=h,start=now,duration=duration}
    end

    local function layout(self,scroll,width)
        if self.BuiltEpoch==self.Epoch and self.BuiltScroll==scroll and self.BuiltWidth==width then return end
        self.BuiltEpoch,self.BuiltScroll,self.BuiltWidth=self.Epoch,scroll,width
        local visible,runs=self.Visible,self.Runs
        for i=#visible,1,-1 do visible[i]=nil end
        for i=#runs,1,-1 do runs[i]=nil end
        local offset=self.Positions[scroll]
        local nextIndex=scroll+1
        local function add_run(first,last)
            if first>last then return end
            runs[#runs+1]={text=self.Text:sub(self.ByteEnds[first-1]+1,self.ByteEnds[last]),
                x=inset+self.Positions[first-1]-offset}
        end
        for _,record in ipairs(self.Active) do
            local x=inset+record.x-offset
            if record.index>scroll and x>=inset and x+record.w<=width-2 then
                record.localX=x
                add_run(nextIndex,record.index-1)
                visible[#visible+1]=record
                nextIndex=record.index+1
            end
        end
        if #visible>0 then add_run(nextIndex,self.Length) end
    end

    function motion:Paint(panel,width,height,foreground,selection,cursor)
        if #self.Active==0 then return false end -- no extra draws at idle
        local scroll=scroll_index(panel,self.Length)
        if not enabled() or not self.Simple or ctrl_down() or not matrix or not grow or not center or not inverse
            or not cam or not cam.PushModelMatrix or not cam.PopModelMatrix
            or not surface.GetPanelPaintState
            or scroll==nil or self.Positions[scroll]==nil
            or panel:GetText()~=self.Text then self:Cancel();return false end
        local now=RealTime()
        for i=#self.Active,1,-1 do
            local record=self.Active[i]
            if now-record.start>=record.duration then
                table.remove(self.Active,i)
                self.Epoch=self.Epoch+1
            end
        end
        if #self.Active==0 then return false end
        layout(self,scroll,width)
        local visible=self.Visible
        if #visible==0 then return false end
        -- Source surface coordinates already include the VGUI translate.
        -- Exact paint state also gives the parent's original clipping bounds.
        local paint=surface.GetPanelPaintState()
        if not paint or type(paint.translate_x)~="number" or type(paint.translate_y)~="number" then return false end
        local sx,sy=paint.translate_x,paint.translate_y
        local left,top,right,bottom=sx,sy,sx+width,sy+height
        if paint.scissor_enabled then
            left,top=math.max(left,paint.scissor_left),math.max(top,paint.scissor_top)
            right,bottom=math.min(right,paint.scissor_right),math.min(bottom,paint.scissor_bottom)
        end
        local contentLeft,contentRight=math.max(left,sx+inset),math.min(right,sx+width-2)
        if contentRight<=contentLeft or bottom<=top then return false end
        surface.SetFont(font)
        surface.SetTextColor(foreground)
        -- VGUI already clips surface draws to this panel. Do not write a
        -- render.SetScissorRect at all: that is global renderer state, while
        -- GetPanelPaintState describes VGUI's internal clip. Leaving an
        -- external scissor enabled can incorrectly clip a later, unrelated
        -- popup (the separate chat settings) for exactly the animated frames.
        -- Stationary runs remain cached and drawn as single strings.
        local y=(height-self.Height)/2
        for _,run in ipairs(self.Runs) do
            surface.SetTextPos(run.x,y)
            surface.DrawText(run.text)
        end
        for _,record in ipairs(visible) do
            local cellLeft=math.max(left,math.floor(sx+record.localX))
            local cellRight=math.min(right,math.ceil(sx+record.localX+record.w))
            if cellRight>cellLeft then
                local t=math.Clamp((now-record.start)/record.duration,0,1)
                local scale=scale_at(t)
                local y=(height-record.h)/2
                -- Keep the bottom center of the glyph cell stationary.
                -- Its visible strokes rise from the baseline area as it grows,
                -- including the overshoot, without translating the text line.
                center.x,center.y=sx+record.localX+record.w/2,sy+y+record.h
                inverse.x,inverse.y=-center.x,-center.y
                matrix:Identity()
                matrix:Translate(center)
                -- Keep scaled vertices inside the text field's own bounds;
                -- its native VGUI clipping is sufficient, no external clip.
                local margin=math.max(0,math.min(record.localX-inset,width-2-record.localX-record.w))
                grow.x,grow.y=math.min(scale,1.12,1+2*margin/record.w),scale
                matrix:Scale(grow)
                matrix:Translate(inverse)
                cam.PushModelMatrix(matrix)
                surface.SetTextPos(record.localX,y)
                surface.DrawText(record.glyph)
                cam.PopModelMatrix()
            end
        end
        -- No global scissor was touched. Matrix push/pop was balanced for
        -- each glyph, so following sibling popup paints remain independent.
        -- Draw native caret last at its authoritative position, but no native
        -- text pixels. Selection/complex composition use the full native
        -- branch before any custom draw. No change to SetText/SetCaretPos.
        panel:DrawTextEntryText(transparent,selection,cursor)
        return true
    end
    return motion
end

-- Config files return Lua tables. AutoRefresh of just that file does not
-- assign the returned table to HVM.Config; reload only client preference defaults.
local function reload_visual_settings()
    if not include or not HVM.Config or not HVM.Config.Chat then return false end
    local ok,value=pcall(include,HVM.LuaRoot.."config/gameplay/chat.lua")
    if not ok or type(value)~="table" or type(value.TypingAnimation)~="table" then return false end
    HVM.Config.Chat.TypingAnimation=value.TypingAnimation
    HVM.Config.Chat.MessageSounds=value.MessageSounds~=false
    HVM.Config.Chat.SoundPreferences=type(value.SoundPreferences)=="table" and value.SoundPreferences or {}
    return true
end
if hook and hook.Add and HVM.LuaRoot then
    hook.Add("OnReloaded","HVM.Chat.TypingAnimationConfig",function() reload_visual_settings() end)
end
if concommand and concommand.Add and HVM.LuaRoot then
    concommand.Add("hvm_typing_motion_status",function()
        local cfg=settings()
        local sounds=chat.GetChatPreferences and chat.GetChatPreferences() or cfg
        local instance,active,scroll
        if chat.GetTypingMotionStatus then instance,active,scroll=chat.GetTypingMotionStatus() end
        print("[HVM typing] renderer="..rendererVersion.." enabled="..tostring(enabled()).." duration="..tostring(math.Clamp(tonumber(cfg.Duration) or .18,.08,.35))
            .." maxGlyphs="..tostring(math.Clamp(math.floor(tonumber(cfg.MaxGlyphs) or 4),1,6))
            .." instance="..tostring(instance or "closed").." active="..tostring(active or 0).." scroll="..tostring(scroll or 0)
            .." sounds(local/global/admin/system/typing/announcement)="
            ..tostring(sounds.LocalSounds~=false).."/"..tostring(sounds.GlobalSounds~=false).."/"
            ..tostring(sounds.AdminSounds~=false).."/"..tostring(sounds.SystemSounds~=false).."/"
            ..tostring(sounds.TypingSounds~=false).."/"..tostring(sounds.AnnouncementSounds~=false))
    end)
    concommand.Add("hvm_typing_motion_reload",function()
        print(reload_visual_settings() and "[HVM typing] Local preference defaults reloaded." or "[HVM typing] Config unchanged.")
    end)
end
