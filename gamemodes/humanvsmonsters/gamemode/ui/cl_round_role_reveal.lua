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
-- PostDrawHUD is below native/DHTML panels (scoreboard/public profile, stale
-- role picker). The authoritative reveal gets the final 2D VGUI pass instead,
-- without taking keyboard/cursor focus or prolonging the actual preparation.
hook.Remove("PostDrawHUD","HVM.Round.HumanRoleReveal") -- AutoRefresh old hook
local seenRound,seenEnd,seenAt,seenDuration
hook.Add("PostRenderVGUI","HVM.Round.HumanRoleReveal",function()
    local visible,state=HVM.UI.HumanRevealVisible()
    if not visible or not HVM.UI.DrawRoleReveal then return end
    local now=CurTime()
    local deadline=tonumber(state.EndsAt) or 0
    if deadline<=now then return end
    if seenRound~=state.Round or seenEnd~=deadline then
        local configured=math.max(.1,tonumber(((HVM.Config.Rounds or {}).Roles or {}).HumanRevealSeconds) or 3)
        seenRound,seenEnd,seenAt,seenDuration=state.Round,deadline,now,math.max(.1,math.min(configured,deadline-now))
    end
    -- NW2 role fields and phase can arrive on different frames. Start once
    -- when both agree and compress to the time actually remaining; never
    -- continue drawing into grace/active or disclose the wrong role.
    local elapsed=math.Clamp(now-seenAt,0,seenDuration)
    HVM.UI.DrawRoleReveal(false,ScrW(),ScrH(),elapsed,seenDuration)
end)
