import 'dart:math';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../coeur/jetons.dart';
import 'marque.dart';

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
              Padding(padding: const EdgeInsets.all(44), child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: Couleurs.orange, width: 4), borderRadius: BorderRadius.circular(18)))),
              Positioned(right: 12, bottom: 12, child: IconButton.filled(onPressed: _camera.toggleTorch, tooltip: 'Lampe', icon: const Icon(Icons.flashlight_on_outlined))),
            ]),
          ),
        ),
        Semantics(liveRegion: true, child: Text(_refus ?? widget.consigne, textAlign: TextAlign.center, style: TextStyle(color: _refus == null ? Couleurs.gris : Couleurs.rouge))),
      ]);
}
