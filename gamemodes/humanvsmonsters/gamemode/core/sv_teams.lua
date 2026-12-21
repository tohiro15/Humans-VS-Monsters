-- HumanVsMonsters | Team registration, picker networking and player lifecycle

if not SERVER then return end

HVM = HVM or {}
HVM.Teams = HVM.Teams or {}

local TEAM_HUMANS = HVM.Config.Teams.Humans.ID
local TEAM_MONSTERS = HVM.Config.Teams.Monsters.ID

local NET_OPEN = "HVM.TeamPicker.Open"
local NET_UPDATE = "HVM.TeamPicker.Update"
local NET_CHOOSE = "HVM.TeamPicker.Choose"
local NET_REJECTED = "HVM.TeamPicker.Rejected"
local NET_CHOSEN = "HVM.TeamPicker.Chosen"
local NET_OPEN_REQUEST = "HVM.TeamPicker.OpenRequest"
local NET_CLOSE_REQUEST = "HVM.TeamPicker.CloseRequest"
local NET_CLOSED = "HVM.TeamPicker.Closed"

for _, name in ipairs({
    NET_OPEN, NET_UPDATE, NET_CHOOSE, NET_REJECTED, NET_CHOSEN,
    NET_OPEN_REQUEST, NET_CLOSE_REQUEST, NET_CLOSED
}) do
    util.AddNetworkString(name)
end

team.SetUp(TEAM_HUMANS, HVM.Config.Teams.Humans.Name, HVM.Config.Teams.Humans.Color)
team.SetUp(TEAM_MONSTERS, HVM.Config.Teams.Monsters.Name, HVM.Config.Teams.Monsters.Color)

function HVM.Teams.IsPlayableTeam(teamID)
    return teamID == TEAM_HUMANS or teamID == TEAM_MONSTERS
end

function HVM.Teams.GetMonsterCount(excludePlayer)
    local count = 0
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply ~= excludePlayer and ply:Team() == TEAM_MONSTERS then
            count = count + 1
        end
    end
    return count
end

function HVM.Teams.GetMonsterSlotLimit(playerCount)
    local settings = HVM.Config.MonsterSlots or {}
    local initial = math.max(1, tonumber(settings.Initial) or 1)
    local playersPerMonster = math.max(1, tonumber(settings.PlayersPerMonster) or 3)
    local connected = math.max(0, tonumber(playerCount) or #player.GetAll())

    -- The first slot stays available through (1 + PlayersPerMonster) players.
    -- With PlayersPerMonster = 3:
    --   1-4 connected players => 1 monster slot
    --   5-7 connected players => 2 monster slots
    --   8-10 connected players => 3 monster slots
    -- The fifth connected player is the first player who unlocks slot #2.
    local firstExpansionAt = playersPerMonster + 2
    local playersBeyondFirstExpansion = math.max(0, connected - firstExpansionAt + 1)
    local additionalSlots = math.ceil(playersBeyondFirstExpansion / playersPerMonster)

    return initial + additionalSlots
end

function HVM.Teams.GetPickerState(forPlayer)
    local limit = HVM.Teams.GetMonsterSlotLimit(#player.GetAll())
    local occupied = HVM.Teams.GetMonsterCount()
    local occupiedForSelection = HVM.Teams.GetMonsterCount(
        IsValid(forPlayer) and forPlayer:Team() == TEAM_MONSTERS and forPlayer or nil
    )
    local availableForSelection = math.max(0, limit - occupiedForSelection)

    return {
        MonsterLimit = limit,
        MonsterOccupied = occupied,
        MonsterAvailable = math.max(0, limit - occupied),
        CanJoinMonsters = availableForSelection > 0
            or (IsValid(forPlayer) and forPlayer:Team() == TEAM_MONSTERS)
    }
end

local function write_picker_state(state)
    net.WriteUInt(math.min(255, state.MonsterLimit), 8)
    net.WriteUInt(math.min(255, state.MonsterOccupied), 8)
    net.WriteBool(state.CanJoinMonsters == true)
end

function HVM.Teams.BroadcastPickerState()
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply.HVM_TeamPickerOpen == true then
            local state = HVM.Teams.GetPickerState(ply)
            net.Start(NET_UPDATE)
            write_picker_state(state)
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

    net.Start(NET_OPEN)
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

    write_picker_state(state)
    net.Send(ply)

    return true
end

local function close_picker(ply)
    if not IsValid(ply) or ply.HVM_HasChosenTeam ~= true then return false end
    if ply.HVM_TeamPickerOpen ~= true then return false end

    ply.HVM_TeamPickerOpen = false
    ply.HVM_ChoosingTeam = false

    net.Start(NET_CLOSED)
    net.Send(ply)

    return true
end

local function reject_selection(ply, reason)
    local state = HVM.Teams.GetPickerState(ply)
    net.Start(NET_REJECTED)
    net.WriteString(reason or "Не удалось выбрать команду.")
    write_picker_state(state)
    net.Send(ply)
end

function HVM.Teams.Choose(ply, teamID)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    if ply.HVM_TeamPickerOpen ~= true then return end

    if teamID ~= TEAM_HUMANS and teamID ~= TEAM_MONSTERS then
        reject_selection(ply, "Неизвестная команда.")
        return
    end

    if teamID == TEAM_MONSTERS then
        local limit = HVM.Teams.GetMonsterSlotLimit(#player.GetAll())
        local occupiedWithoutPlayer = HVM.Teams.GetMonsterCount(
            ply:Team() == TEAM_MONSTERS and ply or nil
        )

        -- Re-check server-side capacity immediately before applying the selection.
        if occupiedWithoutPlayer >= limit and ply:Team() ~= TEAM_MONSTERS then
            reject_selection(ply, "Свободные места монстров закончились. Выберите людей или дождитесь свободного места.")
            HVM.Teams.BroadcastPickerState()
            return
        end
    end

    ply.HVM_TeamPickerOpen = false
    ply.HVM_ChoosingTeam = false
    ply.HVM_HasChosenTeam = true
    ply:SetTeam(teamID)
    ply:Spawn()

    net.Start(NET_CHOSEN)
    net.Send(ply)

    hook.Run("HVM.PlayerJoinedTeam", ply, teamID)
    HVM.Teams.BroadcastPickerState()

    local teamName = team.GetName(teamID) or tostring(teamID)
    HVM.Log.Info(ply:Nick() .. " joined team " .. teamName .. ".")
end

net.Receive(NET_CHOOSE, function(_, ply)
    local teamID = net.ReadUInt(8)
    if IsValid(ply) then
        HVM.Log.Info(ply:Nick() .. " requested team " .. tostring(teamID) .. ".")
    end
    HVM.Teams.Choose(ply, teamID)
end)

net.Receive(NET_OPEN_REQUEST, function(_, ply)
    if not IsValid(ply) then return end

    local now = CurTime()
    if (ply.HVM_NextPickerRequest or 0) > now then return end
    ply.HVM_NextPickerRequest = now + 0.75

    HVM.Teams.OpenPicker(ply)
end)

net.Receive(NET_CLOSE_REQUEST, function(_, ply)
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

-- Preserve inherited spawn behavior while keeping all team/appearance rules in HVM.
local BaseClass = GM.BaseClass
local basePlayerInitialSpawn = BaseClass and BaseClass.PlayerInitialSpawn
local basePlayerSpawn = BaseClass and BaseClass.PlayerSpawn
local baseSetupPlayerVisibility = BaseClass and BaseClass.SetupPlayerVisibility

local function get_team_config(teamID)
    if teamID == TEAM_HUMANS then
        return HVM.Config.Teams.Humans
    elseif teamID == TEAM_MONSTERS then
        return HVM.Config.Teams.Monsters
    end
end

local function choose_bot_team()
    local policy = string.lower(tostring(HVM.Config.Teams.BotDefaultTeam or "auto"))
    if policy == "humans" then return TEAM_HUMANS end

    local limit = HVM.Teams.GetMonsterSlotLimit(#player.GetAll())
    local monsters = HVM.Teams.GetMonsterCount()

    -- Team capacity is unlocked by the total connected population, not by
    -- waiting for a fixed number of Humans. As soon as a new slot exists,
    -- auto-assigned bots can occupy it (the fifth connected player opens slot 2).
    if (policy == "monsters" or policy == "auto") and monsters < limit then
        return TEAM_MONSTERS
    end

    return TEAM_HUMANS
end

local function apply_team_model(ply, teamConfig)
    if not IsValid(ply) or not teamConfig then return false end

    local model = teamConfig.Model
    if not isstring(model) or model == "" or not util.IsValidModel(model) then
        HVM.Log.Warn("Invalid player model for team " .. tostring(teamConfig.Key)
            .. ": " .. tostring(model))
        return false
    end

    -- Explicitly precache before setting the networked player model.
    util.PrecacheModel(model)
    ply:SetModel(model)
    ply:SetSkin(0)

    if ply.SetupHands then
        ply:SetupHands()
    end

    return true
end

local function apply_team_loadout(ply, teamConfig)
    if not IsValid(ply) or not teamConfig then return false end

    ply:StripWeapons()

    local weaponClass = teamConfig.DefaultWeapon or "weapon_fists"
    local storedWeapon = weapons.GetStored(weaponClass)
    if not storedWeapon then
        HVM.Log.Warn("Starter weapon is not registered: " .. tostring(weaponClass))
        return false
    end

    local weapon = ply:Give(weaponClass)
    if not IsValid(weapon) then
        HVM.Log.Warn("Could not give starter weapon '" .. tostring(weaponClass)
            .. "' to " .. ply:Nick())
        return false
    end

    ply:SelectWeapon(weaponClass)
    return true
end

function GM:PlayerInitialSpawn(ply, transition)
    if isfunction(basePlayerInitialSpawn) then
        basePlayerInitialSpawn(self, ply, transition)
    end

    ply:SetTeam(TEAM_UNASSIGNED)
    ply.HVM_HasChosenTeam = false
    ply.HVM_TeamPickerOpen = false
    ply.HVM_ChoosingTeam = true

    if ply:IsBot() then
        -- Bots cannot click Derma panels. Assign them automatically, preferring
        -- available monster places and falling back to Humans when full.
        timer.Simple(0.1, function()
            if not IsValid(ply) then return end

            local botTeam = choose_bot_team()
            ply.HVM_HasChosenTeam = true
            ply.HVM_ChoosingTeam = false
            ply:SetTeam(botTeam)
            ply:Spawn()

            local teamName = team.GetName(botTeam) or tostring(botTeam)
            HVM.Log.Info("Bot " .. ply:Nick() .. " automatically joined " .. teamName .. ".")
            HVM.Teams.BroadcastPickerState()
        end)
        return
    end

    timer.Simple(1.25, function()
        if not IsValid(ply) or ply.HVM_HasChosenTeam == true then return end
        HVM.Teams.OpenPicker(ply)
        HVM.Teams.BroadcastPickerState()
    end)
end

function GM:PlayerSpawn(ply, transition)
    if not HVM.Teams.IsPlayableTeam(ply:Team()) then
        ply:StripWeapons()
        ply:SetNoDraw(true)
        ply:DrawShadow(false)
        ply:SetNotSolid(true)
        ply:SetMoveType(MOVETYPE_NOCLIP)
        ply:GodEnable()
        return
    end

    if isfunction(basePlayerSpawn) then
        basePlayerSpawn(self, ply, transition)
    end

    -- The base Sandbox spawn path can apply its player class/model/loadout.
    -- Re-apply our team presentation after it has completed so our settings win.
    ply:SetNoDraw(false)
    ply:DrawShadow(true)
    ply:SetNotSolid(false)
    ply:SetMoveType(MOVETYPE_WALK)
    ply:SetCollisionGroup(COLLISION_GROUP_PLAYER)
    ply:GodDisable()

    if HVM.Spawns then
        HVM.Spawns.ApplyTeamSpawn(ply)
    end

    local teamID = ply:Team()
    local teamConfig = get_team_config(teamID)
    ply.HVM_SpawnSerial = (ply.HVM_SpawnSerial or 0) + 1
    local spawnSerial = ply.HVM_SpawnSerial

    -- A zero-delay task runs after the inherited spawn callbacks, avoiding
    -- Sandbox hooks or other spawn callbacks overwriting our model/loadout.
    timer.Simple(0, function()
        if not IsValid(ply) or not ply:Alive() then return end
        if ply.HVM_SpawnSerial ~= spawnSerial or ply:Team() ~= teamID then return end

        apply_team_model(ply, teamConfig)
        apply_team_loadout(ply, teamConfig)

        HVM.Log.Info("Applied " .. tostring(teamConfig.Key) .. " model/loadout to " .. ply:Nick() .. ".")
    end)

    hook.Run("HVM.PlayerSpawned", ply, teamID)
end

-- These methods are also called from the inherited Sandbox spawn callbacks.
function GM:PlayerSetModel(ply)
    return apply_team_model(ply, get_team_config(ply:Team()))
end

function GM:PlayerLoadout(ply)
    -- Loadout is applied once, after the base spawn callbacks, in GM:PlayerSpawn.
    ply:StripWeapons()
    return true
end

function GM:SetupPlayerVisibility(ply, viewEntity)
    if isfunction(baseSetupPlayerVisibility) then
        baseSetupPlayerVisibility(self, ply, viewEntity)
    end

    if not IsValid(ply) or ply.HVM_TeamPickerOpen ~= true then return end

    local camera = HVM.Spawns.GetTeamPickerCamera()
    if camera.Custom then
        AddOriginToPVS(camera.Position)
        AddOriginToPVS(camera.LookAt)
        if camera.Orbit then
            local offset = camera.Position - camera.LookAt
            for i = 0, 7 do
                local angle = math.pi * 2 * (i / 8)
                local rotated = Vector(
                    offset.x * math.cos(angle) - offset.y * math.sin(angle),
                    offset.x * math.sin(angle) + offset.y * math.cos(angle),
                    offset.z
                )
                AddOriginToPVS(camera.LookAt + rotated)
            end
        end
        return
    end

    local anchor = camera.Anchor
    AddOriginToPVS(anchor)

    local cameraConfig = HVM.Config.UI.TeamPicker.Camera or {}
    local radius = tonumber(cameraConfig.Radius) or 420
    local height = tonumber(cameraConfig.Height) or 190

    for i = 0, 7 do
        local angle = math.pi * 2 * (i / 8)
        AddOriginToPVS(anchor + Vector(
            math.cos(angle) * radius,
            math.sin(angle) * radius,
            height
        ))
    end
end

hook.Add("PlayerDisconnected", "HVM.Teams.RefreshPicker", function()
    timer.Simple(0, function()
        HVM.Teams.BroadcastPickerState()
    end)
end)

HVM.Log.Info("Team and picker systems initialized.")
