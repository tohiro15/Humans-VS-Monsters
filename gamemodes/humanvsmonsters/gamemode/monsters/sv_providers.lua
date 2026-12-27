local monsters = HVM.Monsters
-- Retain registrations across Lua AutoRefresh. Reconcile sessions created
-- before the persistent registry was introduced; dying bodies may already be
-- invalid but still require their explicit OnNPCKilled notice to be suppressed.
local managedBodies=monsters.ManagedBodies or setmetatable({},{__mode="k"})
monsters.ManagedBodies=managedBodies
if player and player.GetAll then
    for _,ply in ipairs(player.GetAll()) do
        local session=IsValid(ply) and ply.HVM_BodySession
        local body=session and session.body
        if body and (IsValid(body) and body.HVM_BodyOwner==ply or session.dying) then
            managedBodies[body]={ply=ply,session=session}
        end
    end
end
local function provider_for(backend)
    if backend=="drgbase" then return monsters.DrG end
    if backend=="vjbase" then return monsters.VJ end
end

function monsters.IsRestrictedOwner(ply)
    local duty=HVM.AdminDuty
    return IsValid(ply) and duty and duty.IsRestricted and duty.IsRestricted(ply) or false
end

local function collision_mask(body,ply)
    return body==ply and MASK_PLAYERSOLID or MASK_NPCSOLID
end

function monsters.HasRoom(body, ply, pos, mins, maxs)
    local tr = util.TraceHull({
        start = pos, endpos = pos, filter = { ply, body }, mask = collision_mask(body,ply),
        mins = mins, maxs = maxs
    })
    return not tr.Hit and not tr.StartSolid and not tr.AllSolid
end

function monsters.FindSpawn(body, ply, mins, maxs, destination, targetBody)
    local origin = (destination or ply:GetPos()) + Vector(0, 0, 32)
    local floorFilter={ply,body}
    -- Do not mistake the destination monster's head/shoulder for terrain.
    -- The hull test below still collides with that monster.
    if IsValid(targetBody) then floorFilter[#floorFilter+1]=targetBody end
    local function try_point(point)
        local floor = util.TraceLine({
            start = point, endpos = point - Vector(0, 0, 192),
            filter = floorFilter, mask = collision_mask(body,ply)
        })
        if not floor.Hit or floor.StartSolid or floor.HitNormal.z < 0.7 then return end
        local pos = floor.HitPos + Vector(0, 0, 2)
        if util.IsInWorld(pos) and monsters.HasRoom(body, ply, pos, mins, maxs) then return pos end
    end
    if not IsValid(targetBody) then
        local pos=try_point(origin)
        if pos then return pos end
    end
    for _, distance in ipairs({ 128, 256, 512 }) do
        for yaw = 0, 315, 45 do
            local point = origin + Angle(0, yaw, 0):Forward() * distance
            local path = util.TraceLine({
                start = origin, endpos = point, filter = { ply, body }, mask = MASK_SOLID_BRUSHONLY
            })
            if not path.Hit then
                local pos = try_point(point)
                if pos then return pos end
            end
        end
    end
end

-- Administrative armor belongs to the current linked physical body only.
-- It is neither the invisible player's armor nor persistent player progress.
local function armor_session(ply,body)
    local session=IsValid(ply) and ply.HVM_BodySession
    if not session or not session.linked or session.dying then return end
    local actual=session.body
    if not IsValid(actual) or actual:IsMarkedForDeletion() or actual.HVM_BodyOwner~=ply
        or (body~=nil and body~=actual) then return end
    return session
end
local function publish_armor(ply,amount)
    ply:SetNW2Int("HVM.BodyArmor",math.ceil(amount))
end
function monsters.GetManagedArmor(ply,body)
    local session=armor_session(ply,body)
    return session and session.Armor or 0
end
function monsters.SetManagedArmor(ply,amount)
    local session=armor_session(ply)
    if not session or type(amount)~="number" or amount~=amount or math.abs(amount)==math.huge then return false end
    session.Armor=math.floor(math.max(0,math.min(65535,amount)))
    publish_armor(ply,session.Armor)
    return true,session.Armor
end
function monsters.AbsorbManagedArmor(ply,body,damage)
    local session=armor_session(ply,body)
    if not session or (session.Armor or 0)<=0 then return false end
    local incoming=damage:GetDamage()
    if incoming~=incoming or incoming<=0 or incoming==math.huge then return false end
    local absorbed=math.min(session.Armor,incoming)
    session.Armor=session.Armor-absorbed
    publish_armor(ply,session.Armor)
    damage:SetDamage(incoming-absorbed)
    return incoming==absorbed
end

function monsters.Cleanup(ply)
    if not IsValid(ply) then return end
    local session = ply.HVM_BodySession
    if not session then return end
    ply.HVM_BodySession = nil
    publish_armor(ply,0)
    ply:SetNW2Entity("HVM.Body", NULL)
    local body = session.body
    managedBodies[body]=nil
    session.provider.Release(ply, session)
    if IsValid(body) and not body:IsMarkedForDeletion() then body:Remove() end
end

for _, event in ipairs({ "PlayerDeath", "PlayerSilentDeath", "PlayerDisconnected" }) do
    hook.Add(event, "HVM.Monsters.Cleanup", function(ply)
        local session=IsValid(ply) and ply.HVM_BodySession
        if event~="PlayerDisconnected" and session and session.AutonomousBot and ply:Alive() then return end
        return monsters.Cleanup(ply)
    end)
end

function monsters.BodyDied(ply, session, damage)
    if not IsValid(ply) or ply.HVM_BodySession ~= session then return end
    if HVM.Round and HVM.Round.NoteBodyDeath then HVM.Round.NoteBodyDeath(ply,session,damage) end
    -- Snapshot the engine's shared DamageInfo before deletion. If CallOnRemove
    -- fired first, a subsequent explicit death notice can still fill the record
    -- before the sole deferred player death; first real damage wins.
    if damage and not session.deathCredit then
        local attacker=damage:GetAttacker()
        attacker=HVM.KillCredit and HVM.KillCredit.Resolve(attacker) or monsters.ResolvePlayer(attacker) or attacker
        session.deathCredit={attacker=attacker,inflictor=damage:GetInflictor(),damageType=damage:GetDamageType()}
    end
    if HVM.Round and HVM.Round.NoteBodyFatal then HVM.Round.NoteBodyFatal(ply,session) end
    if session.dying then return end
    session.dying=true
    session.Armor=0
    publish_armor(ply,0)
    timer.Simple(0, function()
        if not IsValid(ply) or ply.HVM_BodySession ~= session then return end
        local credit=session.deathCredit or {}
        local attacker,inflictor=credit.attacker,credit.inflictor
        monsters.Cleanup(ply)
        if not ply:Alive() then return end
        local serial = ply.HVM_SpawnSerial
        local hit = DamageInfo()
        if not IsValid(attacker) then attacker = game.GetWorld() end
        hit:SetAttacker(attacker)
        hit:SetInflictor(IsValid(inflictor) and inflictor or attacker)
        hit:SetDamageType(credit.damageType or DMG_GENERIC)
        hit:SetDamage((ply:Health() + ply:Armor() + 1) * 10)
        -- This is a carrier for the actual NPC death/killfeed, NOT real
        -- damage dealt to a second body. The metrics layer ignores it.
        ply.HVM_RoundBodyDeathTransfer=true
        local ok,err=pcall(ply.TakeDamageInfo,ply,hit)
        if not ok then HVM.Log.Warn("Body death transfer: "..tostring(err)) end
        if IsValid(ply) and ply:Alive() and ply.HVM_SpawnSerial == serial then
            local fallbackOK,fallbackErr
            if HVM.KillCredit then fallbackOK,fallbackErr=pcall(HVM.KillCredit.ForceSilent,ply,attacker,IsValid(inflictor) and inflictor or attacker)
            else fallbackOK,fallbackErr=pcall(ply.Kill,ply) end
            if not fallbackOK then HVM.Log.Warn("Body death fallback: "..tostring(fallbackErr)) end
        end
        if IsValid(ply) then
            if HVM.Round and HVM.Round.CompleteBodyTransfer then
                local completeOK,completeErr=pcall(HVM.Round.CompleteBodyTransfer,ply,session)
                if not completeOK then HVM.Log.Warn("[Round] Body transfer completion: "..tostring(completeErr)) end
            end
            ply.HVM_RoundBodyDeathTransfer=nil
        end
    end)
end

function monsters.BodyDeathNotice(ply,session,attacker,inflictor)
    local damage=DamageInfo()
    attacker=IsValid(attacker) and attacker or game.GetWorld()
    damage:SetAttacker(attacker)
    damage:SetInflictor(IsValid(inflictor) and inflictor or attacker)
    damage:SetDamageType(DMG_GENERIC)
    monsters.BodyDied(ply,session,damage)
end

-- Third-party NPCs may issue an explicit OnNPCKilled after removing a managed
-- victim. The entity can already be invalid; use the session registration,
-- not IsValid(npc). Ordinary NPCs still reach the stock path unchanged.
hook.Add("OnNPCKilled","HVM.Monsters.ManagedNPCDeath",function(npc,attacker,inflictor)
    local entry=managedBodies[npc]
    if not entry or not IsValid(entry.ply) or entry.ply.HVM_BodySession~=entry.session then return end
    monsters.BodyDeathNotice(entry.ply,entry.session,attacker,inflictor)
    return true
end)

function monsters.SpawnBody(ply, class)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or not class or monsters.IsRestrictedOwner(ply)
        or HVM.Classes.ForPlayer(ply) ~= class or (class.Team and class.Team ~= ply:Team())
        or not monsters.IsAvailable(class) then
        return false, "Класс монстра недоступен."
    end
    monsters.Cleanup(ply)
    -- Player model and SWEPs belong to the Sandbox lifecycle.
    if (class.Backend or "player") == "player" then return true end
    local provider = provider_for(class.Backend)
    if not provider then return false, "Модуль управления не загружен." end
    if ply.VJ_Controlling then return false, "Сначала выйдите из управления VJ Base." end
    if ply.DrG_IsPossessing and ply:DrG_IsPossessing() then
        monsters.DrG.Detach(ply:DrG_Possessing(), ply)
        if ply:DrG_IsPossessing() then return false, "Не удалось освободить предыдущее тело." end
    end
    local body = ents.Create(class.EntityClass)
    if not IsValid(body) then return false, "Не удалось создать тело монстра." end
    -- Establish any provider-specific pending state before checking room,
    -- possession compatibility or anything else that can reject the body.
    if provider.PrepareBody then provider.PrepareBody(body) end
    local session = { body = body, provider = provider, Armor = 0 }
    publish_armor(ply,0)
    ply.HVM_BodySession = session
    managedBodies[body]={ply=ply,session=session}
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
