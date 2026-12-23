local monsters = HVM.Monsters
local providers = { drgbase = monsters.DrG, vjbase = monsters.VJ }

function monsters.HasRoom(body, ply, pos, mins, maxs)
    local tr = util.TraceHull({
        start = pos, endpos = pos, filter = { ply, body }, mask = MASK_NPCSOLID,
        mins = mins, maxs = maxs
    })
    return not tr.Hit and not tr.StartSolid and not tr.AllSolid
end

function monsters.FindSpawn(body, ply, mins, maxs)
    local origin = ply:GetPos() + Vector(0, 0, 32)
    local function try_point(point)
        local floor = util.TraceLine({
            start = point, endpos = point - Vector(0, 0, 192),
            filter = { ply, body }, mask = MASK_NPCSOLID
        })
        if not floor.Hit or floor.StartSolid or floor.HitNormal.z < 0.7 then return end
        local pos = floor.HitPos + Vector(0, 0, 2)
        if util.IsInWorld(pos) and monsters.HasRoom(body, ply, pos, mins, maxs) then return pos end
    end
    local pos = try_point(origin)
    if pos then return pos end
    for _, distance in ipairs({ 128, 256, 512 }) do
        for yaw = 0, 315, 45 do
            local point = origin + Angle(0, yaw, 0):Forward() * distance
            local path = util.TraceLine({
                start = origin, endpos = point, filter = { ply, body }, mask = MASK_SOLID_BRUSHONLY
            })
            if not path.Hit then
                pos = try_point(point)
                if pos then return pos end
            end
        end
    end
end

function monsters.Cleanup(ply)
    if not IsValid(ply) then return end
    local session = ply.HVM_BodySession
    if not session then return end
    ply.HVM_BodySession = nil
    ply:SetNW2Entity("HVM.Body", NULL)
    local body = session.body
    session.provider.Release(ply, session)
    if IsValid(body) and not body:IsMarkedForDeletion() then body:Remove() end
end

for _, event in ipairs({ "PlayerDeath", "PlayerSilentDeath", "PlayerDisconnected" }) do
    hook.Add(event, "HVM.Monsters.Cleanup", monsters.Cleanup)
end

function monsters.BodyDied(ply, session, damage)
    if not IsValid(ply) or ply.HVM_BodySession ~= session or session.dying then return end
    session.dying = true
    -- DamageInfo is shared by the engine. Finish the current hit before issuing
    -- a new one, and detach first so the controller no longer shields the player.
    local attacker = damage and damage:GetAttacker()
    attacker = monsters.ResolvePlayer(attacker) or attacker
    local inflictor = damage and damage:GetInflictor()
    local damageType = damage and damage:GetDamageType() or DMG_GENERIC
    timer.Simple(0, function()
        if not IsValid(ply) or ply.HVM_BodySession ~= session then return end
        monsters.Cleanup(ply)
        if not ply:Alive() then return end
        local serial = ply.HVM_SpawnSerial
        local hit = DamageInfo()
        if not IsValid(attacker) then attacker = game.GetWorld() end
        hit:SetAttacker(attacker)
        hit:SetInflictor(IsValid(inflictor) and inflictor or attacker)
        hit:SetDamageType(damageType)
        hit:SetDamage((ply:Health() + ply:Armor() + 1) * 10)
        ply:TakeDamageInfo(hit)
        if IsValid(ply) and ply:Alive() and ply.HVM_SpawnSerial == serial then ply:Kill() end
    end)
end

function monsters.SpawnBody(ply, class)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or not class
        or HVM.Classes.ForPlayer(ply) ~= class or (class.Team and class.Team ~= ply:Team())
        or not monsters.IsAvailable(class) then
        return false, "Класс монстра недоступен."
    end
    monsters.Cleanup(ply)
    -- Player model and SWEPs belong to the Sandbox lifecycle.
    if (class.Backend or "player") == "player" then return true end
    local provider = providers[class.Backend]
    if not provider then return false, "Модуль управления не загружен." end
    if ply.VJ_Controlling then return false, "Сначала выйдите из управления VJ Base." end
    if ply.DrG_IsPossessing and ply:DrG_IsPossessing() then
        monsters.DrG.Detach(ply:DrG_Possessing(), ply)
        if ply:DrG_IsPossessing() then return false, "Не удалось освободить предыдущее тело." end
    end
    local body = ents.Create(class.EntityClass)
    if not IsValid(body) then return false, "Не удалось создать тело монстра." end
    local session = { body = body, provider = provider }
    ply.HVM_BodySession = session
    body.HVM_BodyOwner = ply
    body:CallOnRemove("HVM.Monsters.Removed", function() monsters.BodyDied(ply, session) end)
    body:SetAngles(Angle(0, ply:EyeAngles().y, 0))
    local ok, linked, reason = pcall(provider.Spawn, ply, class, session)
    if not IsValid(ply) or ply.HVM_BodySession ~= session then return false, "Смена класса прервала спавн." end
    session.linked = ok and linked
    if not session.linked or session.dying or not IsValid(body) or body:IsMarkedForDeletion() then
        if not ok then HVM.Log.Warn("Body controller " .. class.EntityClass .. ": " .. tostring(linked)) end
        monsters.Cleanup(ply)
        return false, reason or "Не удалось передать управление телом."
    end
    ply:SetNW2Entity("HVM.Body", body)
    monsters.ProtectTargetActions(body)
    if class.Adapter == "siren_head" then monsters.InstallBodyView(body) end
    return true
end
