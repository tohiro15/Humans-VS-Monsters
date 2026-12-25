HVM.Access = HVM.Access or {}
local access, config = HVM.Access, HVM.Config.QMenu
access.SpawnMenuPermission = "hvm_spawnmenu"
access.ContextMenuPermission = "hvm_contextmenu"

if sam and sam.hvm_register_permissions then
    sam.hvm_register_permissions(config.Defaults)
    -- SAM keeps its initial registration function on AutoRefresh.
    -- Correct only the HVM permission's category, not any rank grants.
    if sam.permissions and sam.permissions.get and sam.permissions.get_index then
        local index=sam.permissions.get_index("hvm_suicide")
        local data=index and sam.permissions.get()[index]
        if data and data.category~="Other" then
            sam.permissions.add("hvm_suicide","Other",data.rank)
        end
    end
end

-- SAM modules may have initialized before HVM, and their SAM_LOADED guard
-- prevents redefining registration during Lua refresh. Register the new
-- permission here as well, without touching already assigned rank values.
if sam and sam.permissions and sam.permissions.exists and sam.permissions.add
    and not sam.permissions.exists(access.ContextMenuPermission) then
    sam.permissions.add(access.ContextMenuPermission,"Other","admin")
end

local function allowed(ply, permission, default)
    if not IsValid(ply) or not ply:IsPlayer() then return false end
    if not sam then return default == "user" or ply:IsAdmin() end
    return sam.permissions and sam.permissions.exists(permission)
        and isfunction(ply.HasPermission) and ply:HasPermission(permission) == true
end

function access.HasSpawnMenuOverride(ply)
    return allowed(ply, access.SpawnMenuPermission)
end

function access.HasSection(ply, key)
    return allowed(ply, "hvm_qmenu_" .. key, config.Defaults[key])
end

function access.HasContextMenu(ply)
    return allowed(ply,access.ContextMenuPermission)
end

function access.HasQMenuUtilities(ply)
    return access.HasSpawnMenuOverride(ply) and access.HasSection(ply,"utilities")
end

function access.CanSuicide(ply)
    return allowed(ply, "hvm_suicide")
end

function access.ModelKey(model)
    return isstring(model) and model:lower():gsub("\\", "/") or nil
end
local function blocked_set(entries, normalize)
    local result={}
    for _, value in ipairs(entries or {}) do
        assert(isstring(value), "HVM: blacklist entries must be quoted strings")
        result[normalize(value)]=true
    end
    return result
end
local blockedModels=blocked_set(config.BlockedModels,access.ModelKey)
local blockedTools=blocked_set(config.BlockedTools,function(value) return value:lower() end)

function access.IsModelBlocked(ply,model)
    return blockedModels[access.ModelKey(model)] == true and not access.HasSection(ply,"bypass_blacklist")
end
function access.IsToolBlocked(ply,tool)
    return isstring(tool) and blockedTools[tool:lower()] == true and not access.HasSection(ply,"bypass_blacklist")
end

-- Read the shipped lists separately in each realm. Never trust a client's edited lists.
access.Spawnlists = {}
local models = {}
for _, name in ipairs(config.Lists) do
    local text = file.Read("settings/spawnlist_default/" .. name, "GAME")
    local data = text and util.KeyValuesToTable(text)
    if istable(data) and istable(data.contents) then
        local entries = {}
        for index, item in pairs(data.contents) do
            if istable(item) and item.type == "model" and isstring(item.model) then
                models[access.ModelKey(item.model)] = true
                entries[index] = item
            end
        end
        data.contents = entries
        access.Spawnlists[#access.Spawnlists + 1] = data
    else
        ErrorNoHalt("[HVM] Missing or invalid spawnlist: " .. name .. "\n")
    end
end

function access.CanSpawnModel(ply, model)
    if access.IsModelBlocked(ply,model) then return false end
    return access.HasSection(ply, "spawnlists") and (
        access.HasSection(ply, "all_spawnlists") or access.HasSection(ply, "browser")
        or models[access.ModelKey(model)] == true)
end
