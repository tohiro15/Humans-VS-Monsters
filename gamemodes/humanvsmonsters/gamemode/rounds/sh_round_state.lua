-- HumanVsMonsters | Passive, versioned round snapshot shared by both realms.
-- Gameplay must not derive or start a round from this display contract.
HVM.Round=HVM.Round or {}
local round=HVM.Round
round.Phase={IDLE="idle",WARMUP="warmup",PREPARATION="preparation",ACTIVE="active",FINISHED="finished"}
round.StateKey="HVM.Round.State"
local phases={}
for _,phase in pairs(round.Phase) do phases[phase]=true end
function round.IsPhase(phase) return phases[phase]==true end

local function idle()
    return {Phase=round.Phase.IDLE,Round=0,EndsAt=0,HumanScore=0,MonsterScore=0,Revision=0}
end
function round.DefaultState() return idle() end

local function uint(value,max)
    return type(value)=="number" and value>=0 and value<=max and value==math.floor(value)
end
function round.IsValidState(state)
    return type(state)=="table" and round.IsPhase(state.Phase)
        and uint(state.Round,2147483647) and uint(state.Revision,2147483647)
        and uint(state.HumanScore,65535) and uint(state.MonsterScore,65535)
        and type(state.EndsAt)=="number" and state.EndsAt>=0 and state.EndsAt<math.huge
end

-- One global string provides atomic fields and automatic late-join
-- replication; no per-frame net messages or client-to-server receiver.
function round.Encode(state)
    if not round.IsValidState(state) then return end
    return string.format("1|%s|%d|%.3f|%d|%d|%d",state.Phase,state.Round,state.EndsAt,
        state.HumanScore,state.MonsterScore,state.Revision)
end
function round.Decode(value)
    if type(value)~="string" then return end
    local phase,number,ending,human,monster,revision=value:match("^1|(%a+)|(%d+)|(%d+%.%d+)|(%d+)|(%d+)|(%d+)$")
    if not phase then return end
    local state={Phase=phase,Round=tonumber(number),EndsAt=tonumber(ending),
        HumanScore=tonumber(human),MonsterScore=tonumber(monster),Revision=tonumber(revision)}
    if round.IsValidState(state) then return state end
end

local function copy(state)
    return {Phase=state.Phase,Round=state.Round,EndsAt=state.EndsAt,HumanScore=state.HumanScore,
        MonsterScore=state.MonsterScore,Revision=state.Revision}
end
local cachedWire,cachedState
local function read_state()
    if (HVM.Config.Rounds or {}).Enabled~=true then return idle() end
    if SERVER then return round._State or idle() end
    local wire=GetGlobalString(round.StateKey,"")
    if wire~=cachedWire or not cachedState then
        cachedWire=wire
        cachedState=round.Decode(wire) or idle()
    end
    return cachedState
end
-- Returned snapshots are copies, not mutable authoritative data.
function round.GetState() return copy(read_state()) end
function round.GetRemaining(state)
    state=state or read_state()
    if not round.IsValidState(state) or state.EndsAt==0 then return 0 end
    return math.max(0,state.EndsAt-CurTime())
end
