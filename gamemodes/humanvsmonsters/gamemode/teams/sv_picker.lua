local messages = HVM.Teams.Messages
local HUMAN,MONSTER=HVM.Constants.Team.HUMANS,HVM.Constants.Team.MONSTERS
local function lottery()
    local round=HVM.Round
    return round and round.UsesRoleLottery and round.UsesRoleLottery()==true
end
local function restricted(ply)
    return HVM.AdminDuty and HVM.AdminDuty.IsRestricted and HVM.AdminDuty.IsRestricted(ply)
end
local function assignment(ply)
    if not lottery() then return end
    local round=HVM.Round
    return round and round.GetMonsterAssignment and round.GetMonsterAssignment(ply)
end
local function context(ply)
    if not lottery() then return 0,0,0,false end
    local rec=assignment(ply)
    return rec and rec.Status=="selecting_monster" and MONSTER or HUMAN,rec and rec.Nonce or 0,rec and rec.SelectionEnds or 0,rec and rec.SelectionReady==true
end
local function write_state(ply,state)
    local side,nonce,deadline,ready=context(ply)
    HVM.Teams.WritePickerState(state,side,nonce,deadline,ready)
end

function HVM.Teams.BroadcastPickerState()
    local state
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply.HVM_TeamPickerOpen == true then
            -- All recipients share the roster counts; only the permission to
            -- retain an occupied monster slot differs by recipient.
            state = state or HVM.Teams.GetPickerState()
            state.CanJoinMonsters = state.MonsterAvailable > 0
                or ply:Team() == HVM.Config.Teams.Monsters.ID
            net.Start(messages.UPDATE)
            write_state(ply,state)
            net.Send(ply)
        end
    end
end

function HVM.Teams.OpenPicker(ply)
    if not IsValid(ply) or not ply:IsPlayer() or ply.HVM_PendingSelection
        or HVM.Teams.IsAdministrativeTeam(ply:Team()) or ply.HVM_DutyRestrictedReturn or ply.HVM_RoundRestrictedReturn or restricted(ply) then return false end
    local round=HVM.Round
    local assigned=assignment(ply)
    if lottery() then
        local state=round.GetState()
        if state.Phase=="mapvote" or state.Phase=="preparation" and state.PrepStage=="reveal" then return false end
    end
    if assigned and assigned.Status~="selecting_monster" then return false end
    if not lottery() and round and round.CanChoose and not round.CanChoose(ply) then return false end

    ply.HVM_TeamPickerOpen = true
    ply.HVM_PickerCamera=not assigned and not ply.HVM_HasChosenTeam and not ply.HVM_RoundQueuedJoin
    ply.HVM_ChoosingTeam = not ply.HVM_HasChosenTeam

    local state = HVM.Teams.GetPickerState(ply)
    local camera = HVM.Spawns.GetTeamPickerCamera()

    net.Start(messages.OPEN)
    HVM.Classes.WriteManifest()
    net.WriteBool(not assigned and (ply.HVM_HasChosenTeam == true or ply.HVM_RoundQueuedJoin == true))
    net.WriteBool(camera.Custom == true)

    if camera.Custom then
        net.WriteVector(camera.Position)
        net.WriteVector(camera.LookAt)
        net.WriteBool(camera.Orbit == true)
        net.WriteFloat(tonumber(camera.FOV) or HVM.Config.UI.TeamPicker.Camera.FOV or 75)
    else
        net.WriteVector(camera.Anchor)
    end

    write_state(ply,state)
    net.Send(ply)

    return true
end

local function close_picker(ply)
    if not IsValid(ply) or assignment(ply) or (ply.HVM_HasChosenTeam ~= true and not ply.HVM_RoundQueuedJoin) or ply.HVM_PendingSelection then return false end
    if ply.HVM_TeamPickerOpen ~= true then return false end

    ply.HVM_PickerCamera=false
    ply.HVM_TeamPickerOpen = false
    ply.HVM_ChoosingTeam = false

    net.Start(messages.CLOSED)
    net.Send(ply)

    return true
end

local function reject_selection(ply, reason)
    local state = HVM.Teams.GetPickerState(ply)
    net.Start(messages.REJECTED)
    net.WriteString(reason or "Не удалось выбрать команду.")
    write_state(ply,state)
    net.Send(ply)
end

local function finish_selection(ply, teamID, previousTeam, returning)
    ply.HVM_PendingSelection = nil
    ply.HVM_HasChosenTeam = true
    ply.HVM_ChoosingTeam = false
    ply.HVM_PickerCamera=false
    ply.HVM_TeamPickerOpen = false
    -- Duty return isn't a new class selection/first-visit onboarding.
    net.Start(returning and messages.CLOSED or messages.CHOSEN)
    net.Send(ply)
    HVM.Events.Emit("PlayerJoinedTeam", ply, teamID, previousTeam)
    HVM.Teams.BroadcastPickerState()
    local teamName = team.GetName(teamID) or tostring(teamID)
    HVM.Log.Info(ply:Nick() .. " joined team " .. teamName .. ".")
end

-- NPC possession happens in PlayerSpawn's deferred callback. A reservation
-- occupies its team slot, but no success, statistics or team-change cleanup
-- may occur until the actual body exists.
function HVM.Teams.CompletePendingSelection(ply, pending)
    if not pending or ply.HVM_PendingSelection ~= pending or ply:Team() ~= pending.teamID
        or ply.HVM_ClassID ~= pending.classID then return false end
    finish_selection(ply, pending.teamID, pending.dutyReturn and pending.teamID or pending.previousTeam,pending.dutyReturn)
    return true
end

function HVM.Teams.FailPendingSelection(ply, pending, reason)
    if not pending or ply.HVM_PendingSelection ~= pending then return false end
    ply.HVM_PendingSelection = nil
    ply.HVM_DutyReturnSnapshot=nil
    local previous = HVM.Classes.Get(pending.previousClass)
    local restore = pending.previousTeam and previous and previous.Team == pending.previousTeam
        and HVM.Classes.IsAvailable(previous)
    ply.HVM_HasChosenTeam = restore == true
    ply.HVM_ClassID = restore and pending.previousClass or nil
    ply.HVM_AbilityLoadout = restore and pending.previousLoadout or nil
    ply.HVM_ChoosingTeam = not restore
    ply:SetTeam(restore and pending.previousTeam or TEAM_UNASSIGNED)
    -- Restore through the normal spawn path, rather than leaving a hidden
    -- player with the failed controlled body or an invalid movement mode.
    ply:Spawn()
    HVM.Teams.OpenPicker(ply)
    reject_selection(ply, reason)
    HVM.Teams.BroadcastPickerState()
    return true
end

-- Shared commit path for the human picker and internal provider transactions.
local function apply_selection(ply,teamID,class,loadout)
    local classID=class.ID
    local previousTeam=ply.HVM_HasChosenTeam and ply:Team() or nil
    local sameTeam=previousTeam==teamID
    local changedClass=ply.HVM_ClassID~=classID
    local changedLoadout=false
    for index,value in ipairs(loadout) do
        if not ply.HVM_AbilityLoadout or ply.HVM_AbilityLoadout[index]~=value then changedLoadout=true end
    end
    if #loadout~=#(ply.HVM_AbilityLoadout or {}) then changedLoadout=true end
    local needsSpawn=not sameTeam or changedClass or changedLoadout
    local deferred=needsSpawn and (class.Backend or "player")~="player"
    if deferred then
        ply.HVM_PendingSelection={
            teamID=teamID,classID=classID,previousTeam=previousTeam,
            previousClass=ply.HVM_ClassID,previousLoadout=ply.HVM_AbilityLoadout
        }
        ply.HVM_ChoosingTeam=true
    else
        ply.HVM_PickerCamera=false;ply.HVM_TeamPickerOpen=false
        ply.HVM_ChoosingTeam=false
        ply.HVM_HasChosenTeam=true
    end
    ply.HVM_ClassID=classID
    ply.HVM_AbilityLoadout=loadout
    HVM.Classes.PublishSelection(ply,class)
    ply:SetTeam(teamID)
    if needsSpawn then ply:Spawn() end

    if deferred then
        if ply.HVM_PendingSelection then HVM.Teams.BroadcastPickerState() end
        return true
    end
    finish_selection(ply,teamID,previousTeam)
    return true
end
function HVM.Teams.Choose(ply, teamID, classID, abilityChoices, nonce)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    if ply.HVM_TeamPickerOpen ~= true or ply.HVM_PendingSelection
        or HVM.Teams.IsAdministrativeTeam(ply:Team()) or ply.HVM_DutyRestrictedReturn or ply.HVM_RoundRestrictedReturn or restricted(ply) then return end

    local round=HVM.Round
    local assigned=assignment(ply)
    if lottery() then
        local side,expected=context(ply)
        teamID=side
        local state=round.GetState()
        if (nonce or 0)~=expected or assigned and assigned.Status~="selecting_monster" or state.Phase=="mapvote" or state.Phase=="preparation" and state.PrepStage=="reveal" then
            reject_selection(ply,"Выбор класса устарел.");return
        end
    elseif (nonce or 0)~=0 or round and round.CanChoose and not round.CanChoose(ply) then
        reject_selection(ply,"Выбор класса доступен перед следующим раундом.");return
    end
    local now = CurTime()
    if (ply.HVM_NextChoice or 0) > now then reject_selection(ply,"Подождите немного и повторите выбор.");return end
    ply.HVM_NextChoice = now + 0.75
    local class = HVM.Classes.Get(classID)
    if not lottery() and class and teamID==nil then teamID=class.Team end
    if not class or teamID~=HUMAN and teamID~=MONSTER or class.Team ~= teamID or not HVM.Classes.IsAvailable(class) then
        reject_selection(ply, "Выберите доступный класс этой стороны.")
        return
    end
    local loadout = HVM.Classes.ValidateLoadout(class, abilityChoices)
    if not loadout then
        reject_selection(ply, "Этот вариант способности пока недоступен.")
        return
    end

    if lottery() then
        if assigned then
            if not round.ChooseAssignedMonster(ply,classID,loadout,nonce) then reject_selection(ply,"Выбор монстра уже закрыт.");return end
            ply.HVM_PickerCamera=false;ply.HVM_TeamPickerOpen=false;ply.HVM_ChoosingTeam=false
            net.Start(messages.ASSIGN_ACCEPTED);net.WriteUInt(nonce,32);net.WriteString(classID);net.Send(ply)
            return true
        end
        ply.HVM_HumanPreference={Team=HUMAN,ClassID=class.ID,Loadout=loadout}
        if round.CanChoose and not round.CanChoose(ply) then
            if ply.HVM_RoundQueuedJoin then ply.HVM_RoundQueuedSelection=ply.HVM_HumanPreference end
            ply.HVM_PickerCamera=false;ply.HVM_TeamPickerOpen=false;ply.HVM_ChoosingTeam=false
            net.Start(messages.CLOSED);net.Send(ply)
            return true
        end
    end
    local allowed,reason=HVM.Teams.CanJoin(ply,teamID)
    if not allowed then reject_selection(ply,reason);return end
    if teamID==HUMAN then
        ply.HVM_HumanPreference={Team=HUMAN,ClassID=class.ID,Loadout=loadout}
        if lottery() then round.Roles.ConfirmHumanReady(ply) end
    end
    return apply_selection(ply,teamID,class,loadout)
end

-- Terminal fallback only. Pending transactions must try their original
-- class first, and the round driver handles its own committed spawn failures.
function HVM.Teams.ResetToPicker(ply)
    ply.HVM_DutyReturnSnapshot=nil
    ply.HVM_HasChosenTeam=false
    ply.HVM_ChoosingTeam=true
    ply.HVM_ClassID=nil
    ply.HVM_AbilityLoadout=nil
    ply:SetTeam(TEAM_UNASSIGNED)
    ply:Spawn()
    HVM.Teams.OpenPicker(ply)
    HVM.Teams.BroadcastPickerState()
end

-- Only the server-side SAM duty transaction calls these helpers. A stale
-- client picker cannot choose an administrative team or leave duty.
function HVM.Teams.CloseForDuty(ply)
    ply.HVM_PickerCamera=false;ply.HVM_TeamPickerOpen=false
    ply.HVM_ChoosingTeam=false
    net.Start(messages.CLOSED)
    net.Send(ply)
end

function HVM.Teams.RestoreDutySelection(ply,snapshot)
    if HVM.Round and HVM.Round.QueueDutyReturn and HVM.Round.QueueDutyReturn(ply,snapshot) then
        HVM.Teams.BroadcastPickerState()
        return false
    end
    if lottery() then
        local pref=ply.HVM_HumanPreference
        local same=snapshot and snapshot.teamID==HUMAN and pref and snapshot.classID==pref.ClassID
        if same then
            local old,new=snapshot.loadout or {},pref.Loadout or {}
            same=#old==#new
            for i,v in ipairs(old) do if new[i]~=v then same=false;break end end
        end
        if not same then snapshot=pref and {teamID=HUMAN,classID=pref.ClassID,loadout=pref.Loadout} end
    end
    local side=snapshot and snapshot.teamID
    local class=snapshot and HVM.Classes.Get(snapshot.classID)
    local allowed=class and class.Team==side and HVM.Teams.IsPlayableTeam(side)
        and HVM.Classes.IsAvailable(class) and HVM.Teams.CanJoin(ply,side)
    local loadout=allowed and HVM.Classes.ValidateLoadout(class,snapshot.loadout)
    if not loadout then
        HVM.Teams.ResetToPicker(ply)
        return false
    end
    ply.HVM_DutyReturnSnapshot=snapshot
    ply.HVM_ClassID=class.ID
    ply.HVM_AbilityLoadout=loadout
    local deferred=(class.Backend or "player")~="player"
    ply.HVM_HasChosenTeam=not deferred
    ply.HVM_ChoosingTeam=deferred
    if deferred then
        -- Reuse the normal deferred provider transaction, but failed return
        -- has no former playable body to resurrect: open a fresh picker.
        ply.HVM_PendingSelection={teamID=side,classID=class.ID,dutyReturn=true}
    end
    HVM.Classes.PublishSelection(ply,class)
    ply:SetTeam(side)
    ply:Spawn()
    if deferred then
        if ply.HVM_PendingSelection then HVM.Teams.BroadcastPickerState() end
    else
        finish_selection(ply,side,side,true)
    end
    return true
end

net.Receive(messages.READY,function(len,ply)
    if len~=32 or not IsValid(ply) or not ply.HVM_TeamPickerOpen or restricted(ply) then return end
    local nonce=net.ReadUInt(32)
    local round=HVM.Round
    if not round or not round.MonsterPickerReady then return end
    local rec=assignment(ply)
    -- READY packets are reliable; a replay after the first accept is an
    -- idempotent no-op. Opening the picker again sends the current state.
    -- Invalid/stale packets are dropped without a roster scan or reply.
    if not rec or rec.Status~="selecting_monster" or rec.Nonce~=nonce or rec.SelectionReady then return end
    local at=CurTime()
    if at>=(rec.EntryEnds or rec.SelectionEnds or 0) or (ply.HVM_NextReady or 0)>at then return end
    ply.HVM_NextReady=at+.75
    round.MonsterPickerReady(ply,nonce)
end)

net.Receive(messages.DECLINE,function(_,ply)
    local nonce=net.ReadUInt(32)
    local round=HVM.Round
    if not IsValid(ply) or not ply.HVM_TeamPickerOpen or restricted(ply) or not round or not round.DeclineMonsterAssignment then return end
    local assigned=assignment(ply)
    if not assigned or assigned.Status~="selecting_monster" or assigned.Nonce~=nonce then return end
    if (ply.HVM_NextDecline or 0)>CurTime() then return end
    ply.HVM_NextDecline=CurTime()+.75
    if not round.DeclineMonsterAssignment(ply,nonce) then reject_selection(ply,"Назначение уже изменилось.") end
end)

net.Receive(messages.CHOOSE, function(len, ply)
    -- UInt32 nonce + NUL-terminated class + UInt3 count + at most
    -- three NUL-terminated ability IDs (32 bytes each).
    if len<51 or len>1091 or not IsValid(ply) or not ply:IsPlayer()
        or not ply.HVM_TeamPickerOpen or ply.HVM_PendingSelection
        or HVM.Teams.IsAdministrativeTeam(ply:Team()) or ply.HVM_DutyRestrictedReturn or ply.HVM_RoundRestrictedReturn or restricted(ply) then return end
    local at=CurTime()
    if (ply.HVM_NextChoosePacket or 0)>at or (ply.HVM_NextChoice or 0)>at then return end
    local nonce=net.ReadUInt(32)
    -- Old assignments can be ignored without any rejection packet. A
    -- current nonce may receive one useful response per cooldown at most.
    local round=HVM.Round
    if lottery() then
        local rec=assignment(ply)
        if nonce~=(rec and rec.Nonce or 0) or rec and rec.Status~="selecting_monster" then return end
    elseif nonce~=0 then return end
    ply.HVM_NextChoosePacket=at+.75
    local classID=net.ReadString()
    if type(classID)~="string" or #classID<1 or #classID>32 then return end
    local consumed=32+(#classID+1)*8
    if consumed+3>len then return end
    local count=net.ReadUInt(3)
    consumed=consumed+3
    if count>3 or consumed+count*8>len then return end
    local choices={}
    for index=1,count do
        if consumed+8>len then return end
        local choice=net.ReadString()
        if type(choice)~="string" or #choice>32 then return end
        consumed=consumed+(#choice+1)*8
        if consumed>len then return end
        choices[index]=choice
    end
    if consumed~=len then return end
    HVM.Teams.Choose(ply,nil,classID,choices,nonce)
end)

local function request_picker(ply)
    if not IsValid(ply) or not ply:IsPlayer() or ply.HVM_PendingSelection then return end
    local now = CurTime()
    if (ply.HVM_NextPickerRequest or 0) > now then return end
    ply.HVM_NextPickerRequest = now + 0.75
    HVM.Teams.OpenPicker(ply)
end
net.Receive(messages.OPEN_REQUEST, function(_, ply)
    request_picker(ply)
end)
-- Native gameplay F2 / gm_showteam, sharing the request throttle.
function GM:ShowTeam(ply) request_picker(ply) end

net.Receive(messages.CLOSE_REQUEST, function(_, ply)
    if not IsValid(ply) then return end
    close_picker(ply)
end)

-- Optional server-console helper: hvm_open_team_picker <player name fragment>
concommand.Add("hvm_open_team_picker", function(caller, _, args)
    if IsValid(caller) then
        request_picker(caller)
        return
    end

    local query = string.Trim(table.concat(args or {}, " "))
    if query == "" then
        HVM.Log.Warn("Usage from server console: hvm_open_team_picker <player name fragment>")
        return
    end

    local target = HVM.Util and HVM.Util.FindPlayerByName and HVM.Util.FindPlayerByName(query)
    if not IsValid(target) then
        HVM.Log.Warn("Could not find player: " .. query)
        return
    end

    HVM.Teams.OpenPicker(target)
end)

hook.Add("PlayerDisconnected", "HVM.Teams.RefreshPicker", function()
    timer.Simple(0, function()
        HVM.Teams.BroadcastPickerState()
    end)
end)
