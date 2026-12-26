local TEAM_HUMANS = HVM.Config.Teams.Humans.ID
local TEAM_MONSTERS = HVM.Config.Teams.Monsters.ID

-- One live pass per decision. Never carry counts across a team/duty change.
-- The optional exclusion applies to occupied slots, not to the total population.
local function population_and_monsters(excludePlayer)
    local population,monsters=0,0
    for _,ply in player.Iterator() do
        if IsValid(ply) then
            local side=ply:Team()
            if not HVM.Teams.IsAdministrativeTeam(side) then population=population+1 end
            if side==TEAM_MONSTERS and ply~=excludePlayer then monsters=monsters+1 end
        end
    end
    return population,monsters
end

function HVM.Teams.GetMonsterCount(excludePlayer)
    local _,monsters=population_and_monsters(excludePlayer)
    return monsters
end

-- Players choosing a side still count. A staff member returning from duty
-- is counted prospectively when revalidating their desired monster slot.
function HVM.Teams.GetGameplayPopulation()
    local population=population_and_monsters()
    return population
end

function HVM.Teams.GetMonsterSlotLimit(playerCount)
    local settings = HVM.Config.MonsterSlots or {}
    local playersPerMonster = tonumber(settings.PlayersPerMonster) or 5
    -- Defensive fallback for an incomplete hot refresh. The config loader
    -- rejects non-positive/non-finite values before publishing a new config.
    if playersPerMonster <= 0 or playersPerMonster ~= playersPerMonster or playersPerMonster == math.huge then
        playersPerMonster = 5
    end
    local connected = tonumber(playerCount) or HVM.Teams.GetGameplayPopulation()
    if connected ~= connected or math.abs(connected) == math.huge then return 0 end
    connected = math.max(0, math.floor(connected))
    if connected < 2 then return 0 end
    -- Nearest integer of N/ratio; always leave at least one human.
    -- Ratio 5: 2-7 players -> 1, 8-12 -> 2, 13-17 -> 3.
    return math.max(1, math.min(connected-1, math.floor(connected/playersPerMonster+0.5)))
end

function HVM.Teams.GetPickerState(forPlayer)
    local population,occupied=population_and_monsters()
    if IsValid(forPlayer) and HVM.Teams.IsAdministrativeTeam(forPlayer:Team()) then population=population+1 end
    local limit = HVM.Teams.GetMonsterSlotLimit(population)
    local available = math.max(0, limit - occupied)

    return {
        MonsterLimit = limit,
        MonsterOccupied = occupied,
        MonsterAvailable = available,
        CanJoinMonsters = available > 0
            or (IsValid(forPlayer) and forPlayer:Team() == TEAM_MONSTERS)
    }
end

function HVM.Teams.ChooseBotTeam()
    local policy = string.lower(tostring(HVM.Config.Teams.BotDefaultTeam or "auto"))
    if policy == "humans" then return TEAM_HUMANS end
    if HVM.Round and HVM.Round.UsesRoleLottery and HVM.Round.UsesRoleLottery() then return TEAM_HUMANS end

    local population,monsters=population_and_monsters()
    local limit = HVM.Teams.GetMonsterSlotLimit(population)

    -- Team capacity is unlocked by the total connected population, not by
    -- waiting for a fixed number of Humans. As soon as a new slot exists,
    -- auto-assigned bots can occupy it when the rounded ratio opens a slot.
    if (policy == "monsters" or policy == "auto") and monsters < limit then
        return TEAM_MONSTERS
    end

    return TEAM_HUMANS
end

function HVM.Teams.CanJoin(ply, teamID)
    local config = HVM.Teams.GetConfig(teamID)
    if not config or config.Joinable == false or config.IsAdministrative==true then
        return false, "Неизвестная команда."
    end

    if teamID == TEAM_MONSTERS and not HVM.Teams.GetPickerState(ply).CanJoinMonsters then
        return false, "Свободные места монстров закончились. Выберите людей или дождитесь свободного места."
    end
    return true
end
