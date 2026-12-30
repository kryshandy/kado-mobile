import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../coeur/api.dart';
import '../coeur/jetons.dart' show lireQr;
import '../coeur/rappels.dart' show chez;
import '../interface/carte.dart';
import '../interface/communs.dart';
import '../interface/marque.dart';
import '../interface/mouvement.dart';
import '../interface/papier.dart';
import '../interface/scanner.dart';
import 'decouvrir.dart';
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
  int _scans = 0; // toucher « Scanner » devant un résultat relance la caméra

  @override
  Widget build(BuildContext context) {
    const titres = ['Mes cartes', 'Découvrir', 'Scanner un ticket', 'Mes cadeaux', 'Mon profil'];
    final couche = MediaQuery.sizeOf(context).height < 500; // téléphone couché : les onglets laissent la hauteur au contenu
    return Scaffold(
      extendBody: true, // le bouton du scan dépasse de la barre : le contenu passe derrière
      appBar: AppBar(
        title: _onglet == 0 ? const FittedBox(fit: BoxFit.scaleDown, child: Logo(taille: 30)) : Titre(titres[_onglet]),
        actions: [
          if (widget.versCaisse != null) IconButton(onPressed: widget.versCaisse, tooltip: 'Ouvrir la caisse', icon: const Icon(Icons.point_of_sale_outlined)),
          if (_onglet == 0) Padding(padding: const EdgeInsets.only(right: 8), child: TextButton.icon(onPressed: () => ouvrirPage(context, const MonCode()), icon: const Icon(Icons.qr_code_2), label: const Text('Mon code'))),
        ],
      ),
      body: AnimatedSwitcher(
        duration: duree(context, 200), switchInCurve: Curves.easeOut,
        child: KeyedSubtree(key: ValueKey(_onglet), child: switch (_onglet) { 0 => const _Cartes(), 1 => const Decouvrir(), 2 => _Scan(_scans), 3 => const _Cadeaux(), _ => const Profil() }),
      ),
      bottomNavigationBar: Onglets(actif: _onglet, couche: couche, choisir: (i) => setState(() { if (i == 2 && _onglet == 2) _scans++; _onglet = i; })),
    );
  }
}

/// Le scan au centre, plus haut que le reste : c'est le geste de chaque achat. Un bout de ruban marque l'onglet ouvert.
class Onglets extends StatelessWidget {
  const Onglets({super.key, required this.actif, required this.couche, required this.choisir});
  final int actif;
  final bool couche;
  final ValueChanged<int> choisir;
  static const _liste = [
    (Icons.wallet_outlined, 'Cartes'), (Icons.storefront_outlined, 'Découvrir'), (Icons.qr_code_scanner, 'Scanner'), (Icons.card_giftcard, 'Cadeaux'), (Icons.person_outline, 'Profil'),
  ];

  @override
  Widget build(BuildContext context) {
    // La barre contient toute la hauteur du bouton du scan. Dessiné hors d'elle, son tiers haut ne répondrait pas au doigt.
    final depasse = couche ? 0.0 : 20.0;
    return MediaQuery.withClampedTextScaling(maxScaleFactor: 1, child: Material(
        type: MaterialType.transparency,
        child: Stack(children: [
          Positioned.fill(top: depasse, child: const DecoratedBox(decoration: BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Couleurs.trait))))),
          SafeArea(top: false, child: SizedBox(height: (couche ? 52 : 68) + depasse, child: Row(children: [
            for (final (i, (icone, nom)) in _liste.indexed)
              Expanded(child: Padding(padding: EdgeInsets.only(top: i == 2 ? 0 : depasse), child: Semantics(
                selected: i == actif, button: true, label: couche ? nom : null,
                child: InkResponse(
                  onTap: () { if (i != actif) HapticFeedback.selectionClick(); choisir(i); },
                  child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                    if (i != 2) Positioned(top: 0, child: AnimatedContainer(
                      duration: duree(context, 220), curve: pose, height: 4, width: i == actif ? 26 : 0,
                      decoration: const BoxDecoration(color: Couleurs.orange, borderRadius: BorderRadius.vertical(bottom: Radius.circular(4))),
                    )),
                    if (i == 2 && !couche) Positioned(top: 0, child: Container(
                      width: 60, height: 60, decoration: BoxDecoration(color: Couleurs.orange, borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white, width: 3)),
                      child: Icon(icone, color: Couleurs.surOrange, size: 28),
                    ))
                    else Positioned(top: couche ? 14 : 13, child: Icon(icone, size: 24, color: i == 2 ? Couleurs.ambre : i == actif ? Couleurs.vert : Couleurs.gris)),
                    if (!couche) Positioned(bottom: 9, child: Text(nom, style: TextStyle(
                      fontSize: MediaQuery.sizeOf(context).width < 320 ? 10 : 12, fontWeight: i == actif || i == 2 ? FontWeight.w600 : FontWeight.w500,
                      color: i == 2 ? Couleurs.encre : i == actif ? Couleurs.vert : Couleurs.gris))),
                  ]),
                ),
              ))),
          ]))),
        ]),
      ));
  }
}

/// Page ouverte par une notification : une carte, sinon les cadeaux.
Widget pageDeRappel(String chemin) => chemin.startsWith('/app/cartes/') ? _Detail({'id': chemin.split('/').last}) : const _PageCadeaux();

/// Posée une seule fois par boutique. Rien n'est coché d'avance, et chaque information se choisit à part.
Future<void> demanderPartageInitial(BuildContext context, Map commerce) async {
  final merchantId = commerce['id'].toString();
  final session = context.getInheritedWidgetOfExactType<Kado>()!.notifier!;
  if (await session.consentementDejaDemande(merchantId)) return;
  await session.noterConsentementDemande(merchantId);
  if (!context.mounted) return;
  var prenom = false, sexe = false;
  final choix = await Feuille.montrer<bool>(context, (context) => StatefulBuilder(builder: (context, redessiner) => Feuille(enfants: [
        Text('Que voulez-vous partager avec ${commerce['name']} ?', style: Theme.of(context).textTheme.titleLarge),
        const Text('Sans votre accord, la boutique ne voit qu’un numéro de client. Vos points n’en dépendent pas.', style: TextStyle(color: Couleurs.gris)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Mon prénom'), value: prenom, onChanged: (v) => redessiner(() => prenom = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Femme ou homme'), value: sexe, onChanged: (v) => redessiner(() => sexe = v)),
        FilledButton(onPressed: prenom || sexe ? () => Navigator.pop(context, true) : null, child: const Text('Partager')),
        OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('Ne rien partager')),
      ])));
  if (choix == true) {
    try {
      await session.api.appeler('PATCH', '/me/shops/${commerce['id']}/sharing', {if (prenom) 'FIRST_NAME': true, if (sexe) 'SEX': true});
    } on ErreurKado catch (e) {
      if (context.mounted) annoncer(context, e.message);
    }
  }
}

List<Map> cadeauxDe(List cartes) =>
    [for (final c in cartes) for (final r in c['rewards']) <String, dynamic>{...r, 'commerce': c['merchant']}]..sort((a, b) => a['expiresAt'].compareTo(b['expiresAt']));

class Vide extends StatelessWidget {
  const Vide(this.titre, this.texte, {super.key});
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
      await demanderPartageInitial(context, commerce);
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
          builder: (_, t) => (t.data ?? const []).isEmpty ? const SizedBox.shrink() : Avis(Icons.sync, '${t.data!.length > 1 ? '${t.data!.length} tickets gardés' : 'Un ticket gardé'} : à vérifier au retour du réseau.'),
        ),
        if (cadeaux.isNotEmpty)
          Avis(Icons.card_giftcard, cadeaux.length > 1 ? '${cadeaux.length} cadeaux vous attendent' : '${phrase(cadeaux[0]['label'])} ${chez(cadeaux[0]['commerce']['name'])}',
              toucher: () => ouvrirPage(context, const _PageCadeaux())),
        if (cartes.isNotEmpty && session.veille.proposer)
          Avis(Icons.notifications_none, 'Être prévenu avant qu’un cadeau expire', toucher: () => ouvrirPage(context, const Rappels())),
        if (cartes.isNotEmpty)
          PileDeCartes(
            List<Map>.from(cartes),
            toucher: (c) => ouvrirPage(context, _Detail(c['merchant'], connues: cartes)),
            ouvrir: (r) => ouvrirPage(context, Cadeau(r['id'])),
          ),
        if (cartes.isEmpty) const Vide('Votre première carte arrive au premier scan', 'Après un achat, scannez le code affiché par le commerçant. Vous pouvez aussi choisir une boutique dans « Découvrir ».'),
      ];
    });
  }
}

class _Detail extends StatelessWidget {
  const _Detail(this.commerce, {this.connues});
  final Map commerce;
  final List? connues;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Titre(commerce['name'] ?? 'Ma carte')),
        body: Lecture('/me/cards', depart: connues, montrer: (context, cartes, _) {
          final carte = (cartes as List).where((c) => c['merchant']['id'] == commerce['id']).firstOrNull;
          if (carte == null) return const [Vide('Carte introuvable', 'Elle n’est plus dans votre compte.')];
          final programmes = carte['programs'].isEmpty ? [null] : carte['programs'] as List;
          final cadeaux = carte['rewards'] as List;
          return [
            for (final (i, p) in programmes.indexed)
              _hero(i == 0 ? 'carte-${commerce['id']}' : null, Retournable(
                recto: (retourner) => Carte(
                  commerce: carte['merchant'], programme: p, cadeau: i == 0 ? cadeaux.firstOrNull : null, toucher: retourner,
                  ouvrir: cadeaux.isEmpty ? null : () => ouvrirPage(context, Cadeau(cadeaux[0]['id'])),
                ),
                verso: (retourner) => DosDeCarte(commerce: carte['merchant'], regle: p?['text'], numero: carte['clientNumber'], toucher: retourner),
              )),
            const Text('Touchez la carte pour lire la règle.', textAlign: TextAlign.center, style: TextStyle(color: Couleurs.gris, fontSize: 13)),
            for (final r in cadeaux.skip(1))
              Avis(Icons.card_giftcard, '${phrase(r['label'])}, jusqu’au ${jour(r['expiresAt'])}', toucher: () => ouvrirPage(context, Cadeau(r['id']))),
            Panneau(toucher: () => ouvrirPage(context, Partage(carte['merchant'])), enfants: [
              Rangee(debut: const Icon(Icons.lock_outline), titre: 'Ce que cette boutique sait de vous', sous: 'Vous êtes le client n° ${carte['clientNumber']}. Choisir ce que vous partagez.', fin: const Icon(Icons.chevron_right)),
            ]),
            Panneau(toucher: () => ouvrirPage(context, _Achats(carte['merchant'])), enfants: const [Rangee(debut: Icon(Icons.receipt_long_outlined), titre: 'Mes achats ici', fin: Icon(Icons.chevron_right))]),
          ];
        }),
      );

  Widget _hero(String? marque, Widget carte) => marque == null ? carte : Hero(tag: marque, child: carte);
}

class _Achats extends StatelessWidget {
  const _Achats(this.commerce);
  final Map commerce;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Titre('Achats, ${commerce['name']}')),
        body: Lecture('/me/history?limit=200&merchant=${commerce['id']}', montrer: (context, page, _) {
          final List achats = page['results'];
          if (achats.isEmpty) return const [Vide('Aucun achat pour le moment', 'Ils apparaissent ici après chaque scan.')];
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
  const _Scan(this.demande);
  final int demande;
  @override
  State<_Scan> createState() => _ScanState();
}

class _ScanState extends State<_Scan> {
  Widget? _bilan;
  bool _attente = false;

  @override
  void didUpdateWidget(_Scan avant) {
    super.didUpdateWidget(avant);
    if (avant.demande != widget.demande && !_attente) _bilan = null;
  }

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
          ? _TicketGarde(sansReseau: lireQr(jeton)?.type == 'O')
          : Vide('Ticket non ajouté', e.message);
    }
    if (!mounted) return;
    setState(() { _bilan = bilan; _attente = false; });
    if (gain != null && gain['newCard'] == true) {
      final commerce = Map<String, dynamic>.from(gain['merchant'] as Map);
      await demanderPartageInitial(context, commerce);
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

/// Aucun point n'est promis : le serveur n'a pas encore vu ce ticket. Le délai dépend de la caisse qui l'a créé.
class _TicketGarde extends StatelessWidget {
  const _TicketGarde({required this.sansReseau});
  final bool sansReseau;
  @override
  Widget build(BuildContext context) => Panneau(couleur: Couleurs.sable, enfants: [
        const Align(alignment: Alignment.centerLeft, child: Icon(Icons.cloud_off_outlined, color: Couleurs.ambre, size: 32)),
        Text('Ticket gardé, pas encore compté', style: Theme.of(context).textTheme.titleLarge),
        Text(sansReseau
            ? 'Reconnectez-vous dans les 3 jours après l’achat. Kado vérifiera alors votre ticket.'
            : 'Il est valable 10 minutes. Ensuite, demandez un nouveau code à la caisse.'),
      ]);
}

/// Ce que l'achat a rapporté : la carte se remplit sous les yeux du client.
class Gain extends StatefulWidget {
  const Gain(this.gain, {super.key});
  final Map gain;
  @override
  State<Gain> createState() => _GainState();
}

class _GainState extends State<Gain> {
  @override
  void initState() {
    super.initState();
    HapticFeedback.mediumImpact();
  }

  Widget _titre(String? unite, num gagne) {
    final style = titre(28, couleur: Couleurs.encre);
    // Un grand montant ne se coupe pas : il rétrécit pour tenir sur sa ligne.
    if (unite == 'CUMULATIVE_AMOUNT') return FittedBox(fit: BoxFit.scaleDown, child: Text('${fcfa(gagne)} comptés', style: style));
    return Text(switch (unite) {
      null => 'Achat enregistré',
      'STAMPS' => gagne > 1 ? '${nombre(gagne)} tampons ajoutés' : 'Tampon ajouté',
      _ => '${unites(gagne, 'POINTS')} ${gagne > 1 ? 'ajoutés' : 'ajouté'}',
    }, style: style);
  }

  @override
  Widget build(BuildContext context) {
    final gain = widget.gain, commerce = gain['merchant'] as Map, gagnes = gain['unlocked'] as List;
    final programmes = gain['programs'] as List;
    final p = programmes.where((p) => p['completed'] != null).firstOrNull ?? programmes.where((p) => p['gained'] > 0).firstOrNull;
    final num gagne = p?['gained'] ?? 0, apres = p?['after'] ?? 0;
    // Carte complétée puis repartie de zéro : on montre d'abord le paquet plein.
    final complet = p?['completed'] != null;
    final num montre = complet ? p!['completed'] : apres;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 14, children: [
      Semantics(liveRegion: true, child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [
        _titre(p?['unit'], gagne),
        Text(p == null ? 'Cet achat n’atteint pas la règle de ce commerce.' : phrase(chez(commerce['name'])), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
        for (final autre in programmes.where((x) => x != p && x['gained'] > 0)) Text('${autre['name']} : + ${unites(autre['gained'], autre['unit'])}', style: const TextStyle(fontWeight: FontWeight.w600)),
        Text('Achat de ${fcfa(gain['amount'])}, ${quand(gain['occurredAt'])}${gain['replayed'] == true ? '. Déjà compté : vous n’avez rien perdu.' : ''}', style: const TextStyle(color: Couleurs.gris)),
      ])),
      if (p != null)
        Montee(rang: 0, child: Carte(
          commerce: commerce, pret: complet, depuis: max(0, montre - gagne),
          programme: {...p, 'value': montre, 'next': complet ? montre : p['next'] ?? max(1, montre), if (complet) 'nextReward': '${gagnes.length} cadeaux gagnés'},
          cadeau: complet && gagnes.length == 1 ? gagnes.first : null,
        )),
      for (final c in gagnes)
        Bouton(gagnes.length > 1 ? 'Ouvrir : ${c['label']}' : 'Ouvrir mon cadeau', genre: Genre.accent, icone: Icons.card_giftcard, action: () => ouvrirPage(context, CadeauOuvert(commerce, c))),
    ]);
  }
}

/// Le cadeau sort de son papier.
class CadeauOuvert extends StatelessWidget {
  const CadeauOuvert(this.commerce, this.cadeau, {super.key});
  final Map commerce, cadeau;
  @override
  Widget build(BuildContext context) {
    final palette = Palette.de(commerce);
    return AnnotatedRegion(value: SystemUiOverlayStyle.light, child: Scaffold(
      backgroundColor: palette.fonce,
      body: Deballage(commerce: commerce, contenu: Center(child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 24 + MediaQuery.paddingOf(context).top, 24, 24 + MediaQuery.paddingOf(context).bottom),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16, children: [
          Center(child: CustomPaint(size: const Size.square(200), painter: PeintreProgression(unite: 'STAMPS', valeur: 5, sur: 5, palette: palette))),
          Text(souder(phrase(cadeau['label'])), textAlign: TextAlign.center, style: titre(30, couleur: Colors.white)),
          Text('${phrase(chez(commerce['name']))}, jusqu’au ${jour(cadeau['expiresAt'])}.', textAlign: TextAlign.center, style: TextStyle(color: palette.clair, fontSize: 16)),
          const SizedBox(height: 8),
          Bouton('Utiliser maintenant', genre: Genre.accent, action: () { Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => Cadeau(cadeau['id']))); }),
          TextButton(style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(64, 52)), onPressed: () => Navigator.pop(context), child: const Text('Le garder pour plus tard')),
        ])),
      ))),
    ));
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
        if (cadeaux.isEmpty) return const [Vide('Pas encore de cadeau', 'Ils apparaissent ici dès que la règle d’une boutique est atteinte.')];
        return [
          Panneau(enfants: [
            for (final c in cadeaux)
              Rangee(debut: Vignette(c['commerce'], taille: 48), titre: phrase(c['label']), sous: '${c['commerce']['name']}, jusqu’au ${jour(c['expiresAt'])}', toucher: () => ouvrirPage(context, Cadeau(c['id']))),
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
  late DateTime _fin;
  bool _recu = false, _scanne = false;

  Future<void> _montrer() async {
    final code = await context.getInheritedWidgetOfExactType<Kado>()!.notifier!.api.appeler('POST', '/me/rewards/${widget.id}/show');
    // Compté depuis la réception : l'horloge du téléphone peut avancer ou retarder.
    if (mounted) setState(() { _code = code; _fin = DateTime.now().add(const Duration(minutes: 10)); });
  }

  Widget _fete(BuildContext context) => Semantics(
        liveRegion: true,
        child: Column(mainAxisSize: MainAxisSize.min, spacing: 18, children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 5), duration: duree(context, 1100), curve: Curves.easeOutCubic,
            builder: (_, v, _) => CustomPaint(size: const Size.square(180), painter: PeintreProgression(unite: 'STAMPS', valeur: v, sur: 5, palette: Palette(Couleurs.vert))),
          ),
          Text('Bon cadeau !', textAlign: TextAlign.center, style: titre(34, couleur: Couleurs.vert)),
          const Text('Il est bien utilisé. À la prochaine !', textAlign: TextAlign.center, style: TextStyle(color: Couleurs.gris)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final session = Kado.de(context);
    final api = session.api;
    final texte = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Titre('Mon cadeau')),
      body: _recu
          ? Center(child: SingleChildScrollView(child: _fete(context)))
          // On guette le scan de la caisse.
          : Lecture('/me/cards', toutes: _code == null && !_scanne ? null : const Duration(seconds: 3), montrer: (context, cartes, _) {
              final c = cadeauxDe(cartes).where((c) => c['id'] == widget.id).firstOrNull;
              if (c == null && _scanne) {
                // La caisse avait scanné, puis le cadeau est parti : elle vient de confirmer la remise.
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted || _recu) return;
                  setState(() => _recu = true);
                  session.aRelire.value++;
                });
                return [const SizedBox(height: 60), _fete(context)];
              }
              if (c == null) return const [Vide('Ce cadeau n’est plus disponible', 'Il a été utilisé, ou sa date est passée.')];
              final reserve = c['status'] == 'RESERVED';
              if (reserve != _scanne) {
                _scanne = reserve;
                WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) setState(() {}); }); // la lecture accélère ou ralentit
              }
              return [
                if (_code == null || reserve)
                  ClipRRect(borderRadius: BorderRadius.circular(20), child: SizedBox(height: 132, child: Stack(alignment: Alignment.center, children: [
                    Positioned.fill(child: Papier(c['commerce'], echelle: 1.3)),
                    const Positioned(left: 0, right: 0, child: ColoredBox(color: Couleurs.orange, child: SizedBox(height: 14))),
                    Noeud(Palette.de(c['commerce']).fonce, taille: 130),
                  ]))),
                Text(souder(phrase(c['label'])), style: texte.headlineMedium),
                Text('À utiliser ${chez(c['commerce']['name'])}, jusqu’au ${jour(c['expiresAt'])}.', style: const TextStyle(color: Couleurs.gris)),
                if (reserve)
                  Panneau(couleur: Couleurs.sable, enfants: [
                    Text('La caisse a scanné votre cadeau', style: texte.titleMedium),
                    const Text('Confirmez après avoir reçu votre cadeau.'),
                    Bouton('J’ai reçu mon cadeau', genre: Genre.accent, action: () async {
                      await api.appeler('POST', '/me/rewards/${widget.id}/confirm');
                      HapticFeedback.mediumImpact();
                      session.aRelire.value++;
                      if (mounted) setState(() => _recu = true);
                    }),
                  ])
                else if (_code != null)
                  CodeMinute(contenu: _code!['token'], fin: _fin, renouveler: _montrer)
                else ...[
                  Bouton('Utiliser maintenant', action: _montrer),
                  const Text('Le réseau est nécessaire, pour que ce cadeau ne serve qu’une fois.', style: TextStyle(color: Couleurs.gris, fontSize: 13)),
                ],
              ];
            }),
    );
  }
}

/// Un code qui expire dit combien de temps il reste, puis propose d'en refaire un.
class CodeMinute extends StatefulWidget {
  const CodeMinute({super.key, required this.contenu, required this.fin, required this.renouveler});
  final String contenu;
  final DateTime fin;
  final Future<void> Function() renouveler;
  @override
  State<CodeMinute> createState() => _CodeMinuteState();
}

class _CodeMinuteState extends State<CodeMinute> {
  late final Timer _minuterie = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _minuterie.isActive;
  }

  @override
  void dispose() {
    _minuterie.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reste = widget.fin.difference(DateTime.now());
    if (reste.isNegative) {
      return Panneau(enfants: [
        Text('Ce code a expiré', style: Theme.of(context).textTheme.titleMedium),
        const Text('Votre cadeau est toujours là. Affichez un nouveau code quand vous êtes à la caisse.'),
        Bouton('Nouveau code', icone: Icons.refresh, action: widget.renouveler),
      ]);
    }
    final minutes = reste.inMinutes, secondes = reste.inSeconds % 60;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: [
      Qr(widget.contenu, sens: 'Code de votre cadeau'),
      const Text('Montrez ce code à la caisse.', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w600)),
      ExcludeSemantics(child: Text(minutes > 0 ? 'Valable encore $minutes min ${secondes.toString().padLeft(2, '0')}' : 'Valable encore $secondes s', textAlign: TextAlign.center,
          style: TextStyle(color: minutes < 1 ? Couleurs.rouge : Couleurs.gris, fontFeatures: const [FontFeature.tabularFigures()]))),
    ]);
  }
}
