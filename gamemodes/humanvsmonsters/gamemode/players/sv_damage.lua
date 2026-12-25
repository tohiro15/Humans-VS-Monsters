local monsters = HVM.Monsters

local function combatant(ent)
    if not IsValid(ent) then return end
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

hook.Add("EntityTakeDamage", "HVM.Combat.MonsterFriendlyFire", function(victim, damage)
    local target = combatant(victim)
    local attacker = monsters.ResolveDamageOwner(damage:GetAttacker()) or monsters.ResolveDamageOwner(damage:GetInflictor())
    local duty=HVM.AdminDuty
    -- Duty cannot damage gameplay players, NPCs or props; protect staff
    -- even if another addon removes godmode, including projectile owners.
    if duty and (duty.IsNonCombatant(attacker) or duty.IsNonCombatant(target)) then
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
end)

function monsters.ProtectTargetActions(body)
    -- These installed NPC actions can strip/freeze/kill without DamageInfo.
    -- Guard their entry before any side effects; never patch addon class tables.
    for _, name in ipairs({"Grab", "JumpscareEntity"}) do
        local original = body[name]
        if isfunction(original) then
            body[name] = function(self, target, ...)
                if target and target.HVM_PendingSelection then return end
                local duty=HVM.AdminDuty
                if duty and (duty.IsNonCombatant(combatant(self)) or duty.IsNonCombatant(combatant(target))) then return end
                if monsters.IsFriendlyFire(self, target) then return end
                -- Grab/Jumpscare may remove props directly without DamageInfo.
                -- Frozen constructions must instead be damaged by real hits.
                if HVM.Building and HVM.Building.IsProtectedProp(target) then return end
                return original(self, target, ...)
            end
        end
    end
end
