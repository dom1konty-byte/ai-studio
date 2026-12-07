import 'dart:convert';

import 'catalog.dart';
import 'media.dart';
import 'stats.dart';
import 'studio.dart';

/// Сообщения агента → телефон.
sealed class ServerMessage {
  const ServerMessage();
}

class HelloMsg extends ServerMessage {
  const HelloMsg({
    required this.name,
    required this.nonce,
    required this.proto,
  });
  final String name;
  final String nonce;
  final int proto;
}

class PairedMsg extends ServerMessage {
  const PairedMsg(this.token);
  final String token;
}

/// Успешный вход (после `auth`).
class AuthedMsg extends ServerMessage {
  const AuthedMsg();
}

/// `{t:"media", media:{...}|null}` — [media] null, когда ничего не играет.
/// Агент шлёт `coverPng` только при смене дорожки: [coverIncluded] false — обложка прежняя (null в поле — обложки нет).
class MediaMsg extends ServerMessage {
  const MediaMsg(this.media, {this.coverIncluded = true});
  final MediaState? media;
  final bool coverIncluded;
}

class StudioMsg extends ServerMessage {
  const StudioMsg(this.studio);
  final StudioState studio;
}

class StatsMsg extends ServerMessage {
  const StatsMsg(this.stats);
  final Stats stats;
}

class CatalogMsg extends ServerMessage {
  const CatalogMsg(this.catalog);
  final Catalog catalog;
}

/// `{t:"audio", volume, muted, current, devices:[{id,name}]}` — изменения звука после входа.
class AudioMsg extends ServerMessage {
  const AudioMsg(this.audio);
  final AudioState audio;
}

class ResultMsg extends ServerMessage {
  const ResultMsg({required this.n, required this.ok, this.error});
  final int n;
  final bool ok;
  final String? error;
}

class ConfirmMsg extends ServerMessage {
  const ConfirmMsg({required this.n, required this.nonce, required this.ttl});
  final int n;
  final String nonce;
  final int ttl;
}

/// `{t:"error", error:<код>}`: auth_failed, bad_pin, pin_burned, pin_expired, pairing_closed, too_many_devices.
class ErrorMsg extends ServerMessage {
  const ErrorMsg(this.code);
  final String code;
}

class UnknownMsg extends ServerMessage {
  const UnknownMsg();
}

/// Разбор текста от агента. Мусор → [UnknownMsg], исключений нет.
ServerMessage parseServerMessage(String text) {
  try {
    final j = jsonDecode(text);
    if (j is! Map) return const UnknownMsg();
    final m = j.cast<String, Object?>();
    switch (m['t']) {
      case 'hello':
        final nonce = m['nonce'];
        if (nonce is! String) return const UnknownMsg();
        return HelloMsg(
          name: m['name'] is String ? m['name']! as String : '',
          nonce: nonce,
          proto: m['proto'] is int ? m['proto']! as int : 0,
        );
      case 'paired':
        final token = m['token'];
        return token is String ? PairedMsg(token) : const UnknownMsg();
      case 'authed':
        return const AuthedMsg();
      case 'media':
        final inner = m['media'];
        if (inner is! Map) return const MediaMsg(null);
        final fields = inner.cast<String, Object?>();
        return MediaMsg(
          MediaState.fromJson(fields),
          coverIncluded: fields.containsKey('coverPng'),
        );
      case 'audio':
        return AudioMsg(AudioState.fromJson(m));
      case 'studio':
        return StudioMsg(StudioState.fromJson(m));
      case 'stats':
        return StatsMsg(Stats.fromJson(m));
      case 'catalog':
        return CatalogMsg(Catalog.fromJson(m));
      case 'result':
        final n = m['n'];
        if (n is! int) return const UnknownMsg();
        return ResultMsg(
          n: n,
          ok: m['ok'] == true,
          error: m['error'] is String ? m['error']! as String : null,
        );
      case 'confirm':
        final n = m['n'];
        final nonce = m['nonce'];
        if (n is! int || nonce is! String) return const UnknownMsg();
        return ConfirmMsg(
          n: n,
          nonce: nonce,
          ttl: m['ttl'] is int ? m['ttl']! as int : 15,
        );
      case 'error':
        return ErrorMsg(m['error'] is String ? m['error']! as String : '');
    }
  } on FormatException {
    return const UnknownMsg();
  }
  return const UnknownMsg();
}
