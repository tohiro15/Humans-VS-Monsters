util.AddNetworkString("HVM.Onboarding.Help")

function GM:ShowHelp(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return end
    if HVM.Config.UI.Onboarding.Enabled==false then
        return self.BaseClass.ShowHelp(self,ply)
    end
    if (ply.HVM_NextHelp or 0)>CurTime() then return end
    ply.HVM_NextHelp = CurTime()+0.5
    net.Start("HVM.Onboarding.Help")
    net.Send(ply)
end
