import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../services/qr_scanner.dart';
import '../theme.dart';

/// Настоящий сканер: открывает экран камеры. Разрешение CAMERA система спрашивает при запуске камеры.
class CameraQrScanner implements QrScanner {
  const CameraQrScanner();

  @override
  Future<QrScanResult> scan(BuildContext context) async {
    final r = await Navigator.of(context).push<QrScanResult>(
      MaterialPageRoute(builder: (_) => const QrScanScreen()),
    );
    return r ?? const QrScanResult(QrScanStatus.cancelled);
  }
}

class QrScanScreen extends StatefulWidget {
  const QrScanScreen({super.key});

  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<QrScanScreen> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _done = false;

  void _finish(QrScanResult r) {
    if (_done || !mounted) return;
    _done = true;
    Navigator.of(context).pop(r);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: (capture) {
              for (final b in capture.barcodes) {
                final v = b.rawValue;
                if (v != null && v.isNotEmpty) {
                  _finish(QrScanResult(QrScanStatus.scanned, v));
                  return;
                }
              }
            },
            errorBuilder: (context, error) {
              final denied =
                  error.errorCode == MobileScannerErrorCode.permissionDenied;
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => _finish(
                  QrScanResult(
                    denied ? QrScanStatus.denied : QrScanStatus.unavailable,
                  ),
                ),
              );
              return const SizedBox.shrink();
            },
          ),
          const Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'Наведите камеру на QR в окне «Подключить телефон»',
                style: TextStyle(color: C.text, fontSize: 14),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: IconButton(
                tooltip: 'Назад',
                icon: const Icon(Icons.arrow_back, color: C.text),
                onPressed: () =>
                    _finish(const QrScanResult(QrScanStatus.cancelled)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
