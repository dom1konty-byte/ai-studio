import 'package:material_ui/material_ui.dart';

enum QrScanStatus {
  /// Код считан, текст в [QrScanResult.text].
  scanned,

  /// Пользователь вернулся без кода.
  cancelled,

  /// Нет разрешения на камеру.
  denied,

  /// Камеры нет или она не запустилась.
  unavailable,
}

class QrScanResult {
  const QrScanResult(this.status, [this.text]);
  final QrScanStatus status;
  final String? text;
}

/// Сканер QR. Настоящий — экран с камерой, в тестах — фейк.
abstract class QrScanner {
  Future<QrScanResult> scan(BuildContext context);
}
