-- Read-only view of the statistics cache. Never start storage operations
-- from the UI, including from the self-only console command.
local stats,storage=HVM.Stats,HVM.Storage
local identity=stats.Identity
local function clock()return SysTime()end

-- Private production F4 wire. READY=false never claims unloaded values are zero.
local REQUEST="HVM.Profile.RequestV1"
local SNAPSHOT="HVM.Profile.SnapshotV1"
util.AddNetworkString(REQUEST);util.AddNetworkString(SNAPSHOT)
local UINT=4294967295
local function uint(value)return math.min(UINT,storage.Normalize(value)) end
local function clean_text(value,max)
    value=tostring(value or ""):gsub("[%z\1-\31\127]"," ")
    if #value>max then
        local cut=max
        while cut>0 and value:byte(cut+1) and value:byte(cut+1)>=128 and value:byte(cut+1)<192 do cut=cut-1 end
        value=value:sub(1,cut)
    end
    if utf8 and utf8.len and not utf8.len(value) then return "" end
    return value
end
local function auth(ply)
    return type(ply.sam_get_nwvar)=="function" and ply:sam_get_nwvar("is_authed",false)==true
end
local function header(ply,id,base,omitTime)
    local authenticated=auth(ply)
    local rank=authenticated and type(ply.sam_getrank)=="function" and ply:sam_getrank()
        or type(ply.GetUserGroup)=="function" and ply:GetUserGroup() or ""
    local teamID=ply:Team()
    local cfg=HVM.Teams.GetConfig and HVM.Teams.GetConfig(teamID)
    local class=HVM.Classes and HVM.Classes.ForPlayer and HVM.Classes.ForPlayer(ply)
    if class and class.Team~=nil and class.Team~=teamID then class=nil end
    local playTime
    if not omitTime and authenticated and type(ply.sam_get_play_time)=="function" then
        local n=tonumber(ply:sam_get_play_time())
        if n and n==n and n>=0 and n<math.huge then playTime=uint(n) end
    end
    local effectiveXP=stats.EffectiveXP(base)
    local progression=effectiveXP and HVM.Progression and HVM.Progression.DescribeXP(effectiveXP)
    return {nickname=clean_text(ply:Nick(),96),rank=clean_text(rank,64),
        team=clean_text(cfg and cfg.Name or "Наблюдатель",64),className=clean_text(class and class.Name or "",96),
        steamID=clean_text(ply:SteamID(),32),steamID64=id,
        playSeconds=playTime or base and uint(base.play_seconds),xp=effectiveXP,level=progression and progression.level,
        levelXP=progression and progression.levelXP,nextLevelXP=progression and progression.nextLevelXP,maxLevel=progression and progression.maxLevel}
end
local function chance_for(ply,base)
    local chance=HVM.Round and HVM.Round.ProfileChance and HVM.Round.ProfileChance(ply)
    chance=type(chance)=="table" and chance or {}
    local state=chance.state
    if state~="estimate" and state~="assigned" then state="unavailable" end
    local percent=tonumber(chance.percent)
    if state~="estimate" or not percent or percent~=percent or percent<0 or percent>100 then
        percent=nil;if state=="estimate" then state="unavailable" end
    else percent=math.floor(percent*10+.5)/10 end
    -- The lottery uses session fairness when persistent history is missing.
    -- Display that authoritative weight's wait count beside an actual forecast.
    local wait=tonumber(chance.waitRounds)
    if state=="unavailable" then
        wait=base and math.max(0,base.role_opportunities-base.role_wait_reset_total)
    elseif not wait or wait~=wait or wait<0 or wait==math.huge then wait=nil end
    return {state=state,percent=percent,waitRounds=wait~=nil and uint(wait) or nil}
end
local function role_stats(base,prefix,starts)
    return {starts=uint(starts),won=uint(base[prefix.."_rounds_won"]),lost=uint(base[prefix.."_rounds_lost"]),
        drawn=uint(base[prefix.."_rounds_drawn"]),kills=uint(base[prefix.."_kills"]),deaths=uint(base[prefix.."_deaths"]),
        damage=uint(base[prefix.."_damage"]),points=uint(base[prefix.."_points"]),bestPoints=uint(base[prefix.."_best_points"])}
end
function stats.ProfileSnapshot(ply)
    local id=identity(ply)
    if not id then return end
    local base=stats.Cached(id)
    local result={v=1,ready=base~=nil,profile=header(ply,id,base),chance=chance_for(ply,base)}
    if base then
        local monster=role_stats(base,"monster",base.role_monster_hunts)
        local human=role_stats(base,"human",math.max(0,base.role_opportunities-base.role_monster_hunts))
        human.propsBuilt=uint(base.human_props_built);human.repairs=uint(base.human_repairs_hp)
        human.revives=uint(base.human_revives);human.healed=uint(base.human_healing_hp);human.survived=uint(base.human_survived_rounds)
        monster.propsDestroyed=uint(base.monster_props_destroyed)
        result.human,result.monster=human,monster
        result.overall={kills=uint(base.kills),deaths=uint(base.deaths),damage=uint(human.damage+monster.damage),
            points=uint(human.points+monster.points),bestPoints=math.max(human.bestPoints,monster.bestPoints),
            rounds={won=uint(human.won+monster.won),lost=uint(human.lost+monster.lost),drawn=uint(human.drawn+monster.drawn)},
            matches={won=uint(base.matches_won),lost=uint(base.matches_lost),drawn=uint(base.matches_drawn)}}
    end
    return result
end
local function send_profile(ply,record)
    if record.Player~=ply then return false end
    local payload=stats.ProfileSnapshot(ply)
    if not payload then return false end
    stats.ProfileRevision=(stats.ProfileRevision or 0)%UINT+1
    payload.revision=stats.ProfileRevision
    local json=util.TableToJSON(payload)
    if type(json)~="string" or #json<1 or #json>8192 then return false end
    net.Start(SNAPSHOT);net.WriteUInt(#json,16);net.WriteData(json,#json);net.Send(ply)
    record.ProfileDirty=false;record.ProfileSentAt=clock()
    return true
end
net.Receive(REQUEST,function(length,ply)
    if length~=0 then return end
    local id=identity(ply);local record=id and stats.Records[id]
    if not record or record.Player~=ply or (record.NextProfileRequest or 0)>clock() then return end
    record.NextProfileRequest=clock()+1
    send_profile(ply,record)
end)
-- At most one private update per dirty identity per second. Header/forecast
-- changes are detected without SQL; playtime refreshes on its own slower clock.
timer.Create("HVM.Stats.Profile",1,0,function()
    local at=clock()
    for id,record in pairs(stats.Records) do
        local ply=record.Player
        if identity(ply)==id then
            local h=header(ply,id,nil,true);local c=chance_for(ply,nil)
            local key=table.concat({h.nickname,h.rank,h.team,h.className,h.steamID,c.state,tostring(c.percent),tostring(c.waitRounds)},"\0")
            if record.ProfileKey~=key then record.ProfileDirty=true;record.ProfileKey=key end
            if record.ProfileDirty or at-(record.ProfileSentAt or -100)>=45 then send_profile(ply,record) end
        end
    end
end)

-- Retain the old self-only console summary, but never hit SQLite on demand.
function stats.Show(ply)
    local id=identity(ply)
    if not id then return end
    local record=stats.Records[id]
    if not record or record.Player~=ply or (record.NextStatsRequest or 0)>clock() then return end
    record.NextStatsRequest=clock()+2
    local base=stats.Cached(id)
    if not base then ply:ChatPrint("Статистика временно недоступна.");return end
    local chance=chance_for(ply,base)
    local probability=chance.percent and tostring(chance.percent).."%" or "пока недоступен"
    ply:ChatPrint("Опыт: "..stats.EffectiveXP(base).." XP | Раундов без монстра: "..(chance.waitRounds or 0).." | Прогноз следующего раунда: "..probability)
end
concommand.Add("hvm_stats",function(ply) stats.Show(ply) end)
