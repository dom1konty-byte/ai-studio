# Загрузчик сборок

Личный Telegram-бот на твоём компьютере (Windows). Присылает готовый APK (Android) или IPA (iPhone) из сборок на GitHub. Отвечает только тебе. Папка `projects/zagruzchik-sborok/`, ветка `zagruzchik-sborok`.

## Установка (один раз)
1. Поставь Node.js LTS: https://nodejs.org
2. Двойной клик `windows\setup.cmd`. Пакеты поставятся, потом мастер спросит 3 вещи:
   - токен бота (в Telegram: @BotFather, /newbot);
   - твой Telegram id (@userinfobot, Start);
   - источник сборок: репозиторий и токен GitHub.
3. Бот запущен и стартует сам при входе в Windows. Напиши ему `/start`.

Мастер сохраняет всё в `config.json` рядом с ботом. Токены лежат только там, в git файл не попадает, в чат и журнал не выводятся.

## Токен GitHub
github.com, Settings, Developer settings, Personal access tokens, Fine-grained tokens, Generate new token. Repository access: только нужный репозиторий. Permissions: Actions - Read-only, Contents - Read-only. Для второго аккаунта (игры) нужен свой токен.

## Команды бота
- `/list` — проекты и свежие сборки, под списком кнопки для быстрой отправки
- `/get проект` — прислать APK
- `/get проект ios` — прислать IPA
- `/get проект main` — выпущенная версия (по умолчанию свежая ветка проекта)
- `/get источник/проект` — если имя одинаковое в нескольких источниках
- `/sources` — источники (токены видны только последние 4 символа)
- `/help` — подсказка

В /list проекты без сборок скрыты (внизу источника: «Ещё N без сборок»).

Файл больше 50 МБ Bot API не принимает. Чтобы получать до 1 ГБ: запусти `windows\big-files.cmd` (или `npm run big-files`) и введи api_id и api_hash с https://my.telegram.org (API development tools; мастер первой настройки тоже предлагает это шагом 4). Бот отправит файл через MTProto от своего имени. Без этих данных бот даст ссылку на страницу сборки. `apiHash` и `mtprotoSession` в config.json секретные; сессию бот пишет сам. Артефакты GitHub живут ограниченное время: если файл истёк, нужно запустить сборку заново.

## Источники в config.json
Пример: `config.example.json`. Вид `studio` — один репозиторий, много проектов (workflow `<проект>.yml`, артефакты `<проект>-apk` и `<проект>-ipa`). Вид `repo` — один репозиторий, один проект (берётся любой apk/ipa из последней успешной сборки). В `studio` поле `branch` игнорируется: ветка всегда равна имени проекта, выпущенная версия — `/get проект main`. Поле `branch` работает только в `repo`. Новый источник: добавь блок в `sources` и перезапусти бота (`windows\stop.cmd`, потом `windows\start.cmd`).

## Управление
- `windows\stop.cmd` — остановить, `windows\start.cmd` — запустить
- `windows\update.cmd` — обновить после выпуска
- `windows\uninstall.cmd` — убрать из автозагрузки
- Журнал: `bot.log`

## Для разработки
`npm install`, `npm run check`, `npm test`, `npm start`. Свой путь к настройкам: переменная `ZS_CONFIG`.
