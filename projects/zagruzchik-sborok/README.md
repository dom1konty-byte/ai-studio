# Загрузчик сборок

Telegram-бот · папка `projects/zagruzchik-sborok/` · ветка `zagruzchik-sborok`

личный Telegram-бот на компьютере Дамира (hosting: windows, автозапуск), слушается только его Telegram id. Присылает по запросу готовые сборки его проектов с GitHub (APK для Android и IPA для iPhone). НЕ конвертирует APK в IPA (это невозможно): APK берёт из Android-сборки, IPA — из iOS-сборки того же проекта, каждый свой. Настройка (config.json, не в git): список ИСТОЧНИКОВ — для каждого {имя, github owner/repo, GitHub token на чтение (fine-grained PAT: Actions read + Contents read)}; можно несколько аккаунтов сразу (студия + отдельный аккаунт с играми). Команды: /list — проекты и есть ли свежие APK/IPA; /get <проект> — прислать последний APK; /get <проект> ios — последний IPA; /sources — список источников. Как берёт файл: GitHub API → последняя успешная сборка workflow проекта (ветка по умолчанию или указанная) → artifacts → скачать zip артефакта (<slug>-apk / <slug>-ipa) → распаковать → достать .apk/.ipa → отправить. Артефакты GitHub требуют токен и живут ограниченно (ретеншн) — если нет свежего, сказать и дать ссылку на Actions. Лимит Telegram на файл от бота 50 МБ: больше — прислать прямую ссылку на страницу сборки, не падать. Токены — только в config.json на компьютере, никогда в git/чат; маскировать в логах. Мастер первого запуска: токен бота, свой Telegram id, добавить источник (owner/repo + GitHub token). Тесты: разбор ответа GitHub API (список сборок, артефактов), выбор последней успешной, обработка «нет артефакта», «файл >50 МБ», маскирование токена. Позвать security-auditor (хранит GitHub-токены и токен бота).

Где работает бот — `bot.config.json` → `"hosting"`:
- **`windows`** (по умолчанию) — на твоём компьютере, стартует сам при включении. Бесплатно, но бот спит, когда компьютер выключен.
- **`cloudflare`** — круглосуточно в Cloudflare Workers (бесплатный тариф). Публикуется сам после «да» на Выпуске.

## На компьютере (Windows)
1. Один раз: Node.js LTS — https://nodejs.org
2. Двойной клик `windows\setup.cmd` → вставить токен бота (от @BotFather) → бот запущен и в автозагрузке.
3. Остальное: `windows\stop.cmd` — остановить, `windows\start.cmd` — запустить, `windows\update.cmd` — обновить после выпуска, `windows\uninstall.cmd` — убрать из автозагрузки.
- Журнал: `bot.log`. Данные бота: `data.json`. Токен: `.env` (не попадает в git).

## Cloudflare (круглосуточно)
GitHub Secrets: `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID` (как для сайтов) и `BOT_TOKEN_ZAGRUZCHIK_SBOROK` — токен этого бота.

## Для разработки
`npm install`, `npm test`, `npm run check`, `npm start` (нужен `.env`).
