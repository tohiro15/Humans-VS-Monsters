# Люди VS Монстры

Исходники сервера Garry's Mod с игровым режимом `humanvsmonsters`.
Корень репозитория соответствует каталогу `garrysmod` установленного dedicated server.

## Состав

- `gamemodes/humanvsmonsters/` — игровой режим проекта.
- `gamemodes/base/`, `gamemodes/sandbox/`, `gamemodes/terrortown/` — снимок поставляемых с сервером режимов.
- `addons/` — локальные аддоны SAM и SUI, включая изменения проекта.
- `lua/` — снимок Lua-файлов сервера, включая автоматическую загрузку ресурсов Workshop.
- `cfg/` — базовые настройки и примеры конфигурации для нового сервера.
- `start.bat` — запуск сервера из каталога `garrysmod` с переходом к расположенному выше `srcds.exe`.

## Развёртывание

1. Установить Garry's Mod Dedicated Server через SteamCMD (приложение `4020`).
2. Разместить содержимое репозитория в каталоге `garrysmod` этого сервера. Исполняемый файл `srcds.exe` должен находиться на уровень выше.
3. На новой установке скопировать `cfg/server.cfg.example` в `cfg/server.cfg`. При необходимости скопировать `cfg/mount.cfg.example` в `cfg/mount.cfg` и указать локальные пути. Существующие рабочие конфиги сохранять.
4. Проверить параметры `start.bat`: порт `27015`, 32 игрока, tickrate 33, режим `humanvsmonsters`, карта `gm_bigcity_winter`, коллекция Workshop `3858145701`.
5. Запустить `start.bat`. Для публичного сервера при необходимости настроить сетевой доступ и локальные учётные данные Steam.

## Зависимости Workshop

- [Коллекция сервера](https://steamcommunity.com/sharedfiles/filedetails/?id=3858145701).
- [gm_bigcity_winter](https://steamcommunity.com/sharedfiles/filedetails/?id=622351524).
- [Srlion's Hook Library](https://steamcommunity.com/sharedfiles/filedetails/?id=1907060869).

Бинарные файлы сервера, стандартные карты, ресурсы базовой игры и кэш Workshop устанавливаются отдельно. Логи, базы данных, данные игроков, архивные копии и локальные конфиги с паролями исключены из Git.

Настройки MySQL в `addons/[admin-system] sam/lua/sam_sql_config.lua` сейчас содержат только шаблонные значения; используется SQLite. Не коммитить реальные пароли, токены Steam или другие секреты при дальнейшей настройке.
