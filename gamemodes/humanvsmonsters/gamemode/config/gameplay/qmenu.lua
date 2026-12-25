-- HVM: Начальные права Q-меню и разрешённые списки моделей. Серверные ограничения и SAM проверяются отдельно.
-- Ключи соответствуют hvm_qmenu_<ключ> в SAM → QMenu.
-- Ранг по умолчанию применяется к новым правам. Изменения рангов делайте в SAM.
-- hvm_spawnmenu обходит ограничения класса, права разделов остаются независимыми.
-- Запретить отдельный проп: config/qmenu/blocked_models.lua.
-- Запретить отдельный инструмент: config/qmenu/blocked_tools.lua.
-- Начальные права ниже обычно менять не нужно: дальше используйте SAM → QMenu.
return {
    -- HVM: Ранги по умолчанию для регистрации прав SAM, а не замена индивидуальных назначений.
    Defaults = {
        spawnlists = "user",      -- Списки создаваемого
        tools = "user",           -- Вкладка инструментов
        weapons = "admin",        -- Оружие
        entities = "admin",       -- Энтити
        npcs = "admin",           -- NPC
        vehicles = "admin",       -- Транспорт
        drgbase = "admin",         -- Создание DrGBase NPC
        postprocess = "admin",     -- Постобработка
        saves = "admin",           -- Сохранения
        dupes = "admin",           -- Дубликаты
        utilities = "admin",       -- Утилиты справа
        drgbase_tools = "admin",   -- Настройки DrGBase справа
        other_tabs = "admin",      -- Другие вкладки аддонов
        browser = "admin",         -- Обзор игр/дополнений
        all_spawnlists = "admin",  -- Все списки вместо двух разрешённых
        bypass_blacklist = "admin",-- Обход запретов отдельных моделей/инструментов
    },
    -- HVM: Разрешить строителю удаление через C только собственной неповреждённой постройки.
    -- false — обычному игроку недоступны действия над объектами через C; права SAM не меняются.
    ContextOwnPropRemove = true,
    -- Точные имена штатных файлов в settings/spawnlist_default/, без пользовательских списков.
    -- browser или all_spawnlists открывает произвольные модели при наличии spawnlists.
    -- HVM: Точные имена штатных spawnlists; пользовательские файлы не входят в этот перечень.
    Lists = { "001-construction props.txt", "002-comic props.txt" },
}
