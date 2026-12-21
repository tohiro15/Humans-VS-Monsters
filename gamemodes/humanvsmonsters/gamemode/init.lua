-- HumanVsMonsters | Server entry point

AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")

-- Shared files required by both the server and clients.
AddCSLuaFile("core/sh_init.lua")
AddCSLuaFile("core/sh_config.lua")
AddCSLuaFile("core/sh_constants.lua")
AddCSLuaFile("core/sh_util.lua")
AddCSLuaFile("core/sh_events.lua")

-- Client-only files.
AddCSLuaFile("ui/cl_crosshair.lua")
AddCSLuaFile("ui/cl_status_hud.lua")
AddCSLuaFile("ui/cl_player_names.lua")
AddCSLuaFile("ui/cl_team_picker.lua")
AddCSLuaFile("ui/cl_scoreboard.lua")

include("shared.lua")

-- Server systems. Spawn manager must load before team/player lifecycle.
include("core/sv_spawns.lua")
include("core/sv_teams.lua")

HVM.Log.Info("Server systems loaded.")
