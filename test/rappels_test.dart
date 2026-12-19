/// Mêmes exemples que le serveur et le site : un rappel ne dépend pas de l'endroit où il est calculé.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kado/coeur/rappels.dart';

List exemples(String nom) => jsonDecode(File('contrats/$nom').readAsStringSync());

void main() {
  group('rappels', () {
    for (final e in exemples('rappels.json')) {
      test(e['nom'], () {
        final prevus = prevoir(e['cartes'], e['reglages'], DateTime.parse(e['debut']), DateTime.parse(e['fin']));
        expect([for (final r in prevus) (r.at, r.title, r.body, r.path, r.merchantId)],
            [for (final a in e['attendu']) (DateTime.parse(a['at']), a['title'], a['body'], a['path'], a['merchantId'])]);
      });
    }
  });

  group('passages', () {
    for (final e in exemples('passages.json')) {
      test(e['nom'], () {
        final m = messagePassage(e['carte']);
        expect(m == null ? null : {'title': m.title, 'body': m.body}, e['attendu']);
      });
    }

    test('une alerte par boutique et par semaine, deux par jour, jamais la nuit', () {
      final midi = DateTime.utc(2027, 1, 9, 11);
      Map vu(String id, Duration avant) => {'merchantId': id, 'at': midi.subtract(avant).toIso8601String()};
      expect(passagePermis('a', [], midi), isTrue);
      expect(passagePermis('a', [vu('a', const Duration(days: 6))], midi), isFalse);
      expect(passagePermis('a', [vu('a', const Duration(days: 8))], midi), isTrue);
      expect(passagePermis('a', [vu('b', const Duration(hours: 3)), vu('c', const Duration(hours: 1))], midi), isFalse);
      expect(passagePermis('a', [], DateTime.utc(2027, 1, 9, 6, 59)), isFalse); // 7 h 59 au Cameroun
      expect(passagePermis('a', [], DateTime.utc(2027, 1, 9, 19)), isFalse); // 20 h
    });

    test('oublie un cadeau expiré, et se tait le jour d’un achat', () {
      final midi = DateTime.utc(2027, 1, 9, 11);
      final carte = {
        'merchant': {'id': 'a', 'name': 'Salon', 'status': 'ACTIVE'}, 'reminders': true, 'programs': [], 'lastVisit': '2027-01-02T12:00:00Z',
        'rewards': [{'label': 'une coupe', 'expiresAt': '2027-01-10T22:00:00Z'}],
      };
      expect(alertePassage(carte, [], midi)?.body, 'Une coupe vous attend.');
      expect(alertePassage(carte, [], midi.add(const Duration(days: 3))), isNull);
      expect(alertePassage({...carte, 'lastVisit': '2027-01-09T08:00:00Z'}, [], midi), isNull);
    });

    test('mesure et écrit une distance', () {
      expect((distance(3.848, 11.502, 4.051, 9.768) / 1000).round(), 194); // Yaoundé, Douala
      expect([12, 430, 960, 2340, 12400].map((m) => ecrireDistance(m.toDouble())), ['50 m', '450 m', '1,0 km', '2,3 km', '12 km']);
    });
  });
}
