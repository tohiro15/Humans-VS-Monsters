if SAM_LOADED then return end

-- Visible in SAM -> Ranks -> HumanVsMonsters. Explicit rank overrides are preserved.
sam.permissions.add("hvm_spawnmenu", "HumanVsMonsters", "admin")
