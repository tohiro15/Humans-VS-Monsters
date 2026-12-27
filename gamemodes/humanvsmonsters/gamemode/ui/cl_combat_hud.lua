local ui, theme = HVM.UI, HVM.UI.Theme
if ui.RefreshSoundConfig then ui.RefreshSoundConfig() end
local function weapon_sound(key)
    if ui.PlaySound then ui.PlaySound("WeaponSelector"..key) end
end
-- The live action HUD has dedicated readable type; preserve the already
-- approved picker and weapon selector styling. Refresh aliases on reload.
local abilityFonts=HVM.Config.UI.Fonts or {}
local themePath=HVM.LuaRoot and HVM.LuaRoot.."config/ui/theme.lua"
if (not abilityFonts.AbilityTitleCompact or not abilityFonts.AbilityTitle
    or abilityFonts.AbilityTitle[3]=="Oswald SemiBold")
    and themePath and include and file and file.Exists and file.Exists(themePath,"LUA") then
    local latest=include(themePath)
    if istable(latest) and istable(latest.Fonts) then abilityFonts=latest.Fonts end
end
for key,fallback in pairs({AbilityTitle={18,400,"Russo One"},AbilityTitleCompact={16,400,"Russo One"},AbilityKey={16,400,"Russo One"},
    AbilityCooldown={21,400,"Russo One"},AbilityHint={15,600,"PT Sans"}}) do
    local data=abilityFonts[key] or fallback
    surface.CreateFont("HVM.UI."..key,{font=data[3],size=data[1],weight=data[2],extended=true,antialias=true})
end
-- Persistent HVM indicators follow the same visibility rule as HP/armor.
-- A stock/addon cl_drawhud toggle or a temporarily unlinked body must not
-- make only our control hints vanish.
local function hud_ready(ply)
    return IsValid(ply) and ply:Alive()
        and not (HVM.TeamPicker and HVM.TeamPicker.IsOpen)
        and (not gui.IsGameUIVisible or not gui.IsGameUIVisible())
end
local function ready(ply)
    return hud_ready(ply) and not (HVM.AdminDuty and HVM.AdminDuty.IsAdministrative(ply))
        and (not HVM.Round or not HVM.Round.CanClientInteract or HVM.Round.CanClientInteract(ply))
end
local function selector_ready(ply)
    if not hud_ready(ply) then return false end
    local duty=HVM.AdminDuty
    if duty and duty.IsSuspended and duty.IsSuspended(ply) then return false end
    if duty and duty.IsAdministrative(ply) then return duty.CanEnter(ply)==true end
    return not HVM.Round or not HVM.Round.CanClientInteract or HVM.Round.CanClientInteract(ply)
end
local knownPlayer,knownTeam,knownClass
local function active_class(ply)
    local side,id=ply:Team(),ply:GetNW2String("HVM.Class","")
    if knownPlayer~=ply or knownTeam~=side then knownPlayer,knownTeam,knownClass=ply,side,nil end
    if id~="" then
        local exact=HVM.Classes.Get(id)
        if exact and exact.Team==side then knownClass=exact return exact end
    elseif knownClass then
        -- The NW2 class can be absent for a frame during a spawn/body handoff.
        return knownClass
    end
    return HVM.Classes.ForPlayer(ply)
end
local function text(value,font,x,y,tint,align)
    draw.SimpleTextOutlined(value,font,x,y,tint,align or TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER,1,Color(0,0,0,160))
end

hook.Add("HUDShouldDraw", "HVM.CombatHUD.Stock", function(name)
    if name == "CHudAmmo" or name == "CHudSecondaryAmmo" or name == "CHudWeaponSelection"
        or name == "CHudHistory" then return false end
end)
-- Sandbox draws its Lua pickup history independently of CHudHistory.
function GM:HUDWeaponPickedUp() end
function GM:HUDItemPickedUp() end
function GM:HUDAmmoPickedUp() end
function GM:HUDDrawPickupHistory() end
GM.PickupHistory = {}

local ammo = {}
local lastPaintFrame
local actionCache={}
local function action_layout(class)
    local hints=HVM.Classes.ActionHints(class)
    local sw,sh=ScrW(),ScrH()
    local revision=ui.TextLayoutRevision or 0
    local status=HVM.Config.UI.StatusHUD
    local bottom,height=status.BottomOffset or 34,status.Height or 42
    if actionCache.hints==hints and actionCache.sw==sw and actionCache.sh==sh
        and actionCache.revision==revision and actionCache.bottom==bottom and actionCache.height==height then
        return actionCache
    end
    local scale=math.Clamp(sh/1080,0.78,1.25)
    local actions={}
    for _,hint in ipairs(hints) do
        if hint.Ability and not hint.Ability.Locked then actions[#actions+1]={hint=hint} end
    end
    local gap,tile=14*scale,math.max(30,math.min(144*scale,(sw-48)/math.max(1,#actions)-14*scale))
    local width=#actions*tile+math.max(0,#actions-1)*gap
    local titleWidth=tile+math.max(0,gap-4)
    for i,entry in ipairs(actions) do
        local ability=entry.hint.Ability
        entry.cx=(sw-width)/2+(i-1)*(tile+gap)+tile/2
        entry.key=ui.FitText(tostring(ability.Key or ""),"HVM.UI.AbilityKey",math.max(10,tile-16*scale))
        surface.SetFont("HVM.UI.AbilityKey")
        entry.keyW=math.min(tile,math.max(30*scale,surface.GetTextSize(entry.key)+16*scale))
    end
    actionCache={hints=hints,sw=sw,sh=sh,revision=revision,bottom=bottom,height=height,
        scale=scale,actions=actions,titleWidth=titleWidth,y=sh-(bottom+height+94)*scale}
    return actionCache
end
local function action_title(entry,id,width)
    if entry.titleText==nil or entry.titleID~=id then
        local ability=entry.hint.Ability
        local title=ability.Name
        for _,option in ipairs(ability.Options or {}) do if option.ID==id then title=option.Name break end end
        local font="HVM.UI.AbilityTitle"
        local label=tostring(title or "")
        surface.SetFont(font)
        if surface.GetTextSize(label)>width then font="HVM.UI.AbilityTitleCompact" end
        entry.titleID,entry.titleFont,entry.titleText=id,font,ui.FitText(label,font,width)
    end
    return entry.titleText,entry.titleFont
end
local function draw_combat()
    if HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive() then return end
    local ply = LocalPlayer()
    if not ready(ply) then return end
    local class, body = active_class(ply), HVM.Monsters.GetBody(ply)
    local accent = ui.Accent(ply:Team())
    local layout=action_layout(class)
    local scale,y=layout.scale,layout.y
    for _,entry in ipairs(layout.actions) do
        local action=entry.hint
        local ability=action.Ability
        local id=action.Slot and ply:GetNW2String("HVM.Ability."..action.Slot,ability.ID) or ability.ID
        local remaining = IsValid(body) and ability.Cooldown and isfunction(body.GetCooldown)
            and tonumber(body:GetCooldown(ability.Cooldown)) or 0
        local available=true
        if ability.ID=="echo" and class and (class.EntityClass=="npc_drg_huggy_wuggy" or class.EntityClass=="npc_drg_hvm_huggy_wuggy") then
            -- The private snapshot is the only authority for R, including the
            -- first ready state. Missing addon/packet is not a ready ability.
            local compat=HVMHuggyCompat
            local value=IsValid(body) and compat and isfunction(compat.Cooldown) and compat.Cooldown()
            available=type(value)=="number" and value==value and value>=0 and value<math.huge
            remaining=available and value or 0
        end
        if remaining~=remaining or remaining==math.huge or remaining<0 then remaining=0 end
        local blocked=not available or remaining>0
        local tint = blocked and theme.Muted or accent
        local cx=entry.cx
        local size=54*scale
        ui.AngularPanel(cx-size/2,y,size,size,Color(12,20,29,145))
        ui.AngularPanel(cx-size/2+1,y+1,size-2,size-2,Color(tint.r,tint.g,tint.b,35))
        local drawAbility=ui.DrawCombatAbilityIcon or ui.DrawAbilityIcon
        if drawAbility then
            drawAbility(id,cx-size*.38,y+size*.12,size*.76,Color(tint.r,tint.g,tint.b,blocked and 72 or 245))
        end
        local titleText,titleFont=action_title(entry,id,layout.titleWidth)
        text(titleText,titleFont,cx,y-15*scale,theme.Text,TEXT_ALIGN_CENTER)
        if not available then text("—","HVM.UI.AbilityCooldown",cx,y+size/2,theme.Muted,TEXT_ALIGN_CENTER)
        elseif remaining>0 then text(string.format("%.1f",remaining),"HVM.UI.AbilityCooldown",cx,y+size/2,theme.Text,TEXT_ALIGN_CENTER) end
        surface.SetDrawColor(tint)
        surface.DrawRect(cx-size/2,y+size+3,size,2)
        local keyFont="HVM.UI.AbilityKey"
        local key,keyW=entry.key,entry.keyW
        ui.AngularPanel(cx-keyW/2,y+size+7*scale,keyW,22*scale,Color(12,20,29,170))
        text(key,keyFont,cx,y+size+18*scale,tint,TEXT_ALIGN_CENTER)
    end
    if class and class.Backend and class.Backend~="player" then
        if not IsValid(body) or class.Adapter~="siren_head" then return end
        local climb = GetConVar("drgbase_possession_climb")
        local key = climb and input.GetKeyName(climb:GetInt()) or "C"
        -- The Siren addon's IsCrouching is server-only; its NW2 state is shared.
        local crouching = body:GetNW2Bool("IsCrouching",false)
        local stance = crouching and "встать" or "присесть"
        text("CTRL · "..stance.."    SPACE · прыжок    "..string.upper(key or "C").." · лезть",
            "HVM.UI.AbilityHint",ScrW()/2,y-36*scale,theme.Muted,TEXT_ALIGN_CENTER)
        return
    end
    local weapon = ply:GetActiveWeapon()
    if not IsValid(weapon) then return end
    local clip=tonumber(weapon:Clip1()) or -1
    local ammoType=tonumber(weapon:GetPrimaryAmmoType()) or -1
    if clip<0 and ammoType<0 then return end
    local reserve = ammoType>=0 and ply:GetAmmoCount(ammoType) or nil
    local x, ay, w = ScrW()-208*scale, ScrH()-70*scale, 184*scale
    local value = clip>=0 and clip or reserve
    local maxClip = isfunction(weapon.GetMaxClip1) and tonumber(weapon:GetMaxClip1()) or math.max(1,clip)
    local target = clip>=0 and math.Clamp(clip/math.max(1,maxClip),0,1) or 1
    if ammo.Weapon~=weapon or ammo.Fill==nil then ammo.Weapon,ammo.Fill=weapon,target end
    ammo.Fill = Lerp(1-math.exp(-FrameTime()*14),ammo.Fill,target)
    local title = reserve and "БОЕЗАПАС" or "ЗАРЯД"
    text(title,"HVM.UI.Small",x,ay-14*scale,theme.Muted)
    text(tostring(value),"HVM.UI.Title",x,ay+12*scale,theme.Text)
    if clip>=0 and reserve then text("/ "..reserve,"HVM.UI.Body",x+w,ay+16*scale,theme.Muted,TEXT_ALIGN_RIGHT) end
    ui.AngularPanel(x,ay+35*scale,w,4*scale,Color(accent.r,accent.g,accent.b,45))
    if ammo.Fill>0 then ui.AngularPanel(x,ay+35*scale,w*ammo.Fill,4*scale,accent) end
    local secondary = tonumber(weapon:GetSecondaryAmmoType()) or -1
    if secondary>=0 and ply:GetAmmoCount(secondary)>0 then
        text("ДОП. "..ply:GetAmmoCount(secondary),"HVM.UI.Small",x+w,ay-14*scale,theme.Muted,TEXT_ALIGN_RIGHT)
    end
end
hook.Add("HUDPaint","HVM.CombatHUD.Paint",function()
    draw_combat()
    if FrameNumber then lastPaintFrame=FrameNumber() end
end)
-- Some Workshop HUDPaint hooks can return a value and short-circuit later
-- hooks. Give our indicators a second rendering opportunity, but never draw
-- twice in one frame when the ordinary hook ran.
hook.Add("PostDrawHUD","HVM.CombatHUD.Fallback",function()
    if FrameNumber and lastPaintFrame~=FrameNumber() then
        draw_combat()
        lastPaintFrame=FrameNumber()
    end
end)

local switch = {Until=0,Started=0}
local weaponCache={}
local function weapon_list(ply)
    -- Revalidate live inventory and admin permission; sort/group only
    -- when the inventory/order/eligibility changes.
    local raw=ply:GetWeapons()
    local duty=HVM.AdminDuty and HVM.AdminDuty.IsAdministrative(ply)
    local unchanged=weaponCache.ply==ply and weaponCache.count==#raw and weaponCache.duty==duty
    if unchanged then
        for i,weapon in ipairs(raw) do
            local prior=weaponCache.raw[i]
            local valid=IsValid(weapon)
            local class=valid and weapon:GetClass() or nil
            local allowed=valid and class~="drgbase_possession" and (not duty or HVM.AdminDuty.CanSelectWeapon(ply,weapon))
            if prior.weapon~=weapon or prior.allowed~=allowed or prior.class~=class
                or (allowed and (prior.slot~=weapon:GetSlot() or prior.pos~=weapon:GetSlotPos())) then
                unchanged=false break
            end
        end
    end
    if unchanged then return weaponCache.list,weaponCache.groups end
    local list,items,rawState={},{},{}
    for i,weapon in ipairs(raw) do
        local valid=IsValid(weapon)
        local class=valid and weapon:GetClass() or nil
        local allowed=valid and class~="drgbase_possession" and (not duty or HVM.AdminDuty.CanSelectWeapon(ply,weapon))
        local item={weapon=weapon,class=class,allowed=allowed}
        rawState[i]=item
        if allowed then
            item.slot,item.pos=weapon:GetSlot(),weapon:GetSlotPos()
            items[#items+1]=item
        end
    end
    table.sort(items,function(a,b)
        if a.slot~=b.slot then return a.slot<b.slot end
        if a.pos~=b.pos then return a.pos<b.pos end
        return a.class<b.class
    end)
    local groups,bySlot={},{}
    for _,item in ipairs(items) do
        list[#list+1]=item.weapon
        if not bySlot[item.slot] then
            bySlot[item.slot]={Slot=item.slot,Weapons={}}
            groups[#groups+1]=bySlot[item.slot]
        end
        local weapons=bySlot[item.slot].Weapons
        weapons[#weapons+1]=item.weapon
    end
    weaponCache={ply=ply,count=#raw,duty=duty,raw=rawState,list=list,groups=groups}
    return list,groups
end
local weaponTitles=setmetatable({},{__mode="k"})
local function weapon_title(weapon,width)
    local title=language.GetPhrase(weapon:GetPrintName() or weapon:GetClass())
    local revision=ui.TextLayoutRevision or 0
    local cached=weaponTitles[weapon]
    if not cached or cached.width~=width or cached.title~=title or cached.revision~=revision then
        cached={width=width,title=title,revision=revision,fitted=ui.FitText(title,"HVM.UI.Body",width)}
        weaponTitles[weapon]=cached
    end
    return cached.fitted
end
local function reset() switch.Until,switch.Selected=0,nil end
local function selector_obstructed()
    return vgui.CursorVisible() or (HVM.Chat and HVM.Chat.IsOpen)
        or (HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive())
end
local function manipulating_physgun(ply)
    local weapon=ply:GetActiveWeapon()
    -- Physgun distance is a native invnext/invprev action while its primary
    -- beam is held. KeyDown respects re-bound attack, not only mouse button 1.
    return IsValid(weapon) and weapon:GetClass()=="weapon_physgun" and ply:KeyDown(IN_ATTACK)
end
hook.Add("Think","HVM.CombatHUD.ResetSelection",function()
    local ply=LocalPlayer()
    if selector_obstructed() or not selector_ready(ply) or IsValid(HVM.Monsters.GetBody(ply)) or manipulating_physgun(ply) then reset() end
end)
hook.Add("PlayerBindPress","HVM.CombatHUD.WeaponSwitch",function(ply,bind,pressed)
    if selector_obstructed() then reset();return end
    if not pressed or not selector_ready(ply) or IsValid(HVM.Monsters.GetBody(ply)) then return end
    if input.TranslateAlias then bind=input.TranslateAlias(bind) or bind end
    bind=string.lower(string.Trim(bind))
    if (bind=="invnext" or bind=="invprev") and manipulating_physgun(ply) then
        reset()
        return -- do not swallow the native physgun distance controls
    end
    local slot=bind:match("^slot(%d+)$")
    if not slot and bind~="invnext" and bind~="invprev" and bind~="+attack" and bind~="+attack2" then return end
    local list=weapon_list(ply)
    local exists=false
    for _, weapon in ipairs(list) do if weapon==switch.Selected then exists=true break end end
    if not exists then reset() end
    if RealTime()<switch.Until and switch.Selected then
        if bind=="+attack" then
            if GetConVar("hud_fastswitch"):GetBool() then reset() return end
            input.SelectWeapon(switch.Selected)
            weapon_sound("Select")
            reset()
            return true
        elseif bind=="+attack2" then
            reset()
            if not GetConVar("hud_fastswitch"):GetBool() then return true end
            return
        end
    end
    if not slot and bind~="invnext" and bind~="invprev" then return end
    if #list==0 then weapon_sound("Deny") return true end
    local current=RealTime()<switch.Until and switch.Selected or ply:GetActiveWeapon()
    local target
    if slot then
        local candidates={}
        for _, weapon in ipairs(list) do if weapon:GetSlot()==tonumber(slot)-1 then candidates[#candidates+1]=weapon end end
        if #candidates==0 then weapon_sound("Deny") return true end
        local index=0
        for i,weapon in ipairs(candidates) do if weapon==current then index=i break end end
        target=candidates[index%#candidates+1]
    else
        local index=1
        for i,weapon in ipairs(list) do if weapon==current then index=i break end end
        target=list[(index-1+(bind=="invnext" and 1 or -1))%#list+1]
    end
    if RealTime()>=switch.Until then switch.Started=RealTime() end
    switch.Selected,switch.Until=target,RealTime()+2
    if GetConVar("hud_fastswitch"):GetBool() then
        input.SelectWeapon(target)
        weapon_sound("Select")
    else weapon_sound("Move") end
    return true
end)

hook.Add("HUDPaint","HVM.CombatHUD.WeaponList",function()
    if selector_obstructed() then reset();return end
    local ply=LocalPlayer()
    if not selector_ready(ply) or RealTime()>=switch.Until or IsValid(HVM.Monsters.GetBody(ply)) then return end
    if manipulating_physgun(ply) then reset() return end
    local _,groups=weapon_list(ply)
    local selectedGroup
    for index,group in ipairs(groups) do
        for _,weapon in ipairs(group.Weapons) do
            if weapon==switch.Selected then selectedGroup=index break end
        end
        if selectedGroup then break end
    end
    if not selectedGroup then reset() return end
    local scale=math.Clamp(ScrH()/1080,0.78,1.25)
    local count=math.min(6,#groups)
    local first=math.Clamp(selectedGroup-math.floor(count/2),1,math.max(1,#groups-count+1))
    local gap=10*scale
    local w=math.min(192*scale,(ScrW()-48-gap*(count-1))/count)
    local total=count*w+(count-1)*gap
    local alpha=math.Clamp(math.min((RealTime()-switch.Started)/0.12,(switch.Until-RealTime())/0.25),0,1)
    local top=22*scale
    local roundBottom=HVM.RoundHUD and HVM.RoundHUD.GetBottomY and HVM.RoundHUD.GetBottomY()
    -- The selector keeps its approved geometry and animation; shift it
    -- below the actually visible round HUD only, including the first frame.
    if roundBottom then top=math.max(top,roundBottom+10*scale+8) end
    local y=top-(1-alpha)*8
    local accent=ui.Accent(ply:Team())
    local rowHeight = 100*scale
    local rows=math.max(1,math.min(5,math.floor((ScrH()-160-math.max(0,top-22*scale))/rowHeight)))
    for column=first,first+count-1 do
        local group=groups[column]
        local x=(ScrW()-total)/2+(column-first)*(w+gap)
        local focused=column==selectedGroup
        text(tostring(group.Slot+1),"HVM.UI.Small",x+w/2,y,Color(accent.r,accent.g,accent.b,alpha*255),TEXT_ALIGN_CENTER)
        local selectedIndex=1
        for i,weapon in ipairs(group.Weapons) do if weapon==switch.Selected then selectedIndex=i end end
        local start=focused and math.Clamp(selectedIndex-math.floor(rows/2),1,math.max(1,#group.Weapons-rows+1)) or 1
        local last=focused and math.min(#group.Weapons,start+rows-1) or 1
        for index=start,last do
            local weapon=group.Weapons[index]
            local selected=weapon==switch.Selected
            local ry=y+20*scale+(index-start)*rowHeight
            ui.AngularPanel(x,ry,w,94*scale,Color(15,24,34,alpha*(selected and 175 or 90)))
            ui.DrawWeaponIcon(weapon,x+14*scale,ry+7*scale,w-28*scale,58*scale,alpha*255)
            text(weapon_title(weapon,w-14),"HVM.UI.Body",x+w/2,ry+78*scale,
                Color(235,241,245,alpha*(selected and 255 or 165)),TEXT_ALIGN_CENTER)
            if selected then ui.AngularPanel(x,ry+92*scale,w,2*scale,Color(accent.r,accent.g,accent.b,alpha*255)) end
        end
    end
end)
