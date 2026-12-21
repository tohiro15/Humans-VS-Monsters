local messages = HVM.Teams.Messages

function HVM.Teams.BroadcastPickerState()
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply.HVM_TeamPickerOpen == true then
            local state = HVM.Teams.GetPickerState(ply)
            net.Start(messages.UPDATE)
            HVM.Teams.WritePickerState(state)
            net.Send(ply)
        end
    end
end

function HVM.Teams.OpenPicker(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return false end

    ply.HVM_TeamPickerOpen = true
    ply.HVM_ChoosingTeam = not ply.HVM_HasChosenTeam

    local state = HVM.Teams.GetPickerState(ply)
    local camera = HVM.Spawns.GetTeamPickerCamera()

    net.Start(messages.OPEN)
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
    if not IsValid(ply) or ply.HVM_HasChosenTeam ~= true then return false end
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

function HVM.Teams.Choose(ply, teamID)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    if ply.HVM_TeamPickerOpen ~= true then return end

    -- Recheck capacity on the server even when the displayed state is stale.
    local allowed, reason = HVM.Teams.CanJoin(ply, teamID)
    if not allowed then
        reject_selection(ply, reason)
        HVM.Teams.BroadcastPickerState()
        return
    end

    ply.HVM_TeamPickerOpen = false
    ply.HVM_ChoosingTeam = false
    ply.HVM_HasChosenTeam = true
    ply:SetTeam(teamID)
    ply:Spawn()

    net.Start(messages.CHOSEN)
    net.Send(ply)

    HVM.Events.Emit("PlayerJoinedTeam", ply, teamID)
    HVM.Teams.BroadcastPickerState()

    local teamName = team.GetName(teamID) or tostring(teamID)
    HVM.Log.Info(ply:Nick() .. " joined team " .. teamName .. ".")
end

net.Receive(messages.CHOOSE, function(_, ply)
    local teamID = net.ReadUInt(8)
    if IsValid(ply) then
        HVM.Log.Info(ply:Nick() .. " requested team " .. tostring(teamID) .. ".")
    end
    HVM.Teams.Choose(ply, teamID)
end)

net.Receive(messages.OPEN_REQUEST, function(_, ply)
    if not IsValid(ply) then return end

    local now = CurTime()
    if (ply.HVM_NextPickerRequest or 0) > now then return end
    ply.HVM_NextPickerRequest = now + 0.75

    HVM.Teams.OpenPicker(ply)
end)

net.Receive(messages.CLOSE_REQUEST, function(_, ply)
    if not IsValid(ply) then return end
    close_picker(ply)
end)

-- Optional server-console helper: hvm_open_team_picker <player name fragment>
concommand.Add("hvm_open_team_picker", function(caller, _, args)
    if IsValid(caller) then
        HVM.Teams.OpenPicker(caller)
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
