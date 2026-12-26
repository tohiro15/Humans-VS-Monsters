-- Shared permission policy; server alone changes duty/team or movement.
HVM.AdminDuty=HVM.AdminDuty or {}
local duty=HVM.AdminDuty
duty.NoclipOutsidePermission="hvm_noclip_outside_duty"
duty.ModePermission="admin_mode"
duty.BasePermission="hvm_admin_base"

function duty.HasPermission(ply,name)
    return IsValid(ply) and ply:IsPlayer() and sam and sam.permissions
        and sam.permissions.exists and sam.permissions.exists(name)
        and type(ply.HasPermission)=="function" and ply:HasPermission(name)==true or false
end

function duty.IsAdministrative(ply)
    return IsValid(ply) and ply:IsPlayer() and HVM.Teams.IsAdministrativeTeam(ply:Team())
end
function duty.IsJailed(ply)
    return IsValid(ply) and type(ply.sam_get_nwvar)=="function" and ply:sam_get_nwvar("jailed",false)==true
end
function duty.IsFrozen(ply)
    return IsValid(ply) and type(ply.sam_get_nwvar)=="function" and ply:sam_get_nwvar("frozen",false)==true
end
function duty.IsRestricted(ply) return duty.IsJailed(ply) or duty.IsFrozen(ply) end
function duty.IsSuspended(ply)
    return IsValid(ply) and ply:IsPlayer() and
        (SERVER and ply.HVM_DutyRestrictedReturn~=nil or CLIENT and ply:GetNW2Bool("HVM.DutySuspended",false)) or false
end
function duty.IsNonCombatant(ply)
    return duty.IsAdministrative(ply) or duty.IsSuspended(ply)
end
function duty.HasModeAccess(ply)
    return IsValid(ply) and not ply:IsBot() and (HVM.Config.Administration or {}).Enabled~=false
        and HVM.Teams.GetAdministrativeTeam()~=nil and duty.HasPermission(ply,duty.ModePermission)
end
function duty.CanEnter(ply)
    if SERVER and HVM.Round and HVM.Round.Downed and HVM.Round.Downed.IsDowned(ply) then return false end
    return duty.HasModeAccess(ply) and not duty.IsRestricted(ply)
end
-- Selection of an owned service kit item does not grant tool use; the
-- existing SAM and HVM damage/StartCommand policies still authorize actions.
local dutyKit={"weapon_fists","weapon_physgun","gmod_tool"}
local dutyKitSet={}
for _,class in ipairs(dutyKit) do dutyKitSet[class]=true end
function duty.ServiceWeapons() return {unpack(dutyKit)} end
function duty.IsServiceWeapon(class) return dutyKitSet[class]==true end
local function authorized(ply)
    return duty.IsAdministrative(ply) and not duty.IsSuspended(ply) and duty.CanEnter(ply)
        and (not SERVER or duty.IsAuthorizedDuty and duty.IsAuthorizedDuty(ply))
end
function duty.CanUseSandboxTool(ply,section)
    local access=HVM.Access
    return authorized(ply) and access and access.HasSpawnMenuOverride(ply)
        and (not section or access.HasSection(ply,section)) or false
end
function duty.CanUsePossessor(ply)
    return authorized(ply) and ply:Alive() and duty.CanUseSandboxTool(ply,"weapons")
        and HVM.Access.HasSection(ply,"drgbase") or false
end
-- Native DrG possession is not an HVM gameplay body. Do not publish HVM.Body
-- for service NPCs (that would change roster ownership and combat stats).
function duty.GetManualBody(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    local get=ply.DrG_GetPossessing or ply.DrG_Possessing
    if not isfunction(get) then return end
    local body=get(ply)
    if not IsValid(body) or not body.IsDrGNextbot or body.HVM_BodyOwner
        or HVM.Monsters.GetBody(ply)==body then return end
    if not isfunction(body.GetPossessor) or body:GetPossessor()~=ply then return end
    return body
end
function duty.ManualAbilitiesAllowed()
    local state=HVM.Round and HVM.Round.GetState and HVM.Round.GetState()
    local phase=state and state.Phase
    return phase==nil or phase=="idle" or phase=="warmup"
end
function duty.CanSelectWeapon(ply,weapon)
    if not duty.IsAdministrative(ply) or duty.IsSuspended(ply) or not duty.CanEnter(ply)
        or not ply:Alive() or not IsValid(weapon) then return false end
    if SERVER and (not duty.IsAuthorizedDuty or not duty.IsAuthorizedDuty(ply) or weapon:GetOwner()~=ply) then return false end
    local class=weapon:GetClass()
    if duty.IsServiceWeapon(class) then return true end
    if class=="drgbase_possessor" then return duty.CanUsePossessor(ply) end
    if class=="drgbase_possession" then return duty.CanUsePossessor(ply) and IsValid(duty.GetManualBody(ply)) or false end
    return duty.CanUseSandboxTool(ply,"weapons")
end
-- Shared prediction policy. Filtering on both sides avoids rapid rejected
-- attack animations/sounds when staff hold a noncombatant weapon.
function duty.FilterCommand(ply,cmd)
    if not duty.IsNonCombatant(ply) then return end
    local weapon=ply:GetActiveWeapon()
    local name=IsValid(weapon) and weapon:GetClass() or ""
    local toolAllowed=authorized(ply)
        and (name=="weapon_physgun" and (duty.CanUseSandboxTool(ply) or duty.HasPermission(ply,"can_physgun_players"))
            or name=="gmod_tool" and duty.CanUseSandboxTool(ply,"tools")
            or name=="drgbase_possessor" and duty.CanUsePossessor(ply))
    -- Native service possession permits movement/view. During an ongoing
    -- hunt, no monster attack buttons are admitted from administrative duty.
    if name=="drgbase_possession" and duty.CanUsePossessor(ply) and IsValid(duty.GetManualBody(ply)) then
        toolAllowed=duty.ManualAbilitiesAllowed()
        if not toolAllowed then
            cmd:RemoveKey(IN_JUMP);cmd:RemoveKey(IN_DUCK);cmd:RemoveKey(IN_USE)
        end
    end
    if not toolAllowed then
        cmd:RemoveKey(IN_ATTACK);cmd:RemoveKey(IN_ATTACK2);cmd:RemoveKey(IN_RELOAD)
    end
    if not toolAllowed and not duty.CanUseSandboxTool(ply) then cmd:RemoveKey(IN_USE) end
end
hook.Add("StartCommand","HVM.AdminDuty.NonCombatant",duty.FilterCommand)
if CLIENT then
    hook.Add("CreateMove","HVM.AdminDuty.PredictedNonCombatant",function(cmd)
        duty.FilterCommand(LocalPlayer(),cmd)
    end)
end
-- Extended observation is a private staff overlay, never a duty/role change.
-- Shared policy controls presentation too; only the server grants packets.
function duty.CanUseAdminSpectate(ply,legacyPermission)
    local config=(HVM.Config.Administration or {}).Spectate or {}
    if config.Enabled~=true or not IsValid(ply) or not ply:IsPlayer() or ply:IsBot()
        or duty.IsRestricted(ply) or duty.IsSuspended(ply)
        or not duty.HasModeAccess(ply) or not duty.HasPermission(ply,"hvm_admin_spectate")
        or legacyPermission and not duty.HasPermission(ply,legacyPermission) then return false end
    if duty.IsAdministrative(ply) then
        return ply:Alive() and (not SERVER or duty.IsAuthorizedDuty and duty.IsAuthorizedDuty(ply)) or false
    end
    if not duty.HasPermission(ply,duty.NoclipOutsidePermission)
        or ply:GetNW2Bool("HVM.Round.Blackout",false) then return false end
    local round=HVM.Round
    local free=round and (SERVER and round.CanFreeObserve or CLIENT and round.IsClientFreeObserver)
    if free and TEAM_SPECTATOR~=nil and ply:Team()==TEAM_SPECTATOR and free(ply) then return true end
    if not ply:Alive() or ply.HVM_PendingSelection or not HVM.Teams.IsPlayableTeam(ply:Team()) then return false end
    local record=SERVER and round and round.GetParticipant and round.GetParticipant(ply)
    local status=record and record.Status or CLIENT and ply:GetNW2String("HVM.Round.Status","")
    return not status or status=="" or status=="alive"
end

function duty.CanNoClip(ply)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or ply:InVehicle()
        or duty.IsRestricted(ply) or not duty.HasPermission(ply,"can_noclip") then return false end
    if duty.IsAdministrative(ply) then return duty.CanEnter(ply) end
    if SERVER and HVM.Round and HVM.Round.CanInteract and not HVM.Round.CanInteract(ply) then return false end
    return HVM.Teams.IsPlayableTeam(ply:Team()) and not ply.HVM_PendingSelection
        and not IsValid(HVM.Monsters.GetBody(ply))
        and duty.HasPermission(ply,duty.NoclipOutsidePermission)
end

local function register()
    if sam and sam.permissions and sam.permissions.exists and sam.permissions.add
        and not sam.permissions.exists(duty.NoclipOutsidePermission) then
        sam.permissions.add(duty.NoclipOutsidePermission,"Other","superadmin")
    end
    if sam and sam.permissions and sam.permissions.exists and sam.permissions.add then
        if not sam.permissions.exists(duty.BasePermission) then
            sam.permissions.add(duty.BasePermission,"Other","admin")
        end
        if sam.command and sam.command.new and sam.command.get_command and not sam.command.get_command("adminbase") then
            sam.command.new("adminbase")
                :SetCategory("Other"):SetPermission(duty.BasePermission,"admin"):DisallowConsole()
                :Help("Вернуться на настроенную базу администрации.")
                :OnExecute(function(ply)
                    if SERVER and HVM.AdminDuty.TeleportBase then
                        local _,message=HVM.AdminDuty.TeleportBase(ply)
                        if IsValid(ply) and message then ply:ChatPrint(message) end
                    end
                end):End()
            -- End registers a Commands category; keep the rank checkbox in Other.
            sam.permissions.add(duty.BasePermission,"Other","admin")
        end
    end
    -- Replace the native SAM positive hook rather than racing another hook
    -- whose explicit true would bypass a later HVM denial. SAM's Jail policy
    -- is checked here too. Engine's internal unassigned picker noclip is
    -- not exposed as a player-controlled toggle.
    hook.Add("PlayerNoClip","SAM.CanNoClip",function(ply,on)
        if not IsValid(ply) or not ply:IsPlayer() then return false end
        if not HVM.Teams.IsPlayableTeam(ply:Team()) and not duty.IsAdministrative(ply) then return false end
        if SERVER and not duty.IsAdministrative(ply) and HVM.Round and HVM.Round.CanInteract
            and not HVM.Round.CanInteract(ply) then return false end
        if on==false then return not duty.IsRestricted(ply) end
        return duty.CanNoClip(ply)
    end)
    -- SAM's positive, priority physgun-player hook can otherwise preempt
    -- our general deny hook. Guard that exact native handler, preserving its
    -- permissions/immunity and original priority for non-duty players.
    local all=hook.GetTable and hook.GetTable()
    local native=all and all.PhysgunPickup and all.PhysgunPickup["SAM.CanPhysgunPlayer"]
    if native and sam and sam.hook_first then
        local state=duty.PhysgunHook or {}
        local original=native==state.callback and state.original or native
        local callback=function(ply,target,...)
            -- The SAM hook only owns player targets; let HVM prop ownership run.
            if not IsValid(target) or not target:IsPlayer() then return original(ply,target,...) end
            -- Duty may use authorized SAM physgun moderation; a suspended
            -- punishment return must never acquire tool access.
            if duty.IsSuspended(ply) or duty.IsSuspended(target)
                or duty.IsAdministrative(ply) and (duty.IsRestricted(ply) or not duty.HasModeAccess(ply))
                or duty.IsAdministrative(target) and duty.IsRestricted(target) then return false end
            if SERVER and not duty.IsAdministrative(ply) and HVM.Round and HVM.Round.CanInteract
                and (not HVM.Round.CanInteract(ply) or not HVM.Round.CanInteract(target)) then return false end
            return original(ply,target,...)
        end
        duty.PhysgunHook={original=original,callback=callback}
        sam.hook_first("PhysgunPickup","SAM.CanPhysgunPlayer",callback)
    end
end
register()
hook.Add("OnReloaded","HVM.AdminDuty.Permission",register)
hook.Add("InitPostEntity","HVM.AdminDuty.Permission",register)
