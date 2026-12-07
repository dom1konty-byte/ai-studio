import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Ключ HMAC = SHA-256(UTF-8 строки токена): агент хранит только этот хеш, сам токен по сети не уходит.
List<int> macKey(String token) => sha256.convert(utf8.encode(token)).bytes;

/// mac = lower-hex(HMAC-SHA256(macKey(token), UTF-8(данные))). Совпадает с `AgentCrypto.Mac` в агенте (C#).
String hmacHex(String token, String data) {
  return Hmac(sha256, macKey(token)).convert(utf8.encode(data)).toString();
}

String authMessage({
  required String device,
  required String token,
  required String nonce,
}) => jsonEncode({'t': 'auth', 'device': device, 'mac': hmacHex(token, nonce)});

/// Привязка PIN к сертификату (защита от подмены при сопряжении):
/// cb = lower-hex(HMAC-SHA256(key = UTF-8(pin), UTF-8(отпечаток сертификата))), отпечаток — SHA-256 от DER, hex без двоеточий.
String pairBinding(String pin, String certSha256) =>
    Hmac(sha256, utf8.encode(pin)).convert(utf8.encode(certSha256)).toString();

String pairMessage({
  required String pin,
  required String device,
  required String certSha256,
}) => jsonEncode({
  't': 'pair',
  'pin': pin,
  'device': device,
  'cb': pairBinding(pin, certSha256),
});

/// Версия протокола, которую понимает приложение.
const supportedProto = 1;

/// Через сколько подряд неудачных подключений искать ПК заново по UDP (мог смениться IP).
const rediscoverAfterFailures = 3;

/// Сколько держать отправленное значение громкости/mute, пока агент не подтвердил его сообщением audio.
const optimisticHold = Duration(milliseconds: 2500);

String cmdMessage(int n, String action, [Map<String, Object?>? args]) =>
    jsonEncode({
      't': 'cmd',
      'n': n,
      'action': action,
      if (args != null) 'args': args,
    });

/// Второй шаг выключения/сна: `{action: "<действие>_confirm", nonce, mac: HMAC(token, "<действие>:"+nonce)}`.
String confirmCmdMessage({
  required int n,
  required String action,
  required String nonce,
  required String token,
}) => jsonEncode({
  't': 'cmd',
  'n': n,
  'action': '${action}_confirm',
  'nonce': nonce,
  'mac': hmacHex(token, '$action:$nonce'),
});

/// Порядок пауз переподключения.
const reconnectDelays = [
  Duration(seconds: 1),
  Duration(seconds: 2),
  Duration(seconds: 5),
  Duration(seconds: 10),
];

const discoverPort = 47801;
const discoverRequest = 'PKPANEL_DISCOVER 1';

/// Действия «Что играет» (белый список агента).
abstract class MediaAction {
  static const prev = 'media_prev';
  static const next = 'media_next';
  static const playPause = 'media_playpause';

  /// «+20»: перемотка на 20 секунд вперёд, без аргументов.
  static const seekForward20 = 'media_seek_fwd20';

  /// «−20»: перемотка на 20 секунд назад, без аргументов.
  static const seekBack20 = 'media_seek_back20';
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
