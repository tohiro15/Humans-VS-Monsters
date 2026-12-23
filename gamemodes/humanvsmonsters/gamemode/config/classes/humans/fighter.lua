-- Editable class: model, weapons, abilities and presentation.
return {
    Abilities = {
        {
            Description = "Атака оружием в руках.",
            ID = "shoot",
            Key = "ЛКМ",
            Name = "Стрельба",
            Options = {
                {
                    Description = "",
                    ID = "shoot",
                    Name = "Стрельба",
                },
            },
        },
        {
            Description = "Перезарядить текущее оружие.",
            ID = "reload",
            Key = "R",
            Name = "Перезарядка",
            Options = {
                {
                    Description = "",
                    ID = "reload",
                    Name = "Перезарядка",
                },
            },
        },
        {
            Description = "Будущая способность бойца.",
            ID = "focus",
            Key = "—",
            Locked = true,
            Name = "Концентрация",
            Options = {
                {
                    Description = "",
                    ID = "focus",
                    Name = "Концентрация",
                },
            },
        },
    },
    Ammo = {
        Pistol = 48,
        Buckshot = 32, -- Патроны Source-дробовика; типа Shotgun не существует.
    },
    Art = "hvm/art/fighter.png",
    Backend = "player",
    Category = "humans",
    Description = "Защищайте команду. Пистолет и лом для первых столкновений.",
    Enabled = true,
    ID = "fighter",
    Model = "models/player/barney.mdl",
    Name = "Боец",
    Order = 2,
    Weapons = {
        "weapon_pistol",
        "weapon_shotgun",
        "weapon_crowbar",
        "weapon_fists",
    },
}
