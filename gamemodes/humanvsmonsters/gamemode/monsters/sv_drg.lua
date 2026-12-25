local monsters = HVM.Monsters
local drg = {}
monsters.DrG = drg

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
function drg.FixHuggyDoors(body)
    if not isfunction(body.DestroyedDoor) then return end
    body.DestroyedDoor=function(self)
        if not IsValid(self) then return end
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

function drg.Spawn(ply, class, session)
    local body = session.body
    local siren = class.Adapter == "siren_head"
    if not ply.DrG_IsPossessing or not body.IsDrGNextbot or not body.Possess or not body.Dispossess
        or not body.IsPossessor or not body.SetAIDisabled or body.PossessionEnabled == false then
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
    elseif class.EntityClass=="npc_drg_huggy_wuggy" then drg.FixHuggyDoors(body) end
    local canPossess, onDamage = body.CanPossess, body.OnDealtDamage
    body.CanPossess = function(self, candidate)
        return candidate == ply and ply.HVM_BodySession == session and not session.dying
            and (not canPossess or canPossess(self, candidate))
    end
    body.CanDispossess = function() return session.releasing == true end
    body.OnDealtDamage = function(self, victim, damage)
        if session.dying or monsters.ResolvePlayer(self) ~= ply then return true end
        if monsters.IsFriendlyFire(self, victim) then return true end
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
    body:SetPos(pos)
    body:Spawn()
    if not IsValid(body) or body:IsMarkedForDeletion() then return false, "NextBot удалён при создании." end
    body:Activate()
    body:SetAIDisabled(true)
    return body:Possess(ply) == "ok" and body:IsPossessor(ply), "Не удалось передать управление NextBot."
end
