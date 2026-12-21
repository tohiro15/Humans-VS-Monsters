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
    self.BaseClass.PlayerInitialSpawn(self, ply, transition)

    ply:SetTeam(TEAM_UNASSIGNED)
    ply.HVM_HasChosenTeam = false
    ply.HVM_TeamPickerOpen = false
    ply.HVM_ChoosingTeam = true

    if ply:IsBot() then
        -- Bots cannot click Derma panels. Assign them automatically, preferring
        -- available monster places and falling back to Humans when full.
        timer.Simple(0.1, function()
            if not IsValid(ply) then return end

            local botTeam = HVM.Teams.ChooseBotTeam()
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

    self.BaseClass.PlayerSpawn(self, ply, transition)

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
    local teamConfig = HVM.Teams.GetConfig(teamID)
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

    HVM.Events.Emit("PlayerSpawned", ply, teamID)
end

-- These methods are also called from the inherited Sandbox spawn callbacks.
function GM:PlayerSetModel(ply)
    return apply_team_model(ply, HVM.Teams.GetConfig(ply:Team()))
end

function GM:PlayerLoadout(ply)
    -- Loadout is applied once, after the base spawn callbacks, in GM:PlayerSpawn.
    ply:StripWeapons()
    return true
end
