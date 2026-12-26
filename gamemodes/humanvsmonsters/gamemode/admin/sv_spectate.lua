-- Server-authoritative observation overlay. This does NOT change camera,
-- observer mode, position, team, transmit state or PVS. Only a permitted
-- on-duty or extended-access staff member receives a bounded, private snapshot.
if not SERVER then return end
local overlay=HVM.AdminSpectate
local duty=HVM.AdminDuty
local SNAPSHOT=overlay.SnapshotNet
local config=overlay.Config
local number=overlay.Number
util.AddNetworkString(SNAPSHOT)
local function clean(value,max)
    value=tostring(value or ""):gsub("[%z\1-\31\127]"," ")
    if #value<=max then return value end
    local cut=max
    while cut>0 and value:byte(cut+1) and value:byte(cut+1)>=128 and value:byte(cut+1)<192 do cut=cut-1 end
    return value:sub(1,cut)
end
local function permitted(ply)
    return duty and duty.CanUseAdminSpectate(ply,overlay.LegacyPermission) or false
end
overlay.CanUse=permitted

local function clear_packet(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    net.Start(SNAPSHOT)
    net.WriteBool(false)
    net.Send(ply)
end
-- Explicit enable is needed after reload, instead of carrying privileged
-- viewing state between policy/module revisions.
for ply in pairs(overlay.Viewers or {}) do clear_packet(ply) end
overlay.Viewers={}
local viewers=overlay.Viewers

function overlay.Disable(ply)
    if ply==nil then return end
    viewers[ply]=nil
    -- Duty Enter/Exit call this explicitly even if no server viewer remains.
    -- The packet contains only false and clears any stale client overlay.
    clear_packet(ply)
end
local function active(ply)
    return permitted(ply) and viewers[ply]~=nil and viewers[ply]==ply:UserID()
end

local function finite_vector(v)
    return isvector(v) and v.x==v.x and v.y==v.y and v.z==v.z
        and math.abs(v.x)<1000000 and math.abs(v.y)<1000000 and math.abs(v.z)<1000000
end
local function entity_index(ent)
    local id=ent:EntIndex()
    if type(id)~="number" or id<1 or id>65535 then return end
    return id
end
local function hidden_owner(ply)
    return type(ply.sam_get_nwvar)=="function" and ply:sam_get_nwvar("cloaked",false)==true
end
local function stat(value)
    local n=tonumber(value)
    if not n or n~=n then return 0 end
    return math.floor(math.max(0,math.min(65535,n)))
end
local function target_snapshot(ply)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive()
        or ply.HVM_PendingSelection or hidden_owner(ply) then return end
    local teamID=ply:Team()
    local side=HVM.Teams.GetConfig(teamID)
    if not side or teamID<1 or teamID>255 then return end
    local administrative=HVM.Teams.IsAdministrativeTeam(teamID)
    if administrative then
        if not duty.IsAuthorizedDuty(ply) then return end
    elseif not HVM.Teams.IsPlayableTeam(teamID) then return end

    local class=HVM.Classes.Get(ply.HVM_ClassID)
    if class and class.Team~=teamID then class=nil end
    local body=HVM.Monsters.GetBody(ply)
    local managed=IsValid(body) and body~=ply
    if managed then
        local session=ply.HVM_BodySession
        if not session or not session.linked or session.body~=body or session.dying or body.HVM_BodyOwner~=ply then return end
    elseif class and (class.EntityClass or (class.Backend and class.Backend~="player")) then
        -- Never advertise a temporarily unlinked possessed-player proxy.
        return
    else body=ply end
    if not IsValid(body) or body:GetNoDraw() or (body.IsMarkedForDeletion and body:IsMarkedForDeletion())
        or body:Health()<=0 then return end
    local ownerIndex,bodyIndex=entity_index(ply),entity_index(body)
    local uid=ply:UserID()
    if not ownerIndex or not bodyIndex or not uid or uid<1 or uid>4294967295 then return end
    local pos=body:GetPos()
    local mins,maxs=body:WorldSpaceAABB()
    if not finite_vector(pos) or not finite_vector(mins) or not finite_vector(maxs) then return end
    local label=Vector((mins.x+maxs.x)/2,(mins.y+maxs.y)/2,maxs.z+10)
    local eyes=body.EyePos and body:EyePos() or label
    if not finite_vector(eyes) then eyes=label end
    -- For VJ/DrG possession the owner supplies the same aim direction used by
    -- the controlling input; the ray originates on the actual controlled body.
    local aim=ply:GetAimVector()
    if not finite_vector(aim) or aim:LengthSqr()<0.0001 then aim=body:GetForward() end
    if not finite_vector(aim) then aim=Vector(0,0,0) end
    local endpoint=eyes+aim:GetNormalized()*160
    if not finite_vector(endpoint) then endpoint=eyes end
    return {
        owner=ownerIndex,body=bodyIndex,uid=uid,managed=managed,team=teamID,
        name=clean(ply:Nick(),128),role=class and clean(class.Name,128) or "",
        side=clean(side.Name,64),steamid=clean(ply:SteamID(),32),
        rank=clean(type(ply.sam_getrank)=="function" and ply:sam_getrank() or ply:GetUserGroup(),64),
        staff=ply:IsAdmin(),hp=stat(body:Health()),
        -- Both health and administrative armor belong to the actual body.
        armor=managed and stat(math.ceil(HVM.Monsters.GetManagedArmor(ply,body))) or stat(ply:Armor()),
        pos=pos,label=label,eyes=eyes,gaze=endpoint
    }
end

local function collect()
    local result={}
    for _,ply in ipairs(player.GetAll()) do
        local row=target_snapshot(ply)
        if row then result[#result+1]=row end
    end
    return result
end
local function send_snapshot(ply,candidates)
    if not active(ply) then overlay.Disable(ply);return false end
    local origin
    if HVM.Round and HVM.Round.CanFreeObserve and HVM.Round.CanFreeObserve(ply)
        and TEAM_SPECTATOR~=nil and ply:Team()==TEAM_SPECTATOR then
        origin=ply:EyePos()
    else
        local physical,managed=HVM.Monsters.AdminPhysical(ply)
        if managed and not IsValid(physical) then overlay.Disable(ply);return false end
        origin=IsValid(physical) and physical:GetPos() or ply:GetPos()
    end
    if not finite_vector(origin) then overlay.Disable(ply);return false end
    local rows={}
    local distance=number("MaxDistance",10000,100,50000)
    local maxDist=distance*distance
    local limit=math.floor(number("MaxTargets",64,1,64))
    local id=ply:EntIndex()
    for _, row in ipairs(candidates) do
        if row.owner~=id then
            local dist=origin:DistToSqr(row.pos)
            if dist<=maxDist then rows[#rows+1]={dist=dist,row=row} end
        end
    end
    table.sort(rows,function(a,b)
        if a.dist==b.dist then return a.row.uid<b.row.uid end
        return a.dist<b.dist
    end)
    -- Recheck after collection and immediately before sending. No broadcast,
    -- no networked flag/entity visibility modification, no client request path.
    if not active(ply) then overlay.Disable(ply);return false end
    net.Start(SNAPSHOT)
    net.WriteBool(true)
    local gaze=config().ShowGaze~=false
    net.WriteBool(gaze)
    local count=math.min(limit,#rows)
    net.WriteUInt(count,7)
    for i=1,count do
        local row=rows[i].row
        net.WriteUInt(row.owner,16);net.WriteUInt(row.body,16);net.WriteUInt(row.uid,32)
        net.WriteBool(row.managed);net.WriteUInt(row.team,8)
        net.WriteString(row.name);net.WriteString(row.role);net.WriteString(row.side);net.WriteString(row.steamid)
        net.WriteString(row.rank);net.WriteBool(row.staff);net.WriteUInt(row.hp,16);net.WriteUInt(row.armor,16)
        net.WriteVector(row.label)
        if gaze then net.WriteVector(row.eyes);net.WriteVector(row.gaze) end
    end
    net.Send(ply)
    return true
end
function overlay.Enable(ply)
    if not permitted(ply) then
        if viewers[ply] then overlay.Disable(ply) end
        return false
    end
    viewers[ply]=ply:UserID()
    return send_snapshot(ply,collect())
end
local function prune_viewers()
    for ply in pairs(viewers) do
        if not active(ply) then overlay.Disable(ply) end
    end
end
function overlay.Tick()
    prune_viewers()
    if next(viewers)==nil then return end
    local all=collect()
    for ply in pairs(viewers) do send_snapshot(ply,all) end
end
timer.Create("HVM.AdminSpectate.Snapshot",overlay.UpdateSeconds(),0,overlay.Tick)

HVM.Events.Add("AdminDutyChanged","HVM.AdminSpectate.Duty",function(ply,on)
    if not on and viewers[ply] then overlay.Disable(ply) end
end)
for _, event in ipairs({"PlayerDeath","PlayerSilentDeath","PlayerSpawn"}) do
    hook.Add(event,"HVM.AdminSpectate.Clear",function(ply)
        if viewers[ply] then overlay.Disable(ply) end
    end)
end
hook.Add("PlayerDisconnected","HVM.AdminSpectate.Disconnect",function(ply) viewers[ply]=nil end)
hook.Add("SAM.ChangedPlayerRank","HVM.AdminSpectate.Rank",function(ply)
    if viewers[ply] and not active(ply) then overlay.Disable(ply) end
end)
for _, event in ipairs({"SAM.RankPermissionTaken","SAM.RankPermissionGiven","SAM.ChangedInheritRank",
    "SAM.RemovedRank","SAM.RankNameChanged"}) do
    hook.Add(event,"HVM.AdminSpectate.Policy",prune_viewers)
end

function overlay.Execute(name,ply)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    if name=="spectate" then
        if overlay.Enable(ply) then ply:ChatPrint("Служебное наблюдение включено.")
        else ply:ChatPrint("Наблюдение доступно на дежурстве или с расширенным режимом и правом наблюдения.") end
    else
        overlay.Disable(ply)
        ply:ChatPrint("Служебное наблюдение выключено.")
    end
end
overlay.InstallCommands()
