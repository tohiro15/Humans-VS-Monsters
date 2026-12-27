-- A controlled NPC's owner is the actual player attacker. Resolve before
-- cleanup and use the same result for the base frag/notice and HVM statistics.
local monsters = HVM.Monsters
local credit = {}
HVM.KillCredit = credit
util.AddNetworkString("HVM.KillFeedLabels")

local function actor_label(actor)
    if isstring(actor) then return actor,actor end
    if not IsValid(actor) then return "","" end
    if not actor:IsPlayer() then return actor:GetClass(),actor:GetClass() end
    local name=actor:Name()
    if actor:Team()==HVM.Constants.Team.MONSTERS then
        local class=HVM.Classes.Get(actor:GetNW2String("HVM.Class",""))
        if class and class.Team==actor:Team() and isstring(class.Name) and class.Name~="" then
            return name,class.Name.." ("..name..")"
        end
    end
    return name,name
end

-- Keep the stock reliable DeathNoticeEvent and its achievements/other addons.
-- Separate metadata precedes that one event, with exact labels captured on the
-- server before either participant can swap class or leave.
function GM:SendDeathNotice(attacker,inflictor,victim,flags)
    -- Native and addon notices may be raised independently of this
    -- gamemode's death hook. A living/downed player is not a casualty.
    if IsValid(victim) and victim:IsPlayer() then
        if victim:Alive() then return end
        local serial=victim.HVM_SpawnSerial or 0
        if victim.HVM_DeathNoticeSentSerial==serial then return end
        victim.HVM_DeathNoticeSentSerial=serial
    end
    local rawA,labelA=actor_label(attacker)
    local rawV,labelV=actor_label(victim)
    if rawA~=labelA or rawV~=labelV then
        net.Start("HVM.KillFeedLabels")
        net.WriteString(rawA)
        net.WriteString(rawV)
        net.WriteString(isstring(inflictor) and inflictor or "")
        net.WriteString(labelA)
        net.WriteString(labelV)
        net.Broadcast()
    end
    return self.BaseClass.SendDeathNotice(self,attacker,inflictor,victim,flags)
end

function credit.Resolve(attacker)
    return (monsters.ResolveDamageOwner and monsters.ResolveDamageOwner(attacker))
        or monsters.ResolvePlayer(attacker) or attacker
end

-- Fallback for a controlled body whose player proxy survived the transferred
-- lethal DamageInfo. Preserve the explicit attacker, not a synthetic suicide.
function credit.ForceSilent(victim,attacker,inflictor)
    if not IsValid(victim) or not victim:Alive() then return end
    victim.HVM_ForcedCredit=true
    victim:KillSilent()
    if not IsValid(victim) or victim:Alive() then
        if IsValid(victim) then victim.HVM_ForcedCredit=nil end
        return
    end
    hook.Run("PlayerDeath",victim,inflictor,attacker)
    victim.HVM_ForcedCredit=nil
end

-- Some installed DrG attacks call DrG_RagdollDeath: KillSilent followed by
-- a single synthetic PlayerDeath with the active NPC as its attacker. That
-- route bypasses the normal DoPlayerDeath frag accounting. The synthetic
-- event has an explicit source; don't guess from recent grabs or proximity.
function GM:DoPlayerDeath(victim, attacker, damage)
    if victim.HVM_RoundInternalDeath then return end
    -- DoPlayerDeath may run before the engine flips Alive() on a real
    -- lethal hit. Reject only a positive-health incapacitated player.
    local rec=HVM.Round and HVM.Round.GetParticipant and HVM.Round.GetParticipant(victim)
    if rec and rec.Status=="downed" and victim:Alive() and victim:Health()>0 then return end
    local grace=HVM.Round and HVM.Round.ConfirmGraceEnvironmentalDeath and HVM.Round.ConfirmGraceEnvironmentalDeath(victim,damage)
    if HVM.Round and HVM.Round.IsDriving and HVM.Round.IsDriving()
        and (not grace and not HVM.Round.IsHuntOpen() and not HVM.Round.IsFinalizing(victim)
            or not HVM.Round.GetParticipant(victim)) then return end
    if victim.HVM_PendingSelection or (HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant(victim)) then return end
    local owner=grace and game.GetWorld() or credit.Resolve(attacker)
    if HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant(owner) then owner=game.GetWorld() end
    local serial=victim.HVM_SpawnSerial or 0
    if victim.HVM_BaseDeathSerial==serial then return end
    victim.HVM_BaseDeathSerial=serial
    self.BaseClass.DoPlayerDeath(self,victim,owner,damage)
end

hook.Add("PlayerSilentDeath","HVM.KillCredit.Silent",function(victim)
    victim.HVM_SilentDeathSerial = victim.HVM_SpawnSerial or 0
    victim.HVM_SilentDeathTime = CurTime()
end)

function GM:PlayerDeath(victim, inflictor, attacker)
    -- Unlike DoPlayerDeath, this callback describes a completed engine
    -- death. Third-party hook.Run calls on a living player must not consume
    -- a death serial or transition their round record.
    if not IsValid(victim) or victim:Alive() or victim.HVM_RoundInternalDeath then return end
    -- Direct addon Kill/KillSilent may bypass DamageInfo. A pending
    -- selection is rolled back by its deferred spawn, not counted as PvP.
    if victim.HVM_PendingSelection then return end
    if HVM.AdminDuty and HVM.AdminDuty.HandleDeath(victim) then return end
    local grace=HVM.Round and HVM.Round.IsGraceEnvironmentalDeath and HVM.Round.IsGraceEnvironmentalDeath(victim)
    local owner=grace and game.GetWorld() or credit.Resolve(attacker)
    if grace then inflictor=owner end
    if HVM.AdminDuty and HVM.AdminDuty.IsNonCombatant(owner) then owner=game.GetWorld() end
    if HVM.Round and HVM.Round.IsDriving and HVM.Round.IsDriving()
        and (not grace and not HVM.Round.IsHuntOpen() and not HVM.Round.IsFinalizing(victim)
            or not HVM.Round.GetParticipant(victim)) then
        HVM.Round.HandleDeath(victim,owner)
        return
    end
    local serial=victim.HVM_SpawnSerial or 0
    if victim.HVM_NoticeSerial==serial then return end
    victim.HVM_NoticeSerial=serial
    local direct=(owner~=attacker or victim.HVM_ForcedCredit)
        and victim.HVM_SilentDeathSerial==serial and victim.HVM_SilentDeathTime==CurTime()
    victim.HVM_SilentDeathSerial=nil
    victim.HVM_SilentDeathTime=nil
    if direct and victim.HVM_BaseDeathSerial~=serial then
        victim.HVM_BaseDeathSerial=serial
        -- KillSilent does not run DoPlayerDeath. Count this one confirmed
        -- synthetic death exactly as the regular base gamemode would.
        victim:AddDeaths(1)
        if IsValid(owner) and owner:IsPlayer() then owner:AddFrags(owner==victim and -1 or 1) end
    end
    local result=self.BaseClass.PlayerDeath(self,victim,inflictor,owner)
    if HVM.Round and HVM.Round.HandleDeath then HVM.Round.HandleDeath(victim,owner) end
    return result
end
