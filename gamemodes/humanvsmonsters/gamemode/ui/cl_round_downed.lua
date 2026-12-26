-- Round MVP downed HUD and predicted crawl. No client-authoritative actions.
if not CLIENT then return end
local KEY="HVM.Round."
local HUMAN=HVM.Constants.Team.HUMANS
local function config()
    return (HVM.Config.Rounds or {}).Downed or {}
end
local function active()
    local rounds=HVM.Config.Rounds or {}
    if rounds.Enabled~=true or config().Enabled~=true or not HVM.Round or not HVM.Round.GetState then return false end
    local snapshot=HVM.Round.GetState()
    return snapshot and snapshot.Phase=="active"
end
local function downed(ply)
    return active() and IsValid(ply) and ply:Alive() and ply:Team()==HUMAN
        and ply:GetNW2Bool(KEY.."Downed",false)
end
local function can_crawl(ply)
    return downed(ply) and not (HVM.Round.GetClientInputLock and HVM.Round.GetClientInputLock(ply))
end
local function crawl_speed() return math.Clamp(tonumber(config().CrawlSpeed) or 35,5,120) end
local function clamp_velocity(mv)
    local speed=crawl_speed()
    local v=mv:GetVelocity()
    local horizontal=math.sqrt(v.x*v.x+v.y*v.y)
    if horizontal>speed then mv:SetVelocity(Vector(v.x*speed/horizontal,v.y*speed/horizontal,v.z)) end
end
hook.Add("StartCommand","HVM.Round.DownedInput",function(ply,cmd)
    if ply~=LocalPlayer() or not can_crawl(ply) then return end
    for _,key in ipairs({IN_ATTACK,IN_ATTACK2,IN_RELOAD,IN_USE,IN_JUMP,IN_SPEED}) do cmd:RemoveKey(key) end
    cmd:AddKey(IN_DUCK)
    if cmd.SetImpulse then cmd:SetImpulse(0) end
end)
hook.Add("SetupMove","HVM.Round.DownedCrawl",function(ply,mv)
    if ply~=LocalPlayer() or not can_crawl(ply) then return end
    local speed=crawl_speed()
    mv:SetMaxSpeed(speed)
    mv:SetMaxClientSpeed(speed)
    mv:SetButtons(bit.bor(bit.band(mv:GetButtons(),bit.bnot(IN_JUMP+IN_SPEED)),IN_DUCK))
    clamp_velocity(mv)
end)
hook.Add("FinishMove","HVM.Round.DownedCrawlCap",function(ply,mv)
    if ply==LocalPlayer() and can_crawl(ply) then clamp_velocity(mv) end
end)

local WARM=Color(250,148,132)
local BLUE=Color(135,191,250)
local WHITE=Color(237,242,248)
local MUTED=Color(199,213,225)
local BACK=Color(12,21,30,215)
local TRACK=Color(95,108,124,160)
local width,height,scale
local function layout()
    local w,h=ScrW(),ScrH()
    if w==width and h==height then return end
    width,height=w,h
    local s=math.Clamp(math.min(h/1080,w/560),.65,1.5)
    if scale==s then return end
    scale=s
    surface.CreateFont("HVM.Round.Downed.Title",{font="Russo One",size=math.floor(22*s+.5),weight=400,extended=true})
    surface.CreateFont("HVM.Round.Downed.Body",{font="PT Sans",size=math.floor(16*s+.5),weight=700,extended=true})
end
local function draw_status(title,detail,progress,accent)
    layout()
    local s=scale
    local w,h=math.min(width-20,330*s),72*s
    local x,y=(width-w)/2,height*.65
    draw.RoundedBox(7*s,x,y,w,h,BACK)
    draw.SimpleText(title,"HVM.Round.Downed.Title",width/2,y+20*s,accent,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    draw.SimpleText(detail,"HVM.Round.Downed.Body",width/2,y+43*s,WHITE,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    local bx,by,bw=x+12*s,y+h-12*s,w-24*s
    draw.RoundedBox(3*s,bx,by,bw,4*s,TRACK)
    if progress>0 then draw.RoundedBox(3*s,bx,by,bw*math.Clamp(progress,0,1),4*s,accent) end
end
local function hud_allowed(ply)
    return IsValid(ply) and ply:Alive() and ply:Team()==HUMAN
        and not (HVM.TeamPicker and HVM.TeamPicker.IsOpen)
        and not (HVM.Scoreboard and IsValid(HVM.Scoreboard.Frame))
        and (not gui.IsGameUIVisible or not gui.IsGameUIVisible())
end
local function paint()
    if not active() then return end
    local ply=LocalPlayer()
    if not hud_allowed(ply) then return end
    if downed(ply) then
        local remaining=math.max(0,ply:GetNW2Float(KEY.."BleedEnd",0)-CurTime())
        local seconds=math.ceil(remaining)
        local progress=ply:GetNW2Float(KEY.."ReviveProgress",0)
        if progress>0 then
            draw_status("Вас поднимают","До истечения времени: "..seconds.." с",progress,BLUE)
        else
            draw_status("Вы ранены","Осталось "..seconds.." с · ждите союзника",remaining/math.max(1,tonumber(config().BleedoutSeconds) or 30),WARM)
        end
        return
    end
    if not ply:GetNW2Bool(KEY.."ReviveEligible",false) then return end
    local trace=ply:GetEyeTrace()
    local ally=trace and trace.Entity
    if not IsValid(ally) or not ally:IsPlayer() or ally==ply or not downed(ally) then return end
    if ply:GetPos():DistToSqr(ally:GetPos())>math.Clamp(tonumber(config().Range) or 80,24,200)^2 then return end
    local progress=ally:GetNW2Float(KEY.."ReviveProgress",0)
    local key=(input.LookupBinding("+use") or "E"):upper()
    if ply:GetNW2Bool(KEY.."Reviving",false) then
        draw_status("Поднимаете союзника","Удерживайте "..key,progress,BLUE)
    elseif progress>0 then
        draw_status("Союзника поднимают","Другой игрок оказывает помощь",progress,MUTED)
    else
        draw_status("Раненый союзник","Удерживайте "..key..", чтобы поднять",0,BLUE)
    end
end
hook.Add("HUDPaint","HVM.Round.DownedHUD",paint)
