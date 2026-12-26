-- HVM: Безопасный шаблон. Боевые ставки хранятся только в progression.local.lua.
-- Скопируйте этот файл в progression.local.lua на сервере и заполните ставки собственными значениями.
-- Этот файл не посылается клиентам. Без закрытой настройки XP отключён, старые данные сохранены.
return {
    Enabled=false, -- включите после заполнения локального файла
    MaxLevel=100,
    RecordBotRounds=false,
    RewardBotRounds=false,
    LevelCost={}, -- заполните 100 целых положительных цен переходов [1] .. [100]
    MaxActionXPPerRound=0, -- общий предел за действия (не за результат)
    MinActivitySamples=1, -- положительный предел образцов активности
    MatchMinRounds=1, -- минимальное число активных завершённых раундов
    Rewards={
        KillMonster={Rate=0,MaxUnits=0,PerTarget=1},
        KillHuman={Rate=0,MaxUnits=0,PerTarget=1},
        EnemyDamage={Rate=0,MaxUnits=0},
        DamageTaken={Rate=0,MaxUnits=0},
        Revive={Rate=0,MaxUnits=0,PerTarget=1},
        AllyHeal={Rate=0,MaxUnits=0},
        Repair={Rate=0,MaxUnits=0},
        PropFreeze={Rate=0,MaxUnits=0,PerTarget=1},
        PropDestroy={Rate=0,MaxUnits=0,PerTarget=1},
        PropDamage={Rate=0,MaxUnits=0},
        SurvivalSeconds={Rate=0,MaxUnits=0},
        Survived={Rate=0,MaxUnits=0},
        RoundCompleted={Rate=0,MaxUnits=0},
        RoundWon={Rate=0,MaxUnits=0},
        RoundLost={Rate=0,MaxUnits=0},
        RiskSurvived={Rate=0,MaxUnits=0},
        MatchWon={Rate=0,MaxUnits=0},
        MatchLost={Rate=0,MaxUnits=0},
        MatchDrawn={Rate=0,MaxUnits=0},
        Death={Rate=0,MaxUnits=0},
        Downed={Rate=0,MaxUnits=0},
        DownEnemy={Rate=0,MaxUnits=0},
        MonsterRespawn={Rate=0,MaxUnits=0},
    },
}
