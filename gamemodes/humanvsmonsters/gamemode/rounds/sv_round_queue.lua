-- Server-authoritative future-round class/team intents. No client packet can
-- spawn a player; only ApplyBoundary from the round driver can commit them.
if not SERVER then return end
local round=HVM.Round
round.Queue=round.Queue or {}
local queue=round.Queue
local REQUEST,STATE="HVM.Round.QueueRequest","HVM.Round.QueueState"
util.AddNetworkString(REQUEST);util.AddNetworkString(STATE)
local HUMAN,MONSTER=HVM.Constants.Team.HUMANS,HVM.Constants.Team.MONSTERS
queue._State=queue._State or {intents={},viewers={},status={},cooldown={},played={},humanRoles={},seq=0}
local state=queue._State
local function seq() state.seq=state.seq+1;return state.seq end
local function valid(ply)
    return IsValid(ply) and ply:IsPlayer()
end
local function same(ply,row)
    return valid(ply) and row and ply:UserID()==row.uid
end
local function duty(ply)
    return HVM.Teams.IsAdministrativeTeam(ply:Team()) or ply.HVM_DutyRestrictedReturn
        or HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant(ply)
end
local function enabled(ply)
    return round.IsDriving and round.IsDriving() and valid(ply) and not ply:IsBot() and not duty(ply)
end
local function editable()
    local phase=round.GetState().Phase
    return phase=="idle" or phase=="warmup" or phase=="active" or phase=="preparation" or phase=="finished"
end
function queue.CanIntent(ply) return enabled(ply) and not ply.HVM_PendingSelection and editable() end
local function copy(xs)
    local result={}
    for i,v in ipairs(xs or {}) do result[i]=v end
    return result
end
local function role(teamID,classID,choices)
    if teamID~=HUMAN and teamID~=MONSTER or type(classID)~="string" or #classID>32
        or not classID:match("^[%w_]+$") or type(choices)~="table" or #choices>3 then return end
    for _,id in ipairs(choices) do if type(id)~="string" or #id>32 then return end end
    local side=HVM.Teams.GetConfig(teamID)
    local class=HVM.Classes.Get(classID)
    if not side or side.Joinable==false or side.IsAdministrative
        or not class or class.Team~=teamID or not HVM.Classes.IsAvailable(class) then return end
    local loadout=HVM.Classes.ValidateLoadout(class,choices)
    if not loadout or #loadout>3 then return end
    for _,id in ipairs(loadout) do if type(id)~="string" or #id>32 then return end end
    return {team=teamID,class=classID,loadout=copy(loadout)}
end
local function status(ply,reason)
    if valid(ply) then state.status[ply]={uid=ply:UserID(),text=reason} end
end
local function prune()
    for ply,row in pairs(state.intents) do
        if not same(ply,row) or not enabled(ply) then state.intents[ply]=nil end
    end
    for _,map in ipairs({state.viewers,state.status,state.cooldown,state.played,state.humanRoles}) do
        for ply,row in pairs(map) do if not same(ply,row) then map[ply]=nil end end
    end
end
local function waiting()
    local rows={}
    for ply,row in pairs(state.intents) do
        if same(ply,row) and enabled(ply) and row.team==MONSTER and ply:Team()~=MONSTER and not ply.HVM_PendingSelection then
            rows[#rows+1]={ply=ply,row=row}
        end
    end
    table.sort(rows,function(a,b)return a.row.seq<b.row.seq end)
    return rows
end
function queue.HasWaitingMonster()
    local phase=round.GetState().Phase
    local boundary=(phase=="idle" or phase=="warmup") and state.boundary or nil
    for ply,row in pairs(state.intents) do
        -- A failed attempt keeps its FIFO age for the next boundary, but
        -- must not block all native selection/bots in the current one.
        if same(ply,row) and queue.CanIntent(ply) and row.team==MONSTER and ply:Team()~=MONSTER
            and (not boundary or row.lastAttempt~=boundary.token and row.deferToken~=boundary.token
                and (not boundary.attempted or boundary.attempted[ply]~=ply:UserID()))
            and role(row.team,row.class,row.loadout) then return true end
    end
    return false
end
function queue.GetState(ply,rows,positions)
    rows=rows or waiting()
    local row=state.intents[ply]
    if not same(ply,row) then row=nil end
    local position=positions and positions[ply] or 0
    if not positions then
        for i,entry in ipairs(rows) do if entry.ply==ply then position=i;break end end
    end
    local msg=state.status[ply]
    return {Enabled=enabled(ply)==true,Position=position,Total=#rows,
        Team=row and row.team or 0,ClassID=row and row.class or "",Loadout=row and copy(row.loadout) or {},
        Status=same(ply,msg) and msg.text or ""}
end
local function send(ply,open,manifest,force,rows,positions)
    if not valid(ply) or ply:IsBot() then return end
    local data=queue.GetState(ply,rows,positions)
    local watcher=state.viewers[ply]
    if not same(ply,watcher) then watcher={uid=ply:UserID()};state.viewers[ply]=watcher end
    local signature=table.concat({data.Enabled and "1" or "0",data.Position,data.Total,data.Team,
        data.ClassID,table.concat(data.Loadout,"\n"),data.Status},"|")
    if not force and not open and not manifest and watcher.signature==signature then return end
    watcher.signature=signature
    net.Start(STATE);net.WriteBool(open==true);net.WriteBool(manifest==true)
    if manifest then HVM.Classes.WriteManifest() end
    net.WriteBool(data.Enabled);net.WriteUInt(math.min(65535,data.Position),16);net.WriteUInt(math.min(65535,data.Total),16)
    net.WriteUInt(data.Team,8);net.WriteString(data.ClassID);net.WriteUInt(#data.Loadout,3)
    for _,choice in ipairs(data.Loadout) do net.WriteString(choice) end
    net.WriteString(data.Status);net.Send(ply)
end
function queue.Broadcast()
    prune()
    local rows=waiting()
    local positions={}
    for i,entry in ipairs(rows) do positions[entry.ply]=i end
    for ply in pairs(state.viewers) do send(ply,false,false,false,rows,positions) end
end
function queue.Open(ply)
    if not queue.CanIntent(ply) then return false end
    prune();send(ply,true,true,true)
    return true
end
function queue.SetIntent(ply,teamID,classID,choices)
    if not queue.CanIntent(ply) then return false end
    local desired=role(teamID,classID,choices or {})
    if not desired then status(ply,"Класс или способности недоступны.");send(ply,false,false,true);return false end
    local old=state.intents[ply]
    desired.uid=ply:UserID()
    -- Editing a monster request preserves its FIFO age; a role change/cancel
    -- creates a new position, never a way to jump ahead.
    desired.seq=same(ply,old) and old.team==MONSTER and desired.team==MONSTER and old.seq or seq()
    if same(ply,old) and old.team==desired.team then
        desired.lastAttempt=old.lastAttempt;desired.deferToken=old.deferToken
    end
    state.intents[ply]=desired
    status(ply,teamID==MONSTER and ply:Team()~=MONSTER and "Вы в очереди монстров."
        or "Выбор сохранён до следующего этапа на этой карте.")
    send(ply,false,false,true);queue.Broadcast()
    return true
end
function queue.CancelIntent(ply)
    if not queue.CanIntent(ply) then return false end
    state.intents[ply]=nil
    status(ply,"Выбор отменён.");send(ply,false,false,true);queue.Broadcast()
    return true
end
-- Current legal human role retained as a fallback if a monster rotates out.
function queue.RememberHuman(ply)
    if not valid(ply) or ply:Team()~=HUMAN or not ply.HVM_HasChosenTeam or ply.HVM_PendingSelection then return end
    local old=role(HUMAN,ply.HVM_ClassID,ply.HVM_AbilityLoadout or {})
    if old then old.uid=ply:UserID();state.humanRoles[ply]=old end
end
local function fallback(ply)
    local old=state.humanRoles[ply]
    if same(ply,old) then
        local desired=role(HUMAN,old.class,old.loadout)
        if desired then return desired end
    end
    local class=HVM.Classes.Default(HUMAN)
    return class and role(HUMAN,class.ID,{})
end
local function observe_roster()
    local connected=player.GetAll()
    table.sort(connected,function(a,b)return a:UserID()<b:UserID() end)
    for _,ply in ipairs(connected) do
        if valid(ply) and not duty(ply) then
            if ply:Team()==MONSTER and not ply.HVM_PendingSelection then
                if not same(ply,state.played[ply]) then state.played[ply]={uid=ply:UserID(),seq=seq()} end
            elseif ply:Team()==HUMAN and not ply.HVM_PendingSelection then
                state.played[ply]=nil
                queue.RememberHuman(ply)
            end
        end
    end
end
local function role_matches(ply,desired)
    if not valid(ply) or ply:Team()~=desired.team or ply.HVM_ClassID~=desired.class
        or ply.HVM_HasChosenTeam~=true or ply.HVM_PendingSelection then return false end
    local actual=ply.HVM_ActiveAbilities or ply.HVM_AbilityLoadout
    if type(actual)~="table" or #actual~=#desired.loadout then return false end
    for i,value in ipairs(desired.loadout) do if actual[i]~=value then return false end end
    return true
end
function queue.OnSelectionSettled(ply,ticket,ok)
    if state.inflight~=ticket or ticket.ply~=ply then return end
    state.inflight=nil
    if not same(ply,ticket) then queue.Broadcast();return end
    local row=state.intents[ply]
    local committed=ok==true and role_matches(ply,ticket.desired) and not duty(ply)
    if committed then
        if ticket.kind=="rotate" then
            if state.boundary and state.boundary.token==ticket.token then
                state.boundary.replacement={ply=ply,uid=ticket.uid,desired=ticket.priorMonster}
            end
            state.played[ply]=nil
            queue.RememberHuman(ply)
            if ticket.requeue and enabled(ply) then
                local old=ticket.requeue
                old.seq=seq();old.deferToken=ticket.token;old.lastAttempt=nil
                state.intents[ply]=old
                status(ply,"Место монстра передано; ваше желание остаться перенесено в конец очереди.")
            else status(ply,"Место монстра передано следующему игроку.") end
            if not ply:IsBot() then
                ply:ChatPrint(ticket.requeue and "Место монстра передано. Вы снова в конце очереди."
                    or "Место монстра передано следующему игроку в очереди.")
                send(ply,false,false,true)
            end
        elseif ticket.kind=="restore" then
            state.played[ply]={uid=ply:UserID(),seq=seq()}
            if state.boundary and state.boundary.token==ticket.token then
                state.boundary.replacement=nil;state.boundary.protected[ply]=ply:UserID()
            end
            status(ply,"Не удалось передать слот; прежний монстр восстановлен.")
        else
            if row==ticket.row then state.intents[ply]=nil end
            if ticket.kind=="admit" then
                state.played[ply]={uid=ply:UserID(),seq=seq()}
                if state.boundary and state.boundary.token==ticket.token then
                    state.boundary.replacement=nil;state.boundary.protected[ply]=ply:UserID()
                end
            end
            if ticket.desired.team==HUMAN then state.played[ply]=nil;queue.RememberHuman(ply) end
            status(ply,"Выбранный класс применён.")
        end
    else
        if ticket.kind=="restore" and state.boundary and state.boundary.token==ticket.token then
            state.boundary.replacement=nil
        end
        if ticket.kind=="rotate" and ticket.requeue and enabled(ply) then
            ticket.requeue.lastAttempt=ticket.token
            state.intents[ply]=ticket.requeue
        end
        status(ply,"Не удалось применить выбор; повторная попытка на следующей границе раунда.")
    end
    queue.Broadcast()
end
local function start(ply,desired,row,kind,boundary)
    if not valid(ply) or duty(ply) or ply.HVM_PendingSelection or not round.CanChoose(ply) then return false end
    local ticket={uid=ply:UserID(),ply=ply,desired=desired,row=row,kind=kind,token=boundary.token,started=CurTime()}
    boundary.attempted[ply]=ply:UserID()
    if kind=="rotate" then
        ticket.priorMonster=role(MONSTER,ply.HVM_ClassID,ply.HVM_AbilityLoadout or {})
        if not ticket.priorMonster then return false end
        boundary.evicted[ply]=ply:UserID()
        if row and row.team==MONSTER then ticket.requeue=row;state.intents[ply]=nil end
    elseif row then row.lastAttempt=boundary.token end
    queue.RememberHuman(ply)
    state.inflight=ticket
    status(ply,"Применяется выбор…")
    local called,ok=pcall(HVM.Teams.ApplyQueuedSelection,ply,desired.team,desired.class,desired.loadout,ticket)
    if not called or not ok then
        if state.inflight==ticket and ply.HVM_PendingSelection and ply.HVM_PendingSelection.queueTicket==ticket then
            pcall(HVM.Teams.FailPendingSelection,ply,ply.HVM_PendingSelection,"Не удалось применить выбор.")
        end
        if state.inflight==ticket then queue.OnSelectionSettled(ply,ticket,false) end
    end
    queue.Broadcast()
    return true
end
local function current_inflight()
    local ticket=state.inflight
    if not ticket then return false end
    local ply=ticket.ply
    if not same(ply,ticket) or duty(ply) then
        queue.OnSelectionSettled(ply,ticket,false);return false
    end
    local pending=ply.HVM_PendingSelection
    if not pending or pending.queueTicket~=ticket then
        -- Native selector must settle exact tickets. Never infer success from
        -- a loose matching team that may be from another transaction.
        queue.OnSelectionSettled(ply,ticket,false);return false
    end
    local timeout=math.max(1,math.min(30,tonumber((HVM.Config.Rounds or {}).SpawnTimeout) or 6))
    if CurTime()>=ticket.started+timeout and round.CanChoose(ply) then
        local ok=pcall(HVM.Teams.FailPendingSelection,ply,pending,"Истекло время выбора.")
        if state.inflight==ticket then queue.OnSelectionSettled(ply,ticket,false) end
        if not ok then HVM.Log.Warn("[Round Queue] Failed pending rollback.") end
        return false
    end
    return true
end
local function eligible_intents(boundary)
    local result={}
    for ply,row in pairs(state.intents) do
        if same(ply,row) and queue.CanIntent(ply) and round.CanChoose(ply)
            and row.lastAttempt~=boundary.token and row.deferToken~=boundary.token
            and boundary.attempted[ply]~=ply:UserID() then
            local desired=role(row.team,row.class,row.loadout)
            if desired then result[#result+1]={ply=ply,row=row,desired=desired}
            else
                state.intents[ply]=nil
                status(ply,"Сохранённый класс больше недоступен.")
            end
        end
    end
    table.sort(result,function(a,b)return a.row.seq<b.row.seq end)
    return result
end
local function rotation_victim(boundary)
    local choices={}
    for _,ply in ipairs(player.GetAll()) do
        if valid(ply) and not duty(ply) and ply:Team()==MONSTER and ply.HVM_HasChosenTeam==true
            and not ply.HVM_PendingSelection and round.CanChoose(ply)
            and boundary.evicted[ply]~=ply:UserID() and boundary.protected[ply]~=ply:UserID()
            and boundary.attempted[ply]~=ply:UserID() then
            local desired=fallback(ply)
            if desired and role(MONSTER,ply.HVM_ClassID,ply.HVM_AbilityLoadout or {})
                and HVM.Teams.CanJoin(ply,HUMAN) then
                local played=state.played[ply]
                choices[#choices+1]={ply=ply,desired=desired,age=played and played.seq or 0}
            end
        end
    end
    table.sort(choices,function(a,b)
        if a.ply:IsBot()~=b.ply:IsBot() then return a.ply:IsBot() end
        if a.age~=b.age then return a.age<b.age end
        return a.ply:UserID()<b.ply:UserID()
    end)
    return choices[1]
end
function queue.IsApplying() return state.inflight~=nil end
function queue.ApplyBoundary(token,allowRotation)
    if not round.IsDriving() then
        -- Disabling rounds must also release exact deferred selection tickets.
        local ticket=state.inflight
        if ticket then
            local ply=ticket.ply
            local pending=same(ply,ticket) and ply.HVM_PendingSelection
            if pending and pending.queueTicket==ticket and not duty(ply) then
                local ok=pcall(HVM.Teams.FailPendingSelection,ply,pending,"Раунды отключены.")
                if not ok then HVM.Log.Warn("[Round Queue] Failed disabled rollback.") end
            end
            state.inflight=nil
        end
        if next(state.intents) or next(state.status) or state.boundary then
            state.intents={};state.status={};state.boundary=nil;queue.Broadcast()
        end
        return false
    end
    local phase=round.GetState().Phase
    if phase~="idle" and phase~="warmup" or token==nil then return false end
    prune()
    if current_inflight() then return true end
    if not state.boundary or state.boundary.token~=token then
        state.boundary={token=token,evicted={},protected={},attempted={},allowRotation=allowRotation==true}
        observe_roster()
        queue.Broadcast()
    elseif allowRotation then state.boundary.allowRotation=true end
    local boundary=state.boundary
    boundary.attempted=boundary.attempted or {} -- partial reload migration
    if not next(state.intents) and not boundary.replacement then return false end
    local entries=eligible_intents(boundary)
    -- Explicit human requests release slots before any involuntary rotation.
    for _,entry in ipairs(entries) do
        if entry.desired.team==HUMAN and start(entry.ply,entry.desired,entry.row,"change",boundary) then return true end
    end
    for _,entry in ipairs(entries) do
        if entry.desired.team==MONSTER and entry.ply:Team()~=MONSTER then
            local occupied=HVM.Teams.GetMonsterCount()
            local limit=math.floor(HVM.Teams.GetMonsterSlotLimit())
            if occupied<limit and HVM.Teams.CanJoin(entry.ply,MONSTER) then
                if start(entry.ply,entry.desired,entry.row,"admit",boundary) then return true end
            elseif boundary.allowRotation and occupied==limit then
                -- Only one occupant replaced to admit a real eligible waiter.
                -- If actual occupancy exceeds configured capacity, do not
                -- generate extra evictions just to create a replacement slot.
                local victim=rotation_victim(boundary)
                if victim and start(victim.ply,victim.desired,state.intents[victim.ply],"rotate",boundary) then return true end
            end
            break -- FIFO; no eligible later requester can overtake this one
        end
    end
    -- A rotation is provisional until another monster actually commits.
    -- If every attempted admission failed, restore the former occupant
    -- once (never recursively rotate): otherwise the last monster could
    -- disappear and no future round could open a new boundary.
    local reserve=boundary.replacement
    if reserve then
        boundary.replacement=nil -- consumes the single reversal attempt
        local ply=reserve.ply
        if same(ply,reserve) and not duty(ply) and ply:Team()==HUMAN
            and not ply.HVM_PendingSelection and HVM.Teams.CanJoin(ply,MONSTER) then
            local current=state.intents[ply]
            local old=reserve.desired
            local desired=old and role(MONSTER,old.class,old.loadout)
            if not desired then
                local class=HVM.Classes.Default(MONSTER)
                desired=class and role(MONSTER,class.ID,{})
            end
            if desired and not (current and current.team==HUMAN)
                and start(ply,desired,nil,"restore",boundary) then return true end
        end
    end
    -- A monster who was not rotated may retain or change their existing role.
    for _,entry in ipairs(entries) do
        if entry.desired.team==MONSTER and entry.ply:Team()==MONSTER
            and start(entry.ply,entry.desired,entry.row,"change",boundary) then return true end
    end
    return false
end

timer.Create("HVM.Round.QueueState",1,0,queue.Broadcast)
net.Receive(REQUEST,function(len,ply)
    if not enabled(ply) or len<2 or len>1069 then return end
    local prior=state.cooldown[ply]
    if same(ply,prior) and CurTime()-prior.at<.3 then return end
    state.cooldown[ply]={uid=ply:UserID(),at=CurTime()}
    local op=net.ReadUInt(2)
    if op==0 and len==2 then prune();send(ply,false,false,true)
    elseif op==1 and len==2 then queue.CancelIntent(ply)
    elseif op==3 and len==2 then queue.Open(ply)
    elseif op==2 and len>=21 then
        local teamID,classID,count=net.ReadUInt(8),net.ReadString(),net.ReadUInt(3)
        if #classID>32 or count>3 then return end
        local expected=2+8+(#classID+1)*8+3
        local choices={}
        for i=1,count do
            local id=net.ReadString()
            if #id>32 then return end
            choices[i]=id;expected=expected+(#id+1)*8
        end
        if expected==len then queue.SetIntent(ply,teamID,classID,choices) end
    end
end)
hook.Add("PlayerDisconnected","HVM.Round.QueueDisconnect",function(ply)
    for _,map in ipairs({state.intents,state.viewers,state.status,state.cooldown,state.played,state.humanRoles}) do map[ply]=nil end
    if state.inflight and state.inflight.ply==ply then state.inflight=nil end
    queue.Broadcast()
end)
hook.Add("OnPlayerChangedTeam","HVM.Round.QueueTeam",function(ply,old,new)
    -- The current transaction may emit a team event before actual spawn.
    if valid(ply) and duty(ply) then state.intents[ply]=nil end
    queue.Broadcast()
end)
HVM.Events.Add("PlayerJoinedTeam","HVM.Round.QueueRoster",function(ply,new,old)
    if not valid(ply) then return end
    if new==MONSTER and new~=old then
        state.played[ply]={uid=ply:UserID(),seq=seq()}
        if state.boundary then state.boundary.protected[ply]=ply:UserID() end
    elseif new==HUMAN then
        state.played[ply]=nil;queue.RememberHuman(ply)
    end
    queue.Broadcast()
end)
