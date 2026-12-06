import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Ключ HMAC = SHA-256(UTF-8 строки токена): агент хранит только этот хеш, сам токен по сети не уходит.
List<int> macKey(String token) => sha256.convert(utf8.encode(token)).bytes;

/// mac = lower-hex(HMAC-SHA256(macKey(token), UTF-8(данные))). Совпадает с `AgentCrypto.Mac` в агенте (C#).
String hmacHex(String token, String data) {
  return Hmac(sha256, macKey(token)).convert(utf8.encode(data)).toString();
}

String authMessage({required String device, required String token, required String nonce}) =>
    jsonEncode({'t': 'auth', 'device': device, 'mac': hmacHex(token, nonce)});

String pairMessage({required String pin, required String device}) => jsonEncode({'t': 'pair', 'pin': pin, 'device': device});

String cmdMessage(int n, String action, [Map<String, Object?>? args]) =>
    jsonEncode({'t': 'cmd', 'n': n, 'action': action, if (args != null) 'args': args});

/// Второй шаг выключения/сна: `{action: "<действие>_confirm", nonce, mac: HMAC(token, "<действие>:"+nonce)}`.
String confirmCmdMessage({required int n, required String action, required String nonce, required String token}) =>
    jsonEncode({'t': 'cmd', 'n': n, 'action': '${action}_confirm', 'nonce': nonce, 'mac': hmacHex(token, '$action:$nonce')});

/// Порядок пауз переподключения.
const reconnectDelays = [Duration(seconds: 1), Duration(seconds: 2), Duration(seconds: 5), Duration(seconds: 10)];

const discoverPort = 47801;
const discoverRequest = 'PKPANEL_DISCOVER 1';

/// Действия «Что играет» (белый список агента).
abstract class MediaAction {
  static const prev = 'media_prev';
  static const next = 'media_next';
  static const playPause = 'media_playpause';
  /// «+20»: перемотка на 20 секунд вперёд, без аргументов.
  static const seekForward20 = 'media_seek_fwd20';
}

/// Человеческая причина по коду `result.error` агента.
String resultErrorReason(String? code) => switch (code) {
      'unknown_tile' => 'такой кнопки нет в агенте',
      'tile_unavailable' => 'файла нет на ПК',
      'unknown_device' => 'устройство звука не найдено',
      'confirm_failed' => 'подтверждение не прошло',
      'rate_limited' => 'слишком часто',
      'unknown_action' || 'bad_args' => 'агент не понял команду (обновите агент)',
      _ => '',
    };
