-- HumanVsMonsters | Client entry point

include("shared.lua")

HVM.Client = HVM.Client or {}

include("ui/cl_crosshair.lua")
include("ui/cl_status_hud.lua")
include("ui/cl_player_names.lua")
include("ui/cl_team_picker.lua")
include("ui/cl_scoreboard.lua")

HVM.Log.Info("Client systems initialized.")
