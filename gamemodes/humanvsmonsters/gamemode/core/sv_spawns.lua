-- HumanVsMonsters | Map-specific spawn and team-picker camera manager

if not SERVER then return end

HVM = HVM or {}
HVM.Spawns = HVM.Spawns or {}

local SPAWN_CLASSES = {
    "info_player_start",
    "info_player_combine",
    "info_player_rebel",
    "info_player_teamspawn",
    "gmod_player_start"
}

local function get_map_key()
    return string.lower(game.GetMap() or "")
end

local function get_spawn_map_config()
    local config = HVM.Config
        and HVM.Config.Spawns
        and HVM.Config.Spawns.ByMap

    if not istable(config) then return nil end
    return config[get_map_key()]
end

local function get_map_config()
    local config = HVM.Config
        and HVM.Config.Maps
        and HVM.Config.Maps.ByName

    if not istable(config) then return nil end
    return config[get_map_key()]
end

function HVM.Spawns.GetConfiguredPoints(teamKey)
    local mapConfig = get_spawn_map_config()
    if not istable(mapConfig) then return nil end

    local points = mapConfig[teamKey]
    if not istable(points) or #points == 0 then return nil end
    return points
end

function HVM.Spawns.ApplyTeamSpawn(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return false end

    local teamConfig
    if ply:Team() == HVM.Config.Teams.Humans.ID then
        teamConfig = HVM.Config.Teams.Humans
    elseif ply:Team() == HVM.Config.Teams.Monsters.ID then
        teamConfig = HVM.Config.Teams.Monsters
    else
        return false
    end

    local points = HVM.Spawns.GetConfiguredPoints(teamConfig.Key)

    -- No custom points for this map/team: leave the inherited Sandbox spawn untouched.
    if not points then return false end

    local validPoints = {}
    for _, point in ipairs(points) do
        if istable(point) and isvector(point.Pos) then
            validPoints[#validPoints + 1] = point
        end
    end

    if #validPoints == 0 then
        HVM.Log.Warn(
            "No valid custom spawn points for map " .. game.GetMap()
            .. " / team " .. teamConfig.Key .. "; using default map spawns."
        )
        return false
    end

    local point = table.Random(validPoints)
    ply:SetPos(point.Pos)

    if isangle(point.Ang) then
        ply:SetEyeAngles(point.Ang)
    end

    hook.Run("HVM.PlayerSpawnedAtTeamPoint", ply, teamConfig.Key, point)
    return true
end

function HVM.Spawns.GetCameraAnchor()
    local spawnMapConfig = get_spawn_map_config()
    if istable(spawnMapConfig) and isvector(spawnMapConfig.CameraAnchor) then
        return spawnMapConfig.CameraAnchor
    end

    for _, className in ipairs(SPAWN_CLASSES) do
        local found = ents.FindByClass(className)
        for _, ent in ipairs(found) do
            if IsValid(ent) and ent:IsInWorld() then
                return ent:GetPos() + Vector(0, 0, 64)
            end
        end
    end

    return Vector(0, 0, 160)
end

function HVM.Spawns.GetTeamPickerCamera()
    local mapConfig = get_map_config()
    local camera = istable(mapConfig) and mapConfig.TeamPickerCamera or nil

    if istable(camera) and isvector(camera.Position) and isvector(camera.LookAt) then
        return {
            Custom = true,
            Position = camera.Position,
            LookAt = camera.LookAt,
            Orbit = camera.Orbit == true,
            FOV = tonumber(camera.FOV)
        }
    end

    return {
        Custom = false,
        Anchor = HVM.Spawns.GetCameraAnchor()
    }
end
