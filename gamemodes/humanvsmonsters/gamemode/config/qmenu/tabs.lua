-- HVM: Связь технических ID вкладок Q-меню с ключами разрешений SAM.
-- ТЕХНИЧЕСКОЕ сопоставление ID вкладок и прав SAM. Обычно менять не нужно.
-- CreationTabs = вкладки СЛЕВА: списки, оружие, энтити, NPC, транспорт и т.д.
-- ToolTabs = вкладки СПРАВА: инструменты, настройки DrGBase, утилиты.
-- Этот файл нужен только при подключении новой вкладки стороннего аддона.
return {
    -- HVM: Левые вкладки создания объектов; ключ — внутреннее имя вкладки, значение — категория прав.
    CreationTabs = {
        ["#spawnmenu.content_tab"] = "spawnlists",
        ["#spawnmenu.category.weapons"] = "weapons",
        ["#spawnmenu.category.entities"] = "entities",
        ["#spawnmenu.category.npcs"] = "npcs",
        ["#spawnmenu.category.vehicles"] = "vehicles",
        ["#spawnmenu.category.postprocess"] = "postprocess",
        ["#spawnmenu.category.saves"] = "saves",
        ["#spawnmenu.category.dupes"] = "dupes",
        DrGBase = "drgbase",
    },
    -- HVM: Правые вкладки инструментов и утилит; не локализованные названия.
    ToolTabs = { AAAAAAA_Main = "tools", Utilities = "utilities", DrGBase = "drgbase_tools" },
}
