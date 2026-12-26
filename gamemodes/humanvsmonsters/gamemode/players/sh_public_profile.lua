-- Public TAB profile protocol: explicit gameplay-statistics allowlist only.
-- No personal XP, lottery information, playtime or SAM activity in this wire.
HVM.PublicProfile=HVM.PublicProfile or {}
local public=HVM.PublicProfile
public.Request="HVM.PublicProfile.RequestV1"
public.Response="HVM.PublicProfile.ResponseV1"
public.LevelKey="HVM.PublicProfile.Level"
public.Fields={
    "overall.kills","overall.deaths","overall.damage","overall.points","overall.bestPoints",
    "overall.rounds.won","overall.rounds.lost","overall.rounds.drawn",
    "overall.matches.won","overall.matches.lost","overall.matches.drawn",
    "human.starts","human.won","human.lost","human.drawn","human.kills","human.deaths","human.damage","human.points","human.bestPoints",
    "human.propsBuilt","human.repairs","human.revives","human.healed","human.survived",
    "monster.starts","monster.won","monster.lost","monster.drawn","monster.kills","monster.deaths","monster.damage","monster.points","monster.bestPoints","monster.propsDestroyed",
}
function public.IsTarget(ply)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() then return false end
    local team=ply:Team()
    if team~=HVM.Constants.Team.HUMANS and team~=HVM.Constants.Team.MONSTERS then return false end
    if type(ply.sam_get_nwvar)=="function" and ply:sam_get_nwvar("cloaked",false)==true then return false end
    local duty=HVM.AdminDuty
    return not (duty and (duty.IsAdministrative and duty.IsAdministrative(ply) or duty.IsNonCombatant and duty.IsNonCombatant(ply)))
end
function public.Level(ply)
    if not public.IsTarget(ply) then return end
    -- TAB rows include players outside the local PVS; this single public
    -- roster value must not be restricted to nearby player entities.
    local value=ply:GetNWInt(public.LevelKey,-1)
    if type(value)=="number" and value>=0 and value<=100 and value%1==0 then return value end
end
