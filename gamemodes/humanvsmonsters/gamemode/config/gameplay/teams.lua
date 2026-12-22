-- Стороны и категории классов настраиваются только здесь.
-- Key = имя папки в config/classes/; Name и ID используются меню и игровыми правилами.
return {
    BotDefaultTeam = "auto",
    Humans = {
        Color = Color(70, 145, 235, 255),
        DefaultWeapon = "weapon_fists",
        ID = 1,
        Joinable = true,
        Key = "humans",
        Model = "models/player/Group01/male_04.mdl",
        Name = "Люди",
        Objective = "Выжить. Держитесь вместе и защищайте друг друга.",
        TextColor = Color(165, 205, 255, 255),
        Unlimited = true,
    },
    Monsters = {
        Color = Color(225, 85, 65, 255),
        DefaultWeapon = "weapon_fists",
        ID = 2,
        Joinable = true,
        Key = "monsters",
        Model = "models/player/zombie_fast.mdl",
        Name = "Монстры",
        Objective = "Уничтожить всех людей. Найдите и сломите их оборону.",
        TextColor = Color(255, 175, 155, 255),
        Unlimited = false,
    },
}
