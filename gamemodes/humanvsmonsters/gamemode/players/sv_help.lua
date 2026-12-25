util.AddNetworkString("HVM.Onboarding.Help")

-- sv.db PData is keyed by SteamID64 and survives reconnects/map/server
-- restarts. Existing HVM stats distinguish returning players on migration.
-- Network state: 0 = checking, 1 = first visit, 2 = returning/unavailable.
local visitedKey="hvm_onboarding_joined_v1"
local function first_visit(ply)
    if not IsValid(ply) or not ply:IsPlayer() or ply:IsBot() or ply.HVM_OnboardingChecked then return end
    ply.HVM_OnboardingChecked=true
    ply:SetNW2Int("HVM.OnboardingState",0)
    local id=ply:SteamID64()
    if not isstring(id) or #id~=17 or not id:match("^%d+$") then
        ply:SetNW2Int("HVM.OnboardingState",2)
        return
    end
    if ply:GetPData(visitedKey,"")=="1" then
        ply:SetNW2Int("HVM.OnboardingState",2)
        return
    end
    HVM.Storage.Load(id,function(ok,record)
        if not IsValid(ply) or ply:SteamID64()~=id then return end
        -- Do not mistakenly greet returning players on a database failure.
        if not ok or not istable(record) then
            ply:SetNW2Int("HVM.OnboardingState",2)
            return
        end
        local returning=false
        for _,field in ipairs(HVM.Storage.Fields) do
            if (tonumber(record[field]) or 0)>0 then returning=true break end
        end
        local saved=ply:SetPData(visitedKey,"1")
        ply:SetNW2Int("HVM.OnboardingState",saved==true and not returning and 1 or 2)
    end)
end
hook.Add("PlayerInitialSpawn","HVM.Onboarding.FirstVisit",first_visit)

function GM:ShowHelp(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    if HVM.Config.UI.Onboarding.Enabled==false then
        return self.BaseClass.ShowHelp(self,ply)
    end
    if (ply.HVM_NextHelp or 0)>CurTime() then return end
    -- A short server-side anti-spam gate must be shorter than the client
    -- slide (0.32 s by default), so F1 can reverse it in flight.
    ply.HVM_NextHelp = CurTime()+0.1
    net.Start("HVM.Onboarding.Help")
    net.Send(ply)
end
