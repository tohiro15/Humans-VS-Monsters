if SAM_LOADED then return end

-- SAM can be initialized before the gamemode or after it.
function sam.hvm_register_permissions(defaults)
    sam.permissions.add("hvm_spawnmenu", "QMenu", "admin")
    for key, rank in pairs(defaults) do
        sam.permissions.add("hvm_qmenu_" .. key, "QMenu", rank)
    end
    sam.permissions.add("hvm_suicide", "Other", "admin")
    sam.permissions.add("hvm_contextmenu", "Other", "admin")
    sam.permissions.add("hvm_chat_announce", "HumanVsMonsters", "admin")
end

if HVM and HVM.Config and HVM.Config.QMenu then
    sam.hvm_register_permissions(HVM.Config.QMenu.Defaults)
end
