-- Native DrGBase test NPC control for authorized administrative duty.
-- Never attach an existing HVM participant body to a member of staff.
local duty=HVM.AdminDuty

local function restore(ply)
    if not IsValid(ply) or not duty.IsAuthorizedDuty(ply) then return end
    local cloak=type(ply.sam_get_nwvar)=="function" and ply:sam_get_nwvar("cloaked",false)==true
    local restricted=duty.IsRestricted(ply)
    ply:SetNoDraw(cloak);ply:DrawShadow(not cloak);ply:SetNoTarget(true)
    ply:SetNotSolid(not restricted)
    ply:SetCollisionGroup(restricted and COLLISION_GROUP_PLAYER or COLLISION_GROUP_IN_VEHICLE)
    ply:GodEnable()
end

local function service_body_safe(body)
    if not IsValid(body) or not body.HVM_AdminTestBody then return end
    -- A test NPC must not block players' passages or resume autonomous AI
    -- once the administrator leaves. Only the test instance is modified.
    if COLLISION_GROUP_DEBRIS and isfunction(body.SetCollisionGroup) then body:SetCollisionGroup(COLLISION_GROUP_DEBRIS) end
    if not body.HVM_AdminCollisionReady and isfunction(body.SetCustomCollisionCheck) then
        body.HVM_AdminCollisionReady=true
        body:SetCustomCollisionCheck(true)
        if isfunction(body.CollisionRulesChanged) then body:CollisionRulesChanged() end
    end
    if isfunction(body.SetAIDisabled) then body:SetAIDisabled(true) end
end
hook.Add("ShouldCollide","HVM.AdminDuty.DrGTestCollision",function(a,b)
    if not IsValid(a) or not IsValid(b) then return end
    local body,other=a.HVM_AdminTestBody and a or b.HVM_AdminTestBody and b,
        a.HVM_AdminTestBody and b or a
    if not body then return end
    if other:IsPlayer() or other.HVM_BodyOwner or other.HVM_AdminTestBody
        or other:GetClass():sub(1,5)=="prop_" then return false end
end)
local function guard_binds(body)
    if body.HVM_AdminGuardedBinds or not istable(body.PossessionBinds) then return end
    local guarded={}
    for key,binds in pairs(body.PossessionBinds) do
        guarded[key]={}
        for i,bind in ipairs(binds) do
            local copy={}
            for field,value in pairs(bind) do
                if isfunction(value) and type(field)=="string" and (field:sub(1,5)=="onkey" or field:sub(1,8)=="onbutton") then
                    local original=value
                    copy[field]=function(self,owner,...)
                        if duty.ManualAbilitiesAllowed() and duty.CanUsePossessor(owner) then
                            return original(self,owner,...)
                        end
                    end
                else copy[field]=value end
            end
            guarded[key][i]=copy
        end
    end
    body.HVM_AdminGuardedBinds=true;body.PossessionBinds=guarded
end
local function update_binds(body)
    if not body.HVM_AdminTestBody then return end
    local allow=duty.ManualAbilitiesAllowed()
    local restricted=not allow
    if body.HVM_AdminBindsRestricted==restricted then return end
    if restricted then
        body.HVM_AdminSavedBinds=body.PossessionBinds
        body.HVM_AdminSavedMovement=body.PossessionMovement
        body.PossessionBinds={}
        if POSSESSION_MOVE_ANALOG then body.PossessionMovement=POSSESSION_MOVE_ANALOG end
    else
        if body.HVM_AdminSavedBinds~=nil then body.PossessionBinds=body.HVM_AdminSavedBinds end
        if body.HVM_AdminSavedMovement~=nil then body.PossessionMovement=body.HVM_AdminSavedMovement end
        body.HVM_AdminSavedBinds=nil;body.HVM_AdminSavedMovement=nil
    end
    body.HVM_AdminBindsRestricted=restricted
end
function duty.StopManualPossession(ply)
    if not IsValid(ply) then return end
    local body=duty.GetManualBody(ply)
    if IsValid(body) then
        -- Native Dispossess normally restores flags/position. Force only our
        -- authorized test instance to release during duty exit/revocation.
        local restricted=duty.IsRestricted(ply)
        local pos=restricted and ply:GetPos() or nil
        local eyes=restricted and ply:EyeAngles() or nil
        body.HVM_AdminForceExit=true
        local ok=pcall(body.Dispossess,body)
        if IsValid(body) then body.HVM_AdminForceExit=nil;service_body_safe(body) end
        if IsValid(body) and body:GetPossessor()==ply then
            body:SetNW2Entity("DrGBasePossessor",NULL)
            ply:SetNW2Entity("DrGBasePossessing",NULL)
            body._DrGBaseMoveDir=Vector(0,0,0)
        end
        if restricted then
            if duty.IsJailed(ply) and isvector(ply.sam_jail_pos) then pos=ply.sam_jail_pos end
            if pos then ply:SetPos(pos) end
            if eyes then ply:SetEyeAngles(eyes) end
        end
        if not ok then HVM.Log.Warn("[Admin] Native DrG release failed; cleared service link.") end
    elseif not ply.HVM_AdminManualBody then return end
    ply.HVM_AdminManualBody=nil
    if isfunction(ply.AllowFlashlight) then ply:AllowFlashlight(true) end
    ply:StripWeapon("drgbase_possession")
    restore(ply)
end

function duty.RecheckManualPossession(ply)
    local body=duty.GetManualBody(ply)
    if IsValid(body) and (not duty.CanUsePossessor(ply) or not body.HVM_AdminTestBody) then
        duty.StopManualPossession(ply)
    elseif ply.HVM_AdminManualBody and not IsValid(body) then
        duty.StopManualPossession(ply)
    elseif IsValid(body) then update_binds(body) end
end

function duty.InstallPossessionGate(body)
    if not IsValid(body) or not body.IsDrGNextbot or body.HVM_BodyOwner
        or body.HVM_AdminPossessionGate or not isfunction(body.CanPossess) then return end
    body.HVM_AdminPossessionGate=true
    local canPossess,canDispossess=body.CanPossess,body.CanDispossess
    local onPossessed,onDispossessed=body.OnPossessed,body.OnDispossessed
    local onContact,onLand=body.OnContact,body.OnLandOnGround
    local handle,onPossession=body._HandlePossession,body.OnPossession
    if isfunction(handle) then
        body._HandlePossession=function(self,...)
            if self.HVM_AdminTestBody then
                local owner=self:GetPossessor()
                if not duty.CanUsePossessor(owner) then
                    if IsValid(owner) then duty.StopManualPossession(owner) end
                    return
                end
                -- Native DrG uses both Source keys and raw button events.
                -- Clearing only StartCommand attack flags is insufficient.
                update_binds(self)
            end
            return handle(self,...)
        end
    end
    if isfunction(onPossession) then
        body.OnPossession=function(self,...)
            if self.HVM_AdminTestBody and not duty.ManualAbilitiesAllowed() then return end
            return onPossession(self,...)
        end
    end
    if isfunction(onLand) then
        body.OnLandOnGround=function(self,...)
            -- Huggy's native callback includes a delayed area ScreenShake.
            if self.HVM_AdminTestBody then return end
            return onLand(self,...)
        end
    end
    for _,name in ipairs({"ClimbLadderUp","ClimbLadderDown","ClimbLedge"}) do
        local original=body[name]
        if isfunction(original) then
            body[name]=function(self,...)
                if self.HVM_AdminTestBody and not duty.ManualAbilitiesAllowed() then return end
                return original(self,...)
            end
        end
    end
    body.CanPossess=function(self,ply)
        -- If the managed provider supplies an owner after creation, leave
        -- its stricter session gate alone.
        if self.HVM_BodyOwner then return canPossess(self,ply) end
        return duty.CanUsePossessor(ply) and canPossess(self,ply)
    end
    body.CanDispossess=function(self,ply)
        return self.HVM_AdminForceExit==true or not canDispossess or canDispossess(self,ply)
    end
    body.OnPossessed=function(self,ply)
        if not self.HVM_BodyOwner and duty.CanUsePossessor(ply) then
            self.HVM_AdminTestBody=true
            ply.HVM_AdminManualBody=self
            service_body_safe(self);guard_binds(self);update_binds(self)
            if (self:GetClass()=="npc_drg_huggy_wuggy" or self:GetClass()=="npc_drg_hvm_huggy_wuggy") and HVM.Monsters.DrG and HVM.Monsters.DrG.FixHuggyMelee then
                HVM.Monsters.DrG.FixHuggyMelee(self)
            end
            if HVM.Monsters.ProtectTargetActions and not self.HVM_AdminTestProtected then
                self.HVM_AdminTestProtected=true;HVM.Monsters.ProtectTargetActions(self)
            end
        end
        if onPossessed then return onPossessed(self,ply) end
    end
    body.OnDispossessed=function(self,ply)
        local result
        if onDispossessed then result=onDispossessed(self,ply) end
        if self.HVM_AdminTestBody then service_body_safe(self) end
        if IsValid(ply) and ply.HVM_AdminManualBody==self then
            ply.HVM_AdminManualBody=nil
            restore(ply)
        end
        return result
    end
    if isfunction(onContact) then
        body.OnContact=function(self,...)
            -- Test NPCs may not propel props/players through direct contact.
            if self.HVM_AdminTestBody then return end
            return onContact(self,...)
        end
    end
end
hook.Add("OnEntityCreated","HVM.AdminDuty.DrGPossessionGate",function(body)
    timer.Simple(0,function() duty.InstallPossessionGate(body) end)
end)
for _,event in ipairs({"PlayerSpawnedNPC","PlayerSpawnedSENT"}) do
    hook.Add(event,"HVM.AdminDuty.DrGPossessionGate",function(_,body) duty.InstallPossessionGate(body) end)
end
local function existing()
    if not ents or not ents.GetAll then return end
    for _,body in ipairs(ents.GetAll()) do duty.InstallPossessionGate(body) end
end
hook.Add("InitPostEntity","HVM.AdminDuty.DrGPossessionGate",existing)
hook.Add("OnReloaded","HVM.AdminDuty.DrGPossessionGate",existing)
