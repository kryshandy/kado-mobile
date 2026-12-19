/// Les écrans s'affichent avec de vraies réponses du serveur, enregistrées dans contrats/reponses.json.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:kado/coeur/api.dart';
import 'package:kado/coeur/session.dart';
import 'package:kado/main.dart';

import 'outils.dart';

void main() {
  final Map reponses = jsonDecode(File('contrats/reponses.json').readAsStringSync());
  final inconnues = <String>[];

  Future<void> passer(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> ouvrir(WidgetTester t, {String qui = 'client'}) async {
    // Petit téléphone et texte agrandi : un débordement fait échouer le test.
    t.view.physicalSize = const Size(640, 1280);
    t.view.devicePixelRatio = 2;
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    inconnues.clear();
    final session = Session(Api(CoffreMemoire(), adresse: 'http://essai', client: MockClient((d) async {
      final chemin = d.url.path.replaceFirst('/api/v1', '').replaceFirstMapped(RegExp(r'(shops|rewards)/[^/]+'), (m) => '${m[1]}/{}');
      final corps = reponses['$qui ${d.method} $chemin'];
      if (corps == null) inconnues.add('$qui ${d.method} $chemin');
      return corps == null ? reponse({'error': {'code': 'NOT_FOUND', 'message': 'Introuvable.'}}, 404) : reponse(corps);
    })))
      ..moi = Map<String, dynamic>.from(reponses['$qui GET /me'])
      ..pret = true;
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
    expect(find.text('0 sur 2'), findsOneWidget);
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
    expect(find.textContaining('un cadeau', skipOffstage: false), findsWidgets);
    await toucher(t, find.text('Profil'));
    await toucher(t, find.text('Mes rappels'));
    expect(find.textContaining('Un cadeau vous attend', skipOffstage: false), findsOneWidget);
    await t.scrollUntilVisible(find.text('Garder mon activité'), 200, scrollable: find.byType(Scrollable).last);
    t.state<NavigatorState>(find.byType(Navigator).first).pop();
    await passer(t);
    await t.scrollUntilVisible(find.text('Appareil de test'), 200, scrollable: find.byType(Scrollable).first);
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
    await fermer(t);
  });
}
