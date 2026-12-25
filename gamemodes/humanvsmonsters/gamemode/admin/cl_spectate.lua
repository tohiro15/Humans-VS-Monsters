-- Authorized staff observation. The server supplies the only target list.
-- Render only current private snapshots; no visibility/PVS/observer overrides.
if not CLIENT then return end
HVM.AdminSpectate=HVM.AdminSpectate or {}
local overlay=HVM.AdminSpectate
local duty=HVM.AdminDuty
local PERMISSION, SNAPSHOT="hvm_admin_spectate","HVM.AdminSpectate.SnapshotV2"
overlay.Permission=PERMISSION
local function config()
    return (HVM.Config.Administration or {}).Spectate or {}
end
local function number(key,default,lo,hi)
    local n=tonumber(config()[key])
    if not n or n~=n then n=default end
    return math.max(lo,math.min(hi,n))
end
local function allowed()
    local ply=LocalPlayer()
    return config().Enabled==true and IsValid(ply) and ply:IsPlayer() and not ply:IsBot()
        and ply:Alive() and duty and duty.IsAdministrative(ply) and duty.HasModeAccess(ply)
        and not (duty.IsRestricted and duty.IsRestricted(ply))
        and duty.HasPermission(ply,PERMISSION)
        and (not overlay.LegacyPermission or duty.HasPermission(ply,overlay.LegacyPermission)) or false
end

-- No privileged target data retained across refresh or invalid permission.
local rows, expires, showGaze = {},0,false
local hidden_or_stale
local function clear()
    rows={}
    expires=0
    showGaze=false
end
local function current()
    if not allowed() or expires<=RealTime() then clear();return false end
    return true
end
overlay.IsActive=current
local function finite_vector(v)
    return isvector(v) and v.x==v.x and v.y==v.y and v.z==v.z
        and math.abs(v.x)<1000000 and math.abs(v.y)<1000000 and math.abs(v.z)<1000000
end
local function difference(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
local function mix(a,b,t) return a*(1-t)+b*t end
local function direction(a,b) return difference(b,a):GetNormalized() end
local function gaze_at(row,now)
    if not row.motion then return row.eyes,row.gaze end
    local motion=row.motion
    local t=math.max(0,math.min(1,(now-motion.start)/motion.duration))
    if t>=1 then row.motion=nil;return row.eyes,row.gaze end
    local a=mix(motion.eyes,row.eyes,t)
    local d=mix(motion.dir,direction(row.eyes,row.gaze),t)
    if d:LengthSqr()<0.01 then return row.eyes,row.gaze end
    return a,a+d:GetNormalized()*160
end
local function label_at(row,now)
    local motion=row.labelMotion
    if not motion then return row.label end
    local t=math.max(0,math.min(1,(now-motion.start)/motion.duration))
    if t>=1 then row.labelMotion=nil;return row.label end
    return mix(motion.from,row.label,t)
end
local function interpolate(row,previous,now)
    if not previous or previous.owner~=row.owner or previous.body~=row.body or previous.team~=row.team
        or previous.managed~=row.managed
        or now-previous.received>math.min(2.5,number("UpdateSeconds",0.25,0.1,2)*2.5)
        or previous.label:DistToSqr(row.label)>256*256 then return end
    local duration=math.max(.08,math.min(.3,number("UpdateSeconds",.25,.1,2)))
    local from=label_at(previous,now)
    if from:DistToSqr(row.label)<=256*256 and from:DistToSqr(row.label)>.0001 then
        row.labelMotion={from=from,start=now,duration=duration}
    end
    if not row.eyes or not previous.eyes or previous.eyes:DistToSqr(row.eyes)>256*256 then return end
    local eyes,gaze=gaze_at(previous,now)
    local old,new=direction(eyes,gaze),direction(row.eyes,row.gaze)
    -- Direction vectors avoid a 359°/0° wrap; antipodal turns snap rather
    -- than normalize a nearly zero vector or swing along an arbitrary arc.
    if old:LengthSqr()<0.01 or new:LengthSqr()<0.01
        or old.x*new.x+old.y*new.y+old.z*new.z<-.95 then return end
    row.motion={eyes=eyes,dir=old,start=now,duration=duration}
end
-- Do not decode a stale V1 stream after client AutoRefresh.
net.Receive("HVM.AdminSpectate.Snapshot",function() end)
net.Receive(SNAPSHOT,function()
    if not net.ReadBool() then clear();return end
    -- Discard before reading any identity payload if local policy is revoked.
    if not allowed() then clear();return end
    local gaze=net.ReadBool()
    local count=net.ReadUInt(7)
    if count>64 then clear();return end
    local incoming,previousByUID={},{}
    local now=RealTime()
    if expires>now then
        for _,previous in ipairs(rows) do
            if not hidden_or_stale(previous) then previousByUID[previous.uid]=previous end
        end
    end
    for i=1,count do
        local row={owner=net.ReadUInt(16),body=net.ReadUInt(16),uid=net.ReadUInt(32),
            managed=net.ReadBool(),team=net.ReadUInt(8),name=net.ReadString(),role=net.ReadString(),
            side=net.ReadString(),steamid=net.ReadString(),rank=net.ReadString(),staff=net.ReadBool(),
            hp=net.ReadUInt(16),armor=net.ReadUInt(16),label=net.ReadVector(),received=now}
        if gaze then row.eyes=net.ReadVector();row.gaze=net.ReadVector() end
        if row.owner>0 and row.body>0 and row.uid>0 and #row.name<=128 and #row.role<=128
            and #row.side<=64 and #row.steamid<=32 and #row.rank<=64 and finite_vector(row.label)
            and (not gaze or (finite_vector(row.eyes) and finite_vector(row.gaze))) then
            if not hidden_or_stale(row) then
                interpolate(row,previousByUID[row.uid],now)
                incoming[#incoming+1]=row
            end
        end
    end
    if not allowed() then clear();return end
    rows=incoming
    showGaze=gaze and config().ShowGaze~=false
    -- A lost server stream cannot leave a permanent observation overlay.
    expires=RealTime()+math.max(1,number("UpdateSeconds",0.25,0.1,2)*3+0.25)
end)
hook.Add("Think","HVM.AdminSpectate.Expiry",function()
    if expires>0 then current() end
end)

local function known_owner(row)
    local owner=Entity(row.owner)
    if IsValid(owner) and owner:IsPlayer() and owner:UserID()==row.uid then return owner end
end
hidden_or_stale=function(row)
    local entity=Entity(row.owner)
    if IsValid(entity) and (not entity:IsPlayer() or entity:UserID()~=row.uid) then return true end
    local owner=known_owner(row)
    return owner and (not owner:Alive() or (type(owner.sam_get_nwvar)=="function" and owner:sam_get_nwvar("cloaked",false)==true)) or false
end
local function transmitted_body(row)
    local owner=known_owner(row)
    if not IsValid(owner) or not owner:Alive() or hidden_or_stale(row) then return end
    local body=Entity(row.body)
    if not IsValid(body) or body:IsDormant() or body:GetNoDraw() then return end
    if row.managed then
        if body==owner or HVM.Monsters.GetBody(owner)~=body then return end
    elseif body~=owner then return end
    return body
end
local function accent(teamID)
    if HVM.UI and HVM.UI.Accent then return HVM.UI.Accent(teamID) end
    local side=HVM.Teams.GetConfig(teamID)
    return side and (side.TextColor or side.Color) or Color(255,255,255)
end
hook.Add("PreDrawHalos","HVM.AdminSpectate.Halos",function()
    if not current() then return end
    local groups, seen={},{}
    for _,row in ipairs(rows) do
        local body=transmitted_body(row)
        if IsValid(body) and not seen[body] then
            seen[body]=true
            local group=groups[row.team] or {}
            group[#group+1]=body
            groups[row.team]=group
        end
    end
    -- Facepunch recommends PreDrawHalos; ignoreZ deliberately outlines only
    -- already-transmitted entities. No DrawModel or render/cam state override.
    for teamID,entities in pairs(groups) do
        halo.Add(entities,accent(teamID),2,2,1,true,true)
    end
end)

surface.CreateFont("HVM.AdminSpectate.Name",{font="PT Sans",size=17,weight=700,antialias=true,extended=true})
surface.CreateFont("HVM.AdminSpectate.Meta",{font="PT Sans",size=14,weight=600,antialias=true,extended=true})
local white=Color(243,246,250)
local background=Color(14,18,24,188)
local staffColor=Color(255,209,94)
local function projection(v)
    local p=v:ToScreen()
    if not p or not p.visible or type(p.x)~="number" or type(p.y)~="number"
        or p.x~=p.x or p.y~=p.y or math.abs(p.x)>100000 or math.abs(p.y)>100000 then return end
    return p
end
local function fit(text,font,max)
    if HVM.UI and HVM.UI.FitText then return HVM.UI.FitText(text,font,max) end
    return text
end
local function label_layout(row,maxWidth)
    local existing=row.layout
    if existing and existing.maxWidth==maxWidth then return existing end
    local role=row.side
    if row.role~="" and row.role~=row.side then role=role.." / "..row.role end
    local name=fit(row.name,"HVM.AdminSpectate.Name",maxWidth)
    role=fit(role,"HVM.AdminSpectate.Meta",maxWidth)
    local stats=fit("HP "..row.hp.."  |  Броня "..row.armor,"HVM.AdminSpectate.Meta",maxWidth)
    local rank=fit(row.rank~="" and row.rank or "—","HVM.AdminSpectate.Meta",maxWidth)
    local steam=fit("SteamID: "..row.steamid,"HVM.AdminSpectate.Meta",maxWidth)
    surface.SetFont("HVM.AdminSpectate.Name")
    local nw,nh=surface.GetTextSize(name)
    surface.SetFont("HVM.AdminSpectate.Meta")
    local rw,rh=surface.GetTextSize(role)
    local sw,sh=surface.GetTextSize(steam)
    local tw,th=surface.GetTextSize(stats)
    local kw,kh=surface.GetTextSize(rank)
    local w=math.max(nw,rw,sw,tw,kw)+14
    local h=nh+rh+sh+th+kh+10
    local layout={maxWidth=maxWidth,name=name,role=role,rank=rank,stats=stats,steam=steam,
        w=w,h=h,nh=nh,rh=rh,kh=kh,th=th}
    row.layout=layout
    return layout
end
local function label(row,p)
    local col=accent(row.team)
    local layout=label_layout(row,math.max(80,math.min(280,ScrW()-30)))
    local w,h=layout.w,layout.h
    local nh,rh,kh,th=layout.nh,layout.rh,layout.kh,layout.th
    local x=math.max(5,math.min(ScrW()-w-5,p.x-w/2))
    local y=math.max(5,math.min(ScrH()-h-5,p.y-h-9))
    draw.RoundedBox(4,x,y,w,h,background)
    surface.SetDrawColor(col)
    surface.DrawRect(x,y+3,2,h-6)
    draw.SimpleText(layout.name,"HVM.AdminSpectate.Name",x+w/2,y+4,white,TEXT_ALIGN_CENTER,TEXT_ALIGN_TOP)
    draw.SimpleText(layout.role,"HVM.AdminSpectate.Meta",x+w/2,y+4+nh,col,TEXT_ALIGN_CENTER,TEXT_ALIGN_TOP)
    draw.SimpleText(layout.rank,"HVM.AdminSpectate.Meta",x+w/2,y+4+nh+rh,row.staff and staffColor or white,TEXT_ALIGN_CENTER,TEXT_ALIGN_TOP)
    draw.SimpleText(layout.stats,"HVM.AdminSpectate.Meta",x+w/2,y+4+nh+rh+kh,white,TEXT_ALIGN_CENTER,TEXT_ALIGN_TOP)
    draw.SimpleText(layout.steam,"HVM.AdminSpectate.Meta",x+w/2,y+4+nh+rh+kh+th,white,TEXT_ALIGN_CENTER,TEXT_ALIGN_TOP)
    surface.SetDrawColor(col)
    surface.DrawOutlinedRect(p.x-3,p.y-3,6,6,1)
end
hook.Add("HUDPaint","HVM.AdminSpectate.Labels",function()
    if not current() then return end
    if gui and gui.IsGameUIVisible and gui.IsGameUIVisible() then return end
    if HVM.TeamPicker and HVM.TeamPicker.IsOpen then return end
    -- Use server world positions even when a distant entity is not in PVS.
    -- Both gaze and labels are plain screen-space UI; no IgnoreZ/matrix states.
    local w,h=ScrW(),ScrH()
    for i=#rows,1,-1 do
        local row=rows[i]
        if not hidden_or_stale(row) then
            local col=accent(row.team)
            if showGaze and config().ShowGaze~=false and row.eyes and row.gaze then
                local eyes,gaze=gaze_at(row,RealTime())
                local a,b=projection(eyes),projection(gaze)
                if a and b and (a.x>=0 and a.x<=w and a.y>=0 and a.y<=h) then
                    surface.SetDrawColor(col)
                    surface.DrawLine(a.x,a.y,b.x,b.y)
                    if b.x>=0 and b.x<=w and b.y>=0 and b.y<=h then
                        surface.DrawOutlinedRect(b.x-2,b.y-2,4,4,1)
                    end
                end
            end
            local p=projection(row.label)
            -- Reproject the current interpolated world anchor each frame, never
            -- interpolate screen pixels. Drop motion if either projection fails.
            if p and row.labelMotion then
                local smooth=projection(label_at(row,RealTime()))
                if smooth then p=smooth else row.labelMotion=nil end
            elseif not p then row.labelMotion=nil end
            if p and p.x>=0 and p.x<=w and p.y>=0 and p.y<=h then label(row,p) end
        else
            -- Discard the prior pose as soon as the owner is hidden/stale.
            table.remove(rows,i)
        end
    end
end)

-- Shared SAM command metadata is installed in both realms so autocomplete
-- sees the same exact no-argument commands and the dedicated Other permission.
local helpTexts={
    spectate="Включить служебное наблюдение за игроками без смены камеры.",
    unspectate="Выключить служебное наблюдение."
}
local function install()
    if not sam or not sam.command or not sam.command.get_command or not sam.command.new
        or not sam.permissions or not sam.permissions.exists or not sam.permissions.add then return end
    if not sam.permissions.exists(PERMISSION) then sam.permissions.add(PERMISSION,"Other","admin") end
    local changed=false
    for _, name in ipairs({"spectate","unspectate"}) do
        local command=sam.command.get_command(name)
        if not command or (command.name==name and not command.HVM_AdminSpectate) then
            if name=="spectate" and command and command.permission and command.permission~=PERMISSION then
                overlay.LegacyPermission=command.permission
            end
            command=sam.command.new(name)
            command.HVM_AdminSpectate=true
            command:SetCategory("Other"):SetPermission(PERMISSION,"admin"):DisallowConsole()
                :Help(helpTexts[name]):End()
            changed=true
        end
    end
    if changed then sam.permissions.add(PERMISSION,"Other","admin") end
end
install()
hook.Add("Initialize","HVM.AdminSpectate.Commands",install)
hook.Add("InitPostEntity","HVM.AdminSpectate.Commands",install)
hook.Add("OnReloaded","HVM.AdminSpectate.Commands",install)
hook.Add("SAM.LoadedRanks","HVM.AdminSpectate.Commands",install)

