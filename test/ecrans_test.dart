/// Les écrans s'affichent avec de vraies réponses du serveur, enregistrées dans contrats/reponses.json.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show ClientException;
import 'package:http/testing.dart';
import 'package:kado/coeur/api.dart';
import 'package:kado/coeur/session.dart';
import 'package:kado/ecrans/client.dart';
import 'package:kado/interface/communs.dart';
import 'package:kado/main.dart';

import 'outils.dart';

void main() {
  final Map reponses = jsonDecode(File('contrats/reponses.json').readAsStringSync());
  final inconnues = <String>[];
  final change = <String, dynamic Function()>{}; // réponses qui évoluent pendant un essai

  Future<void> passer(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> ouvrir(WidgetTester t, {String qui = 'client', bool cartesDejaConnues = true}) async {
    // Petit téléphone et texte agrandi : un débordement fait échouer le test.
    t.view.physicalSize = const Size(640, 1280);
    t.view.devicePixelRatio = 2;
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    inconnues.clear();
    change.clear();
    final session = Session(Api(CoffreMemoire(), adresse: 'http://essai', client: MockClient((d) async {
      final chemin = d.url.path.replaceFirst('/api/v1', '').replaceFirstMapped(RegExp(r'(shops|rewards|tickets)/[^/]+'), (m) => '${m[1]}/{}');
      final cle = '$qui ${d.method} $chemin';
      final corps = change[cle]?.call() ?? reponses[cle];
      if (corps == null) inconnues.add('$qui ${d.method} $chemin');
      return corps == null ? reponse({'error': {'code': 'NOT_FOUND', 'message': 'Introuvable.'}}, 404) : reponse(corps);
    })))
      ..moi = Map<String, dynamic>.from(reponses['$qui GET /me'])
      ..pret = true;
    if (cartesDejaConnues) {
      final cartes = reponses['$qui GET /me/cards'];
      if (cartes is List) {
        await session.api.coffre.ecrire('cartes_connues|${session.compte}', [for (final c in cartes) (c['merchant'] as Map)['id'].toString()]);
        await session.api.coffre.ecrire('cartes_connues_init|${session.compte}', true);
        for (final c in cartes) {
          await session.api.coffre.ecrire('consentement|${session.compte}|${(c['merchant'] as Map)['id']}', true);
        }
      }
    }
    session.api.commerce = session.emploi?['merchantId'];
    await t.pumpWidget(Application(session: session));
    await passer(t);
  }

  Future<void> toucher(WidgetTester t, Finder cible) async {
    if (cible.evaluate().isEmpty) await t.drag(find.byType(Scrollable).last, const Offset(0, -300));
    await t.pump();
    await t.ensureVisible(cible.first);
    await t.pump();
    await t.tap(cible.first);
    await passer(t);
  }

  Future<void> fermer(WidgetTester t) async {
    expect(inconnues, isEmpty);
    await t.pumpWidget(const SizedBox());
  }

  testWidgets('le client ouvre sa carte, ses achats et son partage', (t) async {
    await ouvrir(t);
    expect(find.text('sur 2 tampons'), findsOneWidget);
    expect(find.byTooltip('Ouvrir la caisse'), findsNothing);
    await toucher(t, find.text('Marché Horizon'));
    await toucher(t, find.text('Mes achats ici', skipOffstage: false));
    expect(find.textContaining('Achat annulé', skipOffstage: false), findsOneWidget);
    expect(find.textContaining('Montant tapé deux fois', skipOffstage: false), findsOneWidget);
    t.state<NavigatorState>(find.byType(Navigator).first).pop();
    await passer(t);
    await toucher(t, find.textContaining('Ce que cette boutique sait', skipOffstage: false));
    expect(find.textContaining('14/03', skipOffstage: false), findsOneWidget);
    await fermer(t);
  });

  testWidgets('le client voit l’annuaire, ses cadeaux et ses appareils', (t) async {
    await ouvrir(t);
    await toucher(t, find.text('Découvrir'));
    expect(find.text('Marché Horizon', skipOffstage: false), findsWidgets);
    await toucher(t, find.text('Cadeaux'));
    expect(find.textContaining('Un cadeau', skipOffstage: false), findsWidgets);
    await toucher(t, find.text('Profil'));
    await toucher(t, find.text('Mes rappels'));
    expect(find.textContaining('Un cadeau vous attend', skipOffstage: false), findsOneWidget);
    await t.scrollUntilVisible(find.text('Garder mon activité'), 200, scrollable: find.byType(Scrollable).last);
    t.state<NavigatorState>(find.byType(Navigator).first).pop();
    await passer(t);
    await t.scrollUntilVisible(find.text('Appareil de test'), 200, scrollable: find.byType(Scrollable).first);
    await fermer(t);
  });

  testWidgets('Découvrir montre aussi les commerces que le client n’a pas encore', (t) async {
    final boutiques = reponses['client GET /shops'] as List;
    reponses['client GET /shops'] = [...boutiques, {...boutiques.first as Map, 'id': 'autre', 'name': 'Boulangerie du Rond-point'}];
    addTearDown(() => reponses['client GET /shops'] = boutiques);
    await ouvrir(t);
    await toucher(t, find.text('Découvrir'));
    await t.scrollUntilVisible(find.text('Boulangerie du Rond-point'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('À découvrir', skipOffstage: false), findsOneWidget);
    await t.scrollUntilVisible(find.text('Déjà dans vos cartes'), 200, scrollable: find.byType(Scrollable).first);
    await fermer(t);
  });

  testWidgets('après un ticket ajouté tout seul, l’écran des cartes se relit', (t) async {
    final cartes = reponses['client GET /me/cards'];
    reponses['client GET /me/cards'] = [];
    addTearDown(() => reponses['client GET /me/cards'] = cartes);
    await ouvrir(t);
    expect(find.textContaining('Votre première carte'), findsOneWidget);
    reponses['client GET /me/cards'] = cartes;
    Kado.de(t.element(find.byType(Client))).aRelire.value++;
    await passer(t);
    expect(find.text('Marché Horizon'), findsOneWidget);
    await fermer(t);
  });

  testWidgets('une première carte créée par le caissier déclenche la demande de partage', (t) async {
    final cartes = reponses['client GET /me/cards'];
    reponses['client GET /me/cards'] = [];
    addTearDown(() => reponses['client GET /me/cards'] = cartes);
    await ouvrir(t, cartesDejaConnues: false);
    // première ouverture sans carte : initialise le suivi sans poser de question
    expect(find.text('Que voulez-vous partager avec Marché Horizon ?'), findsNothing);
    // la carte arrive ensuite (créée par le caissier), au rechargement
    reponses['client GET /me/cards'] = cartes;
    Kado.de(t.element(find.byType(Client))).aRelire.value++;
    await passer(t);
    expect(find.text('Que voulez-vous partager avec Marché Horizon ?'), findsOneWidget);
    // Rien n’est coché d’avance : partager demande un geste.
    expect([for (final b in t.widgetList<SwitchListTile>(find.byType(SwitchListTile, skipOffstage: false))) b.value], [false, false]);
    await toucher(t, find.text('Ne rien partager'));
    expect(find.text('Que voulez-vous partager avec Marché Horizon ?'), findsNothing);
    await fermer(t);
  });

  testWidgets('l’employé arrive sur la caisse et tape un montant', (t) async {
    await ouvrir(t, qui: 'commerce');
    for (final c in ['1', '2', '5', '00']) {
      await t.ensureVisible(find.text(c).last);
      await t.tap(find.text(c).last);
      await t.pump();
    }
    expect(find.text('12\u00a0500\u00a0FCFA', skipOffstage: false), findsOneWidget);
    // Les touches ne bougent pas pendant la saisie, et « Travailler sans réseau » est un bouton à lui seul.
    double ecart() => t.getTopLeft(find.text('8', skipOffstage: false)).dy - t.getTopLeft(find.text('Montant de l’achat', skipOffstage: false)).dy;
    final avant = ecart();
    await t.ensureVisible(find.text('8'));
    await t.pump();
    await t.tap(find.text('8'));
    await t.pump();
    expect(find.text('125\u00a0008\u00a0FCFA', skipOffstage: false), findsOneWidget);
    expect(ecart(), avant);
    expect(find.bySemanticsLabel(RegExp('Montant.*Travailler', dotAll: true)), findsNothing);
    await fermer(t);
  });

  testWidgets('un code n’est dit expiré que si le serveur confirme que personne ne l’a scanné', (t) async {
    const suivi = 'commerce GET /cashier/tickets/{}';
    Future<void> afficher() async {
      await ouvrir(t, qui: 'commerce');
      await toucher(t, find.text('5'));
      await toucher(t, find.text('Afficher le code'));
      expect(find.byType(Qr), findsOneWidget);
    }

    // Scanné pendant une coupure de la caisse : dix minutes plus tard, on ne propose pas de refaire un code.
    await afficher();
    change[suivi] = () => throw ClientException('coupé');
    await t.pump(const Duration(minutes: 10));
    await passer(t);
    expect(find.byType(Qr), findsNothing);
    expect(find.text('Vérification en attente'), findsOneWidget);
    change[suivi] = () => reponses['$suivi (scanné)'];
    await t.pump(const Duration(seconds: 3));
    await passer(t);
    expect(find.text('Achat compté'), findsOneWidget);
    await fermer(t);

    await afficher();
    await t.pump(const Duration(minutes: 10));
    await passer(t);
    expect(find.text('Ce code a expiré'), findsOneWidget);
    await fermer(t);
  });

  testWidgets('un cadeau déjà scanné par la caisse se met à jour, même en revenant sur la page', (t) async {
    await ouvrir(t);
    final cartes = jsonDecode(jsonEncode(reponses['client GET /me/cards'])) as List;
    final cadeau = (cartes.first['rewards'] as List).first as Map..['status'] = 'RESERVED';
    change['client GET /me/cards'] = () => cartes;
    ouvrirPage(t.element(find.byType(Client)), Cadeau(cadeau['id']));
    await passer(t);
    expect(find.text('J’ai reçu mon cadeau'), findsOneWidget);
    (cartes.first['rewards'] as List).clear(); // la caisse confirme la remise
    await t.pump(const Duration(seconds: 3));
    await passer(t);
    expect(find.text('Bon cadeau !'), findsOneWidget);
    await fermer(t);
  });
}
