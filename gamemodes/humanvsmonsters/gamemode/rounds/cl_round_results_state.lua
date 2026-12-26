-- Decode a private result snapshot; never derive awards or scores locally.
local round=HVM.Round
round.Results=round.Results or {}
local results=round.Results
local fields={"Kills","Deaths","Damage","Healing","Revives","Repairs","Survival","Points"}
-- Keep the one-shot private payload during partial client AutoRefresh.
local function clear()
    results._ClientState=nil
    results._SeenFinished=nil
end
local function read_row()
    local name,id=net.ReadString(),net.ReadString()
    if #name>96 or #id>17 then return end
    local monster=net.ReadBool()
    return {Name=name,SteamID64=id,Team=monster and "monsters" or "humans",
        Survival=net.ReadUInt(32),Kills=net.ReadUInt(32),Points=net.ReadUInt(32)}
end
local awardKinds={"survival","revives","damage","kills","healing"}
local function receipt()
    if not net.ReadBool() then return nil,true end
    local amount=net.ReadUInt(32)
    local value={Amount=amount}
    if net.ReadBool() then
        local before,after=net.ReadUInt(7),net.ReadUInt(7)
        if before>100 or after>100 or after<before then return nil,false end
        value.LevelBefore,value.LevelAfter=before,after
    end
    return value,true
end
local function receive(withAwards,matchFinal,withXP,withPersonalTeam)
    local number,side=net.ReadUInt(31),net.ReadUInt(2)
    if side>2 then return end
    local ending,human,monster=net.ReadFloat(),net.ReadUInt(16),net.ReadUInt(16)
    if ending~=ending or ending<0 or ending>=math.huge then return end
    local value={Round=number,Winner=side==1 and "humans" or side==2 and "monsters" or "none",
        EndsAt=ending,HumanScore=human,MonsterScore=monster,MatchFinal=matchFinal==true,Personal={},Top={},Awards={}}
    for _,field in ipairs(fields) do value.Personal[field]=net.ReadUInt(32) end
    if net.ReadBool() then value.MVP=read_row();if not value.MVP then return end end
    local count=net.ReadUInt(3)
    if count>6 then return end
    for i=1,count do value.Top[i]=read_row();if not value.Top[i] then return end end
    if withAwards then
        local awards,seen=net.ReadUInt(3),{}
        if awards>#awardKinds then return end
        for i=1,awards do
            local kind=awardKinds[net.ReadUInt(3)]
            local name,id=net.ReadString(),net.ReadString()
            local team=net.ReadBool() and "monsters" or "humans"
            local metric=net.ReadUInt(32)
            if not kind or seen[kind] or #name>96 or #id>17 or metric==0
                or ((kind=="survival" or kind=="revives" or kind=="healing") and team~="humans") then return end
            seen[kind]=true
            value.Awards[i]={Kind=kind,Name=name,SteamID64=id,Team=team,Value=metric}
        end
    end
    if withXP then
        local xp,valid=receipt()
        if not valid then return end
        value.XP=xp
        if matchFinal then
            local match,ok=receipt()
            if not ok then return end
            value.MatchXP=match
        end
    end
    if withPersonalTeam then value.PersonalTeam=net.ReadBool() and "monsters" or "humans" end
    results._ClientState=value
    results._SeenFinished=false
end
-- Explicit versioning keeps a partially reloaded client compatible with the
-- previous server payload. V1 never invents nominations client-side.
net.Receive("HVM.Round.Results",function() receive(false) end)
net.Receive("HVM.Round.ResultsV2",function() receive(true) end)
net.Receive("HVM.Round.MatchResultsV3",function() receive(true,true) end)
net.Receive("HVM.Round.ResultsV4",function() receive(true,false,true) end)
net.Receive("HVM.Round.MatchResultsV4",function() receive(true,true,true) end)
net.Receive("HVM.Round.ResultsV5",function() receive(true,false,true,true) end)
net.Receive("HVM.Round.MatchResultsV5",function() receive(true,true,true,true) end)
local function copy(t)
    local result={}
    for k,v in pairs(t) do result[k]=type(v)=="table" and copy(v) or v end
    return result
end
function results.GetState()
    local snapshot=results._ClientState
    if not snapshot then return end
    local ply=LocalPlayer()
    if not IsValid(ply) then return end
    if HVM.Teams.IsAdministrativeTeam(ply:Team())
        or HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant and HVM.AdminDuty.IsNonCombatant(ply) then clear();return end
    local state=round.GetState()
    if CurTime()>=snapshot.EndsAt then clear();return end
    if state.Phase~=round.Phase.FINISHED or state.Round~=snapshot.Round then
        -- Net payload may reach the client just before the replicated phase.
        -- Once displayed, a later phase consumes the old result permanently.
        if results._SeenFinished or state.Round>snapshot.Round then clear() end
        return
    end
    if not ply:GetNW2Bool("HVM.Round.Participant",false) then return end
    results._SeenFinished=true
    return copy(snapshot)
end
