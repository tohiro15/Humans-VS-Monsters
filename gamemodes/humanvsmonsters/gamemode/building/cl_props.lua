local config=HVM.Config.Building
local slots={}
local ui,theme=HVM.UI,HVM.UI.Theme
local function active()
    local ply=LocalPlayer()
    local class=IsValid(ply) and HVM.Classes.ForPlayer(ply)
    return config.Enabled and class and class.CanBuild==true and ply:Alive()
        and not (HVM.TeamPicker and HVM.TeamPicker.IsOpen)
end

net.Receive("HVM.BuildingSlots",function()
    if net.ReadBool() then slots={} end
    for _=1,net.ReadUInt(6) do
        local index,kind=net.ReadUInt(6),net.ReadUInt(2)
        if kind==1 then
            slots[index]={ent=net.ReadEntity(),model=net.ReadString(),hp=net.ReadUInt(16),maxHealth=net.ReadUInt(16),flashUntil=net.ReadFloat()}
        elseif kind==2 then slots[index]={untilTime=net.ReadFloat()}
        else slots[index]=nil end
    end
end)
local function request()
    net.Start("HVM.BuildingRequest")
    net.SendToServer()
end
hook.Add("InitPostEntity","HVM.Building.Snapshot",request)

hook.Add("HUDPaint","HVM.Building.HUD",function()
    if HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive() then return end
    -- Custom construction HUD uses the same visibility policy as HP/armor.
    if gui.IsGameUIVisible and gui.IsGameUIVisible() then return end
    local ply=LocalPlayer()
    if not IsValid(ply) or not ply:Alive() or (HVM.TeamPicker and HVM.TeamPicker.IsOpen) then return end
    if active() then
        local count=math.Clamp(math.floor(tonumber(config.MaxProps) or 10),1,63)
        local width=math.min(220,ScrW()*0.32)
        local x,y=ScrW()-width-18,math.max(90,ScrH()*0.27)
        local pitch=math.Clamp((ScrH()-y-120)/count,12,24)
        local used=0
        for i=1,count do if slots[i] then used=used+1 end end
        draw.SimpleText("ПОСТРОЙКИ · "..used.."/"..count,"HVM.UI.Small",x,y,theme.Text)
        y=y+22
        for i=1,count do
            local slot=slots[i]
            local color=theme.Muted
            local label="Свободно"
            if slot then
                if slot.untilTime then
                    color=theme.Danger
                    label=string.format("Восстановление %d с",math.max(0,math.ceil(slot.untilTime-CurTime())))
                else
                    color=slot.hp>0 and ui.Accent(ply:Team()) or theme.Muted
                    if slot.flashUntil and slot.flashUntil>CurTime() then color=theme.Danger end
                    label=slot.maxHealth>0 and ("%d/%d HP"):format(slot.hp,slot.maxHealth) or "Без HP"
                end
            end
            ui.AngularPanel(x,y,width,pitch-2,Color(25,36,49,185))
            draw.SimpleText(tostring(i),"HVM.UI.Small",x+8,y+(pitch-2)/2,color,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
            draw.SimpleText(label,"HVM.UI.Small",x+width-9,y+(pitch-2)/2,color,TEXT_ALIGN_RIGHT,TEXT_ALIGN_CENTER)
            if slot and slot.model then
                local modelName=slot.model:match("([^/\\]+)%.mdl$") or slot.model
                surface.SetFont("HVM.UI.Small")
                local labelWidth=surface.GetTextSize(label)
                local nameWidth=math.max(0,width-labelWidth-38)
                if nameWidth>18 then
                    draw.SimpleText(ui.FitText(modelName,"HVM.UI.Small",nameWidth),"HVM.UI.Small",
                        x+26,y+(pitch-2)/2,theme.Text,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
                end
            end
            y=y+pitch
        end
    end
    local body=HVM.Monsters.GetBody(ply)
    local target
    if IsValid(body) then
        target=util.TraceLine({start=body:EyePos(),endpos=body:EyePos()+ply:GetAimVector()*250,
            filter={ply,body},mask=MASK_SHOT}).Entity
    else target=ply:GetEyeTrace().Entity end
    if IsValid(target) then
        local maximum=target:GetNW2Int("HVM.PropMaxHP",0)
        if maximum>0 then
            local label=("%d / %d HP"):format(target:GetNW2Int("HVM.PropHP",0),maximum)
            draw.SimpleText(label,"HVM.UI.Body",ScrW()/2,ScrH()/2+25,theme.Text,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
            if target:GetNW2Bool("HVM.PropRemovalLocked",false) then
                draw.SimpleText("Удаление заблокировано","HVM.UI.Small",ScrW()/2,ScrH()/2+43,theme.Danger,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
            end
        end
    end
end)
hook.Add("PreDrawHalos","HVM.Building.DamageHighlight",function()
    if HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive() then return end
    if not active() then return end
    local damaged={}
    for _,slot in pairs(slots) do
        if slot.flashUntil and slot.flashUntil>CurTime() and IsValid(slot.ent) then damaged[#damaged+1]=slot.ent end
    end
    if #damaged>0 then halo.Add(damaged,theme.Danger,2,2,1,true,false) end
end)
