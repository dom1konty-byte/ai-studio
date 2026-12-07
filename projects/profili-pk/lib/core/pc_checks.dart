import '../models/action_config.dart';
import '../platform/apis.dart' show PcCheckRaw;
import '../platform/open_whitelist.dart';

// «Проверка ПК для игр»: чистые функции «прочитанные значения -> статус». Ничего не меняем.

enum CheckStatus { ok, warn, unknown }

extension CheckStatusIcon on CheckStatus {
  String get icon => switch (this) {
        CheckStatus.ok => '✅',
        CheckStatus.warn => '⚠️',
        CheckStatus.unknown => '❔',
      };
}

/// Кнопка пункта: страница настроек Windows или сайт производителя.
class CheckAction {
  const CheckAction.settings(this.target, this.label) : web = false;
  const CheckAction.web(this.target, this.label) : web = true;
  final String target;
  final String label;
  final bool web;
}

class CheckResult {
  const CheckResult(this.id, this.title, this.status, this.text, [this.action]);
  final String id;
  final String title;
  final CheckStatus status;

  /// Пояснение одной строкой.
  final String text;
  final CheckAction? action;
}

const _openSetting = 'Открыть настройку';

CheckResult checkGameMode(int? value) {
  const act = CheckAction.settings('ms-settings:gaming-gamemode', _openSetting);
  // Нет значения = включён (так по умолчанию в Windows).
  if (value == null || value != 0) {
    return const CheckResult('gamemode', 'Режим игры', CheckStatus.ok, 'Включён: Windows отдаёт ресурсы игре', act);
  }
  return const CheckResult('gamemode', 'Режим игры', CheckStatus.warn, 'Выключен: Windows не выделяет ресурсы игре', act);
}

CheckResult checkGameDvr(int? gameDvr, int? appCapture) {
  const act = CheckAction.settings('ms-settings:gaming-gamedvr', _openSetting);
  if (gameDvr == null && appCapture == null) {
    return const CheckResult('dvr', 'Фоновая запись Xbox', CheckStatus.unknown, 'Не удалось проверить', act);
  }
  if (gameDvr == 1 || appCapture == 1) {
    return const CheckResult(
        'dvr', 'Фоновая запись Xbox', CheckStatus.warn, 'Включена: запись видео в фоне отнимает часть мощности', act);
  }
  return const CheckResult('dvr', 'Фоновая запись Xbox', CheckStatus.ok, 'Выключена', act);
}

CheckResult checkHwScheduling(int? mode) {
  const act = CheckAction.settings('ms-settings:display-advancedgraphics', _openSetting);
  const title = 'Аппаратное ускорение планирования GPU';
  if (mode == null) {
    return const CheckResult('hwsch', title, CheckStatus.unknown,
        'Не удалось проверить (возможно, видеокарта или драйвер не поддерживают)', act);
  }
  if (mode == 2) return const CheckResult('hwsch', title, CheckStatus.ok, 'Включено', act);
  if (mode == 1) {
    return const CheckResult('hwsch', title, CheckStatus.warn, 'Выключено: в играх может быть чуть меньше кадров', act);
  }
  return const CheckResult('hwsch', title, CheckStatus.unknown, 'Не удалось проверить', act);
}

/// Разбор «VRROptimizeEnable=1; SwapEffectUpgradeEnable=1;» в пары.
Map<String, String> parseGpuPrefs(String text) {
  final res = <String, String>{};
  for (final part in text.split(';')) {
    final i = part.indexOf('=');
    if (i <= 0) continue;
    res[part.substring(0, i).trim().toLowerCase()] = part.substring(i + 1).trim();
  }
  return res;
}

CheckResult checkVrr(String? prefs) {
  const act = CheckAction.settings('ms-settings:display-advancedgraphics', _openSetting);
  const title = 'Переменная частота и оптимизации оконных игр';
  if (prefs == null || prefs.trim().isEmpty) {
    return const CheckResult('vrr', title, CheckStatus.unknown, 'Не удалось проверить', act);
  }
  final m = parseGpuPrefs(prefs);
  final vrr = m['vrroptimizeenable'];
  final swap = m['swapeffectupgradeenable'];
  if (vrr == null && swap == null) {
    return const CheckResult('vrr', title, CheckStatus.unknown, 'Не удалось проверить', act);
  }
  if (vrr == '1' && swap != '0') {
    return const CheckResult('vrr', title, CheckStatus.ok, 'Включены', act);
  }
  if (vrr == '0' || swap == '0') {
    return const CheckResult('vrr', title, CheckStatus.warn, 'Выключены: оконные игры могут идти менее плавно', act);
  }
  return const CheckResult('vrr', title, CheckStatus.unknown, 'Не удалось проверить', act);
}

/// [current] — текущая частота, [maxHz] — максимум, который умеет экран.
CheckResult checkRefreshRate(int? current, int? maxHz) {
  const act = CheckAction.settings('ms-settings:display-advanced', _openSetting);
  const title = 'Частота экрана';
  if (current == null || maxHz == null || current <= 1) {
    return const CheckResult('refresh', title, CheckStatus.unknown, 'Не удалось проверить', act);
  }
  if (current < maxHz) {
    return CheckResult('refresh', title, CheckStatus.warn, 'Экран работает на $current Гц, а умеет $maxHz', act);
  }
  return CheckResult('refresh', title, CheckStatus.ok, 'Экран работает на $current Гц — максимум', act);
}

/// Наибольшая частота среди режимов с тем же разрешением, что сейчас; нет таких — среди всех.
int? maxRefreshHz(DisplayMode? current, List<DisplayMode> supported) {
  if (supported.isEmpty) return null;
  final same = current == null
      ? supported
      : supported.where((m) => m.width == current.width && m.height == current.height).toList();
  final list = same.isEmpty ? supported : same;
  return list.map((m) => m.hz).reduce((a, b) => a > b ? a : b);
}

enum GpuVendor { nvidia, amd, intel, other }

GpuVendor gpuVendor(String? provider, String? desc) {
  final t = '${provider ?? ''} ${desc ?? ''}'.toLowerCase();
  if (t.contains('nvidia') || t.contains('geforce')) return GpuVendor.nvidia;
  if (t.contains('advanced micro') || t.contains('amd') || t.contains('radeon') || RegExp(r'\bati\b').hasMatch(t)) {
    return GpuVendor.amd;
  }
  if (t.contains('intel')) return GpuVendor.intel;
  return GpuVendor.other;
}

/// «6-15-2023», «6/15/2023» (месяц-день-год, как пишет Windows) или «2023-06-15».
DateTime? parseDriverDate(String? text) {
  if (text == null) return null;
  final t = text.trim();
  final us = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})$').firstMatch(t);
  if (us != null) {
    final mo = int.parse(us.group(1)!);
    final d = int.parse(us.group(2)!);
    final y = int.parse(us.group(3)!);
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    return DateTime(y, mo, d);
  }
  final iso = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})').firstMatch(t);
  if (iso != null) {
    final y = int.parse(iso.group(1)!);
    final mo = int.parse(iso.group(2)!);
    final d = int.parse(iso.group(3)!);
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    return DateTime(y, mo, d);
  }
  return null;
}

const _months = [
  'января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря',
];

String _ruDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

CheckResult checkDriver({String? date, String? provider, String? desc, required DateTime now}) {
  const title = 'Драйвер видеокарты';
  final d = parseDriverDate(date);
  final vendor = gpuVendor(provider, desc);
  final isBasic = (desc ?? '').toLowerCase().contains('basic') || (provider ?? '').toLowerCase() == 'microsoft';
  if (d == null || isBasic) {
    return const CheckResult('driver', title, CheckStatus.unknown, 'Не удалось проверить');
  }
  final old = d.isBefore(DateTime(now.year, now.month - 6, now.day));
  final CheckAction? act = switch (vendor) {
    GpuVendor.nvidia => const CheckAction.web(nvidiaDriversUrl, 'Сайт NVIDIA'),
    GpuVendor.amd => const CheckAction.web(amdDriversUrl, 'Сайт AMD'),
    GpuVendor.intel => const CheckAction.web(intelDriversUrl, 'Сайт Intel'),
    GpuVendor.other => null,
  };
  if (old) {
    return CheckResult('driver', title, CheckStatus.warn, 'Драйвер от ${_ruDate(d)} — старше 6 месяцев', act);
  }
  return CheckResult('driver', title, CheckStatus.ok, 'Драйвер от ${_ruDate(d)} — свежий', act);
}

const _schemeHigh = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c';
const _schemeUltimate = 'e9a42b02-d5df-448d-aa00-03f14749eb61';
const _schemeBalanced = '381b4222-f694-41f0-9685-ff5bb260df2e';
const _schemeSaver = 'a1841308-3541-4fab-bc81-f71556f20b4a';

CheckResult checkPower(String? guid, [String? name]) {
  const title = 'Схема питания';
  if (guid == null) return const CheckResult('power', title, CheckStatus.unknown, 'Не удалось проверить');
  switch (guid.toLowerCase()) {
    case _schemeHigh:
    case _schemeUltimate:
      return const CheckResult('power', title, CheckStatus.ok, 'Высокая производительность');
    case _schemeBalanced:
      return const CheckResult('power', title, CheckStatus.ok, 'Сбалансированная — профиль игры включает высокую сам');
    case _schemeSaver:
      return const CheckResult('power', title, CheckStatus.warn, 'Экономия энергии — профиль игры включает высокую сам');
  }
  return CheckResult('power', title, CheckStatus.ok,
      '${name == null || name.isEmpty ? 'Своя схема' : name} — профиль игры включает высокую сам');
}

CheckResult checkDisk(int? free, int? total) {
  const act = CheckAction.settings('ms-settings:storagesense', _openSetting);
  const title = 'Свободное место на системном диске';
  if (free == null || total == null || total <= 0) {
    return const CheckResult('disk', title, CheckStatus.unknown, 'Не удалось проверить', act);
  }
  final gb = (free / (1024 * 1024 * 1024)).toStringAsFixed(0);
  final pct = (free * 100 / total).round();
  if (free * 10 < total) {
    return CheckResult('disk', title, CheckStatus.warn, 'Свободно $gb ГБ ($pct%) — меньше 10%, игры и Windows будут тормозить', act);
  }
  return CheckResult('disk', title, CheckStatus.ok, 'Свободно $gb ГБ ($pct%)', act);
}

/// Все 8 пунктов.
List<CheckResult> runPcChecks({
  required PcCheckRaw raw,
  required DisplayMode? currentMode,
  required List<DisplayMode> modes,
  required String? powerGuid,
  String? powerName,
  required DateTime now,
}) {
  return [
    checkGameMode(raw.gameMode),
    checkGameDvr(raw.gameDvrEnabled, raw.appCaptureEnabled),
    checkHwScheduling(raw.hwSchMode),
    checkVrr(raw.gpuPrefs),
    checkRefreshRate(currentMode?.hz, maxRefreshHz(currentMode, modes)),
    checkDriver(date: raw.driverDate, provider: raw.driverProvider, desc: raw.driverDesc, now: now),
    checkPower(powerGuid, powerName),
    checkDisk(raw.diskFree, raw.diskTotal),
  ];
}
