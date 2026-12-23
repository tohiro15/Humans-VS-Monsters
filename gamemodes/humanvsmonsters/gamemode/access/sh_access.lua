HVM.Access = HVM.Access or {}
local access, config = HVM.Access, HVM.Config.QMenu
access.SpawnMenuPermission = "hvm_spawnmenu"

if sam and sam.hvm_register_permissions then sam.hvm_register_permissions(config.Defaults) end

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

function access.CanSuicide(ply)
    return allowed(ply, "hvm_suicide")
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
                models[item.model:lower()] = true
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
    return access.HasSection(ply, "spawnlists") and (
        access.HasSection(ply, "all_spawnlists") or access.HasSection(ply, "browser")
        or (isstring(model) and models[model:lower()] == true))
end
