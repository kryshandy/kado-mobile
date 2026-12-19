/// Ce que l'application demande au téléphone, et ce qu'elle raconte au serveur.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:kado/coeur/api.dart';
import 'package:kado/coeur/rappels.dart';
import 'package:kado/coeur/systeme.dart';
import 'package:kado/coeur/veille.dart';

import 'outils.dart';

class FauxSysteme extends Systeme {
  Permis accorde = (notifications: true, heureExacte: true, position: true, precise: true);
  List<Rappel> prevus = [];
  List<Zone> zones = [];
  late void Function(Map) touche;
  @override
  Future<void> preparer(void Function(Map) touche) async => this.touche = touche;
  @override
  Future<Permis> permis() async => accorde;
  @override
  Future<void> programmer(List<Rappel> rappels) async => prevus = rappels;
  @override
  Future<void> surveiller(List<Zone> zones) async => this.zones = zones;
  @override
  Future<Point?> dernierePosition() async => (latitude: 3.87, longitude: 11.54);
  @override
  Future<void> toutArreter() async {
    prevus = [];
    zones = [];
  }
}

void main() {
  late FauxSysteme systeme;
  late CoffreMemoire coffre;
  late Veille veille;
  late Map<String, dynamic> reglages;
  late List cartes;
  late List<Map> recus;
  late DateTime heure;
  var reseau = true;

  setUp(() {
    systeme = FauxSysteme();
    coffre = CoffreMemoire();
    recus = [];
    reseau = true;
    heure = DateTime.utc(2027, 1, 4, 6);
    reglages = {'enabled': true, 'frequency': 'DAILY', 'weekday': 6, 'time': '10:00', 'gifts': true, 'nearby': true, 'activity': true};
    cartes = [
      {
        'merchant': {'id': 'a1', 'name': 'Jus Fraîcheur', 'status': 'ACTIVE'},
        'stores': [{'id': 's1', 'latitude': 3.871, 'longitude': 11.541}, {'id': 's2', 'latitude': null, 'longitude': null}],
        'programs': [{'value': 9, 'next': 10, 'unit': 'STAMPS', 'text': 'Après 10 achats : un jus offert.'}],
        'rewards': [], 'reminders': true, 'lastVisit': '2027-01-02T12:00:00Z',
      },
    ];
    veille = Veille(Api(coffre, adresse: 'http://essai', client: MockClient((d) async {
      if (!reseau) throw const SocketException('coupé');
      if (d.method == 'POST') {
        final Map corps = jsonDecode(d.body);
        recus.addAll(List<Map>.from(corps['events']));
        return reponse({'accepted': corps['events'].length});
      }
      return reponse(d.url.path.endsWith('/me/cards') ? cartes : reglages);
    })), systeme, horloge: () => heure);
  });

  test('programme dix rappels au plus, et les zones des magasins qui ont une position', () async {
    await veille.rafraichir('moi');
    expect(systeme.prevus, hasLength(10));
    expect(systeme.prevus.first.at, DateTime.utc(2027, 1, 4, 9)); // 10 h au Cameroun
    expect([for (final z in systeme.zones) z.id], ['s1']);
  });

  test('propose les rappels jusqu’à ce que le client ait vu les réglages', () async {
    reglages['enabled'] = false;
    await veille.rafraichir('moi');
    expect(veille.proposer, isTrue);
    await veille.vu();
    await veille.rafraichir('moi');
    expect(veille.proposer, isFalse);
    expect(systeme.prevus, isEmpty);
  });

  test('sans réseau, programme avec la dernière copie', () async {
    await veille.rafraichir('moi');
    systeme.prevus = [];
    reseau = false;
    await veille.rafraichir('moi');
    expect(systeme.prevus, hasLength(10));
  });

  test('ne surveille rien sans l’accord du client ou du téléphone', () async {
    reglages['nearby'] = false;
    await veille.rafraichir('moi');
    expect(systeme.zones, isEmpty);
    reglages['nearby'] = true;
    systeme.accorde = (notifications: true, heureExacte: true, position: false, precise: true);
    await veille.rafraichir('moi');
    expect(systeme.zones, isEmpty);
    expect(coffre.boite[cleCartes], '[]');
  });

  test('garde les vingt magasins les plus proches', () async {
    cartes.first['stores'] = [for (var i = 30; i > 0; i--) {'id': 's$i', 'latitude': 3.87 + i / 100, 'longitude': 11.54}];
    await veille.rafraichir('moi');
    expect([for (final z in systeme.zones) z.id], [for (var i = 1; i <= 20; i++) 's$i']);
  });

  test('raconte ce qui s’est passé application fermée, une seule fois', () async {
    await veille.preparer();
    await veille.rafraichir('moi');
    expect([for (final e in recus) e['kind']], ['APP_OPENED']);
    recus.clear();

    heure = DateTime.utc(2027, 1, 5, 12); // deux rappels ont sonné
    await coffre.ecrire(clePassages, [{'merchantId': 'a1', 'at': '2027-01-05T11:00:00.000Z'}]);
    systeme.touche({'kind': 'NEARBY_OPENED', 'path': '/app/cartes/a1', 'merchantId': 'a1'});
    expect(veille.ouverture.value, '/app/cartes/a1');
    await veille.rafraichir('moi');
    expect([for (final e in recus) (e['kind'], e['merchantId'])],
        [('REMINDER_SENT', 'a1'), ('REMINDER_SENT', 'a1'), ('NEARBY_SENT', 'a1'), ('NEARBY_OPENED', 'a1'), ('APP_OPENED', null)]);
    recus.clear();
    await veille.rafraichir('moi');
    expect(recus, isEmpty);
  });

  test('ne raconte rien sans accord, et garde tout en attendant le réseau', () async {
    reglages['activity'] = false;
    await veille.rafraichir('moi');
    expect(recus, isEmpty);
    expect(coffre.boite.keys.where((c) => c.startsWith('activite')), isEmpty);

    reglages['activity'] = true;
    await veille.rafraichir('moi');
    recus.clear();
    reseau = false;
    heure = heure.add(const Duration(hours: 2));
    await veille.rafraichir('moi');
    reseau = true;
    await veille.rafraichir('moi');
    expect([for (final e in recus) e['kind']], ['APP_OPENED']);
  });

  test('à la déconnexion, plus rien ne reste', () async {
    await veille.rafraichir('moi');
    await veille.oublier();
    expect(systeme.prevus, isEmpty);
    expect(systeme.zones, isEmpty);
    expect(coffre.boite.keys.where((c) => c.startsWith('veille|') || c.startsWith('activite|')), isEmpty);
  });
}
