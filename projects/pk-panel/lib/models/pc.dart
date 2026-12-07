import 'dart:convert';

/// ПК, найденный в сети (ответ на UDP-поиск).
class DiscoveredPc {
  const DiscoveredPc({
    required this.agentId,
    required this.name,
    required this.ip,
    required this.port,
  });

  final String agentId;
  final String name;
  final String ip;
  final int port;

  /// Разбор ответа агента `{agentId, name, port, proto}`; ip берётся из адреса отправителя.
  static DiscoveredPc? fromReply(String text, String ip) {
    try {
      final j = jsonDecode(text);
      if (j is! Map) return null;
      final id = j['agentId'];
      final name = j['name'];
      final port = j['port'];
      if (id is! String || name is! String || port is! int) return null;
      if (j['proto'] != null && j['proto'] != 1) return null;
      return DiscoveredPc(agentId: id, name: name, ip: ip, port: port);
    } on FormatException {
      return null;
    }
  }
}

/// Сопряжённый ПК: хранится в защищённом хранилище.
class PairedPc {
  const PairedPc({
    required this.agentId,
    required this.name,
    required this.ip,
    required this.port,
    required this.certSha256,
    required this.token,
  });

  final String agentId;
  final String name;
  final String ip;
  final int port;
  final String certSha256;
  final String token;

  Map<String, Object?> toJson() => {
    'agentId': agentId,
    'name': name,
    'ip': ip,
    'port': port,
    'certSha256': certSha256,
    'token': token,
  };

  static PairedPc? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['agentId'];
    final name = j['name'];
    final ip = j['ip'];
    final port = j['port'];
    final cert = j['certSha256'];
    final token = j['token'];
    if (id is! String ||
        name is! String ||
        ip is! String ||
        port is! int ||
        cert is! String ||
        token is! String) {
      return null;
    }
    return PairedPc(
      agentId: id,
      name: name,
      ip: ip,
      port: port,
      certSha256: cert,
      token: token,
    );
  }
}
