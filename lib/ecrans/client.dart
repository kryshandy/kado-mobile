import 'dart:async';

import 'package:flutter/material.dart';

import '../coeur/api.dart';
import '../coeur/rappels.dart' show chez, distance, ecrireDistance;
import '../coeur/systeme.dart' show Point;
import '../interface/communs.dart';
import '../interface/marque.dart';
import '../interface/scanner.dart';
import 'profil.dart';
import 'rappels.dart';

class Client extends StatefulWidget {
  const Client({super.key, this.versCaisse});
  final VoidCallback? versCaisse;
  @override
  State<Client> createState() => _ClientState();
}

class _ClientState extends State<Client> {
  int _onglet = 0;

  @override
  Widget build(BuildContext context) {
    const titres = ['Mes cartes', 'Découvrir', 'Scanner un ticket', 'Mes cadeaux', 'Mon profil'];
    final couche = MediaQuery.sizeOf(context).height < 500; // téléphone couché : les onglets laissent la hauteur au contenu
    return Scaffold(
      appBar: AppBar(
        title: _onglet == 0 ? const FittedBox(fit: BoxFit.scaleDown, child: Logo(taille: 30)) : Titre(titres[_onglet]),
        actions: [
          if (widget.versCaisse != null) IconButton(onPressed: widget.versCaisse, tooltip: 'Ouvrir la caisse', icon: const Icon(Icons.point_of_sale_outlined)),
          if (_onglet == 0) Padding(padding: const EdgeInsets.only(right: 8), child: TextButton.icon(onPressed: () => ouvrirPage(context, const MonCode()), icon: const Icon(Icons.qr_code_2), label: const Text('Mon code'))),
        ],
      ),
      body: switch (_onglet) { 0 => const _Cartes(), 1 => const _Decouvrir(), 2 => const _Scan(), 3 => const _Cadeaux(), _ => const Profil() },
      bottomNavigationBar: MediaQuery.withClampedTextScaling(maxScaleFactor: 1, child: NavigationBar(
        labelTextStyle: MediaQuery.sizeOf(context).width < 320 ? const WidgetStatePropertyAll(TextStyle(fontFamily: 'Poppins', fontSize: 10, color: Couleurs.gris)) : null, // téléphone plié
        height: couche ? 52 : null, labelBehavior: couche ? NavigationDestinationLabelBehavior.alwaysHide : null,
        selectedIndex: _onglet,
        onDestinationSelected: (i) => setState(() => _onglet = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.wallet_outlined), label: 'Cartes'),
          NavigationDestination(icon: Icon(Icons.storefront_outlined), label: 'Découvrir'),
          NavigationDestination(icon: CircleAvatar(backgroundColor: Couleurs.orange, foregroundColor: Couleurs.surOrange, radius: 20, child: Icon(Icons.qr_code_scanner)), label: 'Scanner'),
          NavigationDestination(icon: Icon(Icons.card_giftcard), label: 'Cadeaux'),
          NavigationDestination(icon: Icon(Icons.person_outline), label: 'Profil'),
        ],
      )),
    );
  }
}

/// Page ouverte par une notification : une carte, sinon les cadeaux.
Widget pageDeRappel(String chemin) => chemin.startsWith('/app/cartes/') ? _Detail({'id': chemin.split('/').last}) : const _PageCadeaux();

Future<void> demanderPartageInitial(BuildContext context, {required String merchantId, required String nomCommerce}) async {
  final session = context.getInheritedWidgetOfExactType<Kado>()!.notifier!;
  if (await session.consentementDejaDemande(merchantId)) return;
  await session.noterConsentementDemande(merchantId);
  if (!context.mounted) return;
  final choix = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      content: Text('Partager votre prénom et votre sexe avec $nomCommerce ?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Non merci')),
        TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Partager')),
      ],
    ),
  );
  if (choix == true) {
    try {
      await session.api.appeler('PATCH', '/me/shops/${merchantId}/sharing', const {'FIRST_NAME': true, 'SEX': true});
    } on ErreurKado catch (e) {
      if (context.mounted) annoncer(context, e.message);
    }
  }
}

List<Map> cadeauxDe(List cartes) =>
    [for (final c in cartes) for (final r in c['rewards']) <String, dynamic>{...r, 'commerce': c['merchant']}]..sort((a, b) => a['expiresAt'].compareTo(b['expiresAt']));

class _Vide extends StatelessWidget {
  const _Vide(this.titre, this.texte);
  final String titre, texte;
  @override
  Widget build(BuildContext context) => Panneau(enfants: [Text(titre, style: Theme.of(context).textTheme.titleMedium), Text(texte, style: const TextStyle(color: Couleurs.gris))]);
}

class _Cartes extends StatefulWidget {
  const _Cartes();
  @override
  State<_Cartes> createState() => _CartesState();
}

class _CartesState extends State<_Cartes> {
  final _vus = <String>{};

  Future<void> _verifierNouvelles(List cartes) async {
    if (!mounted) return;
    final session = context.getInheritedWidgetOfExactType<Kado>()!.notifier!;
    final ids = <String>[for (final c in cartes) (c['merchant'] as Map)['id'].toString()];
    final aTraiter = ids.where((id) => !_vus.contains(id)).toList();
    if (aTraiter.isEmpty) {
      // Même sans nouvelle carte, on marque l'initialisation pour qu'une première
      // carte arrivant plus tard (ex. scan caissier) ne soit pas prise pour une migration.
      if (!await session.cartesConnuesInitialisees()) {
        await session.noterCartesConnuesInitialisees();
        await session.noterCartesConnues(ids);
      }
      return;
    }
    _vus.addAll(aTraiter);
    final initialisees = await session.cartesConnuesInitialisees();
    final connues = (await session.cartesConnues()).toSet();
    await session.noterCartesConnuesInitialisees();
    await session.noterCartesConnues({...connues, ...ids}.toList());
    if (!initialisees) {
      // Migration : cartes déjà présentes avant cette version, ne pas redemander.
      for (final id in ids) {
        if (!await session.consentementDejaDemande(id)) await session.noterConsentementDemande(id);
      }
      return;
    }
    final nouvelles = ids.where((id) => !connues.contains(id)).toList();
    for (final c in cartes) {
      final commerce = Map<String, dynamic>.from(c['merchant'] as Map);
      final id = commerce['id'].toString();
      if (!nouvelles.contains(id)) continue;
      if (await session.consentementDejaDemande(id)) continue;
      if (!mounted) return;
      await demanderPartageInitial(context, merchantId: id, nomCommerce: commerce['name']?.toString() ?? '');
      if (!mounted) return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = Kado.de(context);
    return Lecture('/me/cards', montrer: (context, cartes, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _verifierNouvelles(List.from(cartes)); });
      final cadeaux = cadeauxDe(cartes);
      final prenom = session.moi?['firstName'] ?? '';
      return [
        Text(prenom == '' ? 'Bonjour' : 'Bonjour $prenom', style: Theme.of(context).textTheme.headlineMedium),
        FutureBuilder(
          future: session.horsLigne.tickets(session.compte),
          builder: (_, t) => (t.data ?? const []).isEmpty ? const SizedBox.shrink() : Avis(Icons.sync, '${t.data!.length > 1 ? '${t.data!.length} tickets gardés' : 'Un ticket gardé'} : ajout automatique au retour du réseau.'),
        ),
        if (cadeaux.isNotEmpty)
          Avis(Icons.card_giftcard, cadeaux.length > 1 ? '${cadeaux.length} cadeaux vous attendent' : '${cadeaux[0]['label']} ${chez(cadeaux[0]['commerce']['name'])}',
              toucher: () => ouvrirPage(context, const _PageCadeaux())),
        if (cartes.isNotEmpty && session.veille.proposer)
          Avis(Icons.notifications_none, 'Être prévenu avant qu’un cadeau expire', toucher: () => ouvrirPage(context, const Rappels())),
        for (final c in cartes)
          Carte(commerce: c['merchant'], programme: (c['programs'] as List).firstOrNull, toucher: () => ouvrirPage(context, _Detail(c['merchant']))),
        if (cartes.isEmpty) const _Vide('Votre première carte arrive au premier scan', 'Après un achat, scannez le code affiché par le commerçant. Vous pouvez aussi choisir une boutique dans « Découvrir ».'),
      ];

    });
  }
}

class _Detail extends StatelessWidget {
  const _Detail(this.commerce);
  final Map commerce;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Titre(commerce['name'] ?? 'Ma carte')),
        body: Lecture('/me/cards', montrer: (context, cartes, _) {
          final carte = (cartes as List).where((c) => c['merchant']['id'] == commerce['id']).firstOrNull;
          if (carte == null) return const [_Vide('Carte introuvable', 'Elle n’est plus dans votre compte.')];
          return [
            for (final p in carte['programs'].isEmpty ? [null] : carte['programs']) Carte(commerce: carte['merchant'], programme: p),
            for (final r in carte['rewards'])
              Avis(Icons.card_giftcard, '${r['label']}, jusqu’au ${jour(r['expiresAt'])}', toucher: () => ouvrirPage(context, Cadeau(r['id']))),
            Panneau(toucher: () => ouvrirPage(context, Partage(carte['merchant'])), enfants: [
              Rangee(debut: const Icon(Icons.lock_outline), titre: 'Ce que cette boutique sait de vous', sous: 'Vous êtes le client n° ${carte['clientNumber']}. Choisir ce que vous partagez.', fin: const Icon(Icons.chevron_right)),
            ]),
            Panneau(toucher: () => ouvrirPage(context, _Achats(carte['merchant'])), enfants: const [Rangee(debut: Icon(Icons.receipt_long_outlined), titre: 'Mes achats ici', fin: Icon(Icons.chevron_right))]),
          ];
        }),
      );
}

class _Achats extends StatelessWidget {
  const _Achats(this.commerce);
  final Map commerce;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Titre('Achats, ${commerce['name']}')),
        body: Lecture('/me/history?limit=200&merchant=${commerce['id']}', montrer: (context, page, _) {
          final List achats = page['results'];
          if (achats.isEmpty) return const [_Vide('Aucun achat pour le moment', 'Ils apparaissent ici après chaque scan.')];
          return [
            Panneau(enfants: [
              for (final a in achats)
                Rangee(
                  titre: a['kind'] == 'REVERSAL' ? 'Achat annulé, ${fcfa(a['amount'])}' : fcfa(a['amount']),
                  sous: [quand(a['occurredAt']), if (a['offline'] == true) 'sans réseau', if ((a['reason'] ?? '') != '') a['reason']].join(', '),
                  fin: Text((a['gains'] as List).map((g) => '${g['value'] > 0 ? '+' : ''}${unites(g['value'], g['unit'])}').join('\n'), style: const TextStyle(fontWeight: FontWeight.w600, color: Couleurs.vert)),
                ),
            ]),
          ];
        }),
      );
}

class _Scan extends StatefulWidget {
  const _Scan();
  @override
  State<_Scan> createState() => _ScanState();
}

class _ScanState extends State<_Scan> {
  Widget? _bilan;
  bool _attente = false;

  Future<void> _lu(String jeton) async {
    final session = context.getInheritedWidgetOfExactType<Kado>()!.notifier!;
    setState(() { _bilan = const Center(child: CircularProgressIndicator()); _attente = true; });
    Map<String, dynamic>? gain;
    Widget bilan;
    try {
      gain = Map<String, dynamic>.from(await session.horsLigne.reclamer(session.compte, jeton));
      bilan = Gain(gain);
    } on ErreurKado catch (e) {
      bilan = e.aRetenter
          ? const _Vide('Ticket bien gardé', 'Kado est injoignable pour le moment. Votre ticket sera ajouté tout seul au retour du réseau. S’il a été affiché par une caisse sans réseau, vous avez 3 jours. Sinon, 10 minutes.')
          : _Vide('Ticket non ajouté', e.message);
    }
    if (!mounted) return;
    setState(() { _bilan = bilan; _attente = false; });
    if (gain != null && gain['newCard'] == true) {
      final commerce = Map<String, dynamic>.from(gain['merchant'] as Map);
      await demanderPartageInitial(context, merchantId: commerce['id'].toString(), nomCommerce: commerce['name']?.toString() ?? '');
    }
  }

  @override
  Widget build(BuildContext context) => ListView(padding: marges(context), children: [
        if (_bilan != null) ...[
          _bilan!,
          const SizedBox(height: 14),
          Bouton('Scanner un autre ticket', genre: Genre.second, action: _attente ? null : () => setState(() => _bilan = null)),
        ] else ...[
          Scanner(types: 'TO', consigne: 'Visez le code affiché par le commerçant après votre achat.', lu: _lu),
          const SizedBox(height: 14),
          Bouton('Le scan ne marche pas ?', genre: Genre.second, icone: Icons.qr_code_2, action: () => ouvrirPage(context, const MonCode())),
        ],
      ]);
}

/// Ce que l'achat a rapporté.
class Gain extends StatelessWidget {
  const Gain(this.gain, {super.key});
  final Map gain;
  @override
  Widget build(BuildContext context) {
    final p = (gain['programs'] as List).where((p) => p['gained'] > 0).firstOrNull;
    final commerce = gain['merchant'] as Map;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 14, children: [
      Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 22),
          decoration: BoxDecoration(color: Couleurs.vert, borderRadius: BorderRadius.circular(28)),
          child: DefaultTextStyle.merge(
            textAlign: TextAlign.center, style: const TextStyle(color: Colors.white),
            child: Column(spacing: 8, children: [
              p == null ? Text('Achat enregistré', style: titre(26, couleur: Colors.white)) : FittedBox(fit: BoxFit.scaleDown, child: Text('+${nombre(p['gained'])}', style: titre(60, couleur: Couleurs.orange))),
              Text(
                p == null ? 'Cet achat n’atteint pas la règle de ce commerce.' : '${switch (p['unit']) { 'STAMPS' => p['gained'] > 1 ? 'tampons' : 'tampon', 'POINTS' => 'points', _ => 'FCFA comptés' }} ${chez(commerce['name'])}',
                style: titre(18, poids: FontWeight.w700, couleur: Colors.white),
              ),
              Text('Achat de ${fcfa(gain['amount'])}, ${quand(gain['occurredAt'])}${gain['replayed'] == true ? '. Déjà compté : vous n’avez rien perdu.' : ''}'),
            ]),
          ),
        ),
      ),
      for (final c in gain['unlocked']) Avis(Icons.card_giftcard, 'Cadeau débloqué : ${c['label']}', toucher: () => ouvrirPage(context, Cadeau(c['id']))),
      if (p != null) Carte(commerce: commerce, programme: {'text': p['text'], 'unit': p['unit'], 'value': p['after'], 'next': p['next'] ?? (p['after'] < 1 ? 1 : p['after'])}),
    ]);
  }
}

class MonCode extends StatefulWidget {
  const MonCode({super.key});
  @override
  State<MonCode> createState() => _MonCodeState();
}

class _MonCodeState extends State<MonCode> {
  Timer? _minuterie;
  String? _jeton;
  bool _absent = false;

  @override
  void initState() {
    super.initState();
    _produire();
    _minuterie = Timer.periodic(const Duration(seconds: 30), (_) => _produire()); // un code photographié ne sert plus après 2 minutes
  }

  @override
  void dispose() {
    _minuterie?.cancel();
    super.dispose();
  }

  Future<void> _produire() async {
    final session = context.getInheritedWidgetOfExactType<Kado>()!.notifier!;
    final telephone = await session.horsLigne.telephone(session.compte);
    if (mounted) setState(() { _absent = telephone == null; _jeton = telephone == null ? null : session.horsLigne.codeClient(telephone); });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Titre('Mon code')),
        body: ListView(padding: marges(context, cote: 20, haut: 20), children: [
          Text('Montrez ce code à la caisse', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 18),
          if (_jeton != null) Qr(_jeton!, sens: 'Votre code client'),
          if (_absent)
            Panneau(enfants: [
              const Text('Ce téléphone doit être préparé une fois avec du réseau.'),
              Bouton('Préparer maintenant', action: () async {
                final session = context.getInheritedWidgetOfExactType<Kado>()!.notifier!;
                await session.horsLigne.preparerTelephone(session.compte);
                await _produire();
              }),
            ]),
          const SizedBox(height: 18),
          const Text('Il change toutes les 30 secondes et marche sans réseau.', textAlign: TextAlign.center, style: TextStyle(color: Couleurs.gris)),
        ]),
      );
}

class _PageCadeaux extends StatelessWidget {
  const _PageCadeaux();
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Titre('Mes cadeaux')), body: const _Cadeaux());
}

class _Cadeaux extends StatelessWidget {
  const _Cadeaux();
  @override
  Widget build(BuildContext context) => Lecture('/me/cards', montrer: (context, cartes, _) {
        final cadeaux = cadeauxDe(cartes);
        if (cadeaux.isEmpty) return const [_Vide('Pas encore de cadeau', 'Ils apparaissent ici dès que la règle d’une boutique est atteinte.')];
        return [
          Panneau(enfants: [
            for (final c in cadeaux)
              Rangee(debut: Pastille(c['commerce'], icone: Icons.card_giftcard), titre: c['label'], sous: '${c['commerce']['name']}, jusqu’au ${jour(c['expiresAt'])}', toucher: () => ouvrirPage(context, Cadeau(c['id']))),
          ]),
        ];
      });
}

class Cadeau extends StatefulWidget {
  const Cadeau(this.id, {super.key});
  final String id;
  @override
  State<Cadeau> createState() => _CadeauState();
}

class _CadeauState extends State<Cadeau> {
  Map? _code;
  bool _recu = false;
  Widget get _fete => Text('Bon cadeau !', textAlign: TextAlign.center, style: titre(34, couleur: Couleurs.vert));

  @override
  Widget build(BuildContext context) {
    final session = Kado.de(context);
    final api = session.api;
    final texte = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Titre('Mon cadeau')),
      body: _recu
          ? Center(child: _fete)
          // On guette le scan de la caisse.
          : Lecture('/me/cards', toutes: const Duration(seconds: 3), montrer: (context, cartes, _) {
              final c = cadeauxDe(cartes).where((c) => c['id'] == widget.id).firstOrNull;
              if (c == null && _code != null) return [const SizedBox(height: 120), _fete]; // la caisse vient de confirmer la remise
              if (c == null) return const [_Vide('Ce cadeau n’est plus disponible', 'Il a été utilisé, ou sa date est passée.')];
              return [
                Text(c['label'], style: texte.headlineMedium),
                Text('À utiliser ${chez(c['commerce']['name'])}, jusqu’au ${jour(c['expiresAt'])}.', style: const TextStyle(color: Couleurs.gris)),
                if (c['status'] == 'RESERVED')
                  Panneau(couleur: Couleurs.sable, enfants: [
                    Text('La caisse a scanné votre cadeau', style: texte.titleMedium),
                    const Text('Confirmez seulement quand vous l’avez en main.'),
                    Bouton('J’ai reçu mon cadeau', genre: Genre.accent, action: () async {
                      await api.appeler('POST', '/me/rewards/${widget.id}/confirm');
                      session.aRelire.value++;
                      if (mounted) setState(() => _recu = true);
                    }),
                  ])
                else if (_code != null) ...[
                  Qr(_code!['token'], sens: 'Code de votre cadeau'),
                  Text('Montrez ce code à la caisse. Valable jusqu’à ${heure(DateTime.parse(_code!['expiresAt']).toLocal())}.', textAlign: TextAlign.center),
                ] else ...[
                  Bouton('Utiliser maintenant', action: () async {
                    final code = await api.appeler('POST', '/me/rewards/${widget.id}/show');
                    if (mounted) setState(() => _code = code);
                  }),
                  const Text('Le réseau est nécessaire, pour que ce cadeau ne serve qu’une fois.', style: TextStyle(color: Couleurs.gris, fontSize: 13)),
                ],
              ];
            }),
    );
  }
}

class _Decouvrir extends StatefulWidget {
  const _Decouvrir();
  @override
  State<_Decouvrir> createState() => _DecouvrirState();
}

class _DecouvrirState extends State<_Decouvrir> {
  final _saisie = TextEditingController(); // le champ peut quitter l'écran puis revenir
  String _recherche = '';
  Point? _ici;
  final _ajoutees = <String>{};

  @override
  void initState() {
    super.initState();
    _mesCartes();
  }

  @override
  void dispose() {
    _saisie.dispose();
    super.dispose();
  }

  Future<void> _mesCartes() async {
    try {
      final r = await context.getInheritedWidgetOfExactType<Kado>()!.notifier!.api.lireAvecCopie('/me/cards');
      if (mounted) setState(() => _ajoutees.addAll([for (final c in r.donnees) c['merchant']['id']]));
    } on ErreurKado catch (_) {
      // Sans cette liste, le bouton reste proposé : ajouter deux fois une carte ne change rien.
    }
  }

  /// Le magasin le plus proche de cette boutique, parmi ceux qui ont une position.
  ({Map magasin, double? metres})? _proche(Map boutique) {
    ({Map magasin, double? metres})? proche;
    for (final m in boutique['stores']) {
      if (m['latitude'] == null) continue;
      final metres = _ici == null ? null : distance(_ici!.latitude, _ici!.longitude, m['latitude'], m['longitude']);
      if (proche == null || metres != null && metres < proche.metres!) proche = (magasin: m, metres: metres);
    }
    return proche;
  }

  @override
  Widget build(BuildContext context) {
    final session = Kado.de(context);
    final api = session.api, systeme = session.veille.systeme;
    return Lecture('/shops',
        // Dans la liste : clavier ouvert et téléphone couché, il ne resterait plus de place dessous.
        entete: TextField(controller: _saisie, onChanged: (t) => setState(() => _recherche = t.trim().toLowerCase()), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Commerce, activité ou quartier', hintMaxLines: 3)),
        montrer: (context, boutiques, _) {
          final trouvees = [
            for (final b in boutiques)
              if ([b['name'], b['sector'], for (final s in b['stores']) s['address']].join(' ').toLowerCase().contains(_recherche)) (b: b as Map, proche: _proche(b)),
          ];
          if (_ici != null) trouvees.sort((x, y) => (x.proche?.metres ?? double.infinity).compareTo(y.proche?.metres ?? double.infinity));
          if (trouvees.isEmpty) return const [_Vide('Aucun commerce ne correspond', 'Essayez un autre mot.')];
          return [
            if (systeme != null && _ici == null)
              Bouton('Autour de moi', genre: Genre.second, icone: Icons.place_outlined, action: () async {
                final ici = await systeme.position();
                if (mounted) setState(() => _ici = ici);
              }),
            for (final (:b, :proche) in trouvees)
              Panneau(enfants: [
                Rangee(debut: Pastille(b), titre: b['name'], sous: [
                  b['sector'],
                  for (final s in [?proche?.magasin ?? (b['stores'] as List).firstOrNull]) if ((s['address'] ?? '') != '') s['address'],
                  if (proche?.metres != null) 'à ${ecrireDistance(proche!.metres!)}',
                ].join(', ')),
                for (final o in b['offers']) Text(souder(o), style: const TextStyle(color: Couleurs.ambre, fontWeight: FontWeight.w500)),
                if (proche != null && systeme != null)
                  Bouton('Y aller', genre: Genre.second, icone: Icons.directions_outlined, action: () => systeme.itineraire(proche.magasin['latitude'], proche.magasin['longitude'])),
                _ajoutees.contains(b['id'])
                    ? const Row(spacing: 8, children: [Icon(Icons.check_circle, color: Couleurs.vertActif), Flexible(child: Text('Dans mes cartes'))])
                    : Bouton('Ajouter la carte', genre: Genre.second, action: () async {
                        final r = await api.appeler('POST', '/me/cards', {'merchantId': b['id']});
                        if (mounted) setState(() => _ajoutees.add(b['id']));
                        if (r is Map && r['newCard'] == true && context.mounted) {
                          await demanderPartageInitial(context, merchantId: b['id'].toString(), nomCommerce: b['name']?.toString() ?? '');
                        }
                      }),
              ]),
          ];
        });
  }
}
