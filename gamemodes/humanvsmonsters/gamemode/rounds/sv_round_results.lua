-- Bounded, authoritative per-round results. XP is a read-only settlement receipt.
local round=HVM.Round
round.Results=round.Results or {}
local results=round.Results
local message="HVM.Round.ResultsV5"
local matchMessage="HVM.Round.MatchResultsV5"
util.AddNetworkString(message)
util.AddNetworkString(matchMessage)
local fields={"Kills","Deaths","Damage","Healing","Revives","Repairs","Survival","Points"}
local MAX=4294967295
local function number(value)
    value=tonumber(value) or 0
    if value~=value then return 0 end
    return math.min(MAX,math.max(0,math.floor(value)))
end
local function text(value,limit)
    value=tostring(value or ""):gsub("[%z\1-\31\127]"," ")
    if #value<=limit then return value end
    local len=utf8 and utf8.len(value)
    if not len then return "" end
    while #value>limit and len>0 do len=len-1;value=utf8.sub(value,1,len) end
    return value
end
function results.Points(stats)
    local cfg=(HVM.Config.Rounds or {}).Points or {}
    local function weight(k,default)
        local n=tonumber(cfg[k]) or default
        if n~=n then n=default end
        return math.Clamp(n,0,10000)
    end
    return number((stats.Kills or 0)*weight("Kill",100)
        +(stats.Damage or 0)*weight("Damage",.3)
        +(stats.Healing or 0)*weight("Healing",.5)
        +(stats.Revives or 0)*weight("Revive",60)
        +(stats.Repairs or 0)*weight("Repair",.2)
        +(stats.Survival or 0)*weight("SurvivalSecond",.2))
end
local function participant(rec)
    local ply=rec.Ply
    if not IsValid(ply) or not ply:IsPlayer() or ply:UserID()~=rec.UserID or rec.Status=="withdrawn" then return false end
    local duty=HVM.AdminDuty
    return not (duty and duty.IsNonCombatant(ply)) and not HVM.Teams.IsAdministrativeTeam(ply:Team())
end
local function row(rec)
    local ply=rec.Ply
    local id=not ply:IsBot() and ply:SteamID64() or ""
    if type(id)~="string" or not id:match("^%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d$") then id="" end
    local stat={}
    for _,field in ipairs(fields) do stat[field]=number(rec.Stats[field]) end
    stat.Points=results.Points(stat)
    return {Name=text(ply:Nick(),96),SteamID64=id,Team=rec.Team==HVM.Constants.Team.MONSTERS and "monsters" or "humans",
        Survival=stat.Survival,Kills=stat.Kills,Points=stat.Points,Personal=stat,UserID=rec.UserID,Ply=ply,
        XPAward=rec.XPAward,MatchXPAward=rec.MatchXPAward,
        XPLevelBefore=rec.XPLevelBefore,XPLevelAfter=rec.XPLevelAfter,
        MatchXPLevelBefore=rec.MatchXPLevelBefore,MatchXPLevelAfter=rec.MatchXPLevelAfter}
end
local function by_points(a,b)
    if a.Points~=b.Points then return a.Points>b.Points end
    if a.Kills~=b.Kills then return a.Kills>b.Kills end
    if a.Survival~=b.Survival then return a.Survival>b.Survival end
    return a.UserID<b.UserID
end
local function by_survival(a,b)
    if a.Survival~=b.Survival then return a.Survival>b.Survival end
    return by_points(a,b)
end
-- Real per-round nominations; no zero-valued awards or unimplemented
-- metrics. The ranking order is deterministic for equal metric values.
local awardKinds={
    {Field="Survival",Humans=true}, {Field="Revives",Humans=true},
    {Field="Damage"}, {Field="Kills"}, {Field="Healing",Humans=true},
}
local function nominations(all)
    local list={}
    for kind,rule in ipairs(awardKinds) do
        local best,value
        for _,entry in ipairs(all) do
            local metric=entry.Personal[rule.Field] or 0
            if metric>0 and (not rule.Humans or entry.Team=="humans")
                and (not best or metric>value) then
                best,value=entry,metric
            end
        end
        if best then list[#list+1]={Kind=kind,Entry=best,Value=value} end
    end
    return list
end
local function write_row(entry)
    net.WriteString(entry.Name)
    net.WriteString(entry.SteamID64)
    net.WriteBool(entry.Team=="monsters")
    net.WriteUInt(entry.Survival,32)
    net.WriteUInt(entry.Kills,32)
    net.WriteUInt(entry.Points,32)
end
local function uint(value,max)
    return type(value)=="number" and value>=0 and value<=max and value%1==0
end
local function receipt(amount,before,after)
    local valid=uint(amount,MAX)
    net.WriteBool(valid)
    if not valid then return end
    net.WriteUInt(amount,32)
    local levels=uint(before,100) and uint(after,100) and after>=before
    net.WriteBool(levels)
    if levels then net.WriteUInt(before,7);net.WriteUInt(after,7) end
end
function results.Publish(records,snapshot,winner,matchFinal)
    if snapshot.Phase~=round.Phase.FINISHED then return false end
    local all,humans,monsters={},{},{}
    for _,rec in pairs(records) do
        if rec.Round==snapshot.Round and participant(rec) then
            local entry=row(rec)
            all[#all+1]=entry
            local side=entry.Team=="humans" and humans or monsters
            side[#side+1]=entry
        end
    end
    table.sort(humans,by_survival);table.sort(monsters,by_points);table.sort(all,by_points)
    local top={}
    for _,side in ipairs({humans,monsters}) do for i=1,math.min(3,#side) do top[#top+1]=side[i] end end
    local mvp=all[1]
    if mvp and mvp.Points==0 then mvp=nil end
    local awards=nominations(all)
    local sideCode=winner=="humans" and 1 or winner=="monsters" and 2 or 0
    -- Per-player unicast excludes duty, disconnected, withdrawn and late joins.
    for _,entry in ipairs(all) do
        net.Start(matchFinal and matchMessage or message)
        net.WriteUInt(snapshot.Round,31)
        net.WriteUInt(sideCode,2)
        net.WriteFloat(snapshot.EndsAt)
        net.WriteUInt(snapshot.HumanScore,16)
        net.WriteUInt(snapshot.MonsterScore,16)
        for _,field in ipairs(fields) do net.WriteUInt(entry.Personal[field],32) end
        net.WriteBool(mvp~=nil)
        if mvp then write_row(mvp) end
        net.WriteUInt(#top,3)
        for _,best in ipairs(top) do write_row(best) end
        net.WriteUInt(#awards,3)
        for _,award in ipairs(awards) do
            net.WriteUInt(award.Kind,3)
            net.WriteString(award.Entry.Name)
            net.WriteString(award.Entry.SteamID64)
            net.WriteBool(award.Entry.Team=="monsters")
            net.WriteUInt(award.Value,32)
        end
        -- Appended in V4: only the recipient's already-settled award. Other
        -- players' XP is never written to nominations or leader rows.
        receipt(entry.XPAward,entry.XPLevelBefore,entry.XPLevelAfter)
        if matchFinal then receipt(entry.MatchXPAward,entry.MatchXPLevelBefore,entry.MatchXPLevelAfter) end
        -- V5 carries the recipient's actual role in this completed round,
        -- even when the player's live team is already spectator or changes.
        net.WriteBool(entry.Team=="monsters")
        net.Send(entry.Ply)
    end
    return true
end
