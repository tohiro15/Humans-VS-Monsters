-- HumanVsMonsters | Server Core bootstrap

if HVM.ServerInitialized then return end
HVM.ServerInitialized = true

HVM.Log.Info("Server Core initialized.")
HVM.Events.Emit("CoreInitialized")
