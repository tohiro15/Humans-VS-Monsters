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
    return ply:sam_send_message("Тело персонажа недоступно или рядом нет безопасного места.")
end
local function goto_body(original,ply,targets)
    local target=targets[1]
    local source,sourceManaged=monsters.AdminPhysical(ply)
    local destination,targetManaged=monsters.AdminPhysical(target)
    if not sourceManaged and not targetManaged then return original(ply,targets) end
    local exclusive=ply:sam_get_exclusive(ply)
    if exclusive then return ply:sam_send_message(exclusive) end
    if not IsValid(destination) or not target:Alive() then return failure(ply) end
    if not ply:Alive() and not sourceManaged then ply:Spawn();source=monsters.AdminPhysical(ply) end
    if not IsValid(source) then return failure(ply) end
    local oldPos,oldAng=source:GetPos(),ply:EyeAngles()
    if not monsters.TeleportPhysical(ply,destination:GetPos(),destination) then return failure(ply) end
    ply.sam_tele_pos,ply.sam_tele_ang=oldPos,oldAng
    face(ply,source,destination)
    sam.player.send_message(nil,"goto",{A=ply,T=targets})
end
local function bring_body(original,ply,targets)
    local destination,adminManaged=monsters.AdminPhysical(ply)
    local anyManaged=adminManaged
    for _,target in ipairs(targets) do
        local _,managed=monsters.AdminPhysical(target)
        if managed then anyManaged=true break end
    end
    if not anyManaged then return original(ply,targets) end
    if not ply:Alive() then return ply:sam_send_message("dead") end
    if ply:InVehicle() then return ply:sam_send_message("leave_car") end
    local exclusive=ply:sam_get_exclusive(ply)
    if exclusive then return ply:sam_send_message(exclusive) end
    if not IsValid(destination) then return failure(ply) end
    local teleported={admin=ply}
    local ordinary={admin=targets.admin,input=targets.input}
    for _,target in ipairs(targets) do
        local source,managed=monsters.AdminPhysical(target)
        if not adminManaged and not managed then
            ordinary[#ordinary+1]=target
        else
            local blocked=target:sam_get_exclusive(ply)
            if blocked then
                if targets.input~="*" then ply:sam_send_message(blocked) end
            else
                if not target:Alive() and not managed then target:Spawn();source=monsters.AdminPhysical(target) end
                if not IsValid(source) or not target:Alive() then failure(ply)
                else
                    local oldPos,oldAng=source:GetPos(),target:EyeAngles()
                    if monsters.TeleportPhysical(target,destination:GetPos(),destination) then
                        target.sam_tele_pos,target.sam_tele_ang=oldPos,oldAng
                        face(target,source,destination)
                        teleported[#teleported+1]=target
                    else failure(ply) end
                end
            end
        end
    end
    if #ordinary>0 then original(ply,ordinary) end
    if #teleported>0 then sam.player.send_message(nil,"bring",{A=ply,T=teleported}) end
end
local function return_body(original,ply,targets)
    local target=targets[1]
    local source,managed=monsters.AdminPhysical(target)
    if not managed then return original(ply,targets) end
    local pos,ang=target.sam_tele_pos,target.sam_tele_ang
    if not pos then return sam.player.send_message(ply,"no_location",{T=targets}) end
    local exclusive=target:sam_get_exclusive(ply)
    if exclusive then return ply:sam_send_message(exclusive) end
    if not target:Alive() then return ply:sam_send_message(target:Name().." is dead!") end
    if not IsValid(source) or not monsters.TeleportPhysical(target,pos) then return failure(ply) end
    target:SetEyeAngles(ang)
    target.sam_tele_pos,target.sam_tele_ang=nil,nil
    sam.player.send_message(nil,"returned",{A=ply,T=targets})
end

local executors={["goto"]=goto_body,bring=bring_body,["return"]=return_body}
local function bind(name,cmd)
    local executor=executors[name]
    if not executor or not cmd or not isfunction(cmd.on_execute) then return end
    local prior=wrapped[cmd]
    local original=prior and cmd.on_execute==prior.callback and prior.original or cmd.on_execute
    local callback=function(ply,targets) return executor(original,ply,targets) end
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
