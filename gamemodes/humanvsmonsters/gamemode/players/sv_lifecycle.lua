local function apply_team_model(ply, teamConfig)
    if not IsValid(ply) or not teamConfig then return false end

    local class = HVM.Classes.ForPlayer(ply)
    -- Possessed creatures have their own model. Keep the hidden player ordinary.
    local model = (class and not class.EntityClass and class.Model) or teamConfig.Model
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

    ply:RemoveAllAmmo()
    local class = HVM.Classes.ForPlayer(ply)
    local equipment = class and class.Weapons or { teamConfig.DefaultWeapon or "weapon_fists" }
    for _, weaponClass in ipairs(equipment) do
        -- Native Source weapons are not necessarily in the Lua weapons registry.
        local weapon = ply:Give(weaponClass)
        if not IsValid(weapon) then
            HVM.Log.Warn("Missing class weapon: " .. weaponClass)
        end
    end
    if class and class.Ammo then
        for ammo, count in pairs(class.Ammo) do
            local id = isstring(ammo) and game.GetAmmoID(ammo) or -1
            if id < 0 or not isnumber(count) or count <= 0 or count ~= count or count == math.huge then
                HVM.Log.Warn("Invalid class ammo: " .. tostring(class.ID) .. " / " .. tostring(ammo) .. " = " .. tostring(count))
            else
                ply:GiveAmmo(math.floor(count), id, true)
            end
        end
    end
    if equipment[1] then ply:SelectWeapon(equipment[1]) end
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
            local class = HVM.Classes.Default(botTeam)
            if not class then
                botTeam = HVM.Constants.Team.HUMANS
                class = HVM.Classes.Default(botTeam)
            end
            if not class then
                HVM.Log.Warn("No available class for bot " .. ply:Nick())
                return
            end
            ply.HVM_HasChosenTeam = true
            ply.HVM_ChoosingTeam = false
            ply:SetTeam(botTeam)
            ply.HVM_ClassID = class.ID
            ply:Spawn()
            HVM.Events.Emit("PlayerJoinedTeam", ply, botTeam, nil)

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
    if HVM.Monsters then HVM.Monsters.Cleanup(ply) end
    if not HVM.Teams.IsPlayableTeam(ply:Team()) then
        ply:StripWeapons()
        ply:SetNoDraw(true)
        ply:DrawShadow(false)
        ply:SetNotSolid(true)
        ply:SetMoveType(MOVETYPE_NOCLIP)
        ply:GodEnable()
        return
    end

    local selected = HVM.Classes.Get(ply.HVM_ClassID)
    if not selected or selected.Team ~= ply:Team() or selected.Enabled == false then
        selected = HVM.Classes.Default(ply:Team())
    end
    if not selected then return end
    ply.HVM_ClassID = selected.ID
    ply.HVM_ActiveAbilities = HVM.Classes.ValidateLoadout(selected, ply.HVM_AbilityLoadout)
        or HVM.Classes.ValidateLoadout(selected)
    for index = 1, 3 do
        ply:SetNW2String("HVM.Ability." .. index, ply.HVM_ActiveAbilities[index] or "")
    end
    ply:SetNW2String("HVM.Class", selected.ID)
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
        if (selected.Backend or "player") ~= "player" then
            local ok, err = HVM.Monsters.SpawnBody(ply, selected)
            if not ok then
                ply:ChatPrint("Не удалось создать монстра: " .. tostring(err))
                ply.HVM_HasChosenTeam = false
                ply.HVM_ChoosingTeam = true
                ply:SetTeam(TEAM_UNASSIGNED)
                ply:SetNW2String("HVM.Class", "")
                ply:StripWeapons()
                ply:SetNoDraw(true)
                ply:SetNotSolid(true)
                ply:GodEnable()
                HVM.Teams.OpenPicker(ply)
                HVM.Teams.BroadcastPickerState()
            end
        else
            apply_team_loadout(ply, teamConfig)
        end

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
