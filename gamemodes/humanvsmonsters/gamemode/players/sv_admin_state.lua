-- SAM keeps the text mute timer server-side (SysTime, zero = indefinite).
-- Replicate only the current boolean, not punishment reasons or history.
local function sync_mute(ply)
    if not IsValid(ply) then return end
    local untilTime=ply.sam_get_pdata and ply:sam_get_pdata("unmute_time")
    local muted=type(untilTime)=="number" and (untilTime==0 or untilTime>SysTime())
    if ply:GetNW2Bool("HVM.TextMuted",false)~=muted then
        ply:SetNW2Bool("HVM.TextMuted",muted)
    end
end

hook.Add("PlayerInitialSpawn","HVM.Admin.MuteState",function(ply)
    timer.Simple(0,function() sync_mute(ply) end)
end)
hook.Add("SAM.RanCommand","HVM.Admin.MuteState",function(_,name,_,_,result)
    if name~="mute" and name~="unmute" then return end
    for _,target in ipairs((result and result[1]) or {}) do sync_mute(target) end
end)
timer.Create("HVM.Admin.MuteExpiration",1,0,function()
    for _,ply in ipairs(player.GetAll()) do sync_mute(ply) end
end)
