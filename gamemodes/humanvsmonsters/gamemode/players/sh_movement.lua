-- Shared predicted voluntary-jump cap. Prevent accumulated air speed even
-- when the next jump lands/takes off between commands. Ordinary running and
-- vertical velocity are untouched; explicit boosts/no directional input are
-- exempt rather than allowing bunnyhop momentum to raise the limit.
HVM.Movement=HVM.Movement or {}
local active=setmetatable({},{__mode="k"})
-- Future scripted movement abilities may grant a short explicit exemption
-- on both predicted realms before supplying their own horizontal impulse.
function HVM.Movement.AllowImpulse(ply,seconds)
    if not IsValid(ply) then return end
    local state=active[ply] or {}
    active[ply]=state
    state.exemptUntil=CurTime()+math.Clamp(tonumber(seconds) or 0.1,0,1)
end
local function eligible(ply)
    local cfg=HVM.Config.Movement or {}
    if cfg.LimitBunnyhop==false or not IsValid(ply) or not ply:Alive()
        or ply:GetMoveType()~=MOVETYPE_WALK or ply:InVehicle() or ply:WaterLevel()>=2 then return false end
    if not HVM.Teams.IsPlayableTeam(ply:Team()) then return false end
    local class=HVM.Classes.ForPlayer(ply)
    return class and (class.Backend or "player")=="player" and not class.EntityClass
        and not IsValid(HVM.Monsters.GetBody(ply))
end

local function horizontal_speed(v) return math.sqrt(v.x*v.x+v.y*v.y) end
local function limit_for(ply)
    local run=ply:GetRunSpeed()
    if not isnumber(run) or run<=0 then return end
    return run*math.Clamp(tonumber((HVM.Config.Movement or {}).BunnyhopRunMultiplier) or 1.06,1,1.2)
end

local function cap_velocity(ply,mv,state)
    if not state or not state.jumping or not state.hasInput
        or (state.exemptUntil or 0)>CurTime() then return end
    local limit=limit_for(ply)
    if not limit then return end
    local velocity=mv:GetVelocity()
    local speed=horizontal_speed(velocity)
    -- Never derive this limit from incoming velocity: doing so lets the
    -- speed gained in one jump become the cap for the next one.
    if speed>limit+0.01 then
        local scale=limit/speed
        mv:SetVelocity(Vector(velocity.x*scale,velocity.y*scale,velocity.z))
        state.caps=(state.caps or 0)+1
        state.lastBefore=speed
    end
end

hook.Add("SetupMove","HVM.Movement.BunnyhopInput",function(ply,mv,cmd)
    if not eligible(ply) then active[ply]=nil return end
    local state=active[ply] or {}
    active[ply]=state
    local now=CurTime()
    local jump=mv:KeyDown(IN_JUMP) or (cmd and cmd:KeyDown(IN_JUMP))
    -- Scroll-wheel jumps can start on the same command that lands. Arm on
    -- every jump input, not only a previously grounded state. Keep the
    -- sequence armed until the player walks on the ground without jumping.
    if jump then
        state.jumping=true
        state.lastJump=now
    elseif ply:OnGround() and now-(state.lastJump or -math.huge)>0.18 then
        state.jumping=false
    end
    state.hasInput=math.abs(mv:GetForwardSpeed())+math.abs(mv:GetSideSpeed())>0.01
    -- Clamp both sides of engine movement. Old momentum therefore cannot
    -- sneak into the next hop, even if the previous output was overridden.
    cap_velocity(ply,mv,state)
end)

hook.Add("FinishMove","HVM.Movement.BunnyhopCap",function(ply,mv)
    if not eligible(ply) then return end
    cap_velocity(ply,mv,active[ply])
end)

if SERVER then
    -- Optional live measurement, only looking at the requesting player.
    concommand.Add("hvm_bhop_speed",function(ply)
        if not IsValid(ply) or not ply:IsPlayer() then return end
        local state=active[ply] or {}
        local limit=limit_for(ply) or 0
        ply:PrintMessage(HUD_PRINTCONSOLE,string.format(
            "[HVM] Горизонтальная скорость: %.1f | Бег: %.1f | Лимит распрыжки: %.1f | Активен: %s | Ограничений: %d",
            horizontal_speed(ply:GetVelocity()),ply:GetRunSpeed(),limit,state.jumping and "да" or "нет",state.caps or 0))
    end)
end

hook.Add("PlayerDeath","HVM.Movement.ClearJump",function(ply) active[ply]=nil end)
hook.Add("PlayerDisconnected","HVM.Movement.ClearJump",function(ply) active[ply]=nil end)
