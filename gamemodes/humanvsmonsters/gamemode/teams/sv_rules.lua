local TEAM_HUMANS = HVM.Config.Teams.Humans.ID
local TEAM_MONSTERS = HVM.Config.Teams.Monsters.ID

function HVM.Teams.GetMonsterCount(excludePlayer)
    local count = 0
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply ~= excludePlayer and ply:Team() == TEAM_MONSTERS then
            count = count + 1
        end
    end
    return count
end

-- Administrative duty neither consumes nor opens gameplay slots. Players
-- still choosing a regular side count, as before; an exiting staff member
-- is counted prospectively when revalidating their desired monster slot.
function HVM.Teams.GetGameplayPopulation()
    local count=0
    for _,ply in ipairs(player.GetAll()) do
        if IsValid(ply) and not HVM.Teams.IsAdministrativeTeam(ply:Team()) then count=count+1 end
    end
    return count
end

function HVM.Teams.GetMonsterSlotLimit(playerCount)
    local settings = HVM.Config.MonsterSlots or {}
    local initial = math.max(1, tonumber(settings.Initial) or 1)
    local playersPerMonster = math.max(1, tonumber(settings.PlayersPerMonster) or 3)
    local connected = math.max(0, tonumber(playerCount) or HVM.Teams.GetGameplayPopulation())

    -- The first slot stays available through (1 + PlayersPerMonster) players.
    -- With PlayersPerMonster = 3:
    --   1-4 connected players => 1 monster slot
    --   5-7 connected players => 2 monster slots
    --   8-10 connected players => 3 monster slots
    -- The fifth connected player is the first player who unlocks slot #2.
    local firstExpansionAt = playersPerMonster + 2
    local playersBeyondFirstExpansion = math.max(0, connected - firstExpansionAt + 1)
    local additionalSlots = math.ceil(playersBeyondFirstExpansion / playersPerMonster)

    return initial + additionalSlots
end

function HVM.Teams.GetPickerState(forPlayer)
    local population=HVM.Teams.GetGameplayPopulation()
    if IsValid(forPlayer) and HVM.Teams.IsAdministrativeTeam(forPlayer:Team()) then population=population+1 end
    local limit = HVM.Teams.GetMonsterSlotLimit(population)
    local occupied = HVM.Teams.GetMonsterCount()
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
    -- Bots fill spare capacity, not slots reserved by real FIFO requests.
    local queue=HVM.Round and HVM.Round.Queue
    if queue and queue.HasWaitingMonster and queue.HasWaitingMonster() then return TEAM_HUMANS end

    local limit = HVM.Teams.GetMonsterSlotLimit()
    local monsters = HVM.Teams.GetMonsterCount()

    -- Team capacity is unlocked by the total connected population, not by
    -- waiting for a fixed number of Humans. As soon as a new slot exists,
    -- auto-assigned bots can occupy it (the fifth connected player opens slot 2).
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
