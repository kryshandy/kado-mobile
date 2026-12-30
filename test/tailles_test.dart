/// Chaque écran, du téléphone plié à la tablette, droit ou couché, avec le texte normal, agrandi et au maximum.
/// Flutter ne signale que les débordements de lignes et de colonnes. Ici on mesure aussi chaque texte affiché.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:kado/coeur/api.dart';
import 'package:kado/coeur/jetons.dart';
import 'package:kado/coeur/session.dart';
import 'package:kado/ecrans/client.dart';
import 'package:kado/interface/communs.dart';
import 'package:kado/interface/scanner.dart';
import 'package:kado/main.dart';

import 'outils.dart';
import 'veille_test.dart' show FauxSysteme;

const _ecrans = {
  'téléphone plié': Size(280, 653),
  'petit téléphone': Size(320, 568),
  'téléphone courant': Size(360, 640),
  'grand téléphone': Size(412, 915),
  'petit téléphone couché': Size(568, 320),
  'grand téléphone couché': Size(915, 412),
  'téléphone déplié': Size(673, 841),
  'tablette': Size(800, 1280),
  'tablette couchée': Size(1280, 800),
};
const _barreHaut = 24.0, _barreBas = 48.0; // les trois boutons d'Android

void main() {
  final Map reponses = jsonDecode(File('contrats/reponses.json').readAsStringSync());
  // Des noms et des montants longs, comme chez de vrais commerçants.
  const nom = 'Boulangerie Pâtisserie Ngono et Frères';
  const regle = 'Après 50 000 FCFA d’achats : 30 % de réduction, sans dépasser 15 000 FCFA.';
  final commerce = {'id': 'm1', 'name': nom, 'sector': 'boulangerie, pâtisserie', 'color': '#7A2E5D', 'status': 'ACTIVE'};
  final cadeau = {'id': 'r1', 'label': '30 % de réduction sur tout le magasin', 'expiresAt': '2027-01-18T10:00:00Z', 'status': 'AVAILABLE'};
  final cartes = [
    {'merchant': commerce, 'clientNumber': 434796, 'reminders': false, 'rewards': [cadeau, {...cadeau, 'id': 'r2', 'status': 'RESERVED', 'label': 'un jus de 1 litre offert'}],
      'programs': [{'name': 'F', 'unit': 'CUMULATIVE_AMOUNT', 'text': regle, 'value': 1030000, 'next': 1500000}]},
    {'merchant': {...commerce, 'id': 'm2', 'name': 'Salon Élégance'}, 'clientNumber': 1, 'reminders': false, 'rewards': [], 'programs': [{'name': 'F', 'unit': 'STAMPS', 'text': 'Après 10 coiffures : une offerte.', 'value': 4, 'next': 10}]},
  ];
  final emplois = [
    <String, dynamic>{...(reponses['commerce GET /me']['jobs'][0] as Map), 'merchantId': 'm1', 'merchant': nom, 'maxAmount': 10000000},
    <String, dynamic>{...(reponses['commerce GET /me']['jobs'][0] as Map), 'merchantId': 'm2', 'merchant': 'Salon Élégance'},
  ];
  final achat = (reponses['client GET /me/history']['results'] as List).first as Map;
  final boutique = (reponses['client GET /shops'] as List).first as Map;

  late Set<String> defauts;
  var scanne = false; // le client a scanné le ticket de la caisse
  late Session session;

  setUpAll(() async {
    for (final (famille, graisses) in [('Poppins', [400, 500, 600]), ('Montserrat', [700, 800])]) {
      final chargeur = FontLoader(famille);
      for (final g in graisses) {
        chargeur.addFont(File('assets/polices/$famille-$g.ttf').readAsBytes().then(ByteData.sublistView));
      }
      await chargeur.load();
    }
  });

  Future<void> passer(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
  }

  Object? repondre(String chemin) => switch (chemin) {
        'GET /me/cards' => cartes,
        'GET /me/history' => {'count': 2, 'next': null, 'previous': null, 'results': [
            {...achat, 'amount': 1250000, 'gains': [{'value': -1250000, 'unit': 'CUMULATIVE_AMOUNT'}]},
            {...achat, 'kind': 'PURCHASE', 'amount': 12500, 'offline': true, 'reason': '', 'gains': [{'value': 25, 'unit': 'POINTS'}]},
          ]},
        'GET /shops' => [{...boutique, 'name': nom, 'offers': [regle]}, {...boutique, 'id': 'm3', 'name': 'Salon Élégance', 'sector': 'coiffure', 'gifts': ['une coiffure offerte'], 'stores': [
            {'id': 's3', 'name': 'Salon Élégance', 'address': 'Carrefour Bastos', 'latitude': 3.892, 'longitude': 11.512, 'phone': '+237677000000', 'hours': 'Du lundi au samedi, de 8 h à 19 h'}]}],
        'GET /me/devices' => [{'id': 'x', 'label': 'Kado, Samsung Galaxy A05s', 'createdAt': '2026-12-19T23:38:48Z', 'revokedAt': null}],
        'GET /me/reminders' => {...reponses['client GET /me/reminders'] as Map, 'frequency': 'MONTHLY', 'nearby': true},
        'POST /cashier/rewards' => {'rewardId': 'r1', 'reward': {'label': cadeau['label'], 'type': 'PERCENT_DISCOUNT', 'value': 30, 'maxDiscountAmount': 1500000}},
        'GET /cashier/tickets/{}' => reponses['commerce GET /cashier/tickets/{}${scanne ? ' (scanné)' : ''}'],
        'POST /me/cards' => {'newCard': true},
        'POST /auth/code' || 'PATCH /me/reminders' => {'ok': true},
        _ => reponses['client $chemin'] ?? reponses['commerce $chemin'],
      };

  Future<void> ouvrir(WidgetTester t, Size ecran, double texte, {List? jobs, bool connecte = true}) async {
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = ecran
      ..padding = const FakeViewPadding(top: _barreHaut, bottom: _barreBas)
      ..viewPadding = const FakeViewPadding(top: _barreHaut, bottom: _barreBas);
    t.platformDispatcher.textScaleFactorTestValue = texte;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    // L'appareil photo n'existe pas ici : l'écran de scan montre son message d'erreur.
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('dev.steenbakker.mobile_scanner/scanner/method'), (a) async => a.method == 'state' ? 2 : null);
    defauts = {};
    final coffre = CoffreMemoire(), cles = creerCles();
    final identite = {'id': base64Url.encode(List.filled(9, 7)), 'prive': cles.prive, 'chiffre': base64Url.encode(List.filled(32, 7))};
    await coffre.ecrire('telephone|c1', identite);
    await coffre.ecrire('tickets|c1', ['O2.a.b']);
    await coffre.ecrire('caisse|m1', {...identite, 'nom': 'Comptoir principal du rez-de-chaussée', 'dernier': 3, 'bloquee': true, 'ventes': [
      {'n': 1, 'a': 1250000, 't': 1766200000, 'etat': 'ENVOYEE', 'resultat': {}},
      {'n': 2, 'a': 1250000, 't': 1766200000, 'etat': 'REFUSEE', 'resultat': {'message': 'Cet appareil a été bloqué par un responsable.'}},
    ]});
    session = Session(Api(coffre, adresse: 'http://essai', client: MockClient((d) async {
      final chemin = d.url.path.replaceFirst('/api/v1', '').replaceFirstMapped(RegExp(r'(shops|rewards)/[^/]+'), (m) => '${m[1]}/{}').replaceFirst(RegExp(r'tickets/[^/]+'), 'tickets/{}');
      final corps = repondre('${d.method} $chemin');
      return corps == null ? reponse({'error': {'code': 'NOT_FOUND', 'message': 'Introuvable.'}}, 404) : reponse(corps);
    })), FauxSysteme()..accorde = (notifications: false, heureExacte: false, position: false, precise: true))
      ..pret = true;
    if (connecte) {
      session.moi = jsonDecode(jsonEncode({...reponses['client GET /me'] as Map, 'id': 'c1', 'firstName': 'Marie-Antoinette', 'lastName': 'Ngo Bassong', 'jobs': jobs ?? []}));
      if (connecte) {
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

  /// Le contenu de l'écran tel qu'il est affiché à cet instant.
  void mesurer(WidgetTester t, String page, {bool bas = false}) {
    final ecran = t.view.physicalSize;
    for (Object? e; (e = t.takeException()) != null;) {
      defauts.add('$page : ${'$e'.split('\n').first}');
    }
    for (final element in find.byType(RichText).evaluate()) {
      final p = element.renderObject;
      if (p is! RenderParagraph || !p.hasSize) continue;
      final texte = p.text.toPlainText();
      if (texte.isEmpty || texte.codeUnitAt(0) >= 0xE000 && texte.codeUnitAt(0) < 0xF900) continue; // une icône
      void defaut(String quoi) => defauts.add('$page : « $texte » $quoi');
      if (p.didExceedMaxLines) defaut('est coupé');
      if (p.textSize.height > p.size.height + 1 || p.textSize.width > p.size.width + 1) defaut('dépasse de sa place');
      for (final mot in RegExp(r'[^ \n-]+').allMatches(texte)) {
        final hauts = p.getBoxesForSelection(TextSelection(baseOffset: mot.start, extentOffset: mot.end)).map((b) => b.top.round()).toSet();
        if (hauts.length > 1) defaut('a un mot cassé : ${mot[0]}');
      }
      final place = MatrixUtils.transformRect(p.getTransformTo(null), Offset.zero & p.size);
      final rangee = Scrollable.maybeOf(element, axis: Axis.horizontal) != null; // elle se fait glisser du doigt
      if (!rangee && (place.left < -1 || place.right > ecran.width + 1)) defaut('sort de l’écran');
      if (element.findAncestorWidgetOfExactType<AppBar>() != null && (place.top < _barreHaut - 1 || place.bottom > _barreHaut + kToolbarHeight + 1)) defaut('sort de la barre du haut');
      if (bas && place.bottom > ecran.height - _barreBas + 1 && element.findAncestorWidgetOfExactType<Onglets>() == null) defaut('reste sous les boutons du téléphone');
    }
    for (final qr in find.byType(Qr).evaluate()) {
      if (qr.size!.height > ecran.height - _barreHaut - _barreBas - kToolbarHeight) defauts.add('$page : le code QR ne tient pas entier à l’écran');
    }
    for (final s in find.byType(Scanner).evaluate()) {
      if ((s.findRenderObject()! as RenderBox).size.width > 640) defauts.add('$page : l’appareil photo est démesuré');
    }
  }

  ScrollPosition? defilement(WidgetTester t) => find.byType(Scrollable).evaluate().map((e) => (e as StatefulElement).state as ScrollableState)
      .where((s) => s.position.axis == Axis.vertical && s.position.hasContentDimensions && s.position.maxScrollExtent > 0 && s.context.findAncestorWidgetOfExactType<Scanner>() == null && s.widget.physics is! NeverScrollableScrollPhysics).lastOrNull?.position;

  /// De haut en bas : une liste ne construit que ce qui se voit.
  Future<void> examiner(WidgetTester t, String page, {bool fenetre = false}) async {
    final p = defilement(t);
    p?.jumpTo(0);
    await t.pump();
    while (p != null && p.pixels < p.maxScrollExtent) {
      mesurer(t, page);
      p.jumpTo(min(p.pixels + max(40, p.viewportDimension * .7), p.maxScrollExtent));
      await t.pump();
    }
    mesurer(t, page, bas: !fenetre);
    p?.jumpTo(0);
    await t.pump();
  }

  Future<void> toucher(WidgetTester t, Finder cible) async {
    final p = defilement(t);
    while (cible.evaluate().isEmpty && p != null && p.pixels < p.maxScrollExtent) {
      p.jumpTo(min(p.pixels + max(40, p.viewportDimension * .7), p.maxScrollExtent));
      await t.pump();
    }
    expect(cible, findsWidgets);
    await t.ensureVisible(cible.first);
    await t.pump();
    await t.tap(cible.first);
    await passer(t);
  }

  Future<void> retour(WidgetTester t) async {
    t.state<NavigatorState>(find.byType(Navigator).first).pop();
    await passer(t);
  }

  Future<void> clavier(WidgetTester t, bool ouvert) async {
    t.view.viewInsets = ouvert ? FakeViewPadding(bottom: t.view.physicalSize.height * .5) : FakeViewPadding.zero;
    t.view.padding = FakeViewPadding(top: _barreHaut, bottom: ouvert ? 0 : _barreBas);
    await passer(t);
  }

  Future<void> finir(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    expect(defauts, isEmpty, reason: '\n${defauts.join('\n')}');
  }

  for (final MapEntry(key: ecran, value: taille) in _ecrans.entries) {
    for (final texte in const [1.0, 1.3, 3.0]) {
      final ou = '$ecran, texte × $texte';

      testWidgets('connexion et client, $ou', (t) async {
        await ouvrir(t, taille, texte, connecte: false);
        await examiner(t, 'connexion');
        await clavier(t, true);
        mesurer(t, 'connexion, clavier');
        await clavier(t, false);
        await toucher(t, find.text('Recevoir le code'));
        await examiner(t, 'code reçu');

        await ouvrir(t, taille, texte);
        await examiner(t, 'mes cartes');
        await toucher(t, find.textContaining('cadeaux vous attendent'));
        await examiner(t, 'cadeaux');
        await toucher(t, find.textContaining('Un jus de'));
        await examiner(t, 'cadeau réservé');
        await retour(t);
        await toucher(t, find.textContaining('réduction sur tout'));
        await examiner(t, 'cadeau');
        await toucher(t, find.text('Utiliser maintenant'));
        await examiner(t, 'code du cadeau');
        await retour(t);
        await retour(t);
        await toucher(t, find.text(nom));
        await examiner(t, 'ma carte');
        await toucher(t, find.text('Mes achats ici'));
        await examiner(t, 'mes achats');
        await retour(t);
        await toucher(t, find.textContaining('Ce que cette boutique'));
        await examiner(t, 'mon partage');
        await retour(t);
        await retour(t);
        await toucher(t, find.text('Mon code'));
        await examiner(t, 'mon code');
        await retour(t);
        await toucher(t, find.byIcon(Icons.storefront_outlined));
        await examiner(t, 'découvrir');
        await clavier(t, true);
        mesurer(t, 'découvrir, clavier');
        await clavier(t, false);
        await toucher(t, find.bySemanticsLabel(RegExp('^Salon Élégance, ')));
        mesurer(t, 'découvrir, boutique choisie');
        await toucher(t, find.byTooltip('Agrandir le plan'));
        mesurer(t, 'grand plan');
        await toucher(t, find.bySemanticsLabel(RegExp('^Salon Élégance, ')));
        mesurer(t, 'grand plan, boutique choisie');
        await retour(t);
        await toucher(t, find.descendant(of: find.byType(Panneau), matching: find.text('Salon Élégance')));
        await examiner(t, 'page de la boutique');
        await toucher(t, find.text('Ajouter la carte'));
        await examiner(t, 'carte ajoutée', fenetre: true);
        await toucher(t, find.text('Continuer'));
        await examiner(t, 'première question de partage', fenetre: true);
        await toucher(t, find.text('Ne rien partager'));
        await retour(t);
        await toucher(t, find.byIcon(Icons.qr_code_scanner));
        await examiner(t, 'scanner');
        await finir(t);
      });

      testWidgets('profil et rappels, $ou', (t) async {
        await ouvrir(t, taille, texte);
        await toucher(t, find.byIcon(Icons.person_outline));
        await examiner(t, 'profil');
        await toucher(t, find.textContaining('Marie-Antoinette'));
        await examiner(t, 'mes informations');
        await toucher(t, find.textContaining('Né(e) le'));
        mesurer(t, 'date de naissance');
        await retour(t);
        await retour(t);
        await toucher(t, find.text('Mes rappels'));
        await examiner(t, 'mes rappels');
        await toucher(t, find.text('À 10 h 00'));
        mesurer(t, 'heure du rappel');
        await retour(t);
        await toucher(t, find.text('Me prévenir près d’une boutique'));
        await retour(t);
        await toucher(t, find.text('Ce que je partage'));
        await examiner(t, 'qui sait quoi');
        await retour(t);
        await toucher(t, find.text('Supprimer mon compte'));
        await examiner(t, 'supprimer mon compte', fenetre: true);
        await finir(t);
      });

      testWidgets('caisse, $ou', (t) async {
        await ouvrir(t, taille, texte, jobs: emplois);
        for (final c in ['1', '2', '5', '00', '00']) {
          await toucher(t, find.text(c));
        }
        await examiner(t, 'caisse');
        await toucher(t, find.text('Afficher le code'));
        await examiner(t, 'code du ticket');
        scanne = true;
        await t.pump(const Duration(seconds: 3));
        await passer(t);
        expect(find.text('Achat compté'), findsOneWidget);
        await examiner(t, 'ticket scanné');
        scanne = false;
        await retour(t);
        await toucher(t, find.textContaining('refusée'));
        await examiner(t, 'ventes gardées');
        await toucher(t, find.text('J’ai vu'));
        await retour(t);
        await toucher(t, find.text('Travailler sans réseau'));
        await examiner(t, 'autoriser cet appareil', fenetre: true);
        await clavier(t, true);
        mesurer(t, 'autoriser cet appareil, clavier');
        await clavier(t, false);
        await retour(t);
        await toucher(t, find.text('Remettre un cadeau'));
        await examiner(t, 'code du cadeau à scanner');
        t.widget<Scanner>(find.byType(Scanner)).lu('R2.a');
        await passer(t);
        await t.ensureVisible(find.byType(TextField).first);
        await t.enterText(find.byType(TextField).first, '1250000');
        await passer(t);
        await examiner(t, 'cadeau à remettre');
        expect(find.text('375\u00a0000\u00a0FCFA', skipOffstage: false), findsWidgets);
        await toucher(t, find.text('Cadeau remis au client'));
        await examiner(t, 'cadeau remis');
        await retour(t);
        await toucher(t, find.byIcon(Icons.arrow_drop_down));
        mesurer(t, 'choix du commerce');
        await finir(t);

        await ouvrir(t, taille, texte, jobs: [emplois.first]);
        mesurer(t, 'caisse, un commerce');
        await finir(t);
      });

      testWidgets('résultat d’un scan, $ou', (t) async {
        await ouvrir(t, taille, texte);
        final gain = {'amount': 1250000, 'occurredAt': '2026-12-19T23:38:47Z', 'replayed': true, 'merchant': commerce, 'unlocked': [cadeau], 'programs': [{'unit': 'CUMULATIVE_AMOUNT', 'gained': 1250000, 'after': 1250000, 'text': regle, 'next': 1500000}]};
        ouvrirPage(t.element(find.byType(Client)), Scaffold(body: ListView(children: [Gain(gain)])));
        await passer(t);
        await examiner(t, 'résultat du scan');
        await toucher(t, find.text('Ouvrir mon cadeau'));
        mesurer(t, 'cadeau emballé');
        await t.tap(find.text('Touchez pour ouvrir'));
        await t.pump();
        await t.pump(const Duration(seconds: 3));
        await examiner(t, 'cadeau ouvert');
        await finir(t);
      });
    }
  }
}
