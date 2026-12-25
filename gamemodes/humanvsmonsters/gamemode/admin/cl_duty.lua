-- Lightweight duty indicator in place of combat-only HUD.
hook.Add("HUDPaint","HVM.AdminDuty.Indicator",function()
    local ply=LocalPlayer()
    if not HVM.AdminDuty.IsAdministrative(ply) or not ply:Alive()
        or (HVM.TeamPicker and HVM.TeamPicker.IsOpen)
        or (HVM.Scoreboard and IsValid(HVM.Scoreboard.Frame))
        or (gui.IsGameUIVisible and gui.IsGameUIVisible()) then return end
    local theme=HVM.UI.Theme
    local y=ScrH()-72
    local color=Color(251,204,82,235)
    local outline=Color(0,0,0,180)
    local cloak=type(ply.sam_get_nwvar)=="function" and ply:sam_get_nwvar("cloaked",false)==true
    local noclip=ply:GetMoveType()==MOVETYPE_NOCLIP
    local spectate=HVM.AdminSpectate and HVM.AdminSpectate.IsActive and HVM.AdminSpectate.IsActive() or false
    local statuses="Ноуклип: "..(noclip and "вкл." or "выкл.")
        .."  ·  Наблюдение: "..(spectate and "вкл." or "выкл.")
    local commands="!unadmin — в игру"
    local observation=HVM.AdminSpectate
    local spectateConfig=(HVM.Config.Administration or {}).Spectate
    if spectate then
        commands=commands.."  ·  !unspectate — отключить наблюдение"
    elseif observation and spectateConfig and spectateConfig.Enabled==true
        and HVM.AdminDuty.CanEnter(ply)
        and HVM.AdminDuty.HasPermission(ply,observation.Permission or "hvm_admin_spectate")
        and (not observation.LegacyPermission or HVM.AdminDuty.HasPermission(ply,observation.LegacyPermission)) then
        commands=commands.."  ·  !spectate — наблюдать"
    end
    if ply:GetNW2Bool("HVM.AdminBaseConfigured",false) and HVM.AdminDuty.HasPermission(ply,HVM.AdminDuty.BasePermission) then
        commands=commands.."  ·  !adminbase — на базу"
    end
    draw.SimpleTextOutlined("АДМИНИСТРАЦИЯ","HVM.UI.ScoreboardAction",ScrW()/2,y-20,
        color,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER,1,outline)
    -- Clear persistent reminder, no sound and no automatic cloak.
    draw.SimpleTextOutlined(cloak and "СКРЫТЫ · КЛОК ВКЛ." or "ВЫ ВИДИМЫ · КЛОК ВЫКЛ.",
        "HVM.UI.ScoreboardAction",ScrW()/2,y,
        cloak and theme.Muted or Color(255,157,92,245),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER,1,outline)
    draw.SimpleTextOutlined(statuses,"HVM.UI.ScoreboardRole",ScrW()/2,y+21,
        theme.Text,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER,1,outline)
    draw.SimpleTextOutlined(commands,"HVM.UI.ScoreboardRole",ScrW()/2,y+42,
        theme.Muted,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER,1,outline)
end)
