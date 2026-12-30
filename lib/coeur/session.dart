import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'horsligne.dart';
import 'systeme.dart';
import 'veille.dart';

class Session extends ChangeNotifier {
  Session(this.api, [Systeme? systeme]) : horsLigne = HorsLigne(api), veille = Veille(api, systeme) {
    api.surDeconnexion = oublier;
  }

  final Api api;
  final HorsLigne horsLigne;
  final Veille veille;
  Map<String, dynamic>? moi;
  bool pret = false;
  final aRelire = ValueNotifier(0); // les écrans ouverts relisent leurs données quand il change
  final annonces = StreamController<String>.broadcast();

  String get compte => moi!['id'];
  List get emplois => moi?['jobs'] ?? const [];
  Map<String, dynamic>? get emploi => emplois.where((j) => j['merchantId'] == api.commerce).firstOrNull ?? emplois.firstOrNull;

  Future<void> demarrer() async {
    moi = await api.coffre.lire('session'); // ouverture immédiate, même sans réseau
    api.commerce = emploi?['merchantId'];
    pret = true;
    notifyListeners();
    await veille.preparer();
    if (moi != null) await actualiser();
  }

  void choisirCommerce(String id) {
    api.commerce = id;
    notifyListeners();
  }

  String? _accepte;
  Future<void> connecter(String telephone, String code) async {
    // Un code ne sert qu'une fois : accepté, on ne le renvoie pas si la suite est coupée.
    if (_accepte != '$telephone|$code') await api.connecter(telephone, code);
    _accepte = '$telephone|$code';
    await _profil();
    _accepte = null;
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
      aRelire.value++;
      if (api.commerce != null) await horsLigne.envoyerVentes(api.commerce!);
      notifyListeners();
    } on ErreurKado catch (_) {
      // Hors réseau : on réessaiera. Session fermée : oublier() est déjà passé par là.
    }
    if (moi == null) return;
    await veille.rafraichir(compte); // même sans réseau : la dernière copie suffit pour programmer la suite
    notifyListeners();
  }

  /// Toutes les 30 secondes : ne parle au serveur que si quelque chose attend.
  Future<void> synchroniser() async {
    if (moi == null) return;
    try {
      if ((await horsLigne.tickets(compte)).isNotEmpty) {
        final bilans = await horsLigne.reclamerTickets(compte);
        bilans.forEach(annonces.add);
        if (bilans.isNotEmpty) aRelire.value++;
        notifyListeners();
      }
      if (api.commerce != null) await horsLigne.envoyerVentes(api.commerce!);
    } on ErreurKado catch (_) {
      // Toujours pas de réseau : la file reste intacte.
    }
  }

  /// Change un réglage des rappels, puis reprogramme tout de suite le téléphone.
  Future<void> regler(Map<String, Object> choix) async {
    await api.appeler('PATCH', '/me/reminders', choix);
    await veille.rafraichir(compte);
    notifyListeners();
  }

  String _cleConsentement(String merchantId) => 'consentement|$compte|$merchantId';
  Future<bool> consentementDejaDemande(String merchantId) async => await api.coffre.lire(_cleConsentement(merchantId)) == true;
  Future<void> noterConsentementDemande(String merchantId) async => api.coffre.ecrire(_cleConsentement(merchantId), true);

  String _cleCartesConnues() => 'cartes_connues|$compte';
  Future<List<String>> cartesConnues() async => List<String>.from(await api.coffre.lire(_cleCartesConnues()) ?? const []);
  Future<void> noterCartesConnues(List<String> ids) async => api.coffre.ecrire(_cleCartesConnues(), ids);

  String _cleCartesConnuesInit() => 'cartes_connues_init|$compte';
  Future<bool> cartesConnuesInitialisees() async => await api.coffre.lire(_cleCartesConnuesInit()) == true;
  Future<void> noterCartesConnuesInitialisees() async => api.coffre.ecrire(_cleCartesConnuesInit(), true);

  Future<void> oublier() async {
    await api.oublier();
    await api.coffre.retirer('session');
    await api.coffre.retirerDebut('copie|');
    moi = null;
    notifyListeners();
    await veille.oublier();
  }

  Future<void> quitter() async {
    await api.quitter();
    await oublier();
  }
}
