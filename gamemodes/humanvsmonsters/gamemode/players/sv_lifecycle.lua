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

-- Randomly choose among the least represented available classes in
-- either gameplay team. A small bot roster will cover different roles.
local function choose_bot_class(side,requester,excluded)
    if not HVM.Teams.IsPlayableTeam(side) then return end
    local counts={}
    for _,other in ipairs(player.GetAll()) do
        if other~=requester and IsValid(other) and other:IsBot() and other:Team()==side and other.HVM_ClassID then
            local id=other.HVM_ClassID
            counts[id]=(counts[id] or 0)+1
        end
    end
    local candidates,best={},math.huge
    for _,class in ipairs(HVM.Classes.List(side)) do
        if HVM.Classes.IsAvailable(class) and not (excluded and excluded[class.ID]) then
            local n=counts[class.ID] or 0
            if n<best then best=n;candidates={} end
            if n==best then candidates[#candidates+1]=class end
        end
    end
    if #candidates>0 then return candidates[math.random(#candidates)] end
end

local function retry_bot(ply,selected,teamID)
    if not ply:IsBot() or teamID~=HVM.Constants.Team.MONSTERS then return false end
    -- A locked round owns the reserved role and actual body transaction.
    -- Do not switch a bot's team/class and emit a spurious selection when
    -- the driver will reject a second, unpermitted Spawn.
    if HVM.Round and HVM.Round.CanChoose and not HVM.Round.CanChoose(ply) then return false end
    local tried=ply.HVM_BotTriedClasses or {}
    tried[selected.ID]=true
    ply.HVM_BotTriedClasses=tried
    local alternative=choose_bot_class(teamID,ply,tried)
    local side=teamID
    if not alternative then
        side=HVM.Constants.Team.HUMANS
        alternative=choose_bot_class(side,ply)
    end
    if not alternative then ply.HVM_BotTriedClasses=nil return false end
    ply.HVM_ClassID=alternative.ID
    ply.HVM_AbilityLoadout=nil
    HVM.Classes.PublishSelection(ply,alternative)
    if side~=teamID then
        ply.HVM_BotTriedClasses=nil
        ply:SetTeam(side)
        HVM.Events.Emit("PlayerJoinedTeam",ply,side,teamID)
        HVM.Teams.BroadcastPickerState()
    end
    ply:Spawn()
    return true
end

-- Reusable bot assignment: the round driver may defer a new bot until the
-- next editable/warmup phase instead of giving it an extra life in a hunt.
function HVM.Teams.AssignBot(ply)
    if not IsValid(ply) or not ply:IsBot() or ply.HVM_HasChosenTeam
        or (HVM.Round and HVM.Round.QueueJoin and HVM.Round.QueueJoin(ply)) then return false end
    local botTeam=HVM.Round and HVM.Round.UsesRoleLottery and HVM.Round.UsesRoleLottery() and HVM.Constants.Team.HUMANS or HVM.Teams.ChooseBotTeam()
    local class=choose_bot_class(botTeam,ply)
    if not class then botTeam=HVM.Constants.Team.HUMANS;class=choose_bot_class(botTeam,ply) end
    if not class then HVM.Log.Warn("No available class for bot "..ply:Nick());return false end
    ply.HVM_HasChosenTeam=true
    ply.HVM_ChoosingTeam=false
    ply.HVM_BotTriedClasses=nil
    ply.HVM_ClassID=class.ID
    if botTeam==HVM.Constants.Team.HUMANS then ply.HVM_HumanPreference={Team=botTeam,ClassID=class.ID,Loadout=HVM.Classes.ValidateLoadout(class,{})} end
    HVM.Classes.PublishSelection(ply,class)
    ply:SetTeam(botTeam)
    ply:Spawn()
    HVM.Events.Emit("PlayerJoinedTeam",ply,botTeam,nil)
    HVM.Log.Info("Bot "..ply:Nick().." automatically joined "..tostring(team.GetName(botTeam) or botTeam)..".")
    HVM.Teams.BroadcastPickerState()
    return true
end

function GM:PlayerInitialSpawn(ply, transition)
    self.BaseClass.PlayerInitialSpawn(self, ply, transition)

    ply:SetTeam(TEAM_UNASSIGNED)
    HVM.Classes.PublishSelection(ply,nil)
    ply.HVM_HasChosenTeam = false
    ply.HVM_TeamPickerOpen = false
    ply.HVM_ChoosingTeam = true

    if HVM.Round and HVM.Round.QueueJoin and HVM.Round.QueueJoin(ply) then return end
    if ply:IsBot() then
        timer.Simple(0.1,function()
            if IsValid(ply) then HVM.Teams.AssignBot(ply) end
        end)
        return
    end

    timer.Simple(1.25, function()
        if not IsValid(ply) or ply.HVM_HasChosenTeam == true or ply.HVM_PendingSelection then return end
        if HVM.Round and HVM.Round.QueueJoin and HVM.Round.QueueJoin(ply) then return end
        HVM.Teams.OpenPicker(ply)
        HVM.Teams.BroadcastPickerState()
    end)
end

local function failed_spawn(ply, pending, err, spawnSerial, teamID)
    local reason="Не удалось создать монстра: "..tostring(err)
    ply:ChatPrint(reason)
    if pending and HVM.Teams.FailPendingSelection(ply,pending,reason) then return end
    if not pending and HVM.Round and HVM.Round.FailCommittedSpawn
        and HVM.Round.FailCommittedSpawn(ply,spawnSerial,teamID) then return end
    HVM.Teams.ResetToPicker(ply)
end

function GM:PlayerSpawn(ply, transition)
    if HVM.Round and HVM.Round.BeforePlayerSpawn and HVM.Round.BeforePlayerSpawn(ply) then return end
    -- Invalidate callbacks even when this spawn becomes unassigned.
    ply.HVM_SpawnSerial = (ply.HVM_SpawnSerial or 0) + 1
    local spawnSerial = ply.HVM_SpawnSerial
    ply.HVM_LoadoutPending=true
    local pending = ply.HVM_PendingSelection
    if HVM.Monsters then HVM.Monsters.Cleanup(ply) end
    if ply.HVM_DutyRestrictedReturn then
        HVM.AdminDuty.ApplySuspended(ply)
        return
    end
    if HVM.Teams.IsAdministrativeTeam(ply:Team()) then
        HVM.Classes.PublishSelection(ply,nil)
        ply.HVM_ActiveAbilities=nil
        for index=1,3 do ply:SetNW2String("HVM.Ability."..index,"") end
        if HVM.AdminDuty.IsAuthorizedDuty(ply) and HVM.AdminDuty.GetModel() then
            self.BaseClass.PlayerSpawn(self,ply,transition)
            HVM.AdminDuty.ApplySpawn(ply,spawnSerial)
            timer.Simple(0,function()
                if IsValid(ply) and ply.HVM_SpawnSerial==spawnSerial then
                    if not HVM.AdminDuty.ApplySpawn(ply,spawnSerial) and HVM.Teams.IsAdministrativeTeam(ply:Team()) then
                        HVM.AdminDuty.Exit(ply,true)
                    end
                end
            end)
        else
            -- An external SetTeam or rank change must not leave a privileged
            -- body active. Hide/strip until the safe return runs.
            ply:StripWeapons()
            ply:SetNoDraw(true);ply:DrawShadow(false);ply:SetNotSolid(true)
            ply:GodEnable()
            timer.Simple(0,function()
                if IsValid(ply) and ply.HVM_SpawnSerial==spawnSerial and HVM.Teams.IsAdministrativeTeam(ply:Team()) then
                    HVM.AdminDuty.Exit(ply,true)
                end
            end)
        end
        return
    end
    if not HVM.Teams.IsPlayableTeam(ply:Team()) then
        HVM.Classes.PublishSelection(ply,nil)
        ply.HVM_ActiveAbilities=nil
        for index=1,3 do ply:SetNW2String("HVM.Ability."..index,"") end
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
        selected = ply:IsBot() and choose_bot_class(ply:Team(),ply) or HVM.Classes.Default(ply:Team())
    end
    if not selected or (pending and selected.ID~=pending.classID) then
        failed_spawn(ply,pending,"Класс недоступен.")
        return
    end
    ply.HVM_ClassID = selected.ID
    ply.HVM_ActiveAbilities = HVM.Classes.ValidateLoadout(selected, ply.HVM_AbilityLoadout)
        or HVM.Classes.ValidateLoadout(selected)
    for index = 1, 3 do
        ply:SetNW2String("HVM.Ability." .. index, ply.HVM_ActiveAbilities[index] or "")
    end
    HVM.Classes.PublishSelection(ply,selected)
    self.BaseClass.PlayerSpawn(self, ply, transition)

    -- The base Sandbox spawn path can apply its player class/model/loadout.
    -- Re-apply our team presentation after it has completed so our settings win.
    ply:SetNoDraw(pending~=nil)
    ply:DrawShadow(pending==nil)
    ply:SetNotSolid(pending~=nil)
    ply:SetMoveType(MOVETYPE_WALK)
    ply:SetCollisionGroup(COLLISION_GROUP_PLAYER)
    if pending then ply:GodEnable() else ply:GodDisable() end

    -- Preserve the inherited engine point before the optional authored
    -- point; the round's final hull check may need a safe fallback.
    if HVM.Round and HVM.Round.IsDriving and HVM.Round.IsDriving() then
        ply.HVM_RoundBaseSpawn={Pos=ply:GetPos(),Ang=ply:EyeAngles()}
    end
    if HVM.Spawns then HVM.Spawns.ApplyTeamSpawn(ply) end

    local teamID = ply:Team()
    local teamConfig = HVM.Teams.GetConfig(teamID)
    -- A zero-delay task runs after the inherited spawn callbacks, avoiding
    -- Sandbox hooks or other spawn callbacks overwriting our model/loadout.
    timer.Simple(0, function()
        if not IsValid(ply) or ply.HVM_SpawnSerial ~= spawnSerial then return end
        if HVM.Round and HVM.Round.IsRestricted and HVM.Round.IsRestricted(ply) then
            HVM.Round.SuspendRestricted(ply,true,true);return
        end
        if ply:Team() ~= teamID or not ply:Alive() then
            if pending and ply.HVM_PendingSelection==pending then
                failed_spawn(ply,pending,"Спавн прерван.")
            end
            return
        end
        if pending and ply.HVM_PendingSelection~=pending then return end

        apply_team_model(ply, teamConfig)
        if (selected.Backend or "player") ~= "player" then
            if pending then
                -- Restore the provider's original start conditions in this
                -- synchronous call. The damage gate still treats the pending
                -- player proxy as non-combatant until the body commits.
                ply:SetNoDraw(false)
                ply:DrawShadow(true)
                ply:SetNotSolid(false)
                ply:GodDisable()
            end
            local ok, err = HVM.Monsters.SpawnBody(ply, selected)
            if not ok then
                if retry_bot(ply,selected,teamID) then return end
                failed_spawn(ply,pending,err,spawnSerial,teamID)
                return
            end
            -- Publish the actual mounted variant once the new body exists.
            -- Other clients may still have the previous NW2 entity for a tick.
            local body=HVM.Monsters.GetBody(ply)
            HVM.Classes.PublishSelection(ply,selected,IsValid(body) and body:GetModel() or nil)
            ply.HVM_BotTriedClasses=nil
        else
            ply.HVM_BotTriedClasses=nil
            apply_team_loadout(ply, teamConfig)
        end

        if HVM.AdminDuty then HVM.AdminDuty.RestoreVitals(ply,selected) end
        if pending then HVM.Teams.CompletePendingSelection(ply,pending) end
        ply.HVM_LoadoutPending=nil
        HVM.Events.Emit("PlayerSpawned", ply, teamID)
        HVM.Log.Info("Applied " .. tostring(teamConfig.Key) .. " model/loadout to " .. ply:Nick() .. ".")
    end)
end

function GM:PlayerDeathThink(ply)
    if HVM.Round and HVM.Round.HandleDeathThink and HVM.Round.HandleDeathThink(ply) then return end
    if self.BaseClass.PlayerDeathThink then return self.BaseClass.PlayerDeathThink(self,ply) end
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
