-- Presentation only: original wOS L4D Workshop extension via mounted sequences.
-- No custom lifecycle, bone transforms or weapon/physics changes. If a sequence
-- is not available on the current player model, the native animation wins.
local round=HVM.Round
local HUMAN=HVM.Constants.Team.HUMANS
local KEY="HVM.Round."
local READY=KEY.."DownedAnimationReady"
local cache=setmetatable({}, {__mode="k"})
local function animation_config()
    local rounds=HVM.Config.Rounds or {}
    local down=rounds.Downed or {}
    if rounds.Enabled==true and down.Enabled==true and down.Animation and down.Animation.Enabled==true then
        return down.Animation
    end
end
local function active()
    if SERVER then return round.IsActive and round.IsActive() end
    local state=round.GetState and round.GetState()
    return state and state.Phase=="active"
end
local function pose(ply,velocity)
    local cfg=animation_config()
    if not cfg or not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or ply:Team()~=HUMAN then return end
    local downed=ply:GetNW2Bool(KEY.."Downed",false)
    local reviving=ply:GetNW2Bool(KEY.."Reviving",false)
    if not downed and not reviving then return end -- cheap normal-player path
    if not active() or not ply:GetNW2Bool(KEY.."Participant",false) then return end
    local status=ply:GetNW2String(KEY.."Status","")
    if status~=(downed and "downed" or "alive") then return end
    local duty=HVM.AdminDuty
    if duty and (duty.IsNonCombatant and duty.IsNonCombatant(ply) or duty.IsRestricted and duty.IsRestricted(ply)) then return end
    if ply:InVehicle() or ply:GetMoveType()~=MOVETYPE_WALK or not ply:OnGround() then return end
    if SERVER then
        local authority=round.Downed
        if not authority or not (downed and authority.IsDowned(ply) or not downed and authority.IsReviving(ply)) then return end
    end
    if not downed then return cfg.ReviveSequence,cfg end
    local v=velocity or ply:GetVelocity()
    if v.x*v.x+v.y*v.y>25 then return cfg.CrawlSequence,cfg end
    return cfg.IdleSequence,cfg
end
local function exact_name(ply,id,name)
    if not ply.GetSequenceName then return true end
    local current=ply:GetSequenceName(id)
    return type(current)=="string" and current==name
end
local function valid_name(name)
    return type(name)=="string" and #name>0 and #name<=96 and not name:find("|",1,true)
end
local function lookup(ply,name)
    if not valid_name(name) then return end
    local model=ply:GetModel()
    if not model or model=="" then return end
    local generation=ply.HVM_SpawnSerial or 0
    local entry=cache[ply]
    if not entry or entry.model~=model or entry.generation~=generation then
        entry={model=model,generation=generation,sequences={}}
        cache[ply]=entry
    end
    local now=CurTime()
    local item=entry.sequences[name]
    if item and now<item.expires then
        if item.sequence==nil or exact_name(ply,item.sequence,name) then return item.sequence end
        -- A virtual model remap may reuse an old sequence ID for a different
        -- animation before the positive TTL expires. Resolve again immediately.
    end
    local id=ply:LookupSequence(name)
    local duration=type(id)=="number" and id>=0 and ply:SequenceDuration(id)
    local valid=type(duration)=="number" and duration>0 and duration<math.huge and exact_name(ply,id,name)
    -- Also revalidate hits: DynaBase may rebuild virtual sequence tables on a
    -- late mount without changing the model path. Never cache misses forever.
    if not item then
        -- The normal config has three names. Reset the tiny per-model cache
        -- if runtime configuration ever changes repeatedly.
        local count=0
        for _ in pairs(entry.sequences) do count=count+1 end
        if count>=3 then entry.sequences={} end
    end
    local sequence=valid and id or nil
    entry.sequences[name]={sequence=sequence,expires=now+1}
    return sequence
end
-- Publish the mounted capability set for the model, not the current motion
-- pose. Local prediction can switch idle/crawl without waiting a round trip.
-- A client with extra local assets cannot invent a pose the server cannot use.
local function readiness(ply,value)
    if SERVER and IsValid(ply) and ply:IsPlayer() and ply:GetNW2String(READY,"")~=value then
        ply:SetNW2String(READY,value)
    end
end
-- Both authored floor idle sequences contain only static raw bone channels.
-- Add tiny render-only chest motion to the verified floor pose, not to crawl,
-- revive, or a native fallback. No persistent ManipulateBoneAngles/Position,
-- no networked bones, no animation-cycle reset and no proprietary asset edit.
local breaths=CLIENT and (round._DownedBreathCallbacks or {}) or {}
local function stop_breath(ply)
    if ply==nil then return end
    local entry=breaths[ply]
    if entry and IsValid(ply) and ply.RemoveCallback then ply:RemoveCallback("BuildBonePositions",entry.callback) end
    breaths[ply]=nil
end
if CLIENT then
    -- AutoRefresh removes callbacks closed over the previous implementation.
    for ply in pairs(breaths) do stop_breath(ply) end
    round._DownedBreathCallbacks=breaths
end
local function sync_breath(ply,model,name,cfg,sequence)
    if not CLIENT then return end
    if not cfg or name~=cfg.IdleSequence or sequence==nil or not ply.AddCallback or not ply.RemoveCallback
        or not ply.LookupBone or not ply.GetBoneParent or not ply.GetBoneCount or not ply.GetBoneName or not ply.GetBoneMatrix or not ply.SetBoneMatrix then
        stop_breath(ply);return
    end
    local prior=breaths[ply]
    if prior and prior.model==model and prior.sequence==sequence and prior.name==name then return end
    stop_breath(ply)
    local spine=ply:LookupBone("ValveBiped.Bip01_Spine2")
    if not spine or spine<0 then return end
    local count=math.min(ply:GetBoneCount() or 0,256)
    local bones={}
    for bone=0,count-1 do
        local ancestor=bone
        for _=1,32 do
            if ancestor==spine then
                local boneName=ply:GetBoneName(bone)
                if type(boneName)=="string" and boneName~="__INVALIDBONE__" and boneName~="" then bones[#bones+1]=bone end
                break
            end
            if not ancestor or ancestor<0 or ancestor>=count then break end
            local parent=ply:GetBoneParent(ancestor)
            if parent==ancestor then break end
            ancestor=parent
        end
    end
    if #bones==0 then return end
    local entry={model=model,name=name,sequence=sequence}
    -- This callback runs on a freshly built skeleton. Shift only the upper
    -- body subtree by less than half a Source unit; children move together,
    -- pelvis/legs stay on the ground, bone offsets are never persisted.
    entry.callback=ply:AddCallback("BuildBonePositions",function(ent,numbones)
        if breaths[ent]~=entry or not IsValid(ent) or ent:GetModel()~=entry.model
            or not ent.GetSequence or ent:GetSequence()~=entry.sequence or not exact_name(ent,entry.sequence,entry.name) then return end
        local current,config=pose(ent)
        if not config or current~=entry.name or current~=config.IdleSequence then return end
        local amount=.42*(.5+.5*math.sin(CurTime()*math.pi*2/3.2))
        local lift=Vector(0,0,amount)
        for _,bone in ipairs(bones) do
            -- SetBoneMatrix on an invalid bone is an engine error which Lua
            -- cannot catch. Revalidate against this actual skeleton build.
            local boneName=bone<(numbones or 0) and ent:GetBoneName(bone)
            local matrix=type(boneName)=="string" and boneName~="__INVALIDBONE__" and boneName~="" and ent:GetBoneMatrix(bone)
            if matrix then
                matrix:SetTranslation(matrix:GetTranslation()+lift)
                ent:SetBoneMatrix(bone,matrix)
            end
        end
    end)
    if entry.callback~=nil then breaths[ply]=entry end
end
local function clear(ply)
    cache[ply]=nil
    readiness(ply,"")
    stop_breath(ply)
end
hook.Add("CalcMainActivity","HVM.Round.DownedAnimation",function(ply,velocity)
    local name,cfg=pose(ply,velocity)
    if not cfg then readiness(ply,"");stop_breath(ply);return end
    local model=ply:GetModel()
    if type(model)~="string" or model=="" or model:find("|",1,true) then readiness(ply,"");stop_breath(ply);return end
    local sequence
    if SERVER then
        local idle,crawl,revive=lookup(ply,cfg.IdleSequence),lookup(ply,cfg.CrawlSequence),lookup(ply,cfg.ReviveSequence)
        local token=""
        if idle~=nil or crawl~=nil or revive~=nil then
            token=model.."|"..(idle~=nil and cfg.IdleSequence or "").."|"..(crawl~=nil and cfg.CrawlSequence or "").."|"..(revive~=nil and cfg.ReviveSequence or "")
        end
        readiness(ply,token)
        if name==cfg.IdleSequence then sequence=idle
        elseif name==cfg.CrawlSequence then sequence=crawl
        elseif name==cfg.ReviveSequence then sequence=revive end
    elseif valid_name(name) then
        local readyModel,idle,crawl,revive=ply:GetNW2String(READY,""):match("^([^|]+)|([^|]*)|([^|]*)|([^|]*)$")
        if readyModel~=model or (name~=idle and name~=crawl and name~=revive) then stop_breath(ply);return end
        sequence=lookup(ply,name)
    end
    sync_breath(ply,model,name,cfg,sequence)
    if sequence~=nil then return ACT_INVALID or -1,sequence end
end)
hook.Add("EntityRemoved","HVM.Round.DownedAnimationCache",function(ent) cache[ent]=nil;stop_breath(ent) end)
if CLIENT then
    -- A dead/dormant entity need not receive another CalcMainActivity call.
    -- Only inspect registered breathing entities, never the whole roster.
    hook.Add("Think","HVM.Round.DownedBreathCleanup",function()
        for ply,entry in pairs(breaths) do
            local name,cfg=pose(ply)
            if not cfg or name~=cfg.IdleSequence or name~=entry.name or ply:GetModel()~=entry.model then stop_breath(ply) end
        end
    end)
    hook.Add("ShutDown","HVM.Round.DownedBreathCleanup",function() for ply in pairs(breaths) do stop_breath(ply) end end)
end
if SERVER then
    hook.Add("PlayerDeath","HVM.Round.DownedAnimationCache",clear)
    hook.Add("PlayerSpawn","HVM.Round.DownedAnimationCache",clear)
end
