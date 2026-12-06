import 'dart:convert';

import 'package:crypto/crypto.dart';

/// HMAC-SHA256(ключ = текст токена в UTF-8, данные = UTF-8), результат — hex в нижнем регистре.
String hmacHex(String token, String data) {
  return Hmac(sha256, utf8.encode(token)).convert(utf8.encode(data)).toString();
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
