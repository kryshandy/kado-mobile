import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'coffre.dart';

/// flutter run --dart-define=KADO_API=https://votre-adresse
/// Par défaut, l'ordinateur vu depuis l'émulateur Android.
const adresseApi = String.fromEnvironment('KADO_API', defaultValue: 'http://10.0.2.2:8000');

class ErreurKado implements Exception {
  const ErreurKado(this.code, this.message);
  final String code, message;
  bool get horsReseau => code == 'HORS_RESEAU';

  /// Vrai si la même demande peut réussir plus tard : à garder. Sinon le serveur l'a refusée pour de bon.
  bool get aRetenter => horsReseau || const ['UNAUTHENTICATED', 'TOO_MANY_REQUESTS', 'INTERNAL'].contains(code);
  @override
  String toString() => message;
}

class Api {
  Api(this.coffre, {http.Client? client, String adresse = adresseApi})
      : _client = client ?? http.Client(),
        _racine = '$adresse/api/v1' {
    if (kReleaseMode && !adresse.startsWith('https://')) throw StateError('KADO_API doit commencer par https:// dans une version publiée.');
  }

  final Coffre coffre;
  final http.Client _client;
  final String _racine;
  String? _acces; // en mémoire seulement
  String? commerce;
  Future<void>? _renouvellement;
  void Function()? surDeconnexion;

  Future<dynamic> _envoyer(String methode, String chemin, Object? corps) async {
    final http.Response reponse;
    try {
      final demande = http.Request(methode, Uri.parse('$_racine$chemin'))
        ..followRedirects = false
        ..headers.addAll({
          'Content-Type': 'application/json',
          if (_acces != null) 'Authorization': 'Bearer $_acces',
          'X-Kado-Merchant': ?commerce,
        });
      if (corps != null) demande.body = jsonEncode(corps);
      // Trop lent : même conduite que sans réseau. Mais le serveur peut dormir, et rien ne remplace sa réponse pour entrer : là, on attend son réveil.
      reponse = await (() async => http.Response.fromStream(await _client.send(demande)))().timeout(Duration(seconds: chemin.startsWith('/auth/') || const {'/merchants', '/cashier/rewards'}.contains(chemin) ? 70 : 8));
    } on TimeoutException catch (_) {
      throw const ErreurKado('HORS_RESEAU', 'Kado met du temps à répondre. Réessayez dans un instant.');
    } catch (_) {
      throw const ErreurKado('HORS_RESEAU', 'Pas de réseau pour le moment.');
    }
    if (reponse.statusCode == 204) return null;
    dynamic json;
    try {
      json = jsonDecode(utf8.decode(reponse.bodyBytes));
    } on FormatException {
      json = null;
    }
    if (reponse.statusCode < 300 && json != null) return json;
    final erreur = json is Map ? json['error'] : null;
    if (erreur is Map) throw ErreurKado(erreur['code'], '${erreur['message']} ${_premier(erreur['details'])}'.trim());
    // Page d'un relais ou d'un portail Wi-Fi : ce n'est pas Kado qui a répondu.
    throw const ErreurKado('HORS_RESEAU', 'Kado ne répond pas pour le moment.');
  }

  /// Ce qui ne va pas, dans le premier champ refusé. Comme sur le site.
  String _premier(dynamic details) => switch (details) {
        String texte => texte,
        Map champs when champs.isNotEmpty => _premier(champs.values.first),
        List liste when liste.isNotEmpty => _premier(liste.first),
        _ => '',
      };

  Future<void> _garder(Map<String, dynamic> jetons) async {
    if (jetons['refresh'] != null) await coffre.ecrire('refresh', jetons['refresh']);
    _acces = jetons['access'];
  }

  Future<bool> connecter(String telephone, String code) async {
    final r = await _envoyer('POST', '/auth/login', {'phone': telephone, 'code': code});
    await _garder(r);
    return r['isNew'] == true;
  }

  Future<void> oublier() async {
    _acces = null;
    commerce = null;
    await coffre.retirer('refresh');
  }

  Future<void> quitter() async {
    final refresh = await coffre.lire('refresh');
    try {
      if (refresh != null) await _envoyer('POST', '/auth/logout', {'refresh': refresh});
    } on ErreurKado catch (_) {
      // Sans réseau, on part quand même : le jeton disparaît du téléphone juste après.
    }
    await oublier();
  }

  /// Une seule demande à la fois, même si dix écrans découvrent ensemble que l'accès a expiré.
  Future<void> renouveler() => _renouvellement ??= () async {
        final refresh = await coffre.lire('refresh');
        if (refresh == null) throw const ErreurKado('UNAUTHENTICATED', 'Reconnectez-vous.');
        await _garder(await _envoyer('POST', '/auth/refresh', {'refresh': refresh}));
      }()
          .whenComplete(() => _renouvellement = null);

  Future<dynamic> appeler(String methode, String chemin, [Object? corps]) async {
    try {
      return await _envoyer(methode, chemin, corps);
    } on ErreurKado catch (e) {
      if (e.code != 'UNAUTHENTICATED' || chemin.startsWith('/auth/')) rethrow;
    }
    _acces = null;
    try {
      await renouveler();
    } on ErreurKado catch (e) {
      if (e.code == 'UNAUTHENTICATED') surDeconnexion?.call(); // trop d'essais ou panne : la session reste bonne
      rethrow;
    }
    return _envoyer(methode, chemin, corps);
  }

  String _cleCopie(String chemin) => 'copie|${commerce ?? ''}|$chemin';
  Future<({dynamic donnees, DateTime date})?> copieDe(String chemin) async {
    final copie = await coffre.lire(_cleCopie(chemin));
    return copie == null ? null : (donnees: copie['d'], date: DateTime.fromMillisecondsSinceEpoch(copie['t']));
  }

  /// Lecture avec secours local : sans réseau, on rend la dernière copie et sa date.
  Future<({dynamic donnees, DateTime? date})> lireAvecCopie(String chemin) async {
    try {
      final donnees = await appeler('GET', chemin);
      await coffre.ecrire(_cleCopie(chemin), {'d': donnees, 't': DateTime.now().millisecondsSinceEpoch});
      return (donnees: donnees, date: null);
    } on ErreurKado catch (e) {
      final copie = e.horsReseau ? await copieDe(chemin) : null;
      if (copie == null) rethrow;
      return copie;
    }
  }
}
