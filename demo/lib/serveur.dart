/// Faux serveur de la version de démonstration : il répond dans le téléphone, sans aucun réseau.
/// Les écrans, la signature des tickets et les files hors ligne restent ceux de la vraie application.
library;

import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../coeur/coffre.dart';
import '../coeur/jetons.dart';
import '../coeur/rappels.dart';
import '../coeur/veille.dart' show nouvelIdentifiant;

const codeDemo = '123456';
const _cle = 'demo|etat';

/// Même clé pour tous les téléphones de démonstration : l'un peut lire le ticket signé de l'autre. Sans valeur ailleurs.
final _cleCommune = base64url(List.generate(32, (i) => (i * 37 + 11) % 256));

typedef Compte = ({String id, String telephone, String prenom, String role, String aide});
const comptes = <Compte>[
  (id: 'awa', telephone: '600000001', prenom: 'Awa', role: 'Cliente', aide: '4 cartes et 2 cadeaux'),
  (id: 'marie', telephone: '600000002', prenom: 'Marie', role: 'Caissière', aide: 'Marché Horizon'),
  (id: 'serge', telephone: '600000003', prenom: 'Serge', role: 'Gérant', aide: 'Marché Horizon et Salon Élégance'),
];

/// Un QR proposé à la place de l'appareil photo.
typedef Choix = ({String titre, String sous, String jeton});

class _Refus implements Exception {
  const _Refus(this.statut, this.code, this.message);
  final int statut;
  final String code, message;
}

const _introuvable = _Refus(404, 'NOT_FOUND', 'Introuvable.');
const _inconnu = _Refus(400, 'INVALID_TOKEN', 'Ce QR code n’est pas reconnu par Kado.');
const _utilise = _Refus(409, 'TICKET_USED', 'Ce ticket a déjà été utilisé.');
const _expire = _Refus(410, 'TICKET_EXPIRED', 'Ce ticket a expiré. Demandez au commerçant d’en générer un nouveau.');
const _indisponible = _Refus(409, 'REWARD_UNAVAILABLE', 'Cette récompense n’est plus disponible.');
const _interdit = _Refus(403, 'FORBIDDEN', 'Vous n’avez pas accès à cette action.');
const _perime = _Refus(409, 'CLIENT_CODE_STALE', 'Le code du client a expiré. Scannez-le à nouveau.');
const _tropGrand = _Refus(403, 'AMOUNT_TOO_HIGH', 'Ce montant dépasse votre limite. Demandez à un responsable.');
const _deconnecte = _Refus(401, 'UNAUTHENTICATED', 'Connectez-vous pour continuer.');

const _commerces = <Map<String, dynamic>>[
  {
    'id': 'horizon', 'name': 'Marché Horizon', 'sector': 'supermarché', 'color': '#016146', 'tel': '+237690000201', 'heures': 'Tous les jours, 7 h à 21 h', 'adresse': 'Rond-point Essos', 'lat': 3.871, 'lon': 11.541,
    'unit': 'STAMPS', 'seuil': 5, 'min': 5000, 'cadeau': '30 % de réduction', 'pourcent': 30, 'plafond': 15000, 'texte': 'Après 5 achats d’au moins 5 000 FCFA : 30 % de réduction.',
  },
  {
    'id': 'salon', 'name': 'Salon Élégance', 'sector': 'coiffure', 'color': '#7B2D5F', 'tel': '+237690000200', 'heures': 'Mardi à samedi, 9 h à 19 h', 'adresse': 'Bastos', 'lat': 3.891, 'lon': 11.512,
    'unit': 'STAMPS', 'seuil': 5, 'min': 2000, 'cadeau': 'une coiffure offerte', 'texte': 'Après 5 coiffures d’au moins 2 000 FCFA : une coiffure offerte.',
  },
  {
    'id': 'baobab', 'name': 'Jus Baobab', 'sector': 'boissons', 'color': '#B8480F', 'tel': '+237690000202', 'heures': 'Lundi à samedi, 8 h à 19 h', 'adresse': 'Mvog-Ada', 'lat': 3.862, 'lon': 11.527,
    'unit': 'POINTS', 'seuil': 100, 'par': 500, 'min': 0, 'cadeau': 'un jus de 1 litre offert', 'texte': '1 point par 500 FCFA dépensés. 100 points = un jus de 1 litre offert.',
  },
  {
    'id': 'ngono', 'name': 'Chez Mama Ngono', 'sector': 'restaurant', 'color': '#8A2B20', 'tel': '+237690000204', 'heures': 'Tous les jours, 11 h à 22 h', 'adresse': 'Marché Mokolo', 'lat': 3.874, 'lon': 11.499,
    'unit': 'CUMULATIVE_AMOUNT', 'seuil': 50000, 'min': 0, 'cadeau': 'un plat offert', 'texte': 'Pour 50 000 FCFA dépensés : un plat offert.',
  },
  {
    'id': 'lac', 'name': 'Pharmacie du Lac', 'sector': 'pharmacie', 'color': '#1F4E79', 'tel': '+237690000203', 'heures': 'Tous les jours, 24 h sur 24', 'adresse': 'Quartier du Lac', 'lat': 3.857, 'lon': 11.508,
    'unit': 'POINTS', 'seuil': 200, 'par': 1000, 'min': 0, 'cadeau': '5 % de réduction', 'pourcent': 5, 'plafond': 5000, 'texte': '1 point par 1 000 FCFA dépensés. 200 points = 5 % de réduction.',
  },
  // Ceux-ci ne sont dans aucune carte d'Awa : « Découvrir » montre tout l'annuaire, pas seulement ses boutiques.
  {
    'id': 'bassa', 'name': 'Mode Bassa', 'sector': 'boutique', 'color': '#5B4A9E', 'tel': '+237690000205', 'heures': 'Lundi à samedi, 9 h à 19 h', 'adresse': 'Nlongkak', 'lat': 3.884, 'lon': 11.521,
    'unit': 'STAMPS', 'seuil': 5, 'min': 10000, 'cadeau': '20 % de réduction', 'pourcent': 20, 'plafond': 10000, 'texte': 'Après 5 achats d’au moins 10 000 FCFA : 20 % de réduction.',
  },
  {
    'id': 'rondpoint', 'name': 'Boulangerie du Rond-Point', 'sector': 'autre', 'color': '#7A4B00', 'tel': '+237690000206', 'heures': 'Tous les jours, 6 h à 20 h', 'adresse': 'Mvan', 'lat': 3.829, 'lon': 11.518,
    'unit': 'STAMPS', 'seuil': 8, 'min': 1000, 'cadeau': 'une viennoiserie offerte', 'texte': 'Après 8 achats d’au moins 1 000 FCFA : une viennoiserie offerte.',
  },
  {
    'id': 'melen', 'name': 'Supérette Melen', 'sector': 'supermarché', 'color': '#0B5C7A', 'tel': '+237690000207', 'heures': 'Tous les jours, 7 h à 22 h', 'adresse': 'Melen', 'lat': 3.862, 'lon': 11.496,
    'unit': 'CUMULATIVE_AMOUNT', 'seuil': 100000, 'min': 0, 'cadeau': '5 000 FCFA offerts', 'texte': 'Pour 100 000 FCFA dépensés : 5 000 FCFA offerts.',
  },
  {
    'id': 'obili', 'name': 'Glacier Obili', 'sector': 'boissons', 'color': '#9C2C4D', 'tel': '+237690000208', 'heures': 'Tous les jours, 10 h à 22 h', 'adresse': 'Obili', 'lat': 3.852, 'lon': 11.494,
    'unit': 'POINTS', 'seuil': 50, 'par': 200, 'min': 0, 'cadeau': 'une glace offerte', 'texte': '1 point par 200 FCFA dépensés. 50 points = une glace offerte.',
  },
];

Map<String, dynamic> _commerce(String? id) => _commerces.firstWhere((c) => c['id'] == id, orElse: () => throw _introuvable);
Map<String, dynamic> _court(Map c) => {'id': c['id'], 'name': c['name'], 'sector': c['sector'], 'color': c['color']};
List _magasins(Map c) => [
      {'id': 'magasin-${c['id']}', 'name': c['adresse'], 'address': c['adresse'], 'latitude': c['lat'], 'longitude': c['lon'], 'phone': c['tel'], 'hours': c['heures']},
    ];
String _iso(DateTime d) => d.toUtc().toIso8601String();
int _secondes() => DateTime.now().millisecondsSinceEpoch ~/ 1000;
String _porter(Map m) => base64url(utf8.encode(jsonEncode(m)));

Map<String, dynamic> _partage(List<String> oui) =>
    {for (final s in const ['FIRST_NAME', 'LAST_NAME', 'PHONE', 'BIRTHDAY', 'SEX', 'NOTIFICATIONS', 'SMS', 'WHATSAPP']) s: oui.contains(s)};
Map<String, dynamic> _personne(String id, {String telephone = '', String prenom = '', String nom = '', String? naissance, String sexe = '', List emplois = const []}) =>
    {'id': id, 'phone': telephone, 'firstName': prenom, 'lastName': nom, 'birthDate': naissance, 'sex': sexe, 'jobs': emplois};
const _reglages = {'enabled': false, 'frequency': 'WEEKLY', 'weekday': 6, 'time': '10:00', 'gifts': true, 'nearby': false, 'activity': false};

/// L'état de départ. Les dates suivent le jour de la présentation.
Map<String, dynamic> _depart() {
  final la = DateTime.now();
  Map achat(String c, int montant, int gain, int jours, int heure, {bool horsLigne = false}) => {
        'id': nouvelIdentifiant(), 'u': 'awa', 'c': c, 'kind': 'GAIN', 'amount': montant, 'offline': horsLigne, 'gain': gain,
        'occurredAt': _iso(DateTime(la.year, la.month, la.day, heure, 20).subtract(Duration(days: jours))),
      };
  Map carte(int numero, int valeur, List<String> partage) => {'numero': numero, 'valeur': valeur, 'partage': _partage(partage)};
  Map cadeau(String id, String c, int jours) =>
      {'id': id, 'u': 'awa', 'c': c, 'label': _commerce(c)['cadeau'], 'expiresAt': _iso(la.add(Duration(days: jours))), 'status': 'AVAILABLE'};
  final etat = {
    'comptes': {
      'awa': _personne('awa', telephone: '+237600000001', prenom: 'Awa', nom: 'Ngo', naissance: '1995-03-14', sexe: 'F'),
      'marie': _personne('marie', telephone: '+237600000002', prenom: 'Marie', nom: 'Essomba', emplois: [
        {'c': 'horizon', 'role': 'CASHIER', 'code': '1042', 'max': 200000},
      ]),
      'serge': _personne('serge', telephone: '+237600000003', prenom: 'Serge', nom: 'Tabi', emplois: [
        {'c': 'horizon', 'role': 'OWNER', 'code': '1001', 'max': 1000000},
        {'c': 'salon', 'role': 'OWNER', 'code': '2001', 'max': 1000000},
      ]),
    },
    'cartes': {
      'awa': {
        'salon': carte(4521, 4, ['FIRST_NAME', 'NOTIFICATIONS']),
        'baobab': carte(3187, 75, ['FIRST_NAME', 'PHONE', 'BIRTHDAY', 'NOTIFICATIONS']),
        'horizon': carte(4796, 2, ['NOTIFICATIONS']),
        'ngono': carte(918, 30000, []),
      },
      'serge': {'baobab': carte(2210, 12, [])},
    },
    'cadeaux': {'cadeau-jus': cadeau('cadeau-jus', 'baobab', 8), 'cadeau-horizon': cadeau('cadeau-horizon', 'horizon', 21)},
    'achats': [
      achat('salon', 3500, 1, 2, 16), achat('horizon', 12500, 1, 4, 18, horsLigne: true), achat('baobab', 2500, 5, 6, 12), achat('ngono', 18000, 18000, 9, 13),
      achat('salon', 2500, 1, 16, 10), achat('horizon', 8000, 1, 19, 17), achat('salon', 3500, 1, 31, 11), achat('ngono', 12000, 12000, 35, 20),
      achat('salon', 4000, 1, 47, 15), achat('baobab', 35000, 70, 60, 14),
    ],
    'appareils': [],
    'rappels': {},
    'tickets': {}, // identifiant du ticket : qui l'a utilisé
    'dernier': null, // dernier ticket affiché par la caisse de ce téléphone
    'recus': {}, // cadeaux venus d'un autre téléphone
    'credits': {}, // achats saisis par la caisse, pour ne les compter qu'une fois
  };
  return jsonDecode(jsonEncode(etat));
}

class ServeurDemo extends http.BaseClient {
  ServeurDemo(this._coffre) {
    instance = this;
  }
  final Coffre _coffre;
  static late ServeurDemo instance;

  /// Vrai : le téléphone se comporte comme sans réseau.
  bool coupe = false;
  void Function(bool attendu)? surCode;
  String? _commerceActif;
  Map<String, dynamic>? _lu;
  Map<String, dynamic> get _etat => _lu!;

  Future<void> _ouvrir() async => _lu ??= Map<String, dynamic>.from(await _coffre.lire(_cle) ?? _depart());

  Future<void> remettreAZero() async {
    coupe = false;
    _lu = _depart();
    await _coffre.ecrire(_cle, _etat);
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    await Future<void>.delayed(const Duration(milliseconds: 220)); // le temps d'un vrai réseau
    if (coupe) throw http.ClientException('Réseau coupé pour la démonstration');
    await _ouvrir();
    final d = request as http.Request;
    Object? corps;
    var statut = 200;
    try {
      _commerceActif = d.headers['X-Kado-Merchant'] ?? _commerceActif;
      corps = _repondre(d.method, d.url.path.replaceFirst('/api/v1', ''), d.url.queryParameters, d.body.isEmpty ? const {} : jsonDecode(d.body), d.headers['Authorization']);
      if (d.method != 'GET' || d.url.path.contains('/cashier/')) await _coffre.ecrire(_cle, _etat);
    } on _Refus catch (e) {
      statut = e.statut;
      corps = {'error': {'code': e.code, 'message': e.message}};
    }
    if (corps == null) return http.StreamedResponse(const Stream.empty(), 204);
    return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(corps))), statut);
  }

  Object? _repondre(String methode, String chemin, Map<String, String> question, Map corps, String? acces) {
    final m = chemin.split('/').skip(1).toList();
    if (m[0] == 'auth') return _auth(m[1], corps);
    if (m[0] == 'shops') {
      return [for (final c in _commerces) {..._court(c), 'offers': [c['texte']], 'gifts': [c['cadeau']], 'stores': _magasins(c)}];
    }
    final u = acces?.replaceFirst('Bearer acces.', '') ?? '';
    final Map? moi = _etat['comptes'][u];
    if (moi == null) throw _deconnecte;
    switch ((methode, m)) {
      case ('GET', ['me']):
        return _profil(moi);
      case ('PATCH', ['me']):
        return _profil(moi..addAll(corps));
      case ('DELETE', ['me']):
        return _supprimer(u, moi);
      case ('GET', ['me', 'cards']):
        return _cartes(u);
      case ('POST', ['me', 'cards']):
        final nouvelle = !_aCarte(u, corps['merchantId']);
        _carte(u, corps['merchantId']);
        return {'merchantId': corps['merchantId'], 'newCard': nouvelle};
      case ('GET', ['me', 'devices']):
        return [
          for (final d in _etat['appareils'])
            if (d['u'] == u) {'id': d['id'], 'label': d['label'], 'createdAt': d['createdAt'], 'revokedAt': d['revokedAt']},
        ];
      case ('POST', ['me', 'devices']):
        return _appareil(u, corps, 'KP');
      case ('POST', ['me', 'devices', final id, 'revoke']):
        return _bloquer(id);
      case ('GET', ['me', 'history']):
        return _historique(u, question['merchant']);
      case ('GET', ['me', 'reminders']):
        return _rappels(u);
      case ('PATCH', ['me', 'reminders']):
        return _reglerRappels(u, corps);
      case ('POST', ['me', 'activity']):
        return {'accepted': (corps['events'] as List).length};
      case ('GET', ['me', 'export']):
        return {'compte': _profil(moi), 'cartes': _cartes(u), 'achats': _historique(u, null)['results']};
      case ('GET', ['me', 'shops', final c, 'sharing']):
        return _vue(moi, _carte(u, c));
      case ('PATCH', ['me', 'shops', final c, 'sharing']):
        final carte = _carte(u, c);
        (carte['partage'] as Map).addAll(corps);
        return _vue(moi, carte);
      case ('POST', ['me', 'rewards', final id, 'show']):
        return _montrer(u, id);
      case ('POST', ['me', 'rewards', final id, 'confirm']):
        return _remis(id);
      case ('POST', ['scan']):
        return _scanner(u, corps['token']);
      case ('POST', ['cashier', 'tickets']):
        return _ticket(_emploi(moi), corps['amount']);
      case ('GET', ['cashier', 'tickets', final id]):
        return _etatTicket(_emploi(moi), id);
      case ('DELETE', ['cashier', 'tickets', final id]):
        return _annuler(_emploi(moi), id);
      case ('GET', ['cashier', 'rewards', final id]):
        return {'rewardId': id, 'status': (_etat['cadeaux'][id] ?? _etat['recus'][id] ?? (throw _introuvable))['status']};
      case ('POST', ['cashier', 'credits']):
        return _crediter(_emploi(moi), corps);
      case ('POST', ['cashier', 'sync']):
        return {'results': [for (final v in corps['sales']) _vente(v)]};
      case ('POST', ['cashier', 'rewards']):
        return _reserver(_emploi(moi), corps['token']);
      case ('POST', ['cashier', 'rewards', final id, 'deliver']):
        return _remis(id);
      case ('DELETE', ['cashier', 'rewards', final id]):
        return _rendu(id);
      case ('POST', ['merchant', 'terminals']):
        if (_emploi(moi)['role'] == 'CASHIER') throw _interdit;
        return _appareil(u, corps, 'K${_commerces.indexOf(_commerce(_commerceActif))}');
    }
    throw _introuvable;
  }

  // --- Compte ---

  String _numero(Object? saisi) {
    final n = '$saisi'.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^(00)?237(?=6\d{8}$)'), '');
    if (!RegExp(r'^6\d{8}$').hasMatch(n)) throw const _Refus(400, 'INVALID_INPUT', 'Écrivez un numéro à 9 chiffres qui commence par 6.');
    return '+237$n';
  }

  Object? _auth(String action, Map corps) {
    Map<String, dynamic> jetons(String u) => {'access': 'acces.$u', 'refresh': 'suite.$u'};
    final Map connus = _etat['comptes'];
    switch (action) {
      case 'code':
        _numero(corps['phone']);
        surCode?.call(true);
        return {'ok': true};
      case 'login':
        final numero = _numero(corps['phone']);
        if (corps['code'] != codeDemo) throw const _Refus(400, 'CODE_INCORRECT', 'Ce code est incorrect ou expiré.');
        surCode?.call(false);
        final connu = connus.values.where((c) => c['phone'] == numero).firstOrNull;
        if (connu != null) return {...jetons(connu['id']), 'isNew': false};
        final id = 'c${nouvelIdentifiant().substring(0, 8)}';
        connus[id] = _personne(id, telephone: numero);
        return {...jetons(id), 'isNew': true};
      case 'refresh':
        final u = '${corps['refresh']}'.replaceFirst('suite.', '');
        if (!connus.containsKey(u)) throw _deconnecte;
        return jetons(u);
    }
    return null;
  }

  Map<String, dynamic> _profil(Map moi) => {
        ...moi, 'adminRole': null,
        'jobs': [
          for (final j in moi['jobs'])
            {'merchantId': j['c'], 'merchant': _commerce(j['c'])['name'], 'color': _commerce(j['c'])['color'], 'status': 'ACTIVE', 'store': null, 'role': j['role'], 'code': j['code'], 'maxAmount': j['max']},
        ],
      };

  Object? _supprimer(String u, Map moi) {
    if ((moi['jobs'] as List).isNotEmpty) throw _interdit;
    (_etat['comptes'] as Map).remove(u);
    (_etat['cartes'] as Map).remove(u);
    (_etat['cadeaux'] as Map).removeWhere((_, c) => c['u'] == u);
    (_etat['achats'] as List).removeWhere((a) => a['u'] == u);
    return null;
  }

  Map<String, dynamic> _appareil(String u, Map corps, String debut) {
    // Le début de l'identifiant dit de quel commerce vient une caisse : un autre téléphone peut alors lire ses tickets.
    final id = '$debut${base64url(auHasard(9)).substring(debut.length)}';
    (_etat['appareils'] as List).add({'id': id, 'u': debut == 'KP' ? u : null, 'label': corps['label'], 'createdAt': _iso(DateTime.now()), 'revokedAt': null});
    return {'deviceId': id, 'encryptionKey': _cleCommune};
  }

  Map? _appareilConnu(String id) => (_etat['appareils'] as List).where((d) => d['id'] == id).firstOrNull;

  Object? _bloquer(String id) {
    (_appareilConnu(id) ?? (throw _introuvable))['revokedAt'] = _iso(DateTime.now());
    return null;
  }

  // --- Cartes ---

  bool _aCarte(String u, String c) => (_etat['cartes'][u] as Map?)?.containsKey(c) ?? false;

  Map _carte(String u, String c) {
    _commerce(c);
    final Map siennes = (_etat['cartes'] as Map).putIfAbsent(u, () => <String, dynamic>{});
    return siennes.putIfAbsent(c, () => <String, dynamic>{'numero': 1000 + Random().nextInt(9000), 'valeur': 0, 'partage': _partage(const [])});
  }

  List<Map> _achats(String u, [String? c]) => [
        for (final Map a in _etat['achats'])
          if (a['u'] == u && (c == null || a['c'] == c)) a,
      ]..sort((a, b) => (b['occurredAt'] as String).compareTo(a['occurredAt']));

  List<Map> _cadeaux(String u, String c) {
    final la = _secondes();
    final siens = <Map>[];
    for (final Map g in (_etat['cadeaux'] as Map).values) {
      if (g['u'] != u || g['c'] != c || g['status'] == 'USED') continue;
      final int? montre = g['montre'];
      if (montre != null && la - montre > 600) {
        g['status'] = 'AVAILABLE';
        g['montre'] = null;
      } else if (montre != null && la - montre >= 20) {
        g['status'] = 'RESERVED'; // pas de vraie caisse en face : 20 secondes après l'affichage, on fait comme si elle avait scanné
      }
      siens.add(g);
    }
    return siens;
  }

  List<Map<String, dynamic>> _cartes(String u) {
    final Map siennes = _etat['cartes'][u] ?? const {};
    return [
      for (final MapEntry(key: id, value: carte) in siennes.entries)
        {
          'merchant': {..._court(_commerce(id)), 'status': 'ACTIVE'},
          'clientNumber': carte['numero'],
          'programs': [
            {'name': 'Fidélité', 'unit': _commerce(id)['unit'], 'text': _commerce(id)['texte'], 'value': carte['valeur'], 'next': _commerce(id)['seuil'], 'nextReward': _commerce(id)['cadeau']},
          ],
          'rewards': [for (final g in _cadeaux(u, id)) {'id': g['id'], 'label': g['label'], 'expiresAt': g['expiresAt'], 'status': g['status']}],
          'stores': _magasins(_commerce(id)),
          'reminders': carte['partage']['NOTIFICATIONS'],
          'lastVisit': _achats(u, id).firstOrNull?['occurredAt'],
        },
    ];
  }

  Map<String, dynamic> _historique(String u, String? c) {
    final liste = [
      for (final a in _achats(u, c))
        {
          'id': a['id'], 'kind': a['kind'], 'amount': a['amount'], 'occurredAt': a['occurredAt'], 'offline': a['offline'], 'receipt': '', 'reason': '', 'reversed': false,
          'gains': [if (a['gain'] != 0) {'value': a['gain'], 'unit': _commerce(a['c'])['unit']}],
          'merchant': _commerce(a['c'])['name'], 'merchantId': a['c'], 'clientNumber': _carte(u, a['c'])['numero'], 'cashier': '1042',
        },
    ];
    return {'count': liste.length, 'next': null, 'previous': null, 'results': liste};
  }

  String _nom(Map moi, Map carte) {
    final p = carte['partage'];
    final nom = [if (p['FIRST_NAME'] == true) moi['firstName'], if (p['LAST_NAME'] == true) moi['lastName']].where((n) => (n ?? '') != '').join(' ');
    return nom.isEmpty ? 'Client n° ${carte['numero']}' : nom;
  }

  Map<String, dynamic> _vue(Map moi, Map carte) {
    final Map p = carte['partage'];
    final String? ne = moi['birthDate'];
    return {
      'scopes': p,
      'seenByShop': {
        'label': _nom(moi, carte),
        'phone': p['PHONE'] == true ? moi['phone'] : null,
        'birthday': p['BIRTHDAY'] == true && ne != null ? '${ne.substring(8, 10)}/${ne.substring(5, 7)}' : null,
        'sex': p['SEX'] == true ? moi['sex'] : null,
      },
    };
  }

  // --- Rappels ---

  Map<String, dynamic> _rappels(String u) {
    final Map r = (_etat['rappels'] as Map).putIfAbsent(u, () => <String, dynamic>{..._reglages});
    final la = DateTime.now().toUtc();
    final n = prevoir(_cartes(u), r, la, la.add(const Duration(days: 60))).firstOrNull;
    return {...r, 'pushKey': null, 'next': n == null ? null : {'at': _iso(n.at), 'title': n.title, 'body': n.body, 'path': n.path, 'merchantId': n.merchantId}};
  }

  Map<String, dynamic> _reglerRappels(String u, Map choix) {
    final String? h = choix['time'];
    if (h != null && (h.compareTo('08:00') < 0 || h.compareTo('20:00') > 0)) throw const _Refus(400, 'INVALID_INPUT', 'Choisissez une heure entre 8 h et 20 h.');
    _rappels(u);
    for (final MapEntry(:key, :value) in choix.entries) {
      if (key != 'allShops') {
        _etat['rappels'][u][key] = value;
      } else {
        for (final c in (_etat['cartes'][u] as Map? ?? const {}).values) {
          c['partage']['NOTIFICATIONS'] = true;
        }
      }
    }
    return _rappels(u);
  }

  // --- Points ---

  /// La règle du commerce, comme le moteur du vrai serveur : tampons, points ou montant cumulé.
  Map<String, dynamic> _ajouter(String u, Map c, int montant, {bool horsLigne = false, int? quand}) {
    final carte = _carte(u, c['id']);
    final int gagne = montant < c['min'] ? 0 : switch (c['unit']) { 'STAMPS' => 1, 'POINTS' => montant ~/ (c['par'] as int), _ => montant };
    final int seuil = c['seuil'], total = carte['valeur'] + gagne;
    final garde = c['unit'] == 'CUMULATIVE_AMOUNT'; // le surplus reste compté
    final debloques = [
      for (var i = 0; i < (garde ? total ~/ seuil : total >= seuil ? 1 : 0); i++)
        <String, dynamic>{
          'id': 'g${nouvelIdentifiant().substring(0, 8)}', 'u': u, 'c': c['id'], 'label': c['cadeau'],
          'expiresAt': _iso(DateTime.now().add(const Duration(days: 30))), 'status': 'AVAILABLE',
        },
    ];
    for (final g in debloques) {
      _etat['cadeaux'][g['id']] = g;
    }
    carte['valeur'] = debloques.isEmpty ? total : garde ? total % seuil : 0;
    final date = _iso(quand == null ? DateTime.now() : DateTime.fromMillisecondsSinceEpoch(quand * 1000));
    final id = nouvelIdentifiant();
    (_etat['achats'] as List).add({'id': id, 'u': u, 'c': c['id'], 'kind': 'GAIN', 'amount': montant, 'occurredAt': date, 'offline': horsLigne, 'gain': gagne});
    return {
      'transactionId': id, 'replayed': false, 'amount': montant, 'occurredAt': date,
      'merchant': _court(c),
      'programs': [{'name': 'Fidélité', 'unit': c['unit'], 'gained': gagne, 'after': carte['valeur'], 'completed': gagne > 0 && carte['valeur'] == 0 ? seuil : null, 'text': c['texte'], 'next': seuil, 'nextReward': c['cadeau']}],
      'unlocked': [for (final g in debloques) {'id': g['id'], 'label': g['label'], 'expiresAt': g['expiresAt']}],
    };
  }

  Map _lire(String jeton) {
    try {
      return jsonDecode(utf8.decode(octets(jeton.split('.')[1])));
    } catch (_) {
      throw _inconnu;
    }
  }

  ({String appareil, Map contenu}) _descelle(String jeton) {
    try {
      return descellerDemo(jeton, _cleCommune);
    } catch (_) {
      throw _inconnu;
    }
  }

  String _commerceDe(String caisse) {
    final i = int.tryParse(caisse[1]);
    if (i == null || i >= _commerces.length) throw _inconnu;
    return _commerces[i]['id'];
  }

  void _pasSoiMeme(String u, String c) {
    if ((_etat['comptes'][u]['jobs'] as List).any((j) => j['c'] == c)) throw const _Refus(403, 'SELF_CREDIT_BLOCKED', 'Un employé ne peut pas gagner de points dans son propre commerce.');
  }

  Object _scanner(String u, String jeton) {
    final String id, commerce;
    final int montant, date;
    final horsLigne = jeton.startsWith('O2.');
    if (horsLigne) {
      final (:appareil, :contenu) = _descelle(jeton);
      id = '$appareil.${contenu['n']}';
      commerce = _commerceDe(appareil);
      montant = contenu['a'];
      date = contenu['t'];
    } else {
      final t = _lire(jeton);
      id = t['i'];
      commerce = t['c'];
      montant = t['a'];
      date = t['t'];
    }
    final pris = _etat['tickets'][id];
    if (pris is Map && pris['u'] == u) return {...pris['gain'], 'replayed': true, 'newCard': false};
    if (pris == 'annule') throw _expire;
    if (pris != null) throw _utilise;
    if (horsLigne && _secondes() - date > 3 * 86400) throw const _Refus(410, 'OFFLINE_TOO_OLD', 'Ce ticket date de plus de 3 jours : il ne peut plus être ajouté.');
    if (!horsLigne && _secondes() - date > 600) throw _expire;
    _pasSoiMeme(u, commerce);
    final nouvelle = !_aCarte(u, commerce);
    final gain = _ajouter(u, _commerce(commerce), montant, horsLigne: horsLigne, quand: horsLigne ? date : null)..['newCard'] = nouvelle;
    _etat['tickets'][id] = {'u': u, 'gain': gain};
    return gain;
  }

  // --- Caisse ---

  Map _emploi(Map moi) => (moi['jobs'] as List).firstWhere((j) => j['c'] == _commerceActif, orElse: () => throw _interdit);

  String _creerTicket(String c, int montant) => 'T2.${_porter({'i': base64url(auHasard(6)), 'c': c, 'a': montant, 't': _secondes()})}';

  Object _ticket(Map emploi, int montant) {
    if (montant > emploi['max']) throw _tropGrand;
    final jeton = _creerTicket(emploi['c'], montant);
    _etat['dernier'] = jeton;
    return {'ticketId': _lire(jeton)['i'], 'token': jeton, 'qrUrl': 'https://kado.demo/q#$jeton', 'amount': montant, 'expiresAt': _iso(DateTime.now().add(const Duration(minutes: 10)))};
  }

  Map _dernierTicket(Map emploi, String id) {
    final String? dernier = _etat['dernier'];
    final t = dernier == null ? null : _lire(dernier);
    if (t == null || t['i'] != id || t['c'] != emploi['c']) throw _introuvable;
    return t;
  }

  /// Sans deuxième téléphone, personne ne scanne : 20 secondes après l'affichage, c'est Awa qui le fait, et ses points sont vraiment ajoutés.
  Object _etatTicket(Map emploi, String id) {
    final t = _dernierTicket(emploi, id);
    if (_etat['tickets'][id] == null && _secondes() - (t['t'] as int) >= 20) _scanner('awa', _etat['dernier']);
    final pris = _etat['tickets'][id];
    if (pris is! Map) return {'ticketId': id, 'used': false, 'client': null, 'programs': []};
    return {'ticketId': id, 'used': true, 'client': _nom(_etat['comptes'][pris['u']], _carte(pris['u'], emploi['c'])), 'programs': pris['gain']['programs']};
  }

  Object? _annuler(Map emploi, String id) {
    _dernierTicket(emploi, id);
    if (_etat['tickets'][id] is Map) throw _utilise;
    _etat['tickets'][id] = 'annule';
    return null;
  }

  /// Le client de ce code : un compte de ce téléphone, ou un inconnu venu d'un autre téléphone.
  /// [instant] : le moment du scan. Pour une vente gardée pendant une coupure, c'est celui de la vente.
  String _clientDe(String jeton, int instant) {
    final Map connus = _etat['comptes'];
    if (jeton.startsWith('C2.demo.')) {
      final u = jeton.substring(8);
      return connus.containsKey(u) ? u : throw _inconnu;
    }
    final (:appareil, :contenu) = _descelle(jeton);
    if ((instant - (contenu['t'] as int)).abs() > 120) throw _perime;
    final connu = _appareilConnu(appareil);
    if (connu?['revokedAt'] != null) throw const _Refus(403, 'DEVICE_REVOKED', 'Cet appareil n’est plus autorisé.');
    final String u = connu?['u'] ?? 'x$appareil';
    connus.putIfAbsent(u, () => _personne(u));
    return u;
  }

  Map<String, dynamic> _crediterClient(String c, int montant, String jeton, int instant) {
    final u = _clientDe(jeton, instant);
    _pasSoiMeme(u, c);
    final gain = _ajouter(u, _commerce(c), montant, horsLigne: _secondes() - instant > 20, quand: instant);
    return {'status': 'CREDITED', 'replayed': false, 'programs': gain['programs'], 'client': _nom(_etat['comptes'][u], _carte(u, c))};
  }

  Object _crediter(Map emploi, Map corps) {
    if (corps['amount'] > emploi['max']) throw _tropGrand;
    return _etat['credits'][corps['id']] ??= _crediterClient(emploi['c'], corps['amount'], corps['client'], _secondes());
  }

  Map<String, dynamic> _vente(Map v) {
    try {
      final (:appareil, :contenu) = _descelle(v['sale']);
      final id = '$appareil.${contenu['n']}';
      if (v['client'] == null) return {'status': 'PENDING'}; // le client ajoutera le ticket lui-même
      final Map? deja = _etat['credits'][id];
      if (deja != null) return {...deja, 'replayed': true};
      final r = _crediterClient(_commerceDe(appareil), contenu['a'], v['client'], contenu['t']);
      _etat['credits'][id] = r;
      _etat['tickets'][id] = 'caisse';
      return r;
    } on _Refus catch (e) {
      return {'status': 'REJECTED', 'code': e.code, 'message': e.message};
    }
  }

  // --- Cadeaux ---

  String _codeCadeau(Map g) => 'R2.${_porter({'i': g['id'], 'c': g['c'], 'l': g['label'], 't': _secondes()})}';

  Object _montrer(String u, String id) {
    final Map? g = _etat['cadeaux'][id];
    if (g == null || g['u'] != u || g['status'] == 'USED') throw _indisponible;
    g['montre'] = _secondes();
    return {'token': _codeCadeau(g), 'label': g['label'], 'expiresAt': _iso(DateTime.now().add(const Duration(minutes: 10)))};
  }

  Object _reserver(Map emploi, String jeton) {
    final r = _lire(jeton);
    if (r['c'] != emploi['c']) throw _introuvable;
    final Map g = _etat['cadeaux'][r['i']] ?? (_etat['recus'] as Map).putIfAbsent(r['i'], () => <String, dynamic>{'id': r['i'], 'c': r['c'], 'label': r['l'], 'status': 'AVAILABLE'});
    if (g['status'] == 'USED' || _secondes() - (r['t'] as int) > 600) throw _indisponible;
    g['status'] = 'RESERVED';
    g['montre'] = _secondes() - 20;
    final c = _commerce(g['c']);
    return {
      'rewardId': g['id'], 'status': 'RESERVED',
      'reward': {'type': c['pourcent'] == null ? 'FREE_ITEM' : 'PERCENT_DISCOUNT', 'value': c['pourcent'], 'label': g['label'], 'validDays': 30, 'maxDiscountAmount': c['plafond']},
    };
  }

  Object _remis(String id) {
    final Map? g = _etat['cadeaux'][id] ?? _etat['recus'][id];
    if (g == null || g['status'] != 'RESERVED') throw _indisponible;
    g['status'] = 'USED';
    return {'ok': true};
  }

  /// « Pas maintenant » : le client retrouve son cadeau tout de suite.
  Object _rendu(String id) {
    final Map? g = _etat['cadeaux'][id] ?? _etat['recus'][id];
    if (g == null || g['status'] != 'RESERVED') throw _indisponible;
    g['status'] = 'AVAILABLE';
    return {'ok': true};
  }

  // --- À la place de l'appareil photo ---

  /// Ce que l'on peut « scanner » sans deuxième téléphone.
  Future<List<Choix>> choix(String types, String? commerce) async {
    await _ouvrir();
    final Map connus = _etat['comptes'];
    if (types == 'C') {
      return [
        (titre: 'Le code d’Awa', sous: 'Cliente de la démonstration', jeton: 'C2.demo.awa'),
        for (final MapEntry(:key, :value) in connus.entries)
          if (value['phone'] != '' && comptes.every((c) => c.id != key)) (titre: 'Le code du ${(value['phone'] as String).substring(4)}', sous: 'Compte créé sur ce téléphone', jeton: 'C2.demo.$key'),
      ];
    }
    if (types == 'R') {
      return [
        for (final Map g in (_etat['cadeaux'] as Map).values)
          if (g['c'] == commerce && g['status'] != 'USED') (titre: g['label'], sous: 'Cadeau de ${connus[g['u']]?['firstName'] ?? 'un client'}', jeton: _codeCadeau(g)),
      ];
    }
    final String? dernier = _etat['dernier'];
    final t = dernier == null ? null : _lire(dernier);
    Choix achat(String c, int montant, String ecrit) => (titre: _commerce(c)['name'], sous: 'Un achat de $ecrit', jeton: _creerTicket(c, montant));
    return [
      if (t != null && _etat['tickets'][t['i']] == null && _secondes() - (t['t'] as int) < 600)
        (titre: 'Le dernier ticket de la caisse', sous: '${_commerce(t['c'])['name']}, affiché sur ce téléphone', jeton: dernier!),
      achat('salon', 3500, '3 500 FCFA'),
      achat('horizon', 12500, '12 500 FCFA'),
      achat('baobab', 5000, '5 000 FCFA'),
      achat('ngono', 25000, '25 000 FCFA'),
      achat('rondpoint', 1500, '1 500 FCFA'),
      (titre: 'Un ticket déjà pris par quelqu’un d’autre', sous: 'Pour montrer le refus', jeton: _dejaPris()),
    ];
  }

  String _dejaPris() {
    final jeton = _creerTicket('horizon', 5000);
    _etat['tickets'][_lire(jeton)['i']] = 'autre';
    return jeton;
  }
}
