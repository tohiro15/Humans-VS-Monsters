function GM:GetFallDamage(ply,speed)
    local cfg=HVM.Config.FallDamage or {}
    if cfg.Enabled==false or not IsValid(ply) or (HVM.AdminDuty and HVM.AdminDuty.IsAdministrative(ply)) then return 0 end
    -- The hidden player is only a controller while an NPC is possessed.
    -- Do not duplicate its addon's fall damage on the proxy.
    local session=ply.HVM_BodySession
    if session and IsValid(session.body) then return 0 end
    speed=tonumber(speed)
    if not speed or speed~=speed or speed==math.huge or speed==-math.huge then return 0 end
    local safe=math.max(0,tonumber(cfg.SafeSpeed) or 526.5)
    if speed<=safe then return 0 end
    if cfg.Realistic==false then return math.max(0,tonumber(cfg.StaticDamage) or 10) end
    -- Standard Source speed curve, with the thresholds configurable.
    local lethal=math.max(safe+1,tonumber(cfg.SpeedFor100Damage) or 922.5)
    return (speed-safe)*100/(lethal-safe)
end
