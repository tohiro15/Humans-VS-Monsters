-- HVM-specific compatibility only; no original Workshop files are bundled.
if SERVER then AddCSLuaFile() end
HVMHuggyCompat=HVMHuggyCompat or {}
local compat=HVMHuggyCompat
local CLASS="npc_drg_huggy_wuggy"
local LOCAL_CLASS="npc_drg_hvm_huggy_wuggy"
local function is_huggy(class) return class==CLASS or class==LOCAL_CLASS end
local function intro_path(class) return class==LOCAL_CLASS and "hvm/huggy/intro_mono.wav" or "slender/huggy/intro.mp3" end
local MESSAGE="HVM.Huggy.Echo.V2"
local function model_path(value)
    if type(value)~="string" or #value>128 then return end
    local path=value:lower()
    if path:find("..",1,true) or not path:match("^models/[a-z0-9_/%-%.]+%.mdl$") then return end
    return path
end
local function hvm() return HVM and HVM.Round and HVM.Constants and HVM.Monsters and engine.ActiveGamemode()=="humanvsmonsters" end
local function valid(ply) return IsValid(ply) and ply:IsPlayer() and ply:Alive() end
local function restricted(ply)
    local duty=HVM.AdminDuty
    return duty and (duty.IsNonCombatant and duty.IsNonCombatant(ply) or duty.IsRestricted and duty.IsRestricted(ply))
end
local function phase()
    if not hvm() then return end
    local s=HVM.Round.GetState()
    if s.Phase=="active" and s.EndsAt>CurTime() then return s end
end
local function settings(class) return (class and type(class.Huggy)=="table") and class.Huggy or {} end
local function bounded(cfg,key,def,lo,hi)
    local n=tonumber(cfg[key]);if not n or n~=n or n==math.huge or n==-math.huge then n=def end
    return math.Clamp(n,lo,hi)
end
-- Hide registry entries only inside HVM; never unregister third-party entities or copy assets.
local function menu()
    if not hvm() then return end
    local selected=HVM.Classes and HVM.Classes.Get and HVM.Classes.Get("huggy_wuggy")
    local wanted=selected and is_huggy(selected.EntityClass) and selected.EntityClass or CLASS
    for _,registry in ipairs({"NPC","DrGBaseNextbots"}) do
        local npcs=list.GetForEdit(registry)
        if type(npcs)=="table" then
            local found=false
            for k,data in pairs(npcs) do
                local class=type(data)=="table" and data.Class or k
                if class=="npc_drg_huggy_cwoody" or class=="npc_drg_huggy_elmo" or class=="npc_drg_huggy_squid" then npcs[k]=nil
                elseif is_huggy(class) and type(data)=="table" then
                    if class~=wanted then npcs[k]=nil else
                        local copy=table.Copy(data);copy.Category="HVM";npcs[k]=copy;found=true
                    end
                end
            end
            -- Local candidate deliberately declares Spawnable=false so the default
            -- old resource never duplicates its menu entry. Only selected one is shown.
            if not found and scripted_ents and scripted_ents.GetStored and scripted_ents.GetStored(wanted) then
                npcs[wanted]={Name="Хагги Ваги",Class=wanted,Category="HVM"}
            end
        end
    end
end
hook.Add("InitPostEntity","HVM.Huggy.CompatMenu",menu)
hook.Add("HVM.CoreInitialized","HVM.Huggy.CompatMenu",menu)
if CLIENT then hook.Add("PopulateNPCs","HVM.Huggy.CompatMenu",menu) end

if SERVER then
    util.AddNetworkString(MESSAGE)
    local bodies=compat.Bodies or setmetatable({},{__mode="k"});compat.Bodies=bodies
    local cooldowns=compat.Cooldowns or setmetatable({},{__mode="k"});compat.Cooldowns=cooldowns
    local introductions=compat.Introductions or setmetatable({},{__mode="k"});compat.Introductions=introductions
    -- Caller takes one round snapshot. Bots share hunt audio, but never receive private echo data.
    local function active_body(ply,body,session)
        return session and valid(ply) and not restricted(ply)
            and IsValid(body) and not body:IsMarkedForDeletion() and is_huggy(body:GetClass())
            and ply:Team()==HVM.Constants.Team.MONSTERS and ply.HVM_BodySession==session and session.linked and not session.dying and not session.releasing
            and HVM.Monsters.GetBody(ply)==body and HVM.Round.CanCombat(ply)
    end
    local function target_allowed(ply)
        if not valid(ply) or ply:Team()~=HVM.Constants.Team.HUMANS or ply:GetNoDraw() or restricted(ply) then return false end
        if ply.sam_get_nwvar and ply:sam_get_nwvar("cloaked",false)==true then return false end
        local rec=HVM.Round.GetParticipant(ply)
        return rec and rec.Ply==ply and rec.Team==HVM.Constants.Team.HUMANS and rec.Status=="alive" and HVM.Round.CanCombat(ply)
    end
    local function clear(ply)
        if IsValid(ply) and not ply:IsBot() then net.Start(MESSAGE);net.WriteBool(false);net.Send(ply) end
    end
    local function publish(ply,data,now,state)
        local rows={};local cfg=data.cfg
        if data.echoUntil and data.echoUntil>now then
            local range=bounded(cfg,"EchoRange",0,0,50000);local origin=data.body:GetPos()
            for _,other in player.Iterator() do
                if other~=ply and target_allowed(other) and (range==0 or origin:DistToSqr(other:GetPos())<=range*range) then
                    -- Only actual configured human model paths; never arbitrary
                    -- addon/player-supplied models, names or extra identity data.
                    local class=HVM.Classes and HVM.Classes.ForPlayer and HVM.Classes.ForPlayer(other)
                    local model=class and class.Team==HVM.Constants.Team.HUMANS and model_path(class.Model)
                    if not model or model~=model_path(other:GetModel()) then model="" end
                    local yaw=other:GetAngles().y%360
                    local seq=math.floor(math.Clamp(tonumber(other:GetSequence()) or 0,0,4095))
                    local cycle=math.floor(math.Clamp(tonumber(other:GetCycle()) or 0,0,1)*255+.5)
                    local skin=math.floor(math.Clamp(tonumber(other:GetSkin()) or 0,0,255))
                    rows[#rows+1]={entity=other,uid=other:UserID(),pos=other:GetPos(),yaw=yaw,model=model,seq=seq,cycle=cycle,skin=skin}
                    if #rows>=128 then break end
                end
            end
        end
        local cd=cooldowns[ply]
        net.Start(MESSAGE);net.WriteBool(true);net.WriteUInt(state.Round,31)
        net.WriteFloat(cd and cd.untilTime or 0);net.WriteFloat(data.echoUntil or 0);net.WriteUInt(#rows,8)
        for _,row in ipairs(rows) do
            net.WriteEntity(row.entity);net.WriteUInt(row.uid,32);net.WriteVector(row.pos)
            net.WriteUInt(math.floor(row.yaw*65535/360+.5)%65536,16);net.WriteString(row.model)
            net.WriteUInt(row.seq,12);net.WriteUInt(row.cycle,8);net.WriteUInt(row.skin,8)
        end
        net.Send(ply);data.sent=true;data.nextIdleSend=now+1
    end
    function compat.Activate(ply,body,session)
        local data=bodies[body];local state=phase();local now=CurTime()
        if not state or not data or data.cfg.EchoEnabled==false or data.owner~=ply or data.session~=session
            or not active_body(ply,body,session) or ply:IsBot() then return false end
        local cd=cooldowns[ply]
        if cd and cd.round==state.Round and cd.untilTime>now then return false end
        local duration=bounded(data.cfg,"EchoDuration",5,1,15)
        cooldowns[ply]={round=state.Round,untilTime=now+math.max(duration,bounded(data.cfg,"EchoCooldown",60,5,300))}
        data.echoUntil=now+duration;publish(ply,data,now,state);return true
    end
    local function stock_landing(body,emit,...)
        local path="physics/body/body_medium_impact_hard1.wav"
        if file.Exists("sound/"..path,"GAME") then return emit(body,path,75,82,.65) end
    end
    function compat.Configure(body,ply,class,session)
        if not hvm() or not is_huggy(class.EntityClass) then return end
        local cfg=settings(class)
        body.Category="HVM";body.MaxYawRate=bounded(cfg,"YawRate",420,100,900)
        body.Acceleration=bounded(cfg,"Acceleration",2200,400,4000);body.Deceleration=bounded(cfg,"Deceleration",2600,400,5000)
        body.WalkSpeed=bounded(cfg,"WalkSpeed",190,50,400);body.RunSpeed=bounded(cfg,"RunSpeed",550,100,700)
        body.SpawnHealth=math.floor(bounded(cfg,"Health",2000,1,100000))
        body.HVMCrouchSpeed=bounded(cfg,"CrouchSpeed",100,40,200)
        body.HVMFootstepsEnabled=false;body.Footsteps={}
        body.HVMApproachDistance=bounded(cfg,"ApproachDistance",128,64,256)
        if body.HVMStablePossession and isfunction(body.PossessionControls) and POSSESSION_MOVE_CUSTOM~=nil then
            body.PossessionMovement=POSSESSION_MOVE_CUSTOM
        elseif POSSESSION_MOVE_1DIR~=nil then body.PossessionMovement=POSSESSION_MOVE_1DIR end
        local originalRun=body.IsRunning
        if isfunction(originalRun) then body.IsRunning=function(self,...)
            if self:IsCrouching() then return false end
            return originalRun(self,...)
        end end
        local originalSpeed=body.OnUpdateSpeed
        if isfunction(originalSpeed) then body.OnUpdateSpeed=function(self,...)
            if not self.HVMStablePossession and self:IsCrouching() and not (self.IsClimbing and self:IsClimbing()) then return self.HVMCrouchSpeed end
            return originalSpeed(self,...)
        end end
        local crouch=body.ToCrouch
        if isfunction(crouch) then body.ToCrouch=function(self,...)
            local result=crouch(self,...);self.RunAnimation="crawl"
            if self.SetSpeed then self:SetSpeed(self.HVMCrouchSpeed) end
            return result
        end end
        local stuck=body.OnStuck
        if isfunction(stuck) then body.OnStuck=function(self,...)
            if self:IsPossessed() and self.loco and self.loco.ClearStuck then self.loco:ClearStuck();return end
            return stuck(self,...)
        end end
        local stand=body.UnCrouch
        if isfunction(stand) then body.UnCrouch=function(self,...)
            local size=self.CollisionBounds*self.ModelScale
            if HVM.Monsters.HasRoom(self,ply,self:GetPos()+Vector(0,0,1),Vector(-size.x,-size.y,0),size) then return stand(self,...) end
        end end
        -- Original music was emitted from the world at sound level zero and from spawn at 511.
        -- No new music/audio files; if enabled the already-mounted local intro is spatial only.
        body.OnSpawn=function() end;body.OnNewEnemy=function() end;body.OnLastEnemy=function(self) self.CanSuperSprint=false end
        body.OnDeathSounds={};body.OnSpawnSounds={}
        local emit=body.EmitSound
        if isfunction(emit) then body.EmitSound=function(self,name,...)
            if type(name)=="string" and name:find("^player/footsteps/metalgrate") then return stock_landing(self,emit,...) end
            return emit(self,name,...)
        end end
        local binds={};for key,value in pairs(body.PossessionBinds or {}) do binds[key]=value end
        if cfg.EchoEnabled~=false then binds[IN_RELOAD]={{coroutine=false,onkeypressed=function(self) compat.Activate(ply,self,session) end}} end
        body.PossessionBinds=binds
        bodies[body]={body=body,owner=ply,session=session,cfg=cfg}
    end
    timer.Create("HVM.Huggy.Compat.Sample",.25,0,function()
        if not next(bodies) then return end
        local state=phase();local now=CurTime()
        for body,data in pairs(bodies) do
            local ply,session=data.owner,data.session
            if not IsValid(body) or not IsValid(ply) or ply.HVM_BodySession~=session or session.dying or session.releasing then
                if data.sent then clear(ply) end;bodies[body]=nil
            else
                local active=state and active_body(ply,body,session)
                if active and not data.intro and introductions[ply]~=state.Round and data.cfg.HuntIntro~=false then
                    local path=intro_path(body:GetClass())
                    if file.Exists("sound/"..path,"GAME") then
                        introductions[ply]=state.Round;data.intro=true;data.introPlaying=true
                        body:EmitSound(path,bounded(data.cfg,"IntroSoundLevel",75,55,85),100,bounded(data.cfg,"IntroVolume",.4,0,1))
                    end
                end
                -- Keep the ready heartbeat: the HUD treats expired packets as unavailable.
                if active and data.cfg.EchoEnabled~=false and not ply:IsBot() then
                    if data.echoUntil and data.echoUntil>now then publish(ply,data,now,state)
                    elseif data.echoUntil or not data.sent or now>=(data.nextIdleSend or 0) then data.echoUntil=nil;publish(ply,data,now,state) end
                elseif data.sent then data.echoUntil=nil;data.sent=false;clear(ply) end
                if data.introPlaying and not active then data.introPlaying=false;body:StopSound(intro_path(body:GetClass())) end
            end
        end
    end)
    hook.Add("PlayerDisconnected","HVM.Huggy.CompatClear",function(ply) cooldowns[ply]=nil end)
else
    local sample
    local ghosts=compat.EchoGhosts or {};compat.EchoGhosts=ghosts
    local function drop(uid)
        local ghost=ghosts[uid]
        if ghost and IsValid(ghost.ent) then ghost.ent:Remove() end
        ghosts[uid]=nil
    end
    local function clear_ghosts()
        for uid in pairs(ghosts) do drop(uid) end
    end
    clear_ghosts() -- hot refresh removes previous renderer's client-only entities
    hook.Remove("HUDPaint","HVM.Huggy.Echo") -- delete legacy 2D fallback
    local function local_allowed()
        local state=phase();local ply=LocalPlayer()
        if not state or not valid(ply) or restricted(ply) or ply:Team()~=HVM.Constants.Team.MONSTERS then return end
        local body=HVM.Monsters.GetBody(ply)
        if not IsValid(body) or not is_huggy(body:GetClass()) or ply:GetNW2String("HVM.Round.Status","")~="alive" then return end
        return state
    end
    local function whitelist()
        local allowed={}
        if HVM.Classes and HVM.Classes.List then
            for _,class in ipairs(HVM.Classes.List(HVM.Constants.Team.HUMANS)) do
                local path=model_path(class.Model)
                if path and class.Team==HVM.Constants.Team.HUMANS then allowed[path]=true end
            end
        end
        return allowed
    end
    net.Receive(MESSAGE,function()
        if not net.ReadBool() then sample=nil;clear_ghosts();return end
        local round,cd,expires,count=net.ReadUInt(31),net.ReadFloat(),net.ReadFloat(),net.ReadUInt(8)
        if count>128 then sample=nil;clear_ghosts();return end
        local rows,seen={},{}
        local state=local_allowed()
        local previous=sample and sample.round==round and sample.byID or {}
        local allowed=count>0 and whitelist() or {}
        for i=1,count do
            local ent,uid,pos=net.ReadEntity(),net.ReadUInt(32),net.ReadVector()
            local yaw=net.ReadUInt(16)*360/65535
            local model=model_path(net.ReadString())
            local seq,cycle,skin=net.ReadUInt(12),net.ReadUInt(8)/255,net.ReadUInt(8)
            if not seen[uid] then
                local prior=previous[uid]
                local row={ent=ent,uid=uid,pos=pos,yaw=yaw,model=allowed[model] and model or nil,seq=seq,cycle=cycle,skin=skin}
                if prior and prior.model==row.model and prior.pos:DistToSqr(pos)<1024*1024 then
                    row.from=prior.pos;row.fromYaw=prior.yaw
                    if prior.seq==seq then row.fromCycle=prior.cycle end
                end
                seen[uid]=row;rows[#rows+1]=row
            end
        end
        if not state or state.Round~=round then sample=nil;clear_ghosts();return end
        for uid in pairs(ghosts) do if not seen[uid] or ghosts[uid].model~=seen[uid].model then drop(uid) end end
        sample={round=round,cooldown=cd,expires=expires,received=RealTime(),rows=rows,byID=seen}
        if expires<=CurTime() then clear_ghosts() end
    end)
    function compat.Cooldown()
        if not sample then return end
        local state=local_allowed()
        if not state or sample.round~=state.Round or RealTime()-sample.received>2.5 then sample=nil;clear_ghosts();return end
        return math.max(0,sample.cooldown-CurTime()),sample.expires>CurTime() and RealTime()-sample.received<=.65
    end
    local function active_sample()
        if not sample or sample.expires<=CurTime() or RealTime()-sample.received>.65 then return false end
        local state=local_allowed()
        return state and sample.round==state.Round
    end
    local function current()
        if not active_sample() then clear_ghosts();return end
        if HVM.RoundUI and HVM.RoundUI.IsOverlayActive and HVM.RoundUI.IsOverlayActive() or HVM.TeamPicker and HVM.TeamPicker.IsOpen
            or HVM.Profile and HVM.Profile.IsOpen and HVM.Profile.IsOpen()
            or HVM.Scoreboard and IsValid(HVM.Scoreboard.Frame)
            or gui.IsGameUIVisible() then clear_ghosts();return end
        return sample.rows
    end
    -- Presentation-only read accessor: borrowed immutable snapshot, no new net
    -- messages or per-frame allocation. All private TTL/role gates are shared.
    function compat.GetEchoTargets()
        local rows=current()
        if rows then return rows,sample.expires end
    end
    hook.Add("Think","HVM.Huggy.EchoCleanup",function() if next(ghosts) and not active_sample() then clear_ghosts() end end)
    hook.Add("ShutDown","HVM.Huggy.EchoCleanup",clear_ghosts)
    local tint=Color(240,78,87)
    local function valid_target_ent(row)
        local p=row.ent
        return IsValid(p) and p:IsPlayer() and p:UserID()==row.uid and p:Alive() and p:Team()==HVM.Constants.Team.HUMANS and not p:GetNoDraw() and not restricted(p)
    end
    local function visible_ent(row)
        return valid_target_ent(row) and not row.ent:IsDormant()
    end
    local targets={}
    hook.Add("PreDrawHalos","HVM.Huggy.Echo",function()
        local rows=current();if not rows then return end
        for i=#targets,1,-1 do targets[i]=nil end
        for _,row in ipairs(rows) do if visible_ent(row) then targets[#targets+1]=row.ent;drop(row.uid) end end
        if #targets>0 then halo.Add(targets,tint,2,2,2,true,true) end
    end)
    -- Out of PVS: a temporary, unlit 3D copy of the exact admitted class model.
    -- It is a client-only no-draw entity, rendered only by this private effect.
    -- This does not force-transmit whole map areas or unrelated entities.
    -- Explicit unlit model shader + stock white texture, independent of the
    -- map's lighting or a player's dark/transparent source material.
    local silhouette=CreateMaterial("HVM_Echo_Silhouette_V2","UnlitGeneric",{
        ["$basetexture"]="color/white",["$model"]="1",["$translucent"]="1",["$nocull"]="1"
    })
    local MAX_GHOSTS=32
    local renderFailedUntil=0
    local function far_target(row)
        -- Dormant player's local team/health fields may be stale. The latest
        -- private server admission is the authority; still reject reused IDs.
        local ent=row.ent
        return row.model and (not IsValid(ent) or ent:IsPlayer() and ent:UserID()==row.uid and ent:IsDormant() and not restricted(ent))
    end
    local function ghost_for(row)
        local ghost=ghosts[row.uid]
        if ghost and ghost.model==row.model and IsValid(ghost.ent) then return ghost end
        drop(row.uid)
        if not util.IsValidModel(row.model) then return end
        local ent=ClientsideModel(row.model,RENDERGROUP_OPAQUE)
        if not IsValid(ent) then return end
        ent:SetNoDraw(true)
        ghost={ent=ent,model=row.model};ghosts[row.uid]=ghost
        return ghost
    end
    local activeGhosts,drawList={},{}
    local function draw_models()
        for _,ghost in ipairs(drawList) do ghost.ent:DrawModel() end
    end
    hook.Add("PostDrawTranslucentRenderables","HVM.Huggy.Echo3D",function(depth,skybox)
        if depth or skybox or CurTime()<renderFailedUntil then return end
        local rows=current();if not rows then return end
        for uid in pairs(activeGhosts) do activeGhosts[uid]=nil end
        local count=0
        local t=math.Clamp((RealTime()-sample.received)/.25,0,1)
        for _,row in ipairs(rows) do
            if count<MAX_GHOSTS and far_target(row) then
                local ghost=ghost_for(row)
                if ghost then
                    local ent=ghost.ent;activeGhosts[row.uid]=true;count=count+1;drawList[count]=ghost
                    ent:SetPos(row.from and LerpVector(t,row.from,row.pos) or row.pos)
                    local yaw=row.fromYaw and row.fromYaw+math.AngleDifference(row.yaw,row.fromYaw)*t or row.yaw
                    ent:SetAngles(Angle(0,yaw,0));ent:SetSkin(math.min(row.skin,math.max(0,ent:SkinCount()-1)))
                    if ghost.seq~=row.seq then
                        local count=ent.GetSequenceCount and ent:GetSequenceCount() or 4096
                        if row.seq<count then ent:SetSequence(row.seq);ghost.seq=row.seq else ent:SetSequence(0);ghost.seq=nil end
                    end
                    local cycle=row.cycle
                    if row.fromCycle then
                        local delta=(cycle-row.fromCycle+.5)%1-.5
                        cycle=(row.fromCycle+delta*t)%1
                    end
                    ent:SetCycle(cycle);ent:SetPlaybackRate(0)
                end
            end
        end
        for uid in pairs(ghosts) do if not activeGhosts[uid] then drop(uid) end end
        for i=#drawList,count+1,-1 do drawList[i]=nil end
        if count==0 then return end
        cam.IgnoreZ(true);render.SuppressEngineLighting(true);render.MaterialOverride(silhouette);render.SetColorModulation(.94,.19,.25);render.SetBlend(.85)
        local ok,err=pcall(draw_models)
        render.SetBlend(1);render.SetColorModulation(1,1,1);render.MaterialOverride(nil);render.SuppressEngineLighting(false);cam.IgnoreZ(false)
        if not ok then renderFailedUntil=sample and sample.expires or CurTime()+5;clear_ghosts();if ErrorNoHalt then ErrorNoHalt("[HVM] Echo 3D renderer: "..tostring(err).."\n") end end
    end)
end
