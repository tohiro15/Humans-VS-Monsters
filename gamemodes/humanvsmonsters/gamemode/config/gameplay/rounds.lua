-- HVM: Раунды выживания (бета). Игровые правила — только сервер; значения
-- карты Round.Duration / Grace имеют приоритет над дефолтами; RoundsPerMap
-- оставлен как legacy fallback, автоматическая серия использует DynamicRounds.
return {
    -- HVM: false отключает матч и возвращает прежний свободный HVM без раундов.
    Enabled=true,
    -- HVM: Автоматический цикл начинается после InitPostEntity (новый запуск
    -- карты); false оставляет только серверный контракт/ручной тест состояния.
    Automatic=true,
    -- HVM: Демо HUD только при Enabled=false, без игрового таймера и очков.
    Preview=false,
    PreviewState={Phase="active",Round=1,Remaining=340,HumanScore=1,MonsterScore=2},

    -- HVM: Минимум готовых участников с человеческим предпочтением; роли
    -- назначаются сервером перед стартом, заранее обе стороны не нужны.
    -- Боты по умолчанию учитываются, чтобы тестировать режим локально.
    MinPlayers=2,
    CountBots=true,
    -- Локальные тесты: бот-монстр сохраняет роль, но его DrG тело управляется AI.
    AutonomousBotMonsters=true,
    -- HVM: Legacy fallback длины серии (1–20). В автоматическом режиме
    -- число раундов рассчитывается по покрытию ротации в DynamicRounds.Min/Max.
    RoundsPerMap=3,
    DynamicRounds={Min=2,Max=6},
    Roles={SelectionSeconds=30,RevealSeconds=3,HumanRevealSeconds=3,ReadyGraceSeconds=8,ReplacementSelectionSeconds=30,RetryBackoffSeconds=5,MaxWait=10,NewPlayerBonus=2,VIPMultiplier=1.15},
    -- HVM: Опасная зона измеряется в метрах от фактического спавна монстра.
    Risk={RadiusMeters=20},
    -- HVM: Длительности фаз (секунды): ожидание готовых участников, фора
    -- людям/логово монстров, охота, итоги. Дефолт 10 минут охоты; карта может
    -- переопределить Duration до 20 минут или иное проверенное значение.
    PhaseSeconds={warmup=15,preparation=20,active=600,finished=15},
    -- HVM: Максимальное ожидание реального тела NPC после серверного спавна.
    SpawnTimeout=6,
    -- HVM: Монстр после смерти возрождается только в охоте через N секунд.
    -- 0 отключает повторное появление до следующего раунда.
    MonsterRespawnSeconds=8,
    -- HVM: Максимальное смещение поиска безопасной точки возле проверенного
    -- автором Pos логова/выхода; никогда не телепортировать в стену или игрока.
    SpawnSearchRadius=256,

    Downed={
        Enabled=true, -- первое летальное получение урона человеком — ранение
        BleedoutSeconds=30, -- время на помощь в секундах
        ReviveSeconds=5, MedicReviveSeconds=3, -- непрерывное удержание E
        ReviveHealth=35, MedicReviveHealth=65, -- HP после подъёма, не выше max
        Range=80, -- дистанция спасения в единицах Source с прямой видимостью
        CrawlSpeed=35, -- скорость ползущего/присевшего персонажа
        -- Необязательные визуальные последовательности из оригинальной Workshop
        -- зависимости 1540221855 (авторство в ASSETS.md). Без неё штатная анимация.
        Animation={Enabled=true,IdleSequence="wos_l4d_idle_incap_pistol",
            CrawlSequence="wos_l4d_incap_crawl",ReviveSequence="wos_l4d_heal_incap_crouching"},
    },
    Vote={
        Seconds=30, -- время выбора из не более трёх иных установленных карт
        AllVotedSeconds=5, -- только сокращение оставшегося времени
        SubmitCooldown=.2, -- серверная защита от слишком частых изменений
        MaxChoices=3,
    },
    -- HVM: Временные очки результата, НЕ XP/награды/покупки. Значения за
    -- действия умножаются на реально подтверждённые единицы (HP, секунды).
    Points={Kill=100,Damage=.3,Healing=.5,Revive=60,Repair=.2,SurvivalSecond=.2},
    HUD={
        WarnSeconds=10, -- финальные секунды подсветить мягким красным пульсом
        TimerPulse=true, ScoreAnimation=true,
        FutureTickSound=false, -- зарезервировано, сейчас звук не проигрывается
    },
}
