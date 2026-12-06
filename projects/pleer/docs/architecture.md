# Архитектура — «Волна» (v1)

**Решение простыми словами:** одно Flutter-приложение без сервера. Музыку находит системный каталог Android (MediaStore), играет just_audio внутри фонового сервиса audio_service. Плейлисты, избранное и последний трек хранятся в памяти телефона как маленький JSON-файл.

## Стек
- **flutter_riverpod** (без кодогенерации): состояние экранов. Легко подменять сервисы фейками в тестах.
- **just_audio**: воспроизведение. Очередь через `ConcatenatingAudioSource` (или `setAudioSources` в новых версиях), `setShuffleModeEnabled`, `setLoopMode`.
- **audio_service**: фон, уведомление, шторка, экран блокировки. Один класс `WolnaAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler` поверх just_audio.
- **audio_session**: `AudioSessionConfiguration.music()`. Фокус звука, пауза при отключении наушников (`becomingNoisyEventStream`), тише или пауза при звонке (`interruptionEventStream`).
- **on_audio_query_pluse** (живой форк on_audio_query, обновлён под Android 13+): сканер и теги. Используется только внутри `MediaStoreScanner`.
- **shared_preferences** + JSON: плейлисты, избранное, недавнее, последний трек и позиция. Данных мало (ID треков), база не нужна.
- **Цвет от обложки:** встроенный `ColorScheme.fromImageProvider(provider: MemoryImage(art), brightness: Brightness.dark)` без отдельного пакета. Обложку даёт `queryArtwork`.
- **permission_handler**: запрос `audio`/`storage` и `notification`.

Отвергнуты:
- provider: проще, но слабее для тестов и асинхронных данных.
- on_audio_query 2.9.0: не обновлялся с 2023, ломается на AGP 8 (нет namespace).
- on_audio_query_forked: старее, чем pluse.
- Свой MediaStore через Kotlin: лишний нативный код. Это запасной план, интерфейс сканера уже готов к нему.
- sqflite/hive: лишняя сложность для пары сотен ID.
- palette_generator: снят с поддержки (discontinued).

## Структура `lib/`
```
main.dart                  // AudioService.init → ProviderScope → App
app/                       // theme.dart (тёмная), router, app.dart
models/                    // Track, Playlist (fromJson/toJson), PlayerState
data/
  scanner.dart             // abstract class TrackScanner { Future<List<Track>> scan(); Future<Uint8List?> artwork(int id); }
  media_store_scanner.dart // реализация на on_audio_query_pluse, фильтр расширений mp3/m4a/flac/wav/ogg
  library_repository.dart  // группировка: альбомы, исполнители, папки (из пути файла), поиск
audio/
  audio_handler.dart       // WolnaAudioHandler: очередь, shuffle/repeat, MediaItem для уведомления
  player_engine.dart       // abstract PlayerEngine — тонкая обёртка над AudioPlayer (для фейка в тестах)
  session.dart             // настройка audio_session
storage/
  prefs_store.dart         // abstract KeyValueStore + реализация на shared_preferences
  playlists_repo.dart, favorites_repo.dart, recent_repo.dart, resume_repo.dart
state/                     // Riverpod providers: library, player, playlists, favorites, recent, coverColor
ui/screens/                // permission, home(tabs), player, queue, playlists, playlist_detail, search, favorites, recent
ui/widgets/                // mini_player, track_tile, cover_art
```
Слои: экраны → providers (state) → репозитории/handler → пакеты. Экраны не вызывают пакеты напрямую.

## Данные
- `Track{id, title, artist, album, albumId, path, durationMs}`. В хранилище пишем только `id`. После каждого скана сверяем с библиотекой: пропавшие треки молча выкидываем.
- Ключи prefs: `playlists` (JSON-список `{id,name,trackIds[]}`), `favorites` (ids), `recent` (ids, макс. 50), `resume` (`{queueIds, index, positionMs, shuffle, loop}`). Позицию сохраняем раз в 5 с и при паузе.
- На сервер не уходит ничего.

## Android
- `minSdk 24`, `compileSdk`/`targetSdk` = `flutter.compileSdkVersion` (36). AGP 8+, Kotlin.
- `MainActivity extends AudioServiceActivity` (Kotlin: `class MainActivity: AudioServiceActivity()`).
- Manifest, разрешения: `READ_MEDIA_AUDIO`, `READ_EXTERNAL_STORAGE` (`android:maxSdkVersion="32"`), `POST_NOTIFICATIONS`, `WAKE_LOCK`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`.
- `<service android:name="com.ryanheise.audioservice.AudioService" android:foregroundServiceType="mediaPlayback" android:exported="true">` с intent-filter `android.media.browse.MediaBrowserService`.
- `<receiver android:name="com.ryanheise.audioservice.MediaButtonReceiver" android:exported="true">` с intent-filter `android.intent.action.MEDIA_BUTTON`.
- Release: `minifyEnabled false` (проще; иначе нужны правила R8 для плагинов).

## Тесты без телефона
- `FakeScanner`: фильтр расширений, группировка альбомы/исполнители/папки, поиск.
- `FakePlayerEngine` в `WolnaAudioHandler`: next/prev на краях, shuffle/repeat, удаление из очереди, восстановление `resume`.
- Репозитории на `SharedPreferences.setMockInitialValues`: создать/переименовать/удалить плейлист, reorder, избранное, недавнее (лимит, без дублей).
- Widget-тесты экранов с переопределёнными providers.

## Риски
- **on_audio_query_pluse:** форк от одного автора без проверенного издателя. Зафиксировать версию (`3.0.7`). Если сборка сломается → свой Kotlin-канал к MediaStore на ~100 строк за тем же `TrackScanner`.
- **Фон на Xiaomi/Huawei/Samsung:** система может убить сервис. Проверить на телефоне Дамира; при нужде подсказать «не ограничивать батарею».
- **Android 14+:** без `foregroundServiceType="mediaPlayback"` приложение падает при старте сервиса.
- Обложки читаются медленно: кешировать в памяти по `albumId`.
- Стоимость: 0 ₽, всё офлайн.

## Задачи разработчикам (по порядку)
1. Каркас: pubspec, Manifest, `AudioServiceActivity`, тёмная тема, Riverpod, экран разрешений.
2. `TrackScanner` + `MediaStoreScanner` + `LibraryRepository`, вкладки главного экрана, тесты на фейке.
3. `PlayerEngine` + `WolnaAudioHandler` + audio_session, экран плеера и мини-плеер, тесты очереди.
4. Очередь (просмотр, удаление), shuffle/repeat.
5. Хранилище: плейлисты (reorder), избранное, недавнее, resume, тесты.
6. Поиск, цвет фона от обложки.
7. Сборка APK в CI, проверка на телефоне: фон, шторка, наушники, звонок.
