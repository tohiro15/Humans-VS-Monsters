-- Only the server enumerates files. Clients use the same paths even with a
-- different local Lua mount. Each definition must be a plain, shared table.
local classes = HVM.Classes
local root = HVM.LuaRoot .. "config/"
local function read(path)
    if SERVER then AddCSLuaFile(path) end
    local result = include(path)
    assert(result == nil or istable(result), "HVM: config must return a table or be a commented template: " .. path)
    return result
end

-- A side's Key is also its class folder. Keep one editable source of truth.
classes.Categories = {}
for _, side in ipairs(HVM.Teams.List()) do
    if side.IsAdministrative~=true then
        assert(side.Key:match("^[%w_]+$"), "HVM: team Key must be a class folder: " .. side.Key)
        classes.Categories[side.Key] = { Name = side.Name, Team = side.ID }
    end
end
local function register(path)
    local folder = path:match("^([%w_]+)/[%w_%-]+%.lua$")
    local category = classes.Categories[folder]
    assert(category, "HVM: invalid class path: " .. path)
    local definition = read(root .. "classes/" .. path)
    if definition == nil then return false end -- fully commented examples are inactive
    assert(not definition.Category or definition.Category == folder, "HVM: category mismatch: " .. path)
    definition.Category = folder
    definition.Team = category.Team
    definition.Backend = definition.Backend or "player"
    classes.Register(definition.ID, definition)
    return true
end

if SERVER then
    local paths = {}
    for folder in pairs(classes.Categories) do
        assert(folder:match("^[%w_]+$"), "HVM: invalid category: " .. folder)
        local files = file.Find(root .. "classes/" .. folder .. "/*.lua", "LUA")
        for _, name in ipairs(files or {}) do
            paths[#paths + 1] = folder .. "/" .. name
        end
    end
    table.sort(paths)
    local activePaths = {}
    for _, path in ipairs(paths) do
        if register(path) then activePaths[#activePaths+1]=path end
    end
    local manifest = table.concat(activePaths, "\n")
    assert(#manifest <= 60000, "HVM: class paths exceed picker message budget")

    function classes.WriteManifest()
        net.WriteString(manifest)
    end
else
    local loaded
    function classes.ReadManifest()
        local manifest = net.ReadString()
        if loaded == manifest then return end
        assert(not loaded, "HVM: class files changed, reconnect to refresh Lua files")
        for path in manifest:gmatch("[^\n]+") do register(path) end
        loaded = manifest
    end
end
