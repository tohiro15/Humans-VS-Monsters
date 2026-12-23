local monsters = HVM.Monsters

-- Only the player carries an NW2 link. NW2 on Lua SENTs can mix values.
function monsters.GetBody(ply)
    if not IsValid(ply) then return end
    local body = ply:GetNW2Entity("HVM.Body")
    if IsValid(body) then return body end
end

function monsters.ResolvePlayer(ent)
    if not IsValid(ent) then return end
    if ent:IsPlayer() then return ent end
    local owner = ent.HVM_BodyOwner
    if monsters.GetBody(owner) == ent then return owner end
    if CLIENT then
        for _, ply in player.Iterator() do
            if monsters.GetBody(ply) == ent then return ply end
        end
    end
end

-- Team protection belongs to actual players/controlled bodies, not NPC class
-- names or addon factions. Ordinary NPCs and environmental/self damage remain.
function monsters.IsFriendlyFire(attacker, victim)
    local source, target = monsters.ResolvePlayer(attacker), monsters.ResolvePlayer(victim)
    local teamID = HVM.Constants.Team.MONSTERS
    return source ~= nil and target ~= nil and source ~= target
        and source:Team() == teamID and target:Team() == teamID
end

-- Selection checks are shared. SpawnBody repeats them and verifies the
-- actual instance and controller on the server before publishing a link.
function monsters.IsAvailable(class)
    if not class or class.Enabled == false or class.Locked then return false end
    local backend, adapter = class.Backend or "player", class.Adapter
    local name = class.EntityClass
    if backend == "player" then return not name and not adapter end
    if type(name) ~= "string" or name == "" or not scripted_ents.GetStored(name) then return false end
    if class.Model and not util.IsValidModel(class.Model) then return false end
    if backend == "drgbase" then
        if not DrGBase or not scripted_ents.IsBasedOn(name, "drgbase_nextbot") then return false end
        if scripted_ents.GetMember and scripted_ents.GetMember(name, "PossessionEnabled") == false then return false end
        -- The original NPC's destructive attacks must never use generic binds.
        if name == "npc_drg_siren_head" then return adapter == "siren_head" end
        return not adapter or adapter == "generic"
    end
    if backend == "vjbase" then
        return (not adapter or adapter == "generic") and VJ ~= nil
            and scripted_ents.GetStored("obj_vj_controller") ~= nil
            and scripted_ents.GetStored("obj_vj_bullseye") ~= nil
            and (scripted_ents.IsBasedOn(name, "npc_vj_creature_base")
                or scripted_ents.IsBasedOn(name, "npc_vj_human_base"))
    end
    return false
end
