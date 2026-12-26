-- Pure, shared definition validation. Configuration reload and team registry
-- use the same staged index; a malformed edit cannot replace live lookups.
HVM.TeamConfig = HVM.TeamConfig or {}
function HVM.TeamConfig.Add(byID,byKey,ordered,config)
    assert(istable(config),"HVM team must be a table")
    assert(isnumber(config.ID) and config.ID == math.floor(config.ID)
        and config.ID > 0 and config.ID < 256 and config.ID ~= TEAM_SPECTATOR and config.ID ~= TEAM_UNASSIGNED, "Invalid HVM team ID")
    assert(isstring(config.Key) and config.Key~="" and not byID[config.ID] and not byKey[config.Key],
        "Duplicate or invalid team ID/key")
    assert(isstring(config.Name) and config.Name~="" and config.Color~=nil,"Invalid HVM team name/color")
    byID[config.ID],byKey[config.Key]=config,config
    ordered[#ordered+1]=config
end
function HVM.TeamConfig.Build(definitions)
    assert(istable(definitions),"HVM Teams configuration must be a table")
    -- Reserved identities are consumed by the round driver, class folders,
    -- persistent role statistics and client wire. Reject edits atomically;
    -- do not dynamically reinterpret previously saved data or team ids.
    local constants=HVM.Constants.Team
    local function canonical(name,key,id)
        local cfg=definitions[name]
        assert(istable(cfg),"Required HVM team "..name.." is missing")
        assert(cfg.ID==id,"HVM "..name..".ID is reserved and must be "..id)
        assert(cfg.Key==key,"HVM "..name..".Key is reserved and must be "..key)
        assert(cfg.IsAdministrative==false,"HVM "..name..".IsAdministrative must be false")
    end
    canonical("Humans","humans",constants.HUMANS)
    canonical("Monsters","monsters",constants.MONSTERS)
    local byID,byKey,ordered={},{},{}
    for _,config in pairs(definitions) do
        if istable(config) then HVM.TeamConfig.Add(byID,byKey,ordered,config) end
    end
    table.sort(ordered,function(a,b)return a.ID<b.ID end)
    return byID,byKey,ordered
end
