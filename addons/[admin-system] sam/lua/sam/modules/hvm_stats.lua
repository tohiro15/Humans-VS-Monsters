if SAM_LOADED then return end
-- Personal HVM profile. No admin access or target arguments required.
sam.command.new("stats")
    :SetCategory("Utility")
    :SetPermission("hvm_stats_self","user")
    :Help("Ваша статистика HVM и последний шанс роли монстра.")
    :OnExecute(function(ply)
        if HVM and HVM.Stats and HVM.Stats.Show then HVM.Stats.Show(ply) end
    end)
    :End()
