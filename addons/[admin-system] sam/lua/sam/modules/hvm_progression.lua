if SAM_LOADED then return end
-- HVM: account progress moderation. Native SAM owns authentication,
-- parsed target selection, immunity, permission and command audit logs.
local command=sam.command
local definitions={
    {Name="addxp",Permission="hvm_add_xp",Kind="xp",Direction=1,Max=2147483647,Help="Добавить игроку опыт."},
    {Name="removexp",Permission="hvm_remove_xp",Kind="xp",Direction=-1,Max=2147483647,Help="Убавить опыт игрока."},
    {Name="addlevel",Permission="hvm_add_level",Kind="level",Direction=1,Max=100,Help="Повысить уровень игрока с сохранением доли прогресса."},
    {Name="removelevel",Permission="hvm_remove_level",Kind="level",Direction=-1,Max=100,Help="Понизить уровень игрока с сохранением доли прогресса."}
}
local function message(ply,text,data)
    if ply~=nil and sam.player and isfunction(sam.player.send_message) then
        sam.player.send_message(ply,text,data)
    elseif IsValid(ply) then ply:ChatPrint(text)
    else print("[HVM] "..text) end
end
local function execute(ply,entry,targets,amount)
    local stats=HVM and HVM.Stats
    if not stats or not stats.AdjustXP then message(ply,"Система прогресса HVM недоступна.");return end
    if type(amount)~="number" or amount~=amount or amount%1~=0 or amount<1 or amount>entry.Max then
        message(ply,"Недопустимое количество.");return
    end
    for _,target in ipairs(targets or {}) do
        if IsValid(target) and target:IsPlayer() then
            if target:IsBot() then
                message(ply,"Нельзя изменить прогресс бота {T}: у ботов нет сохраняемого профиля.",{T={target,admin=ply}})
            else
                local ok,result,changed,durable,receipt=stats.AdjustXP(target,entry.Kind,entry.Direction*amount)
                local delivered=ok and changed and receipt and HVM.Chat and HVM.Chat.ProgressionNotice
                    and HVM.Chat.ProgressionNotice(ply,target,receipt)
                if delivered then
                    if not durable then message(ply,"Изменение ожидает сохранения. Не повторяйте команду.") end
                elseif ok and changed then
                    -- Initialization fallback: private actor/target only,
                    -- never claim a successful disk commit or broadcast.
                    local normal=receipt and receipt.Kind=="xp" and string.format("Опыт изменён: %+.0f XP.",receipt.Delta)
                        or receipt and string.format("Уровень изменён: %d → %d.",receipt.BeforeLevel,receipt.AfterLevel)
                        or "Прогресс изменён."
                    message(ply,normal)
                    if target~=ply then message(target,normal) end
                    if not durable then message(ply,"Изменение ожидает сохранения. Не повторяйте команду.") end
                else message(ply,result or "Изменение не выполнено.") end
            end
        else message(ply,"Цель не имеет сохраняемого профиля.") end
    end
end
for _,definition in ipairs(definitions) do
    local entry=definition
    command.new(entry.Name)
        :SetCategory("Система уровня")
        :SetPermission(entry.Permission,"superadmin")
        :AddArg("player")
        :AddArg("number",{hint="amount",min=1,max=entry.Max,round=true})
        :Help(entry.Help)
        :OnExecute(function(ply,targets,amount) execute(ply,entry,targets,amount) end)
        :End()
end
