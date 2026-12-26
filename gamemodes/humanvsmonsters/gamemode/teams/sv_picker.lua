local messages = HVM.Teams.Messages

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
            HVM.Teams.WritePickerState(state)
            net.Send(ply)
        end
    end
end

function HVM.Teams.OpenPicker(ply)
    if not IsValid(ply) or not ply:IsPlayer() or ply.HVM_PendingSelection
        or HVM.Teams.IsAdministrativeTeam(ply:Team()) or ply.HVM_DutyRestrictedReturn then return false end
    if HVM.Round and HVM.Round.CanChoose and not HVM.Round.CanChoose(ply) then
        local round=HVM.Round
        -- Finished-round M opens an intent-only panel, never the native
        -- selection/camera state or a real class/spawn transaction.
        local phase=round.GetState().Phase
        if round.Queue and (phase=="finished" or phase=="active" or phase=="preparation") then return round.Queue.Open(ply) end
        return false
    end

    ply.HVM_TeamPickerOpen = true
    ply.HVM_ChoosingTeam = not ply.HVM_HasChosenTeam

    local state = HVM.Teams.GetPickerState(ply)
    local camera = HVM.Spawns.GetTeamPickerCamera()

    net.Start(messages.OPEN)
    HVM.Classes.WriteManifest()
    net.WriteBool(ply.HVM_HasChosenTeam == true) -- existing players may close with Escape / M
    net.WriteBool(camera.Custom == true)

    if camera.Custom then
        net.WriteVector(camera.Position)
        net.WriteVector(camera.LookAt)
        net.WriteBool(camera.Orbit == true)
        net.WriteFloat(tonumber(camera.FOV) or HVM.Config.UI.TeamPicker.Camera.FOV or 75)
    else
        net.WriteVector(camera.Anchor)
    end

    HVM.Teams.WritePickerState(state)
    net.Send(ply)

    return true
end

local function close_picker(ply)
    if not IsValid(ply) or ply.HVM_HasChosenTeam ~= true or ply.HVM_PendingSelection then return false end
    if ply.HVM_TeamPickerOpen ~= true then return false end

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
    HVM.Teams.WritePickerState(state)
    net.Send(ply)
end

local function finish_selection(ply, teamID, previousTeam, returning)
    ply.HVM_PendingSelection = nil
    ply.HVM_HasChosenTeam = true
    ply.HVM_ChoosingTeam = false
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
local function queue_settled(ply,ticket,ok)
    local queue=HVM.Round and HVM.Round.Queue
    if ticket and queue and queue.OnSelectionSettled then queue.OnSelectionSettled(ply,ticket,ok) end
end
local function equal_loadout(a,b)
    if type(a)~="table" or type(b)~="table" or #a~=#b then return false end
    for i,value in ipairs(a) do if b[i]~=value then return false end end
    return true
end
function HVM.Teams.CompletePendingSelection(ply, pending)
    if not pending or ply.HVM_PendingSelection ~= pending or ply:Team() ~= pending.teamID
        or ply.HVM_ClassID ~= pending.classID then return false end
    if pending.queueTicket then
        if not ply:Alive() or not equal_loadout(pending.queueTicket.desired.loadout,ply.HVM_ActiveAbilities) then
            return HVM.Teams.FailPendingSelection(ply,pending,"Фактические способности не совпали с выбором.")
        end
        local class=HVM.Classes.Get(pending.classID)
        if class and (class.Backend or "player")=="player" then
            -- A queued human switch also reserves the transaction until its
            -- actual deferred loadout exists. Remove the pending proxy guard.
            ply:SetNoDraw(false);ply:DrawShadow(true);ply:SetNotSolid(false);ply:GodDisable()
        end
    end
    finish_selection(ply, pending.teamID, pending.dutyReturn and pending.teamID or pending.previousTeam,pending.dutyReturn)
    queue_settled(ply,pending.queueTicket,true)
    return true
end

function HVM.Teams.FailPendingSelection(ply, pending, reason)
    if not pending or ply.HVM_PendingSelection ~= pending then return false end
    ply.HVM_PendingSelection = nil
    ply.HVM_DutyReturnSnapshot=nil
    local previous = HVM.Classes.Get(pending.previousClass)
    local restore = pending.previousTeam and previous and previous.Team == pending.previousTeam
        and HVM.Classes.IsAvailable(previous)
    if pending.queueTicket and restore and not HVM.Teams.CanJoin(ply,pending.previousTeam) then restore=false end
    ply.HVM_HasChosenTeam = restore == true
    ply.HVM_ClassID = restore and pending.previousClass or nil
    ply.HVM_AbilityLoadout = restore and pending.previousLoadout or nil
    ply.HVM_ChoosingTeam = not restore
    ply:SetTeam(restore and pending.previousTeam or TEAM_UNASSIGNED)
    -- Restore through the normal spawn path, rather than leaving a hidden
    -- player with the failed controlled body or an invalid movement mode.
    if pending.queueTicket then
        local ok,err=pcall(ply.Spawn,ply)
        if not ok then
            HVM.Log.Warn("[Round Queue] Role rollback failed: "..tostring(err))
            ply.HVM_HasChosenTeam=false;ply.HVM_ClassID=nil;ply.HVM_AbilityLoadout=nil
            ply:SetTeam(TEAM_UNASSIGNED)
            ply:StripWeapons();ply:SetNoDraw(true);ply:SetNotSolid(true);ply:GodEnable()
            restore=false
        end
        if not restore and not ply:IsBot() then HVM.Teams.OpenPicker(ply) end
        queue_settled(ply,pending.queueTicket,false)
    else
        ply:Spawn()
        HVM.Teams.OpenPicker(ply)
        reject_selection(ply, reason)
    end
    HVM.Teams.BroadcastPickerState()
    return true
end

-- Shared commit path: the queue may request a server-validated selection
-- without a native picker-open flag, but never outside editable phases.
local function apply_selection(ply,teamID,class,loadout,queueTicket)
    local classID=class.ID
    local previousTeam=ply.HVM_HasChosenTeam and ply:Team() or nil
    local sameTeam=previousTeam==teamID
    local changedClass=ply.HVM_ClassID~=classID
    local changedLoadout=false
    for index,value in ipairs(loadout) do
        if not ply.HVM_AbilityLoadout or ply.HVM_AbilityLoadout[index]~=value then changedLoadout=true end
    end
    if queueTicket and (not equal_loadout(loadout,ply.HVM_AbilityLoadout)
        or not equal_loadout(loadout,ply.HVM_ActiveAbilities)) then changedLoadout=true end
    local needsSpawn=not sameTeam or changedClass or changedLoadout or (queueTicket and not ply:Alive())
    local deferred=needsSpawn and ((class.Backend or "player")~="player" or queueTicket~=nil)
    local queue=HVM.Round and HVM.Round.Queue
    if queue and queue.RememberHuman then queue.RememberHuman(ply) end
    if deferred then
        ply.HVM_PendingSelection={
            teamID=teamID,classID=classID,previousTeam=previousTeam,
            previousClass=ply.HVM_ClassID,previousLoadout=ply.HVM_AbilityLoadout,
            queueTicket=queueTicket
        }
        ply.HVM_ChoosingTeam=true
    else
        ply.HVM_TeamPickerOpen=false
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
    queue_settled(ply,queueTicket,true)
    return true
end
function HVM.Teams.ApplyQueuedSelection(ply,teamID,classID,abilityChoices,ticket)
    local round=HVM.Round
    if not ticket or not IsValid(ply) or not ply:IsPlayer() or ply.HVM_PendingSelection
        or ply.HVM_DutyRestrictedReturn or HVM.Teams.IsAdministrativeTeam(ply:Team())
        or not round or not round.IsDriving() or not round.CanChoose(ply)
        or (HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant(ply)) then return false end
    local class=HVM.Classes.Get(classID)
    if not class or class.Team~=teamID or not HVM.Classes.IsAvailable(class)
        or not HVM.Teams.CanJoin(ply,teamID) then return false end
    local loadout=HVM.Classes.ValidateLoadout(class,abilityChoices)
    if not loadout then return false end
    return apply_selection(ply,teamID,class,loadout,ticket)
end

function HVM.Teams.Choose(ply, teamID, classID, abilityChoices)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    if ply.HVM_TeamPickerOpen ~= true or ply.HVM_PendingSelection
        or HVM.Teams.IsAdministrativeTeam(ply:Team()) or ply.HVM_DutyRestrictedReturn then return end

    if HVM.Round and HVM.Round.CanChoose and not HVM.Round.CanChoose(ply) then
        reject_selection(ply,"Выбор команды доступен перед следующим раундом.")
        return
    end
    local now = CurTime()
    if (ply.HVM_NextChoice or 0) > now then return end
    ply.HVM_NextChoice = now + 0.75
    local class = HVM.Classes.Get(classID)
    if not class or class.Team ~= teamID or not HVM.Classes.IsAvailable(class) then
        reject_selection(ply, "Выберите доступный класс этой стороны.")
        return
    end
    local loadout = HVM.Classes.ValidateLoadout(class, abilityChoices)
    if not loadout then
        reject_selection(ply, "Этот вариант способности пока недоступен.")
        return
    end

    -- Recheck capacity on the server even when the displayed state is stale.
    local queue=HVM.Round and HVM.Round.Queue
    if queue and teamID==HVM.Constants.Team.MONSTERS and ply:Team()~=teamID
        and queue.HasWaitingMonster() then
        reject_selection(ply,"Есть очередь монстров. Сохраните выбор следующего раунда.")
        return
    end
    local allowed, reason = HVM.Teams.CanJoin(ply, teamID)
    if not allowed then
        reject_selection(ply, reason)
        return
    end

    return apply_selection(ply,teamID,class,loadout,nil)
end

-- Only the server-side SAM duty transaction calls these helpers. A stale
-- client picker cannot choose an administrative team or leave duty.
function HVM.Teams.CloseForDuty(ply)
    ply.HVM_TeamPickerOpen=false
    ply.HVM_ChoosingTeam=false
    net.Start(messages.CLOSED)
    net.Send(ply)
end

function HVM.Teams.RestoreDutySelection(ply,snapshot)
    if HVM.Round and HVM.Round.QueueDutyReturn and HVM.Round.QueueDutyReturn(ply,snapshot) then
        HVM.Teams.BroadcastPickerState()
        return false
    end
    local side=snapshot and snapshot.teamID
    local class=snapshot and HVM.Classes.Get(snapshot.classID)
    local allowed=class and class.Team==side and HVM.Teams.IsPlayableTeam(side)
        and HVM.Classes.IsAvailable(class) and HVM.Teams.CanJoin(ply,side)
    local loadout=allowed and HVM.Classes.ValidateLoadout(class,snapshot.loadout)
    if not loadout then
        ply.HVM_DutyReturnSnapshot=nil
        ply.HVM_HasChosenTeam=false
        ply.HVM_ChoosingTeam=true
        ply.HVM_ClassID=nil
        ply.HVM_AbilityLoadout=nil
        ply:SetTeam(TEAM_UNASSIGNED)
        ply:Spawn()
        HVM.Teams.OpenPicker(ply)
        HVM.Teams.BroadcastPickerState()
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

net.Receive(messages.CHOOSE, function(_, ply)
    local teamID = net.ReadUInt(8)
    local classID = net.ReadString()
    if #classID > 32 then return end
    local count = net.ReadUInt(3)
    if count > 3 then return end
    local choices = {}
    for index = 1, count do
        choices[index] = net.ReadString()
        if #choices[index] > 32 then return end
    end
    HVM.Teams.Choose(ply, teamID, classID, choices)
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
