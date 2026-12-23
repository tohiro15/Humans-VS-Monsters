-- DrGBase и Trevor Henderson Pack (Workshop 2005944646).
-- Оригинальные PossessionBinds задаёт lua/entities/drg_country_road_creature.lua.
return {
    ID = "country_road_creature",
    Category = "monsters",
    Enabled = true,
    Order = 2,
    Name = "Существо с просёлочной дороги",
    Description = "Это высокий, истощённый гуманоид с неестественно длинными конечностями — они занимают большую часть тела. Рост в полный рост — около 8,5 метров, на четвереньках — примерно 5 метров. Кожа бледно‑серая, безволосая; тело отличается аномальной гибкостью — суставы позволяют сгибаться под невозможными углами. Лицо напоминает измождённое человеческое, но с пугающими деталями: глаза без зрачков, уши расположены неравномерно.",
    Backend = "drgbase",
    Adapter = "generic",
    EntityClass = "drg_country_road_creature",
    Model = "models/trevor_henderson/road_creature/road_creature.mdl",
    Abilities = {
        { ID = "strike", Name = "Удар", Key = "ЛКМ", Description = "Атака в ближнем бою." },
        { ID = "grab", Name = "Захват", Key = "ПКМ", Description = "Попытка захватить ближайшего врага." },
        { ID = "jump", Name = "Прыжок", Key = "Пробел", Description = "Высокий прыжок." },
    },
}
