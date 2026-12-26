if SAM_LOADED then return end

-- HVM: native SAM Utility commands (registered in both realms).
-- Only the server driver may finish rounds; SAM owns permission checking.
local command=sam.command
local definitions={
    {Name="endround",Permission="hvm_end_round",Method="AdminEndRound",Help="Завершить текущую охоту и показать итоги раунда."},
    {Name="endmatch",Permission="hvm_end_match",Method="AdminEndMatch",Help="Завершить матч, показать итоговый счёт и запустить голосование за карту."}
}
local function execute(ply,definition)
    local round=HVM and HVM.Round
    local method=round and round[definition.Method]
    local ok,message
    if not method then message="Система раундов HVM недоступна."
    else ok,message=method() end
    if IsValid(ply) then ply:ChatPrint(message or "Команда не выполнена.")
    elseif message then print("[HVM] "..message) end
end
for _,definition in ipairs(definitions) do
    local entry=definition
    command.new(entry.Name)
        :SetCategory("Utility")
        :SetPermission(entry.Permission,"admin")
        :Help(entry.Help)
        :OnExecute(function(ply) execute(ply,entry) end)
        :End()
end
