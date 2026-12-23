return {
    ID = "fnaf1_freddy",
    Category = "monsters",
    Enabled = true,
    Order = 3,
    Name = "Фредди Фасбер",
    Description = "Фредди — аниматроник‑медведь бурого цвета со светлым брюхом и мордой. У него крупные голубые глаза, выразительные брови, округлые уши и заметные белые зубы. Под плюшевой оболочкой скрыт металлический эндоскелет с шарнирами и проводами — это подчёркивает жутковатый контраст между «милой» внешностью и механической сутью.",
    Backend = "drgbase",
    Adapter = "generic",
    EntityClass = "drg_fnaf1_skin_freddy_santa",
    Model = "models/whynotboi/fnaf/fnaf1/animatronics/freddy/skins/santa/santafreddy.mdl",
    Preview = { Sequence = "day_idle" },
    Abilities = {
        { ID = "strike", Name = "Удар", Key = "ЛКМ", Description = "Напугай человека." },
        { ID = "interaction", Name = "Взаимодействие", Key = "E", Description = "Взаимодействие с предметами." },
        { ID = "laugh", Name = "Издать звук", Key = "F", Description = "Хохохо. Смех доступен в ночном режиме." },
    },
    -- Дополнительные кнопки аддона: подсказки без слотов замены способностей.
    Controls = {
        { ID = "swap-mode", Name = "Сменить режим", Key = "R", Description = "Злой -> Добрый." },
        { ID = "deactivate", Name = "Деактивироваться/Активироваться", Key = "CTRL", Description = "Притвориться спящим." },
    },
}
