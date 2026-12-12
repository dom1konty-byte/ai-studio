# {{NAME}}

{{TYPE}} · папка `projects/{{SLUG}}/` · ветка `{{SLUG}}`

{{ABOUT}}

Веб-приложение на Firebase (бэкенд: аккаунты, база, хранилище). Навык `firebase`.
- Папка сайта: `site/` (HTML + JS + Firebase SDK).
- Ключи Firebase — в `site/js/firebase-config.js` (web-ключи публичные, это нормально; данные защищают правила в `firestore.rules`).
- Правила безопасности: `firestore.rules` — ГЛАВНОЕ, проверяет security-auditor.
- Локально: `python3 -m http.server -d site 8000` → http://localhost:8000
- Деплой: Firebase Hosting или Cloudflare Pages.
