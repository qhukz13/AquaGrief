# Команды AquaGrief

Все команды проверены по коду и настройкам плагинов этой сборки. На запущенном сервере их ещё не проверяли.

Где вводить:

- **Консоль** = `CONSOLE.bat` на компьютере с сервером. Она работает только на этом компьютере.
- **Чат** = в игре.

`НИК` пишите точно, с большими и маленькими буквами.

## 1. Администраторы (OP)

| Что сделать | Консоль |
|---|---|
| Дать полный OP на Lobby и Grief | `op НИК` |
| Снять OP на Lobby и Grief | `deop НИК` |
| Снять группу `admin`, если её выдавали раньше | `grief lp user НИК parent remove admin` |

- OP даёт полный контроль над сервером. Донаты при `deop` остаются.
- Если сервер выключен, команда запомнится и выполнится при запуске.
- **Не используйте `parent set`**: она стирает все купленные донаты игрока.
- На Velocity отдельного OP нет, прокси управляется только из консоли: `velocity КОМАНДА`.

## 2. Донаты

| Что сделать | Консоль |
|---|---|
| Выдать навсегда | `grief lp user НИК parent add ID` |
| Забрать | `grief lp user НИК parent remove ID` |
| Выдать на срок | `grief lp user НИК parent addtemp ID 30d` |
| Посмотреть группы игрока | `grief lp user НИК parent info` |

ID донатов: `hero`, `titan`, `avenger`, `overlord`, `magister`, `imperator`, `dragon`, `bull`, `tiger`, `dracula`, `bunny`, `hydra`, `rabbit`, `god`, `dhelper`, `vampire`, `cobra`, `pegas`, `diablo`, `aqua`.

### Модераторские донаты

Работают полностью, но пока на проверке: **не продавайте их, пока не проверите права на сервере**.

| Донат | ID | Что можно в игре |
|---|---|---|
| Донатный модер | `dmoder` | `/mute`, `/unmute`, `/kick`, `/reports` |
| Старший модер | `dstmoder` | то же, `/tempban`, `/unban`, `/tp`, `/vanish` |
| Донатный админ | `dadmin` | то же, `/ban`, `/tphere`, `/gamemode survival` и `spectator`, `/salert` |

- Выдать и забрать: `grief lp user НИК parent add dmoder`, `grief lp user НИК parent remove dmoder`. Прежние донаты игрока остаются.
- Каждый следующий включает предыдущий, все три включают DRAGON.
- Наказать можно только того, кто ниже: не равного, не старшего, не команду сервера и не OP. Ник нужен полный, игрок должен быть в сети.
- Снять можно только своё наказание. Мут или бан, который выдала команда сервера, донатный модер не снимет.
- OP, консоль, выдача прав, валюты и предметов этим донатам недоступны. Полный список прав: `DONATION_CATALOG.md`.

TIGER каждый игрок получает сам при входе. Если забрать его командой, он вернётся при следующем входе.

Подарок аквиков при покупке выдаётся отдельно, см. раздел 3 и `DONATION_CATALOG.md`.

## 3. Валюты

| Валюта | Выдать | Забрать |
|---|---|---|
| Аквики | `grief rubles give НИК 100` | `grief rubles take НИК 100` |
| Монеты | `grief eco give НИК 1000` | `grief eco take НИК 1000` |

## 4. Ключи кейсов

| Кейс | Выдать 1 ключ | Забрать 1 ключ |
|---|---|---|
| с китами | `grief cloudcases give НИК kits 1` | `grief cloudcases take НИК kits 1` |
| с донат вещами | `grief cloudcases give НИК donateitems 1` | `grief cloudcases take НИК donateitems 1` |
| с аквиками | `grief cloudcases give НИК really 1` | `grief cloudcases take НИК really 1` |
| с донатом (обычный) | `grief cloudcases give НИК donate 1` | `grief cloudcases take НИК donate 1` |
| с супердонатом | `grief cloudcases give НИК superdonate 1` | `grief cloudcases take НИК superdonate 1` |
| с фри-донатом | `grief cloudcases give НИК freedonate 1` | `grief cloudcases take НИК freedonate 1` |
| с валютой | `grief cloudcases give НИК money 1` | `grief cloudcases take НИК money 1` |
| с префиксами | `grief cloudcases give НИК prefix 1` | `grief cloudcases take НИК prefix 1` |
| Джамшута | `grief cloudcases give НИК jamshut 1` | `grief cloudcases take НИК jamshut 1` |

### Старые ключи Домера

Кейс Домера заменён кейсом с супердонатом. При первом запуске Grief все старые ключи сами превращаются в новые, один к одному, в том числе у игроков не в сети. Второй раз это не повторится.

- В `log grief` будет строка «Ключи Домера стали ключами кейса с супердонатом» с количеством.
- Копия базы до переноса: `Grief/plugins/AquaGriefRewards/backups/`.
- Если вместо этого в логе «Ключи кейса Домера не перенесены», база не изменена, и перенос повторится при следующем запуске. Если ошибка осталась, соберите `COLLECT-LOGS.bat` и выдайте ключи вручную: `grief cloudcases give НИК superdonate ЧИСЛО`. После ручной выдачи сообщите разработчику до следующего запуска, иначе перенос может добавить ключи ещё раз.
## 5. Предметы

Игрок должен быть в сети, и у него должно быть свободное место: лишнее пропадёт.

| Предмет | Консоль |
|---|---|
| Шар Посейдона | `grief si give шар_посейдона 1 НИК` |
| Осколок Шара Посейдона | `grief si give осколок_посейдона 1 НИК` |
| Зелье Гринча | `grief si give зелье_гринча 1 НИК` |
| Ловушка | `grief si give ловушка 1 НИК` |
| Тотем ведьмы, тотем драконида | `grief si give тотем_ведьмы 1 НИК`, `grief si give тотем_драконида 1 НИК` |
| Аура | `grief cloudauras give hunter_aura НИК` |

Ауры: `hunter_aura`, `armor_aura`, `teleport_aura`, `rich_aura`, `fall_protection_aura`, `crystal_protection_aura`.

Набор любого доната без ожидания: `grief kit aqua НИК`. Освободите у игрока 15 ячеек, иначе лишнее упадёт на землю.

## 6. Награды и промокоды

В чате, для игроков: `/free` (выбор), `/codes` (промокоды), `/code НАЗВАНИЕ` (ввести код).

| Что сделать | Консоль |
|---|---|
| Активное время игрока | `grief aqg time НИК` |
| Добавить или задать время в минутах | `grief aqg time НИК add 60`, `grief aqg time НИК set 900` |
| Что игрок уже получил | `grief aqg claims НИК` |
| Выдачи, прерванные сбоем | `grief aqg pending` |
| Выдать прерванный шаг ещё раз | `grief aqg resolve НОМЕР retry` |
| Считать его выданным | `grief aqg resolve НОМЕР skip` |
| Перечитать настройки наград и кодов | `grief aqg reload` |

Настройки лежат в `Grief/plugins/AquaGriefRewards/`: `rewards.yml` (28 уровней), `codes.yml` (промокоды), `config.yml` (шар, время без действий, тексты).

### Новый вайп

1. Введите `grief aqg status`, чтобы увидеть текущий номер.
2. Введите `grief aqg wipe 2 confirm`, где `2` = новый номер.

Время, уровни и промокоды начнутся заново. Миры, донаты и валюты эта команда не трогает. Вернуться к старому номеру нельзя.

## 7. Кейсы и таблички на спавне

| Что сделать | Консоль |
|---|---|
| Расставить заново | `grief aqg layout apply` |
| Вернуть старые блоки | `grief aqg layout rollback` |
| Добавить права новых групп ещё раз | `grief aqg migrate` |

## 8. Управление сервером

| Что сделать | Где |
|---|---|
| Запустить | `START.bat` |
| Выключить с сохранением | `STOP.bat` или `stop` в консоли |
| Перезапустить | `STOP.bat`, дождаться конца, `START.bat` |
| Состояние | `status` |
| Команда на Lobby и Grief сразу | `all КОМАНДА` |
| Команда на одном сервере | `lobby КОМАНДА`, `grief КОМАНДА`, `velocity КОМАНДА` |
| Последние строки лога | `log grief`, `log lobby`, `log velocity` |
| Обновить | `UPDATE.bat` |
| Отменить последнее обновление | `STOP.bat`, `ROLLBACK.bat`, `START.bat` |
| Собрать логи для разработчика | `COLLECT-LOGS.bat` |
| Античит: проверка или штатный режим | `ANTICHEAT.bat` |

Файлы логов в папке `logs`: `launcher.log`, `grief-console.log`, `lobby-console.log`, `velocity-console.log`, `admin-actions.log` (кто что вводил в консоли).

## 9. Не пускает на «Гриф»

1. `status`: у Grief должно быть `ONLINE`.
2. `lobby griefstatus`: состояние и причины последних неудачных проверок.
3. `log grief`: ошибки запуска.
4. `velocity server`: список серверов прокси.

## 10. Наказания

| Что сделать | Консоль |
|---|---|
| Выгнать | `grief kick НИК причина` |
| Забанить, разбанить | `grief ban НИК причина`, `grief unban НИК` |
| Заглушить чат на час, вернуть | `grief mute НИК 1h`, повторно `grief mute НИК` |
