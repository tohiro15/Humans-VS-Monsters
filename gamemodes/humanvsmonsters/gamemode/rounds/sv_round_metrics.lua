-- Verified damage/healing only: health deltas, no estimated damage or
-- invented repair credit. Stock medkit remains unchanged outside the match.
local round=HVM.Round
local pending=setmetatable({},{__mode="k"})
local function progression(rec,event,units,key)
    if HVM.Progression and HVM.Progression.Record then HVM.Progression.Record(rec,event,units,key) end
end
function round.RecordDamage(attacker,target,amount)
    if not round.IsHuntOpen() or attacker==target then return end
    local source,victim=round.GetParticipant(attacker),round.GetParticipant(target)
    if not source or not victim or source.Team==victim.Team or source.Status~="alive"
        or round.IsRestricted and round.IsRestricted(attacker) then return end
    amount=tonumber(amount)
    if not amount or amount~=amount or amount<=0 or amount==math.huge then return end
    round.AddStat(attacker,"Damage",amount)
    progression(source,"EnemyDamage",amount,victim.Identity)
    progression(victim,"DamageTaken",amount,source.Identity)
end
function round.CaptureDamage(entity,target,attacker,damage)
    if not round.IsHuntOpen() or not IsValid(entity) or attacker==target
        or (entity==target and target.HVM_RoundBodyDeathTransfer) then return end
    local source,victim=round.GetParticipant(attacker),round.GetParticipant(target)
    if not source or not victim or source.Team==victim.Team or source.Status~="alive" then return end
    local health=tonumber(entity:Health()) or 0
    if health<=0 then return end
    local list=pending[entity]
    local tick=CurTime()
    if not list or list.tick~=tick then list={tick=tick};pending[entity]=list end
    if #list>=8 then table.remove(list,1) end
    local session=target.HVM_BodySession
    if not session or session.body~=entity then session=nil end
    list[#list+1]={damage=damage,health=health,attacker=attacker,target=target,round=source.Round,session=session}
end
local function take_entry(entity,damage,session)
    local list=pending[entity]
    if not list or list.tick~=CurTime() then pending[entity]=nil;return end
    local index
    for i=#list,1,-1 do
        if list[i].damage==damage and (not session or list[i].session==session) then index=i break end
    end
    if not index and #list==1 and (not session or list[1].session==session) then index=1 end
    if not index then return end
    local entry=table.remove(list,index)
    if #list==0 then pending[entity]=nil end
    return entry
end
local function credit_entry(entry,amount)
    local source=round.GetParticipant(entry.attacker)
    if source and source.Round==entry.round then
        round.RecordDamage(entry.attacker,entry.target,math.min(entry.health,math.max(0,amount)))
    end
end
-- Some providers intercept a fatal hit before applying the engine's HP
-- subtraction and remove that actual body instead. Consume only the
-- captured hit's genuine remaining body HP; never use proxy health.
function round.NoteBodyDeath(ply,session,damage)
    if not damage or not session or session.HVM_RoundDeathDamageRecorded then return end
    local entry=take_entry(session.body,damage,session)
    if not entry or entry.target~=ply then return end
    session.HVM_RoundDeathDamageRecorded=true
    credit_entry(entry,entry.health)
end
hook.Add("PostEntityTakeDamage","HVM.Round.ActualDamage",function(entity,damage,took)
    local entry=take_entry(entity,damage)
    if not entry or not took then return end
    local session=entry.session
    if session and session.HVM_RoundDeathDamageRecorded then return end
    if IsValid(entity) then
        local remaining=math.max(0,entity:Health())
        local loss=math.max(0,entry.health-remaining)
        if session and remaining<=0 then session.HVM_RoundDeathDamageRecorded=true end
        credit_entry(entry,loss)
    elseif session and session.dying then
        -- Body removed during this confirmed captured hit.
        session.HVM_RoundDeathDamageRecorded=true
        credit_entry(entry,entry.health)
    end
end)

local function install_medkit(weapon)
    if not IsValid(weapon) or weapon:GetClass()~="weapon_medkit" or type(weapon.DoHeal)~="function" then return end
    local previous=weapon.HVM_RoundMedkitOriginal or weapon.DoHeal
    weapon.HVM_RoundMedkitOriginal=previous
    weapon.DoHeal=function(self,target,...)
        local ply=self:GetOwner()
        if not round.IsDriving() or not round.IsActive() then
            return previous(self,target,...)
        end
        local healer,patient=round.GetParticipant(ply),round.GetParticipant(target)
        if not healer or healer.Team~=HVM.Constants.Team.HUMANS or healer.ClassID~="medic"
            or healer.Status~="alive" or not patient or patient.Team~=healer.Team or patient.Status~="alive"
            or not round.CanInteract(ply) then
            if self.HealFail then self:HealFail(target) end
            return false
        end
        local before=target:Health()
        local result=previous(self,target,...)
        if ply~=target and result==true and IsValid(target) then
            local amount=math.max(0,target:Health()-before)
            round.AddStat(ply,"Healing",amount)
            if amount>0 then progression(healer,"AllyHeal",amount,patient.Identity) end
        end
        return result
    end
end
hook.Add("WeaponEquip","HVM.Round.Medkit",function(weapon) install_medkit(weapon) end)
HVM.Events.Add("PlayerSpawned","HVM.Round.Medkit",function(ply)
    if not IsValid(ply) or not ply.GetWeapons then return end
    for _,weapon in ipairs(ply:GetWeapons() or {}) do install_medkit(weapon) end
end)
-- Existing instances may have been spawned before a partial Lua reload.
for _,ply in ipairs(player.GetAll()) do
    if IsValid(ply) and ply.GetWeapons then for _,weapon in ipairs(ply:GetWeapons() or {}) do install_medkit(weapon) end end
end
