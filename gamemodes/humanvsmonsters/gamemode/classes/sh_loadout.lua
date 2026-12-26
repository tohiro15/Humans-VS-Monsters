-- Validate choices against server-owned definitions. Locked alternatives are presentation only.
function HVM.Classes.ValidateLoadout(class, choices)
    if choices ~= nil and not istable(choices) then return nil end
    local result = {}
    for index, ability in ipairs(class.Abilities or {}) do
        local selected = choices and choices[index]
        if not selected or selected == "" then selected = ability.ID end
        local allowed = selected == ability.ID
        -- Default loadouts dominate readiness checks. Only inspect alternatives
        -- when the client actually chose a different action.
        if not allowed and not ability.Locked and ability.Options then
            for _, option in ipairs(ability.Options) do
                if option.ID == selected and not option.Locked then
                    allowed = true
                    break
                end
            end
        end
        if not allowed then return nil end
        result[index] = selected
    end
    return result
end

function HVM.Classes.IsAvailable(class)
    return HVM.Monsters.IsAvailable(class)
end
