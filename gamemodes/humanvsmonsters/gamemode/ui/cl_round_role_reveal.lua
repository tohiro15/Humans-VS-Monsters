-- Human reveal is one authoritative preparation snapshot, never a modal.
if not CLIENT then return end
local round=HVM.Round
function HVM.UI.HumanRevealVisible()
    local state=round.GetState();local ply=LocalPlayer()
    return IsValid(ply) and state.Phase=="preparation" and state.PrepStage=="reveal"
        and ply:GetNW2Bool("HVM.Round.Participant",false)
        and ply:GetNW2Int("HVM.Round.Team",0)==HVM.Constants.Team.HUMANS
        and ply:GetNW2String("HVM.Round.Status","")=="alive",state
end
hook.Add("PostDrawHUD","HVM.Round.HumanRoleReveal",function()
    local visible,state=HVM.UI.HumanRevealVisible()
    if not visible or not HVM.UI.DrawRoleReveal then return end
    local duration=math.max(.1,tonumber(((HVM.Config.Rounds or {}).Roles or {}).HumanRevealSeconds) or 3)
    local elapsed=math.Clamp(duration-(state.EndsAt-CurTime()),0,duration)
    HVM.UI.DrawRoleReveal(false,ScrW(),ScrH(),elapsed,duration)
end)
