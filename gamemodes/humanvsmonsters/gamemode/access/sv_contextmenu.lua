-- Native properties dispatch has no universal CanProperty check; several
-- stock/third-party descriptors can skip it entirely. Constrain the actual
-- server receiver, not only the UI or individual Filter callbacks.
local access=HVM.Access
HVM.ContextProperties=HVM.ContextProperties or {}
local state=HVM.ContextProperties
local function receive(length,ply)
    local duty=HVM.AdminDuty
    if not IsValid(ply) or (duty and (duty.IsSuspended(ply)
        or duty.IsAdministrative(ply) and (duty.IsRestricted(ply) or not duty.IsAuthorizedDuty(ply)))) then return end
    if HVM.Round and HVM.Round.CanInteract and not HVM.Round.CanInteract(ply) then return end
    if access.HasContextMenu(ply) and state.Original then
        return state.Original(length,ply) -- original stream, native permissions
    end
    local name=net.ReadString()
    if not name or not properties or not properties.List then return end
    local descriptor=properties.List[name]
    if access.HasContextMenu(ply) then
        if descriptor and descriptor.Receive then return descriptor:Receive(length,ply) end
        return
    end
    if name~="remove" or not descriptor or not descriptor.Filter then return end
    local ent=net.ReadEntity()
    if not access.CanContextProperty(ply,"remover",ent)
        or not properties.CanBeTargeted(ent,ply) or not descriptor:Filter(ent,ply) then return end
    -- Atomic removal of a healthy owned prop. The native delayed remove
    -- makes the object non-solid immediately and can race a new damage lock.
    ent:Remove()
end
local function install()
    if not net.Receivers or not properties or not properties.List then return end
    local existing=net.Receivers.properties
    if existing==receive then return end
    if existing and existing~=state.Wrapper then state.Original=existing end
    state.Wrapper=receive
    net.Receive("properties",receive)
end
install()
hook.Add("InitPostEntity","HVM.ContextProperties.Install",install)
hook.Add("OnReloaded","HVM.ContextProperties.Install",install)
