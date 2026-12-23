-- Editable class: model, weapons, abilities and presentation.
return {
    Abilities = {
        {
            Description = "Превращайте подручные предметы в укрытия и баррикады. Откройте меню на Q, установите пропы и соедините их доступными инструментами. Удачно перекрытый проход даёт команде время перегруппироваться.",
            ID = "build",
            Key = "Q",
            Name = "Строительство",
            Options = {
                {
                    Description = "",
                    ID = "build",
                    Name = "Строительство",
                },
            },
        },
        {
            Description = "Даже крепкое укрытие нуждается в уходе после столкновения с монстром. Восстановление прочности повреждённых построек пока недоступно.",
            ID = "repair",
            Key = "—",
            Locked = true,
            Name = "Ремонт",
            Options = {
                {
                    Description = "",
                    ID = "repair",
                    Name = "Ремонт",
                },
            },
        },
        {
            Description = "Дополнительная защита для укрытий, которым предстоит принять следующий натиск. Усиление построек пока недоступно.",
            ID = "fortify",
            Key = "—",
            Locked = true,
            Name = "Укрепление",
            Options = {
                {
                    Description = "",
                    ID = "fortify",
                    Name = "Укрепление",
                },
            },
        },
    },
    Art = "hvm/art/builder.png",
    Backend = "player",
    CanBuild = true,
    Category = "humans",
    Description = "Это немолодой мужчина в плотной синей куртке, тёмной вязаной шапке и простой рабочей одежде. Заметные усы и суровое выражение лица придают ему вид человека, привыкшего решать проблемы своими руками. В заброшенном помещении он первым замечает, чем можно перекрыть дверь и где устроить укрытие. Его место — рядом с командой: собирать баррикады из доступных предметов и превращать пустые комнаты в оборонительные позиции.",
    Enabled = true,
    ID = "builder",
    Model = "models/player/odessa.mdl",
    Name = "Строитель",
    StartHint = "Открой меню предметов и подготовь первое укрытие для команды.",
    Order = 1,
    Tools = {
        nocollide = true,
        remover = true,
        rope = true,
        weld = true,
    },
    Weapons = {
        "weapon_fists",
        "weapon_physgun",
        "gmod_tool",
        "weapon_crowbar",
    },
}
