-- HumanVsMonsters | Shared Core bootstrap
-- Keep shared systems loaded in a predictable order.

include("sh_constants.lua")
include("sh_config.lua")
include("sh_util.lua")
include("sh_events.lua")

HVM.Log.Info("Shared Core initialized.")
