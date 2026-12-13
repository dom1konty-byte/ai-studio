# Авто-установщик

Программа Windows (заготовка) · папка `projects/avto-ustanovshchik/` · ветка `avto-ustanovshchik`

Программа для Windows: после переустановки системы ставит нужные программы в один клик через winget (по группам), плюс поддержка прямых ссылок/GitHub Releases для софта, которого нет в winget

- Создать платформу: `flutter create --platforms=windows --org com.aistudio --project-name avto_ustanovshchik .`
- Запуск (на Windows): `flutter run -d windows`. Сборка: `flutter build windows --release`.
- CI: Actions → «avto-ustanovshchik» → Run workflow → артефакт `avto-ustanovshchik-windows`.
