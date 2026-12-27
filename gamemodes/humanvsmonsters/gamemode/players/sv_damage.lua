local monsters = HVM.Monsters
local slowPending=setmetatable({},{__mode="k"})
local function capture_huggy_slow(victim,target,attacker,damage)
    local session=target and target.HVM_BodySession
    local drg=monsters.DrG
    if not session or session.body~=victim or not session.HuggySlow or not drg or not drg.HuggyCanSlow
        or not drg.HuggyCanSlow(target,session,attacker) or damage:GetDamage()<=0 or victim:Health()<=0 then return end
    local list=slowPending[victim]
    local tick=CurTime()
    if not list or list.tick~=tick then list={tick=tick};slowPending[victim]=list end
    if #list>=8 then table.remove(list,1) end
    list[#list+1]={damage=damage,health=victim:Health(),owner=target,session=session,attacker=attacker,
        record=HVM.Round.GetParticipant(target),source=HVM.Round.GetParticipant(attacker)}
end
hook.Add("PostEntityTakeDamage","HVM.Huggy.ActualHitSlow",function(victim,damage,took)
    local list=slowPending[victim]
    if not list or list.tick~=CurTime() then slowPending[victim]=nil;return end
    local index
    for i=#list,1,-1 do if list[i].damage==damage then index=i break end end
    if not index and #list==1 then index=1 end
    if not index then return end
    local entry=table.remove(list,index);if #list==0 then slowPending[victim]=nil end
    -- Post hooks may expose a different Lua wrapper for the same DamageInfo.
    -- A same-tick fallback is accepted only from the same authoritative source.
    local attacker=monsters.ResolveDamageOwner(damage:GetAttacker())
    if not attacker then attacker=monsters.ResolveDamageOwner(damage:GetInflictor()) end
    if not took or attacker~=entry.attacker or not IsValid(victim) or victim:Health()<=0 or victim:Health()>=entry.health
        or HVM.Round.GetParticipant(entry.owner)~=entry.record or HVM.Round.GetParticipant(entry.attacker)~=entry.source then return end
    local drg=monsters.DrG
    if drg and drg.ApplyHuggyHitSlow then drg.ApplyHuggyHitSlow(entry.owner,entry.session,entry.attacker,entry.health-victim:Health()) end
end)


local function combatant(ent)
    if not IsValid(ent) then return end
    if ent.HVM_AdminTestBody and isfunction(ent.GetPossessor) then
        local staff=ent:GetPossessor()
        local duty=HVM.AdminDuty
        if duty and duty.IsNonCombatant(staff) then return staff end
    end
    local ply = monsters.ResolvePlayer(ent)
    if ply then return ply end
    local owner = ent.HVM_BodyOwner
    local session = IsValid(owner) and owner.HVM_BodySession
    if session and session.body == ent then return owner end -- body still spawning
end

function monsters.ResolveDamageOwner(ent)
    -- Projectiles/weapons may carry the source as an owner chain. Do not follow
    -- NPC owners/creators: spawning an ordinary NPC does not turn it into a player.
    for _ = 1, 4 do
        if not IsValid(ent) then return end
        local ply = combatant(ent)
        if ply then return ply end
        if ent:IsNPC() or ent:IsNextBot() then return end
        local parent = ent:GetOwner()
        if parent == ent then return end
        ent = parent
    end
end

local function admin_test_source(ent)
    for _=1,4 do
        if not IsValid(ent) then return false end
        if ent.HVM_AdminTestBody then return true end
        if ent:IsNPC() or ent:IsNextBot() then return false end
        local owner=ent:GetOwner()
        if owner==ent then return false end
        ent=owner
    end
    return false
end
-- A denied hit must never apply knockback, even if another hook observes
-- the damage object after the gamemode's veto.
-- Grace hazards never include player-owned objects or stale controlled
-- bodies. Attribution stays unchanged in the active hunt; this classifier
-- is only consulted on a valid grace target with no ordinary combat.
local function player_owned_hazard(ent)
    for _=1,4 do
        if not IsValid(ent) then return false end
        if ent:IsPlayer() or ent.HVM_BodyOwner or ent.HVM_AdminTestBody
            or HVM.Building and HVM.Building.IsProtectedProp and HVM.Building.IsProtectedProp(ent) then return true end
        local creator=ent.GetCreator and ent:GetCreator()
        if IsValid(creator) and creator:IsPlayer() then return true end
        local owner=ent.GetOwner and ent:GetOwner()
        if owner==ent then return false end
        ent=owner
    end
    return false
end
local function environmental_hit(victim,attacker,source,inflictor,damage)
    if attacker~=nil then
        -- Source can report its own fall/drowning as self damage. Do not
        -- admit self-inflicted weapons, explosives or owned inflictors.
        return attacker==victim and damage.GetDamageType and bit.band(damage:GetDamageType(),DMG_FALL+DMG_DROWN)~=0
            and (source==victim or not IsValid(source)) and (inflictor==victim or not IsValid(inflictor))
    end
    return not player_owned_hazard(source) and not player_owned_hazard(inflictor)
end
local function deny_hit(damage)
    damage:SetDamage(0)
    damage:SetDamageForce(Vector(0,0,0))
    return true
end
hook.Add("EntityTakeDamage", "HVM.Combat.MonsterFriendlyFire", function(victim, damage)
    local target = combatant(victim)
    local source,inflictor=damage:GetAttacker(),damage:GetInflictor()
    local attacker=monsters.ResolveDamageOwner(source)
    if not attacker and inflictor~=source then attacker=monsters.ResolveDamageOwner(inflictor) end
    local duty=HVM.AdminDuty
    -- Autonomous NPCs still map to their logical bot, but the inert proxy is
    -- not a second damageable body. The explicit body-death carrier is exempt.
    local targetSession=target and target.HVM_BodySession
    if victim==target and targetSession and targetSession.AutonomousBot and not target.HVM_RoundBodyDeathTransfer then return deny_hit(damage) end
    local sourceSession=attacker and attacker.HVM_BodySession
    if sourceSession and sourceSession.AutonomousBot and monsters.DrG then
        if not monsters.DrG.AutonomousCanAct(attacker,sourceSession) then return deny_hit(damage) end
        if IsValid(victim) and (victim:IsPlayer() or victim:IsNPC() or victim:IsNextBot()) and not monsters.DrG.AutonomousTarget(victim) then return deny_hit(damage) end
        if sourceSession.AutonomousHuggy and not monsters.DrG.AdmitAutonomousHuggyDamage(sourceSession,victim,damage) then return deny_hit(damage) end
    end
    -- Duty cannot damage gameplay players, NPCs or props; protect staff
    -- even if another addon removes godmode, including projectile owners.
    if admin_test_source(source) or (source~=inflictor and admin_test_source(inflictor))
        or duty and (duty.IsNonCombatant(attacker) or duty.IsNonCombatant(target))
        or monsters.IsRestrictedOwner and monsters.IsRestrictedOwner(attacker) then
        return deny_hit(damage)
    end
    local round=HVM.Round
    local environmental=round and round.IsGraceEnvironmentTarget and round.IsGraceEnvironmentTarget(target)
        and victim==target and environmental_hit(target,attacker,source,inflictor,damage) or false
    if round and round.BlockDamage and round.BlockDamage(target,attacker,environmental) then
        return deny_hit(damage)
    end
    if not target then return end
    -- A selected NPC proxy is not a playable combatant before possession.
    -- Do not grant the unfinished proxy or its attacker a stock kill/frag;
    -- incoming damage to the real body is not made immune.
    if (victim==target and target.HVM_PendingSelection)
        or (attacker and attacker.HVM_PendingSelection)
        or monsters.IsFriendlyFire(attacker, target) then
        return deny_hit(damage)
    end
    if environmental and round.NoteGraceEnvironmentalHit then round.NoteGraceEnvironmentalHit(target,damage) end
    -- Only admitted damage to the real, linked managed body may spend its armor.
    -- No armor is added to ordinary players or during the hidden proxy lifecycle.
    if victim~=target and monsters.AbsorbManagedArmor and monsters.AbsorbManagedArmor(target,victim,damage) then
        damage:SetDamageForce(Vector(0,0,0))
        return true
    end
    if round and round.Downed and victim==target then
        local before=target:Health()
        if round.Downed.HandleDamage(target,attacker,damage) then
            if round.RecordDamage then round.RecordDamage(attacker,target,math.max(0,before-target:Health())) end
            damage:SetDamageForce(Vector(0,0,0))
            return true
        end
    end
    -- Only after all round/admin/friendly and armor gates admitted this hit.
    capture_huggy_slow(victim,target,attacker,damage)
    if round and round.CaptureDamage and not (victim==target and target.HVM_RoundBodyDeathTransfer) then
        round.CaptureDamage(victim,target,attacker,damage)
    end
end)

function monsters.ProtectTargetActions(body)
    -- These installed NPC actions can strip/freeze/kill without DamageInfo.
    -- Guard their entry before any side effects; never patch addon class tables.
    for _, name in ipairs({"Grab", "JumpscareEntity"}) do
        local original = body[name]
        if isfunction(original) then
            body[name] = function(self, target, ...)
                if self.HVM_AdminTestBody or target and target.HVM_PendingSelection then return end
                local owner,victim=combatant(self),combatant(target)
                local session=owner and owner.HVM_BodySession
                if session and session.AutonomousBot and monsters.DrG and (not monsters.DrG.AutonomousCanAct(owner,session) or not monsters.DrG.AutonomousTarget(target)) then return end
                local duty=HVM.AdminDuty
                if duty and (duty.IsNonCombatant(owner) or duty.IsNonCombatant(victim)) then return end
                if monsters.IsRestrictedOwner and monsters.IsRestrictedOwner(owner) then return end
                if monsters.IsFriendlyFire(self, target) then return end
                -- Grab/Jumpscare may remove props directly without DamageInfo.
                -- Frozen constructions must instead be damaged by real hits.
                if HVM.Building and HVM.Building.IsProtectedProp(target) then return end
                local round=HVM.Round
                if round and round.DirectAction and round.DirectAction(owner,victim) then return end
                return original(self, target, ...)
            end
        end
    end
end
