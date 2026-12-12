# Выпуск: что сделать в Firebase (один раз)

Деплой идёт из GitHub Actions после слияния в `main`, если задан секрет `FIREBASE_SERVICE_ACCOUNT`. Без секрета деплой пропускается.

1. console.firebase.google.com: создать проект.
2. Тариф Blaze (нужен Storage). В Google Cloud, раздел Billing, Budgets: бюджет-оповещение $1.
3. Build, Authentication: включить вход Anonymous.
4. Build, Firestore Database: создать базу (режим production, регион рядом).
5. Build, Storage: создать бакет.
6. Project settings, Your apps, Web app: скопировать конфиг в `site/js/firebase-config.js`.
7. Project ID записать в `.firebaserc` (`projects.default`) или в переменную репозитория `FIREBASE_PROJECT_ID`.
8. Сервис-аккаунт (Google Cloud, IAM): роли `Firebase Hosting Admin` и `Firebase Rules Admin`. Роль Cloud Datastore Index Admin не нужна, индексы не деплоим. Создать JSON-ключ.
9. Содержимое ключа целиком: секрет репозитория `FIREBASE_SERVICE_ACCOUNT`. Файл ключа в git не класть.
10. Правила Storage читают Firestore (cross-service rules). При первом деплое правил Firebase CLI предложит выдать Storage доступ к Firestore: ответить «да». Если деплой из Actions пишет про права, один раз выполнить `npx firebase deploy --only storage` с компьютера Дамира под своей учёткой (`npx firebase login`).
11. Скачивание фото из чата (кнопка «Скачать») ходит на бакет с другого домена, нужен CORS. Файл `cors.json`:
    `[{"origin":["https://<проект>.web.app","https://<проект>.firebaseapp.com"],"method":["GET"],"maxAgeSeconds":3600}]`
    Команда: `gsutil cors set cors.json gs://<бакет>`
12. Проверка: открыть сайт на двух устройствах, создать код, войти вторым, отправить текст и фото.
