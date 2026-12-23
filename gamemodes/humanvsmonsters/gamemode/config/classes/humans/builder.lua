-- Editable class: model, weapons, abilities and presentation.
return {
    Abilities = {
        {
            Description = "Открыть доступные пропы и инструменты.",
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
            Description = "Будет доступен после системы HP построек.",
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
            Description = "Улучшения баррикад появятся позже.",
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
    Description = "Создавайте укрытия. Q открывает пропы и инструменты.",
    Enabled = true,
    ID = "builder",
    Model = "models/player/odessa.mdl",
    Name = "Строитель",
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
