-- Server-authoritative SAM duty mode. No client command or net message
-- grants the administrative team; use the existing SAM admin/unadmin.
local duty=HVM.AdminDuty
local stockModel="models/player/skeleton.mdl"
local function cfg() return HVM.Config.Administration or {} end
local function sample(ply)
    if HVM.AdminActivity and HVM.AdminActivity.SamplePlayer then HVM.AdminActivity.SamplePlayer(ply) end
end
local function tell(ply,message)
    if IsValid(ply) and ply:IsPlayer() then ply:ChatPrint(message)
    else HVM.Log.Warn(message) end
end
local function uncloak(ply)
    if type(ply.sam_uncloak)=="function" then ply:sam_uncloak() end
end
local function clear_abilities(ply)
    ply.HVM_ActiveAbilities=nil
    for i=1,3 do ply:SetNW2String("HVM.Ability."..i,"") end
end
function duty.GetModel()
    local side=HVM.Teams.GetAdministrativeTeam()
    local model=side and side.Model
    if isstring(model) and util.IsValidModel(model) then return model end
    if util.IsValidModel(stockModel) then return stockModel end
end

local function capture(ply)
    local side=ply:Team()
    local class=HVM.Classes.Get(ply.HVM_ClassID)
    if not ply.HVM_HasChosenTeam or not HVM.Teams.IsPlayableTeam(side)
        or not class or class.Team~=side or not HVM.Classes.IsAvailable(class) then return end
    local saved={teamID=side,classID=class.ID}
    if ply.HVM_AbilityLoadout then
        saved.loadout={}
        for i,id in ipairs(ply.HVM_AbilityLoadout) do saved.loadout[i]=id end
    end
    -- Do not use duty as a free refill. Preserve at most the previous
    -- living combatant's health/armor and the class's old ammo/clips.
    if not ply:Alive() then return saved end
    local body=HVM.Monsters.GetBody(ply) or ply
    saved.health=math.max(1,body:Health())
    if body==ply then
        saved.armor=ply:Armor()
        saved.ammo={}
        for name in pairs(class.Ammo or {}) do
            local id=game.GetAmmoID(name)
            if id>=0 then saved.ammo[id]=ply:GetAmmoCount(id) end
        end
        saved.clips={}
        for _,weapon in ipairs(ply:GetWeapons()) do
            if IsValid(weapon) then saved.clips[weapon:GetClass()]={weapon:Clip1(),weapon:Clip2()} end
        end
    end
    return saved
end
function duty.RestoreVitals(ply,selected)
    local saved=ply.HVM_DutyReturnSnapshot
    ply.HVM_DutyReturnSnapshot=nil
    if not saved or saved.classID~=selected.ID or saved.teamID~=ply:Team() or not saved.health then return end
    local body=HVM.Monsters.GetBody(ply) or ply
    body:SetHealth(math.max(1,math.min(saved.health,body:Health())))
    if body==ply and saved.armor then
        ply:SetArmor(math.min(saved.armor,ply:Armor()))
        for id,amount in pairs(saved.ammo or {}) do ply:SetAmmo(math.min(amount,ply:GetAmmoCount(id)),id) end
        for _,weapon in ipairs(ply:GetWeapons()) do
            local clips=IsValid(weapon) and saved.clips and saved.clips[weapon:GetClass()]
            if clips then
                if clips[1]>=0 and weapon:Clip1()>=0 then weapon:SetClip1(math.min(clips[1],weapon:Clip1())) end
                if clips[2]>=0 and weapon:Clip2()>=0 then weapon:SetClip2(math.min(clips[2],weapon:Clip2())) end
            end
        end
    end
end

function duty.IsAuthorizedDuty(ply)
    return duty.IsAdministrative(ply) and ply.HVM_AdminDuty~=nil and duty.HasModeAccess(ply)
end

local function base_points()
    local side=HVM.Teams.GetAdministrativeTeam()
    return side and HVM.Spawns and HVM.Spawns.GetConfiguredPoints(side.Key)
end
function duty.HasConfiguredBase()
    for _,point in ipairs(base_points() or {}) do
        if istable(point) and isvector(point.Pos) then return true end
    end
    return false
end
function duty.TeleportBase(ply)
    if not duty.IsAuthorizedDuty(ply) or not duty.HasPermission(ply,duty.BasePermission)
        or not ply:Alive() or ply:InVehicle() or duty.IsRestricted(ply) then
        return false,"Нет доступа к телепорту на базу администрации."
    end
    if not duty.HasConfiguredBase() then
        return false,"На этой карте база администрации ещё не настроена."
    end
    local mins,maxs=ply:GetHull()
    if not isvector(mins) or not isvector(maxs) then return false,"Габариты игрока недоступны." end
    -- Exact configured pad only, no fallback into an arbitrary map location.
    -- Ground, world bounds and actual player-solid hull must all be safe.
    for _,point in ipairs(base_points() or {}) do
        if istable(point) and isvector(point.Pos) and util.IsInWorld(point.Pos) then
            local floor=util.TraceLine({start=point.Pos+Vector(0,0,24),endpos=point.Pos-Vector(0,0,48),
                filter=ply,mask=MASK_PLAYERSOLID})
            if floor.Hit and not floor.StartSolid and floor.HitNormal.z>=0.7 then
                local pos=floor.HitPos+Vector(0,0,2)
                if util.IsInWorld(pos) and HVM.Monsters.HasRoom(ply,ply,pos,mins,maxs) then
                    ply:SetVelocity(-ply:GetVelocity())
                    ply:SetPos(pos)
                    if isangle(point.Ang) then ply:SetEyeAngles(point.Ang) end
                    return true,"Вы на базе администрации."
                end
            end
        end
    end
    return false,"Точка базы занята или небезопасна. Телепорт отменён."
end

-- The base/addon deferred spawn pass may inject weapons/ammo after our
-- immediate setup. Reconcile only if the service kit actually changed.
local function has_service_kit(ply,kit)
    local seen,count={},0
    for _,weapon in ipairs(ply:GetWeapons()) do
        if not IsValid(weapon) then return false end
        local class=weapon:GetClass()
        if seen[class] or not duty.IsServiceWeapon(class) then return false end
        seen[class]=true;count=count+1
    end
    if count~=#kit then return false end
    local ammo=ply:GetAmmo()
    if not istable(ammo) then return false end
    for _,amount in pairs(ammo) do if tonumber(amount) and tonumber(amount)>0 then return false end end
    return true
end
local function apply_service_kit(ply,serial)
    local state=ply.HVM_AdminDuty
    local kit=duty.ServiceWeapons()
    if serial~=nil and state.kitSerial==serial and has_service_kit(ply,kit) then return true end
    ply:StripWeapons()
    ply:RemoveAllAmmo()
    ply.HVM_GivingDutyKit=true
    local ok,err=pcall(function()
        for _,weapon in ipairs(kit) do
            if not IsValid(ply:Give(weapon)) then HVM.Log.Warn("Missing duty tool: "..weapon) end
        end
    end)
    -- An addon throwing from Give cannot strand the privileged pickup flag.
    ply.HVM_GivingDutyKit=nil
    if not ok then HVM.Log.Warn("Duty kit failed: "..tostring(err));return false end
    if not has_service_kit(ply,kit) then
        HVM.Log.Warn("Duty kit incomplete; retry or safe return required.")
        return false
    end
    state.kitSerial=serial
    ply:SelectWeapon("weapon_physgun")
    return true
end
function duty.ApplySpawn(ply,serial)
    if not duty.IsAuthorizedDuty(ply) or (serial and ply.HVM_SpawnSerial~=serial) then return false end
    local model=duty.GetModel()
    if not model then return false end
    util.PrecacheModel(model)
    ply:SetModel(model)
    ply:SetSkin(0)
    if ply.SetupHands then ply:SetupHands() end
    clear_abilities(ply)
    -- Native service tools are granted for duty. Their use/spawn still runs
    -- through existing SAM/Q/C/tool permissions, never a new grant.
    local kitReady=apply_service_kit(ply,serial)
    local cloaked=type(ply.sam_get_nwvar)=="function" and ply:sam_get_nwvar("cloaked",false)==true
    -- The entry command does not cloak. If staff explicitly cloaked later,
    -- a separate SAM command/state may still hide their own duty model.
    ply:SetNoDraw(cloaked==true)
    ply:DrawShadow(not cloaked)
    local restricted=duty.IsRestricted(ply)
    ply.HVM_AdminDuty.restricted=restricted
    ply:SetNotSolid(not restricted)
    ply:SetCollisionGroup(restricted and COLLISION_GROUP_PLAYER or COLLISION_GROUP_IN_VEHICLE)
    ply:SetNoTarget(true)
    ply:GodEnable()
    if duty.IsFrozen(ply) then ply:Lock()
    else ply:SetMoveType(duty.CanNoClip(ply) and MOVETYPE_NOCLIP or MOVETYPE_WALK) end
    ply:SetNW2Bool("HVM.AdminBaseConfigured",duty.HasConfiguredBase())
    if not kitReady then return false end -- noncombatant until the deferred retry
    if cfg().SpawnAtBase==true and ply.HVM_AdminDuty.baseSerial~=serial then
        ply.HVM_AdminDuty.baseSerial=serial
        duty.TeleportBase(ply) -- validated; an unconfigured pad does not relocate
    end
    return true
end

function duty.Enter(ply)
    if not duty.CanEnter(ply) then return false,"Нет доступа к режиму администрации." end
    if duty.IsAuthorizedDuty(ply) then return true,"Вы уже в режиме администрации." end
    if ply.HVM_PendingSelection or ply.HVM_DutyReturnSnapshot or ply.HVM_DutyRestrictedReturn then
        return false,"Дождитесь окончания смены класса."
    end
    if ply:InVehicle() then return false,"Сначала выйдите из транспорта." end
    local side=HVM.Teams.GetAdministrativeTeam()
    if not side or not duty.GetModel() then return false,"Модель администрации недоступна." end
    sample(ply)
    if HVM.AdminSpectate and HVM.AdminSpectate.Disable then HVM.AdminSpectate.Disable(ply) end
    ply.HVM_AdminDuty={saved=capture(ply)}
    HVM.Teams.CloseForDuty(ply)
    ply.HVM_HasChosenTeam=true
    ply.HVM_ClassID=nil
    ply.HVM_AbilityLoadout=nil
    clear_abilities(ply)
    uncloak(ply)
    ply:SetTeam(side.ID)
    ply:Spawn() -- regular lifecycle cleans any managed DrG/VJ body first
    sample(ply)
    HVM.Teams.BroadcastPickerState()
    HVM.Events.Emit("AdminDutyChanged",ply,true)
    return true,"Вы заступили в режим администрации."
end

-- A forced revocation during a real SAM punishment must remove the duty
-- privilege immediately without spawning out of jail or resetting freeze.
-- Wait in place in the unassigned, non-combatant state until SAM releases it.
function duty.ApplySuspended(ply)
    ply:StripWeapons();ply:RemoveAllAmmo()
    clear_abilities(ply)
    HVM.Classes.PublishSelection(ply,nil)
    ply:GodDisable();ply:SetNoTarget(false);ply:SetNotSolid(false)
    ply:SetNoDraw(false);ply:DrawShadow(true);ply:SetCollisionGroup(COLLISION_GROUP_PLAYER)
    if duty.IsFrozen(ply) then ply:Lock()
    else ply:SetMoveType(MOVETYPE_WALK) end
    if duty.IsJailed(ply) and isvector(ply.sam_jail_pos) then ply:SetPos(ply.sam_jail_pos) end
end

function duty.Exit(ply,forced)
    if not IsValid(ply) or not ply:IsPlayer() then return false,"Нет игрока." end
    if not duty.IsAdministrative(ply) and not ply.HVM_AdminDuty then
        return false,"Вы не в режиме администрации."
    end
    if not forced and not duty.HasPermission(ply,duty.ModePermission) then
        return false,"Нет доступа к режиму администрации."
    end
    if not forced and duty.IsRestricted(ply) then
        return false,"Сначала дождитесь снятия ограничения SAM."
    end
    sample(ply)
    if HVM.AdminSpectate and HVM.AdminSpectate.Disable then HVM.AdminSpectate.Disable(ply) end
    local state=ply.HVM_AdminDuty
    ply.HVM_AdminDuty=nil
    ply:SetNW2Bool("HVM.AdminBaseConfigured",false)
    ply.HVM_PendingSelection=nil
    ply.HVM_DutyReturnSnapshot=nil
    uncloak(ply)
    ply:GodDisable()
    ply:SetNoTarget(false)
    ply:SetNotSolid(false)
    ply:SetCollisionGroup(COLLISION_GROUP_PLAYER)
    if forced and duty.IsRestricted(ply) then
        ply.HVM_DutyRestrictedReturn={saved=state and state.saved}
        ply:SetNW2Bool("HVM.DutySuspended",true)
        ply.HVM_HasChosenTeam=false;ply.HVM_ChoosingTeam=true
        ply.HVM_ClassID=nil;ply.HVM_AbilityLoadout=nil
        ply:SetTeam(TEAM_UNASSIGNED)
        duty.ApplySuspended(ply)
        sample(ply)
        HVM.Teams.BroadcastPickerState()
        HVM.Events.Emit("AdminDutyChanged",ply,false)
        return true,"Право отозвано. Возвращение в игру после снятия ограничения SAM."
    end
    ply:SetMoveType(MOVETYPE_WALK)
    -- Revalidate the saved class/loadout and the monster capacity. An
    -- unavailable/full saved role falls back to the ordinary picker.
    local restored=HVM.Teams.RestoreDutySelection(ply,state and state.saved)
    sample(ply)
    HVM.Events.Emit("AdminDutyChanged",ply,false)
    if forced then tell(ply,"Режим администрации завершён: право отозвано или режим выключен.") end
    return true,restored and "Вы вернулись в игру." or "Выберите игровую команду."
end

function duty.HandleDeath(ply)
    if not duty.IsNonCombatant(ply) then return false end
    local serial=ply.HVM_SpawnSerial
    timer.Simple(0.1,function()
        if not IsValid(ply) or ply.HVM_SpawnSerial~=serial or not duty.IsNonCombatant(ply) then return end
        if duty.IsAdministrative(ply) and not duty.IsAuthorizedDuty(ply) then duty.Exit(ply,true)
        elseif not ply:Alive() then ply:Spawn() end
    end)
    return true
end

-- Preserve the genuine SAM command descriptors, arguments, permissions,
-- targeting/immunity, and command reporting. Only the implementation
-- of admin/unadmin (which formerly auto-cloaked) is replaced.
duty.WrappedSAM=duty.WrappedSAM or setmetatable({},{__mode="k"})
local wrapped=duty.WrappedSAM
local function bind(name,command)
    if (name~="admin" and name~="unadmin" and name~="noclip")
        or not command or type(command.on_execute)~="function" then return end
    local prior=wrapped[command]
    local original=prior and command.on_execute==prior.callback and prior.original or command.on_execute
    local callback
    if name=="noclip" then
        callback=function(ply,targets)
            if not targets then return end
            local allowed={}
            for key,value in pairs(targets) do if type(key)~="number" then allowed[key]=value end end
            for _,target in ipairs(targets) do
                if IsValid(target) and target:IsPlayer()
                    and (HVM.Teams.IsPlayableTeam(target:Team()) or duty.IsAdministrative(target))
                    and not target.HVM_PendingSelection and not IsValid(HVM.Monsters.GetBody(target))
                    and not duty.IsRestricted(target)
                    and (target:GetMoveType()==MOVETYPE_NOCLIP
                        or (target:GetMoveType()==MOVETYPE_WALK and duty.CanNoClip(target))) then
                    allowed[#allowed+1]=target
                else
                    tell(ply,"Ноуклип для выбранного игрока недоступен вне разрешённого режима.")
                end
            end
            if #allowed>0 then return original(ply,allowed) end
        end
    else
        callback=function(ply)
            local success,message
            if name=="admin" then success,message=duty.Enter(ply)
            else success,message=duty.Exit(ply,false) end
            if message then tell(ply,message) end
            return success
        end
    end
    wrapped[command]={original=original,callback=callback}
    command.on_execute=callback
end
local function install_sam()
    if not sam or not sam.command or not sam.command.get_command then return end
    for _,name in ipairs({"admin","unadmin","noclip"}) do bind(name,sam.command.get_command(name)) end
end
hook.Add("SAM.CommandAdded","HVM.AdminDuty.SAM",bind)
hook.Add("SAM.CommandModified","HVM.AdminDuty.SAM",bind)
hook.Add("OnReloaded","HVM.AdminDuty.SAM",install_sam)
install_sam()
timer.Simple(0,install_sam)

-- Noncombatant damage protection is independent of admin tool rights.
-- A real duty administrator retains the exact existing SAM/Q/C privileges;
-- only a suspended punishment return has all administrative tools blocked.
local function deny_duty(ply)
    if duty.IsNonCombatant(ply) then return false end
end
for _,event in ipairs({"CanPlayerEnterVehicle","GravGunPickupAllowed","GravGunPunt","CanPlayerSuicide"}) do
    hook.Add(event,"HVM.AdminDuty.NonCombatant",deny_duty)
end
local function sandbox_right(ply,section)
    return duty.IsAuthorizedDuty(ply) and not duty.IsRestricted(ply) and HVM.Access.HasSpawnMenuOverride(ply)
        and (not section or HVM.Access.HasSection(ply,section))
end
hook.Add("PlayerUse","HVM.AdminDuty.NonCombatant",function(ply)
    if duty.IsNonCombatant(ply) and not sandbox_right(ply) then return false end
end)
hook.Add("PlayerCanPickupWeapon","HVM.AdminDuty.NonCombatant",function(ply)
    if ply.HVM_GivingDutyKit and duty.IsAuthorizedDuty(ply) then return end
    if duty.IsNonCombatant(ply) and not sandbox_right(ply,"weapons") then return false end
end)
-- GM:PlayerSwitchWeapon returns TRUE to veto; authorized switches retain
-- native prediction/deploy. Nothing here gives or activates an unowned SWEP.
hook.Add("PlayerSwitchWeapon","HVM.AdminDuty.SelectWeapon",function(ply,_,weapon)
    if duty.IsNonCombatant(ply) and not duty.CanSelectWeapon(ply,weapon) then return true end
end)
hook.Add("PlayerCanPickupItem","HVM.AdminDuty.NonCombatant",function(ply)
    if duty.IsNonCombatant(ply) and not sandbox_right(ply,"entities") then return false end
end)
hook.Add("PlayerSilentDeath","HVM.AdminDuty.Death",function(ply) duty.HandleDeath(ply) end)
hook.Add("StartCommand","HVM.AdminDuty.NonCombatant",function(ply,cmd)
    if not duty.IsNonCombatant(ply) then return end
    local weapon=ply:GetActiveWeapon()
    local name=IsValid(weapon) and weapon:GetClass() or ""
    local toolAllowed=duty.IsAuthorizedDuty(ply) and not duty.IsRestricted(ply)
        and (name=="weapon_physgun" and (sandbox_right(ply) or duty.HasPermission(ply,"can_physgun_players"))
            or name=="gmod_tool" and sandbox_right(ply,"tools"))
    -- Fists/ordinary guns acquired through admin Q-menu remain inert as
    -- combat weapons. Physgun/toolgun invoke their normal permission hooks.
    if not toolAllowed then
        cmd:RemoveKey(IN_ATTACK);cmd:RemoveKey(IN_ATTACK2);cmd:RemoveKey(IN_RELOAD)
    end
    if not toolAllowed and not sandbox_right(ply) then cmd:RemoveKey(IN_USE) end
end)

local function recheck(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    if ply.HVM_DutyRestrictedReturn then
        if duty.IsRestricted(ply) then return end
        local saved=ply.HVM_DutyRestrictedReturn.saved
        ply.HVM_DutyRestrictedReturn=nil
        ply:SetNW2Bool("HVM.DutySuspended",false)
        sample(ply)
        HVM.Teams.RestoreDutySelection(ply,saved)
        sample(ply)
        return
    end
    if duty.IsAdministrative(ply) or ply.HVM_AdminDuty then
        if not duty.IsAuthorizedDuty(ply) then duty.Exit(ply,true);return end
        if ply:Alive() and type(ply.HasGodMode)=="function" and not ply:HasGodMode() then ply:GodEnable() end
        local hasBase=duty.HasConfiguredBase()
        if ply:GetNW2Bool("HVM.AdminBaseConfigured",false)~=hasBase then ply:SetNW2Bool("HVM.AdminBaseConfigured",hasBase) end
        local restricted=duty.IsRestricted(ply)
        if ply.HVM_AdminDuty.restricted~=restricted then
            ply.HVM_AdminDuty.restricted=restricted
            ply:SetNotSolid(not restricted)
            ply:SetCollisionGroup(restricted and COLLISION_GROUP_PLAYER or COLLISION_GROUP_IN_VEHICLE)
            if duty.IsFrozen(ply) then ply:Lock() end
        end
    end
    -- Do not touch the hidden unassigned picker or an NPC-possession proxy.
    if (HVM.Teams.IsPlayableTeam(ply:Team()) or duty.IsAdministrative(ply))
        and not ply.HVM_PendingSelection and not IsValid(HVM.Monsters.GetBody(ply))
        and ply:GetMoveType()==MOVETYPE_NOCLIP and not duty.CanNoClip(ply) then
        if duty.IsFrozen(ply) then ply:Lock() else ply:SetMoveType(MOVETYPE_WALK) end
    end
    -- Until a concrete AFK removal/transfer policy is agreed, warning-only
    -- for staff actively participating in gameplay; no ordinary user penalty.
    local seconds=math.max(0,tonumber(cfg().StaffAFKWarningSeconds) or 0)
    local idle=seconds>0 and HVM.Teams.IsPlayableTeam(ply:Team())
        and (ply:IsAdmin() or duty.HasPermission(ply,duty.ModePermission))
        and HVM.AdminActivity and HVM.AdminActivity.GetIdleSeconds and HVM.AdminActivity.GetIdleSeconds(ply)
    if type(idle)=="number" and idle>=seconds then
        if not ply.HVM_StaffAFKWarned then
            ply.HVM_StaffAFKWarned=true
            tell(ply,"Вы давно неактивны. Если отходите, выйдите из игры или заступите в режим администрации.")
        end
    else ply.HVM_StaffAFKWarned=nil end
end
timer.Create("HVM.AdminDuty.Policy",math.Clamp(tonumber(cfg().PolicyInterval) or 0.5,0.25,2),0,function()
    for _,ply in ipairs(player.GetAll()) do recheck(ply) end
end)
hook.Add("SAM.ChangedPlayerRank","HVM.AdminDuty.Rank",function(ply) recheck(ply) end)
hook.Add("PlayerDisconnected","HVM.AdminDuty.Disconnect",function(ply)
    ply.HVM_AdminDuty=nil
    ply.HVM_DutyReturnSnapshot=nil
    ply.HVM_DutyRestrictedReturn=nil
end)
