-- Fallback only when the map author has no safe den. The server still owns
-- all actual control and damage locks; this overlay is not an authority.
local round=HVM.Round
local lockedAngle
local function waiting()
    local ply=LocalPlayer()
    return IsValid(ply) and ply:Team()==HVM.Constants.Team.MONSTERS
        and not HVM.Teams.IsAdministrativeTeam(ply:Team())
        and round.GetState().Phase==round.Phase.PREPARATION
        and ply:GetNW2Bool("HVM.Round.HuntLocked",false)
        and ply:GetNW2Bool("HVM.Round.Blackout",false)
end
local function queued()
    local ply=LocalPlayer()
    if not IsValid(ply) or ply:Team()~=TEAM_UNASSIGNED
        or (HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant(ply)) then return false end
    local p=round.GetState().Phase
    return (p==round.Phase.PREPARATION or p==round.Phase.ACTIVE or p==round.Phase.FINISHED or p==round.Phase.MAPVOTE)
        and not ply:GetNW2Bool("HVM.Round.Participant",false)
end
hook.Add("PostDrawHUD","HVM.Round.DenFallback",function()
    local den,late=waiting(),queued()
    if not den and not late then return end
    surface.SetDrawColor(5,8,13,255)
    surface.DrawRect(0,0,ScrW(),ScrH())
    local remain=math.ceil(round.GetRemaining())
    local title=den and "ОХОТА СКОРО НАЧНЁТСЯ" or "РАУНД УЖЕ ИДЁТ"
    draw.SimpleText(title,"HVM.UI.Title",ScrW()/2,ScrH()/2-50,Color(232,237,245),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    local clock=den and tostring(remain) or string.format("%02d:%02d",math.floor(remain/60),remain%60)
    draw.SimpleText(clock,"HVM.UI.Title",ScrW()/2,ScrH()/2+5,Color(233,118,100),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    draw.SimpleText(den and "Дождитесь открытия охоты" or "Выбор стороны откроется перед следующим раундом",
        "HVM.UI.Body",ScrW()/2,ScrH()/2+58,Color(147,161,182),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
end)
-- Stop raw mouse input and usercmd prediction locally, in addition to the
-- authoritative server. VGUI clicks/keyboard navigation are not usercmds.
local function lock_state(ply)
    local blocked,look=round.GetClientInputLock(ply)
    if not look then lockedAngle=nil end
    if look then
        lockedAngle=lockedAngle or ply:EyeAngles()
        if ply:GetNW2Bool("HVM.Round.HuntLocked",false) and ply.GetNW2Angle then
            lockedAngle=ply:GetNW2Angle("HVM.Round.LockAngle",lockedAngle)
        end
    end
    return blocked,look
end
local function lock_command(ply,cmd)
    local blocked,look=lock_state(ply)
    if not blocked then return end
    if ply:Team()==TEAM_SPECTATOR and not look then
        -- Attack keys are server-authorized ally cycling requests, never
        -- firing from this observer. Do not remove that protocol clientside.
        cmd:SetButtons(bit.band(cmd:GetButtons(),bit.bor(IN_ATTACK,IN_ATTACK2)))
        cmd:ClearMovement()
        if cmd.SetImpulse then cmd:SetImpulse(0) end
        return
    end
    round.ClearLockedCommand(cmd,look and lockedAngle or nil)
end
hook.Add("CreateMove","HVM.Round.DenPrediction",function(cmd) lock_command(LocalPlayer(),cmd) end)
hook.Add("StartCommand","HVM.Round.LockedPrediction",function(ply,cmd)
    if ply==LocalPlayer() then lock_command(ply,cmd) end
end)
hook.Add("InputMouseApply","HVM.Round.LockedView",function(cmd)
    local _,look=lock_state(LocalPlayer())
    if look then cmd:SetViewAngles(lockedAngle);return true end
end)
local function lock_move(ply,mv)
    if ply~=LocalPlayer() then return end
    local blocked,look=round.GetClientInputLock(ply)
    if blocked and (ply:Team()~=TEAM_SPECTATOR or look) then round.ClearLockedMove(mv) end
end
hook.Add("SetupMove","HVM.Round.LockedPrediction",lock_move)
hook.Add("FinishMove","HVM.Round.LockedPrediction",lock_move)
