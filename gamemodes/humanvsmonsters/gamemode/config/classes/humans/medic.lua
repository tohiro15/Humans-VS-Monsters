-- Editable class: model, weapons, abilities and presentation.
return {
    Abilities = {
        {
            Description = "Аптечка восстанавливает здоровье союзника.",
            ID = "heal_other",
            Key = "ЛКМ",
            Name = "Помощь",
            Options = {
                {
                    Description = "",
                    ID = "heal_other",
                    Name = "Помощь",
                },
            },
        },
        {
            Description = "Аптечка восстанавливает ваше здоровье.",
            ID = "heal_self",
            Key = "ПКМ",
            Name = "Перевязка",
            Options = {
                {
                    Description = "",
                    ID = "heal_self",
                    Name = "Перевязка",
                },
            },
        },
        {
            Description = "Групповое лечение пока закрыто.",
            ID = "heal_group",
            Key = "—",
            Locked = true,
            Name = "Поддержка",
            Options = {
                {
                    Description = "",
                    ID = "heal_group",
                    Name = "Поддержка",
                },
            },
        },
    },
    Art = "hvm/art/medic.png",
    Backend = "player",
    Category = "humans",
    Description = "Восстанавливайте здоровье союзников штатной аптечкой.",
    Enabled = true,
    ID = "medic",
    Model = "models/player/Group03m/female_02.mdl",
    Name = "Медик",
    Order = 3,
    Weapons = {
        "weapon_fists",
        "weapon_medkit",
    },
}
