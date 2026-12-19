import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'horsligne.dart';

class Session extends ChangeNotifier {
  Session(this.api) : horsLigne = HorsLigne(api) {
    api.surDeconnexion = oublier;
  }

  final Api api;
  final HorsLigne horsLigne;
  Map<String, dynamic>? moi;
  bool pret = false;
  final annonces = StreamController<String>.broadcast();

  String get compte => moi!['id'];
  List get emplois => moi?['jobs'] ?? const [];
  Map<String, dynamic>? get emploi => emplois.where((j) => j['merchantId'] == api.commerce).firstOrNull ?? emplois.firstOrNull;

  Future<void> demarrer() async {
    moi = await api.coffre.lire('session'); // ouverture immédiate, même sans réseau
    api.commerce = emploi?['merchantId'];
    pret = true;
    notifyListeners();
    if (moi != null) await actualiser();
  }

  void choisirCommerce(String id) {
    api.commerce = id;
    notifyListeners();
  }

  Future<void> connecter(String telephone, String code) async {
    await api.connecter(telephone, code);
    await _profil();
    unawaited(actualiser());
  }

  Future<void> _profil() async {
    moi = await api.appeler('GET', '/me');
    api.commerce = emploi?['merchantId'];
    await api.coffre.ecrire('session', moi);
    notifyListeners();
  }

  /// À l'ouverture et à chaque retour du réseau. Sans réseau, tout reste en place pour la prochaine fois.
  Future<void> actualiser() async {
    try {
      await _profil();
      await horsLigne.preparerTelephone(compte);
      (await horsLigne.reclamerTickets(compte)).forEach(annonces.add);
      if (api.commerce != null) await horsLigne.envoyerVentes(api.commerce!);
      notifyListeners();
    } on ErreurKado catch (_) {
      // Hors réseau : on réessaiera. Session fermée : oublier() est déjà passé par là.
    }
  }

  /// Toutes les 30 secondes : ne parle au serveur que si quelque chose attend.
  Future<void> synchroniser() async {
    if (moi == null) return;
    try {
      if ((await horsLigne.tickets(compte)).isNotEmpty) {
        (await horsLigne.reclamerTickets(compte)).forEach(annonces.add);
        notifyListeners();
      }
      if (api.commerce != null) await horsLigne.envoyerVentes(api.commerce!);
    } on ErreurKado catch (_) {
      // Toujours pas de réseau : la file reste intacte.
    }
  }

  Future<void> oublier() async {
    await api.oublier();
    await api.coffre.retirer('session');
    await api.coffre.retirerDebut('copie|');
    moi = null;
    notifyListeners();
  }

  Future<void> quitter() async {
    await api.quitter();
    await oublier();
  }
}
