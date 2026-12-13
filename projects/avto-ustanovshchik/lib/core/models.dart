import 'dart:convert';

enum Source { winget, url, github }

final _idRe = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._+-]{0,127}$');
final _argRe = RegExp(r'^(/|--?)[A-Za-z][A-Za-z0-9_:=.-]*$');

bool validWingetId(String id) => _idRe.hasMatch(id);

/// Ключи тишины (пусто — определяются по файлу): каждый токен вида /S, /VERYSILENT, --quiet, /D=x; без кавычек и `&|;<>`.
bool validSilentArgs(String s) {
  final t = s.trim();
  return t.isEmpty || t.split(RegExp(r'\s+')).every(_argRe.hasMatch);
}

/// https, непустой host, без логина и пароля.
bool validUrl(String s) {
  final u = Uri.tryParse(s);
  return u != null && u.scheme == 'https' && u.host.isNotEmpty && u.userInfo.isEmpty;
}

class Program {
  const Program({
    required this.name,
    required this.group,
    required this.source,
    this.wingetId,
    this.url,
    this.assetMask,
    this.silentArgs = '',
    this.custom = false,
  });

  final String name;
  final String group;
  final Source source;
  final String? wingetId;
  final String? url;
  final String? assetMask;
  final String silentArgs;
  final bool custom;

  /// Уникальный ключ программы в списке.
  String get key => source == Source.winget ? 'w:$wingetId' : 'u:$url';

  String get subtitle => switch (source) {
        Source.winget => '$wingetId · winget',
        Source.github => 'ссылка · GitHub',
        Source.url => 'ссылка',
      };

  Map<String, dynamic> toJson() => {
        'name': name,
        'group': group,
        'source': source.name,
        if (wingetId != null) 'wingetId': wingetId,
        if (url != null) 'url': url,
        if (assetMask != null) 'assetMask': assetMask,
        'silentArgs': silentArgs,
      };

  /// Бросает [FormatException], если запись неверная. Импортированное всегда custom.
  factory Program.fromJson(Object? json) {
    if (json is! Map) throw const FormatException('Запись не объект');
    String? str(String k) {
      final v = json[k];
      if (v == null) return null;
      if (v is! String) throw FormatException('Поле $k не строка');
      return v;
    }

    final name = str('name')?.trim() ?? '';
    final group = str('group')?.trim() ?? '';
    if (name.isEmpty || group.isEmpty) {
      throw const FormatException('Нет названия или группы');
    }
    final source = Source.values.asNameMap()[str('source')];
    if (source == null) throw const FormatException('Неизвестный источник');
    final id = str('wingetId');
    final url = str('url');
    if (source == Source.winget && (id == null || !validWingetId(id))) {
      throw const FormatException('Неверный wingetId');
    }
    if (source != Source.winget && (url == null || !validUrl(url))) {
      throw const FormatException('Нужна ссылка https://');
    }
    final args = (str('silentArgs') ?? '').trim();
    if (!validSilentArgs(args)) throw const FormatException('Неверные ключи тишины');
    return Program(
      name: name,
      group: group,
      source: source,
      wingetId: id,
      url: url,
      assetMask: str('assetMask'),
      silentArgs: args,
      custom: true,
    );
  }
}

String encodePrograms(List<Program> list) => const JsonEncoder.withIndent('  ')
    .convert({'version': 1, 'programs': [for (final p in list) p.toJson()]});

/// Разбор файла списка. Плохие записи пропускаются; [FormatException] — если файл не список.
List<Program> decodePrograms(String text) {
  final Object? data;
  try {
    data = jsonDecode(text);
  } on FormatException {
    throw const FormatException('Файл не JSON');
  }
  final list = data is Map ? data['programs'] : data;
  if (list is! List) throw const FormatException('Нет списка programs');
  final res = <Program>[];
  for (final e in list) {
    try {
      res.add(Program.fromJson(e));
    } on FormatException {
      continue;
    }
  }
  return res;
}

enum InstallOutcome { installed, alreadyInstalled }

/// Понятная пользователю причина, почему программа не поставилась.
class InstallException implements Exception {
  InstallException(this.message);
  final String message;
  @override
  String toString() => message;
}
