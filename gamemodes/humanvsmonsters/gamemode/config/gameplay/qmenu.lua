-- Ключи соответствуют hvm_qmenu_<ключ> в SAM → QMenu.
-- Ранг по умолчанию применяется к новым правам. Изменения рангов делайте в SAM.
-- hvm_spawnmenu обходит ограничения класса, права разделов остаются независимыми.
return {
    Defaults = {
        spawnlists = "user", tools = "user",
        weapons = "admin", entities = "admin", npcs = "admin", vehicles = "admin",
        drgbase = "admin", postprocess = "admin", saves = "admin", dupes = "admin",
        utilities = "admin", drgbase_tools = "admin", other_tabs = "admin",
        browser = "admin", all_spawnlists = "admin",
    },
    -- Идентификаторы Sandbox и аддонов до локализации. Новые вкладки → other_tabs.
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
    ToolTabs = { AAAAAAA_Main = "tools", Utilities = "utilities", DrGBase = "drgbase_tools" },
    -- Точные имена штатных файлов в settings/spawnlist_default/, без пользовательских списков.
    -- browser или all_spawnlists открывает произвольные модели при наличии spawnlists.
    Lists = { "001-construction props.txt", "002-comic props.txt" },
}
