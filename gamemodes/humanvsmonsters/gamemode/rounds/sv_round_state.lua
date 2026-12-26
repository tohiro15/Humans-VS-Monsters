-- HumanVsMonsters | Server-only atomic state; sv_round_driver owns transitions.
local round=HVM.Round
local phase=round.Phase
local function enabled() return (HVM.Config.Rounds or {}).Enabled==true end
local function publish(state)
    if not round.IsValidState(state) then return false,"invalid state" end
    local wire=round.Encode(state)
    round._State=state
    if wire~=round._Wire then
        round._Wire=wire
        SetGlobalString(round.StateKey,wire)
    end
    return true
end
local function revision(state)
    return (state.Revision+1)%2147483648
end
local function update(state,changes)
    local nextState={Phase=state.Phase,Round=state.Round,EndsAt=state.EndsAt,
        HumanScore=state.HumanScore,MonsterScore=state.MonsterScore,Revision=revision(state),PlannedRounds=state.PlannedRounds or 0,PrepStage=round.GetPreparationStage(state)}
    for key,value in pairs(changes) do nextState[key]=value end
    if nextState.Phase~=phase.PREPARATION then nextState.PrepStage="none" end
    return publish(nextState)
end
local function deadline(nextPhase,duration)
    if nextPhase==phase.IDLE then return 0 end
    if duration==nil then duration=(HVM.Config.Rounds.PhaseSeconds or {})[nextPhase] or 0 end
    if type(duration)~="number" or duration~=duration or duration<0 or duration>86400 then return end
    return duration==0 and 0 or CurTime()+duration
end
local allowed={
    [phase.WARMUP]=phase.PREPARATION,
    [phase.PREPARATION]=phase.ACTIVE,
    [phase.ACTIVE]=phase.FINISHED,
    [phase.FINISHED]=phase.MAPVOTE,
}
-- AutoRefresh keeps an already-enabled state; disabled mode always starts
-- idle. No timer, spawn, team switch, scoring hook, or client command exists.
local state=round._State
if not enabled() or not round.IsValidState(state) then state=round.DefaultState() end
publish(state)

function round.Begin(duration,keepScores)
    if not enabled() then return false,"rounds disabled" end
    local current=round._State
    if current.Phase~=phase.IDLE and current.Phase~=phase.FINISHED then return false,"round already in progress" end
    local ends=deadline(phase.WARMUP,duration)
    if ends==nil or current.Round>=2147483647 then return false,"invalid duration or round number" end
    return update(current,{Phase=phase.WARMUP,Round=current.Round+1,EndsAt=ends,
        HumanScore=keepScores and current.HumanScore or 0,MonsterScore=keepScores and current.MonsterScore or 0})
end

function round.SetPhase(nextPhase,duration,stage)
    if not enabled() then return false,"rounds disabled" end
    local current=round._State
    if not round.IsPhase(nextPhase) or allowed[current.Phase]~=nextPhase then return false,"invalid phase transition" end
    local ends=deadline(nextPhase,duration)
    if ends==nil then return false,"invalid duration" end
    -- A deadline is a display contract only. This module never advances when
    -- it expires; a later rules module explicitly selects the next phase.
    if nextPhase==phase.PREPARATION and stage and not round.IsPreparationStage(stage) then return false,"invalid preparation stage" end
    return update(current,{Phase=nextPhase,EndsAt=ends,PrepStage=nextPhase==phase.PREPARATION and (stage or "grace") or "none"})
end

-- Stage and deadline are one published revision. Only forward transitions
-- are accepted; a duplicate identical request is harmless.
function round.SetPreparationStage(stage,endsAt)
    if not enabled() then return false end
    local current=round._State
    if current.Phase~=phase.PREPARATION or not round.IsPreparationStage(stage) or type(endsAt)~="number" or endsAt~=endsAt or endsAt<0 or endsAt>=math.huge then return false end
    local prior=round.GetPreparationStage(current)
    if prior==stage then return round.SetDeadline(endsAt) end
    if ({selection="setup",setup="reveal",reveal="grace",grace="release"})[prior]~=stage then return false end
    return update(current,{PrepStage=stage,EndsAt=endsAt})
end

-- The outcome, score and timer are one authoritative finish revision.
-- The result packet can be sent against that exact snapshot immediately;
-- no transient ACTIVE/updated-score frame is published.
function round.Finish(duration,human,monster,planned)
    if not enabled() then return false,"rounds disabled" end
    local current=round._State
    if current.Phase~=phase.ACTIVE then return false,"round is not active" end
    local ends=deadline(phase.FINISHED,duration)
    if ends==nil or human==nil or monster==nil then return false,"invalid result" end
    if planned==nil then planned=current.PlannedRounds or 0 end
    return update(current,{Phase=phase.FINISHED,EndsAt=ends,HumanScore=human,MonsterScore=monster,PlannedRounds=planned})
end

function round.SetScores(human,monster)
    if not enabled() then return false,"rounds disabled" end
    local current=round._State
    if current.Phase~=phase.ACTIVE then return false,"round is not active" end
    if current.HumanScore==human and current.MonsterScore==monster then return true end
    if human==nil or monster==nil then return false,"invalid score" end
    return update(current,{HumanScore=human,MonsterScore=monster})
end

-- Driver may shorten/establish a deadline without changing phase.
function round.SetPlannedRounds(value)
    if not enabled() then return false end
    local state=round._State
    if state.PlannedRounds==value then return true end
    return update(state,{PlannedRounds=value})
end
function round.SetDeadline(endsAt)
    if not enabled() then return false end
    local current=round._State
    if current.Phase==phase.IDLE or type(endsAt)~="number" or endsAt~=endsAt or endsAt<0 or endsAt>=math.huge then return false end
    if current.EndsAt==endsAt then return true end
    return update(current,{EndsAt=endsAt})
end
function round.CancelStart()
    if not enabled() then return false end
    local current=round._State
    if current.Phase~=phase.WARMUP and current.Phase~=phase.PREPARATION then return false end
    return update(current,{Phase=phase.IDLE,Round=math.max(0,current.Round-1),EndsAt=0})
end
function round.Reset(keepScores)
    if not enabled() then return false,"rounds disabled" end
    local current=round._State
    return update(current,{Phase=phase.IDLE,EndsAt=0,HumanScore=keepScores and current.HumanScore or 0,
        MonsterScore=keepScores and current.MonsterScore or 0})
end
function round.ResetMapCounters()
    if not enabled() then return false end
    return update(round._State,{Phase=phase.IDLE,Round=0,EndsAt=0,HumanScore=0,MonsterScore=0,PlannedRounds=0})
end
-- Explicit disabling/recovery may publish idle even when the edited config
-- no longer enables gameplay. Never keep a stale live deadline on clients.
function round.PublishIdle()
    local current=round._State or round.DefaultState()
    return update(current,{Phase=phase.IDLE,Round=0,EndsAt=0,HumanScore=0,MonsterScore=0,PlannedRounds=0})
end
