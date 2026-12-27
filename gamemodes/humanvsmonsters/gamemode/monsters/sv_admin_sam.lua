-- Wrap the registered SAM executors after its own parser, permissions,
-- authentication and targeting checks. SAM_LOADED prevents hot-reloading
-- addon modules, so keep the gamemode's integration here, not in the addon.
local monsters=HVM.Monsters
monsters.AdminSAM=monsters.AdminSAM or setmetatable({},{__mode="k"})
local wrapped=monsters.AdminSAM

local function face(ply,source,destination)
    ply:SetEyeAngles((destination:EyePos()-source:EyePos()):Angle())
end
local function failure(ply)
    local message="Тело персонажа недоступно или рядом нет безопасного места."
    if IsValid(ply) and ply.sam_send_message then return ply:sam_send_message(message) end
    return sam.player.send_message(ply,message)
end
local function spatial(ply)
    if monsters.AdminFreeObserver(ply) then return ply,false,true end
    local body,managed=monsters.AdminPhysical(ply)
    return body,managed,false
end
local function native_with_flight(original,ply,targets,moved)
    local saved={}
    for _,target in ipairs(moved) do
        if monsters.AdminNoclip(target) then saved[#saved+1]=target end
    end
    local result=original(ply,targets)
    for _,target in ipairs(saved) do monsters.RestoreAdminNoclip(target,true) end
    return result
end
local function goto_body(original,ply,targets)
    local target=targets[1]
    local source,sourceManaged,sourceObserver=spatial(ply)
    local destination,targetManaged,targetObserver=spatial(target)
    if not sourceManaged and not targetManaged and not sourceObserver then
        return native_with_flight(original,ply,targets,{ply})
    end
    local exclusive=ply:sam_get_exclusive(ply)
    if exclusive then return ply:sam_send_message(exclusive) end
    if not IsValid(destination) or not target:Alive() and (targetManaged or not sourceObserver and not targetObserver) then return failure(ply) end
    if not ply:Alive() and not sourceManaged and not sourceObserver then ply:Spawn();source=monsters.AdminPhysical(ply) end
    if not IsValid(source) then return failure(ply) end
    local oldPos,oldAng=source:GetPos(),ply:EyeAngles()
    local destinationPos=sourceObserver and destination:EyePos() or destination:GetPos()
    if not monsters.TeleportPhysical(ply,destinationPos,destination) then return failure(ply) end
    ply.sam_tele_pos,ply.sam_tele_ang=oldPos,oldAng
    face(ply,source,destination)
    sam.player.send_message(nil,"goto",{A=ply,T=targets})
end
local function bring_body(original,ply,targets)
    local destination,adminManaged=monsters.AdminPhysical(ply)
    local anyManaged=adminManaged
    for _,target in ipairs(targets) do
        local _,managed,observer=spatial(target)
        if managed or observer then anyManaged=true break end
    end
    if not anyManaged then return native_with_flight(original,ply,targets,targets) end
    if not ply:Alive() then return ply:sam_send_message("dead") end
    if ply:InVehicle() then return ply:sam_send_message("leave_car") end
    local exclusive=ply:sam_get_exclusive(ply)
    if exclusive then return ply:sam_send_message(exclusive) end
    if not IsValid(destination) then return failure(ply) end
    local teleported={admin=ply}
    local ordinary={admin=targets.admin,input=targets.input}
    for _,target in ipairs(targets) do
        local source,managed,observer=spatial(target)
        if not adminManaged and not managed and not observer then
            ordinary[#ordinary+1]=target
        else
            local blocked=target:sam_get_exclusive(ply)
            if blocked then
                if targets.input~="*" then ply:sam_send_message(blocked) end
            else
                if not target:Alive() and not managed and not observer then target:Spawn();source=monsters.AdminPhysical(target) end
                if not IsValid(source) or not target:Alive() and not observer then failure(ply)
                else
                    local oldPos,oldAng=source:GetPos(),target:EyeAngles()
                    local destinationPos=observer and destination:EyePos() or destination:GetPos()
                    if monsters.TeleportPhysical(target,destinationPos,destination) then
                        target.sam_tele_pos,target.sam_tele_ang=oldPos,oldAng
                        face(target,source,destination)
                        teleported[#teleported+1]=target
                    else failure(ply) end
                end
            end
        end
    end
    if #ordinary>0 then native_with_flight(original,ply,ordinary,ordinary) end
    if #teleported>0 then sam.player.send_message(nil,"bring",{A=ply,T=teleported}) end
end
local function return_body(original,ply,targets)
    local target=targets[1]
    local source,managed,observer=spatial(target)
    if not managed and not observer then return native_with_flight(original,ply,targets,targets) end
    local pos,ang=target.sam_tele_pos,target.sam_tele_ang
    if not pos then return sam.player.send_message(ply,"no_location",{T=targets}) end
    local exclusive=target:sam_get_exclusive(ply)
    if exclusive then return ply:sam_send_message(exclusive) end
    if not target:Alive() and not observer then return ply:sam_send_message(target:Name().." is dead!") end
    if not IsValid(source) or not monsters.TeleportPhysical(target,pos) then return failure(ply) end
    target:SetEyeAngles(ang)
    target.sam_tele_pos,target.sam_tele_ang=nil,nil
    sam.player.send_message(nil,"returned",{A=ply,T=targets})
end

-- SAM already parsed the arguments, permissions and target immunity. Retain
-- all target-list metadata and run the original executor for ordinary players.
local function target_list(targets)
    local copy={}
    for key,value in pairs(targets) do
        if type(key)~="number" then copy[key]=value end
    end
    return copy
end
local function physical_action(message,action,hasAmount)
    return function(original,ply,targets,amount,...)
        local ordinary,successful=target_list(targets),target_list(targets)
        local managedAmount
        local anyManaged=false
        for _,target in ipairs(targets) do
            local body,managed=monsters.AdminPhysical(target)
            if not managed then ordinary[#ordinary+1]=target
            else
                anyManaged=true
                if IsValid(body) and target:Alive() and body:Health()>0 then
                    local ok,value=action(target,body,amount)
                    if ok then
                        successful[#successful+1]=target
                        managedAmount=value or amount
                    else failure(ply) end
                else failure(ply) end
            end
        end
        if not anyManaged then return original(ply,targets,amount,...) end
        if #ordinary>0 then original(ply,ordinary,amount,...) end
        if #successful>0 then
            local data={A=ply,T=successful}
            if hasAmount then data.V=managedAmount end
            sam.player.send_message(nil,message,data)
        end
    end
end
local function finite(n) return type(n)=="number" and n==n and math.abs(n)<math.huge end
local hp_body=physical_action("set_hp",function(owner,body,amount)
    if not finite(amount) then return false end
    local health=math.floor(math.max(1,math.min(2147483647,amount)))
    body:SetHealth(health)
    if body.IsVJBaseSNPC then
        owner:SetNW2Int("HVM.BodyHealth",body:Health())
        owner:SetNW2Int("HVM.BodyMaxHealth",body:GetMaxHealth())
    end
    return true,health
end,true)
local armor_body=physical_action("set_armor",function(owner,body,amount)
    return monsters.SetManagedArmor(owner,amount)
end,true)
local ignite_body=physical_action("ignite",function(owner,body,amount)
    if not finite(amount) then return false end
    if body:IsOnFire() then body:Extinguish() end
    body:Ignite(amount)
    return true,amount
end,true)
local unignite_body=physical_action("unignite",function(owner,body)
    body:Extinguish()
    return true
end,false)
local executors={["goto"]=goto_body,bring=bring_body,["return"]=return_body,
    hp=hp_body,armor=armor_body,ignite=ignite_body,unignite=unignite_body}
local function bind(name,cmd)
    local executor=executors[cmd and cmd.name or name]
    if not executor or not cmd or not isfunction(cmd.on_execute) then return end
    local prior=wrapped[cmd]
    local original=prior and cmd.on_execute==prior.callback and prior.original or cmd.on_execute
    local callback=function(ply,targets,...) return executor(original,ply,targets,...) end
    wrapped[cmd]={original=original,callback=callback}
    cmd.on_execute=callback
end
local function install()
    if not sam or not sam.command or not sam.command.get_command then return end
    for name in pairs(executors) do bind(name,sam.command.get_command(name)) end
end
hook.Add("SAM.CommandAdded","HVM.Monsters.AdminSAM",bind)
hook.Add("SAM.CommandModified","HVM.Monsters.AdminSAM",bind)
install()
timer.Simple(0,install)
