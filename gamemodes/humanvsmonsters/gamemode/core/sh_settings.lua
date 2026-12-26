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
    MonsterSlots="gameplay/monster_slots.lua",Rounds="gameplay/rounds.lua",
    Administration="gameplay/administration.lua",
    QMenu="gameplay/qmenu.lua",Building="gameplay/building.lua",Chat="gameplay/chat.lua",
    FallDamage="gameplay/fall_damage.lua",Fear="gameplay/fear.lua",
    Movement="gameplay/movement.lua"}) do
    config[key] = read(path,true)
end
HVM.TeamConfig.Build(config.Teams) -- validate identities before Config publication
local playersPerMonster=tonumber(config.MonsterSlots.PlayersPerMonster)
assert(playersPerMonster and playersPerMonster>0 and playersPerMonster<math.huge,
    "HVM: MonsterSlots.PlayersPerMonster must be finite and positive")
config.MonsterSlots.PlayersPerMonster=playersPerMonster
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
    config.Progression = read("server/progression.lua",false)
    -- Live reward rates are fully deployment-private; no client or Git distribution.
    local privateProgression=HVM.LuaRoot.."config/server/progression.local.lua"
    if file.Exists(privateProgression,"LUA") then
        local ok,private=pcall(include,privateProgression)
        if ok and istable(private) then config.Progression=private
        else ErrorNoHalt("[HVM] Private progression configuration rejected; XP disabled.\n") end
    end
    config.Storage = read("server/storage.lua",false)
    -- A deployment-local server-only override is never sent with AddCSLuaFile
    -- and is gitignored. Errors are sanitized and force local storage.
    local privatePath=HVM.LuaRoot.."config/server/storage.local.lua"
    if file.Exists(privatePath,"LUA") then
        local ok,localConfig=pcall(include,privatePath)
        if ok and istable(localConfig) and (localConfig.MySQL==nil or istable(localConfig.MySQL)) then
            if localConfig.Backend=="auto" or localConfig.Backend=="sqlite" then config.Storage.Backend=localConfig.Backend end
            if localConfig.MySQL then
                local mysql=config.Storage.MySQL or {}
                config.Storage.MySQL=mysql
                for _,key in ipairs({"Host","Port","Database","User","Password","Adapter","ServerId","TLSCA"}) do
                    local value=localConfig.MySQL[key]
                    if value~=nil then mysql[key]=value end
                end
            end
        else
            config.Storage.Backend="sqlite"
            ErrorNoHalt("[HVM] Local storage override rejected; using SQLite.\n")
        end
    end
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
