# Русский интерфейс SAM — локальный патч

SAM установлен отдельным аддоном, вне репозитория режима Human VS Monsters. Настройка языка уже использует `russian`; прежние русские системные сообщения сохранены. Добавлен отдельный словарь интерфейса `sam.language.ui` с fallback на исходный текст.

**Доставка.** При будущем публикации режима локальные изменения SAM не попадут в GitHub автоматически. Их нужно применять на целевой установке SAM той же версии отдельно. Не включайте чужой исходный код SAM или этот локальный патч в публичный GitHub/Workshop без разрешения правообладателя. Сначала сделайте резервную копию SAM, проверьте его версию и примените локальный patch runner из корня установленного аддона: `hvm_ru_apply.py` читает `hvm_ru_patch.jsonl`. Запуск без параметров только проверяет входные файлы; `--apply` применяет совместимый патч. Проверка сверяет хэши содержимого, не изменяя неподходящую версию. При уже применённом патче повторная запись не нужна.

Изменённые файлы (относительно `addons/[admin-system] sam/lua/`):

- `sam/menu/tabs/players.lua`
- `sam/menu/tabs/bans.lua`
- `sam/menu/tabs/commands.lua`
- `sam/menu/tabs/config.lua`
- `sam/menu/tabs/ranks.lua`
- `sam/menu/tabs/config/reports.lua`
- `sam/command/arguments/player.lua`
- `sam/command/arguments/steamid.lua`
- `sam/reports/cl_reports.lua`
- `sam/sh_restrictions.lua`
- `sam/cl_adverts.lua`
- `sui/vgui/sam_player_line.lua`
- `sam/menu/tabs/config/server.lua`
- `sam/command/arguments/length.lua`
- `sam/command/arguments/number.lua`
- `sam/command/arguments/text.lua`
- `sam/command/arguments/rank.lua`
- `sam/command/arguments/dropdown.lua`
- `sam/command/arguments/map.lua`
- `sam_languages/russian.lua`
- `sam/sh_lang.lua`
- `sam/menu/cl_init.lua`

**Тестирование перед допуском:** открыть SAM и все пять стандартных вкладок (команды, игроки, ранги, блокировки, настройки). Проверить поиск в том числе кириллицей и действующим классом HVM; фильтры по имени, рангу и SteamID; сортировку ID/имя/ранг/время; редактирование рангов и наследование без изменения внутренних rank IDs; бан и снятие бана на тестовой цели; «слева/справа» в настройке жалоб. Проверить права обычного игрока и административного ранга (в том числе категории HVM/Q-меню). Команды, SteamID, значения формата длительности `1y 1mo 1w 1d 1h 1m` и технические IDs разрешений не переводятся. Поиск роли работает по серверному снимку `HVM.Classes.GetNameplateRole`, а не по произвольной модели или запасному классу.

Здесь документируется локализация стороннего SAM. Оригинальная вкладка HVM «Администраторы» (протокол V3) отдельно включена в репозиторий: [integrations/sam](../integrations/sam/README.md). Для целевой установки есть dry-run/явная установка только собственного файла HVM; исходники и локальный patch runner сторонней системы в репозиторий не добавляются. При отсутствии отдельного локального патча стандартный SAM может остаться на английском, собственное окно HVM остаётся русским.

