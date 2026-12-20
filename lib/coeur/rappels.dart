/// Quels rappels montrer, et quand. Fonctions pures : même logique que reminders/rules.py côté serveur,
/// vérifiée avec les mêmes exemples (contrats/rappels.json et contrats/passages.json).
library;

import 'dart:math';

/// Un rappel prévu. [at] est un instant UTC.
typedef Rappel = ({DateTime at, String title, String body, String path, String merchantId});

// Le Cameroun est à UTC+1 toute l'année. Les rappels suivent cette heure, même si le téléphone est réglé autrement.
const _decalage = Duration(hours: 1);
DateTime auPays(DateTime instant) => instant.toUtc().add(_decalage);
DateTime _instant(DateTime auPays) => auPays.subtract(_decalage);

const _mois = ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'];
String dateEcrite(DateTime instant) => '${auPays(instant).day} ${_mois[auPays(instant).month - 1]}';
String _capitale(String t) => t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
String _quantite(int n, String unite) {
  final nombre = '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ' ');
  return unite == 'CUMULATIVE_AMOUNT' ? '$nombre FCFA' : '$nombre ${unite == 'STAMPS' ? 'tampon' : 'point'}${n > 1 ? 's' : ''}';
}

/// « chez Jus Baobab », mais jamais « chez Chez Mama Ngono ».
String chez(String nom) => 'chez ${nom.replaceFirst(RegExp('^chez ', caseSensitive: false), '')}';

typedef _Cadeau = ({String label, String shop, String merchantId, DateTime fin});

List<_Cadeau> _cadeaux(List cartes, DateTime at) => [
      for (final c in cartes)
        for (final r in c['rewards'])
          if (DateTime.parse(r['expiresAt']).isAfter(at)) (label: r['label'] as String, shop: c['merchant']['name'] as String, merchantId: c['merchant']['id'] as String, fin: DateTime.parse(r['expiresAt']))
    ]..sort((a, b) => a.fin.compareTo(b.fin));

DateTime _jour(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// Un cadeau à 7 jours ou à 1 jour de sa fin.
Rappel? _fin(List<_Cadeau> cadeaux, DateTime at) {
  int reste(_Cadeau c) => _jour(auPays(c.fin)).difference(_jour(auPays(at))).inDays;
  final proches = cadeaux.where((c) => const [7, 1].contains(reste(c))).toList();
  if (proches.isEmpty) return null;
  final c = proches.first;
  if (proches.length > 1) {
    return (at: at, title: '${proches.length} cadeaux expirent bientôt', body: 'Le premier, ${c.label} ${chez(c.shop)}, le ${dateEcrite(c.fin)}.', path: '/app/cadeaux', merchantId: c.merchantId);
  }
  return (at: at, title: 'Votre cadeau expire ${reste(c) == 1 ? 'demain' : 'dans ${reste(c)} jours'}', body: '${_capitale(c.label)} ${chez(c.shop)}.', path: '/app/cadeaux', merchantId: c.merchantId);
}

/// Un seul sujet, le plus utile : un cadeau, sinon un cadeau proche, sinon une boutique oubliée.
Rappel? _periodique(List cartes, List<_Cadeau> cadeaux, DateTime at) {
  if (cadeaux.isNotEmpty) {
    final c = cadeaux.first;
    return cadeaux.length > 1
        ? (at: at, title: '${cadeaux.length} cadeaux vous attendent', body: 'Le premier, ${c.label} ${chez(c.shop)}, expire le ${dateEcrite(c.fin)}.', path: '/app/cadeaux', merchantId: c.merchantId)
        : (at: at, title: 'Un cadeau vous attend', body: '${_capitale(c.label)} ${chez(c.shop)}, jusqu’au ${dateEcrite(c.fin)}.', path: '/app/cadeaux', merchantId: c.merchantId);
  }
  Rappel pour(Map carte, String title, String body) =>
      (at: at, title: title, body: body, path: '/app/cartes/${carte['merchant']['id']}', merchantId: carte['merchant']['id']);

  Map? proche;
  Map? programme;
  for (final c in cartes) {
    final p = _enRoute(c);
    if (p != null && (programme == null || _part(p) > _part(programme))) (proche, programme) = (c, p);
  }
  if (proche != null) return pour(proche, 'Votre cadeau approche', 'Encore ${_quantite(programme!['next'] - programme['value'], programme['unit'])} ${chez(proche['merchant']['name'])}.');

  Map? oubliee;
  for (final c in cartes) {
    if (c['lastVisit'] == null || c['programs'].isEmpty) continue;
    final vue = DateTime.parse(c['lastVisit']);
    if (vue.isAfter(at.subtract(const Duration(days: 30)))) continue;
    if (oubliee == null || vue.isAfter(DateTime.parse(oubliee['lastVisit']))) oubliee = c;
  }
  return oubliee == null ? null : pour(oubliee, '${oubliee['merchant']['name']} vous attend', oubliee['programs'][0]['text']);
}

double _part(Map p) => p['value'] / p['next'];

/// Le programme le plus avancé, à partir de la moitié du chemin.
Map? _enRoute(Map carte) {
  Map? meilleur;
  for (final p in carte['programs']) {
    if (p['next'] != null && p['next'] / 2 <= p['value'] && p['value'] < p['next'] && (meilleur == null || _part(p) > _part(meilleur))) meilleur = p;
  }
  return meilleur;
}

bool _jourPrevu(Map reglages, DateTime jour) =>
    reglages['frequency'] == 'DAILY' || jour.weekday == reglages['weekday'] && (reglages['frequency'] == 'WEEKLY' || jour.day <= 7);

/// Au plus un rappel par jour, après [debut] et jusqu'à [fin] compris.
List<Rappel> prevoir(List cartes, Map reglages, DateTime debut, DateTime fin) {
  if (reglages['enabled'] != true) return [];
  final ouvertes = cartes.where((c) => c['reminders'] == true && c['merchant']['status'] == 'ACTIVE').toList();
  final [h, m] = (reglages['time'] as String).split(':').take(2).map(int.parse).toList();
  final prevus = <Rappel>[];
  for (var jour = _jour(auPays(debut)); !jour.isAfter(auPays(fin)); jour = jour.add(const Duration(days: 1))) {
    final at = _instant(DateTime.utc(jour.year, jour.month, jour.day, h, m));
    if (!at.isAfter(debut) || at.isAfter(fin)) continue;
    final cadeaux = _cadeaux(ouvertes, at);
    final rappel = (reglages['gifts'] == true ? _fin(cadeaux, at) : null) ?? (_jourPrevu(reglages, jour) ? _periodique(ouvertes, cadeaux, at) : null);
    if (rappel != null) prevus.add(rappel);
  }
  return prevus;
}

// --- Passage à côté ---

/// Ce qu'on dit en passant près d'une boutique, ou rien s'il n'y a rien d'utile.
({String title, String body})? messagePassage(Map carte) {
  if (carte['reminders'] != true || carte['merchant']['status'] != 'ACTIVE') return null;
  final title = 'Vous êtes à côté de ${carte['merchant']['name']}';
  final cadeaux = [...carte['rewards'] as List]..sort((a, b) => DateTime.parse(a['expiresAt']).compareTo(DateTime.parse(b['expiresAt'])));
  if (cadeaux.isNotEmpty) return (title: title, body: '${_capitale(cadeaux.first['label'])} vous attend.');
  final p = _enRoute(carte);
  return p == null ? null : (title: title, body: 'Encore ${_quantite(p['next'] - p['value'], p['unit'])} pour votre cadeau.');
}

/// A-t-on le droit de prévenir maintenant ? [passes] : les alertes déjà montrées, par boutique et par instant.
bool passagePermis(String boutique, List passes, DateTime maintenant) {
  final heure = auPays(maintenant).hour;
  if (heure < 8 || heure >= 20) return false; // personne n'est dérangé la nuit
  Duration age(Map p) => maintenant.difference(DateTime.parse(p['at']));
  return !passes.any((p) => p['merchantId'] == boutique && age(p) < const Duration(days: 7)) && passes.where((p) => age(p) < const Duration(days: 1)).length < 2;
}

/// Distance à vol d'oiseau, en mètres. Calculée sur le téléphone : la position ne part jamais vers le serveur.
double distance(num la1, num lo1, num la2, num lo2) {
  const rad = pi / 180;
  final a = pow(sin((la2 - la1) * rad / 2), 2) + cos(la1 * rad) * cos(la2 * rad) * pow(sin((lo2 - lo1) * rad / 2), 2);
  return 2 * 6371000 * asin(sqrt(a));
}

String ecrireDistance(double m) =>
    m < 950 ? '${max(50, (m / 50).round() * 50)} m' : '${(m / 1000).toStringAsFixed(m < 9950 ? 1 : 0).replaceFirst('.', ',')} km';

/// L'alerte à montrer en entrant dans la zone d'une boutique, ou rien. [passes] : voir [passagePermis].
({String title, String body})? alertePassage(Map carte, List passes, DateTime maintenant) {
  if (!passagePermis(carte['merchant']['id'], passes, maintenant)) return null;
  final visite = carte['lastVisit'] == null ? null : auPays(DateTime.parse(carte['lastVisit']));
  if (visite != null && _jour(visite) == _jour(auPays(maintenant))) return null; // il vient d'y acheter
  // La carte a pu être lue il y a longtemps : un cadeau expiré depuis ne compte plus.
  return messagePassage({...carte, 'rewards': [for (final r in carte['rewards']) if (DateTime.parse(r['expiresAt']).isAfter(maintenant)) r]});
}
