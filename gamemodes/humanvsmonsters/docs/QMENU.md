# QMenu и права рангов

Настройки находятся в `gamemode/config/gameplay/qmenu.lua`. Права изменяются в SAM → Ranks → Permissions → QMenu. Defaults назначает начальные права; уже явно выданные или запрещённые права SAM сохраняет.

| Право | Что открывает | По умолчанию |
| --- | --- | --- |
| hvm_spawnmenu | Открытие Q и обход классового CanBuild/Tools; не выдаёт разделы | admin |
| hvm_qmenu_spawnlists | Списки создаваемого | user |
| hvm_qmenu_tools | Вкладка инструментов | user |
| hvm_qmenu_weapons, entities, npcs, vehicles | Соответствующие разделы и серверное создание предметов | admin |
| hvm_qmenu_drgbase | Вкладка DrGBase и спавн её NextBot/Spawner | admin |
| hvm_qmenu_postprocess, saves, dupes | Постобработка, сохранения, дубликаты | admin |
| hvm_qmenu_utilities, drgbase_tools | Правая вкладка Utilities и настройки DrGBase | admin |
| hvm_qmenu_other_tabs | Новые, неизвестные конфигу вкладки аддонов | admin |
| hvm_qmenu_browser | Обзор Games/Addons и произвольные модели | admin |
| hvm_qmenu_all_spawnlists | Все пользовательские списки и произвольные модели | admin |

Для сгруппированных названий каждый ключ — отдельное полное право с префиксом `hvm_qmenu_`.

Обычный строитель видит только Comic Props и Construction Props, без Browser, поиска по всем моделям и редактирования списков. Исходные пользовательские spawnlists не удаляются и не перезаписываются. Admin по умолчанию получает все разделы. `CreationTabs` и `ToolTabs` используют исходные ID до локализации; туда можно добавить вкладку другого аддона. Неизвестные вкладки подчиняются other_tabs.

Разрешённые модели берутся из двух файлов `settings/spawnlist_default/`, перечисленных в Lists. Сервер читает собственные файлы и проверяет точный путь модели без учёта регистра. Запрет действует также на прямые gm_spawn, spawn/give SWEP, NPC, vehicle, ragdoll/effect и дубликаты. Это разрешение модели, а не происхождения: одна модель, встречающаяся в двух разных списках, остаётся разрешённой, если есть в разрешённом списке. Sandbox limits и SAM admin_weapons сохраняются.

Права разделов не превращают бойца/монстра в строителя: без CanBuild ему требуется hvm_spawnmenu для открытия Q/создания объектов. Права отдельных инструментов SAM, классовый Tools и владение объектом продолжают проверяться. Для дублирования дополнительно требуется dupes. Штатная выдача снаряжения класса не использует пользовательский spawnmenu gate.

`Others → hvm_suicide` разрешает консольные kill/explode. По умолчанию user запрещено, admin разрешено; отказ молчаливый. Право проверяется сервером при каждой попытке. Это не запрет обычного игрового урона или администраторского slay.

Смена ранга обновляет клиентское меню с интервалом до 0.5 секунды. Серверные проверки каждый раз используют текущие права. При отсутствии SAM используются Defaults и IsAdmin; библиотека рангов не требуется для отдельной локальной разработки.

В `sam/sh_restrictions.lua` добавлен точечный мост для HVM: ранний обработчик SAM сначала вызывает HVM-проверку, затем admin-only SWEP check, а при разрешении возвращает nil и оставляет Sandbox проверки количества. Остальные режимы продолжают использовать прежние SAM ограничения. После обновления SAM этот небольшой мост нужно сохранить.

Ориентиры: [серверные ограничения моделей FPP/DarkRP](https://github.com/FPtje/DarkRP/blob/master/gamemode/modules/fpp/pp/server/core.lua), [CanPlayerSuicide и Sandbox-проверки DarkRP](https://github.com/FPtje/DarkRP/blob/master/gamemode/modules/base/sv_gamemode_functions.lua), [штатный spawnmenu API](https://github.com/Facepunch/garrysmod/blob/master/garrysmod/lua/includes/modules/spawnmenu.lua). Код этих режимов не копировался; используются отдельные клиентские представления и серверные gates поверх Sandbox.

Проверка: Lua 5.1 mocks `tests/qmenu_test.py` запускают настоящие обработчики SAM, включая ситуацию SAM-before-HVM; проверены отказ прямого спавна, лимиты, смена ранга, два списка и возврат admin-вкладок. После перезапуска сервера в игре проверить user-builder, admin, выдачу одного отдельного права и повторное Q. Игровое отображение аддонов требует проверки в установленном Garry's Mod.
