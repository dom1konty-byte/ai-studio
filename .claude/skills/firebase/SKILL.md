---
name: firebase
description: Бесплатный облачный бэкенд Firebase для приложений и веб-проектов — аккаунты (Auth), база в реальном времени (Firestore), хранилище файлов (Storage), хостинг сайтов (Hosting), пуш-уведомления (FCM) и правила безопасности. Использовать, когда проекту нужен сервер, вход пользователей, чат, синхронизация данных между устройствами.
---
# Firebase (бесплатный бэкенд)

Firebase — сервер от Google: аккаунты, база, файлы, хостинг, пуши. Бесплатный тариф **Spark** хватает для личных проектов и небольших приложений. Нужен аккаунт Google.

## Что когда брать
| Нужно | Сервис |
|---|---|
| Вход пользователей | **Auth** (анонимный, почта, Google, телефон) |
| Данные в реальном времени (чат, списки, синхронизация) | **Firestore** |
| Фото, файлы | **Storage** |
| Разместить сайт/веб-приложение | **Hosting** |
| Пуш-уведомления | **Cloud Messaging (FCM)** |

## Ключи — важно
- **Web-ключи Firebase (apiKey, projectId и т.п.) — ПУБЛИЧНЫЕ**, их можно держать в коде/репозитории. Это не секрет: они только адресуют проект.
- **Защищают данные НЕ ключи, а правила безопасности** (Security Rules). Это главное: без правильных правил любой прочитает чужие данные.
- **Приватные** (service account JSON для сервера/CI) — наоборот, секрет: только в GitHub Secrets, никогда в код.

## Настройка (Дамир, один раз, по шагам)
1. console.firebase.google.com → **Create project** → имя → можно без Google Analytics.
2. **Build → Firestore Database** → Create → начать в **production mode** (правила закроем сами).
3. **Build → Authentication** → Get started → включить нужный способ (для чата на двоих — **Anonymous**).
4. **Build → Storage** (если нужны фото) → включить.
5. Значок шестерёнки → **Project settings** → раздел «Your apps» → **Web (</>)** → зарегистрировать → скопировать объект `firebaseConfig` (это и есть публичные ключи) → отдать разработчику / вставить в `site/js/firebase-config.js`.
6. Для CI-деплоя (необязательно): создать **service account** (Project settings → Service accounts → Generate key) → JSON в GitHub Secret `FIREBASE_SERVICE_ACCOUNT` (это секрет!).

## Правила безопасности (самое важное — делает разработчик, проверяет security-auditor)
- По умолчанию запрещено всё. Открывать доступ ТОЧЕЧНО.
- Пример для чата на двоих (пара по коду): читать/писать сообщения пары может только тот, кто вошёл и состоит в этой паре:
```
rules_version = '2';
service cloud.firestore {
  match /databases/{db}/documents {
    match /pairs/{pairId} {
      allow read: if request.auth != null && request.auth.uid in resource.data.members;
      match /messages/{msg} {
        allow read, create: if request.auth != null
          && request.auth.uid in get(/databases/$(db)/documents/pairs/$(pairId)).data.members;
      }
    }
  }
}
```
- Никогда не оставлять `allow read, write: if true` в проде. Тесты правил — обязательны (эмулятор Firestore или ручная проверка: чужой аккаунт не читает чужое).

## Лимиты бесплатного тарифа (сказать Дамиру)
- Firestore: ~50 000 чтений и 20 000 записей в день, 1 ГБ данных — для личного чата с запасом.
- Storage: 5 ГБ, Hosting: 10 ГБ трафика/мес. Хватает.
- Превысишь — Google попросит привязать карту (тариф Blaze), но для двоих это не грозит.

## Деплой
- Веб: **Firebase Hosting** (`firebase deploy`) или наш обычный **Cloudflare Pages** — сайт статичный, Firebase нужен только как база из браузера.
- В CI: через service account из секрета.

## Готово, когда
Вход работает, данные идут в реальном времени, правила закрывают чужое (проверено вторым аккаунтом), ключи web — в коде, service account — только в секретах.
