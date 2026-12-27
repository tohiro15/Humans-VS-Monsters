-- Small native UI library. Load after cl_theme; no external dependencies.
local ui, theme = HVM.UI, HVM.UI.Theme
local artCache = {}

function ui.Artwork(key)
    local path=HVM.Assets and HVM.Assets.PortraitPath(key)
    if not path then return end -- optional art; partial reload keeps model fallback
    if artCache[path]==nil then
        local material=Material(path,"smooth")
        artCache[path]=not material:IsError() and material or false
    end
    return artCache[path] or nil
end

function ui.DrawArtwork(key,x,y,w,h,brightness)
    local material = ui.Artwork(key)
    if not material then return end
    surface.SetMaterial(material)
    local value = brightness or 100
    surface.SetDrawColor(value,value,value,255)
    surface.DrawTexturedRectUV(x,y,w,h,ui.ArtUV(w,h,material:Width(),material:Height(),1))
end

-- Only refresh sound settings on a stale/partial client AutoRefresh.
function ui.RefreshSoundConfig()
    if (HVM.Config.UI.Sounds or {}).Revision==14 then return end
    local path=HVM.LuaRoot and HVM.LuaRoot.."config/ui/sounds.lua"
    if path and include and file and file.Exists and file.Exists(path,"LUA") then
        local latest=include(path)
        if istable(latest) then HVM.Config.UI.Sounds=latest end
    end
end
ui.RefreshSoundConfig()
local nextQuietSound,nextPickerHover,nextPickerClick=0,0,0
local nextWeaponSound={}
local weaponGap={WeaponSelectorMove=0.06,WeaponSelectorSelect=0.09,WeaponSelectorDeny=0.22}
function ui.PlaySound(key)
    local settings=HVM.Config.UI.Sounds or {}
    local path=settings[key]
    if not isstring(path) or path=="" then return end
    if path:sub(1,4)=="hvm/" and file and file.Exists and not file.Exists("sound/"..path,"GAME") then return end
    -- Volume is opt-in. Existing menu sounds without it keep their behavior.
    local volume=settings[key.."Volume"]
    if volume==nil then surface.PlaySound(path) return end
    volume=math.Clamp(tonumber(volume) or 0,0,0.2)
    if volume==0 then return end
    local now=RealTime()
    -- A deliberate click should never disappear merely because the cursor
    -- entered the picker button a moment before it. Other menus are unchanged.
    if key=="TeamPickerHover" then
        if now<nextPickerHover then return end
        nextPickerHover=now+0.055
    elseif key=="TeamPickerSelect" or key=="TeamPickerOpen" then
        if now<nextPickerClick then return end
        nextPickerClick=now+0.055
    elseif weaponGap[key] then
        if now<(nextWeaponSound[key] or 0) then return end
        nextWeaponSound[key]=now+weaponGap[key]
    else
        if now<nextQuietSound then return end
        nextQuietSound=now+0.055
    end
    sound.Play(path,EyePos(),0,100,volume)
end

-- Three quality bands, based on the actual player latency in milliseconds.
function ui.PingQuality(ping)
    ping=math.max(0,tonumber(ping) or 0)
    local good=tonumber(theme.PingGoodMax) or 80
    local medium=math.max(good,tonumber(theme.PingMediumMax) or 150)
    if ping<=good then return 3,theme.PingGood or Color(145,224,190) end
    if ping<=medium then return 2,theme.PingMedium or Color(255,201,125) end
    return 1,theme.PingPoor or Color(255,103,114)
end

function ui.Label(parent, text, font, color, height)
    local panel = vgui.Create("DLabel", parent)
    panel:Dock(TOP)
    panel:SetTall(height)
    panel:SetFont("HVM.UI." .. font)
    panel:SetText(text)
    panel:SetTextColor(color or theme.Text)
    panel:SetWrap(true)
    panel:SetMouseInputEnabled(false)
    return panel
end

-- Full descriptions remeasure at the real available width inside a scroll panel.
function ui.FlowLabel(parent, text, font, color, padding)
    local panel = ui.Label(parent,text,font,color,1)
    panel:SetWrap(false)
    panel:SetContentAlignment(7)
    panel.PerformLayout = function(self,w)
        w = math.max(1,math.floor(w or self:GetWide()))
        if self.HVMTextWidth == w then return end
        self.HVMTextWidth = w
        local wrapped,height = ui.WrapText(text,"HVM.UI."..font,w)
        self:SetText(wrapped)
        self:SetTall(height+(padding or 12))
    end
    return panel
end

-- Card summaries reserve whole lines and an ellipsis, never clipping a sentence.
function ui.BoundedText(text,font,width,height)
    local wrapped = ui.WrapText(text,font,math.max(1,width))
    surface.SetFont(font)
    local _,lineHeight = surface.GetTextSize("Аg")
    local limit = math.max(0,math.floor(height/math.max(1,lineHeight)))
    if limit == 0 then return "" end
    local lines = {}
    for line in wrapped:gmatch("[^\n]+") do lines[#lines+1]=line end
    if #lines <= limit then return wrapped end
    for i=#lines,limit+1,-1 do lines[i]=nil end
    lines[limit] = ui.FitText(lines[limit].."…",font,width)
    return table.concat(lines,"\n")
end

-- A common model pose for picker/profile, with per-class overrides for unusual
-- model axes. Resolve sequences on the first render, after SetModel has settled.
function ui.ModelPose(panel,class,defaultYaw,portraitSource)
    local preview = class and class.Preview or {}
    panel.HVMYaw = tonumber(preview.Yaw) or defaultYaw or 12
    if portraitSource and panel.SetAnimated then panel:SetAnimated(true) end
    local candidates = {}
    local function add(value)
        if isstring(value) then candidates[#candidates+1]=value
        elseif istable(value) then for _,name in ipairs(value) do add(name) end end
    end
    add(preview.Sequence)
    if class and class.EntityClass and scripted_ents and scripted_ents.GetMember then
        add(scripted_ents.GetMember(class.EntityClass,"IdleAnimation"))
        add(scripted_ents.GetMember(class.EntityClass,"AnimTbl_IdleStand"))
    end
    for _,name in ipairs({"idle_all_01","idle","idle1","idle2","stand","day_idle"}) do add(name) end
    -- A newly created DModelPanel can report no sequences until its model
    -- finishes loading. Don't permanently cache an unsuccessful first lookup.
    panel.HVMPoseState = nil
    panel.LayoutEntity = function(self,ent)
        local now = RealTime()
        local state = self.HVMPoseState
        if not state or state.entity ~= ent or state.model ~= ent:GetModel() then
            state = {entity=ent,model=ent:GetModel(),deadline=now+2,nextTry=now}
            self.HVMPoseState = state
        end
        local liveCycle
        if portraitSource and preview.PortraitLive then
            local source=portraitSource()
            if IsValid(source) and source.GetSequenceName and source.GetCycle
                and source:GetModel()==ent:GetModel() then
                local sequenceName=source:GetSequenceName(source:GetSequence())
                local live=isstring(sequenceName) and sequenceName~="" and ent:LookupSequence(sequenceName)
                if live and live>=0 then
                    if ent:GetSequence()~=live then
                        ent:ResetSequence(live)
                        state.nextBoneUpdate=0
                    end
                    state.sequence,state.started=live,now
                    state.pending,state.ready,state.wasLive=nil,true,true
                    liveCycle=tonumber(source:GetCycle())
                end
            end
            if state.wasLive and liveCycle==nil then
                -- The real body left PVS or changed class; resume configured idle.
                state.wasLive,state.ready,state.finished=nil,false,false
                state.deadline,state.nextTry=now+2,now
            end
        end
        if not state.ready and not state.finished then
            if state.pending ~= nil then
                if ent:GetSequence() == state.pending then state.ready = true end
                state.pending = nil
            end
            if not state.ready and now >= state.deadline then state.finished = true end
            if not state.ready and not state.finished and now >= state.nextTry then
                local sequence,static
                local function consider(name)
                    if not isstring(name) or name=="" then return end
                    local id=ent:LookupSequence(name)
                    if not id or id<0 then return end
                    if portraitSource and ent.SequenceDuration and (tonumber(ent:SequenceDuration(id)) or 0)<=0 then
                        static=static or id
                    else sequence=id end
                end
                -- Configured idle wins. If the tiny model has not yet loaded
                -- its idle, the actual active body provides a valid sequence.
                for _,name in ipairs(candidates) do
                    consider(name)
                    if sequence~=nil then break end
                end
                if sequence==nil and portraitSource then
                    local source=portraitSource()
                    if IsValid(source) and source.GetSequenceName and source:GetModel()==ent:GetModel() then
                        consider(source:GetSequenceName(source:GetSequence()))
                    end
                end
                if sequence==nil then
                    local id=ent:SelectWeightedSequence(ACT_IDLE)
                    if id and id>=0 then sequence=id else sequence=static end
                end
                if sequence and sequence >= 0 then
                    ent:ResetSequence(sequence)
                    ent:SetCycle(portraitSource and 0.18 or 0)
                    ent:SetPlaybackRate(portraitSource and 0 or 1)
                    state.pending = sequence
                    state.sequence,state.started=sequence,now
                    state.nextBoneUpdate=0
                end
                state.nextTry = now+0.1
            end
        end
        ent:SetAngles(Angle(0,self.HVMYaw,0))
        if portraitSource and state.sequence~=nil then
            -- Tiny DModelPanels can report the correct sequence yet retain a
            -- cached reference-pose skeleton. Drive cycle and bones explicitly,
            -- without restarting the sequence on every paint. 15 Hz is enough
            -- for the small portrait and avoids heavy full-rate bone setup.
            if now>=(state.nextBoneUpdate or 0) then
                local duration=ent.SequenceDuration and tonumber(ent:SequenceDuration(state.sequence)) or 0
                local cycle=liveCycle~=nil and math.max(0,math.min(1,liveCycle))
                    or (duration and duration>0 and (0.18+(now-state.started)/duration)%1 or 0.18)
                if ent:GetSequence()~=state.sequence then ent:ResetSequence(state.sequence) end
                ent:SetCycle(cycle)
                if ent.InvalidateBoneCache then ent:InvalidateBoneCache() end
                if ent.SetupBones then ent:SetupBones() end
                state.nextBoneUpdate=now+1/15
            end
        else self:RunAnimation() end
    end
end

function ui.Confirm(parent,text,onAccept,accent,decorate)
    local overlay = vgui.Create("EditablePanel",parent)
    -- DFrame's default dock padding leaves a title strip and a 5px border.
    -- Explicit geometry covers the whole owner, including those padded edges.
    overlay:SetPos(0,0)
    overlay:SetSize(parent:GetWide(),parent:GetTall())
    overlay:SetZPos(1000)
    overlay:MakePopup()
    overlay.HVMConfirmation = true
    overlay.Paint = function(_,w,h) draw.RoundedBox(0,0,0,w,h,Color(0,0,0,175)) end
    local box = vgui.Create("DPanel",overlay)
    box.Paint = function(_,w,h) draw.RoundedBox(10,0,0,w,h,theme.Background) end
    local question = ui.Label(box,text,"Heading",theme.Text,1)
    question:Dock(NODOCK)
    question:SetWrap(false)
    question:SetContentAlignment(7)
    local cancel = ui.Button(box,"ОТМЕНА",function() overlay:Remove() end)
    cancel.HVMConfirmCancel = true
    local accept = ui.Button(box,"ДА, СМЕНИТЬ",function()
        overlay:Remove()
        if IsValid(parent) then onAccept() end
    end,true)
    accept.HVMAccent,accept.HVMConfirmAccept = accent,true
    if decorate then decorate(cancel);decorate(accept) end
    overlay.PerformLayout = function(self,w,h)
        w,h = w or self:GetWide(),h or self:GetTall()
        local width = math.min(540,math.max(180,w-40))
        local wrapped,height = ui.WrapText(text,"HVM.UI.Heading",width-40)
        local total = height+100
        box:SetSize(width,total)
        box:SetPos((w-width)/2,(h-total)/2)
        question:SetPos(20,20)
        question:SetSize(width-40,height)
        question:SetText(wrapped)
        cancel:SetPos(20,total-60)
        cancel:SetSize((width-50)/2,40)
        accept:SetPos(30+(width-50)/2,total-60)
        accept:SetSize((width-50)/2,40)
    end
    overlay.OnKeyCodePressed = function(self,key)
        if key == KEY_ESCAPE then self:Remove() return true end
    end
    return overlay
end

function ui.Button(parent, text, callback, accent)
    local button = vgui.Create("DButton", parent)
    button:SetText("")
    button.Paint = function(self, w, h)
        local enabled = self:IsEnabled()
        local color = accent and (self.HVMAccent or theme.Danger) or theme.Text
        if enabled == false then color = theme.Muted end
        if self.HVMOutlined and not accent then
            -- Dense admin panels need visible button boundaries even at rest.
            ui.AngularPanel(0,0,w,h,Color(theme.Border.r,theme.Border.g,theme.Border.b,
                enabled==false and 55 or (self:IsHovered() and 230 or 150)))
            ui.AngularPanel(1,1,w-2,h-2,enabled==false and theme.Surface or theme.Raised)
        else
            ui.AngularPanel(0,0,w,h,enabled == false and theme.Raised
                or (accent and color or (self:IsHovered() and theme.Raised or theme.Surface)))
        end
        draw.SimpleText(self.HVMText or text,"HVM.UI.Body",w/2,h/2,
            (enabled==false and self.HVMDisabledTextColor) or self.HVMTextColor or (enabled ~= false and accent and theme.Background or color),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
    button.DoClick = callback
    return button
end

function ui.Ease(amount)
    amount = math.max(0,math.min(1,amount))
    return amount*amount*(3-2*amount)
end

function ui.EntranceProgress(elapsed, delay, duration)
    return ui.Ease((elapsed-delay)/math.max(0.01,duration))
end

-- Compatible two-step or legacy three-step tab strip. Callers own navigation.
local legacyPickerSteps={"Сторона","Класс","В игру"}
function ui.DrawPickerSteps(stage,x,y,width,opacity,accent,labels)
    labels=labels or legacyPickerSteps
    local count=#labels
    local active=count==2 and (stage=="classes" and 1 or 2) or (stage=="sides" and 1 or stage=="classes" and 2 or 3)
    local gap=6
    local cell=(math.min(450,width)-gap*(count-1))/count
    local left=x-(cell*count+gap*(count-1))/2
    for i,name in ipairs(labels) do
        local tint=i==active and accent or theme.Muted
        local px=left+(i-1)*(cell+gap)
        draw.RoundedBox(5,px,y-12,cell,24,Color(tint.r,tint.g,tint.b,(i==active and 45 or 12)*opacity))
        draw.SimpleText(i.." · "..name,"HVM.UI.Small",px+cell/2,y,
            Color(tint.r,tint.g,tint.b,255*opacity),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
end

-- A bounded keyed text cache: each panel owns only its current entry per key.
-- Width/font/text/layout revision invalidate; stable Paint never remeasures.
function ui.CachedFitText(owner,key,value,font,width)
    width=math.max(1,math.floor(width))
    owner.HVMTextCache=owner.HVMTextCache or {}
    local row=owner.HVMTextCache[key]
    local revision=ui.TextLayoutRevision or 0
    if not row or row.Text~=value or row.Font~=font or row.Width~=width or row.Revision~=revision or row.Scale~=owner.S then
        row={Text=value,Font=font,Width=width,Revision=revision,Scale=owner.S,Value=ui.FitText(value,font,width)}
        owner.HVMTextCache[key]=row
    end
    return row.Value
end
function ui.ProgressMeter(x,y,w,h,amount,tint,background)
    if w<=0 or h<=0 then return end
    amount=math.max(0,math.min(1,tonumber(amount) or 0))
    surface.SetDrawColor(background or theme.Border);surface.DrawRect(x,y,w,h)
    if amount>0 then surface.SetDrawColor(tint);surface.DrawRect(x,y,w*amount,h) end
end

-- Text, not a raster logo: stays sharp at every screen size and during entrance.
function ui.BrandScale(progress)
    local fonts=HVM.Config.UI.Fonts
    return Lerp(progress,1,(fonts.Brand or {16})[1]/(fonts.IntroBrand or {38})[1])
end

function ui.DrawBrand(x, y, font, scale)
    -- VGUI clips text before applying the model matrix. Its centered local
    -- coordinates can be negative even though the transformed logo is on-screen.
    local oldClipping = DisableClipping(true)
    if scale and scale~=1 then
        local matrix=Matrix()
        matrix:Translate(Vector(x,y,0))
        matrix:Scale(Vector(scale,scale,1))
        cam.PushModelMatrix(matrix,true)
        x,y=0,0
    end
    local parts={"ЛЮДИ","  VS  ","МОНСТРЫ"}
    local colors={ui.Accent(HVM.Constants.Team.HUMANS or 1),theme.Text,
        ui.Accent(HVM.Constants.Team.MONSTERS)}
    local widths, total = {},0
    surface.SetFont(font)
    for index,text in ipairs(parts) do
        widths[index]=surface.GetTextSize(text)
        total=total+widths[index]
    end
    local left=x-total/2
    for index,text in ipairs(parts) do
        draw.SimpleText(text,font,left+1,y+1,Color(0,0,0,130),TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        draw.SimpleText(text,font,left,y,colors[index],TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        left=left+widths[index]
    end
    if scale and scale~=1 then cam.PopModelMatrix() end
    DisableClipping(oldClipping)
end

-- Fade by actual position, so a hidden outgoing card is already fully transparent.
function ui.CarouselAlpha(distance, startDistance, endDistance)
    return 255*(1-ui.Ease((math.abs(distance)-startDistance)/math.max(0.01,endDistance-startDistance)))
end

-- Presentation follows the controlled body, independent of its NPC backend.
function ui.PlayerEntity(ply)
    if not IsValid(ply) then return end
    return HVM.Monsters.GetBody(ply) or ply
end

function ui.PlayerModel(ply)
    local side=IsValid(ply) and HVM.Teams.GetConfig(ply:Team())
    if side and side.IsAdministrative==true then
        -- Ignore an old replicated monster body during the duty transition.
        if isstring(side.Model) and util.IsValidModel(side.Model) then return side.Model end
        if util.IsValidModel("models/player/skeleton.mdl") then return "models/player/skeleton.mdl" end
    end
    local source=ui.PlayerEntity(ply)
    if not IsValid(source) then return end
    local class,publishedModel,_,authoritative=HVM.Classes.GetPortrait(ply)
    local function usable(model)
        return isstring(model) and model~="" and model~="models/error.mdl" and util.IsValidModel(model)
    end
    local preview=authoritative and usable(publishedModel) and publishedModel
        or class and HVM.Classes.PreviewModel(class) or publishedModel
    if not usable(preview) then preview=publishedModel end
    local model=source:GetModel()
    if source~=ply and usable(model) then
        -- The class/portrait is atomic and globally visible, whereas HVM.Body
        -- can still point at an earlier class outside PVS. The server replaces
        -- the preview with the new body's actual model after possession.
        if authoritative and usable(preview) then return preview end
        return model
    end
    if source==ply and ply:Team()==HVM.Constants.Team.MONSTERS then
        -- Never show the proxy zombie, even before the class manifest or
        -- NPC body reaches the client. A real player-backed monster is the
        -- sole exception; its selected class makes that choice explicit.
        if class and (class.Backend or "player")=="player" and not class.EntityClass then
            if usable(preview) then return preview end
            if usable(model) then return model end
        end
        return usable(preview) and preview or nil
    end
    if class and class.EntityClass then return usable(preview) and preview or nil end
    if usable(model) then return model end
    if usable(preview) then return preview end
end

-- Zoom the local image inside its clipped icon, without rebuilding the shared
-- spawnicon texture or changing how the model appears elsewhere in QMenu.
function ui.ModelIcon(parent,model,size,zoom,class,portraitSource)
    if class then
        -- SpawnIcon renders sequence zero into a shared texture. NPC portraits
        -- need their actual idle pose; keep humans on the inexpensive stock path.
        local icon = vgui.Create("DModelPanel",parent)
        icon:SetSize(size,size)
        icon:SetModel(model)
        icon:SetMouseInputEnabled(false)
        icon:SetKeyboardInputEnabled(false)
        icon:SetAmbientLight(Color(150,165,185))
        icon:SetDirectionalLight(BOX_FRONT,Color(230,235,245))
        ui.ModelPose(icon,class,12,portraitSource or function() end)
        local pose = icon.LayoutEntity
        icon.LayoutEntity = function(self,ent)
            pose(self,ent)
            local state=self.HVMPoseState
            if self.HVMIconFit==ent and self.HVMIconFitReady==(state and state.ready) then return end
            local minimum,maximum = ent:GetRenderBounds()
            if not isvector(minimum) or not isvector(maximum) then minimum,maximum=ent:OBBMins(),ent:OBBMaxs() end
            local center = (minimum+maximum)*0.5
            local height = math.max(32,maximum.z-minimum.z)
            local extent = math.max(height,maximum.x-minimum.x,maximum.y-minimum.y)
            local closeup = math.Clamp(tonumber(zoom) or 1,1,2)
            local focus = center+Vector(0,0,height*(closeup-1)*0.18)
            self:SetFOV(40)
            self:SetLookAt(focus)
            self:SetCamPos(focus+Vector(extent*1.65/closeup,extent*0.25/closeup,extent*0.1/closeup))
            self.HVMIconFit,self.HVMIconFitReady=ent,state and state.ready
        end
        return icon
    end
    local icon=vgui.Create("SpawnIcon",parent)
    icon:SetSize(size,size)
    icon:SetModel(model)
    icon:SetMouseInputEnabled(false)
    icon:SetKeyboardInputEnabled(false)
    zoom=math.max(1,math.min(3,tonumber(zoom) or 1))
    if zoom>1 then
        icon.PerformLayout=function(self)
            if not IsValid(self.Icon) then return end
            local w,h=self:GetWide(),self:GetTall()
            self.Icon:SetSize(w*zoom,h*zoom)
            self.Icon:SetPos(w*(1-zoom)/2,h*(1-zoom)/2)
        end
    end
    return icon
end

-- Static layout is separate from the per-frame opacity/voice drawing.
-- Callers can keep it for the same live target/name/class/rank and config.
ui.NameplateLayoutGeneration=(ui.NameplateLayoutGeneration or 0)+1
function ui.PrepareNameplate(name,className,config,admin,hasLevel)
    local nameFont,classFont="HVM.PlayerNames.Name","HVM.PlayerNames.Class"
    local paddingX,paddingY=config.PaddingX,config.PaddingY
    local maxWidth=math.max(40,config.MaxWidth)
    local crown=admin and math.Clamp(config.AdminCrownSize or 33,16,64) or 0
    local crownGap=crown>0 and math.Clamp(config.AdminCrownGap or 9,4,24) or 0
    local adornment=crown+crownGap
    name=ui.FitText(name,nameFont,math.max(20,maxWidth-adornment))
    className=ui.FitText(className,classFont,maxWidth)
    surface.SetFont(nameFont)
    local nw,nh=surface.GetTextSize(name)
    surface.SetFont(classFont)
    local cw,ch=surface.GetTextSize(className)
    local gap=className~="" and config.LineGap or 0
    if className=="" then ch=0 end
    local nameWidth=nw+adornment
    local levelSize=hasLevel and config.ShowLevel~=false and math.Clamp(tonumber(config.LevelBadgeSize) or 36,30,72) or 0
    local levelGap=levelSize>0 and math.Clamp(tonumber(config.LevelBadgeGap) or 4,3,18) or 0
    return {name=name,className=className,crown=crown,adornment=adornment,nh=nh,ch=ch,gap=gap,
        levelSize=levelSize,levelHeight=levelSize+levelGap,nameWidth=nameWidth,
        w=math.max(nameWidth,cw,levelSize)+paddingX*2,h=math.max(nh,crown)+ch+gap+paddingY*2+levelSize+levelGap}
end

function ui.DrawNameplate(name, className, accent, config, opacity, typing, speaking, admin, prepared, levelDigit)
    local nameFont,classFont="HVM.PlayerNames.Name","HVM.PlayerNames.Class"
    local paddingX,paddingY=config.PaddingX,config.PaddingY
    local layout=prepared or ui.PrepareNameplate(name,className,config,admin,levelDigit~=nil)
    name,className=layout.name,layout.className
    local crown,adornment,nh,ch,gap=layout.crown,layout.adornment,layout.nh,layout.ch,layout.gap
    local nameWidth,w,h=layout.nameWidth,layout.w,layout.h
    local count=(typing and 1 or 0)+(speaking and 1 or 0)
    if count>0 then
        local size=math.Clamp(config.CommunicationSize or 48,16,128)
        local padding=math.Clamp(config.CommunicationPadding or 8,0,24)
        local spacing=math.Clamp(config.CommunicationGap or 10,0,48)
        local badge=size+padding*2
        local x=-(count*badge+(count-1)*spacing)/2
        local y=-h-badge-spacing
        for _,kind in ipairs({"typing","voice"}) do
            if (kind=="typing" and typing) or (kind=="voice" and speaking) then
                ui.AngularPanel(x,y,badge,badge,Color(theme.Background.r,theme.Background.g,theme.Background.b,config.BackgroundAlpha*opacity))
                ui.DrawCommunicationIcon(kind,x+padding,y+padding,size,
                    Color(accent.r,accent.g,accent.b,255*opacity))
                x=x+badge+spacing
            end
        end
    end
    ui.AngularPanel(-w/2,-h,w,h,Color(theme.Background.r,theme.Background.g,theme.Background.b,config.BackgroundAlpha*opacity))
    -- The level is part of the very same measured plate, not a floating
    -- label to its side. Communication glyphs are above the whole plate.
    local levelSize,levelHeight=layout.levelSize or 0,layout.levelHeight or 0
    if levelDigit and levelSize>0 then
        local x,y=-levelSize/2,-h+paddingY
        local centerY=y+levelSize/2
        local edge=Color(accent.r,accent.g,accent.b,math.floor(84*opacity))
        local fill=Color(theme.Background.r,theme.Background.g,theme.Background.b,math.floor(168*opacity))
        if ui.DrawDisc then
            ui.DrawDisc(0,centerY,levelSize/2,edge)
            ui.DrawDisc(0,centerY,levelSize/2-1.6,fill)
        else
            draw.RoundedBox(math.floor(levelSize/2),x,y,levelSize,levelSize,edge)
            draw.RoundedBox(math.floor(levelSize/2)-2,x+2,y+2,levelSize-4,levelSize-4,fill)
        end
        local levelFont=#levelDigit>=3 and "HVM.PlayerNames.LevelLong" or "HVM.PlayerNames.Level"
        draw.SimpleText(levelDigit,levelFont,0,centerY,
            Color(theme.Muted.r,theme.Muted.g,theme.Muted.b,math.floor(245*opacity)),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
    local nameY=-h+paddingY+levelHeight+math.max(nh,crown)/2
    local nameX=adornment/2
    if crown>0 then
        ui.DrawAdminCrown(-nameWidth/2,nameY-crown/2,crown,Color(251,204,82,255*opacity))
    end
    draw.SimpleText(name,nameFont,nameX+1,nameY+1,Color(0,0,0,150*opacity),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    draw.SimpleText(name,nameFont,nameX,nameY,Color(theme.Text.r,theme.Text.g,theme.Text.b,255*opacity),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    if className~="" then
        -- Lift the team accent toward the shared high-contrast text color so
        -- the profession is legible even as the world label becomes small.
        local color=Color(Lerp(.38,accent.r,theme.Text.r),Lerp(.38,accent.g,theme.Text.g),
            Lerp(.38,accent.b,theme.Text.b),255*opacity)
        draw.SimpleText(className,classFont,0,-h+paddingY+levelHeight+math.max(nh,crown)+gap+ch/2,
            color,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
    surface.SetDrawColor(accent.r,accent.g,accent.b,170*opacity)
    surface.DrawRect(-w/2+paddingX,-2,w-paddingX*2,2)
end

