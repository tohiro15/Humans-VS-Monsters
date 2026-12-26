local config=HVM.Config.Building
-- Keep live HP, owned slots and recovery timers across Lua AutoRefresh.
local building=HVM.Building or {}
building.States=building.States or {}
building.Entities=building.Entities or {}
HVM.Building=building

local count=math.Clamp(math.floor(tonumber(config.MaxProps) or 10),1,63)
local snapshotName,requestName="HVM.BuildingSlots","HVM.BuildingRequest"
util.AddNetworkString(snapshotName)
util.AddNetworkString(requestName)

local function is_builder(ply)
    local class=IsValid(ply) and HVM.Classes.ForPlayer(ply)
    return config.Enabled and class and class.CanBuild==true and ply:Alive() and not ply.HVM_ChoosingTeam
        and (not HVM.Round or not HVM.Round.CanInteract or HVM.Round.CanInteract(ply))
end

local function state_for(ply)
    if not building.States[ply] then building.States[ply]={slots={}} end
    return building.States[ply]
end

local function write_slot(index,slot)
    net.WriteUInt(index,6)
    if not slot then net.WriteUInt(0,2) return end
    if slot.ent then
        net.WriteUInt(1,2)
        net.WriteEntity(IsValid(slot.ent) and slot.ent or NULL)
        net.WriteString(slot.model or "")
        net.WriteUInt(math.max(0,slot.hp or 0),16)
        net.WriteUInt(slot.maxHealth or 0,16)
        net.WriteFloat(slot.flashUntil or 0)
    else
        net.WriteUInt(2,2)
        net.WriteFloat(slot.untilTime)
    end
end

local function send(ply, index)
    if not IsValid(ply) or ply.IsBot and ply:IsBot() then return end
    -- Sending a blank HUD must not allocate a persistent slot registry
    -- for every connected spectator or non-builder after cleanup.
    local state=building.States[ply]
    local slots=state and state.slots
    net.Start(snapshotName)
    net.WriteBool(index==nil)
    net.WriteUInt(index and 1 or count,6)
    if index then write_slot(index,slots and slots[index])
    else for i=1,count do write_slot(i,slots and slots[i]) end end
    net.Send(ply)
end

local function clear_slot(ply,state,index,slot,recovery)
    if building.States[ply]~=state or state.slots[index]~=slot then return end
    if slot.ent then building.Entities[slot.ent]=nil end
    local seconds=tonumber(config.RecoverySeconds) or 0
    if recovery and seconds>0 and seconds<math.huge then
        local wait={untilTime=CurTime()+seconds}
        state.slots[index]=wait
        timer.Simple(seconds,function()
            if building.States[ply]~=state or state.slots[index]~=wait then return end
            state.slots[index]=nil
            send(ply,index)
        end)
    else state.slots[index]=nil end
    send(ply,index)
end

local function free_slot(state)
    local occupied=0
    for _ in pairs(state.slots) do occupied=occupied+1 end
    if occupied>=count then return end
    for i=1,count do
        if not state.slots[i] then return i end
    end
end

function building.IsProtectedProp(ent)
    local slot=building.Entities[ent]
    return slot~=nil and slot.maxHealth~=nil
end

function building.IsOwnedProp(ply,ent)
    local slot=building.Entities[ent]
    return IsValid(ply) and IsValid(ent) and slot~=nil and slot.owner==ply
end

function building.IsRemovalLocked(ent)
    local slot=building.Entities[ent]
    return slot~=nil and slot.removalLocked==true
end

local function deny_remove(ply)
    if IsValid(ply) and (ply.HVM_NextRemovalNotice or 0)<=CurTime() then
        ply.HVM_NextRemovalNotice=CurTime()+1
        ply:ChatPrint("Повреждённую постройку нельзя удалить. Она должна быть разрушена.")
    end
    return false
end

local function lock_removal(ent,slot)
    if slot.removalLocked then return end
    slot.removalLocked=true
    ent:SetNW2Bool("HVM.PropRemovalLocked",true)
    -- Sandbox's gmod_cleanup has no per-entity veto hook; remove only this
    -- damaged prop from the native cleanup references. Keep its undo entry:
    -- CanUndo/PreUndo must see it, otherwise Z skips the empty entry and
    -- unexpectedly deletes a different, earlier healthy prop. HVM still
    -- owns the slot and handles real destruction/map/disconnect cleanup.
    if cleanup and cleanup.ReplaceEntity then cleanup.ReplaceEntity(ent,NULL) end
end

hook.Add("CanTool","HVM.Building.DamagedRemover",function(ply,trace,mode,_,button)
    if mode~="remover" or button==3 then return end
    local ent=trace and trace.Entity
    if building.IsRemovalLocked(ent) then return deny_remove(ply) end
    -- Right click removes the whole constrained graph, not just trace.Entity.
    if IsValid(ent) and (button==2 or button==nil) and constraint and constraint.GetAllConstrainedEntities then
        for _,other in pairs(constraint.GetAllConstrainedEntities(ent)) do
            if building.IsRemovalLocked(other) then return deny_remove(ply) end
        end
    end
end)
hook.Add("CanProperty","HVM.Building.DamagedProperty",function(ply,property,ent)
    if (property=="remove" or property=="remover") and building.IsRemovalLocked(ent) then return deny_remove(ply) end
end)
local function contains_locked(entry)
    for _,ent in pairs(entry and entry.Entities or {}) do
        if building.IsRemovalLocked(ent) then return true end
    end
end
local function round_locked(ply)
    return IsValid(ply) and HVM.Round and HVM.Round.CanInteract and not HVM.Round.CanInteract(ply)
end
hook.Add("CanUndo","HVM.Building.DamagedUndo",function(ply,entry)
    if round_locked(ply) then return false end
    if contains_locked(entry) then return deny_remove(ply) end
end)
hook.Add("PreUndo","HVM.Building.DamagedUndo",function(entry)
    if entry and round_locked(entry.Owner) then return false end
    if contains_locked(entry) then return deny_remove(entry.Owner) end
end)

-- Native gmod_cleanup has no veto hook. Retain the native module's own
-- permissions, FCVAR and entity rules but reject locked-round actors before
-- any removal. Console and authorized duty moderation remain unchanged.
local function install_cleanup_gate()
    if not cleanup or not concommand or not concommand.Add then return end
    building.CleanupGate=building.CleanupGate or {}
    for command,name in pairs({gmod_cleanup="CC_Cleanup",gmod_admin_cleanup="CC_AdminCleanup"}) do
        local native=cleanup[name]
        if isfunction(native) then
            local record=building.CleanupGate[command] or {}
            record.Original=native
            record.Wrapper=function(ply,...)
                if round_locked(ply) then return end
                return record.Original(ply,...)
            end
            building.CleanupGate[command]=record
            concommand.Add(command,record.Wrapper,nil,"",{FCVAR_DONTRECORD})
        end
    end
end
install_cleanup_gate()
hook.Add("OnReloaded","HVM.Building.CleanupGate",install_cleanup_gate)
hook.Add("InitPostEntity","HVM.Building.CleanupGate",install_cleanup_gate)

function building.CanSpawn(ply)
    if not is_builder(ply) then return true end
    return free_slot(state_for(ply))~=nil
end

local function bind_removal(ply,state,index,slot)
    -- Only a view hint for the native C menu. Server uses its slot table.
    slot.ent:SetNW2Entity("HVM.PropOwner",IsValid(ply) and ply or NULL)
    slot.ent:CallOnRemove("HVM.Building.Slot",function()
        clear_slot(ply,state,index,slot,false)
    end)
end
-- Replace existing callbacks by ID, using the current implementation.
for ply,state in pairs(building.States) do
    for index,slot in pairs(state.slots) do
        if IsValid(slot.ent) then bind_removal(ply,state,index,slot) end
    end
end

function building.Register(ply,model,ent)
    if not is_builder(ply) or not IsValid(ent) or building.Entities[ent] then return end
    local state=state_for(ply)
    local index=free_slot(state)
    if not index then
        -- A duplicator or extension can commit its spawn after a separate
        -- pre-check. Reject the excess even if it missed the first gate.
        timer.Simple(0,function() if IsValid(ent) then ent:Remove() end end)
        return
    end
    local slot={owner=ply,state=state,index=index,ent=ent,model=ent:GetModel() or model}
    state.slots[index]=slot
    building.Entities[ent]=slot
    bind_removal(ply,state,index,slot)
    if HVM.Stats and HVM.Stats.PropBuilt then HVM.Stats.PropBuilt(ply) end
    send(ply,index)
end

hook.Add("PlayerSpawnedProp","HVM.Building.Register",building.Register)

-- Register HP only after Sandbox actually permits and performs the freeze.
function GM:OnPhysgunFreeze(weapon,phys,ent,ply)
    local moving=IsValid(phys) and phys:IsMoveable()
    local result=self.BaseClass.OnPhysgunFreeze(self,weapon,phys,ent,ply)
    local slot=building.Entities[ent]
    if moving and IsValid(phys) and not phys:IsMoveable() and result~=false
        and slot and slot.owner==ply and not slot.maxHealth and is_builder(ply) then
        local model=string.lower(ent:GetModel() or slot.model or "")
        local overrides=config.HealthByModel or {}
        slot.maxHealth=math.Clamp(math.floor(tonumber(overrides[model] or config.DefaultHealth) or 100),1,65535)
        slot.hp=slot.maxHealth
        ent:SetNW2Int("HVM.PropHP",slot.hp)
        ent:SetNW2Int("HVM.PropMaxHP",slot.maxHealth)
        local round=HVM.Round
        local rec=round and round.GetParticipant and round.GetParticipant(ply)
        if rec and rec.Status=="alive" and round.CanInteract and round.CanInteract(ply) and HVM.Progression then
            HVM.Progression.Record(rec,"PropFreeze",1,slot.index)
        end
        send(ply,slot.index)
    end
    return result
end

hook.Add("EntityTakeDamage","HVM.Building.Damage",function(ent,damage)
    local slot=building.Entities[ent]
    if not slot or not slot.maxHealth or slot.destroying then return end
    local attacker=damage:GetAttacker()
    local owner=HVM.Monsters.ResolveDamageOwner(attacker)
        or HVM.Monsters.ResolveDamageOwner(damage:GetInflictor())
    local round=HVM.Round
    -- This hook owns prop HP, so gate before mutating it regardless of
    -- EntityTakeDamage callback ordering.
    if (HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant(owner))
        or round and round.IsDriving and round.IsDriving()
            and (not round.IsHuntOpen() or round.BlockDamage(nil,owner)) then
        damage:SetDamage(0);damage:SetDamageForce(Vector(0,0,0))
        return true
    end
    local amount=damage:GetDamage()
    if amount~=amount or amount<=0 then return end
    -- Own HP replaces native prop-break damage. Fractional hits still count.
    local before=slot.hp
    slot.hp=math.max(0,slot.hp-math.max(1,math.floor(amount+0.5)))
    local source=round and round.GetParticipant and round.GetParticipant(owner)
    local target=round and round.GetParticipant and round.GetParticipant(slot.owner)
    if HVM.Progression and source and target and source~=target and source.Team~=target.Team
        and source.Status=="alive" and round.IsHuntOpen and round.IsHuntOpen() then
        local identity=target.Identity
        if not identity and IsValid(slot.owner) then
            identity=slot.owner:IsBot() and ("bot:"..slot.owner:UserID()) or slot.owner:SteamID64()
        end
        if identity then
            local key=tostring(identity)..":"..slot.index
            HVM.Progression.Record(source,"PropDamage",before-slot.hp,key)
            if slot.hp==0 then HVM.Progression.Record(source,"PropDestroy",1,key) end
        end
    end
    lock_removal(ent,slot)
    slot.flashUntil=CurTime()+(config.DamageFlashSeconds or 2.5)
    ent:SetNW2Int("HVM.PropHP",slot.hp)
    damage:SetDamage(0)
    if slot.hp==0 then
        slot.destroying=true
        if HVM.Stats and HVM.Stats.PropDestroyed then HVM.Stats.PropDestroyed(owner,slot.owner) end
        local recovery
        if owner then recovery=owner~=slot.owner or config.SelfDamageCooldown==true
        elseif IsValid(attacker) and (attacker:IsNPC() or attacker:IsNextBot()) then recovery=true
        else recovery=config.WorldDamageCooldown==true end
        clear_slot(slot.owner,slot.state,slot.index,slot,recovery)
        ent:Remove()
    else send(slot.owner,slot.index) end
    return true
end)

net.Receive(requestName,function(_,ply)
    if not IsValid(ply) or (ply.HVM_NextBuildingRequest or 0)>CurTime() then return end
    ply.HVM_NextBuildingRequest=CurTime()+1
    send(ply)
end)
HVM.Events.Add("PlayerSpawned","HVM.Building.Snapshot",function(ply)
    send(ply)
end)
-- Only a committed human -> monster transition clears pristine objects.
-- Damaged props and their HP/undo lock remain until destroyed; merely
-- selecting/rejecting a candidate class must not affect construction.
HVM.Events.Add("PlayerJoinedTeam","HVM.Building.MonsterTransition",function(ply,side,previous)
    if previous~=HVM.Constants.Team.HUMANS or side~=HVM.Constants.Team.MONSTERS then return end
    local state=building.States[ply]
    if not state then return end
    local remove={}
    for _,slot in pairs(state.slots) do
        if IsValid(slot.ent) and not slot.removalLocked then remove[#remove+1]=slot.ent end
    end
    for _,ent in ipairs(remove) do ent:Remove() end
end)
hook.Add("PlayerDisconnected","HVM.Building.Disconnect",function(ply)
    local state=building.States[ply]
    building.States[ply]=nil -- invalidate all cooldown callbacks
    if not state then return end
    for _,slot in pairs(state.slots) do
        if slot.ent then
            building.Entities[slot.ent]=nil
            if IsValid(slot.ent) then slot.ent:Remove() end
        end
    end
end)
-- Round boundary removes only HVM-managed construction, not ordinary
-- map geometry or the administrator's service props. Invalidate cooldowns
-- and removal callbacks before removing even the damaged locked objects.
function building.ClearRoundProps()
    local entities={}
    for ent in pairs(building.Entities) do if IsValid(ent) then entities[#entities+1]=ent end end
    building.States,building.Entities={},{}
    for _,ent in ipairs(entities) do if IsValid(ent) then ent:Remove() end end
    for _,ply in ipairs(player.GetAll()) do send(ply) end
end
hook.Add("PostCleanupMap","HVM.Building.Reset",function()
    building.States,building.Entities={},{}
    for _,ply in ipairs(player.GetAll()) do send(ply) end
end)
