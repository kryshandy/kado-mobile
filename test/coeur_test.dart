import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kado/coeur/api.dart';
import 'package:kado/coeur/horsligne.dart';
import 'package:kado/coeur/jetons.dart';
import 'package:kado/coeur/session.dart';

import 'outils.dart';

void main() {
  test('un code accepté juste avant une coupure n’est pas renvoyé', () async {
    var entrees = 0, coupe = true;
    final session = Session(Api(CoffreMemoire(), adresse: 'http://essai', client: MockClient((d) async {
      if (d.url.path.endsWith('/auth/login')) return http.Response(jsonEncode({'access': 'a', 'refresh': 'r', 'n': ++entrees}), 200);
      if (coupe || !d.url.path.endsWith('/me')) throw const SocketException('coupé');
      return http.Response(jsonEncode({'id': 'u', 'phone': '+237690000002', 'firstName': 'Paul', 'jobs': []}), 200);
    })));
    await expectLater(session.connecter('+237690000002', '123456'), throwsA(isA<ErreurKado>()));
    coupe = false;
    await session.connecter('+237690000002', '123456');
    expect(entrees, 1);
  });

  final contrat = jsonDecode(File('contrats/ticket-hors-ligne.json').readAsStringSync());
  Map<String, dynamic>? lire(String jeton) => ouvrir(jeton, publique: contrat['clePublique'], chiffre: contrat['cleChiffrement']);

  group('QR', () {
    final appareil = Identite(id: contrat['appareil'], prive: contrat['cleDeTest']['d'], chiffre: contrat['cleChiffrement']);

    test('relit le jeton commun à Django, React et Flutter', () => expect(lire(contrat['jeton']), contrat['contenu']));

    test('produit un jeton du même format, illisible et différent à chaque fois', () {
      final contenu = Map<String, dynamic>.from(contrat['contenu']);
      final un = sceller('O', contenu, appareil), deux = sceller('O', contenu, appareil);
      expect(lire(un), contenu);
      expect(un, isNot(deux));
      expect(utf8.decode(octets(un.split('.')[1]), allowMalformed: true), isNot(contains('12500')));
      expect(un.length, sceller('O', {...contenu, 'a': 100}, appareil).length, reason: 'la taille ne trahit pas le montant');
    });

    test('refuse un jeton modifié', () {
      final [type, corps, signature] = (contrat['jeton'] as String).split('.');
      final o = octets(corps)..last ^= 1;
      expect(lire('$type.${base64url(o)}.$signature'), isNull);
      expect(lire('C2.$corps.$signature'), isNull, reason: 'une vente ne peut pas servir de code client');
    });

    test('crée des clés utilisables', () {
      final cles = creerCles();
      final jeton = sceller('C', {'t': 1}, Identite(id: contrat['appareil'], prive: cles.prive, chiffre: contrat['cleChiffrement']));
      expect(cles.publique.length, 87);
      expect(ouvrir(jeton, publique: cles.publique, chiffre: contrat['cleChiffrement']), {'t': 1});
      expect(lire(jeton), isNull, reason: 'un autre appareil ne peut pas signer à sa place');
    });

    test('reconnaît les codes Kado et rien d’autre', () {
      expect(lireQr('https://kado.cm/q#${contrat['jeton']}')?.type, 'O');
      expect(lireQr('T2.abc')?.type, 'T');
      for (final autre in ['https://exemple.com', 'O2.abc', 'T1.abc', '']) {
        expect(lireQr(autre), isNull, reason: autre);
      }
    });
  });

  group('Sans réseau', () {
    late CoffreMemoire coffre;
    late bool reseau;
    late List<http.Request> demandes;
    late http.Response Function(http.Request) serveur;

    HorsLigne ouvrirApplication() => HorsLigne(Api(coffre, adresse: 'http://essai', client: MockClient((d) async {
          if (!reseau) throw http.ClientException('coupure');
          demandes.add(d);
          return serveur(d);
        })));

    setUp(() {
      coffre = CoffreMemoire();
      reseau = true;
      demandes = [];
      serveur = (d) => d.url.path.endsWith('/terminals')
          ? reponse({'deviceId': contrat['appareil'], 'encryptionKey': contrat['cleChiffrement']}, 201)
          : reponse({'results': [for (final _ in jsonDecode(d.body)['sales']) {'status': 'CREDITED'}]});
    });

    test('la vente survit à la fermeture, part une fois, et garde son numéro', () async {
      final caisse = ouvrirApplication();
      await caisse.autoriserCaisse('m', 'Comptoir');
      reseau = false;
      final vente = await caisse.vendre(commerce: 'm', montant: 13500, matricule: '1042');
      expect(lireQr(vente['jeton'])?.type, 'O');
      await expectLater(caisse.envoyerVentes('m'), throwsA(isA<ErreurKado>()));

      final rouverte = ouvrirApplication();
      await Future.wait([for (var i = 0; i < 5; i++) rouverte.vendre(commerce: 'm', montant: 100)]);
      expect([for (final v in (await rouverte.caisse('m'))!['ventes']) v['n']], [1, 2, 3, 4, 5, 6]);

      reseau = true;
      demandes.clear();
      await Future.wait([rouverte.envoyerVentes('m'), rouverte.envoyerVentes('m')]);
      expect(demandes.length, 1);
      expect(jsonDecode(demandes.single.body)['sales'].length, 6);
      expect((await rouverte.caisse('m'))!['ventes'].every((v) => v['etat'] == 'ENVOYEE'), isTrue);
    });

    test('le même code client ne sert pas pour deux ventes', () async {
      final caisse = ouvrirApplication();
      await caisse.autoriserCaisse('m', 'Comptoir');
      await caisse.vendre(commerce: 'm', montant: 100, client: 'C2.a.b');
      await expectLater(caisse.vendre(commerce: 'm', montant: 200, client: 'C2.a.b'), throwsA(isA<ErreurKado>().having((e) => e.code, 'code', 'CLIENT_CODE_USED')));
      await caisse.vendre(commerce: 'm', montant: 200, client: 'C2.c.d');
      expect([for (final v in (await caisse.caisse('m'))!['ventes']) v['n']], [1, 2]);
    });

    test('une caisse bloquée le sait et garde ses refus', () async {
      final caisse = ouvrirApplication();
      await caisse.autoriserCaisse('m', 'Comptoir');
      await caisse.vendre(commerce: 'm', montant: 100);
      serveur = (_) => reponse({'results': [{'status': 'REJECTED', 'code': 'DEVICE_REVOKED', 'message': 'Cet appareil n’est plus autorisé.'}]});
      await caisse.envoyerVentes('m');
      final c = (await caisse.caisse('m'))!;
      expect((c['bloquee'], c['ventes'].single['etat']), (true, 'REFUSEE'));
    });

    test('trop d’essais au renouvellement ne déconnecte personne', () async {
      await coffre.ecrire('refresh', 'r1');
      serveur = (d) => d.url.path.endsWith('/auth/refresh') ? reponse({'error': {'code': 'TOO_MANY_REQUESTS', 'message': ''}}, 429) : reponse({'error': {'code': 'UNAUTHENTICATED', 'message': ''}}, 401);
      final api = ouvrirApplication().api;
      var dehors = false;
      api.surDeconnexion = () => dehors = true;
      await expectLater(api.appeler('GET', '/me'), throwsA(isA<ErreurKado>()));
      expect(dehors, isFalse);
    });

    test('un ticket scanné sans réseau est réclamé au retour', () async {
      reseau = false;
      final client = ouvrirApplication();
      await expectLater(client.reclamer('moi', 'T2.abc'), throwsA(isA<ErreurKado>()));
      expect(await client.tickets('moi'), ['T2.abc']);
      reseau = true;
      serveur = (_) => reponse({'merchant': {'name': 'Marché Horizon'}});
      expect(await client.reclamerTickets('moi'), ['Votre ticket de Marché Horizon est ajouté.']);
      expect(await client.tickets('moi'), isEmpty);
    });

    test('un ticket en cours de scan n’est pas réclamé une seconde fois', () async {
      final client = ouvrirApplication();
      var appels = 0;
      late Future<List<String>> envoi;
      serveur = (_) {
        if (++appels == 1) envoi = client.reclamerTickets('moi'); // l'envoi automatique part pendant que le scan attend sa réponse
        return reponse({'merchant': {'name': 'Marché Horizon'}});
      };
      await client.reclamer('moi', 'T2.lent');
      expect(await envoi, isEmpty);
      expect(appels, 1);
    });

    test('un ticket refusé est retiré, une panne du serveur le garde', () async {
      final client = ouvrirApplication();
      serveur = (_) => reponse({'error': {'code': 'TICKET_USED', 'message': 'Déjà utilisé.'}}, 409);
      await expectLater(client.reclamer('moi', 'T2.a'), throwsA(isA<ErreurKado>()));
      expect(await client.tickets('moi'), isEmpty);
      serveur = (_) => http.Response('<html>502</html>', 502);
      await expectLater(client.reclamer('moi', 'T2.b'), throwsA(isA<ErreurKado>()));
      expect(await client.tickets('moi'), ['T2.b']);
    });

    test('dix demandes refusées ne renouvellent l’accès qu’une fois', () async {
      await coffre.ecrire('refresh', 'r1');
      var renouvellements = 0;
      serveur = (d) {
        if (d.url.path.endsWith('/auth/refresh')) {
          renouvellements++;
          return reponse({'access': 'neuf', 'refresh': 'r2'});
        }
        return d.headers['Authorization'] == 'Bearer neuf' ? reponse({}) : reponse({'error': {'code': 'UNAUTHENTICATED', 'message': ''}}, 401);
      };
      final api = ouvrirApplication().api;
      await Future.wait([for (var i = 0; i < 10; i++) api.appeler('GET', '/me')]);
      expect(renouvellements, 1);
      expect(await coffre.lire('refresh'), 'r2');
    });
  });
}
