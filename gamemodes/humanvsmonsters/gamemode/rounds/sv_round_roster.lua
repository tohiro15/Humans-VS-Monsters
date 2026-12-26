-- Server-only membership policy. No timers, phase changes, spawning or net I/O.
local round=HVM.Round
local roles=round.Roles
local HUMAN,MONSTER=HVM.Constants.Team.HUMANS,HVM.Constants.Team.MONSTERS
local roster={}
round.Roster=roster
local function cfg() return HVM.Config.Rounds or {} end
local function minimum()
    local n=tonumber(cfg().MinPlayers) or 2
    return math.floor(math.Clamp(n==n and n or 2,2,128))
end
local function human_side(id) return id==HUMAN or id==MONSTER end
local function player_valid(ply) return IsValid(ply) and ply:IsPlayer() end
local function duty(ply)
    return player_valid(ply) and (HVM.Teams.IsAdministrativeTeam(ply:Team())
        or HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant(ply)) or false
end
local function human_preference(ply)
    if not player_valid(ply) then return end
    local saved=ply.HVM_HumanPreference
    if not saved and ply:Team()==HUMAN and ply.HVM_ClassID then
        saved={Team=HUMAN,ClassID=ply.HVM_ClassID,Loadout=ply.HVM_AbilityLoadout}
    end
    local class=saved and HVM.Classes.Get(saved.ClassID)
    local loadout=class and class.Team==HUMAN and HVM.Classes.IsAvailable(class) and HVM.Classes.ValidateLoadout(class,saved.Loadout)
    if not loadout then return end
    saved={Team=HUMAN,ClassID=class.ID,Loadout=loadout}
    ply.HVM_HumanPreference=saved
    return saved
end
-- Only explicit returns to human play may supply a default. Readiness
-- checks must never auto-select a missing class or bypass an invalid loadout.
local function preference_or_default(ply)
    local pref=human_preference(ply)
    if not pref then
        local class=HVM.Classes.Default(HUMAN)
        local loadout=class and HVM.Classes.IsAvailable(class) and HVM.Classes.ValidateLoadout(class,{})
        if loadout then pref={Team=HUMAN,ClassID=class.ID,Loadout=loadout};ply.HVM_HumanPreference=pref end
    end
    return pref
end
local function equal_loadout(a,b)
    if type(a)~="table" or type(b)~="table" or #a~=#b then return false end
    for i,value in ipairs(a) do if b[i]~=value then return false end end
    return true
end
local function candidate(ply,knownPreference)
    if roles then
        if not player_valid(ply) or not ply:Alive() or duty(ply) or round.IsRestricted(ply)
            or ply.HVM_RoundRestrictedReturn or ply.HVM_RoundQueuedJoin or ply:Team()~=HUMAN
            or ply.HVM_HasChosenTeam~=true or ply.HVM_PendingSelection or ply.HVM_LoadoutPending
            or not (knownPreference or human_preference(ply)) or not roles.Get(ply).Ready then
            return false
        end
        local class=HVM.Classes.Get(ply.HVM_ClassID)
        local loadout=class and class.Team==HUMAN and HVM.Classes.IsAvailable(class) and HVM.Classes.ValidateLoadout(class,ply.HVM_AbilityLoadout)
        return loadout~=nil and equal_loadout(loadout,ply.HVM_ActiveAbilities)
    end
    if not player_valid(ply) or duty(ply) or round.IsRestricted(ply) or ply.HVM_RoundRestrictedReturn or not human_side(ply:Team())
        or ply.HVM_HasChosenTeam~=true or ply.HVM_PendingSelection then return false end
    local class=HVM.Classes.Get(ply.HVM_ClassID)
    return class~=nil and class.Team==ply:Team() and HVM.Classes.IsAvailable(class)
        and HVM.Classes.ValidateLoadout(class,ply.HVM_AbilityLoadout)~=nil
end
function roster.Ready()
    local list,h,m,count={},0,0,0
    local pendingH,pendingM,pendingCount=0,0,0
    local countBots=cfg().CountBots~=false
    for _,ply in player.Iterator() do
        if candidate(ply) and (not roles or countBots or not ply:IsBot()) then
            list[#list+1]=ply
            if ply:Team()==HUMAN then h=h+1 else m=m+1 end
            if countBots or not ply:IsBot() then count=count+1 end
        elseif player_valid(ply) and not duty(ply) and not round.IsRestricted(ply) and not ply.HVM_RoundRestrictedReturn
            and (ply.HVM_PendingSelection or roles and ply.HVM_LoadoutPending) and human_side(ply:Team()) then
            if ply:Team()==HUMAN then pendingH=pendingH+1 else pendingM=pendingM+1 end
            if countBots or not ply:IsBot() then pendingCount=pendingCount+1 end
        end
    end
    return list,h,m,count,pendingH,pendingM,pendingCount
end
function roster.Sufficient(list,h,m,count)
    return (roles and h>=2 or not roles and h>0 and m>0) and count>=minimum()
        and (not roles or roles.LotteryEligibleCount(list)+math.max(0,h-#list)>=roles.Capacity(h))
end

-- The profile estimates the next boundary during the hunt and the current
-- attempt during warmup. The driver owns cache lifetime and phase gating.
function roster.Forecast(nextBoundary)
    local list={};local eligible=0
    for _,ply in player.Iterator() do
        if player_valid(ply) and not duty(ply) and not (HVM.AdminDuty and HVM.AdminDuty.IsRestricted and HVM.AdminDuty.IsRestricted(ply))
            and (cfg().CountBots~=false or not ply:IsBot()) and human_preference(ply) then
            local id=roles.Identity(ply);local history=roles.History[id]
            local valid=history and history.Ready and (nextBoundary or candidate(ply,true))
            if valid then
                list[#list+1]=ply
                local excluded=roles.IsIdentityExcluded(id,nextBoundary)
                if not excluded then eligible=eligible+1 end
            end
        end
    end
    local slots=roles.Capacity(#list);local cache={}
    if #list>=minimum() and slots>0 and eligible>=slots then
        local chances=roles.ComputeProbabilities(list,slots,nextBoundary)
        for _,ply in ipairs(list) do
            local id=roles.Identity(ply)
            local excluded=roles.IsIdentityExcluded(id,nextBoundary)
            if not excluded then cache[ply]={state="estimate",percent=math.floor((chances[ply] or 0)*100+.5),waitRounds=roles.History[id].Wait or 0} end
        end
    end
    return cache
end

roster.IsPlayingSide=human_side
roster.IsPlayer=player_valid
roster.IsStaff=duty
roster.EqualLoadout=equal_loadout
roster.HumanPreference=human_preference
roster.PreferenceOrDefault=preference_or_default
