-- HumanVsMonsters | Shared gamemode entry point

DeriveGamemode("sandbox")

HVM = HVM or {}
HVM.Name = "HumanVsMonsters"
HVM.Version = "0.1.0"

GM.Name = "Люди VS Монстры"
GM.Author = "HumanVsMonsters Team"
GM.TeamBased = false -- We will use our own team picker; never show Sandbox's picker.

function GM:GetGameDescription()
    return "Люди VS Монстры"
end

if CLIENT then HVM.Client = HVM.Client or {} end

-- Ordered dependencies. Each path is both a load rule and a download rule.
local function shared(path)
    if SERVER then AddCSLuaFile(path) end
    include(path)
end

local function server(path)
    if SERVER then include(path) end
end

local function client(path)
    if SERVER then AddCSLuaFile(path) else include(path) end
end

shared("core/sh_constants.lua")
shared("core/sh_config.lua")
shared("core/sh_util.lua")
shared("core/sh_events.lua")

shared("teams/sh_teams.lua")
shared("teams/sh_protocol.lua")
server("teams/sv_rules.lua")
server("players/sv_spawns.lua")
server("teams/sv_picker.lua")
server("players/sv_lifecycle.lua")

client("ui/cl_team_picker.lua")
client("ui/cl_scoreboard.lua")
client("ui/cl_crosshair.lua")
client("ui/cl_player_names.lua")
client("ui/cl_bar_motion.lua")
client("ui/cl_status_hud.lua")

HVM.Events.Emit("CoreInitialized")
HVM.Log.Info(SERVER and "Server ready." or "Client ready.")
