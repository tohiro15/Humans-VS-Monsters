local monsters = HVM.Monsters
local vj = {}
monsters.VJ = vj

local function sync_health(ply, body)
    ply:SetNW2Int("HVM.BodyHealth", body:Health())
    ply:SetNW2Int("HVM.BodyMaxHealth", body:GetMaxHealth())
end

function vj.Release(ply, session)
    local controller = session.controller
    if session.started and (ply.VJ_Controller == controller or not IsValid(ply.VJ_Controller)) then
        -- VJ normally calls KillSilent and Spawn here. The HVM lifecycle owns
        -- both transitions. Never restore the controller's previous inventory.
        ply.VJ_Controller, ply.VJ_Controlling = NULL, false
        ply.VJ_TheControllerEntity, ply.VJ_IsControllingNPC = NULL, false
        ply:UnSpectate()
        ply:DrawShadow(true)
        ply:SetNoDraw(false)
        ply:DrawViewModel(true)
        ply:DrawWorldModel(true)
        ply:SetNoTarget(false)
        ply:SetMoveType(MOVETYPE_WALK)
        ply:SetNotSolid(false)
        -- Spectate may disable damage. The next hit carries the actual killer.
        if ply:Alive() then ply:SetSaveValue("m_takedamage", 2) end
        ply:SetNW2Int("HVM.BodyHealth", 0)
        ply:SetNW2Int("HVM.BodyMaxHealth", 0)
    end
    if IsValid(controller) and not controller:IsMarkedForDeletion() then
        -- VJ owns the camera and bullseye via DeleteOnRemove.
        controller:Remove()
    end
end

function vj.Spawn(ply, class, session)
    local body = session.body
    if not body.IsVJBaseSNPC or not body.BeginDeath or not body.Controller_Initialize then
        return false, "Несовместимый NPC VJ Base."
    end
    -- VJ determines its actual hull during Initialize.
    body:SetPos(ply:GetPos())
    body:Spawn()
    if not IsValid(body) or body:IsMarkedForDeletion() then return false, "VJ NPC удалён при создании." end
    body:Activate()
    local pos = monsters.FindSpawn(body, ply, body:GetCollisionBounds())
    if not pos then return false, "Недостаточно места для VJ NPC." end
    body:SetPos(pos)
    -- BeginDeath would award a separate NPC frag and issue OnNPCKilled.
    body.BeginDeath = function(self, damage)
        self.Dead = true
        monsters.BodyDied(ply, session, damage)
    end
    local controller = ents.Create("obj_vj_controller")
    if not IsValid(controller) then return false, "Контроллер VJ Base недоступен." end
    session.controller = controller
    -- Both Think and OnRemove can request a stop. Neither may respawn the
    -- owner, including after an interrupted StartControlling.
    controller.StopControlling = function() monsters.BodyDied(ply, session) end
    if not controller.SetPlayer or not controller.SetControlledNPC or not controller.StartControlling
        or not controller.Think or controller.VJC_Bullseye_RefreshPos == nil then
        return false, "Несовместимая версия контроллера VJ Base."
    end
    controller:SetPlayer(ply)
    controller:SetControlledNPC(body)
    controller:Spawn()
    controller.VJC_Player_CanExit = false
    controller.VJC_Player_CanRespawn = false
    controller.VJC_Player_DrawHUD = false
    -- The base net receiver otherwise accepts a client-provided world point.
    controller.VJC_Bullseye_RefreshPos = false
    local think = controller.Think
    controller.Think = function(self)
        if not IsValid(ply) or ply.HVM_BodySession ~= session or session.dying
            or monsters.IsRestrictedOwner and monsters.IsRestrictedOwner(ply) then return end
        local target = self:GetBullseye()
        if IsValid(body) and IsValid(target) then
            sync_health(ply, body)
            local start = body:EyePos()
            local tr = util.TraceLine({ start = start, endpos = start + ply:GetAimVector() * 32768,
                mask = MASK_SHOT, filter = { ply, body, target, self, self:GetCamera() } })
            target:SetPos(tr.HitPos)
        end
        return think(self)
    end
    session.started = true
    controller:StartControlling()
    sync_health(ply, body)
    return ply.VJ_Controlling and ply.VJ_Controller == controller and body.VJ_Controller == controller
        and controller:GetNPC() == body and controller:GetPlayer() == ply
        and IsValid(controller:GetCamera()) and IsValid(controller:GetBullseye()),
        "Не удалось передать управление VJ NPC."
end

hook.Add("EntityTakeDamage", "HVM.Monsters.VJDamage", function(victim, damage)
    local attacker = damage:GetAttacker()
    if monsters.IsFriendlyFire(attacker, victim) then return true end
    if not IsValid(attacker) or not attacker.IsVJBaseSNPC then return end
    local ply = attacker.HVM_BodyOwner
    if not IsValid(ply) then return end
    local session = ply.HVM_BodySession
    if not session or session.body ~= attacker or not session.linked or session.dying
        or monsters.IsRestrictedOwner and monsters.IsRestrictedOwner(ply) then return true end
    damage:SetAttacker(ply)
end)
