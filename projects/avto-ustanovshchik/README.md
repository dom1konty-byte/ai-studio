# Авто-установщик

Программа для Windows. После переустановки системы ставит нужные программы в один клик (через winget, по группам). Для софта, которого нет в winget, можно добавить прямую ссылку или GitHub Releases.

## Как установить
1. Откройте https://github.com/dom1konty-byte/ai-studio/releases и найдите релиз `avto-ustanovshchik-v1.0.0`.
2. Скачайте `AvtoUstanovshchik-1.0.0.zip`.
3. Распакуйте в постоянную папку, лучше `C:\Tools\AvtoUstanovshchik` (не в «Загрузки»).
4. Запустите `avto_ustanovshchik.exe`.
5. В окне Windows (UAC) нажмите «Да». Программе нужны права администратора.
6. Если SmartScreen пишет «Windows защитила ваш компьютер»: «Подробнее» → «Выполнить в любом случае». Программа не подписана, это нормально.

## Свой список
Сохраните свой список программ на флешку или в облако. После переустановки Windows откройте его в программе.

## Для разработки
- Платформа: `flutter create --platforms=windows --org com.aistudio --project-name avto_ustanovshchik .`
- Запуск на Windows: `flutter run -d windows`. Сборка: `flutter build windows --release`.
- CI: workflow `avto-ustanovshchik`. Ветка проекта даёт тестовый релиз `avto-ustanovshchik-test`, слияние в main даёт релиз `avto-ustanovshchik-v<версия>`.
