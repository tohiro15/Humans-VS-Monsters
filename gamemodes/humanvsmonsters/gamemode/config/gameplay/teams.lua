-- HVM: Определения игровых сторон и политика автоматического распределения ботов.
-- Стороны и категории классов настраиваются только здесь.
-- Key = имя папки в config/classes/; Humans/Monsters и их ID/Key зарезервированы.
-- Humans.ID=1, Key="humans"; Monsters.ID=2, Key="monsters"; IsAdministrative=false.
-- ID служебной команды настраивается, если уникален и не совпадает с зарезервированными.
return {
    -- HVM: auto заполняет доступные места монстров, затем людей; можно указать ключ стороны.
    BotDefaultTeam = "auto",
    -- HVM: Определение стороны людей.
    Humans = {
        -- HVM: Основной цвет стороны RGBA (каналы 0…255).
        Color = Color(70, 145, 235, 255),
        -- HVM: Резервный класс оружия.
        DefaultWeapon = "weapon_fists",
        -- HVM: Зарезервированный ID стороны. Не изменяется настройкой.
        ID = 1,
        -- HVM: Разрешить выбор данной стороны.
        Joinable = true,
        -- HVM: false — игровая сторона; true исключает из меню выбора/баланса/раунда.
        IsAdministrative = false,
        -- HVM: Технический ключ стороны и имя папки classes/<Key>/.
        Key = "humans",
        -- HVM: Резервная игроковая модель, относительный путь models/.
        Model = "models/player/Group01/male_04.mdl",
        -- HVM: Название стороны для игрока.
        Name = "Люди",
        -- HVM: Общая подсказка цели (если класс не переопределяет StartHint).
        Objective = "Выжить. Держитесь вместе и защищайте друг друга.",
        -- HVM: Цвет текста стороны RGBA.
        TextColor = Color(165, 205, 255, 255),
        -- HVM: Сторона без лимита мест; для монстров должен действовать расчёт слотов.
        Unlimited = true,
    },
    -- HVM: Определение стороны монстров.
    Monsters = {
        -- HVM: Основной цвет стороны RGBA (каналы 0…255).
        Color = Color(225, 85, 65, 255),
        -- HVM: Резервный класс оружия.
        DefaultWeapon = "weapon_fists",
        -- HVM: Зарезервированный ID стороны. Не изменяется настройкой.
        ID = 2,
        -- HVM: Разрешить выбор данной стороны.
        Joinable = true,
        -- HVM: false — игровая сторона; true исключает из меню выбора/баланса/раунда.
        IsAdministrative = false,
        -- HVM: Технический ключ стороны и имя папки classes/<Key>/.
        Key = "monsters",
        -- HVM: Резервная игроковая модель, относительный путь models/.
        Model = "models/player/zombie_fast.mdl",
        -- HVM: Название стороны для игрока.
        Name = "Монстры",
        -- HVM: Общая подсказка цели (если класс не переопределяет StartHint).
        Objective = "Уничтожить всех людей. Найдите и сломите их оборону.",
        -- HVM: Цвет текста стороны RGBA.
        TextColor = Color(255, 175, 155, 255),
        -- HVM: Сторона без лимита мест; для монстров должен действовать расчёт слотов.
        Unlimited = false,
    },
    -- HVM: Служебная команда, доступная только через SAM admin/unadmin.
    Administration = {
        ID = 3,
        Key = "administration",
        Name = "Администрация",
        Color = Color(222, 169, 79, 255),
        TextColor = Color(255, 222, 151, 255),
        IsAdministrative = true,
        Joinable = false,
        Unlimited = true,
        -- HVM: Штатная модель GMod из lua/includes/modules/player_manager.lua.
        Model = "models/player/skeleton.mdl",
        Objective = "Дежурство. Не вмешивайтесь в обычную игру.",
    },
}
