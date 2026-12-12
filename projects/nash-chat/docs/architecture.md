# Архитектура — Dmr chat (nash-chat)

**Коротко для Дамира.** Обычный сайт без сборки (HTML/CSS/JS) + Firebase: вход без регистрации, переписка и фото лежат в Firebase. Чат открывается только тем, кто знает длинный случайный «код пары»; в паре максимум 2 места. Сайт ставится на экран «Домой» как приложение.

## Стек
- Чистый HTML/CSS/JS, ES-модули — нет сборки, меньше движущихся частей.
- Firebase JS SDK **13.4.0** (модульный) с CDN `https://www.gstatic.com/firebasejs/13.4.0/firebase-*.js`; версия задана в ОДНОМ файле `js/firebase.js`.
- Firebase: Anonymous Auth, Firestore (реальное время + офлайн-кеш `persistentLocalCache`), Storage (фото), Hosting.
- Отвергнуто: npm+бандлер (лишний шаг сборки); Cloudflare Pages (второй сервис, когда Hosting уже в Firebase); React/Vue (для 2 экранов избыточно); Realtime Database для присутствия (вторая база ради одной функции).

## Файлы
```
projects/nash-chat/
  firebase.json  .firebaserc        # .firebaserc: {"projects":{"default":"<id проекта>"}} — id не секрет
  package.json  package-lock.json   # только dev: firebase-tools, @firebase/rules-unit-testing, firebase
  firebase/firestore.rules  firebase/storage.rules   # ГОТОВЫ
  firebase/tests/rules.test.mjs     # node:test + @firebase/rules-unit-testing
  site/  index.html  offline.html  manifest.webmanifest  sw.js  robots.txt (Disallow: /)
         icons/ icon-192.png icon-512.png maskable-512.png apple-touch-icon.png
         css/app.css
         js/ firebase-config.js  # публичный web-config
             firebase.js         # init, экспорт функций SDK; на localhost → эмуляторы
             pair.js             # код: генерация/нормализация/хеш; вход, создание, сброс второго
             chat.js             # подписка, отправка, delivered/read
             photos.js           # выбор → загрузка → сообщение
             presence.js         # heartbeat, «печатает»
             ui.js  app.js       # рендер; app.js — точка входа, экраны «вход» ↔ «чат»
```
Удалить шаблонные `site/main.js`, `site/styles.css`, `site/sitemap.xml`, `site/site.config.json`.
**PWA:** `sw.js` кеширует оболочку (html/css/js/иконки + файлы SDK с gstatic), имя кеша с версией; навигация офлайн → кеш, иначе `offline.html`. Запросы к `*.googleapis.com`/`firebasestorage` не трогать. `sw.js` с `Cache-Control: no-cache` (в `firebase.json`).

## Данные (Firestore)
- **Код пары:** 12 символов из `23456789ABCDEFGHJKMNPQRSTUVWXYZ` (без 0/O/1/I/L), `crypto.getRandomValues` с отбрасыванием (без перекоса), показ `XXXX-XXXX-XXXX` (~59 бит — не подобрать). Нормализация: верхний регистр, убрать всё кроме букв/цифр.
- **pairId** = hex SHA-256(`"dmrchat:v1:" + код`) через `crypto.subtle`. Правило create требует `^[0-9a-f]{64}$`; `list` запрещён → пары не перечислить. Код хранится в `localStorage` (кнопка «Выйти» стирает).
- `pairs/{pairId}`: `{ a: uid, b: uid|null, createdAt }` — два слота.
- `pairs/{pairId}/messages/{autoId}`: `{ side:'a'|'b', senderId, type:'text'|'image', text|null (≤4000), imagePath|null, createdAt: serverTimestamp, deliveredAt|null, readAt|null }`. «Моё» = `side == мой слот` (не uid!). Запрос: `orderBy('createdAt')`, `limitToLast(100)` + «ещё».
- `pairs/{pairId}/presence/{a|b}`: `{ lastSeen, typingAt }`. Heartbeat раз в 25 с, пока вкладка видна; онлайн = lastSeen < 60 с; «печатает» = typingAt < 5 с (запись не чаще раза в 3 с).
- **Фото:** id сообщения заранее `doc(collection(...)).id` → загрузка в Storage `pairs/{pairId}/images/{msgId}` (оригинал) → сообщение с `imagePath`. Показ через `getDownloadURL` (в Firestore URL не хранить).
- **Отметки:** получатель ставит `deliveredAt` при получении, `readAt` — когда чат открыт и вкладка видна; пачками ≤ 10.
- **Вход:** `getDoc(pair)` → нет: создать (я = a); я в a/b: войти; есть пустой слот: `runTransaction` занять; `permission-denied` → «Код занят двумя».
- **Очистили браузер (новый uid):** оставшийся участник жмёт «Сбросить второго» (освобождает слот), партнёр вводит тот же код и занимает слот — история и «мои/чужие» сохраняются (привязка к слоту). Сбросить может только участник; посторонний без свободного места не войдёт. Потеряли оба → новый код (старая переписка недоступна). Совет в UI: установить как приложение, не чистить данные сайта.

## Правила
`firebase/firestore.rules`, `firebase/storage.rules` — готовы: участники = 2 слота; list запрещён; join только в пустой слот по знанию pairId; сообщение — только от своего слота, время сервера, текст ≤ 4000; чужое сообщение — только `deliveredAt/readAt` один раз = `request.time`; удаление запрещено; фото ≤ 10 МБ, `image/(jpeg|png|webp|gif|heic|heif|avif)`, без перезаписи, чтение только участникам (через `firestore.get`).

## Хостинг и CI
`firebase.json`: `hosting.public = "site"`, `firestore.rules`, `storage.rules`, `emulators` (auth 9099, firestore 8080, storage 9199, `ui.enabled:false`), заголовки: `no-cache` для `sw.js`/`index.html`, `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`, CSP (`script-src 'self' https://www.gstatic.com`; `connect-src` на `*.googleapis.com`, `*.firebaseio.com`, `firebasestorage.googleapis.com`; `img-src 'self' blob: data: https://firebasestorage.googleapis.com`).
`.github/workflows/nash-chat.yml` — заменить шаг Cloudflare на:
1. **test** (каждый push/PR): `setup-node 22`, `setup-java 21` (temurin; эмуляторам нужна Java 21), `npm ci`, `npm test` = `firebase emulators:exec --only auth,firestore,storage --project demo-nash-chat "node --test firebase/tests/"`.
2. **deploy** (только push в `main`, `needs: test`, пропуск если секрета нет): секрет `FIREBASE_SERVICE_ACCOUNT` → `$RUNNER_TEMP/sa.json`, `GOOGLE_APPLICATION_CREDENTIALS`, `npx firebase deploy --only hosting,firestore:rules,storage --non-interactive`. Роль сервис-аккаунта: Firebase Admin.

Тесты правил (минимум): чужой не делает list/get полной пары; create только 64-hex и себя в a; третий не входит; чужой не читает сообщения/фото/presence; нельзя подделать side/senderId/createdAt, текст > 4000 отклонён; получатель ставит readAt один раз, текст не меняет; отправитель не ставит себе readAt; сброс второго → новый uid занимает слот; фото 11 МБ / text/plain / перезапись — отказ.

## Риски и цена
- **Не E2E:** переписку технически видит владелец проекта Firebase (Дамир) и Google. E2E — v2.
- **Blaze обязателен** для Storage. Для двоих — в бесплатных лимитах (Firestore 50k чтений/20k записей в день; heartbeat ≈ 150 записей/час онлайн). Поставить бюджет-оповещение $1.
- Кто узнал код, пока есть свободный слот, — войдёт. Код не пересылать открыто; после входа второго слотов нет.
- Ссылка `getDownloadURL` содержит токен и действует без правил — не пересылать её.
- Анонимный аккаунт теряется при очистке данных браузера/«приватном режиме» — решено сбросом слота. Не включать авто-удаление анонимных аккаунтов (Identity Platform).
- Cross-service правила Storage: при первом деплое `storage.rules` дать разрешение (консоль Firebase → Storage → Rules предложит) — один раз руками на Выпуске.
- App Check (reCAPTCHA Enterprise) — по желанию в v1.1: защита от чужих скриптов с нашим web-ключом.
- iOS Safari: PWA работает, но push-уведомлений в v1 нет (их и нет в ТЗ).

## Задачи разработчикам (по порядку)
1. `package.json`, `firebase.json`, `.firebaserc` (заглушка id), тесты правил `firebase/tests/rules.test.mjs`; CI test-шаг зелёный.
2. `js/firebase.js` + `firebase-config.js` (эмуляторы на localhost), `pair.js`: генерация/хеш кода, вход/создание/занятие слота/сброс.
3. Экран входа (создать код / ввести код, копировать код) — тёмная бордо-розовая тема.
4. `chat.js` + UI: лента, отправка текста, время, галочки доставлено/прочитано, офлайн-кеш.
5. `presence.js`: онлайн и «печатает».
6. `photos.js`: выбор, загрузка с прогрессом, показ, ошибка > 10 МБ.
7. PWA: manifest, иконки, `sw.js`, `offline.html`; проверка 360/1280 px и двух вкладок (webapp-testing).
8. Workflow: test + deploy в Firebase Hosting вместо Cloudflare.
