-- Health vision belongs to the held medkit, not to the medic profession.
-- Server independently admits the viewer and candidates; client rechecks
-- them before the depth-tested halo render.
HVM.MedkitVision=HVM.MedkitVision or {}
local vision=HVM.MedkitVision
local HUMAN=HVM.Constants.Team.HUMANS
local key="HVM.Round."
vision.Message="HVM.MedkitVision.V1"
local phaseCodes={idle=1,warmup=2,preparation=3,active=4}

local function settings()
    local names=((HVM.Config or {}).UI or {}).PlayerNames or {}
    return type(names.MedkitVision)=="table" and names.MedkitVision or {}
end
local function bounded(name,default,low,high)
    local value=tonumber(settings()[name]) or default
    if value~=value then value=default end
    return math.Clamp(value,low,high)
end
function vision.Range()return bounded("Range",450,64,1000)end
function vision.Limit()return math.floor(bounded("MaxTargets",12,1,16))end
function vision.PhaseCode(state)return phaseCodes[state and state.Phase]end
local function phase_allowed(state)
    if settings().Enabled==false or not state or not vision.PhaseCode(state) then return false end
    if state.Phase=="active" then return CurTime()<state.EndsAt end
    if state.Phase=="preparation" then return state.PrepStage=="grace" and CurTime()<state.EndsAt end
    return true
end
local function human(ply)
    if not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() or ply:Team()~=HUMAN or ply:GetNoDraw() then return false end
    if CLIENT and ply:IsDormant() then return false end
    if type(ply.sam_get_nwvar)=="function" and ply:sam_get_nwvar("cloaked",false)==true then return false end
    local duty=HVM.AdminDuty
    return not (duty and (duty.IsNonCombatant and duty.IsNonCombatant(ply)
        or duty.IsAdministrative and duty.IsAdministrative(ply)
        or duty.IsRestricted and duty.IsRestricted(ply)))
end
function vision.IsTarget(ply,state)
    if not phase_allowed(state) or not human(ply) then return false end
    local requiresRecord=state.Phase=="active" or state.Phase=="preparation"
    if SERVER then
        if ply.HVM_PendingSelection or ply.HVM_LoadoutPending or ply.HVM_RoundRestrictedReturn then return false end
        if requiresRecord then
            local rec=HVM.Round.GetParticipant and HVM.Round.GetParticipant(ply)
            return rec~=nil and rec.Team==HUMAN and rec.Status=="alive"
        end
        return type(ply.HVM_ClassID)=="string" and ply.HVM_ClassID~=""
    end
    if ply:GetNW2Bool(key.."Downed",false) then return false end
    if requiresRecord then
        return ply:GetNW2Bool(key.."Participant",false) and ply:GetNW2String(key.."Status","")=="alive"
    end
    return ply:GetNW2String("HVM.Class","")~=""
end
function vision.IsHolder(ply,state)
    if not vision.IsTarget(ply,state) then return false end
    local weapon=ply:GetActiveWeapon()
    if not IsValid(weapon) or weapon:GetClass()~="weapon_medkit" then return false end
    if SERVER and HVM.Round.CanInteract and not HVM.Round.CanInteract(ply) then return false end
    if CLIENT and HVM.Round.GetClientInputLock and HVM.Round.GetClientInputLock(ply) then return false end
    return true
end
