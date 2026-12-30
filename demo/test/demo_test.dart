/// Le parcours de présentation, avec le vrai code de l'application et le faux serveur.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kado/coeur/api.dart';
import 'package:kado/coeur/session.dart';
import 'package:kado/demo/serveur.dart';
import 'package:kado/main.dart';

import 'outils.dart';

void main() {
  late ServeurDemo serveur;
  late Session session;

  Session telephone() {
    final coffre = CoffreMemoire();
    serveur = ServeurDemo(coffre);
    return Session(Api(coffre, adresse: 'https://demo.invalid', client: serveur));
  }

  setUp(() => session = telephone());

  Future<void> entrer(String numero) async {
    if (session.moi != null) await session.quitter();
    await session.connecter(numero, codeDemo);
    await session.actualiser();
  }

  Future<String> qr(String types, String titre) async => (await serveur.choix(types, session.api.commerce)).firstWhere((c) => c.titre.startsWith(titre)).jeton;
  Future<Map> carte(String id) async => ((await session.api.appeler('GET', '/me/cards')) as List).firstWhere((c) => c['merchant']['id'] == id);

  test('un scan débloque la coiffure, la caisse remet le cadeau, il ne sert qu’une fois', () async {
    await entrer('600000001');
    final jeton = await qr('TO', 'Salon');
    final gain = await session.horsLigne.reclamer(session.compte, jeton);
    expect(gain['unlocked'], hasLength(1));
    expect((await session.horsLigne.reclamer(session.compte, jeton))['replayed'], true);
    final id = gain['unlocked'][0]['id'];
    final code = await session.api.appeler('POST', '/me/rewards/$id/show');
    await entrer('600000003');
    session.choisirCommerce('salon');
    final r = await session.api.appeler('POST', '/cashier/rewards', {'token': code['token']});
    await session.api.appeler('DELETE', '/cashier/rewards/${r['rewardId']}'); // « Pas maintenant »
    await session.api.appeler('POST', '/cashier/rewards', {'token': code['token']});
    await session.api.appeler('POST', '/cashier/rewards/${r['rewardId']}/deliver');
    await expectLater(session.api.appeler('POST', '/cashier/rewards', {'token': code['token']}), throwsA(isA<ErreurKado>()));
  });

  test('refus : mauvais numéro, mauvais code, ticket pris, montant trop grand, employé chez lui', () async {
    Future<String> refus(Future Function() f) async {
      try {
        await f();
      } on ErreurKado catch (e) {
        return e.code;
      }
      return 'accepté';
    }

    expect(await refus(() => session.api.appeler('POST', '/auth/code', {'phone': '123'})), 'INVALID_INPUT');
    expect(await refus(() => session.connecter('600000001', '000000')), 'CODE_INCORRECT');
    await entrer('600000001');
    final pris = await qr('TO', 'Un ticket déjà pris');
    expect(await refus(() => session.horsLigne.reclamer('awa', pris)), 'TICKET_USED');
    await entrer('600000002');
    expect(await refus(() => session.api.appeler('POST', '/cashier/tickets', {'amount': 300000})), 'AMOUNT_TOO_HIGH');
    expect(await refus(() => session.horsLigne.autoriserCaisse('horizon', 'Comptoir')), 'FORBIDDEN');
    expect(await refus(() async => session.horsLigne.reclamer('marie', await qr('TO', 'Marché Horizon'))), 'SELF_CREDIT_BLOCKED');
  });

  test('coupure : ticket gardé puis ajouté, vente gardée puis envoyée une seule fois', () async {
    await entrer('600000001');
    final avant = (await carte('horizon'))['programs'][0]['value'];
    final jeton = await qr('TO', 'Marché Horizon');
    serveur.coupe = true;
    await expectLater(session.horsLigne.reclamer('awa', jeton), throwsA(isA<ErreurKado>()));
    expect(await session.horsLigne.tickets('awa'), [jeton]);
    serveur.coupe = false;
    expect(await session.horsLigne.reclamerTickets('awa'), ['Votre ticket de Marché Horizon est ajouté.']);

    await entrer('600000003');
    await session.horsLigne.autoriserCaisse('horizon', 'Comptoir');
    serveur.coupe = true;
    await session.horsLigne.vendre(commerce: 'horizon', montant: 9000, matricule: '1001', client: await qr('C', 'Le code d’Awa'));
    await expectLater(session.horsLigne.envoyerVentes('horizon'), throwsA(isA<ErreurKado>()));
    serveur.coupe = false;
    await session.horsLigne.envoyerVentes('horizon');
    await session.horsLigne.envoyerVentes('horizon');
    expect(((await session.horsLigne.caisse('horizon'))!['ventes'] as List).single['etat'], 'ENVOYEE');
    await entrer('600000001');
    expect((await carte('horizon'))['programs'][0]['value'], avant + 2);
  });

  test('deux téléphones : l’un lit le ticket de l’autre, avec ou sans réseau, et le code client', () async {
    await entrer('600000003');
    final normal = (await session.api.appeler('POST', '/cashier/tickets', {'amount': 8000}))['token'];
    await session.horsLigne.autoriserCaisse('horizon', 'Comptoir');
    final signe = (await session.horsLigne.vendre(commerce: 'horizon', montant: 7000))['jeton'];
    final caisse = session, serveurCaisse = serveur;
    session = telephone();
    await entrer('655443322'); // compte créé sur le deuxième téléphone
    expect((await session.horsLigne.reclamer(session.compte, normal))['amount'], 8000);
    expect((await session.horsLigne.reclamer(session.compte, signe))['merchant']['name'], 'Marché Horizon');
    final code = session.horsLigne.codeClient((await session.horsLigne.telephone(session.compte))!);
    serveur = serveurCaisse;
    final r = await caisse.horsLigne.crediter('achat-1', 6000, code);
    expect(r['client'], startsWith('Client n°'));
    expect(await caisse.horsLigne.crediter('achat-1', 6000, code), r);
  });

  test('inscription, partage, rappels, export et suppression', () async {
    await entrer('699887766');
    expect(await session.api.appeler('GET', '/me/cards'), isEmpty);
    await session.api.appeler('POST', '/me/cards', {'merchantId': 'lac'});
    await session.api.appeler('PATCH', '/me', {'firstName': 'Paul', 'birthDate': '1990-05-02'});
    final vu = await session.api.appeler('PATCH', '/me/shops/lac/sharing', {'FIRST_NAME': true, 'BIRTHDAY': true});
    expect(vu['seenByShop']['label'], 'Paul');
    expect(vu['seenByShop']['birthday'], '02/05');
    final r = await session.api.appeler('PATCH', '/me/reminders', {'enabled': true, 'allShops': true});
    expect(r['enabled'], true);
    expect((await carte('lac'))['reminders'], true);
    expect((await session.api.appeler('GET', '/me/export'))['cartes'], hasLength(1));
    await session.api.appeler('DELETE', '/me');
    await entrer('600000001');
    expect((await session.api.appeler('PATCH', '/me/reminders', {'enabled': true}))['next'], isNotNull);
  });

  test('refonte : une nouvelle carte est signalée une seule fois, la caisse suit son ticket', () async {
    await entrer('699887766');
    expect((await session.api.appeler('POST', '/me/cards', {'merchantId': 'lac'}))['newCard'], true);
    expect((await session.api.appeler('POST', '/me/cards', {'merchantId': 'lac'}))['newCard'], false);
    final jeton = await qr('TO', 'Salon');
    expect((await session.horsLigne.reclamer(session.compte, jeton))['newCard'], true);
    expect((await session.horsLigne.reclamer(session.compte, jeton))['newCard'], false);
    await entrer('600000002');
    final t = await session.api.appeler('POST', '/cashier/tickets', {'amount': 8000});
    expect((await session.api.appeler('GET', '/cashier/tickets/${t['ticketId']}'))['used'], false);
    await entrer('600000001');
    await session.horsLigne.reclamer(session.compte, t['token']);
    await entrer('600000002');
    expect((await session.api.appeler('GET', '/cashier/tickets/${t['ticketId']}'))['used'], true);
  });

  test('Découvrir montre des commerces qu’Awa n’a pas encore, avec cadeau, téléphone et horaires', () async {
    await entrer('600000001');
    final boutiques = await session.api.appeler('GET', '/shops') as List;
    final siennes = {for (final c in await session.api.appeler('GET', '/me/cards')) c['merchant']['id']};
    expect(boutiques.where((b) => !siennes.contains(b['id'])), hasLength(5));
    expect(boutiques.every((b) => b['gifts'].length == 1 && b['stores'][0]['phone'] != null && b['stores'][0]['hours'] != null), true);
  });

  test('la caisse annule un code, connaît le client d’un ticket scanné et calcule une remise', () async {
    await entrer('600000002');
    final annule = await session.api.appeler('POST', '/cashier/tickets', {'amount': 8000});
    await session.api.appeler('DELETE', '/cashier/tickets/${annule['ticketId']}');
    await entrer('600000001');
    await expectLater(session.horsLigne.reclamer('awa', annule['token']), throwsA(isA<ErreurKado>().having((e) => e.code, 'code', 'TICKET_EXPIRED')));
    await entrer('600000002');
    final t = await session.api.appeler('POST', '/cashier/tickets', {'amount': 8000});
    await entrer('600000001');
    await session.horsLigne.reclamer('awa', t['token']);
    await entrer('600000002');
    final etat = await session.api.appeler('GET', '/cashier/tickets/${t['ticketId']}');
    expect((etat['client'], etat['programs'][0]['gained']), ('Client n° 4796', 1));
    await expectLater(session.api.appeler('DELETE', '/cashier/tickets/${t['ticketId']}'), throwsA(isA<ErreurKado>().having((e) => e.code, 'code', 'TICKET_USED')));
    final r = await session.api.appeler('POST', '/cashier/rewards', {'token': await qr('R', '30 %')});
    expect((r['reward']['type'], r['reward']['value'], r['reward']['maxDiscountAmount']), ('PERCENT_DISCOUNT', 30, 15000));
    expect((await session.api.appeler('GET', '/cashier/rewards/${r['rewardId']}'))['status'], 'RESERVED');
  });

  testWidgets('refonte : ajouter une boutique demande le partage', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.6;
    addTearDown(t.view.reset);
    Future<void> attendre() async {
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    }

    await t.runAsync(() async {
      await session.demarrer();
      await entrer('600000001');
    });
    await t.pumpWidget(Application(session: session));
    await attendre();
    await t.tap(find.text('Découvrir').last);
    await attendre();
    expect(find.text('À découvrir'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'lac');
    await attendre();
    await t.tap(find.text('Pharmacie du Lac').last);
    await attendre();
    await t.tap(find.text('Ajouter la carte'));
    await attendre();
    expect(find.text('Votre carte est prête'), findsOneWidget);
    await t.tap(find.text('Continuer'));
    await attendre();
    expect(find.text('Que voulez-vous partager avec Pharmacie du Lac ?'), findsOneWidget);
    await t.tap(find.text('Ne rien partager'));
    await attendre();
    expect(find.text('Que voulez-vous partager avec Pharmacie du Lac ?'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('le bandeau ouvre les commandes et fait entrer Awa', (t) async {
    t.view.physicalSize = const Size(720, 1440);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.runAsync(session.demarrer);
    await t.pumpWidget(Application(session: session));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Démo, données fictives'));
    await t.pumpAndSettle();
    await t.tap(find.text('Awa, cliente'));
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Bonjour Awa'), findsOneWidget);
    expect(find.text('Salon Élégance'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
