import 'dart:math';

import 'package:flutter/material.dart';

import 'marque.dart';
import 'mouvement.dart';
import 'papier.dart';

/// Ce qu'il reste avant le cadeau, avec le bon mot.
String reste(Map p) {
  final n = max(0, (p['next'] as num) - (p['value'] as num));
  return 'Encore ${unites(n, p['unit'])}';
}

/// La carte de fidélité : un paquet au papier du commerce. Son étiquette dit où en est le client, son rabat ce qu'il va gagner.
class Carte extends StatelessWidget {
  const Carte({super.key, required this.commerce, this.programme, this.cadeau, this.depuis, this.toucher, this.ouvrir, this.pret = false, this.annonce});
  final Map commerce;
  final Map? programme, cadeau;
  final num? depuis; // valeur d'avant l'achat : la progression s'anime jusqu'à la nouvelle
  final VoidCallback? toucher, ouvrir;
  final String? annonce; // le cadeau, quand la règle n'est pas encore connue ici
  final bool pret; // le paquet vient d'être complété

  @override
  Widget build(BuildContext context) {
    final palette = Palette.de(commerce), p = programme, c = cadeau;
    final valeur = (p?['value'] ?? 0) as num, sur = (p?['next'] ?? 1) as num;
    final donne = c != null || pret;
    final presse = c != null && DateTime.parse(c['expiresAt']).difference(DateTime.now()).inDays < 7;
    return LayoutBuilder(builder: (context, limites) {
      final large = limites.maxWidth / MediaQuery.textScalerOf(context).scale(1) >= 300;
      final rond = limites.maxWidth < 330 ? 108.0 : 124.0;
      final axe = large ? rond / 2 + 12 : 48.0; // milieu du ruban et du nœud
      final encre = donne ? Couleurs.surOrange : Colors.white;
      return Appui(
        child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: palette.fonce.withValues(alpha: .28), blurRadius: 18, offset: const Offset(0, 6))]),
          child: Material(
            color: palette.fonce, borderRadius: BorderRadius.circular(20), clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Semantics(
                button: toucher != null, container: true,
                child: InkWell(
                  onTap: toucher,
                  child: Papier(commerce, ruban: axe, child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 120),
                      child: Row(children: [
                        Expanded(child: Align(alignment: Alignment.centerLeft, child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: large ? 260 : double.infinity),
                          child: SizedBox(width: double.infinity, child: CustomPaint(painter: PeintreEtiquette(palette), child: Padding(padding: const EdgeInsets.fromLTRB(16, 13, 6, 13), child: _etiquette(context, palette, p, valeur, sur)))),
                        ))),
                        if (large) Padding(padding: const EdgeInsets.only(left: 6), child: ExcludeSemantics(child: _progression(context, palette, p, valeur, sur, rond))),
                      ]),
                    ),
                  )),
                ),
              ),
              Stack(clipBehavior: Clip.none, children: [
                Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const ColoredBox(color: Couleurs.orange, child: SizedBox(height: 8)),
                  const ColoredBox(color: Ruban.ombre, child: SizedBox(height: 2)),
                  Semantics(
                    button: donne && ouvrir != null, container: true,
                    child: Material(
                      color: !donne ? palette.fonce : presse ? Couleurs.sable : Ruban.clair,
                      child: InkWell(onTap: donne && ouvrir != null ? ouvrir : toucher, child: Padding(
                        padding: EdgeInsets.fromLTRB(20, 8, 16, large ? 12 : 14),
                        child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 40), child: _rabat(palette, encre, large, donne, presse)),
                      )),
                    ),
                  ),
                ]),
                Positioned(right: axe - 36, top: -16, child: IgnorePointer(child: Noeud(palette.fonce))),
              ]),
            ]),
          ),
        ),
      );
    });
  }

  Widget _progression(BuildContext context, Palette palette, Map? p, num valeur, num sur, double rond) => TweenAnimationBuilder<double>(
        tween: Tween(begin: (depuis ?? valeur).toDouble(), end: valeur.toDouble()),
        duration: depuis == null ? Duration.zero : duree(context, 1100), curve: const Interval(.35, 1, curve: Curves.easeOutCubic),
        builder: (_, v, _) => RepaintBoundary(child: CustomPaint(size: Size.square(rond), painter: PeintreProgression(unite: p?['unit'] ?? 'STAMPS', valeur: v, sur: p == null ? 5 : sur.toDouble(), palette: palette))),
      );

  Widget _etiquette(BuildContext context, Palette palette, Map? p, num valeur, num sur) => Column(
        crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, spacing: 3,
        children: [
          Text(commerce['name'] ?? '', style: titre(16, couleur: Colors.white)),
          if (p == null) Text(annonce == null ? 'Pas encore de règle de fidélité' : 'Carte neuve', style: TextStyle(color: palette.clair, fontSize: 13))
          else ...[
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(nombre(valeur), style: titre(36, couleur: Colors.white).copyWith(height: 1.05))),
            Text('sur ${unites(sur, p['unit'])}', style: TextStyle(color: palette.clair, fontSize: 13)),
          ],
        ],
      );

  Widget _rabat(Palette palette, Color encre, bool large, bool donne, bool presse) {
    final p = programme, c = cadeau;
    final haut = c != null ? (presse ? 'À utiliser jusqu’au ${jour(c['expiresAt'])}' : 'Votre cadeau est prêt') : pret ? 'Paquet complet' : 'Votre cadeau';
    final quoi = c?['label'] ?? p?['nextReward'] ?? p?['text'] ?? annonce ?? 'Bientôt annoncé par la boutique';
    final gauche = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
      Padding(padding: EdgeInsets.only(right: large ? 0 : 76), child: Text(haut, style: TextStyle(color: donne ? Couleurs.surOrange : palette.clair, fontSize: 13))),
      Text(souder(phrase(quoi)), style: titre(16, poids: FontWeight.w700, couleur: encre)),
    ]);
    final Widget? droite = donne && ouvrir != null
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 5), decoration: const ShapeDecoration(color: Couleurs.surOrange, shape: StadiumBorder()),
            child: const Text('Ouvrir', style: TextStyle(color: Couleurs.sable, fontSize: 14, fontWeight: FontWeight.w600)))
        : donne || p == null ? null : Text(souder(reste(p)), style: TextStyle(color: palette.clair, fontSize: 13, fontWeight: FontWeight.w500));
    if (droite == null) return gauche;
    return large
        ? Row(crossAxisAlignment: CrossAxisAlignment.end, spacing: 10, children: [Expanded(child: gauche), Padding(padding: const EdgeInsets.only(top: 16), child: droite)])
        : Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6, children: [gauche, droite]);
  }
}

/// Le dos de la carte : la règle entière et le numéro que voit la boutique.
class DosDeCarte extends StatelessWidget {
  const DosDeCarte({super.key, required this.commerce, required this.regle, required this.numero, this.toucher});
  final Map commerce;
  final String? regle;
  final Object? numero;
  final VoidCallback? toucher;
  @override
  Widget build(BuildContext context) {
    final palette = Palette.de(commerce);
    return Material(
      color: palette.fonce, borderRadius: BorderRadius.circular(20), clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: toucher, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 36, child: Papier(commerce)),
        const ColoredBox(color: Couleurs.orange, child: SizedBox(height: 8)),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 172),
          child: Padding(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
            Text('La règle de ${commerce['name']}', style: TextStyle(color: palette.clair, fontSize: 13)),
            Text(souder(regle ?? 'Pas encore de règle de fidélité'), style: titre(17, poids: FontWeight.w700, couleur: Colors.white)),
            Text('Pour cette boutique, vous êtes le client n° $numero.', style: TextStyle(color: palette.clair, fontSize: 13)),
          ])),
        ),
      ])),
    );
  }
}

/// Les cartes rangées l'une sur l'autre, la plus proche du cadeau devant. À la suite, si le texte est grand ou les noms longs.
class PileDeCartes extends StatelessWidget {
  const PileDeCartes(this.cartes, {super.key, required this.toucher, required this.ouvrir});
  final List<Map> cartes;
  final void Function(Map carte) toucher;
  final void Function(Map cadeau) ouvrir;

  static double _avance(Map c) {
    if ((c['rewards'] as List).isNotEmpty) return 2;
    final p = (c['programs'] as List).firstOrNull;
    return p == null ? -1 : (p['value'] as num) / max(1, p['next'] as num);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, limites) {
        final triees = [...cartes]..sort((a, b) => _avance(a).compareTo(_avance(b)));
        final empilees = cartes.length > 1 && limites.maxWidth >= 320 && MediaQuery.textScalerOf(context).scale(10) <= 11 && cartes.every((c) => (c['merchant']['name'] as String).length <= 18);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, c) in triees.indexed)
            _place(empilees && i < triees.length - 1, i, triees.length, Hero(
              tag: 'carte-${c['merchant']['id']}',
              child: Carte(
                commerce: c['merchant'], programme: (c['programs'] as List).firstOrNull, cadeau: (c['rewards'] as List).firstOrNull,
                toucher: () => toucher(c), ouvrir: () => ouvrir(c['rewards'][0]),
              ),
            ), empilees),
        ]);
      });

  Widget _place(bool cachee, int i, int n, Widget carte, bool empilees) {
    final posee = Montee(rang: i, child: carte);
    if (cachee) return SizedBox(height: 98, child: OverflowBox(alignment: Alignment.topCenter, minHeight: 0, maxHeight: 600, child: posee));
    return Padding(padding: EdgeInsets.only(bottom: empilees || i == n - 1 ? 0 : 14), child: posee);
  }
}
