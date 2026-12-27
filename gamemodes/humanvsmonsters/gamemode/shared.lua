-- HumanVsMonsters | Shared gamemode entry point

DeriveGamemode("sandbox")

HVM = HVM or {}
HVM.Name = "HumanVsMonsters"
HVM.Version = "0.1.0"
HVM.LuaRoot = "humanvsmonsters/gamemode/"

GM.Name = "Люди VS Монстры"
GM.Author = "HumanVsMonsters Team"
GM.TeamBased = false -- We will use our own team picker; never show Sandbox's picker.

function GM:GetGameDescription()
    return self.Name or "Люди VS Монстры"
end

if CLIENT then HVM.Client = HVM.Client or {} end

-- Ordered dependencies. Each path is both a load rule and a download rule.
local function shared(path)
    path = HVM.LuaRoot .. path
    if SERVER then AddCSLuaFile(path) end
    include(path)
end

local function server(path)
    path = HVM.LuaRoot .. path
    if SERVER then include(path) end
end

local function client(path)
    path = HVM.LuaRoot .. path
    if SERVER then AddCSLuaFile(path) else include(path) end
end

shared("core/sh_constants.lua")
shared("teams/sh_team_config.lua")
shared("core/sh_settings.lua")
GM.Name=HVM.Config.General.Name or GM.Name
HVM.Version=HVM.Config.General.Version or HVM.Version
shared("core/sh_util.lua")
shared("core/sh_assets.lua")
shared("core/sh_events.lua")
shared("rounds/sh_round_state.lua")
server("rounds/sv_round_state.lua")

shared("teams/sh_teams.lua")
shared("classes/sh_classes.lua")
shared("classes/sh_definitions.lua")
shared("classes/sh_loadout.lua")
client("classes/cl_model_lookup.lua")
shared("monsters/sh_drg.lua")
shared("monsters/sh_providers.lua")
shared("admin/sh_duty.lua")
shared("players/sh_public_profile.lua")
shared("players/sh_medkit_vision.lua")
shared("admin/sh_spectate.lua")
shared("players/sh_movement.lua")
shared("access/sh_access.lua")
shared("classes/sh_permissions.lua")
shared("chat/sh_chat.lua")
client("access/cl_qmenu.lua")
client("access/cl_contextmenu.lua")
shared("teams/sh_protocol.lua")
server("storage/sv_storage.lua")
server("storage/sv_sqlite.lua")
server("storage/sv_mysql.lua")
server("storage/sv_replication.lua")
server("players/sv_killcredit.lua")
server("players/sv_stats.lua")
server("players/sv_progression.lua")
server("players/sv_profile.lua")
server("players/sv_public_profile.lua")
server("teams/sv_rules.lua")
server("players/sv_spawns.lua")
server("teams/sv_picker.lua")
server("players/sv_damage.lua")
server("players/sv_fall_damage.lua")
server("building/sv_props.lua")
server("access/sv_contextmenu.lua")
server("monsters/sv_drg.lua")
server("monsters/sv_vj.lua")
server("monsters/sv_providers.lua")
server("monsters/sv_admin_movement.lua")
server("monsters/sv_admin_sam.lua")
server("admin/sv_duty.lua")
server("admin/sv_duty_possession.lua")
server("admin/sv_spectate.lua")
server("admin/sv_activity.lua")
server("players/sv_lifecycle.lua")
server("players/sv_help.lua")
server("players/sv_fear.lua")
server("players/sv_admin_state.lua")
server("chat/sv_chat.lua")
server("core/sv_resources.lua")
-- Match driver is loaded only after combat, class, provider and admin APIs.
server("rounds/sv_map_vote.lua")
server("rounds/sv_round_space.lua")
server("rounds/sv_round_roles.lua")
server("rounds/sv_round_results.lua")
server("rounds/sv_round_roster.lua")
server("rounds/sv_round_driver.lua")
server("admin/sv_round_restriction.lua")
server("rounds/sv_round_downed.lua")
server("rounds/sv_round_rescue_feedback.lua")
shared("rounds/sh_round_downed_animation.lua")
server("rounds/sv_round_metrics.lua")
server("players/sv_medkit_vision.lua")
client("rounds/cl_map_vote.lua")
client("rounds/cl_round_results_state.lua")

client("ui/cl_theme.lua")
client("ui/cl_components.lua")
client("chat/cl_typing_motion.lua")
client("chat/cl_preferences.lua")
client("chat/cl_chat.lua")
client("ui/cl_icons.lua")
client("ui/cl_onboarding.lua")
client("ui/cl_team_picker.lua")
-- Profile markup is distributed as small Lua data and included lazily on F4.
if SERVER then AddCSLuaFile(HVM.LuaRoot .. "ui/cl_profile_markup.lua") end
client("ui/cl_profile.lua")
client("ui/cl_public_profile.lua")
client("ui/cl_monster_camera.lua")
client("ui/cl_scoreboard.lua")
client("ui/cl_killfeed.lua")
client("ui/cl_crosshair.lua")
client("ui/cl_player_names.lua")
client("ui/cl_medkit_vision.lua")
client("ui/cl_fear.lua")
client("ui/cl_bar_motion.lua")
client("ui/cl_status_hud.lua")
client("ui/cl_combat_hud.lua")
client("ui/cl_round_hud.lua")
client("ui/cl_round_results.lua")
client("ui/cl_round_vote.lua")
client("ui/cl_round_downed.lua")
client("ui/cl_round_den.lua")
client("ui/cl_round_role_reveal.lua")
client("admin/cl_spectate.lua")
client("admin/cl_duty.lua")
client("building/cl_props.lua")

HVM.Events.Emit("CoreInitialized")
HVM.Log.Info(SERVER and "Server ready." or "Client ready.")
