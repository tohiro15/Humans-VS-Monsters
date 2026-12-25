-- C for a user without the dedicated SAM permission is a transparent
-- world-clicker, never a partially hidden native administrative menu.
local access=HVM.Access
HVM.ContextMenu=HVM.ContextMenu or {}
local state=HVM.ContextMenu

local function close_interaction()
    if not IsValid(state.Interaction) then return end
    if RememberCursorPosition then RememberCursorPosition() end
    CloseDermaMenus()
    state.Interaction:Remove()
    state.Interaction=nil
end

local function destroy_native()
    local context=g_ContextMenu
    if not IsValid(context) then return end
    -- The active Q tool may have been temporarily reparented to native C.
    -- Restore it before disposing of the entire menu and its editor windows.
    if context:IsVisible() then
        context:SetHangOpen(false)
        context:Close()
    elseif context.OldParent and context.RestoreControlPanel then
        context:RestoreControlPanel()
    end
    context:Remove()
    g_ContextMenu=nil
end

local function open_interaction()
    local toggle=GetConVar and GetConVar("spawnmenu_toggle")
    if IsValid(state.Interaction) then
        if toggle and toggle:GetBool() then close_interaction() end
        return
    end
    destroy_native()
    if IsValid(g_SpawnMenu) and g_SpawnMenu:IsVisible() then g_SpawnMenu:Close() end
    CloseDermaMenus()
    local panel=vgui.Create("EditablePanel")
    if not IsValid(panel) then return end
    state.Interaction=panel
    panel:SetPos(0,0)
    panel:SetSize(ScrW(),ScrH())
    panel:SetWorldClicker(true)
    panel.Paint=function() end
    panel:MakePopup()
    panel:SetKeyboardInputEnabled(false)
    panel:SetMouseInputEnabled(true)
    panel.OnMousePressed=function(_,code)
        hook.Run("GUIMousePressed",code,gui.ScreenToVector(input.GetCursorPos()))
    end
    panel.OnMouseReleased=function(_,code)
        hook.Run("GUIMouseReleased",code,gui.ScreenToVector(input.GetCursorPos()))
    end
    if RestoreCursorPosition then RestoreCursorPosition() end
end

local function refresh_bar()
    local bar=menubar and menubar.Control
    if not IsValid(bar) then return end
    local parent=bar:GetParent()
    if not IsValid(parent) then return end
    local allowed
    if parent==g_ContextMenu then allowed=access.HasContextMenu(LocalPlayer())
    elseif parent==g_SpawnMenu then allowed=access.HasQMenuUtilities(LocalPlayer())
    else return end
    if not allowed then
        for _,dropdown in pairs(bar.Menus or {}) do
            if IsValid(dropdown) then dropdown:SetVisible(false) end
        end
    end
    local visible=allowed and parent:IsVisible()
    if bar:IsVisible()~=visible then bar:SetVisible(visible) end
    bar:SetMouseInputEnabled(visible)
end

local function refresh()
    local ply=LocalPlayer()
    if not IsValid(ply) then return end
    local full=access.HasContextMenu(ply)
    if state.Full~=full then
        CloseDermaMenus()
        state.Full=full
    end
    if full then
        close_interaction()
        if not IsValid(g_ContextMenu) and CreateContextMenu then CreateContextMenu() end
    else
        destroy_native()
        if IsValid(state.Interaction) then
            if state.Interaction:GetWide()~=ScrW() or state.Interaction:GetTall()~=ScrH() then
                state.Interaction:SetSize(ScrW(),ScrH())
            end
        end
    end
    refresh_bar()
end

hook.Add("ContextMenuEnabled","HVM.ContextMenu.Enabled",function()
    if not access.HasContextMenu(LocalPlayer()) then return false end
end)
hook.Add("ContextMenuOpen","HVM.ContextMenu.Interaction",function()
    if access.HasContextMenu(LocalPlayer()) then
        close_interaction()
        if not IsValid(g_ContextMenu) and CreateContextMenu then CreateContextMenu() end
        return
    end
    open_interaction()
    return false -- prevent Sandbox from opening the full native menu
end)
hook.Add("ContextMenuShowTool","HVM.ContextMenu.Tool",function()
    if not access.HasContextMenu(LocalPlayer()) then return false end
end)
hook.Add("ContextMenuClosed","HVM.ContextMenu.Interaction",close_interaction)
hook.Add("ContextMenuOpened","HVM.ContextMenu.Restrict",refresh)
hook.Add("SpawnMenuOpened","HVM.ContextMenu.Restrict",function()
    close_interaction()
    refresh()
end)
local nextCheck=0
hook.Add("Think","HVM.ContextMenu.Rank",function()
    if RealTime()<nextCheck then return end
    nextCheck=RealTime()+.25
    refresh()
end)

-- Native descriptors with no Filter CanProperty gate must not even appear
-- to ordinary users. Don't mutate the descriptors: admins keep native menus.
local function open_entity(ent,tr)
    local ply=LocalPlayer()
    if access.HasContextMenu(ply) and state.OriginalOpenEntity then
        return state.OriginalOpenEntity(ent,tr)
    end
    if not properties or not properties.List then return end
    local remove=properties.List.remove
    local function allowed()
        return remove and remove.Filter and remove.Action
            and access.CanContextProperty(LocalPlayer(),"remover",ent)
            and properties.CanBeTargeted(ent,LocalPlayer())
            and remove:Filter(ent,LocalPlayer())
    end
    if not allowed() then return end
    local menu=DermaMenu()
    local option=menu:AddOption(remove.MenuLabel or "#remove",function()
        if allowed() then remove:Action(ent,tr) end
    end)
    if remove.MenuIcon then option:SetImage(remove.MenuIcon) end
    menu:Open()
end
local function install()
    if not properties or not properties.OpenEntityMenu then return end
    local existing=properties.OpenEntityMenu
    if existing==open_entity then return end
    if existing~=state.Wrapper then state.OriginalOpenEntity=existing end
    state.Wrapper=open_entity
    properties.OpenEntityMenu=open_entity
end
-- Also apply the policy immediately when Sandbox reparents the shared Q/C bar.
local function install_bar()
    if not menubar or not menubar.ParentTo then return end
    if menubar.ParentTo==state.BarWrapper then return end
    local original=menubar.ParentTo
    state.BarWrapper=function(...)
        local result=original(...)
        refresh_bar()
        return result
    end
    menubar.ParentTo=state.BarWrapper
end
local function install_all()
    install()
    install_bar()
    refresh()
end
install_all()
hook.Add("OnReloaded","HVM.ContextMenu.Install",install_all)
hook.Add("InitPostEntity","HVM.ContextMenu.Install",install_all)

concommand.Add("hvm_contextmenu_status",function()
    local ply=LocalPlayer()
    if not IsValid(ply) then return end
    local registered=sam and sam.permissions and sam.permissions.exists(access.ContextMenuPermission) or false
    local bar=menubar and menubar.Control
    print("[HVM C] loaded=true rank="..tostring(ply:GetUserGroup())
        .." registered="..tostring(registered).." allowed="..tostring(access.HasContextMenu(ply))
        .." native="..tostring(IsValid(g_ContextMenu))
        .." interaction="..tostring(IsValid(state.Interaction))
        .." bar="..tostring(IsValid(bar) and bar:IsVisible() or false))
end)
