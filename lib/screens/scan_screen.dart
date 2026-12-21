import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../theme.dart';

/// Obrazovka pro načtení čárového kódu (EAN) kamerou.
/// Po úspěšném načtení vrátí řetězec s kódem přes Navigator.pop(context, ean).
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> with WidgetsBindingObserver {
  // Omezíme detekci na běžné potravinářské čárové kódy (EAN/UPC).
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    formats: const [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
    ],
  );

  // Pojistka proti opakovanému zpracování stejného snímku před zavřením obrazovky.
  bool _handled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Při odchodu aplikace na pozadí šetříme baterii a uvolníme kameru.
    if (!_controller.value.isInitialized) return;

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(_controller.stop());
    } else if (state == AppLifecycleState.resumed && !_handled) {
      unawaited(_controller.start());
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;

    String? rawCode;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue?.trim();
      if (value != null && value.isNotEmpty) {
        rawCode = value;
        break;
      }
    }

    if (rawCode == null) return;

    _handled = true;
    // Okamžitě zastavíme další skenování, aby nepřišel druhý snímek.
    unawaited(_controller.stop());

    if (!mounted) return;
    Navigator.of(context).pop(rawCode);
  }

  void _openManualEntry() {
    if (_handled) return;
    _handled = true;
    unawaited(_controller.stop());
    // Vrátíme null -> volající otevře AddItemScreen bez předvyplnění.
    Navigator.of(context).pop<String>(null);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Náhled kamery s ošetřením chyb a zamítnutých oprávnění.
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) {
              return _CameraErrorOverlay(
                error: error,
                onRetry: () {
                  _handled = false;
                  unawaited(_controller.start());
                },
                onManual: _openManualEntry,
              );
            },
          ),

          // Tmavá maska s průhledným oknem uprostřed (zelený rámeček).
          const _ScannerOverlay(),

          // Horní lišta: tlačítko zavřít (X) vpravo nahoře.
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Material(
                  color: Colors.black.withValues(alpha: 0.55),
                  shape: const CircleBorder(),
                  child: IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    tooltip: 'Zavřít skener',
                    onPressed: () {
                      if (_handled) return;
                      _handled = true;
                      unawaited(_controller.stop());
                      Navigator.of(context).pop<String>(null);
                    },
                  ),
                ),
              ),
            ),
          ),

          // Spodní část: bílé tlačítko „Zadat ručně“.
          SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    onPressed: _openManualEntry,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black87,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text(
                      'Zadat ručně',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScannerOverlay extends StatelessWidget {
  const _ScannerOverlay();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final boxWidth = (constraints.maxWidth * 0.78).clamp(240.0, 360.0);
        const boxHeight = 170.0;
        final left = (constraints.maxWidth - boxWidth) / 2;
        final top = (constraints.maxHeight - boxHeight) / 2 - 24;
        final scanRect = Rect.fromLTWH(left, top, boxWidth, boxHeight);

        return IgnorePointer(
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(painter: _ScannerMaskPainter(scanRect: scanRect)),
              Positioned(
                top: scanRect.bottom + 20,
                left: 24,
                right: 24,
                child: const Column(
                  children: [
                    Text(
                      'Namiř kameru na čárový kód',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Kód se načte automaticky',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70, fontSize: 14),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ScannerMaskPainter extends CustomPainter {
  const _ScannerMaskPainter({required this.scanRect});

  final Rect scanRect;

  @override
  void paint(Canvas canvas, Size size) {
    final fullRect = Offset.zero & size;
    final cutOut = RRect.fromRectAndRadius(scanRect, const Radius.circular(18));

    // Ztmavení okolí mimo snímací okno.
    final overlayPath = Path()
      ..addRect(fullRect)
      ..addRRect(cutOut)
      ..fillType = PathFillType.evenOdd;

    final maskPaint = Paint()..color = Colors.black.withValues(alpha: 0.62);
    canvas.drawPath(overlayPath, maskPaint);

    // Zelený rámeček uprostřed (kGreen z lib/theme.dart).
    final borderPaint = Paint()
      ..color = kGreen
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawRRect(cutOut, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _ScannerMaskPainter oldDelegate) {
    return oldDelegate.scanRect != scanRect;
  }
}

class _CameraErrorOverlay extends StatelessWidget {
  const _CameraErrorOverlay({
    required this.error,
    required this.onRetry,
    required this.onManual,
  });

  final MobileScannerException error;
  final VoidCallback onRetry;
  final VoidCallback onManual;

  @override
  Widget build(BuildContext context) {
    final isPermissionDenied =
        error.errorCode == MobileScannerErrorCode.permissionDenied;

    final title = isPermissionDenied
        ? 'Chybí oprávnění ke kameře'
        : 'Kameru se nepodařilo spustit';

    final description = isPermissionDenied
        ? 'Povol přístup ke kameře v nastavení telefonu, nebo zadej potravinu ručně.'
        : 'Zkontroluj, zda kameru nepoužívá jiná aplikace, nebo zadej potravinu ručně.';

    return Container(
      color: Colors.black,
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isPermissionDenied
                  ? Icons.no_photography_outlined
                  : Icons.error_outline,
              color: kOrange,
              size: 48,
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              description,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
            ),
            const SizedBox(height: 20),
            if (isPermissionDenied)
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Zkusit znovu'),
              )
            else
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Zkusit znovu'),
              ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: onManual,
              style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
              child: const Text('Zadat ručně'),
            ),
          ],
        ),
      ),
    );
  }
}
