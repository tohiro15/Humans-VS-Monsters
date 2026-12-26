-- Server-authoritative map voting. Map changes are exclusively the round driver's job.
if not SERVER then return end
local round=HVM.Round
round.MapVote=round.MapVote or {}
local vote=round.MapVote
local STATE,CHOOSE="HVM.Round.VoteState","HVM.Round.VoteChoose"
util.AddNetworkString(STATE)
util.AddNetworkString(CHOOSE)

local function config()
    return (HVM.Config.Rounds or {}).Vote or {}
end
local function number(key,default,lo,hi)
    local n=tonumber(config()[key])
    if not n or n~=n then n=default end
    return math.max(lo,math.min(hi,n))
end
local function valid_map(name)
    return type(name)=="string" and #name>0 and #name<=64 and name:match("^[%w_%-]+$")~=nil
end
local function installed(name)
    return valid_map(name) and name:lower()~=string.lower(game.GetMap() or "")
        and file.Exists("maps/"..name..".bsp","GAME")
end
local function eligible(ply)
    return IsValid(ply) and ply:IsPlayer() and not ply:IsBot()
        and type(round.IsVoteEligible)=="function" and round.IsVoteEligible(ply)==true
end
local function mapvote_phase()
    return round.GetState().Phase=="mapvote"
end
local function clean_title(value,default,limit)
    if type(value)~="string" then return default end
    value=value:gsub("[%z\1-\31\127]"," "):match("^%s*(.-)%s*$")
    if value=="" then return default end
    local max=limit or 128
    if #value>max then
        while max>0 and value:byte(max+1) and value:byte(max+1)>=128 and value:byte(max+1)<192 do max=max-1 end
        value=value:sub(1,max)
    end
    return value~="" and value or default
end
local function integer(n)
    return type(n)=="number" and n>=0 and n<=65535 and n==math.floor(n)
end
local function choices(population)
    local files=file.Find(HVM.LuaRoot.."config/maps/*.lua","LUA") or {}
    local rows,seen={},{}
    for _,name in ipairs(files) do
        local map=type(name)=="string" and name:match("^([%w_%-]+)%.lua$")
        if installed(map) and not seen[map:lower()] then
            local ok,data=pcall(include,HVM.LuaRoot.."config/maps/"..name)
            if ok and type(data)=="table" and (data.Round==nil or type(data.Round)=="table") then
                local info=data.Round or {}
                local range=info.Population
                local min,max,recommended
                if type(range)=="table" then min,max,recommended=range.Min,range.Max,range.Recommended end
                -- Absent/malformed optional population data is neutral. It cannot
                -- outrank an explicitly fitting candidate or break the scan.
                local fit,distance=1,65536
                if integer(min) and integer(max) and min<=max then
                    fit=population>=min and population<=max and 0 or 2
                    distance=integer(recommended) and math.abs(population-recommended)
                        or math.min(math.abs(population-min),math.abs(population-max))
                elseif integer(recommended) then distance=math.abs(population-recommended) end
                rows[#rows+1]={Map=map,Title=clean_title(info.Title,map),fit=fit,distance=distance,Votes=0}
                seen[map:lower()]=true
            end
        end
    end
    table.sort(rows,function(a,b)
        if a.fit~=b.fit then return a.fit<b.fit end
        if a.distance~=b.distance then return a.distance<b.distance end
        return a.Map<b.Map
    end)
    local result={}
    for i=1,math.min(#rows,math.floor(number("MaxChoices",3,1,3))) do
        result[i]=rows[i]
    end
    return result
end
local function matching(ply,row)
    return IsValid(ply) and ply:IsPlayer() and ply:UserID()==row.uid
end
local function packet(ply,row,state,clear)
    if not matching(ply,row) then return end
    net.Start(STATE)
    net.WriteUInt(state.id,32)
    net.WriteFloat(clear and 0 or state.ends)
    net.WriteBool(not clear and state.allVoted==true)
    net.WriteUInt(clear and 0 or state.eligible,16)
    net.WriteUInt(clear and 0 or row.choice,2)
    net.WriteUInt(clear and 0 or #state.options,2)
    if not clear then
        for _,option in ipairs(state.options) do
            net.WriteString(option.Map);net.WriteString(option.Title);net.WriteUInt(option.Votes,16)
            local stamps=option.Stamps or {}
            net.WriteUInt(#stamps,8)
            for _,stamp in ipairs(stamps) do
                net.WriteString(stamp.SteamID64);net.WriteString(stamp.Name);net.WriteBool(stamp.Team=="monsters")
                net.WriteUInt(stamp.x,8);net.WriteUInt(stamp.y,8)
            end
        end
    end
    net.Send(ply)
end
local function recalculate(state)
    for _,option in ipairs(state.options) do option.Votes=0;option.Stamps={} end
    local count,cast=0,0
    local stamps={}
    for _,row in pairs(state.voters) do
        count=count+1
        if row.choice>0 then
            cast=cast+1
            state.options[row.choice].Votes=state.options[row.choice].Votes+1
            if row.steam and row.team and row.x and row.y then stamps[#stamps+1]=row end
        end
    end
    -- Stamp cap affects only visuals, never the authoritative vote totals.
    table.sort(stamps,function(a,b) if a.uid~=b.uid then return a.uid<b.uid end return a.steam<b.steam end)
    local seen,n={},0
    for _,row in ipairs(stamps) do
        if not seen[row.steam] then
            local out=state.options[row.choice].Stamps
            out[#out+1]={SteamID64=row.steam,Name=row.name,Team=row.team,x=row.x,y=row.y}
            seen[row.steam]=true;n=n+1
            if n==128 then break end
        end
    end
    state.eligible=count
    state.allVoted=count>0 and cast==count
    if state.allVoted then
        state.ends=math.min(state.ends,CurTime()+number("AllVotedSeconds",5,0,30))
    end
end
local function prune(state,disconnect)
    local changed=false
    for ply,row in pairs(state.voters) do
        if ply==disconnect or not matching(ply,row) or not eligible(ply) then
            packet(ply,row,state,true)
            state.voters[ply]=nil
            changed=true
        end
    end
    if changed then recalculate(state) end
    return changed
end
local function broadcast(state)
    for ply,row in pairs(state.voters) do packet(ply,row,state,false) end
end
function vote.Broadcast()
    local state=vote._State
    if not state then return end
    if not mapvote_phase() then vote.Cancel();return end
    prune(state)
    broadcast(state)
end
function vote.Cancel()
    local state=vote._State
    if not state then return end
    vote._State=nil
    for ply,row in pairs(state.voters) do packet(ply,row,state,true) end
end
function vote.GetEndsAt()
    return vote._State and vote._State.ends or 0
end
function vote.Begin(id,duration)
    if vote._State or type(id)~="number" or id~=math.floor(id) or id<1 or id>4294967295
        or vote._LastID==id then return false end
    if duration==nil then duration=number("Seconds",30,1,120) end
    if type(duration)~="number" or duration~=duration or duration<=0 or duration>120 then return false end
    local voters,population={},0
    for _,ply in ipairs(player.GetAll()) do
        if eligible(ply) and population<65535 then
            local id64=ply:SteamID64()
            local team=type(round.GetVoteTeam)=="function" and round.GetVoteTeam(ply) or nil
            local steam=type(id64)=="string" and #id64==17 and id64:match("^%d+$") and id64~="00000000000000000" and id64 or nil
            if team~="humans" and team~="monsters" then team=nil end
            voters[ply]={uid=ply:UserID(),choice=0,steam=steam,team=team,name=clean_title(ply:Nick(),"—",96)}
            population=population+1
        end
    end
    local options=choices(population)
    if #options==0 then return false end
    local state={id=id,ends=CurTime()+duration,options=options,voters=voters,eligible=population,allVoted=false}
    recalculate(state)
    vote._State=state
    vote._LastID=id
    -- Driver can commit mapvote phase after calling Begin; client retains the
    -- state until that shared phase appears. No choice or result before phase.
    broadcast(state)
    return true
end
function vote.Tick()
    local state=vote._State
    if not state then return nil end
    if not mapvote_phase() then vote.Cancel();return false end
    if prune(state) then broadcast(state) end
    if CurTime()<state.ends then return nil end
    local winner
    for _,option in ipairs(state.options) do
        if installed(option.Map) and (not winner or option.Votes>winner.Votes) then winner=option end
    end
    vote.Cancel()
    return winner and winner.Map or false
end

net.Receive(CHOOSE,function(len,ply)
    if len~=50 then return end
    local state=vote._State
    if not state or not mapvote_phase() or CurTime()>=state.ends then return end
    local id,index,x,y=net.ReadUInt(32),net.ReadUInt(2),net.ReadUInt(8),net.ReadUInt(8)
    if id~=state.id or index<1 or index>#state.options then return end
    local changed=prune(state)
    local row=state.voters[ply]
    local now=CurTime()
    if not row or now>=state.ends or (row.choice==index and row.x==x and row.y==y)
        or (row.last and now-row.last<number("SubmitCooldown",.2,0.05,2)) then
        if changed then broadcast(state) end
        return
    end
    row.last,row.choice,row.x,row.y=now,index,x,y
    recalculate(state)
    broadcast(state)
end)
hook.Add("PlayerDisconnected","HVM.Round.MapVote.Disconnect",function(ply)
    local state=vote._State
    if state and prune(state,ply) then broadcast(state) end
end)
-- The authoritative in-memory ballot and its original deadline survive
-- AutoRefresh. Replaced net/hook functions cannot create extra timers or votes.
