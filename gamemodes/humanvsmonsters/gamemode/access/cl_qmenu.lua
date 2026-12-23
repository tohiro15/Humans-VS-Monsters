if not CLIENT then return end
-- Filter views, not the user's saved spawnlists or the original tab registries.
HVM.QMenu = HVM.QMenu or {}
local menu, access, config = HVM.QMenu, HVM.Access, HVM.Config.QMenu
if not spawnmenu then return end
menu.OriginalCreationTabs = menu.OriginalCreationTabs or spawnmenu.GetCreationTabs
menu.OriginalTools = menu.OriginalTools or spawnmenu.GetTools
menu.OriginalContentType = menu.OriginalContentType or spawnmenu.GetContentType

local function create_model(parent,item,...)
    if item and access.IsModelBlocked(LocalPlayer(),item.model) then return end
    return menu.OriginalContentType("model")(parent,item,...)
end
function spawnmenu.GetContentType(kind)
    if kind=="model" then return create_model end
    return menu.OriginalContentType(kind)
end

hook.Add("SpawnmenuIconMenuOpen","HVM.QMenu.CopyModelRule",function(context,icon,kind)
    if kind~="model" or not IsValid(icon) or not isfunction(icon.GetModelName) then return end
    local model=access.ModelKey(icon:GetModelName())
    if not model then return end
    context:AddOption("Скопировать строку запрета HVM",function()
        SetClipboardText(string.format("%q,",model))
    end):SetIcon("icon16/page_copy.png")
end)

local function restricted_props()
    local panel = vgui.Create("SpawnmenuContentPanel")
    local tree = panel.ContentNavBar.Tree
    local root = tree:AddNode("#spawnmenu.category.your_spawnlists","icon16/folder.png")
    root:SetExpanded(true)
    for _, data in ipairs(access.Spawnlists) do
        local node = root:AddNode(data.name,data.icon or "icon16/page.png")
        node.DoClick = function(self)
            if not IsValid(self.PropPanel) then
                self.PropPanel=vgui.Create("ContentContainer",panel)
                self.PropPanel:SetVisible(false)
                self.PropPanel.IconList:SetReadOnly(true)
                local create=spawnmenu.GetContentType("model")
                if create then
                    for _, item in SortedPairs(data.contents) do create(self.PropPanel,item) end
                end
            end
            panel:SwitchPanel(self.PropPanel)
        end
        if not panel.HVMFirstNode then panel.HVMFirstNode=node end
    end
    if IsValid(panel.HVMFirstNode) then panel.HVMFirstNode:DoClick() end
    if access.HasSection(LocalPlayer(),"browser") then
        -- Reuse Sandbox's browser providers; do not invoke AddCustomContent,
        -- which would add the player's unrestricted saved lists a second time.
        panel.OldSpawnlists=tree:AddNode("#spawnmenu.category.browse","icon16/cog.png")
        local providers=hook.GetTable().PopulateContent or {}
        for _, name in ipairs({"GameProps","AddonProps"}) do
            if providers[name] then providers[name](panel,tree,panel.OldSpawnlists) end
        end
    end
    return panel
end

function spawnmenu.GetCreationTabs()
    local result, ply = {}, LocalPlayer()
    for name, tab in pairs(menu.OriginalCreationTabs()) do
        local key=config.CreationTabs[name] or "other_tabs"
        if access.HasSection(ply,key) then
            local copy={}
            for field,value in pairs(tab) do copy[field]=value end
            if key=="spawnlists" then
                if not access.HasSection(ply,"all_spawnlists") then copy.Function=restricted_props
                elseif not access.HasSection(ply,"browser") then
                    copy.Function=function()
                        local panel=tab.Function()
                        if IsValid(panel.OldSpawnlists) then panel.OldSpawnlists:Remove() end
                        return panel
                    end
                end
            end
            result[name]=copy
        end
    end
    return result
end

function spawnmenu.GetTools()
    local result,ply={},LocalPlayer()
    for _, tab in ipairs(menu.OriginalTools()) do
        if access.HasSection(ply,config.ToolTabs[tab.Name] or "other_tabs") then
            local copy={}
            for key,value in pairs(tab) do copy[key]=value end
            copy.Items={}
            for _, category in ipairs(tab.Items or {}) do
                local filtered={}
                for key,value in pairs(category) do
                    if not isnumber(key) then filtered[key]=value end
                end
                for _, item in ipairs(category) do
                    if not access.IsToolBlocked(ply,item.ItemName) then filtered[#filtered+1]=item end
                end
                if #filtered>0 then copy.Items[#copy.Items+1]=filtered end
            end
            result[#result+1]=copy
        end
    end
    return result
end

local function signature()
    local parts={}
    for key in SortedPairs(config.Defaults) do
        parts[#parts+1]=key..":"..tostring(access.HasSection(LocalPlayer(),key))
    end
    return table.concat(parts,"|")
end
hook.Add("SpawnMenuCreated","HVM.QMenu.Signature",function() menu.Signature=signature() end)
local nextCheck=0
hook.Add("Think","HVM.QMenu.RankChanges",function()
    if RealTime()<nextCheck or not IsValid(LocalPlayer()) or not IsValid(g_SpawnMenu) then return end
    nextCheck=RealTime()+0.5
    local current=signature()
    if menu.Signature~=current then
        menu.Signature=current
        RunConsoleCommand("spawnmenu_reload")
    end
end)
