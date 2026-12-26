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

-- One bounded canonical set for both warnings and actual monster releases.
function HVM.Spawns.GetMonsterPoints(map)
    local points={}
    local function add(point,reserve)
        if #points>=64 or type(point)~="table" or not isvector(point.Pos) or not util.IsInWorld(point.Pos) then return end
        for _,old in ipairs(points) do if old.Pos:DistToSqr(point.Pos)<8*8 then return end end
        points[#points+1]={Pos=point.Pos,Ang=point.Ang,Reserve=reserve==true}
    end
    local configured=map and map.MonsterExits
    if type(configured)=="table" then for _,point in ipairs(configured) do add(point) end end
    if #points==0 then
        for _,point in ipairs(HVM.Spawns.GetConfiguredPoints("monsters") or {}) do add(point) end
    end
    local authored=#points>0
    -- Native spawn entities are advertised as reserve even with authored exits.
    do
        for _,className in ipairs(SPAWN_CLASSES) do
            for _,ent in ipairs(ents.FindByClass(className)) do
                if IsValid(ent) then add({Pos=ent:GetPos(),Ang=ent:GetAngles()},authored) end
            end
        end
    end
    return points,authored
end

function HVM.Spawns.ApplyTeamSpawn(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return false end

    local teamConfig = HVM.Teams.GetConfig(ply:Team())
    if not teamConfig then return false end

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

    HVM.Events.Emit("PlayerSpawnedAtTeamPoint", ply, teamConfig.Key, point)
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

local function build_camera()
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

local function build_origins(camera)
    local origins={}
    if camera.Custom then
        origins[1]=camera.Position
        origins[2]=camera.LookAt
        if camera.Orbit then
            local offset = camera.Position - camera.LookAt
            for i = 0, 7 do
                local angle = math.pi * 2 * (i / 8)
                local rotated = Vector(
                    offset.x * math.cos(angle) - offset.y * math.sin(angle),
                    offset.x * math.sin(angle) + offset.y * math.cos(angle),
                    offset.z
                )
                origins[#origins+1]=camera.LookAt+rotated
            end
        end
        return origins
    end

    local anchor = camera.Anchor
    origins[1]=anchor

    local cameraConfig = HVM.Config.UI.TeamPicker.Camera or {}
    local radius = tonumber(cameraConfig.Radius) or 420
    local height = tonumber(cameraConfig.Height) or 190

    for i = 0, 7 do
        local angle = math.pi * 2 * (i / 8)
        origins[#origins+1]=anchor+Vector(
            math.cos(angle) * radius,
            math.sin(angle) * radius,
            height
        )
    end
    return origins
end

-- Map spawn anchors and orbit points do not change per player/network update.
-- Invalidate after map entity creation/cleanup or configuration reload.
local cached
local function get_camera_cache()
    local map=get_map_key()
    local config=HVM.Config
    local cameraConfig=config.UI.TeamPicker.Camera or {}
    local spawnMap=get_spawn_map_config()
    local mapConfig=get_map_config()
    local custom=istable(mapConfig) and istable(mapConfig.TeamPickerCamera) and mapConfig.TeamPickerCamera
    local position,lookAt=custom and custom.Position,custom and custom.LookAt
    local anchor=istable(spawnMap) and spawnMap.CameraAnchor
    if not cached or cached.map~=map or cached.config~=config or cached.radius~=cameraConfig.Radius
        or cached.height~=cameraConfig.Height or cached.custom~=custom or cached.position~=position
        or cached.lookAt~=lookAt or cached.orbit~=(custom and custom.Orbit)
        or cached.fov~=(custom and custom.FOV) or cached.anchor~=anchor then
        local camera=build_camera()
        cached={map=map,config=config,radius=cameraConfig.Radius,height=cameraConfig.Height,
            custom=custom,position=position,lookAt=lookAt,orbit=custom and custom.Orbit,
            fov=custom and custom.FOV,anchor=anchor,camera=camera,origins=build_origins(camera)}
    end
    return cached
end
local function invalidate_camera() cached=nil end
hook.Add("InitPostEntity","HVM.Spawns.PickerCamera",invalidate_camera)
hook.Add("PostCleanupMap","HVM.Spawns.PickerCamera",invalidate_camera)

function HVM.Spawns.GetTeamPickerCamera()
    return get_camera_cache().camera
end

function GM:SetupPlayerVisibility(ply, viewEntity)
    local baseSetupPlayerVisibility = self.BaseClass.SetupPlayerVisibility
    if isfunction(baseSetupPlayerVisibility) then
        baseSetupPlayerVisibility(self, ply, viewEntity)
    end
    if not IsValid(ply) or ply.HVM_TeamPickerOpen ~= true or ply.HVM_PickerCamera~=true then return end
    for _,origin in ipairs(get_camera_cache().origins) do AddOriginToPVS(origin) end
end
