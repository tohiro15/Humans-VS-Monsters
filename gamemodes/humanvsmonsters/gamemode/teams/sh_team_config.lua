-- Pure, shared definition validation. Configuration reload and team registry
-- use the same staged index; a malformed edit cannot replace live lookups.
HVM.TeamConfig = HVM.TeamConfig or {}
function HVM.TeamConfig.Add(byID,byKey,ordered,config)
    assert(istable(config),"HVM team must be a table")
    assert(isnumber(config.ID) and config.ID == math.floor(config.ID)
        and config.ID > 0 and config.ID < 256 and config.ID ~= TEAM_SPECTATOR, "Invalid HVM team ID")
    assert(isstring(config.Key) and config.Key~="" and not byID[config.ID] and not byKey[config.Key],
        "Duplicate or invalid team ID/key")
    assert(isstring(config.Name) and config.Name~="" and config.Color~=nil,"Invalid HVM team name/color")
    byID[config.ID],byKey[config.Key]=config,config
    ordered[#ordered+1]=config
end
function HVM.TeamConfig.Build(definitions)
    local byID,byKey,ordered={},{},{}
    for _,config in pairs(definitions) do
        if istable(config) then HVM.TeamConfig.Add(byID,byKey,ordered,config) end
    end
    table.sort(ordered,function(a,b)return a.ID<b.ID end)
    return byID,byKey,ordered
end
