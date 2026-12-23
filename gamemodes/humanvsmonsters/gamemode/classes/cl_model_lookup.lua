-- Read-only authoring helpers. No spawning, permissions or server requests.
local function entity_model(name)
    local definition = HVM.Classes.Get(name)
    return HVM.Classes.PreviewModel(definition or {EntityClass=name})
end

local function copy_model(model, source)
    if not isstring(model) or model == "" then
        print("[HVM] Модель не найдена. Создай NPC, наведи на него прицел и введи hvm_model без аргументов.")
        return
    end
    SetClipboardText(model)
    print("[HVM] " .. source .. ": " .. model .. " (путь скопирован)")
end

concommand.Add("hvm_model", function(_, _, args)
    local name = args[1]
    if name and name ~= "" then
        copy_model(entity_model(name), name)
        return
    end
    local ply = LocalPlayer()
    if not IsValid(ply) then return end
    local ent = ply:GetEyeTrace().Entity
    if IsValid(ent) and not ent:IsWorld() then
        copy_model(ent:GetModel(), ent:GetClass())
    else
        print("[HVM] Наведи прицел на NPC/объект или введи hvm_model <EntityClass>.")
    end
end, nil, "Скопировать модель NPC под прицелом или по EntityClass/ID класса HVM.")

hook.Add("SpawnmenuIconMenuOpen", "HVM.Classes.CopyNPCModel", function(context, icon, kind)
    if kind == "model" or not IsValid(icon) or not isfunction(icon.GetSpawnName) then return end
    local name = icon:GetSpawnName()
    if not isstring(name) or name == "" then return end
    local model = entity_model(name)
    if not model then return end
    context:AddOption("Скопировать путь модели HVM", function()
        copy_model(model, name)
    end):SetIcon("icon16/page_copy.png")
end)
