/// Le plan des boutiques, dessiné par le téléphone. Vraies positions, distances vraies, aucune rue inventée :
/// il situe, « Y aller » guide. Aucun service extérieur n'apprend où se trouve le client.
library;

import 'dart:math';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../coeur/rappels.dart' show distance, ecrireDistance;
import '../coeur/systeme.dart' show Point;
import 'communs.dart';
import 'marque.dart';
import 'mouvement.dart';
import 'papier.dart';

/// Ce que montre le plan : un milieu, et combien de points d'écran vaut un kilomètre.
class Vue {
  const Vue(this.latitude, this.longitude, this.echelle);
  final double latitude, longitude, echelle;
  static const _kmParDegre = 110.9;
  double get _est => _kmParDegre * cos(latitude * pi / 180);

  Offset placer(num la, num lo, Size t) => Offset(t.width / 2 + (lo - longitude) * _est * echelle, t.height / 2 - (la - latitude) * _kmParDegre * echelle);
  Vue glisser(Offset d) => Vue(latitude + d.dy / echelle / _kmParDegre, longitude - d.dx / echelle / _est, echelle);
  Vue zoomer(double k) => Vue(latitude, longitude, (echelle * k).clamp(8.0, 1200.0));
  Vue vers(num la, num lo, double k) => Vue(la.toDouble(), lo.toDouble(), (echelle * k).clamp(8.0, 1200.0));

  /// Le client au milieu et ses boutiques les plus proches autour. Sans position, toutes les boutiques.
  factory Vue.cadrer(List<Map> magasins, Point? ici, Size t) {
    if (magasins.isEmpty) return const Vue(3.866, 11.517, 40);
    final las = [for (final m in magasins) (m['latitude'] as num).toDouble()], los = [for (final m in magasins) (m['longitude'] as num).toDouble()];
    final rayon = min(t.width, t.height) / 2 - 34;
    if (ici != null) {
      final metres = [for (final m in magasins) distance(ici.latitude, ici.longitude, m['latitude'], m['longitude'])]..sort();
      return Vue(ici.latitude, ici.longitude, (rayon / (metres[min(4, metres.length - 1)] / 1000)).clamp(8.0, 400.0));
    }
    final v = Vue((las.reduce(min) + las.reduce(max)) / 2, (los.reduce(min) + los.reduce(max)) / 2, 1);
    final large = (los.reduce(max) - los.reduce(min)) * v._est, haut = (las.reduce(max) - las.reduce(min)) * _kmParDegre;
    final echelle = min((t.width - 90) / max(large, .2), (t.height - 142) / max(haut, .2)).clamp(8.0, 400.0);
    return Vue(v.latitude - 21 / echelle / _kmParDegre, v.longitude, echelle); // le bas reste libre pour « Autour de moi »
  }
}

class _TweenVue extends Tween<Vue> {
  _TweenVue({super.end});
  @override
  Vue lerp(double t) => Vue(
        begin!.latitude + (end!.latitude - begin!.latitude) * t, begin!.longitude + (end!.longitude - begin!.longitude) * t,
        begin!.echelle * pow(end!.echelle / begin!.echelle, t),
      );
}

class Plan extends StatefulWidget {
  const Plan(this.boutiques, {super.key, required this.ici, required this.ajoutees, required this.ouvrir, required this.resume, this.localiser, this.agrandir, this.plein = false});
  final List<Map> boutiques;
  final Point? ici;
  final Set<String> ajoutees;
  final void Function(Map boutique) ouvrir;
  final String Function(Map boutique) resume;
  final Future<void> Function()? localiser;
  final VoidCallback? agrandir;
  final bool plein; // tout l'écran : un doigt glisse, deux doigts zooment
  @override
  State<Plan> createState() => _PlanState();
}

class _PlanState extends State<Plan> {
  Vue? _vue, _depart;
  Map? _choisie;
  bool _aLaMain = false, _cherche = false;

  List<({Map b, Map m})> get _reperes => [for (final b in widget.boutiques) for (final m in b['stores']) if (m['latitude'] != null) (b: b, m: m)];

  @override
  void didUpdateWidget(Plan ancien) {
    super.didUpdateWidget(ancien);
    if (ancien.ici != widget.ici || ancien.boutiques.length != widget.boutiques.length) _vue = null; // recadrer
    if (_choisie != null && !widget.boutiques.any((b) => b['id'] == _choisie!['id'])) _choisie = null;
  }

  void _voir(Vue v, {bool main = false}) => setState(() { _vue = v; _aLaMain = main; });

  /// Un groupe s'ouvre en zoomant. Au même endroit, on le montre en liste.
  void _groupe(List<({Map b, Map m})> g) {
    final la = g.map((r) => (r.m['latitude'] as num)).reduce((a, b) => a + b) / g.length, lo = g.map((r) => (r.m['longitude'] as num)).reduce((a, b) => a + b) / g.length;
    final etendue = g.map((r) => distance(la, lo, r.m['latitude'], r.m['longitude'])).reduce(max);
    if (etendue > 25 && _vue!.echelle < 1100) return _voir(_vue!.vers(la, lo, 2.4));
    Feuille.montrer<void>(context, (feuille) => Feuille(enfants: [
          Text('${g.length} boutiques ici', style: Theme.of(context).textTheme.titleLarge),
          for (final r in g) Rangee(debut: Vignette(r.b, taille: 44), titre: r.b['name'], sous: r.m['address'], toucher: () { Navigator.pop(feuille); widget.ouvrir(r.b); }),
        ]));
  }

  @override
  Widget build(BuildContext context) {
    final reperes = _reperes;
    if (reperes.isEmpty) return const SizedBox.shrink(); // rien à situer : la liste suffit
    final plan = LayoutBuilder(builder: (context, limites) {
      final t = limites.biggest;
      final vue = _vue ??= Vue.cadrer([for (final r in reperes) r.m], widget.ici, t);
      return Semantics(
        container: true, label: 'Plan de ${reperes.length} magasin${reperes.length > 1 ? 's' : ''}. ${widget.plein ? '' : 'La liste est dessous.'}',
        child: GestureDetector(
          onTap: _choisie == null ? null : () => setState(() => _choisie = null),
          onScaleStart: widget.plein ? (_) => _depart = _vue : null,
          onScaleUpdate: widget.plein ? (d) => _voir(Vue(_vue!.latitude, _vue!.longitude, _depart!.echelle).zoomer(d.scale).glisser(d.focalPointDelta), main: true) : null,
          child: TweenAnimationBuilder<Vue>(
            tween: _TweenVue(end: vue), duration: _aLaMain ? Duration.zero : duree(context, 420), curve: pose,
            builder: (context, v, _) => _dessin(context, v, t, reperes),
          ),
        ),
      );
    });
    final hauteur = MediaQuery.sizeOf(context).height;
    return widget.plein
        ? ColoredBox(color: Couleurs.menthe, child: ClipRect(child: plan))
        : ClipRRect(borderRadius: BorderRadius.circular(24), child: ColoredBox(color: Couleurs.menthe, child: SizedBox(height: hauteur < 500 ? 200 : reperes.length < 3 ? 200 : 272, child: plan)));
  }

  Widget _dessin(BuildContext context, Vue v, Size t, List<({Map b, Map m})> reperes) {
    final groupes = <({Offset ou, List<({Map b, Map m})> qui})>[];
    for (final r in reperes) {
      final ou = v.placer(r.m['latitude'], r.m['longitude'], t);
      if (ou.dx < -30 || ou.dy < -30 || ou.dx > t.width + 30 || ou.dy > t.height + 30) continue;
      final proche = groupes.where((g) => (g.ou - ou).distance < 38).firstOrNull;
      proche == null ? groupes.add((ou: ou, qui: [r])) : proche.qui.add(r);
    }
    final ici = widget.ici == null ? null : v.placer(widget.ici!.latitude, widget.ici!.longitude, t);
    bool estChoisie(List<({Map b, Map m})> g) => _choisie != null && g.any((r) => r.b['id'] == _choisie!['id']);
    return Stack(clipBehavior: Clip.hardEdge, children: [
      Positioned.fill(child: TweenAnimationBuilder<double>(
        key: ValueKey(widget.ici), tween: Tween(begin: 0, end: 1), duration: duree(context, 700), curve: Curves.easeOutCubic,
        builder: (context, onde, _) => CustomPaint(painter: _Fond(v, ici, onde, [for (final g in groupes) (ou: g.ou, nom: g.qui.length == 1 ? '${g.qui[0].m['address'] ?? ''}' : '')])),
      )),
      for (final g in groupes)
        Positioned(
          key: ValueKey(g.qui.first.m['id']), left: g.ou.dx - 32, top: g.ou.dy - 32, width: 64, height: 64,
          child: Semantics(
            button: true, label: g.qui.length > 1 ? '${g.qui.length} boutiques proches' : '${g.qui[0].b['name']}, ${g.qui[0].m['address'] ?? ''}',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => g.qui.length > 1 ? _groupe(g.qui) : setState(() => _choisie = g.qui[0].b),
              child: Center(child: AnimatedScale(scale: estChoisie(g.qui) ? 1.28 : 1, duration: duree(context, 260), curve: ressort, child: _Repere(g.qui, estChoisie(g.qui), widget.ajoutees.contains(g.qui[0].b['id'])))),
            ),
          ),
        ),
      if (widget.agrandir != null) Positioned(right: 10, top: 10, child: _rond(Icons.open_in_full, 'Agrandir le plan', widget.agrandir!)),
      if (widget.plein) Positioned(right: 10, top: 10, child: Column(spacing: 10, children: [
        _rond(Icons.add, 'Zoomer', () => _voir(v.zoomer(1.7))), _rond(Icons.remove, 'Dézoomer', () => _voir(v.zoomer(1 / 1.7))),
        _rond(Icons.center_focus_strong_outlined, 'Tout voir', () => _voir(Vue.cadrer([for (final r in reperes) r.m], widget.ici, t))),
      ])),
      if (widget.localiser != null && _choisie == null)
        Positioned(right: 10, bottom: 10, child: Semantics(button: true, label: _cherche ? 'Recherche de votre position' : 'Autour de moi', excludeSemantics: true, onTap: _cherche ? null : _chercher, child: Material(
          color: Couleurs.vert, shape: const StadiumBorder(), clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _cherche ? null : _chercher,
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11), child: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
              _cherche ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.my_location, size: 20, color: Colors.white),
              if (widget.ici == null) const Text('Autour de moi', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
            ])),
          ),
        ))),
      Positioned(left: 8, right: 8, bottom: 8 + (widget.plein ? MediaQuery.paddingOf(context).bottom : 0), child: AnimatedSwitcher(
        duration: duree(context, 240), switchInCurve: pose,
        transitionBuilder: (enfant, a) => SlideTransition(position: Tween(begin: const Offset(0, .4), end: Offset.zero).animate(a), child: FadeTransition(opacity: a, child: enfant)),
        child: _choisie == null ? const SizedBox.shrink() : _fiche(_choisie!),
      )),
    ]);
  }

  Future<void> _chercher() async {
    setState(() => _cherche = true);
    try {
      await widget.localiser!();
    } finally {
      if (mounted) setState(() => _cherche = false);
    }
  }

  Widget _rond(IconData icone, String nom, VoidCallback action) => IconButton.filled(
        style: IconButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Couleurs.encre, minimumSize: const Size.square(44)), tooltip: nom, onPressed: action, icon: Icon(icone, size: 20));

  Widget _fiche(Map b) {
    final metres = widget.ici == null ? null : [for (final m in b['stores']) if (m['latitude'] != null) distance(widget.ici!.latitude, widget.ici!.longitude, m['latitude'], m['longitude'])].reduce(min);
    return Center(key: ValueKey(b['id']), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: Semantics(button: true, child: Material(
      color: Colors.white, borderRadius: BorderRadius.circular(18), clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: () => widget.ouvrir(b), child: Padding(padding: const EdgeInsets.all(10), child: Row(spacing: 12, children: [
        Vignette(b, taille: 52),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(b['name'], style: titre(15, poids: FontWeight.w700)),
          if (metres != null) Text('À ${ecrireDistance(metres)}', style: const TextStyle(color: Couleurs.gris, fontSize: 13)),
          if (place(context) >= 300) Text(widget.resume(b), style: TextStyle(color: Palette.de(b).fonce, fontSize: 13, fontWeight: FontWeight.w600)),
        ])),
        const Icon(Icons.chevron_right),
      ]))),
    ))));
  }
}

class _Repere extends StatelessWidget {
  const _Repere(this.qui, this.choisi, this.ajoutee);
  final List<({Map b, Map m})> qui;
  final bool choisi, ajoutee;
  @override
  Widget build(BuildContext context) => SizedBox.square(dimension: 46, child: Stack(clipBehavior: Clip.none, children: [
        DecoratedBox(
          decoration: BoxDecoration(color: choisi ? Couleurs.orange : Colors.white, shape: BoxShape.circle, boxShadow: const [BoxShadow(color: Color(0x33012B1F), blurRadius: 6, offset: Offset(0, 2))]),
          child: Padding(padding: const EdgeInsets.all(3), child: qui.length == 1
              ? Vignette(qui[0].b, taille: 40, ronde: true)
              : CircleAvatar(radius: 20, backgroundColor: Couleurs.vert, child: MediaQuery.withNoTextScaling(child: Text('${qui.length}', style: titre(16, couleur: Colors.white))))),
        ),
        if (qui.length == 1 && ajoutee) const Positioned(right: -3, bottom: -1, child: CircleAvatar(radius: 9, backgroundColor: Colors.white, child: Icon(Icons.check_circle, size: 16, color: Couleurs.vertActif))),
      ]));
}

class _Fond extends CustomPainter {
  const _Fond(this.vue, this.ici, this.onde, this.lieux);
  final Vue vue;
  final Offset? ici;
  final double onde;
  final List<({Offset ou, String nom})> lieux;

  // Les mêmes mots reviennent à chaque image pendant qu'on déplace le plan.
  static final _mots = <(String, Color), TextPainter>{};
  TextPainter _mot(String t, Color c) => _mots[(t, c)] ??=
      TextPainter(text: TextSpan(text: t, style: TextStyle(fontFamily: 'Poppins', fontSize: 12, fontWeight: FontWeight.w500, color: c)), textDirection: TextDirection.ltr)..layout();

  @override
  void paint(Canvas c, Size t) {
    final pris = [for (final l in lieux) Rect.fromCircle(center: l.ou, radius: 23)];
    if (ici != null) {
      final anneaux = [for (final m in const [250, 500, 1000, 2000, 5000, 10000]) if (vue.echelle * m / 1000 case final r when r > 34 && r < t.longestSide * .75) (m: m, r: r)];
      for (final a in anneaux.reversed) {
        c.drawCircle(ici!, a.r * onde, Paint()..color = Couleurs.vert.withValues(alpha: .055));
      }
      final trait = Paint()..color = Couleurs.vertActif.withValues(alpha: .55 * onde)..style = PaintingStyle.stroke..strokeWidth = 1.2;
      for (final a in anneaux) {
        final n = (a.r * 2 * pi / 8).round();
        final cercle = Rect.fromCircle(center: ici!, radius: a.r * onde), pointille = Path();
        for (var i = 0; i < n; i++) {
          pointille.addArc(cercle, i * 2 * pi / n, pi / n * .8);
        }
        c.drawPath(pointille, trait);
        final mot = _mot(a.m < 1000 ? '${a.m} m' : '${a.m ~/ 1000} km', Couleurs.vert);
        // Sur l'anneau, là où aucun repère ne gêne.
        for (final angle in const [-pi / 4, -3 * pi / 4, pi / 4, 3 * pi / 4, -pi / 2]) {
          final cadre = Rect.fromCenter(center: ici! + Offset.fromDirection(angle, a.r), width: mot.width + 6, height: mot.height);
          if ((Offset.zero & t).deflate(4).contains(cadre.topLeft) && (Offset.zero & t).deflate(4).contains(cadre.bottomRight) && !pris.any((p) => p.overlaps(cadre))) {
            if (onde == 1) { c.drawRect(cadre, Paint()..color = const Color(0xFFDDEDE3)); mot.paint(c, cadre.topLeft + const Offset(3, 0)); }
            pris.add(cadre);
            break;
          }
        }
      }
      c..drawCircle(ici!, 11, Paint()..color = Colors.white)..drawCircle(ici!, 7, Paint()..color = Couleurs.vertActif);
    }
    for (final l in lieux) {
      if (l.nom.isEmpty) continue;
      final mot = _mot(l.nom, const Color(0xFF44534C));
      for (final dy in [26.0, -26.0 - mot.height]) {
        final cadre = Rect.fromLTWH(l.ou.dx - mot.width / 2, l.ou.dy + dy, mot.width, mot.height);
        if (cadre.left < 4 || cadre.right > t.width - 4 || cadre.top < 2 || cadre.bottom > t.height - 2 || pris.any((p) => p.overlaps(cadre))) continue;
        mot.paint(c, cadre.topLeft);
        pris.add(cadre);
        break;
      }
    }
  }

  @override
  bool shouldRepaint(_Fond a) => a.ici != ici || a.onde != onde || a.vue.echelle != vue.echelle || !listEquals(a.lieux, lieux);
}
