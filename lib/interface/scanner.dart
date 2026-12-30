import 'dart:math';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../coeur/jetons.dart';
import 'marque.dart';
import 'mouvement.dart';

/// Lit un seul code Kado du bon type, puis s'arrête.
class Scanner extends StatefulWidget {
  const Scanner({super.key, required this.types, required this.consigne, required this.lu});
  final String types, consigne;
  final void Function(String jeton) lu;
  @override
  State<Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<Scanner> {
  final _camera = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _fini = false;
  String? _refus;

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  void _detecte(BarcodeCapture capture) {
    for (final code in capture.barcodes) {
      final qr = lireQr(code.rawValue ?? '');
      if (_fini) return;
      if (qr != null && widget.types.contains(qr.type)) {
        _fini = true;
        return widget.lu(qr.jeton);
      }
      setState(() => _refus = switch (qr?.type) {
            null => 'Ce n’est pas un code Kado.',
            'C' => 'C’est le code d’un client.',
            'R' => 'C’est le code d’un cadeau.',
            _ => 'C’est le code d’un ticket.',
          });
    }
  }

  @override
  Widget build(BuildContext context) => Column(spacing: 14, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: SizedBox.square(
            dimension: min(440, min(MediaQuery.sizeOf(context).width - 32, MediaQuery.sizeOf(context).height * .6)), // entier à l'écran, même téléphone couché
            child: Stack(fit: StackFit.expand, children: [
              MobileScanner(
                controller: _camera, onDetect: _detecte,
                errorBuilder: (_, erreur) => ColoredBox(
                  color: Couleurs.nuit,
                  child: Center(child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      erreur.errorCode == MobileScannerErrorCode.permissionDenied ? 'Autorisez l’appareil photo pour Kado dans les réglages du téléphone.' : 'L’appareil photo ne répond pas.',
                      textAlign: TextAlign.center, style: const TextStyle(color: Colors.white),
                    ),
                  )),
                ),
              ),
              const Padding(padding: EdgeInsets.all(40), child: _Viseur()),
              Positioned(right: 12, bottom: 12, child: IconButton.filled(onPressed: _camera.toggleTorch, tooltip: 'Lampe', icon: const Icon(Icons.flashlight_on_outlined))),
            ]),
          ),
        ),
        Semantics(liveRegion: true, child: Text(_refus ?? widget.consigne, textAlign: TextAlign.center, style: TextStyle(color: _refus == null ? Couleurs.gris : Couleurs.rouge))),
      ]);
}

/// Quatre coins de ruban, et une ligne qui passe tant que rien n'est lu.
class _Viseur extends StatefulWidget {
  const _Viseur();
  @override
  State<_Viseur> createState() => _ViseurState();
}

class _ViseurState extends State<_Viseur> with SingleTickerProviderStateMixin {
  late final _temps = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    calme(context) ? _temps.stop() : _temps.repeat(reverse: true);
  }

  @override
  void dispose() {
    _temps.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: CustomPaint(painter: _Coins(_temps)));
}

class _Coins extends CustomPainter {
  _Coins(this.temps) : super(repaint: temps);
  final Animation<double> temps;
  @override
  void paint(Canvas c, Size t) {
    final trait = Paint()..color = Couleurs.orange..style = PaintingStyle.stroke..strokeWidth = 6..strokeCap = StrokeCap.round;
    final l = t.width * .2;
    for (final (x, y, sx, sy) in [(0.0, 0.0, 1.0, 1.0), (t.width, 0.0, -1.0, 1.0), (0.0, t.height, 1.0, -1.0), (t.width, t.height, -1.0, -1.0)]) {
      c..save()..translate(x, y)..scale(sx, sy);
      c.drawPath(Path()..moveTo(0, l)..lineTo(0, 18)..quadraticBezierTo(0, 0, 18, 0)..lineTo(l, 0), trait);
      c.restore();
    }
    if (temps.status == AnimationStatus.dismissed || !temps.isAnimating) return;
    final y = 16 + (t.height - 32) * Curves.easeInOut.transform(temps.value);
    c.drawLine(Offset(14, y), Offset(t.width - 14, y), Paint()..color = Couleurs.orange.withValues(alpha: .7)..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_Coins a) => false;
}
