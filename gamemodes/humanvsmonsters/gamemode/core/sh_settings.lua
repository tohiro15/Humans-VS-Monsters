-- Configuration loading only; editable values all live under config/.
HVM.Config = { UI = {}, Maps = {ByName={}}, Spawns = {ByMap={}} }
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
    HVM.Config[key] = read(path,true)
end
local qmenuTabs=read("qmenu/tabs.lua",true)
HVM.Config.QMenu.CreationTabs,HVM.Config.QMenu.ToolTabs=qmenuTabs.CreationTabs,qmenuTabs.ToolTabs
HVM.Config.QMenu.BlockedModels=read("qmenu/blocked_models.lua",true)
HVM.Config.QMenu.BlockedTools=read("qmenu/blocked_tools.lua",true)
for key,name in pairs({StatusHUD="status_hud",PlayerNames="player_names",Crosshair="crosshair",
    TeamPicker="team_picker",Scoreboard="scoreboard",Sounds="sounds",Onboarding="onboarding"}) do
    HVM.Config.UI[key] = read("ui/"..name..".lua",true)
end
local visual = read("ui/theme.lua",true)
HVM.Config.UI.Theme,HVM.Config.UI.Fonts = visual.Theme,visual.Fonts
if SERVER then
    HVM.Config.Storage = read("server/storage.lua",false)
    local name = game.GetMap()
    assert(name:match("^[%w_%-]+$"), "Invalid map name")
    local path = "maps/"..name..".lua"
    if file.Exists(HVM.LuaRoot.."config/"..path,"LUA") then
        local map = read(path,false)
        HVM.Config.Maps.ByName[name] = map
        HVM.Config.Spawns.ByMap[name] = map.Spawns or {}
    end
end
