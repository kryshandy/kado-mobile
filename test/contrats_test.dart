/// L'application demande-t-elle seulement ce que le serveur sait faire ? Voir contrats/README.md.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kado/interface/marque.dart';
import 'package:kado/interface/papier.dart';

String lire(String chemin) => File(chemin).readAsStringSync().replaceAll('\r\n', '\n');
String nomDe(FileSystemEntity f) => f.uri.pathSegments.last;

void main() {
  final Map api = jsonDecode(lire('contrats/api.json'));
  final Map<String, dynamic> routes = api['routes'], listes = api['listes'];
  final sources = {
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
      if (f.path.endsWith('.dart')) f.path.replaceAll(r'\', '/'): lire(f.path).replaceAll(RegExp(r'\$\{[^}]*\}'), '{}'),
  };
  List methodes(String chemin) => routes[chemin.split('?').first] ?? const [];

  test('suit la même version que le serveur', () {
    final version = RegExp(r'^version: (\d+\.\d+)', multiLine: true).firstMatch(lire('pubspec.yaml'))![1];
    expect(version, (api['version'] as String).split('.').take(2).join('.'));
  });

  test('n’appelle que des routes et des méthodes qui existent', () {
    final faux = <String>[];
    var vus = 0;
    sources.forEach((fichier, texte) {
      for (final m in RegExp(r"'(/(?:auth|me|scan|shops|cashier|merchant)(?:/[^' ]*|\?[^']*)?)'").allMatches(texte)) {
        if (m[1] != '/auth/' && methodes(m[1]!).isEmpty) faux.add('$fichier : ${m[1]}');
      }
      for (final m in RegExp(r"(?:appeler|_envoyer)\('([A-Z]+)', '([^']+)'|(?:Lecture|lireAvecCopie)\('([^']+)'").allMatches(texte)) {
        vus++;
        final methode = m[1] ?? 'GET', chemin = m[2] ?? m[3]!;
        if (!methodes(chemin).contains(methode)) faux.add('$fichier : $methode $chemin');
      }
    });
    expect(faux, isEmpty);
    expect(vus, greaterThan(20), reason: 'la lecture du code ne trouve plus les appels');
  });

  test('n’utilise que des codes connus du serveur', () {
    const locaux = {'HORS_RESEAU', 'A_ENVOYER', 'PAS_AUTORISE', 'KADO_API'}; // états propres au téléphone
    final connus = {...api['erreurs'] as List, for (final l in listes.values) ...l as List, ...locaux};
    final inconnus = [
      for (final MapEntry(key: fichier, value: texte) in sources.entries)
        for (final m in RegExp(r"'([A-Z]+(?:_[A-Z]+)+)'").allMatches(texte))
          if (!connus.contains(m[1])) '$fichier : ${m[1]}',
    ];
    expect(inconnus, isEmpty);
  });

  test('propose chaque information que le client peut partager', () {
    const pasEncore = {'SMS', 'WHATSAPP'}; // le serveur les connaît, mais Kado n'en envoie pas : les proposer serait mentir
    expect([for (final p in listes['partage']) if (!pasEncore.contains(p) && !sources['lib/ecrans/profil.dart']!.contains("'$p'")) p], isEmpty);
  });

  test('connaît chaque fréquence, et chaque événement d’activité', () {
    final texte = sources.values.join();
    expect([for (final c in [...listes['frequence'], ...listes['evenement']]) if (!texte.contains("'$c'")) c], isEmpty);
  });

  test('porte les couleurs de la marque', () {
    final c = jsonDecode(lire('contrats/marque.json'))['couleurs'];
    expect({
      'vert': Couleurs.vert, 'vertActif': Couleurs.vertActif, 'orange': Couleurs.orange, 'rouge': Couleurs.rouge, 'nuit': Couleurs.nuit,
      'encre': Couleurs.encre, 'gris': Couleurs.gris, 'surOrange': Couleurs.surOrange, 'ambre': Couleurs.ambre, 'menthe': Couleurs.menthe,
      'sable': Couleurs.sable, 'rose': Couleurs.rose, 'fond': Couleurs.fond, 'trait': Couleurs.trait,
    }, {for (final e in (c as Map).entries) if (e.key != 'carte') e.key: Couleurs.lire(e.value)});
  });

  test('donne à chaque métier le même papier que le site', () => expect(papiers, jsonDecode(lire('contrats/marque.json'))['motifs']));

  final voisin = Directory('../backend/contrats');
  test('a la même copie que le serveur voisin', () {
    Map<String, String> contenu(Directory d) => {for (final f in d.listSync().whereType<File>()) nomDe(f): lire(f.path)};
    expect(contenu(Directory('contrats')), contenu(voisin), reason: 'Dans backend : python manage.py contrats');
  }, skip: voisin.existsSync() ? false : 'backend absent de cet ordinateur');
}
