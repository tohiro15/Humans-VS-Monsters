-- Shared protocol and SAM descriptors. Only the server binds execution.
HVM.AdminSpectate = HVM.AdminSpectate or {}
local overlay = HVM.AdminSpectate
local PERMISSION, SNAPSHOT = "hvm_admin_spectate", "HVM.AdminSpectate.SnapshotV2"
overlay.Permission = PERMISSION
overlay.SnapshotNet = SNAPSHOT

function overlay.Config()
    return (HVM.Config.Administration or {}).Spectate or {}
end
function overlay.Number(key,default,lo,hi)
    local n=tonumber(overlay.Config()[key])
    if not n or n~=n then n=default end
    return math.max(lo,math.min(hi,n))
end
function overlay.UpdateSeconds()
    return overlay.Number("UpdateSeconds",.25,.1,2)
end

-- Installed SAM has no native spectate/unspectate descriptors. Register
-- exact names and dedicated permission; if an identically named extension
-- exists, retain its prior permission as an additional restriction.
local helpTexts={
    spectate="Включить служебное наблюдение на дежурстве или в расширенном режиме администрации.",
    unspectate="Выключить служебное наблюдение."
}
local function install()
    if not sam or not sam.command or not sam.command.get_command or not sam.command.new
        or not sam.permissions or not sam.permissions.exists or not sam.permissions.add then return end
    if not sam.permissions.exists(PERMISSION) then sam.permissions.add(PERMISSION,"Other","admin") end
    local changed=false
    for _, name in ipairs({"spectate","unspectate"}) do
        local command=sam.command.get_command(name)
        if command and command.name~=name then
            -- Do not overwrite another command's alias.
            if SERVER and HVM.Log and HVM.Log.Warn and not overlay.AliasConflictLogged then
                HVM.Log.Warn("SAM alias conflicts with "..name.."; no HVM override.")
                overlay.AliasConflictLogged=true
            end
        elseif command and command.HVM_AdminSpectate then
            local key=name
            if SERVER then command.on_execute=function(ply) overlay.Execute(key,ply) end end
        else
            if name=="spectate" and command and command.permission and command.permission~=PERMISSION then
                overlay.LegacyPermission=command.permission
            end
            local key=name
            command=sam.command.new(name)
            command.HVM_AdminSpectate=true
            command:SetCategory("Other"):SetPermission(PERMISSION,"admin"):DisallowConsole()
                :Help(helpTexts[name])
            if SERVER then command:OnExecute(function(ply) overlay.Execute(key,ply) end) end
            command:End()
            changed=true
        end
    end
    -- SAM Command:End adds the permission under Commands. Put our single
    -- shared permission into Other, keeping existing explicit rank choices.
    if changed then sam.permissions.add(PERMISSION,"Other","admin") end
end
overlay.InstallCommands=install
hook.Add("Initialize","HVM.AdminSpectate.Commands",install)
hook.Add("InitPostEntity","HVM.AdminSpectate.Commands",install)
hook.Add("OnReloaded","HVM.AdminSpectate.Commands",install)
hook.Add("SAM.LoadedRanks","HVM.AdminSpectate.Commands",install)
