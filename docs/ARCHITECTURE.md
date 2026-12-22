# Архитектура

```
Клиент Minecraft 1.21.11
   |  127.0.0.1:25565
Velocity 3.5.0 (LimboAuth: регистрация и вход, MiniMOTD, SkinsRestorer, ForcePack)
   |  modern forwarding, общий секрет
   +--> Lobby 127.0.0.1:25566   (сервер по умолчанию)
   +--> Grief 127.0.0.1:25567
Ресурс-пак: http://127.0.0.1:25568 (встроенный в Java веб-сервер)
```

| | Ядро | Java | Порт |
|---|---|---|---|
| Velocity | Velocity 3.5.0-SNAPSHOT b605 | 21+ | 25565 TCP |
| Lobby | Leaf 1.21.11 build 185 | 25 | 25566 TCP |
| Grief | Leaf 1.21.11 build 185 | 25 | 25567 TCP, голосовой чат 38512 UDP |

Одной Java 25 достаточно для всего.

## Доступ и обновления

- `PUBLIC_ACCESS=yes`: Velocity 25565, ресурс-пак 25568 и голосовой чат 38512 UDP принимают подключения извне. `no`: только этот компьютер. Настройку применяет launcher при каждом запуске.
- `UPDATE.bat` берёт новые файлы из https://github.com/qhukz13/AquaGrief и при необходимости скачивает переносной Git. Миры, игроков, базы, ключи и EULA не трогает; ваши правки в конфигах объединяет с новыми; прежние файлы складывает в `backups`.
- Откат: `ROLLBACK.bat` возвращает файлы из `backups`, а права групп, ключи и спавн возвращает плагин AquaGriefRewards при следующем запуске Grief по своему журналу (`rewards.db`). Версия и список файлов выпуска: `scripts/release.json`.

## Связи и данные

- Вход: игрок попадает в комнату LimboAuth (`/register`, `/login`), затем в Lobby. На Grief ведут компас и NPC.
- Базы: встроенные SQLite и H2 в папках плагинов. MySQL, Redis и системные службы не нужны.
- `AquaGriefRewards` (Grief, свой плагин): `/free`, `/codes`, 28 уровней, промокоды, способность Шара Посейдона, бесплатный TIGER, права новых рангов, расстановка кейсов. База: `Grief/plugins/AquaGriefRewards/rewards.db`.
- `AquaGriefLobby` (Lobby, свой плагин): постоянно проверяет, доступен ли Grief, для меню компаса.
- LuckPerms стоит только на Grief. Права в лобби: OP.
- Модели гоблинов и гномов: MythicMobs + BetterModel (`Grief/plugins/BetterModel/models`). BetterModel собирает их текстуры при старте Grief, launcher добавляет их в копию `Velocity/resourcepack-base/AquaGrief-Base.zip` и обновляет хеш в ForcePack. Только после этого открывается Velocity.
- Модель «Гроу Гарден» на спавне (47, 56, -19): обычный ванильный `item_display` с тегом `aquagrief_growgarden`, плагин ей не нужен.
- Основа плагинов Grief: PlaceholderAPI, Vault, LuckPerms, PlayerPoints (аквики), EssentialsX, CloudApi.
- ViaVersion и ViaBackwards разрешают заходить и с других версий клиента.

## Внешние адреса

| Адрес | Когда |
|---|---|
| piston-data.mojang.com, официальные репозитории Maven | Первый запуск: ядро и библиотеки |
| github.com | `UPDATE.bat`: обновления и Git |
| api.adoptium.net, github.com/adoptium | Только если вы согласились скачать Java |
| Mojang, mineskin.org | SkinsRestorer и NPC: загрузка скинов |

## Launcher

`START.bat` проверяет сборку и открывает свёрнутое служебное окно (`scripts/supervisor.ps1`). Оно запускает ресурс-пак, Lobby, Grief, Velocity, для каждого ждёт строку `Done` в логе и открытый порт. `STOP.bat` закрывает Velocity, затем отправляет `save-all` и `stop`. Управление идёт только по PID и времени старта своих процессов, чужие `java.exe` не затрагиваются.
