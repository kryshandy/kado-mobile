import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../coeur/api.dart';
import '../coeur/rappels.dart' show distance, ecrireDistance;
import '../coeur/systeme.dart' show Point;
import '../interface/carte.dart';
import '../interface/communs.dart';
import '../interface/marque.dart';
import '../interface/mouvement.dart';
import '../interface/papier.dart';
import '../interface/plan.dart';
import 'client.dart' show Vide, demanderPartageInitial;

const iconesSecteurs = {
  'supermarché': Icons.shopping_basket_outlined, 'coiffure': Icons.content_cut, 'restaurant': Icons.restaurant, 'pharmacie': Icons.local_pharmacy_outlined,
  'boissons': Icons.local_drink_outlined, 'boutique': Icons.checkroom, 'autre': Icons.storefront,
};

/// Le magasin le plus proche de cette boutique, parmi ceux qui ont une position.
({Map magasin, double? metres})? procheDe(Map boutique, Point? ici) {
  ({Map magasin, double? metres})? proche;
  for (final m in boutique['stores']) {
    if (m['latitude'] == null) continue;
    final metres = ici == null ? null : distance(ici.latitude, ici.longitude, m['latitude'], m['longitude']);
    if (proche == null || metres != null && metres < proche.metres!) proche = (magasin: m, metres: metres);
  }
  return proche;
}

String _cadeau(Map b) => switch ((b['gifts'] as List? ?? const []).firstOrNull ?? (b['offers'] as List).firstOrNull) { final String c => souder(phrase(c)), _ => 'Cadeau bientôt annoncé' };
String _lieu(Map b, ({Map magasin, double? metres})? proche) => [
      b['sector'] == 'autre' ? 'Commerce' : phrase(b['sector']),
      for (final s in [?proche?.magasin ?? (b['stores'] as List).firstOrNull]) if ((s['address'] ?? '') != '') s['address'],
      if (proche?.metres != null) 'à ${ecrireDistance(proche!.metres!)}',
    ].join(', ');

class Decouvrir extends StatefulWidget {
  const Decouvrir({super.key});
  @override
  State<Decouvrir> createState() => _DecouvrirState();
}

class _DecouvrirState extends State<Decouvrir> {
  final _saisie = TextEditingController(); // le champ peut quitter l'écran puis revenir
  String _recherche = '';
  String? _secteur;
  Point? _ici;
  final _ajoutees = <String>{};
  final _ajouts = ValueNotifier(0);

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

  /// Demandée seulement au toucher. Elle sert au plan et aux distances, sur ce téléphone.
  Future<void> _localiser() async {
    try {
      final ici = await context.getInheritedWidgetOfExactType<Kado>()!.notifier!.veille.systeme!.position();
      if (mounted) setState(() => _ici = ici);
    } on ErreurKado catch (e) {
      if (mounted) annoncer(context, '${e.message} Vous pouvez aussi chercher par quartier.');
    }
  }

  void _ouvrir(Map b) => ouvrirPage(context, Boutique(b, ici: _ici, ajoutee: _ajoutees.contains(b['id']), surAjout: () { if (!mounted) return; setState(() => _ajoutees.add(b['id'])); _ajouts.value++; }));

  @override
  Widget build(BuildContext context) {
    final localisable = Kado.de(context).veille.systeme != null;
    return Lecture('/shops',
        // Dans la liste : clavier ouvert et téléphone couché, il ne resterait plus de place dessous.
        entete: TextField(
          controller: _saisie, onChanged: (t) => setState(() => _recherche = t.trim().toLowerCase()), textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search), hintText: 'Commerce, activité ou quartier', hintMaxLines: 3,
            suffixIcon: _recherche.isEmpty ? null : IconButton(tooltip: 'Effacer la recherche', icon: const Icon(Icons.close), onPressed: () => setState(() { _saisie.clear(); _recherche = ''; })),
          ),
        ),
        montrer: (context, boutiques, _) {
          if ((boutiques as List).isEmpty) return const [Vide('Les premières boutiques arrivent bientôt', 'Elles s’afficheront ici dès leur inscription.')];
          final secteurs = [for (final s in papiers.keys) if (boutiques.any((b) => b['sector'] == s)) s];
          final trouvees = [
            for (final b in boutiques)
              if ((_secteur == null || b['sector'] == _secteur) && [b['name'], b['sector'], for (final s in b['stores']) s['address']].join(' ').toLowerCase().contains(_recherche)) (b: b as Map, proche: procheDe(b, _ici)),
          ];
          if (_ici != null) trouvees.sort((x, y) => (x.proche?.metres ?? double.infinity).compareTo(y.proche?.metres ?? double.infinity));
          final visibles = [for (final t in trouvees) t.b];
          return [
            if (secteurs.length > 1)
              SingleChildScrollView(scrollDirection: Axis.horizontal, clipBehavior: Clip.none, child: Row(spacing: 8, children: [
                _Filtre('Tous', null, _secteur == null, () => setState(() => _secteur = null)),
                for (final s in secteurs) _Filtre(s == 'autre' ? 'Autres' : phrase(s), iconesSecteurs[s], _secteur == s, () => setState(() => _secteur = _secteur == s ? null : s)),
              ])),
            if (trouvees.isEmpty)
              Panneau(enfants: [
                Text('Aucune boutique trouvée', style: Theme.of(context).textTheme.titleMedium),
                const Text('Essayez un autre mot.', style: TextStyle(color: Couleurs.gris)),
                Bouton('Tout afficher', genre: Genre.second, action: () => setState(() { _saisie.clear(); _recherche = ''; _secteur = null; })),
              ])
            else ...[
              Plan(
                visibles, ici: _ici, ajoutees: _ajoutees, ouvrir: _ouvrir, resume: _cadeau,
                localiser: localisable ? _localiser : null,
                agrandir: () => ouvrirPage(context, _GrandPlan(visibles, ici: _ici, ajoutees: _ajoutees, ajouts: _ajouts, ouvrir: _ouvrir)),
              ),
              if (_ici == null && localisable) const Text('Votre position reste sur votre téléphone.', style: TextStyle(color: Couleurs.gris, fontSize: 13)),
              // Tout l'annuaire, et d'abord ce que le client n'a pas encore.
              for (final (titre, groupe) in [
                ('À découvrir', [for (final t in trouvees) if (!_ajoutees.contains(t.b['id'])) t]),
                ('Déjà dans vos cartes', [for (final t in trouvees) if (_ajoutees.contains(t.b['id'])) t]),
              ])
                if (groupe.isNotEmpty) ...[
                  Text(titre, style: Theme.of(context).textTheme.titleLarge),
                  Panneau(enfants: [
                    for (final (i, (:b, :proche)) in groupe.indexed) ...[
                      if (i > 0) const Divider(height: 1, color: Couleurs.trait),
                      _Ligne(b, lieu: _lieu(b, proche), ajoutee: _ajoutees.contains(b['id']), toucher: () => _ouvrir(b)),
                    ],
                  ]),
                ],
            ],
          ];
        });
  }
}

class _Filtre extends StatelessWidget {
  const _Filtre(this.nom, this.icone, this.actif, this.toucher);
  final String nom;
  final IconData? icone;
  final bool actif;
  final VoidCallback toucher;
  @override
  Widget build(BuildContext context) => Semantics(
        selected: actif, button: true,
        child: Material(
          color: actif ? Couleurs.vert : Colors.white, animationDuration: duree(context, 180), shape: StadiumBorder(side: BorderSide(color: actif ? Couleurs.vert : Couleurs.trait)), clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: toucher, child: Container(
            constraints: const BoxConstraints(minHeight: 44), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), alignment: Alignment.center,
            child: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
              if (icone != null) Icon(icone, size: 18, color: actif ? Colors.white : Couleurs.gris),
              Text(nom, style: TextStyle(fontWeight: FontWeight.w500, color: actif ? Colors.white : Couleurs.encre)),
            ]),
          )),
        ),
      );
}

class _Ligne extends StatelessWidget {
  const _Ligne(this.b, {required this.lieu, required this.ajoutee, required this.toucher});
  final Map b;
  final String lieu;
  final bool ajoutee;
  final VoidCallback toucher;
  @override
  Widget build(BuildContext context) {
    final etroit = place(context) < 300;
    final dedans = Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: const [
      Icon(Icons.check_circle, size: 16, color: Couleurs.vertActif), Flexible(child: Text('Ajoutée', style: TextStyle(color: Couleurs.vert, fontSize: 13, fontWeight: FontWeight.w600))),
    ]);
    return MergeSemantics(child: Semantics(button: true, child: InkWell(
      onTap: toucher,
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 14, children: [
        Hero(tag: 'papier-${b['id']}', child: Vignette(b, taille: etroit ? 44 : 56)),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 2, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [Expanded(child: Text(b['name'], style: titre(15, poids: FontWeight.w700))), if (ajoutee && !etroit) dedans]),
          Text(lieu, style: const TextStyle(color: Couleurs.gris, fontSize: 13)),
          Text(_cadeau(b), style: TextStyle(color: Palette.de(b).fonce, fontSize: 13, fontWeight: FontWeight.w600)),
          if (ajoutee && etroit) dedans,
        ])),
      ])),
    )));
  }
}

class _GrandPlan extends StatelessWidget {
  const _GrandPlan(this.boutiques, {required this.ici, required this.ajoutees, required this.ajouts, required this.ouvrir});
  final List<Map> boutiques;
  final Point? ici;
  final Set<String> ajoutees;
  final Listenable ajouts; // une carte ajoutée depuis ce plan y est aussitôt cochée
  final void Function(Map) ouvrir;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Titre('Le plan')),
        body: ListenableBuilder(listenable: ajouts, builder: (_, _) => Plan(boutiques, ici: ici, ajoutees: ajoutees, ouvrir: ouvrir, resume: _cadeau, plein: true)),
      );
}

/// La page d'une boutique : son papier, ce qu'on y gagne, où la trouver.
class Boutique extends StatefulWidget {
  const Boutique(this.b, {super.key, this.ici, required this.ajoutee, required this.surAjout});
  final Map b;
  final Point? ici;
  final bool ajoutee;
  final VoidCallback surAjout;
  @override
  State<Boutique> createState() => _BoutiqueState();
}

class _BoutiqueState extends State<Boutique> {
  late bool _ajoutee = widget.ajoutee;

  Future<void> _ajouter() async {
    final b = widget.b, session = context.getInheritedWidgetOfExactType<Kado>()!.notifier!;
    final dynamic r;
    try {
      r = await session.api.appeler('POST', '/me/cards', {'merchantId': b['id']});
    } on ErreurKado catch (e) {
      throw e.horsReseau ? const ErreurKado('HORS_RESEAU', 'Il faut du réseau pour ajouter cette carte.') : e;
    }
    HapticFeedback.mediumImpact();
    session.aRelire.value++;
    if (!mounted) return;
    setState(() => _ajoutee = true);
    widget.surAjout();
    await Feuille.montrer<void>(context, (context) => Feuille(enfants: [
          Text('Votre carte est prête', style: Theme.of(context).textTheme.titleLarge),
          Montee(rang: 0, child: Carte(commerce: b, annonce: _cadeau(b))),
          Text((b['offers'] as List).isEmpty ? 'La boutique n’a pas encore publié sa règle.' : 'Après un achat, scannez le code du commerçant : Kado vérifie s’il compte.', style: const TextStyle(color: Couleurs.gris)),
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Continuer')),
        ]));
    if (r is Map && r['newCard'] == true && mounted) await demanderPartageInitial(context, b);
  }

  Future<void> _tenter(Future<void> Function() action) async {
    try {
      await action();
    } on ErreurKado catch (e) {
      if (mounted) annoncer(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.b, palette = Palette.de(b), systeme = Kado.de(context).veille.systeme, texte = Theme.of(context).textTheme;
    final haut = MediaQuery.paddingOf(context).top, bande = MediaQuery.sizeOf(context).height < 500 ? 72.0 : 180.0;
    final offres = b['offers'] as List, magasins = b['stores'] as List;
    return AnnotatedRegion(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: Stack(children: [
          ListView(padding: EdgeInsets.zero, children: [
            Hero(tag: 'papier-${b['id']}', child: SizedBox(height: haut + bande, child: Papier(b, echelle: 1.5, child: const SizedBox.expand()))),
            Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [const ColoredBox(color: Couleurs.orange, child: SizedBox(height: 12, width: double.infinity)), Positioned(top: -28, child: Noeud(palette.fonce, taille: 104))]),
            Padding(
              padding: marges(context, haut: 44),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 14, children: [
                Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [
                  Text(b['name'], style: texte.headlineMedium),
                  Text(_lieu(b, procheDe(b, widget.ici)), style: const TextStyle(color: Couleurs.gris)),
                ]),
                for (final (i, o) in offres.indexed)
                  Panneau(couleur: palette.fonce, enfants: [
                    Text('Votre cadeau', style: TextStyle(color: palette.clair, fontSize: 13)),
                    Text(souder(phrase((b['gifts'] as List? ?? offres)[i])), style: titre(22, couleur: Colors.white)),
                    Text(souder(o), style: TextStyle(color: palette.clair)),
                  ]),
                if (offres.isEmpty) const Vide('Pas encore de règle de fidélité', 'Vous pouvez déjà ajouter la carte. Elle se remplira dès que la boutique publiera sa règle.'),
                for (final m in magasins)
                  Panneau(enfants: [
                    if (magasins.length > 1) Text(m['name'], style: texte.titleMedium),
                    Rangee(debut: const Icon(Icons.place_outlined), titre: (m['address'] ?? '') == '' ? 'Adresse non indiquée' : m['address'], sous: m['latitude'] == null ? 'Emplacement non indiqué sur le plan' : null),
                    if ((m['hours'] ?? '') != '') Rangee(debut: const Icon(Icons.schedule), titre: m['hours']),
                    if (systeme != null && (m['latitude'] != null || (m['phone'] ?? '') != ''))
                      Wrap(spacing: 10, runSpacing: 10, children: [
                        if (m['latitude'] != null) Bouton('Y aller', genre: Genre.second, icone: Icons.directions_outlined, action: () => systeme.itineraire(m['latitude'], m['longitude'])),
                        if ((m['phone'] ?? '') != '') Bouton('Appeler', genre: Genre.second, icone: Icons.call_outlined, action: () => _tenter(() => systeme.appeler(m['phone']))),
                      ]),
                  ]),
                const Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 10, children: [
                  Icon(Icons.lock_outline, size: 20, color: Couleurs.gris),
                  Expanded(child: Text('Elle ne connaîtra qu’un numéro de client et vos achats chez elle. Vous choisissez le reste.', style: TextStyle(color: Couleurs.gris, fontSize: 13))),
                ]),
              ]),
            ),
          ]),
          Positioned(left: 12 + MediaQuery.paddingOf(context).left, top: haut + 8, child: IconButton.filled(
            style: IconButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Couleurs.encre, minimumSize: const Size.square(48)),
            tooltip: 'Retour', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back),
          )),
        ]),
        bottomNavigationBar: Material(color: Colors.white, child: SafeArea(top: false, minimum: const EdgeInsets.fromLTRB(16, 10, 16, 10), child: _ajoutee
            ? const SizedBox(height: 52, child: Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 8, children: [Icon(Icons.check_circle, color: Couleurs.vertActif), Flexible(child: Text('Dans mes cartes', style: TextStyle(fontWeight: FontWeight.w600, color: Couleurs.vert)))]))
            : Bouton('Ajouter la carte', action: _ajouter))),
      ),
    );
  }
}
