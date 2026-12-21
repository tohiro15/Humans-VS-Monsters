HVM.Teams = HVM.Teams or {}

local byID = {}
for _, config in ipairs({ HVM.Config.Teams.Humans, HVM.Config.Teams.Monsters }) do
    assert(not byID[config.ID], "Duplicate HVM team ID")
    byID[config.ID] = config
    team.SetUp(config.ID, config.Name, config.Color)
end

function HVM.Teams.GetConfig(teamID)
    return byID[teamID]
end

function HVM.Teams.IsPlayableTeam(teamID)
    return byID[teamID] ~= nil
end
