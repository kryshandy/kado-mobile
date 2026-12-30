import 'dart:io';

import 'api.dart';
import 'jetons.dart';

int maintenant() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

/// Ventes de la caisse et tickets du client qui attendent le réseau.
class HorsLigne {
  HorsLigne(this.api);
  final Api api;

  // Lire puis réécrire une file doit se faire d'un seul tenant : une opération à la fois.
  Future<void> _suite = Future.value();
  Future<T> _seul<T>(Future<T> Function() travail) {
    final resultat = _suite.then((_) => travail());
    _suite = resultat.then<void>((_) {}, onError: (_) {});
    return resultat;
  }

  Future<Identite> _enregistrer(String chemin, Map<String, dynamic> corps) async {
    final cles = creerCles();
    final r = await api.appeler('POST', chemin, {'publicKey': cles.publique, ...corps});
    return Identite(id: r['deviceId'], prive: cles.prive, chiffre: r['encryptionKey']);
  }

  // --- Caisse ---

  Future<Map<String, dynamic>?> caisse(String commerce) async => await api.coffre.lire('caisse|$commerce');

  /// Un responsable autorise cet appareil une fois, avec du réseau. Ensuite il encaisse seul.
  Future<void> autoriserCaisse(String commerce, String nom) async {
    final identite = await _enregistrer('/merchant/terminals', {'label': nom});
    await _seul(() => api.coffre.ecrire('caisse|$commerce', {...identite.json, 'nom': nom, 'dernier': 0, 'ventes': []}));
  }

  /// Scan du client avec le réseau, sans appareil autorisé. Le même [id] renvoyé après une coupure n'est compté qu'une fois.
  Future<Map<String, dynamic>> crediter(String id, int montant, String client) async =>
      await api.appeler('POST', '/cashier/credits', {'id': id, 'amount': montant, 'client': client});

  Future<Map<String, dynamic>> vendre({required String commerce, required int montant, String? matricule, String? client}) => _seul(() async {
        final c = (await caisse(commerce))!;
        // Le serveur refuserait cette vente plus tard, une fois le client parti : on le dit tout de suite.
        if (client != null && (c['ventes'] as List).any((v) => v['client'] == client)) {
          throw const ErreurKado('CLIENT_CODE_USED', 'Ce code vient déjà de servir. Le client en montre un nouveau dans 30 secondes au plus.');
        }
        final n = (c['dernier'] as int) + 1;
        final vente = <String, dynamic>{'n': n, 'a': montant, 't': maintenant(), 's': ?matricule, 'client': ?client, 'etat': 'A_ENVOYER'};
        // Le numéro et la vente sont gardés AVANT la signature : fermer l'application ne crée jamais deux ventes sous le même numéro.
        await api.coffre.ecrire('caisse|$commerce', {...c, 'dernier': n, 'ventes': [...c['ventes'], vente]});
        return {...vente, 'jeton': _jeton(vente, c)};
      });

  String _jeton(Map vente, Map<String, dynamic> caisse) =>
      sceller('O', {'n': vente['n'], 'a': vente['a'], 't': vente['t'], if (vente['s'] != null) 's': vente['s']}, Identite.lire(caisse));

  /// Une vente reste dans la file tant que le serveur n'a pas répondu pour elle. Renvoyer ne crée pas de doublon.
  Future<void> envoyerVentes(String commerce) => _seul(() async {
        while (true) {
          final c = await caisse(commerce);
          if (c == null) return;
          final ventes = List<Map<String, dynamic>>.from(c['ventes']);
          final lot = ventes.where((v) => v['etat'] == 'A_ENVOYER').take(50).toList();
          if (lot.isEmpty) return;
          final r = await api.appeler('POST', '/cashier/sync', {
            'sales': [for (final v in lot) {'sale': _jeton(v, c), if (v['client'] != null) 'client': v['client']}],
          });
          for (final (i, resultat) in (r['results'] as List).indexed) {
            lot[i]
              ..['etat'] = resultat['status'] == 'REJECTED' ? 'REFUSEE' : 'ENVOYEE'
              ..['resultat'] = resultat;
          }
          final hier = maintenant() - 86400;
          await api.coffre.ecrire('caisse|$commerce', {
            ...c,
            // Bloquée par un responsable : on garde les refus à montrer, mais elle ne signe plus rien avant une nouvelle autorisation.
            if ((r['results'] as List).any((v) => v['code'] == 'DEVICE_REVOKED')) 'bloquee': true,
            'ventes': ventes.where((v) => v['etat'] != 'ENVOYEE' || v['t'] > hier).toList(),
          });
        }
      });

  Future<void> oublierVente(String commerce, int n) => _seul(() async {
        final c = (await caisse(commerce))!;
        await api.coffre.ecrire('caisse|$commerce', {...c, 'ventes': (c['ventes'] as List).where((v) => v['n'] != n).toList()});
      });

  // --- Client ---

  Future<Identite?> telephone(String compte) async {
    final t = await api.coffre.lire('telephone|$compte');
    return t == null ? null : Identite.lire(t);
  }

  /// Prépare ce téléphone à montrer un code sans réseau. Le refait si le client l'a bloqué.
  Future<void> preparerTelephone(String compte) async {
    final connu = await telephone(compte);
    if (connu != null) {
      final List appareils = await api.appeler('GET', '/me/devices');
      if (appareils.any((d) => d['id'] == connu.id && d['revokedAt'] == null)) return;
    }
    final t = await _enregistrer('/me/devices', {'label': 'Kado, ${Platform.isIOS ? 'iPhone' : 'Android'}'});
    await api.coffre.ecrire('telephone|$compte', t.json);
  }

  String codeClient(Identite telephone) => sceller('C', {'t': maintenant()}, telephone);

  Future<List<String>> tickets(String compte) async => List<String>.from(await api.coffre.lire('tickets|$compte') ?? []);
  Future<void> garderTicket(String compte, String jeton) =>
      _seul(() async => api.coffre.ecrire('tickets|$compte', {...await tickets(compte), jeton}.toList()));
  Future<void> oublierTicket(String compte, String jeton) =>
      _seul(() async => api.coffre.ecrire('tickets|$compte', (await tickets(compte))..remove(jeton)));

  // Sinon l'envoi automatique réclamerait le même ticket au même moment : « déjà compté » dès le premier scan.
  final _enCours = <String>{};

  /// D'abord gardé, ensuite réclamé : perdre le réseau au milieu ne fait rien perdre.
  Future<Map<String, dynamic>> reclamer(String compte, String jeton) async {
    _enCours.add(jeton);
    try {
      await garderTicket(compte, jeton);
      final gain = await api.appeler('POST', '/scan', {'token': jeton});
      await oublierTicket(compte, jeton);
      return gain;
    } on ErreurKado catch (e) {
      if (!e.aRetenter) await oublierTicket(compte, jeton);
      rethrow;
    } finally {
      _enCours.remove(jeton);
    }
  }

  /// Réclame les tickets gardés et rend un message pour chacun.
  Future<List<String>> reclamerTickets(String compte) async {
    final bilans = <String>[];
    for (final jeton in await tickets(compte)) {
      if (_enCours.contains(jeton)) continue;
      try {
        final gain = await reclamer(compte, jeton);
        bilans.add('Votre ticket de ${gain['merchant']['name']} est ajouté.');
      } on ErreurKado catch (e) {
        if (e.aRetenter) break;
        bilans.add(e.message);
      }
    }
    return bilans;
  }
}
