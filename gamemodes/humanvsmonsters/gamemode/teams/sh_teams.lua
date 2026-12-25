HVM.Teams = {}
local byID, byKey, ordered = {}, {}, {}

function HVM.Teams.Register(config)
    assert(isnumber(config.ID) and config.ID == math.floor(config.ID)
        and config.ID > 0 and config.ID < 256 and config.ID ~= TEAM_SPECTATOR, "Invalid HVM team ID")
    assert(isstring(config.Key) and not byID[config.ID] and not byKey[config.Key], "Duplicate team ID/key")
    byID[config.ID], byKey[config.Key] = config, config
    ordered[#ordered + 1] = config
    team.SetUp(config.ID, config.Name, config.Color)
end

function HVM.Teams.GetConfig(id) return byID[id] end
function HVM.Teams.GetByKey(key) return byKey[key] end
function HVM.Teams.List() return ordered end
function HVM.Teams.IsAdministrativeTeam(id)
    return byID[id]~=nil and byID[id].IsAdministrative==true
end
function HVM.Teams.IsPlayableTeam(id)
    return byID[id]~=nil and not HVM.Teams.IsAdministrativeTeam(id)
end
function HVM.Teams.GetAdministrativeTeam()
    local config=HVM.Config.Administration or {}
    local side=byKey[config.TeamKey or "administration"]
    if side and side.IsAdministrative==true then return side end
end

local definitions = {}
for _, config in pairs(HVM.Config.Teams) do
    if istable(config) and config.ID then definitions[#definitions + 1] = config end
end
table.sort(definitions, function(a, b) return a.ID < b.ID end)
for _, config in ipairs(definitions) do HVM.Teams.Register(config) end
