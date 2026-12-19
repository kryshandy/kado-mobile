import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Tout ce que le téléphone garde, chiffré par le système (Keystore sur Android, Keychain sur iPhone).
// Chaque valeur est réécrite en entier : très bien pour quelques centaines de ventes en attente, pas pour des dizaines de milliers.
class Coffre {
  Coffre([FlutterSecureStorage? reserve])
      : _reserve = reserve ??
            const FlutterSecureStorage(iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device));

  final FlutterSecureStorage _reserve;

  Future<dynamic> lire(String cle) async {
    final texte = await _reserve.read(key: cle);
    return texte == null ? null : jsonDecode(texte);
  }

  Future<void> ecrire(String cle, Object? valeur) => _reserve.write(key: cle, value: jsonEncode(valeur));
  Future<void> retirer(String cle) => _reserve.delete(key: cle);
  Future<void> retirerDebut(String debut) async {
    for (final cle in (await _reserve.readAll()).keys.where((c) => c.startsWith(debut))) {
      await retirer(cle);
    }
  }
}
