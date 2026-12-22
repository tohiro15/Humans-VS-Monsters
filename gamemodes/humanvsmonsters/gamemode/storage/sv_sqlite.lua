-- SQLite-specific SQL stays here. A MySQL driver must use its own escaping.
local fields = HVM.Storage.Fields
local driver = {}
local function query(statement)
    local result = sql.Query(statement)
    if result == false then return false, sql.LastError() end
    return true, result
end

function driver.Init(done)
    local columns = { "steam_id VARCHAR(20) PRIMARY KEY NOT NULL" }
    for _, field in ipairs(fields) do
        columns[#columns + 1] = field .. " INTEGER NOT NULL DEFAULT 0"
    end
    done(query("CREATE TABLE IF NOT EXISTS hvm_player_stats (" .. table.concat(columns, ",") .. ")"))
end

function driver.AddDelta(id, delta, done)
    local ok, err = query("BEGIN")
    if not ok then done(false, err) return end
    local key = sql.SQLStr(id)
    ok, err = query("INSERT OR IGNORE INTO hvm_player_stats (steam_id) VALUES (" .. key .. ")")
    if ok then
        local updates = {}
        for _, field in ipairs(fields) do
            updates[#updates + 1] = field .. "=" .. field .. "+" .. delta[field]
        end
        ok, err = query("UPDATE hvm_player_stats SET " .. table.concat(updates, ",") .. " WHERE steam_id=" .. key)
    end
    if ok then ok, err = query("COMMIT") end
    if not ok then query("ROLLBACK") end
    done(ok, err)
end

function driver.Load(id, done)
    local ok, rows = query("SELECT * FROM hvm_player_stats WHERE steam_id=" .. sql.SQLStr(id))
    if not ok then done(false, rows) return end
    local result = { steam_id = id }
    for _, field in ipairs(fields) do result[field] = tonumber(rows and rows[1] and rows[1][field]) or 0 end
    done(true, result)
end

HVM.Storage.RegisterDriver("sqlite", driver)
