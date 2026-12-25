-- Configuration loading only; editable values all live under config/.
-- Stage the whole config before publishing it. A bad edited file during
-- AutoRefresh must not discard the previously usable configuration.
local config = { UI = {}, Maps = {ByName={}}, Spawns = {ByMap={}} }
local function read(path, shared)
    local full = HVM.LuaRoot .. "config/" .. path
    if SERVER and shared then AddCSLuaFile(full) end
    local value = include(full)
    assert(istable(value), "HVM: config must return a table: " .. full)
    return value
end
for key,path in pairs({General="general.lua",Teams="gameplay/teams.lua",
    MonsterSlots="gameplay/monster_slots.lua",Progression="gameplay/progression.lua",Rounds="gameplay/rounds.lua",
    Administration="gameplay/administration.lua",
    QMenu="gameplay/qmenu.lua",Building="gameplay/building.lua",Chat="gameplay/chat.lua",
    FallDamage="gameplay/fall_damage.lua",Fear="gameplay/fear.lua",
    Movement="gameplay/movement.lua"}) do
    config[key] = read(path,true)
end
HVM.TeamConfig.Build(config.Teams) -- validate identities before Config publication
local qmenuTabs=read("qmenu/tabs.lua",true)
config.QMenu.CreationTabs,config.QMenu.ToolTabs=qmenuTabs.CreationTabs,qmenuTabs.ToolTabs
config.QMenu.BlockedModels=read("qmenu/blocked_models.lua",true)
config.QMenu.BlockedTools=read("qmenu/blocked_tools.lua",true)
for key,name in pairs({StatusHUD="status_hud",PlayerNames="player_names",Crosshair="crosshair",
    TeamPicker="team_picker",Scoreboard="scoreboard",Sounds="sounds",Onboarding="onboarding"}) do
    config.UI[key] = read("ui/"..name..".lua",true)
end
local visual = read("ui/theme.lua",true)
assert(istable(visual.Theme) and istable(visual.Fonts),"HVM: theme must contain Theme and Fonts tables")
config.UI.Theme,config.UI.Fonts = visual.Theme,visual.Fonts
if SERVER then
    config.Storage = read("server/storage.lua",false)
    local name = game.GetMap()
    assert(name:match("^[%w_%-]+$"), "Invalid map name")
    local path = "maps/"..name..".lua"
    if file.Exists(HVM.LuaRoot.."config/"..path,"LUA") then
        local map = read(path,false)
        config.Maps.ByName[name] = map
        config.Spawns.ByMap[name] = map.Spawns or {}
    end
end
HVM.Config=config
