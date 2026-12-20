/// Tient à jour les rappels, les zones et l'activité à partir des cartes et des réglages du client.
library;

import 'dart:math';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'rappels.dart';
import 'systeme.dart';

const _rappelsMax = 10; // un client qui n'ouvre plus Kado cesse d'être relancé
const _zonesMax = 20; // limite d'un iPhone
const _fileMax = 300;

String nouvelIdentifiant() {
  final o = List.generate(16, (_) => Random.secure().nextInt(256));
  o[6] = o[6] & 0x0f | 0x40;
  o[8] = o[8] & 0x3f | 0x80;
  final h = o.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

class Veille {
  Veille(this.api, this.systeme, {DateTime Function()? horloge}) : _horloge = horloge ?? DateTime.now;

  final Api api;
  final Systeme? systeme; // absent dans les tests d'écran
  final DateTime Function() _horloge;
  Permis permis = (notifications: false, heureExacte: true, position: false, precise: true);

  /// Faut-il proposer les rappels sur l'écran des cartes ? Non dès que le client a vu les réglages une fois.
  bool proposer = false;

  /// Page demandée par la notification touchée. L'application l'ouvre dès que la session est prête.
  final ouverture = ValueNotifier<String?>(null);
  Map? _touche;
  DateTime? _ouverte;

  // Une opération à la fois : deux rafraîchissements mêlés programmeraient des rappels en double.
  Future<void> _suite = Future.value();
  Future<T> _seul<T>(Future<T> Function() travail) {
    final resultat = _suite.then((_) => travail());
    _suite = resultat.then<void>((_) {}, onError: (_) {});
    return resultat;
  }

  Future<void> preparer() async => systeme?.preparer((contenu) {
        _touche = contenu;
        ouverture.value = contenu['path'];
      });

  /// À chaque ouverture, après chaque réglage, et au retour du réseau.
  Future<void> rafraichir(String compte) => _seul(() async {
        final s = systeme;
        if (s == null) return;
        permis = await s.permis();
        final Map reglages;
        final List cartes;
        try {
          reglages = (await api.lireAvecCopie('/me/reminders')).donnees;
          cartes = (await api.lireAvecCopie('/me/cards')).donnees;
        } on ErreurKado catch (_) {
          return; // jamais eu de réseau : ce qui est déjà programmé reste en place
        }
        proposer = reglages['enabled'] != true && await api.coffre.lire('veille|vu') != true;
        await _noterLePasse(compte, reglages['activity'] == true);

        final maintenant = _horloge();
        final prevus = permis.notifications ? prevoir(cartes, reglages, maintenant, maintenant.add(const Duration(days: 60))).take(_rappelsMax).toList() : <Rappel>[];
        await s.programmer(prevus);
        await api.coffre.ecrire('veille|prevus', [for (final r in prevus) {'at': r.at.toIso8601String(), 'merchantId': r.merchantId}]);

        final suivies = [
          if (reglages['nearby'] == true && permis.notifications && permis.position)
            for (final c in cartes)
              if (c['reminders'] == true && c['merchant']['status'] == 'ACTIVE') c,
        ];
        await api.coffre.ecrire(cleCartes, suivies);
        try {
          await s.surveiller(await _zones(s, suivies));
        } on Exception catch (e) {
          debugPrint('Zones non posées : $e'); // localisation coupée, ou téléphone sans services Google : les rappels marchent quand même
        }
        await _envoyer(compte);
      });

  Future<void> vu() {
    proposer = false;
    return _seul(() => api.coffre.ecrire('veille|vu', true));
  }

  Future<List<Zone>> _zones(Systeme s, List cartes) async {
    final zones = <Zone>[
      for (final c in cartes)
        for (final m in c['stores'])
          if (m['latitude'] != null) (id: m['id'], latitude: (m['latitude'] as num).toDouble(), longitude: (m['longitude'] as num).toDouble()),
    ];
    final ici = zones.length > _zonesMax ? await s.dernierePosition() : null;
    if (ici != null) {
      double loin(Zone z) => distance(ici.latitude, ici.longitude, z.latitude, z.longitude);
      zones.sort((a, b) => loin(a).compareTo(loin(b)));
    }
    return zones.take(_zonesMax).toList();
  }

  // --- Activité : seulement avec l'accord du client ---

  /// Ce qui s'est passé application fermée : rappels arrivés à leur heure, passages signalés, notification touchée.
  Future<void> _noterLePasse(String compte, bool accord) async {
    final coffre = api.coffre;
    final maintenant = _horloge();
    final evenements = <Map<String, dynamic>>[];
    void ajouter(String kind, DateTime at, String? boutique) =>
        evenements.add({'id': nouvelIdentifiant(), 'kind': kind, 'at': at.toUtc().toIso8601String(), 'merchantId': boutique});

    for (final r in await coffre.lire('veille|prevus') as List? ?? const []) {
      final at = DateTime.parse(r['at']);
      if (!at.isAfter(maintenant)) ajouter('REMINDER_SENT', at, r['merchantId']);
    }
    // Seul le réveil en arrière-plan écrit la liste des passages. Ici on retient jusqu'où elle a été lue.
    final lu = await coffre.lire('veille|lu') as String? ?? '';
    final passages = [for (final p in await coffre.lire(clePassages) as List? ?? const []) if ((p['at'] as String).compareTo(lu) > 0) p];
    for (final p in passages) {
      ajouter('NEARBY_SENT', DateTime.parse(p['at']), p['merchantId']);
    }
    if (passages.isNotEmpty) await coffre.ecrire('veille|lu', passages.last['at']);

    final touche = _touche;
    _touche = null;
    if (touche != null) ajouter(touche['kind'], maintenant, touche['merchantId']);
    if (_ouverte == null || maintenant.difference(_ouverte!) > const Duration(minutes: 30)) {
      _ouverte = maintenant;
      ajouter('APP_OPENED', maintenant, null);
    }
    if (!accord) return coffre.retirer('activite|$compte');
    final file = [...await coffre.lire('activite|$compte') as List? ?? const [], ...evenements];
    await coffre.ecrire('activite|$compte', file.skip(max(0, file.length - _fileMax)).toList());
  }

  Future<void> _envoyer(String compte) async {
    var file = await api.coffre.lire('activite|$compte') as List? ?? const [];
    while (file.isNotEmpty) {
      try {
        await api.appeler('POST', '/me/activity', {'source': 'APP', 'events': file.take(100).toList()});
      } on ErreurKado catch (e) {
        if (e.aRetenter) return;
      }
      file = file.skip(100).toList(); // envoyé, ou refusé pour de bon : le garder bloquerait la suite
      await api.coffre.ecrire('activite|$compte', file);
    }
  }

  /// Déconnexion, téléphone bloqué ou compte supprimé.
  Future<void> oublier() => _seul(() async {
        _touche = null;
        _ouverte = null;
        ouverture.value = null;
        proposer = false;
        await api.coffre.retirerDebut('veille|');
        await api.coffre.retirerDebut('activite|');
        await systeme?.toutArreter();
      });
}
