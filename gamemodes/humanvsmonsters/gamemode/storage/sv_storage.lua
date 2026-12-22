-- Callback contract: callback(ok, resultOrError). Drivers may answer asynchronously.
HVM.Storage = HVM.Storage or {}
local storage = HVM.Storage
storage.Drivers = storage.Drivers or {}
storage.Fields = { "play_seconds", "kills", "deaths", "human_selections", "monster_selections" }

function storage.RegisterDriver(name, driver)
    storage.Drivers[name] = driver
end

function storage.Init(done)
    storage.Ready = false
    local name = HVM.Config.Storage.Backend
    local driver = storage.Drivers[name]
    if not driver then done(false, "Storage driver not installed: " .. tostring(name)) return end
    storage.Driver = driver
    driver.Init(function(ok, err)
        storage.Ready = ok == true
        done(ok, err)
    end)
end

function storage.AddDelta(id, delta, done)
    if not storage.Ready then done(false, "Storage not ready") return end
    if not isstring(id) or #id ~= 17 or not id:match("^%d+$") then done(false, "Invalid SteamID64") return end
    local clean = {}
    for _, field in ipairs(storage.Fields) do
        clean[field] = math.max(0, math.floor(tonumber(delta[field]) or 0))
    end
    storage.Driver.AddDelta(id, clean, done)
end

function storage.Load(id, done)
    if not storage.Ready then done(false, "Storage not ready") return end
    if not isstring(id) or #id ~= 17 or not id:match("^%d+$") then done(false, "Invalid SteamID64") return end
    storage.Driver.Load(id, done)
end
