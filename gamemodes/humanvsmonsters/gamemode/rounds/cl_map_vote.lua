-- Client display contract; never predicts or authorizes a vote.
if not CLIENT then return end
local round=HVM.Round
round.MapVote=round.MapVote or {}
local vote=round.MapVote
local STATE,CHOOSE="HVM.Round.VoteState","HVM.Round.VoteChoose"
-- Keep the last server snapshot through AutoRefresh, including its original
-- deadline. Only a new packet changes counts/own choice.
local function valid_map(name)
    return type(name)=="string" and #name>0 and #name<=64 and name:match("^[%w_%-]+$")~=nil
end
net.Receive(STATE,function()
    local id,ends,all=net.ReadUInt(32),net.ReadFloat(),net.ReadBool()
    local eligible,own,count=net.ReadUInt(16),net.ReadUInt(2),net.ReadUInt(2)
    if count==0 then
        if vote._ClientState and vote._ClientState.VoteID==id then vote._ClientState=nil end
        return
    end
    if id<1 or type(ends)~="number" or ends~=ends or ends<=0 or ends>=math.huge
        or eligible<1 or own>count then return end
    local options,seen,stampIDs,total,stampTotal={},{},{},0,0
    local ownX,ownY
    local ply=LocalPlayer()
    local localID=IsValid(ply) and ply:SteamID64() or nil
    for i=1,count do
        local map,title,amount=net.ReadString(),net.ReadString(),net.ReadUInt(16)
        if not valid_map(map) or seen[map:lower()] or #title>128 or title=="" then return end
        local countStamps=net.ReadUInt(8)
        stampTotal=stampTotal+countStamps
        if countStamps>amount or stampTotal>128 then return end
        local stamps={}
        for n=1,countStamps do
            local steam,name=net.ReadString(),net.ReadString()
            local side=net.ReadBool() and "monsters" or "humans"
            local x,y=net.ReadUInt(8)/255,net.ReadUInt(8)/255
            if #steam~=17 or not steam:match("^%d+$") or steam=="00000000000000000"
                or stampIDs[steam] or #name>96 or name=="" then return end
            stampIDs[steam]=true
            stamps[n]={SteamID64=steam,Name=name,Team=side,X=x,Y=y}
            if steam==localID and i==own then ownX,ownY=x,y end
        end
        options[i]={Map=map,Title=title,Votes=amount,Stamps=stamps}
        seen[map:lower()]=true
        total=total+amount
    end
    if total>eligible or (all and total~=eligible) or (own>0 and options[own].Votes<1) then return end
    vote._ClientState={VoteID=id,EndsAt=ends,AllVoted=all,Eligible=eligible,OwnChoice=own,OwnX=ownX,OwnY=ownY,Options=options}
end)

function vote.GetState()
    local state=vote._ClientState
    if not state then return nil end
    local options={}
    for i,row in ipairs(state.Options) do
        local stamps={}
        for n,stamp in ipairs(row.Stamps or {}) do
            stamps[n]={SteamID64=stamp.SteamID64,Name=stamp.Name,Team=stamp.Team,X=stamp.X,Y=stamp.Y}
        end
        options[i]={Map=row.Map,Title=row.Title,Votes=row.Votes,Stamps=stamps}
    end
    return {VoteID=state.VoteID,EndsAt=state.EndsAt,AllVoted=state.AllVoted,
        Eligible=state.Eligible,OwnChoice=state.OwnChoice,OwnX=state.OwnX,OwnY=state.OwnY,Options=options}
end
function vote.Choose(index,x,y)
    local state=vote._ClientState
    if not state or round.GetState().Phase~="mapvote" or CurTime()>=state.EndsAt
        or type(index)~="number" or index~=math.floor(index) or index<1 or index>#state.Options then return false end
    x,y=x==nil and .5 or x,y==nil and .5 or y
    if type(x)~="number" or type(y)~="number" or x~=x or y~=y or math.abs(x)==math.huge or math.abs(y)==math.huge then return false end
    x=math.floor(math.max(0,math.min(1,x))*255+.5)
    y=math.floor(math.max(0,math.min(1,y))*255+.5)
    net.Start(CHOOSE)
    net.WriteUInt(state.VoteID,32)
    net.WriteUInt(index,2)
    net.WriteUInt(x,8);net.WriteUInt(y,8)
    net.SendToServer()
    return true
end
