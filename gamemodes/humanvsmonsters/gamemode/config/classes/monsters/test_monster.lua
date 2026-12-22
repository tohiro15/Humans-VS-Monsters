-- Шаблон игрового класса без NPC-базы. Скопируйте файл и смените ID.
return {
    ID = "default_monster", -- Уникальный постоянный ID, до 32 символов A–Z, a–z, 0–9 и _.
    Category = "monsters", -- Можно опустить, тогда берётся имя папки.
    Enabled = true,        -- false скрывает карточку и запрещает выбор.
    Order = 1,             -- Меньшее число показывает карточку раньше.

    Name = "Тестовый монстр",
    Description = "Сражайтесь в ближнем бою. ЛКМ и ПКМ наносят удары кулаками.",
    -- Art = "hvm/art/my_monster.png", -- Путь относительно materials/.
    Backend = "player", -- Игрок Sandbox со своей моделью и оружием.
    Model = "models/player/zombie_fast.mdl",
    Weapons = { "weapon_fists" }, -- Имена классов SWEP. Здесь используется штатное оружие.
    ThirdPerson = { Distance = 160, Height = 14, Shoulder = 20 }, -- Уберите для вида от первого лица.

    -- До трёх подсказок в меню и HUD. Удары реализует weapon_fists.
    -- Изменение Key меняет подпись, привязки кнопок остаются у оружия.
    Abilities = {
        { ID = "punch_left", Name = "Левый удар", Key = "ЛКМ", Description = "Удар левой рукой." },
        { ID = "punch_right", Name = "Правый удар", Key = "ПКМ", Description = "Удар правой рукой." },
    },
}
