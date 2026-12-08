/// Данные из QR-кода окна PIN на ПК:
/// `pkpanel://pair?v=1&a=<agentId>&h=<ip,ip,ip>&p=<port>&f=<sha256>&n=<pin>&name=<имя>`.
class QrPairing {
  const QrPairing({
    required this.agentId,
    required this.hosts,
    required this.port,
    required this.certSha256,
    required this.pin,
    required this.name,
  });

  final String agentId;
  final List<String> hosts;
  final int port;

  /// SHA-256 сертификата ПК, hex в нижнем регистре, 64 символа.
  final String certSha256;
  final String pin;
  final String name;

  /// Строгий разбор; любое отклонение от формата — null.
  static QrPairing? parse(String text) {
    final Uri uri;
    try {
      uri = Uri.parse(text.trim());
    } on FormatException {
      return null;
    }
    if (uri.scheme != 'pkpanel' || uri.host != 'pair') return null;
    if (uri.hasPort || uri.userInfo.isNotEmpty || uri.path.isNotEmpty) {
      return null;
    }
    final Map<String, String> q;
    try {
      q = uri.queryParameters;
    } on FormatException {
      return null;
    }
    if (q['v'] != '1') return null;

    final agentId = q['a'];
    if (agentId == null ||
        agentId.isEmpty ||
        agentId.length > 64 ||
        !_idRe.hasMatch(agentId)) {
      return null;
    }

    final h = q['h'];
    if (h == null) return null;
    final hosts = h.split(',');
    if (hosts.isEmpty || hosts.length > 3) return null;
    if (!hosts.every(isIpv4) || hosts.toSet().length != hosts.length) {
      return null;
    }

    final ps = q['p'];
    if (ps == null || !_digits.hasMatch(ps) || ps.length > 5) return null;
    final port = int.parse(ps);
    if (port < 1 || port > 65535) return null;

    final f = q['f'];
    if (f == null || !_sha256Re.hasMatch(f)) return null;

    final n = q['n'];
    if (n == null || !_pinRe.hasMatch(n)) return null;

    var name = (q['name'] ?? '').trim();
    if (name.length > 64) name = name.substring(0, 64);
    if (name.isEmpty) name = hosts.first;

    return QrPairing(
      agentId: agentId,
      hosts: hosts,
      port: port,
      certSha256: f,
      pin: n,
      name: name,
    );
  }

  static final _idRe = RegExp(r'^[A-Za-z0-9._-]+$');
  static final _digits = RegExp(r'^[0-9]+$');
  static final _sha256Re = RegExp(r'^[0-9a-f]{64}$');
  static final _pinRe = RegExp(r'^[0-9]{6}$');
  static final _octet = RegExp(r'^(0|[1-9][0-9]{0,2})$');

  static bool isIpv4(String s) {
    final parts = s.split('.');
    return parts.length == 4 &&
        parts.every((p) => _octet.hasMatch(p) && int.parse(p) <= 255);
  }
}
