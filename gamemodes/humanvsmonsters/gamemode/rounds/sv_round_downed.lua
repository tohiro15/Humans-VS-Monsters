-- Round MVP: server-authoritative incapacitation and held-use rescue.
-- No ragdoll/prone assets: the stock player body crouches and crawls.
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
end
local function clear_patient(ply)
    local state=states[ply]
    if state then drop_helper(state) end
    states[ply]=nil
    set_bool(ply,"Downed",false)
    set_float(ply,"BleedEnd",0)
    set_float(ply,"ReviveProgress",0)
end

function down.IsDowned(ply)
    local state=states[ply]
    return state~=nil and current(ply,state)==true
end
function down.IsReviving(ply)
    return reviving[ply]==true and participant(ply,"alive")~=nil
end
function down.Clear(ply)
    clear_patient(ply)
    held[ply]=nil
    eligible(ply,false)
    set_reviving(ply,false)
    for patient,state in pairs(states) do
        if state.helper==ply then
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
    held[ply]=nil
    eligible(ply,false)
    set_reviving(ply,false)
    set_float(ply,"BleedEnd",state.deadline)
    set_float(ply,"ReviveProgress",0)
    set_bool(ply,"Downed",true)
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
    if not record or helper:InVehicle() or helper:GetMoveType()~=MOVETYPE_WALK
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
        cmd:RemoveKey(IN_ATTACK)
        cmd:RemoveKey(IN_ATTACK2)
        cmd:RemoveKey(IN_RELOAD)
        cmd:RemoveKey(IN_USE)
        cmd:RemoveKey(IN_JUMP)
        cmd:RemoveKey(IN_SPEED)
        cmd:AddKey(IN_DUCK)
        if cmd.SetImpulse then cmd:SetImpulse(0) end
        if ply:GetMoveType()==MOVETYPE_NOCLIP then ply:SetMoveType(MOVETYPE_WALK) end
        return
    end
    -- A command received after the hunt cutoff must never retroactively
    -- replace or erase the held-use evidence at that exact deadline.
    if round.IsHuntOpen and not round.IsHuntOpen() then return end
    local canHelp=participant(ply,"alive")~=nil
    eligible(ply,canHelp)
    if not canHelp or not cmd:KeyDown(IN_USE) then
        held[ply]=nil
        return
    end
    local patient=aimed_patient(ply)
    if not patient then held[ply]=nil return end
    -- Do not let the stock +USE act on anything during a rescue. Captured
    -- server command time expires if input stops completely.
    held[ply]={patient=patient,seen=CurTime()}
    cmd:RemoveKey(IN_USE)
    cmd:RemoveKey(IN_ATTACK)
    cmd:RemoveKey(IN_ATTACK2)
    cmd:RemoveKey(IN_RELOAD)
end)
hook.Add("SetupMove","HVM.Round.DownedCrawl",function(ply,mv)
    if not down.IsDowned(ply) or round.GetInputLock and round.GetInputLock(ply) then return end
    local speed=setting("CrawlSpeed",35,5,120)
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
hook.Add("PlayerDeath","HVM.Round.DownedClear",function(ply) down.Clear(ply) end)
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
        elseif now>=state.deadline then
            expired[#expired+1]={ply,state.attacker}
        else
            if ply:GetMoveType()==MOVETYPE_NOCLIP then ply:SetMoveType(MOVETYPE_WALK) end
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
            held[helper]=nil
        elseif now-input.seen>0.35 then
            held[helper]=nil
        else
            local patient
            if CurTime()>now then
                -- The driver is resolving a clipped deadline. A new look
                -- direction after cutoff cannot erase the last pre-cutoff
                -- trace that was already validated when input was captured.
                local verified=states[input.patient]
                if participant(helper,"alive") and verified and current(input.patient,verified) then
                    patient=input.patient
                end
            else patient=aimed_patient(helper) end
            if patient and patient==input.patient then
                local list=candidates[patient] or {}
                candidates[patient]=list
                list[#list+1]=helper
            else
                held[helper]=nil
            end
        end
    end
    for ply,state in pairs(states) do
        local list=candidates[ply] or {}
        local helper
        for _,candidate in ipairs(list) do
            if candidate==state.helper then helper=candidate break end
            if not helper or candidate:EntIndex()<helper:EntIndex() then helper=candidate end
        end
        if helper~=state.helper then
            drop_helper(state)
            set_float(ply,"ReviveProgress",0)
            if helper then
                state.helper=helper
                state.started=now
                state.medic=medic(helper)
                state.duration=state.medic and setting("MedicReviveSeconds",3,0.5,60)
                    or setting("ReviveSeconds",5,0.5,60)
                set_reviving(helper,true)
            end
        end
        if helper then
            local progress=math.Clamp((now-state.started)/state.duration,0,1)
            if progress>=1 then
                local desired=state.medic and setting("MedicReviveHealth",65,2,1000)
                    or setting("ReviveHealth",35,2,1000)
                local hp=math.floor(math.min(desired,math.max(1,ply:GetMaxHealth())))
                if round.SetRevived and round.SetRevived(ply,helper,math.max(0,hp-1)) then
                    clear_patient(ply)
                    held[helper]=nil
                    if player_valid(ply) then ply:SetHealth(hp) end
                else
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
