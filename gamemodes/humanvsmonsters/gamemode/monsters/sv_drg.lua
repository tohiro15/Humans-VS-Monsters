local monsters = HVM.Monsters
local drg = {}
monsters.DrG = drg

-- Bot test mode: the same managed NPC remains the authoritative round body.
-- The logical player is an alive inert proxy, never a second combat body.
local autonomous=monsters.AutonomousDrGBodies or setmetatable({},{__mode="k"})
monsters.AutonomousDrGBodies=autonomous
local function wants_autonomous(ply)
    local round=HVM.Round
    return ply.IsBot and ply:IsBot() and HVM.Config and HVM.Config.Rounds
        and HVM.Config.Rounds.AutonomousBotMonsters==true and round and round.IsDriving and round.IsDriving()
end
function drg.AutonomousCanAct(ply,session)
    local round=HVM.Round
    local duty=HVM.AdminDuty
    if not IsValid(ply) or not ply:Alive() or not ply:IsBot() or not session or not session.AutonomousBot
        or ply.HVM_BodySession~=session or not session.linked or session.dying or session.releasing
        or not IsValid(session.body) or session.body.HVM_BodyOwner~=ply or session.body:IsMarkedForDeletion()
        or monsters.IsRestrictedOwner and monsters.IsRestrictedOwner(ply)
        or duty and duty.IsNonCombatant and duty.IsNonCombatant(ply)
        or not round or not round.IsHuntOpen or not round.IsHuntOpen()
        or not round.CanCombat or not round.CanCombat(ply) then return false end
    if round.Space and round.Space.GetHold and round.Space.GetHold(ply) then return false end
    local rec=round.GetParticipant and round.GetParticipant(ply)
    return rec~=nil and rec.Team==HVM.Constants.Team.MONSTERS and rec.Status=="alive"
end
function drg.AutonomousTarget(target)
    local round,duty=HVM.Round,HVM.AdminDuty
    if not IsValid(target) or not target:IsPlayer() or not target:Alive() or target:Team()~=HVM.Constants.Team.HUMANS
        or target:GetNoDraw() or monsters.IsRestrictedOwner and monsters.IsRestrictedOwner(target)
        or duty and duty.IsNonCombatant and duty.IsNonCombatant(target)
        or target.sam_get_nwvar and target:sam_get_nwvar("cloaked",false)==true
        or target.IsFlagSet and target:IsFlagSet(FL_NOTARGET) then return false end
    local ignore=GetConVar and GetConVar("ai_ignoreplayers")
    if ignore and ignore:GetBool() then return false end
    if not round or not round.IsHuntOpen or not round.IsHuntOpen() then return false end
    local rec=round.GetParticipant and round.GetParticipant(target)
    -- CanCombat is an attacker gate (including a medic actively reviving).
    -- A living admitted rescuer remains a valid victim and can be interrupted.
    return rec~=nil and rec.Team==HVM.Constants.Team.HUMANS and rec.Status=="alive"
end
local function hide_proxy(ply,session)
    session.proxy={move=ply:GetMoveType(),solid=ply:GetSolid(),collision=ply:GetCollisionGroup(),draw=ply:GetNoDraw(),notarget=ply:IsFlagSet(FL_NOTARGET),wasSolid=ply.IsSolid and ply:IsSolid()}
    ply:StripWeapons();ply:SetVelocity(-ply:GetVelocity())
    ply:SetNoDraw(true);ply:SetNoTarget(true);ply:SetSolid(SOLID_NONE);ply:SetMoveType(MOVETYPE_NONE)
    if ply.SetNotSolid then ply:SetNotSolid(true) end
    ply:SetCollisionGroup(COLLISION_GROUP_IN_VEHICLE)
end
local function restore_proxy(ply,session)
    local prior=session.proxy;session.proxy=nil
    if not prior or not IsValid(ply) then return end
    ply:SetNoDraw(prior.draw);ply:SetNoTarget(prior.notarget);ply:SetSolid(prior.solid)
    if ply.SetNotSolid then ply:SetNotSolid(prior.wasSolid==false) end
    ply:SetCollisionGroup(prior.collision);ply:SetMoveType(prior.move)
end
local function install_autonomous(body,ply,session)
    session.AutonomousBot=true
    body.PossessionEnabled=false
    local enemy,nemesis=body.SetEnemy,body.SetNemesis
    body.SetEnemy=function(self,target,...)
        if IsValid(target) and (not drg.AutonomousCanAct(ply,session) or not drg.AutonomousTarget(target)) then target=NULL end
        return enemy(self,target,...)
    end
    if isfunction(nemesis) then body.SetNemesis=function(self,target,...)
        if not drg.AutonomousCanAct(ply,session) or not drg.AutonomousTarget(target) then return enemy(self,NULL) end
        return nemesis(self,target,...)
    end end
    local ignored=body.ShouldIgnore
    body.ShouldIgnore=function(self,target,...)
        return not drg.AutonomousCanAct(ply,session) or not drg.AutonomousTarget(target) or isfunction(ignored) and ignored(self,target,...)
    end
    body.OnUpdateEnemy=function(self)
        if not drg.AutonomousCanAct(ply,session) then return NULL end
        local best,dist=NULL,math.huge
        local origin=self:GetPos()
        for _,target in player.Iterator() do
            if drg.AutonomousTarget(target) then
                local d=origin:DistToSqr(target:GetPos())
                if d<dist then best,dist=target,d end
            end
        end
        return best
    end
    -- DrG hostile iterators and combat callbacks still use normal relationship
    -- state; only actual admitted human participants receive hostility.
    autonomous[body]={ply=ply,session=session,targets={},active=false}
end
local function deactivate_ai(body,data)
    -- A paused coroutine must never resume its old strike after a freeze,
    -- phase transition or reassignment, even if its animation was suspended.
    data.session.HuggyAISwing=nil;data.session.HuggyAIHit=nil
    if data.active or body.GetNW2Bool and not body:GetNW2Bool("DrGBaseAIDisabled",true) then data.active=false;body:SetAIDisabled(true) end
    if body.GetEnemy and IsValid(body:GetEnemy()) then body:SetEnemy(NULL) end
    for target in pairs(data.targets) do
        if IsValid(target) then body:SetEntityRelationship(target,D_NU,99) end
        data.targets[target]=nil
    end
end
-- Relationships are refreshed together. Build a single ordered snapshot for
-- this tick only. Enemy acquisition and every actual hit still revalidate.
local function eligible_targets()
    local list,allowed={},{}
    for _,target in player.Iterator() do
        if drg.AutonomousTarget(target) then
            list[#list+1]=target
            allowed[target]=true
        end
    end
    return list,allowed
end
function drg.TickAutonomous()
    local list,allowed
    for body,data in pairs(autonomous) do
        local ply,session=data.ply,data.session
        if not IsValid(body) or not IsValid(ply) or ply.HVM_BodySession~=session or session.dying or session.releasing then
            if IsValid(body) then deactivate_ai(body,data) end
            autonomous[body]=nil
        elseif drg.AutonomousCanAct(ply,session) then
            if not list then list,allowed=eligible_targets() end
            local targets=data.targets
            for target in pairs(targets) do
                if not allowed[target] or not IsValid(target) then
                    if IsValid(target) then body:SetEntityRelationship(target,D_NU,99) end
                    targets[target]=nil
                end
            end
            for _,target in ipairs(list) do
                if not targets[target] and IsValid(target) then
                    body:SetEntityRelationship(target,D_HT,99);targets[target]=true
                end
            end
            if not data.active then data.active=true;body:SetAIDisabled(false) end
            local enemy=body.GetEnemy and body:GetEnemy()
            if IsValid(enemy) and not allowed[enemy] then body:SetEnemy(NULL) end
        else deactivate_ai(body,data) end
    end
end
if timer and timer.Create then timer.Create("HVM.DrG.AutonomousBots",.1,0,drg.TickAutonomous) end
if hook and hook.Add then hook.Add("StartCommand","HVM.DrG.InertBotProxy",function(ply,cmd)
    local session=IsValid(ply) and ply.HVM_BodySession
    if session and session.AutonomousBot then cmd:ClearMovement();cmd:ClearButtons() end
end) end


-- DrGBase schedules a relationship update on OnEntityCreated, but only
-- allocates faction state inside Initialize/_InitRelationships (Spawn).
-- During simultaneous bot spawns a valid, not-yet-spawned or pending-removal
-- HVM body can be observed by other NextBots. A pending body has no faction
-- membership yet. DrGBase replaces this table in its regular initialization.
function drg.PrepareBody(body)
    if not body.IsDrGNextbot then return end
    if body._DrGBaseFactions==nil then body._DrGBaseFactions={} end
    local update=body.UpdateRelationshipWith
    if not isfunction(update) then return end
    body.UpdateRelationshipWith=function(self,target,...)
        if not IsValid(self) or self:IsMarkedForDeletion() or not IsValid(target) or target:IsMarkedForDeletion() then return end
        -- A different addon may also expose an uninitialized DrG entity.
        -- Its own initialization/OnEntityCreated update will establish the
        -- actual relationship; don't query its not-yet-existent membership.
        if target.IsDrGNextbot and type(target._DrGBaseFactions)~="table" then return end
        return update(self,target,...)
    end
end

function drg.Detach(body, ply)
    -- DrGBase normally teleports back to the original spawn on exit.
    local pos, eyes = ply:GetPos(), ply:EyeAngles()
    body:Dispossess()
    ply:SetPos(pos)
    ply:SetEyeAngles(eyes)
end

function drg.Release(ply, session)
    local body = session.body
    if session.AutonomousBot then
        local data=autonomous[body];autonomous[body]=nil
        if data and IsValid(body) and not body:IsMarkedForDeletion() then deactivate_ai(body,data) end
        restore_proxy(ply,session)
        return
    end
    if IsValid(body) and body.IsPossessor and body:IsPossessor(ply) then
        session.releasing = true
        drg.Detach(body, ply)
    elseif session.linked then
        -- An external removal can invalidate the body before we can detach it.
        ply:SetNW2Entity("DrGBasePossessing", NULL)
        ply:SetCollisionGroup(COLLISION_GROUP_PLAYER)
        ply:SetNoTarget(false)
        ply:SetNoDraw(false)
        ply:AllowFlashlight(true)
    end
    if session.linked then ply:StripWeapon("drgbase_possession") end
end

local function noop() end

local function melee(damage, range, angle)
    return function(self)
        self:Attack({ damage = damage, range = range, angle = angle, type = DMG_CLUB })
    end
end

local function step(self)
    self:EmitSound("re2/em6200/land.mp3", 80, 65, 0.45)
end

local function configure_siren(body, ply)
    -- CustomInitialize registers sequence callbacks by value. Supply the PvP
    -- handlers before Spawn, without modifying DrGBase's shared class tables.
    body.OnSpawn, body.OnTakeDamage, body.CustomThink = noop, noop, noop
    body.OnNewEnemy, body.OnLastEnemy, body.Grab = noop, noop, noop
    body.Footstep, body.LeftFootstep, body.RightFootstep = step, step, step
    body.SlashFunction = melee(35, 245, 135)
    body.StompFunction = melee(30, 180, 360)
    body.PunchGroundFunction = melee(65, 245, 105)

    local abilities = ply.HVM_ActiveAbilities or {}
    local primary = abilities[1] == "stomp" and "attack6" or "attack1"
    local original = body.PossessionBinds
    body.PossessionBinds = {
        [IN_ATTACK] = {{ coroutine = true, onkeydown = function(self)
            if self:GetCooldown("HVM.Primary") > 0 then return end
            self:SetCooldown("HVM.Primary", 1)
            self:PlaySequenceAndMove(primary, 1, self.PossessionFaceForward)
        end }},
        [IN_ATTACK2] = {{ coroutine = true, onkeydown = function(self)
            if self:GetCooldown("HVM.Heavy") > 0 then return end
            self:SetCooldown("HVM.Heavy", 2)
            self:PlaySequenceAndMove("attack7", 1, self.PossessionFaceForward)
        end }},
        -- Handle stance outside the animation coroutine. KeyPressed was missed
        -- while an attack/ledge animation occupied that coroutine.
        [IN_DUCK] = {{
            onkeydown = function(self)
                if self.HVM_CrouchHeld then return end
                self.HVM_CrouchHeld = true
                if self:IsCrouching() then self:UnCrouch() else self:ToCrouch() end
            end,
            onkeyup = function(self) self.HVM_CrouchHeld = false end
        }},
        [IN_JUMP] = original[IN_JUMP],
        [IN_RELOAD] = original[IN_RELOAD]
    }
    -- Keep the original reload cooldown but replace the unbounded sweep and
    -- constraint removal. Landing likewise uses sound only.
    body.RoarEvent = function(self)
        self:EmitSound("trevor_henderson/siren_head_vb/roar2.wav", 85, 100, 0.55)
        self:Attack({ damage = 25, range = 750, angle = 90, type = DMG_SONIC })
        self:PlaySequenceAndMove("roar", 1, self.PossessionFaceForward)
    end
    local stand = body.UnCrouch
    body.UnCrouch = function(self)
        local size = self.CollisionBounds * self.ModelScale
        if monsters.HasRoom(self, ply, self:GetPos() + Vector(0, 0, 1), Vector(-size.x, -size.y, 0), size) then
            stand(self)
        else ply:ChatPrint("Слишком низкий потолок, чтобы встать.") end
    end
end

-- The Workshop Huggy implementation copies GetBodyGroups() (descriptors)
-- to SetBodyGroups() (a string), and errors before the broken door is spawned.
-- Replace only this managed instance's door callback, not the global Entity
-- metatable, the Workshop archive or the rest of CustomThink.
-- Workshop Huggy binds AttackFunction to two sequence events. DrG's gesture
-- event dispatcher compares those events with the unrelated main animation
-- cycle, so an event can fire each frame after its threshold. Disable those
-- native bindings on this instance *before* CustomInitialize captures them;
-- drive the original attack once from the public gesture callback instead.
function drg.FixHuggyMelee(body,owner,session)
    if not isfunction(body.OnMeleeAnims) or not isfunction(body.AttackFunction)
        or not isfunction(body.PlaySequence) or not isfunction(body.IsPlayingSequence) then return end
    local attack=body.AttackFunction
    local face=body.FaceEnemy
    local swing
    local function allowed(self)
        local duty=HVM.AdminDuty
        return self==body and IsValid(self) and not self:IsMarkedForDeletion()
            and IsValid(owner) and owner:Alive() and owner.HVM_BodySession==session
            and session and session.linked and not session.dying and not session.releasing
            and monsters.ResolvePlayer(self)==owner
            and not (duty and duty.IsNonCombatant and duty.IsNonCombatant(owner))
            and not (monsters.IsRestrictedOwner and monsters.IsRestrictedOwner(owner))
            and not (HVM.Round and HVM.Round.CanCombat and not HVM.Round.CanCombat(owner))
    end
    local function invoke(ent)
        -- The verified native AttackFunction calls Attack synchronously, which
        -- schedules exactly one delayed Timer for the entire multi-target hit.
        -- Guard that callback itself so no damage, view punch or impact sound
        -- leaks after role/session/round changes. Other instance timers retain
        -- their original behavior. Restore the inherited method even on error.
        local nativeTimer=ent.Timer
        if not isfunction(nativeTimer) then return false end
        local tbl=ent.GetTable and ent:GetTable()
        local previous=nativeTimer
        if type(tbl)=="table" then previous=rawget(tbl,"Timer") end
        local round=HVM.Round
        local record=round and round.GetParticipant and round.GetParticipant(owner)
        ent.Timer=function(self,delay,callback,...)
            if self~=ent or not isfunction(callback) then return nativeTimer(self,delay,callback,...) end
            return nativeTimer(self,delay,function(actual,...)
                if not allowed(actual) or HVM.Round~=round
                    or round and round.GetParticipant and round.GetParticipant(owner)~=record then return end
                return callback(actual,...)
            end,...)
        end
        local ok,err=pcall(attack,ent)
        ent.Timer=previous
        if not ok and ErrorNoHalt then ErrorNoHalt("[HVM] Huggy melee callback: "..tostring(err).."\n") end
        return ok
    end
    body.AttackFunction=function() end -- legacy registered events are inert
    body.OnMeleeAnims=function(self,enemy)
        if not allowed(self) or self:GetCooldown("Wat")~=0
            or self:IsPlayingSequence("attack1") or self:IsPlayingSequence("attack2") then return end
        local seq="attack"..math.random(1,2)
        local token={Fired=false,Expires=CurTime()+10}
        local threshold=seq=="attack1" and .45 or .05 -- original native sequence event fractions
        swing=token
        self:SetCooldown("Wat",1)
        local duration=self:PlaySequence(seq,1,function(ent,cycle,layer)
            if swing~=token then return true end
            if not allowed(ent) or CurTime()>token.Expires then swing=nil return true end
            if not token.Fired and isnumber(cycle) and cycle>=threshold and cycle<=1 then
                token.Fired=true -- before the callback: reentrant or duplicate samples cannot repeat
                if not invoke(ent) then swing=nil return true end
            end
            local stop=isfunction(face) and face(ent,cycle,layer)
            -- DrG's gesture coroutine may otherwise wait forever on cycle=1.
            if stop or isnumber(cycle) and cycle>=1 then swing=nil return true end
        end)
        if isnumber(duration) and duration>0 and duration<math.huge then
            token.Expires=CurTime()+duration+.5
        elseif swing==token then swing=nil end
    end
end
-- Short non-stacking slow on actual admitted body HP loss. Armor-only,
-- world damage, blocked/lethal hits and the invisible proxy do not trigger it.
function drg.HuggyCanSlow(owner,session,attacker)
    local round,duty=HVM.Round,HVM.AdminDuty
    if not session or not session.HuggySlow or not session.linked or session.dying or session.releasing
        or not IsValid(owner) or not owner:Alive() or owner.HVM_BodySession~=session
        or not IsValid(session.body) or session.body:IsMarkedForDeletion() or session.body.HVM_BodyOwner~=owner
        or not IsValid(attacker) or not attacker:IsPlayer() or not attacker:Alive() or attacker==owner
        or attacker.GetNoDraw and attacker:GetNoDraw() or attacker.sam_get_nwvar and attacker:sam_get_nwvar("cloaked",false)==true
        or attacker:Team()~=HVM.Constants.Team.HUMANS or owner:Team()~=HVM.Constants.Team.MONSTERS
        or monsters.IsRestrictedOwner and (monsters.IsRestrictedOwner(owner) or monsters.IsRestrictedOwner(attacker))
        or duty and duty.IsNonCombatant and (duty.IsNonCombatant(owner) or duty.IsNonCombatant(attacker))
        or not round or not round.IsHuntOpen or not round.IsHuntOpen()
        or not round.CanCombat or not round.CanCombat(attacker) then return false end
    local source,target=round.GetParticipant(attacker),round.GetParticipant(owner)
    return source~=nil and target~=nil and source.Team==HVM.Constants.Team.HUMANS and source.Status=="alive"
        and target.Team==HVM.Constants.Team.MONSTERS and target.Status=="alive"
end
function drg.ApplyHuggyHitSlow(owner,session,attacker,loss)
    if not isnumber(loss) or loss~=loss or loss<=0 or loss==math.huge or not drg.HuggyCanSlow(owner,session,attacker)
        or session.body:Health()<=0 then return false end
    local slow,now=session.HuggySlow,CurTime()
    if now<(slow.nextAt or 0) then return false end
    slow.record=HVM.Round.GetParticipant(owner);slow.untilAt=now+slow.duration;slow.nextAt=now+slow.cooldown
    return true
end
function drg.ConfigureHuggyHitSlow(body,owner,session,class)
    local cfg=class.Huggy or {}
    local function bounded(key,default,lo,hi)
        local n=tonumber(cfg[key]);if not n or n~=n or math.abs(n)==math.huge then n=default end
        return math.max(lo,math.min(hi,n))
    end
    local duration=bounded("HitSlowDuration",.5,.1,2)
    local slow={multiplier=bounded("HitSlowMultiplier",.82,.5,1),duration=duration,
        cooldown=math.max(duration,bounded("HitSlowCooldown",.8,.2,3))}
    session.HuggySlow=slow
    local update=body.OnUpdateSpeed
    if not isfunction(update) then return end
    body.OnUpdateSpeed=function(self,...)
        local speed=update(self,...)
        local round=HVM.Round
        if not IsValid(owner) or not owner:Alive() or owner.HVM_BodySession~=session or session.dying or session.releasing
            or not round or not round.IsHuntOpen or not round.IsHuntOpen()
            or monsters.IsRestrictedOwner and monsters.IsRestrictedOwner(owner)
            or slow.record and round.GetParticipant(owner)~=slow.record then
            slow.untilAt=nil;slow.nextAt=nil;slow.record=nil;return speed
        end
        if slow.untilAt and CurTime()<slow.untilAt and isnumber(speed) and speed>0
            and not (self.IsClimbing and self:IsClimbing()) then return speed*slow.multiplier end
        return speed
    end
    local crouch=body.ToCrouch
    if isfunction(crouch) then body.ToCrouch=function(self,...)
        local result=crouch(self,...)
        local speed=self:OnUpdateSpeed()
        if self.SetSpeed and isnumber(speed) and speed>=0 then self:SetSpeed(speed) end
        return result
    end end
end

-- AI-only Huggy: native OnMeleeAttack grabs/kills every human under 200 HP,
-- native landing does 560 damage and OnContact destroys props instantly.
-- Replace those per-instance callbacks; player-controlled Huggy is untouched.
function drg.AdmitAutonomousHuggyDamage(session,victim,damage)
    local hit=session and session.HuggyAIHit
    if not hit or hit.admitted or hit.target~=victim or damage:GetInflictor()~=session.body then return false end
    hit.admitted=true -- one admitted DamageInfo synchronously per swing
    return true
end
function drg.FixAutonomousHuggy(body,owner,session,class)
    local cfg=class.Huggy and class.Huggy.BotAI or {}
    local function bounded(key,default,lo,hi)
        local n=tonumber(cfg[key]);if not n or n~=n or math.abs(n)==math.huge then n=default end
        return math.max(lo,math.min(hi,n))
    end
    local amount=bounded("Damage",35,1,100)
    local range=bounded("MeleeRange",115,32,175)
    local windup=bounded("Windup",.4,.15,.65)
    local cooldown=math.max(windup+.2,bounded("Cooldown",1.15,.5,4))
    local ahead=bounded("CrouchLookAhead",48,16,96)
    local clearanceInterval=bounded("ClearanceInterval",.15,.1,.5)
    local standDelay=bounded("StandDelay",.35,.2,1.5)
    local replanDelay=bounded("ReplanDelay",.8,.4,3)
    session.AutonomousHuggy=true
    body.MeleeAttackRange=range
    local nextAttack,clearAt,standSince,nextReplan=0,0,nil,0
    local function allowed(self)
        return self==body and drg.AutonomousCanAct(owner,session)
    end
    local function in_range(self,target,withLOS)
        if not allowed(self) or not drg.AutonomousTarget(target) then return false end
        if self:GetPos():DistToSqr(target:GetPos())>range*range then return false end
        if not withLOS then return true end
        local trace=util.TraceLine({start=self:WorldSpaceCenter(),endpos=target:WorldSpaceCenter(),filter={self,owner},mask=MASK_SHOT})
        return trace and not trace.StartSolid and (not trace.Hit or trace.Entity==target)
    end
    local function swing(self,target)
        local now=CurTime()
        if now<nextAttack or session.HuggyAISwing or not in_range(self,target,true) then return end
        if not isfunction(self.PlaySequenceAndWait) or self.LookupSequence and self:LookupSequence("attack1")==-1 then return end
        local round=HVM.Round
        local record=round.GetParticipant(owner)
        local targetRecord=round.GetParticipant(target)
        local token={target=target,ready=now+windup,fired=false,record=record,targetRecord=targetRecord}
        session.HuggyAISwing=token;nextAttack=now+cooldown
        self:FaceTowards(target:GetPos())
        -- attack1 is .667s in the supplied MDL; playback .8 gives a readable
        -- .83s swing. No native sequence event is allowed to deliver damage.
        self:PlaySequenceAndWait("attack1",.8,function(ent,cycle)
            if session.HuggyAISwing~=token or not allowed(ent) or HVM.Round~=round or round.GetParticipant(owner)~=record then return true end
            if not token.fired and isnumber(cycle) and cycle>=.45 and CurTime()>=token.ready then
                token.fired=true
                if drg.AutonomousTarget(target) and round.GetParticipant(target)==targetRecord and in_range(ent,target,true) then
                    local damage=DamageInfo()
                    damage:SetAttacker(owner);damage:SetInflictor(ent);damage:SetDamageType(DMG_CLUB);damage:SetDamage(amount)
                    damage:SetDamageForce(Vector(0,0,0))
                    local hit={target=target,admitted=false};session.HuggyAIHit=hit
                    local ok,err=pcall(target.TakeDamageInfo,target,damage)
                    session.HuggyAIHit=nil
                    local sound="npc/zombie/claw_strike1.wav"
                    if ok and hit.admitted and file.Exists("sound/"..sound,"GAME") then ent:EmitSound(sound,70,100,.7) end
                    if not ok and ErrorNoHalt then ErrorNoHalt("[HVM] Autonomous Huggy hit: "..tostring(err).."\n") end
                end
            end
            if IsValid(target) then ent:FaceTowards(target:GetPos()) end
            if isnumber(cycle) and cycle>=1 then return true end
        end)
        if session.HuggyAISwing==token then session.HuggyAISwing=nil end
    end
    body.OnMeleeAttack=swing;body.OnMeleeAnims=swing
    body.AttackFunction=noop;body.Attack=noop;body.Grab=noop;body.JumpscareEntity=noop
    body.OnContact=noop;body.OnRangeAttack=noop;body.OnChaseEnemy=noop;body.AttemptJumpAtTarget=noop;body.UnstickFromCeiling=noop
    -- Open nearby native map doors without throwing a physics door at humans.
    body.DestroyedDoor=function(self)
        if not allowed(self) then return end
        for _,door in ipairs(ents.FindInSphere(self:GetPos(),50)) do
            if IsValid(door) and not door:IsMarkedForDeletion() then
                local className=door:GetClass()
                if className=="prop_door_rotating" or className=="func_door" or className=="func_door_rotating" then door:Fire("Open") end
            end
        end
    end
    body.OnLandOnGround=function(self)
        if not allowed(self) then return end
        local path="physics/body/body_medium_impact_hard1.wav"
        if file.Exists("sound/"..path,"GAME") then self:EmitSound(path,75,82,.65) end
        if isfunction(self.PlaySequence) then self:PlaySequence("jump_end") end
    end
    body.ShouldRun=function(self)
        local target=self:GetEnemy()
        return allowed(self) and drg.AutonomousTarget(target) and not self:IsCrouching() and self:GetPos():DistToSqr(target:GetPos())>400*400
    end
    local function replan(self,now)
        if now<nextReplan then return end
        nextReplan=now+replanDelay
        if self.GetPath then
            local path=self:GetPath()
            if path and path.Invalidate then path:Invalidate() end
        end
        if self.loco and self.loco.ClearStuck then self.loco:ClearStuck() end
    end
    local function clear_hull(self,a,b,size)
        local trace=util.TraceHull({start=a,endpos=b,mins=Vector(-size.x,-size.y,0),maxs=size,filter={self,owner},mask=MASK_NPCSOLID})
        return trace and not trace.Hit and not trace.StartSolid and not trace.AllSolid
    end
    local function clearance(self,now)
        if not allowed(self) or not self:IsOnGround() or self:IsClimbing() or self:IsPlayingAnimation() then return end
        if not isvector(self.CollisionBounds) or not isvector(self.CrouchCollisionBounds) or not isnumber(self.ModelScale) then return end
        local stand=self.CollisionBounds*self.ModelScale
        local low=self.CrouchCollisionBounds*self.ModelScale
        local pos=self:GetPos()+Vector(0,0,2)
        local dir=self:GetVelocity();dir.z=0
        local speed=math.sqrt(dir:Length2DSqr())
        if speed<10 then dir=self:GetForward();dir.z=0 end
        dir=dir:GetNormalized()
        -- At sprint speed the body can travel farther than the base look-ahead
        -- between clearance samples. Probe at least one sample ahead, bounded.
        local distance=math.min(128,math.max(ahead,speed*clearanceInterval+16))
        local destination=pos+dir*distance
        local standClear=clear_hull(self,pos,destination,stand)
        if self:IsCrouching() then
            if standClear and clear_hull(self,pos,pos,stand) then
                standSince=standSince or now
                if now-standSince>=standDelay then self:UnCrouch();standSince=nil;replan(self,now) end
            else standSince=nil end
        elseif not standClear and clear_hull(self,pos,pos,low) and clear_hull(self,pos,destination,low) then
            self:ToCrouch();standSince=nil;replan(self,now)
        end
    end
    -- Vanilla CustomThink's single vertical ray starts auto-crouch only once
    -- almost motionless and can stand in obstructions. Replace it for this AI
    -- (grab cleanup is unnecessary because grab/jumpscare are disabled).
    body.CustomThink=function(self)
        if not allowed(self) then return end
        local now=CurTime()
        if now<clearAt then return end
        clearAt=now+clearanceInterval
        clearance(self,now)
        if self.SetPoseParameter then self:SetPoseParameter("move_z",self:GetVelocity().z) end
        local enemy=self:GetEnemy()
        if self.DirectPoseParametersAt then
            if drg.AutonomousTarget(enemy) and self:IsInSight(enemy) then self:DirectPoseParametersAt(enemy:GetPos(),"aim_pitch","aim_yaw",self:EyePos())
            else self:DirectPoseParametersAt(nil,"aim_pitch","aim_yaw",self:EyePos()) end
        end
        if isfunction(self.DestroyedDoor) then self:DestroyedDoor() end
    end
    body.OnStuck=function(self)
        if not allowed(self) then return end
        local now=CurTime()
        if now<nextReplan then return end
        clearance(self,now);replan(self,now)
    end
end

function drg.FixHuggyDoors(body)
    if not isfunction(body.DestroyedDoor) then return end
    body.DestroyedDoor=function(self)
        if not IsValid(self) then return end
        local owner=self.HVM_BodyOwner
        if IsValid(owner) and (monsters.IsRestrictedOwner and monsters.IsRestrictedOwner(owner)
            or HVM.Round and HVM.Round.CanCombat and not HVM.Round.CanCombat(owner)) then return end
        for _,door in ipairs(ents.FindInSphere(self:LocalToWorld(Vector(0,0,5)),50)) do
            if not IsValid(self) then return end
            if IsValid(door) and not door:IsMarkedForDeletion() then
                local class=door:GetClass()
                if class=="prop_door_rotating" then
                    -- Preserve the active submodel IDs, not bodygroup metadata.
                    local groups={}
                    for id=0,door:GetNumBodyGroups()-1 do groups[id]=door:GetBodygroup(id) end
                    local skin=door:GetSkin()
                    local replacement=ents.Create("prop_physics")
                    if not IsValid(replacement) then return end
                    replacement:SetModel(door:GetModel())
                    replacement:SetPos(door:GetPos())
                    replacement:SetAngles(door:GetAngles())
                    replacement:SetCustomCollisionCheck(true)
                    replacement:Spawn()
                    -- Do not destroy the original door if creation failed.
                    if IsValid(replacement) and not replacement:IsMarkedForDeletion() then
                        local phys=replacement:GetPhysicsObject()
                        if IsValid(phys) and IsValid(door) and not door:IsMarkedForDeletion() and IsValid(self) then
                            replacement:SetSkin(skin)
                            for id,value in pairs(groups) do
                                if id<replacement:GetNumBodyGroups() and value>=0 and value<replacement:GetBodygroupCount(id) then
                                    replacement:SetBodygroup(id,value)
                                end
                            end
                            door:EmitSound("doors/heavy_metal_stop1.wav",350,120)
                            door:Remove()
                            -- ApplyForceOffset expects a world point; the addon
                            -- passed a local center. Apply at mass center directly.
                            phys:ApplyForceCenter(self:GetForward()*30000)
                        else replacement:Remove() end
                    end
                elseif class=="func_door" or class=="func_door_rotating" then
                    door:Fire("Open")
                end
            end
        end
    end
end

-- DrGBase records movement in its own StartCommand and consumes it later
-- in _HandlePossession (both Think and a coroutine), outside HVM hook
-- ordering. Gate only this managed body, preserving its original methods.
function drg.ClearRoundInput(body)
    local direction=body._DrGBaseMoveDir
    if not direction or direction.x~=0 or direction.y~=0 or direction.z~=0 then
        body._DrGBaseMoveDir=Vector(0,0,0)
    end
    body._DrGBasePossLast4DIR=""
end
function drg.ClearRoundLockOn(body)
    -- Native LockOnEntity adds a removal callback guarded by this ID.
    -- Invalidate callbacks installed before the hold so they cannot re-lock
    -- an unrelated target when the hunt resumes.
    body._DrGBaseAutoLockOnID=(tonumber(body._DrGBaseAutoLockOnID) or 0)+1
    if body.PossessionLockOn then body:PossessionLockOn(NULL) end
end
function drg.InstallRoundInputGate(body,ply,session)
    if body.HVM_RoundInputGateSession==session then return end
    body.HVM_RoundInputGateSession=session
    local function locked()
        if not IsValid(ply) or ply.HVM_BodySession~=session or not session.linked then return false,false end
        if monsters.IsRestrictedOwner and monsters.IsRestrictedOwner(ply) then return true,true end
        local round=HVM.Round
        if not round or not round.GetInputLock then return false,false end
        return round.GetInputLock(ply)
    end
    local clear_direction=drg.ClearRoundInput
    -- DrG supports raw key/button callbacks outside _HandlePossession.
    -- Copy only actual bind lists; the Workshop class tables remain untouched.
    local binds=body.PossessionBinds
    if type(binds)=="table" then
        local guarded,changed={},false
        for key,list in pairs(binds) do
            if type(list)=="table" then
                local out={}
                for i,bind in ipairs(list) do
                    if type(bind)=="table" then
                        local copy={}
                        for name,callback in pairs(bind) do
                            if type(name)=="string" and isfunction(callback)
                                and (name:sub(1,5)=="onkey" or name:sub(1,8)=="onbutton") then
                                local original=callback
                                copy[name]=function(self,...)
                                    if locked() then clear_direction(self);return end
                                    return original(self,...)
                                end
                                changed=true
                            else copy[name]=callback end
                        end
                        out[i]=copy
                    else out[i]=bind end
                end
                guarded[key]=out
            else guarded[key]=list end
        end
        if changed then body.PossessionBinds=guarded end
    end
    for _,name in ipairs({"_HandlePossession","PossessionThink","Approach","MoveTowards","FaceTowards"}) do
        local original=body[name]
        if isfunction(original) then
            body[name]=function(self,...)
                if locked() then clear_direction(self);return end
                return original(self,...)
            end
        end
    end
    local cycle=body.CycleViewPresets
    if isfunction(cycle) then
        body.CycleViewPresets=function(self,...)
            local _,look=locked()
            if look then return end
            return cycle(self,...)
        end
    end
    local fetch=body.PossessionFetchLockOn
    if isfunction(fetch) then
        body.PossessionFetchLockOn=function(self,...)
            local _,look=locked()
            if look then return end
            return fetch(self,...)
        end
    end
    local lockon=body.PossessionLockOn
    if isfunction(lockon) then
        body.PossessionLockOn=function(self,target,...)
            local _,look=locked()
            -- Clearing an existing target remains allowed during a hold.
            if look and IsValid(target) then return end
            return lockon(self,target,...)
        end
    end
    -- Abort an in-flight root-motion sequence at its next coroutine callback
    -- instead of repeatedly teleporting its body back after every update.
    local sequence=body.PlaySequenceAndWait
    if isfunction(sequence) then
        body.PlaySequenceAndWait=function(self,seq,rate,callback)
            if locked() then return end
            return sequence(self,seq,rate,function(ent,...)
                if locked() then clear_direction(ent);return true end
                if isfunction(callback) then return callback(ent,...) end
            end)
        end
    end
end

function drg.Spawn(ply, class, session)
    local body = session.body
    local siren = class.Adapter == "siren_head"
    local botAI=wants_autonomous(ply)
    if not body.IsDrGNextbot or not body.SetAIDisabled
        or botAI and (not body.SetEnemy or not body.SetEntityRelationship or not body.SetDefaultRelationship)
        or not botAI and (not ply.DrG_IsPossessing or not body.Possess or not body.Dispossess
            or not body.IsPossessor or body.PossessionEnabled == false) then
        return false, "Этот NextBot не поддерживает управление DrGBase."
    end
    if siren and (not body.PossessionViews or not body.PossessionViews[1] or body.PossessionViews[1].eyepos
        or not body.PossessionBinds or not body.CollisionBounds or not isnumber(body.ModelScale)) then
        return false, "Несовместимая версия Сиреноголового или DrGBase."
    end
    local size = body.CollisionBounds and isnumber(body.ModelScale) and body.CollisionBounds * body.ModelScale
    local pos = size and monsters.FindSpawn(body, ply, Vector(-size.x, -size.y, 0), size)
    if not size or not pos then return false, "Не найдена подходящая точка для этого NextBot." end
    if siren then
        configure_siren(body, ply)
        body.PossessionViews = { body.PossessionViews[1] }
    elseif class.EntityClass=="npc_drg_huggy_wuggy" or class.EntityClass=="npc_drg_hvm_huggy_wuggy" then
        drg.FixHuggyDoors(body);drg.FixHuggyMelee(body,ply,session)
        if HVMHuggyCompat and HVMHuggyCompat.Configure then HVMHuggyCompat.Configure(body,ply,class,session) end
        drg.ConfigureHuggyHitSlow(body,ply,session,class)
    end
    if botAI then
        install_autonomous(body,ply,session)
        if class.EntityClass=="npc_drg_huggy_wuggy" or class.EntityClass=="npc_drg_hvm_huggy_wuggy" then drg.FixAutonomousHuggy(body,ply,session,class) end
    end
    local canPossess, onDamage = body.CanPossess, body.OnDealtDamage
    body.CanPossess = function(self, candidate)
        return not session.AutonomousBot and candidate == ply and ply.HVM_BodySession == session and not session.dying
            and not (monsters.IsRestrictedOwner and monsters.IsRestrictedOwner(ply))
            and (not canPossess or canPossess(self, candidate))
    end
    body.CanDispossess = function() return session.releasing == true end
    body.OnDealtDamage = function(self, victim, damage)
        if session.dying or monsters.ResolvePlayer(self) ~= ply
            or monsters.IsRestrictedOwner and monsters.IsRestrictedOwner(ply) then return true end
        if session.AutonomousBot then
            if not drg.AutonomousCanAct(ply,session) then return true end
            if IsValid(victim) and (victim:IsPlayer() or victim:IsNPC() or victim:IsNextBot()) and not drg.AutonomousTarget(victim) then return true end
        end
        if monsters.IsFriendlyFire(self, victim) then return true end
        if HVM.Round and HVM.Round.BlockDamage and HVM.Round.BlockDamage(monsters.ResolvePlayer(victim),ply) then return true end
        -- Addon callbacks may issue a death notice or apply the hit themselves.
        -- Publish player attribution before entering them, not afterwards.
        damage:SetAttacker(ply)
        local result
        if not siren and onDamage then result = onDamage(self, victim, damage) end
        damage:SetAttacker(ply)
        return result
    end
    body.OnKilled = function(_, damage) monsters.BodyDied(ply, session, damage) end
    body.OnFatalDamage = body.OnKilled
    -- DrG_RagdollDeath (e.g. grab by an ordinary NPC) bypasses OnKilled:
    -- it removes the victim, then calls DrG_DeathNotice/OnNPCKilled. Preserve
    -- its real damage data before removal and suppress only our body's NPC
    -- notice; the owner will receive the single regular PlayerDeath.
    local ragdollDeath,deathNotice=body.DrG_RagdollDeath,body.DrG_DeathNotice
    if isfunction(ragdollDeath) then
        body.DrG_RagdollDeath=function(self,damage)
            if ply.HVM_BodySession==session then monsters.BodyDied(ply,session,damage) end
            return ragdollDeath(self,damage)
        end
    end
    if isfunction(deathNotice) then
        body.DrG_DeathNotice=function(self,attacker,inflictor)
            if ply.HVM_BodySession==session then
                monsters.BodyDeathNotice(ply,session,attacker,inflictor)
                return
            end
            return deathNotice(self,attacker,inflictor)
        end
    end
    drg.InstallRoundInputGate(body,ply,session)
    body:SetPos(pos)
    body:Spawn()
    if not IsValid(body) or body:IsMarkedForDeletion() then return false, "NextBot удалён при создании." end
    body:Activate()
    body:SetAIDisabled(true)
    if session.AutonomousBot then
        body:SetDefaultRelationship(D_NU)
        body:SetEnemy(NULL)
        hide_proxy(ply,session)
        return true
    end
    return body:Possess(ply) == "ok" and body:IsPossessor(ply), "Не удалось передать управление NextBot."
end
