local monsters = HVM.Monsters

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
hook.Add("EntityTakeDamage", "HVM.Combat.MonsterFriendlyFire", function(victim, damage)
    local target = combatant(victim)
    local attacker = monsters.ResolveDamageOwner(damage:GetAttacker()) or monsters.ResolveDamageOwner(damage:GetInflictor())
    local duty=HVM.AdminDuty
    -- Duty cannot damage gameplay players, NPCs or props; protect staff
    -- even if another addon removes godmode, including projectile owners.
    if admin_test_source(damage:GetAttacker()) or admin_test_source(damage:GetInflictor())
        or duty and (duty.IsNonCombatant(attacker) or duty.IsNonCombatant(target)) then
        damage:SetDamage(0);damage:SetDamageForce(Vector(0,0,0))
        return true
    end
    local round=HVM.Round
    if round and round.BlockDamage and round.BlockDamage(target,attacker) then
        damage:SetDamage(0);damage:SetDamageForce(Vector(0,0,0))
        return true
    end
    if not target then return end
    -- A selected NPC proxy is not a playable combatant before possession.
    -- Do not grant the unfinished proxy or its attacker a stock kill/frag;
    -- incoming damage to the real body is not made immune.
    if (victim==target and target.HVM_PendingSelection)
        or (attacker and attacker.HVM_PendingSelection)
        or monsters.IsFriendlyFire(attacker, target) then
        damage:SetDamage(0)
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
                local duty=HVM.AdminDuty
                if duty and (duty.IsNonCombatant(combatant(self)) or duty.IsNonCombatant(combatant(target))) then return end
                if monsters.IsFriendlyFire(self, target) then return end
                -- Grab/Jumpscare may remove props directly without DamageInfo.
                -- Frozen constructions must instead be damaged by real hits.
                if HVM.Building and HVM.Building.IsProtectedProp(target) then return end
                local round=HVM.Round
                if round and round.DirectAction and round.DirectAction(combatant(self),combatant(target)) then return end
                return original(self, target, ...)
            end
        end
    end
end
