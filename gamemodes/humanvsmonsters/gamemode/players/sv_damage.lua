local monsters = HVM.Monsters

local function combatant(ent)
    if not IsValid(ent) then return end
    local ply = monsters.ResolvePlayer(ent)
    if ply then return ply end
    local owner = ent.HVM_BodyOwner
    local session = IsValid(owner) and owner.HVM_BodySession
    if session and session.body == ent then return owner end -- body still spawning
end

local function damage_owner(ent)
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
    if not target then return end
    local attacker = damage_owner(damage:GetAttacker()) or damage_owner(damage:GetInflictor())
    if monsters.IsFriendlyFire(attacker, target) then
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
                if monsters.IsFriendlyFire(self, target) then return end
                return original(self, target, ...)
            end
        end
    end
end
