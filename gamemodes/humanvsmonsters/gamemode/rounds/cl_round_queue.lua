-- Client adapter: future-round intentions only. State comes exclusively from
-- the server; no predicted position, no team/camera/spawn mutation.
if not CLIENT then return end
local round=HVM.Round
round.Queue=round.Queue or {}
local queue=round.Queue
local REQUEST,STATE="HVM.Round.QueueRequest","HVM.Round.QueueState"
local current=queue._ClientState or {Enabled=false,Position=0,Total=0,Team=0,ClassID="",Loadout={},Status="",Open=false}
local function copy(xs)
    local result={}
    for i,v in ipairs(xs or {}) do result[i]=v end
    return result
end
function queue.GetState()
    return {Enabled=current.Enabled,Position=current.Position,Total=current.Total,Team=current.Team,
        ClassID=current.ClassID,Loadout=copy(current.Loadout),Status=current.Status,Open=current.Open}
end
net.Receive(STATE,function()
    local open,manifest=net.ReadBool(),net.ReadBool()
    if manifest then HVM.Classes.ReadManifest() end
    local nextState={Open=open,Enabled=net.ReadBool(),Position=net.ReadUInt(16),Total=net.ReadUInt(16),
        Team=net.ReadUInt(8),ClassID=net.ReadString(),Loadout={}}
    local count=net.ReadUInt(3)
    if count>3 or #nextState.ClassID>32 or nextState.Position>nextState.Total then return end
    for i=1,count do
        local id=net.ReadString()
        if #id>32 then return end
        nextState.Loadout[i]=id
    end
    nextState.Status=net.ReadString()
    if #nextState.Status>256 or nextState.Team~=0 and nextState.Team~=HVM.Constants.Team.HUMANS
        and nextState.Team~=HVM.Constants.Team.MONSTERS then return end
    current=nextState;queue._ClientState=current
    hook.Run("HVM.Round.QueueState",queue.GetState(),open and nextState.Enabled)
end)
local function send(op)
    net.Start(REQUEST);net.WriteUInt(op,2);net.SendToServer()
    return true
end
function queue.Request() return send(0) end
function queue.Open() return send(3) end
function queue.Cancel() return send(1) end
queue.Clear=queue.Cancel
function queue.SetIntent(teamID,classID,choices)
    choices=choices or {}
    if teamID~=HVM.Constants.Team.HUMANS and teamID~=HVM.Constants.Team.MONSTERS
        or type(classID)~="string" or #classID<1 or #classID>32 or not classID:match("^[%w_]+$")
        or type(choices)~="table" or #choices>3 then return false end
    for _,id in ipairs(choices) do if type(id)~="string" or #id>32 then return false end end
    net.Start(REQUEST);net.WriteUInt(2,2);net.WriteUInt(teamID,8);net.WriteString(classID)
    net.WriteUInt(#choices,3)
    for _,id in ipairs(choices) do net.WriteString(id) end
    net.SendToServer()
    return true
end
