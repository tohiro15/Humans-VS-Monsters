-- Keep the shared namespace: picker/protocol/rules attach additional
-- functions that must survive a partial AutoRefresh of team definitions.
HVM.Teams = HVM.Teams or {}
local byID,byKey,ordered=HVM.TeamConfig.Build(HVM.Config.Teams)
-- Validate every definition before replacing the current public functions.
for _,config in ipairs(ordered) do team.SetUp(config.ID,config.Name,config.Color) end

function HVM.Teams.Register(config)
    HVM.TeamConfig.Add(byID,byKey,ordered,config)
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
