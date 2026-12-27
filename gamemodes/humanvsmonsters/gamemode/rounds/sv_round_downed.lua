-- Round MVP: server-authoritative incapacitation and held-use rescue.
-- Collision remains the real player body; optional wOS pose is presentation-only.
if not SERVER then return end
local round=HVM.Round
local old=round.Downed
local down={}
round.Downed=down
-- AutoRefresh retains authoritative, same-life state and exact deadline.
-- The next driver tick clears stale identities without awarding or killing.
local states=old and old._States or {}
local held=old and old._Held or {}
local eligibleNW=old and old._EligibleNW or {}
local reviving=old and old._Reviving or {}
down._States,down._Held,down._EligibleNW,down._Reviving=states,held,eligibleNW,reviving
local HUMAN=HVM.Constants.Team.HUMANS
local KEY="HVM.Round."
local function config()
    return (HVM.Config.Rounds or {}).Downed or {}
end
local function active()
    return config().Enabled==true and round.IsActive and round.IsActive()
end
local function setting(name,default,low,high)
    return math.Clamp(tonumber(config()[name]) or default,low,high)
end
local function player_valid(ply)
    return IsValid(ply) and ply:IsPlayer() and ply:Alive()
end
local function participant(ply,status)
    if not active() or not player_valid(ply) or ply:Team()~=HUMAN then return end
    local duty=HVM.AdminDuty
    if duty and duty.IsNonCombatant and duty.IsNonCombatant(ply) then return end
    local record=round.GetParticipant and round.GetParticipant(ply)
    if record and record.Team==HUMAN and record.Status==status then return record end
end
local function current(ply,state)
    local record=participant(ply,"downed")
    return record and record==state.record and record.Round==state.round
        and (ply.HVM_SpawnSerial or 0)==state.spawnSerial
end
local function set_bool(ply,key,value)
    if IsValid(ply) then ply:SetNW2Bool(KEY..key,value) end
end
local function set_float(ply,key,value)
    if IsValid(ply) then ply:SetNW2Float(KEY..key,value) end
end
local function eligible(ply,value)
    if (eligibleNW[ply]==true)~=value then
        eligibleNW[ply]=value or nil
        set_bool(ply,"ReviveEligible",value)
    end
end
local function set_reviving(helper,value)
    if (reviving[helper]==true)~=value then
        reviving[helper]=value or nil
        set_bool(helper,"Reviving",value)
    end
end
local function drop_helper(state)
    if state.helper then set_reviving(state.helper,false) end
    state.helper,state.started,state.duration=nil,nil,nil
    state.progress=0
    state.interruptedAt=nil
end
-- A pause is a single authoritative remaining-duration snapshot. It never
-- adds time; resuming reconstructs the deadline at the actual interruption.
local function pause_bleed(ply,state,now)
    if state.pauseAt then return end
    state.pausedRemaining=math.max(0,state.deadline-now)
    state.pauseAt=now
    set_float(ply,"BleedPausedRemaining",state.pausedRemaining)
end
local function resume_bleed(ply,state,at)
    if not state.pauseAt then return end
    state.deadline=math.max(state.pauseAt,at)+state.pausedRemaining
    state.pauseAt,state.pausedRemaining=nil,nil
    set_float(ply,"BleedEnd",state.deadline)
    set_float(ply,"BleedPausedRemaining",-1)
end
local function release_input(helper,at)
    local input=held[helper]
    local state=input and states[input.patient]
    if state and state.helper==helper then
        at=math.min(at,input.seen+0.35) -- an explicit stop cannot extend already stale input
        state.interruptedAt=math.min(state.interruptedAt or at,at)
        -- Publish the resumed timer and release patient movement immediately;
        -- the next driver tick still consumes the interruption/reset evidence.
        resume_bleed(input.patient,state,state.interruptedAt)
        set_reviving(helper,false)
        set_float(input.patient,"ReviveProgress",0)
    end
    held[helper]=nil
end
local function disarm(ply,state)
    if not ply.GetActiveWeapon or not ply.SetActiveWeapon then return end
    local weapon=ply:GetActiveWeapon()
    -- Retain actual owned entities/clips/reserve, not a second inventory.
    -- Capture once, including a player who had no active weapon.
    if not state.weaponCaptured then
        state.weaponCaptured=true
        if IsValid(weapon) then state.previousWeapon=weapon end
    end
    if IsValid(weapon) then
        -- Release a physgun/gravgun/+use held prop, not the weapon itself.
        if ply.DropObject then ply:DropObject() end
        ply:SetActiveWeapon(NULL)
    end
end
local function restore_weapon(ply,state)
    local weapon=state.previousWeapon
    state.previousWeapon=nil
    if not participant(ply,"alive") or round.GetParticipant(ply)~=state.record
        or (ply.HVM_SpawnSerial or 0)~=state.spawnSerial or round.IsHuntOpen and not round.IsHuntOpen()
        or round.IsRestricted and round.IsRestricted(ply) then return end
    -- Restore only the very same still-owned entity, never Give/Strip or a
    -- replacement sharing its class name. The normal selector handles loss.
    if IsValid(weapon) and weapon.GetOwner and weapon:GetOwner()==ply and ply.SelectWeapon then
        local class=weapon:GetClass()
        if ply.GetWeapon and ply:GetWeapon(class)==weapon then ply:SelectWeapon(class) end
    end
end
local function clear_patient(ply,revived)
    local state=states[ply]
    if state then drop_helper(state) end
    states[ply]=nil
    set_bool(ply,"Downed",false)
    set_float(ply,"BleedEnd",0)
    set_float(ply,"BleedPausedRemaining",-1)
    set_float(ply,"ReviveProgress",0)
    if state then
        if revived then restore_weapon(ply,state) else state.previousWeapon=nil end
    end
end

function down.IsDowned(ply)
    local state=states[ply]
    return state~=nil and current(ply,state)==true
end
function down.IsReviving(ply)
    return reviving[ply]==true and participant(ply,"alive")~=nil
end
function down.IsBeingRevived(ply)
    local state=states[ply]
    local input=state and state.helper and held[state.helper]
    return state~=nil and current(ply,state)==true and state.pauseAt~=nil and not state.interruptedAt
        and input~=nil and input.patient==ply and CurTime()-input.seen<=.35
end
function down.Clear(ply)
    clear_patient(ply)
    release_input(ply,CurTime())
    eligible(ply,false)
    set_reviving(ply,false)
    for patient,state in pairs(states) do
        if state.helper==ply then
            resume_bleed(patient,state,state.interruptedAt or CurTime())
            drop_helper(state)
            set_float(patient,"ReviveProgress",0)
        end
    end
end
function down.ClearAll()
    local patients={}
    for ply in pairs(states) do patients[#patients+1]=ply end
    for _,ply in ipairs(patients) do down.Clear(ply) end
    for ply in pairs(held) do held[ply]=nil end
    for ply in pairs(eligibleNW) do eligible(ply,false) end
    for ply in pairs(reviving) do set_reviving(ply,false) end
end

function down.Begin(ply,attacker)
    local record=participant(ply,"alive")
    if not record or states[ply] or not round.SetDowned then return false end
    if not round.SetDowned(ply,attacker) then return false end
    local state={round=record.Round,record=round.GetParticipant(ply) or record,
        spawnSerial=ply.HVM_SpawnSerial or 0,attacker=attacker,
        deadline=CurTime()+setting("BleedoutSeconds",30,1,300),progress=0}
    states[ply]=state
    if ply:InVehicle() then ply:ExitVehicle() end
    if ply:GetMoveType()==MOVETYPE_NOCLIP then ply:SetMoveType(MOVETYPE_WALK) end
    ply:SetHealth(1)
    if ply.Extinguish then ply:Extinguish() end
    release_input(ply,CurTime())
    eligible(ply,false)
    set_reviving(ply,false)
    set_float(ply,"BleedEnd",state.deadline)
    set_float(ply,"BleedPausedRemaining",-1)
    set_float(ply,"ReviveProgress",0)
    set_bool(ply,"Downed",true)
    disarm(ply,state)
    return true
end

-- Matches the installed base/gamemode/player.lua stock armor reduction.
-- Do not apply armor to fall/drown/poison/radiation; old armor has a different
-- exchange rate. The stock handler still owns every nonintercepted hit.
local function forecast(ply,damage)
    local raw=math.max(0,tonumber(damage:GetDamage()) or 0)
    local armor=math.max(0,ply:Armor())
    local bypass=bit.band(damage:GetDamageType(),DMG_FALL+DMG_DROWN+DMG_POISON+DMG_RADIATION)~=0
    if armor<=0 or bypass then return raw,armor end
    local convar=GetConVar("player_old_armor")
    local oldArmor=convar and convar:GetBool()
    local bonus=oldArmor and 0.5 or 1
    local healthLoss=raw*0.2
    local armorLoss=(raw-healthLoss)*bonus
    if not oldArmor then
        if armorLoss<0.1 then armorLoss=0
        elseif armorLoss<1 then armorLoss=1 end
    end
    if armorLoss>armor then return raw-armor/bonus,0 end
    return healthLoss,math.max(0,armor-armorLoss)
end
down.ForecastDamage=forecast -- pure, useful to test engine-equivalent arithmetic
function down.HandleDamage(victim,attacker,damage)
    if not active() or not damage then return end
    if down.IsDowned(victim) then
        damage:SetDamage(0)
        return true
    end
    if not participant(victim,"alive") then return end
    if victim.HasGodMode and victim:HasGodMode() then return end
    local healthLoss,armorAfter=forecast(victim,damage)
    if healthLoss<victim:Health() then return end
    if down.Begin(victim,attacker) then
        victim:SetArmor(armorAfter)
        damage:SetDamage(0)
        return true
    end
end

local function aimed_patient(helper)
    local record=participant(helper,"alive")
    if not record or round.IsRestricted and round.IsRestricted(helper) or helper:InVehicle() or helper:GetMoveType()~=MOVETYPE_WALK
        or (helper.IsFrozen and helper:IsFrozen()) then return end
    local trace=helper:GetEyeTrace()
    local patient=trace and trace.Entity
    local state=states[patient]
    if not state or patient==helper or not current(patient,state)
        or record.Round~=state.round then return end
    if helper:GetPos():DistToSqr(patient:GetPos())>setting("Range",80,24,200)^2 then return end
    return patient,state
end
local function medic(helper)
    -- Class ID snapshot, not presentation label or a team default.
    return helper:GetNW2String("HVM.Class","")=="medic"
end
local function controls_locked(ply)
    return down.IsDowned(ply) or down.IsReviving(ply)
end

hook.Add("StartCommand","HVM.Round.DownedInput",function(ply,cmd)
    if not active() or round.GetInputLock and round.GetInputLock(ply) then return end
    if down.IsDowned(ply) then
        disarm(ply,states[ply])
        cmd:RemoveKey(IN_ATTACK)
        cmd:RemoveKey(IN_ATTACK2)
        cmd:RemoveKey(IN_RELOAD)
        cmd:RemoveKey(IN_USE)
        cmd:RemoveKey(IN_JUMP)
        cmd:RemoveKey(IN_SPEED)
        cmd:AddKey(IN_DUCK)
        if down.IsBeingRevived(ply) then round.BlockDownedReviveCommand(cmd) end
        if cmd.SetImpulse then cmd:SetImpulse(0) end
        if ply:GetMoveType()==MOVETYPE_NOCLIP then ply:SetMoveType(MOVETYPE_WALK) end
        return
    end
    -- A command received after the hunt cutoff must never retroactively
    -- replace or erase the held-use evidence at that exact deadline.
    if round.IsHuntOpen and not round.IsHuntOpen() then return end
    local canHelp=participant(ply,"alive")~=nil and not (round.IsRestricted and round.IsRestricted(ply))
    eligible(ply,canHelp)
    if not canHelp or not cmd:KeyDown(IN_USE) then
        release_input(ply,CurTime())
        return
    end
    local patient=aimed_patient(ply)
    if not patient then release_input(ply,CurTime());return end
    local at=CurTime()
    local previous=held[ply]
    if previous and (previous.patient~=patient or at-previous.seen>0.35) then release_input(ply,at) end
    -- Do not let the stock +USE act on anything during a rescue. Captured
    -- server command time expires if input stops completely.
    held[ply]={patient=patient,seen=at}
    cmd:RemoveKey(IN_USE)
    cmd:RemoveKey(IN_ATTACK)
    cmd:RemoveKey(IN_ATTACK2)
    cmd:RemoveKey(IN_RELOAD)
end)
hook.Add("SetupMove","HVM.Round.DownedCrawl",function(ply,mv)
    if not down.IsDowned(ply) or round.GetInputLock and round.GetInputLock(ply) then return end
    local speed=setting("CrawlSpeed",35,5,120)
    if down.IsBeingRevived(ply) then round.BlockDownedReviveMove(mv,speed,ply:OnGround());return end
    mv:SetMaxSpeed(speed)
    mv:SetMaxClientSpeed(speed)
    mv:SetButtons(bit.bor(bit.band(mv:GetButtons(),bit.bnot(IN_JUMP+IN_SPEED)),IN_DUCK))
    local v=mv:GetVelocity()
    local horizontal=math.sqrt(v.x*v.x+v.y*v.y)
    if horizontal>speed then
        mv:SetVelocity(Vector(v.x*speed/horizontal,v.y*speed/horizontal,v.z))
    end
end)
hook.Add("FinishMove","HVM.Round.DownedCrawlCap",function(ply,mv)
    if not down.IsDowned(ply) or round.GetInputLock and round.GetInputLock(ply) then return end
    if down.IsBeingRevived(ply) then return end -- do not cap a legitimate external push during rescue
    local speed=setting("CrawlSpeed",35,5,120)
    local v=mv:GetVelocity()
    local horizontal=math.sqrt(v.x*v.x+v.y*v.y)
    if horizontal>speed then mv:SetVelocity(Vector(v.x*speed/horizontal,v.y*speed/horizontal,v.z)) end
end)

-- Native hooks are defense in depth; the driver also gates combat, role
-- switching and respawn. Returning nil for everyone else preserves Sandbox.
for _,name in ipairs({"PlayerUse","PlayerCanPickupItem","PlayerCanPickupWeapon",
    "CanTool","PhysgunPickup","GravGunPickupAllowed","CanPlayerEnterVehicle",
    "PlayerSpawnProp","PlayerSpawnRagdoll","PlayerSpawnSENT","PlayerSpawnNPC",
    "PlayerSpawnSWEP","PlayerGiveSWEP","PlayerSpawnVehicle"}) do
    hook.Add(name,"HVM.Round.DownedActions",function(ply)
        if controls_locked(ply) then return false end
    end)
end
hook.Add("PlayerSwitchWeapon","HVM.Round.DownedActions",function(ply)
    if controls_locked(ply) then return true end
end)
hook.Add("PlayerNoClip","HVM.Round.DownedActions",function(ply,want)
    if want and down.IsDowned(ply) then return false end
end)
hook.Add("CanPlayerSuicide","HVM.Round.DownedActions",function(ply)
    if down.IsDowned(ply) then return false end
end)
hook.Add("PlayerDeath","HVM.Round.DownedClear",function(ply)
    if IsValid(ply) and not ply:Alive() then down.Clear(ply) end
end)
hook.Add("PlayerDisconnected","HVM.Round.DownedClear",function(ply) down.Clear(ply) end)

-- Called by the match driver. Expiry is processed before rescue, including
-- exact ties. Keep a single continuous helper; changing helper resets time.
function down.Tick(now)
    if not active() then
        if next(states) or next(held) or next(eligibleNW) or next(reviving) then down.ClearAll() end
        return
    end
    now=tonumber(now) or CurTime()
    local expired={}
    for ply,state in pairs(states) do
        if not current(ply,state) then
            clear_patient(ply)
        elseif not state.pauseAt and now>=state.deadline then
            expired[#expired+1]={ply,state.attacker}
        else
            if ply:GetMoveType()==MOVETYPE_NOCLIP then ply:SetMoveType(MOVETYPE_WALK) end
            disarm(ply,state) -- defensive if the engine or a native addon selected another weapon
            -- Other healing sources must not bypass the held-use rescue.
            if ply:Health()~=1 then ply:SetHealth(1) end
        end
    end
    for _,entry in ipairs(expired) do
        local ply=entry[1]
        if states[ply] then
            clear_patient(ply)
            if round.Bleedout then round.Bleedout(ply,entry[2]) end
        end
    end
    if not active() then down.ClearAll() return end
    local candidates={}
    for helper,input in pairs(held) do
        if input.seen>now then
            -- Future input cannot complete a rescue at the server cutoff.
            release_input(helper,now)
        elseif now-input.seen>0.35 then
            release_input(helper,input.seen+0.35)
        else
            local patient
            if CurTime()>now then
                -- The driver is resolving a clipped deadline. A new look
                -- direction after cutoff cannot erase the last pre-cutoff
                -- trace that was already validated when input was captured.
                local verified=states[input.patient]
                if participant(helper,"alive") and not (round.IsRestricted and round.IsRestricted(helper)) and verified and current(input.patient,verified) then
                    patient=input.patient
                end
            else patient=aimed_patient(helper) end
            if patient and patient==input.patient then
                local list=candidates[patient] or {}
                candidates[patient]=list
                list[#list+1]=helper
            else
                release_input(helper,now)
            end
        end
    end
    expired={}
    for ply,state in pairs(states) do
        local list=candidates[ply] or {}
        local helper
        for _,candidate in ipairs(list) do
            if candidate==state.helper then helper=candidate break end
            if not helper or candidate:EntIndex()<helper:EntIndex() then helper=candidate end
        end
        if helper~=state.helper or state.interruptedAt or state.pauseAt and not helper then
            -- Explicit release/re-press within one driver tick breaks the
            -- continuous revive and charges the unpaused gap correctly.
            resume_bleed(ply,state,math.min(now,state.interruptedAt or now))
            drop_helper(state)
            set_float(ply,"ReviveProgress",0)
        end
        if not state.pauseAt and now>=state.deadline then
            expired[#expired+1]={ply,state.attacker}
        elseif helper then
            if not state.helper then
                state.helper=helper
                state.started=now
                state.medic=medic(helper)
                state.duration=state.medic and setting("MedicReviveSeconds",3,0.5,60)
                    or setting("ReviveSeconds",5,0.5,60)
                set_reviving(helper,true)
            end
            pause_bleed(ply,state,now)
        end
    end
    -- Expiry still wins same-time ties before a new pause or rescue.
    for _,entry in ipairs(expired) do
        local ply=entry[1]
        if states[ply] then
            clear_patient(ply)
            if round.Bleedout then round.Bleedout(ply,entry[2]) end
        end
    end
    if not active() then down.ClearAll() return end
    for ply,state in pairs(states) do
        local helper=state.helper
        if helper then
            local progress=math.Clamp((now-state.started)/state.duration,0,1)
            if progress>=1 then
                local desired=state.medic and setting("MedicReviveHealth",65,2,1000)
                    or setting("ReviveHealth",35,2,1000)
                local hp=math.floor(math.min(desired,math.max(1,ply:GetMaxHealth())))
                if round.SetRevived and round.SetRevived(ply,helper,math.max(0,hp-1)) then
                    clear_patient(ply,true)
                    held[helper]=nil
                    if player_valid(ply) then ply:SetHealth(hp) end
                else
                    resume_bleed(ply,state,now)
                    drop_helper(state)
                    held[helper]=nil
                    set_float(ply,"ReviveProgress",0)
                end
            elseif progress-state.progress>=0.02 then
                state.progress=progress
                set_float(ply,"ReviveProgress",progress)
            end
        end
    end
    -- Moving aim from one patient to another can release a previous helper
    -- after a new rescue begins; recompute the final helper flags once.
    local helpers={}
    for _,state in pairs(states) do
        if state.helper then helpers[state.helper]=true end
    end
    for helper in pairs(reviving) do
        if not helpers[helper] then set_reviving(helper,false) end
    end
    for helper in pairs(helpers) do set_reviving(helper,true) end
end
