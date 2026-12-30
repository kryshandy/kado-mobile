/// Le papier cadeau de chaque commerce : sa couleur, le motif de son métier, le ruban, le nœud et la progression.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import 'marque.dart';

/// Trois tons tirés de la seule couleur choisie par le commerce. Même un jaune vif reste lisible.
class Palette {
  Palette(Color choisie) {
    final h = HSLColor.fromColor(choisie);
    final l = h.lightness.clamp(.18, .42), s = h.saturation;
    base = h.withLightness(l).toColor();
    fonce = h.withLightness(min(l * .6, .2)).toColor();
    clair = h.withLightness(.87).withSaturation(s == 0 ? 0 : s.clamp(.35, .7)).toColor();
    motif = Color.alphaBlend(clair.withValues(alpha: .72), base);
  }
  Palette.de(Map commerce) : this(Couleurs.lire(commerce['color']));
  late final Color base, fonce, clair, motif;
}

abstract final class Ruban {
  static const clair = Color(0xFFFFC24D), ombre = Color(0xFFC97A00);
}

/// Un motif par métier. Même table dans contrats/marque.json et sur le site.
const papiers = {
  'supermarché': 'vannerie', 'coiffure': 'tresses', 'restaurant': 'braise', 'pharmacie': 'vagues',
  'boissons': 'cabosses', 'boutique': 'pagne', 'autre': 'boucles',
};
String motifDe(Map commerce) => papiers[commerce['sector']] ?? 'boucles';

/// Boucle du logo, posée sur sa pointe. Sert de pétale et de motif.
final _boucle = Path()..moveTo(0, 0)..cubicTo(0, -12, 7, -20, 20, -20)..cubicTo(20, -8, 12, 0, 0, 0)..close();

class PeintrePapier extends CustomPainter {
  const PeintrePapier(this.motif, this.palette, {this.ruban, this.echelle = 1});
  final String motif;
  final double echelle;
  final Palette palette;
  final double? ruban; // distance entre le bord droit et le milieu du ruban vertical

  @override
  void paint(Canvas c, Size cadre) {
    c.save();
    c.clipRect(Offset.zero & cadre);
    c.scale(echelle);
    final t = cadre / echelle;
    c.drawColor(palette.base, BlendMode.src);
    final clair = Paint()..color = palette.motif, fonce = Paint()..color = palette.fonce;
    void ovale(double x, double y, double rx, double ry, double degres, Paint p) {
      c..save()..translate(x, y)..rotate(degres * pi / 180)..drawOval(Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2), p)..restore();
    }

    switch (motif) {
      case 'tresses':
        for (var x = 0.0; x <= t.width + 24; x += 24) {
          c.drawRect(Rect.fromLTWH(x - 1.5, 0, 3, t.height), fonce);
          for (var y = 0.0; y <= t.height + 8; y += 8) {
            ovale(x + 7.4, y, 6, 3.5, 35, clair);
            ovale(x + 16.6, y, 6, 3.5, -35, clair);
          }
        }
      case 'vannerie':
        for (var i = 0; i * 24 < t.width; i++) {
          for (var j = 0; j * 24 < t.height; j++) {
            for (var k = 0; k < 3; k++) {
              c.drawRect((i + j).isEven ? Rect.fromLTWH(i * 24 + 2, j * 24 + 2 + k * 8, 20, 4) : Rect.fromLTWH(i * 24 + 2 + k * 8, j * 24 + 2, 4, 20), (i + j).isEven ? clair : fonce);
            }
          }
        }
      case 'cabosses':
        for (var j = 0; j * 30.6 < t.height + 30; j++) {
          for (var x = j.isOdd ? 0.0 : 16.0; x < t.width + 32; x += 32) {
            c..save()..translate(x, j * 30.6 + 6)..rotate(20 * pi / 180)..scale(1.2);
            c.drawPath(Path()..moveTo(0, -11)..cubicTo(8, -6, 8, 6, 0, 11)..cubicTo(-8, 6, -8, -6, 0, -11)..close(), clair);
            for (final y in const [-5.0, 0.0, 5.0]) {
              c.drawCircle(Offset(0, y), 1.4, fonce);
            }
            c.restore();
          }
        }
      case 'braise':
        final gril = Paint()..color = palette.fonce..strokeWidth = 3;
        for (var x = -t.height; x < t.width; x += 23.8) {
          c.drawLine(Offset(x, t.height), Offset(x + t.height, 0), gril);
        }
        for (var j = 0; j * 28 < t.height + 28; j++) {
          for (var x = j.isOdd ? 0.0 : 17.0; x < t.width + 34; x += 34) {
            ovale(x, j * 28 + 8, 12, 7.5, -20, clair);
            for (final d in const [-4.5, 0.0, 4.5]) {
              c.drawCircle(Offset(x + d, j * 28 + 8 - d * .36), 1.3, fonce);
            }
          }
        }
      case 'vagues':
        final eau = Paint()..color = palette.motif..style = PaintingStyle.stroke..strokeWidth = 2.6;
        for (var j = 0; j * 20 < t.height + 20; j++) {
          final y = j * 20 + 8.0;
          if (j % 3 == 2) {
            for (var x = 12.0; x < t.width + 12; x += 24) {
              c..drawRect(Rect.fromCenter(center: Offset(x, y), width: 12, height: 4), fonce)..drawRect(Rect.fromCenter(center: Offset(x, y), width: 4, height: 12), fonce);
            }
            continue;
          }
          final vague = Path()..moveTo(0, y);
          for (var x = 0.0; x < t.width; x += 24) {
            vague..relativeQuadraticBezierTo(6, -9, 12, 0)..relativeQuadraticBezierTo(6, 9, 12, 0);
          }
          c.drawPath(vague, eau);
        }
      case 'pagne':
        for (var j = 0; j * 18 < t.height + 18; j++) {
          for (var x = j.isOdd ? 0.0 : 18.0; x < t.width + 36; x += 36) {
            Path losange(double r) => Path()..moveTo(x, j * 18 - r)..lineTo(x + r, j * 18.0)..lineTo(x, j * 18 + r)..lineTo(x - r, j * 18.0)..close();
            c..drawPath(losange(15), clair)..drawPath(losange(9), fonce)..drawPath(losange(4), clair);
          }
        }
      default:
        for (var j = 0; j * 26 < t.height + 26; j++) {
          for (var i = 0; i * 26 < t.width + 26; i++) {
            c..save()..translate(i * 26.0 + (j.isOdd ? 13 : 0), j * 26.0 + 4)..rotate((i + j).isEven ? 0 : pi / 2)..drawPath(_boucle, i % 3 == 0 ? fonce : clair)..restore();
          }
        }
    }
    if (ruban != null) {
      final x = t.width - ruban!;
      c..drawRect(Rect.fromLTWH(x - 6, 0, 12, t.height), Paint()..color = Couleurs.orange)..drawRect(Rect.fromLTWH(x + 4, 0, 2, t.height), Paint()..color = Ruban.ombre);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(PeintrePapier a) => a.motif != motif || a.palette.base != palette.base || a.ruban != ruban || a.echelle != echelle;
}

/// Un morceau de papier du commerce, repris dans les listes, le plan et les en-têtes.
class Papier extends StatelessWidget {
  const Papier(this.commerce, {super.key, this.ruban, this.echelle = 1, this.child});
  final Map commerce;
  final double echelle;
  final double? ruban;
  final Widget? child;
  @override
  Widget build(BuildContext context) => RepaintBoundary(child: CustomPaint(isComplex: true, painter: PeintrePapier(motifDe(commerce), Palette.de(commerce), ruban: ruban, echelle: echelle), child: child));
}

class Vignette extends StatelessWidget {
  const Vignette(this.commerce, {super.key, this.taille = 56, this.ronde = false});
  final Map commerce;
  final double taille;
  final bool ronde;
  @override
  Widget build(BuildContext context) => ClipRRect(borderRadius: BorderRadius.circular(ronde ? taille : taille / 4), child: SizedBox.square(dimension: taille, child: Papier(commerce)));
}

/// Le nœud du paquet, dans un cadre de 72 sur 46. [noue] passe de 1 à 0 quand on l'ouvre.
class PeintreNoeud extends CustomPainter {
  const PeintreNoeud(this.contour, {this.noue = 1});
  final Color contour;
  final double noue;

  @override
  void paint(Canvas c, Size t) {
    if (noue <= 0) return;
    c.scale(t.width / 72);
    c.translate(36, 21);
    final aplat = Paint()..color = Couleurs.orange.withValues(alpha: noue);
    final trait = Paint()..color = contour.withValues(alpha: noue)..style = PaintingStyle.stroke..strokeWidth = 1.5..strokeJoin = StrokeJoin.round;
    final pli = Paint()..color = Ruban.ombre.withValues(alpha: noue)..style = PaintingStyle.stroke..strokeWidth = 1.5..strokeCap = StrokeCap.round;
    for (final cote in const [-1.0, 1.0]) {
      final pan = Path()..moveTo(3, 3)..lineTo(19, 15)..lineTo(12, 16)..lineTo(10, 23)..lineTo(-3, 5)..close();
      c..save()..translate(0, (1 - noue) * 8)..scale(cote, 1)..drawPath(pan, aplat)..drawPath(pan, trait)..restore();
    }
    for (final cote in const [-1.0, 1.0]) {
      final anse = Path()..moveTo(0, 0)..cubicTo(9, -16, 30, -19, 32, -7)..cubicTo(34, 8, 15, 12, 0, 0)..close();
      c..save()..scale(cote * noue, noue)..drawPath(anse, aplat)..drawPath(anse, trait)..drawPath(Path()..moveTo(25, -5)..cubicTo(18, -7, 11, -4, 6, -1), pli)..restore();
    }
    final centre = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 13, height: 13), const Radius.circular(3.5));
    c..drawRRect(centre, Paint()..color = Ruban.clair.withValues(alpha: noue))..drawRRect(centre, trait);
  }

  @override
  bool shouldRepaint(PeintreNoeud a) => a.noue != noue || a.contour != contour;
}

class Noeud extends StatelessWidget {
  const Noeud(this.contour, {super.key, this.taille = 72, this.noue = 1});
  final Color contour;
  final double taille, noue;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(taille, taille * 46 / 72), painter: PeintreNoeud(contour, noue: noue));
}

/// Où en est le client : pétales pour les tampons, spirale pour les points, éventail pour les montants.
/// [valeur] peut être décimale : l'animer fait pousser le pétale suivant.
class PeintreProgression extends CustomPainter {
  const PeintreProgression({required this.unite, required this.valeur, required this.sur, required this.palette});
  final String unite;
  final double valeur, sur;
  final Palette palette;

  @override
  void paint(Canvas c, Size t) {
    final r = t.width / 2;
    c.drawCircle(Offset(r, r), r, Paint()..color = palette.base);
    c.translate(r, r);
    c.scale(r / 64);
    c.drawCircle(Offset.zero, 60, Paint()..color = palette.fonce);
    final plein = Paint()..color = Couleurs.orange;
    final vide = Paint()..color = Couleurs.orange..style = PaintingStyle.stroke..strokeJoin = StrokeJoin.round;
    final part = sur <= 0 ? 0.0 : (valeur / sur).clamp(0.0, 1.0);
    if (unite == 'STAMPS' && sur <= 10) {
      final n = max(1, sur.round()), fin = min(1.0, 5.5 / n);
      const e = 1.77;
      for (var i = 0; i < n; i++) {
        final pousse = (valeur - i).clamp(0.0, 1.0);
        c..save()..rotate(2 * pi * i / n)..scale(fin, 1);
        c..save()..rotate(-pi / 4)..scale(e)..drawPath(_boucle, vide..strokeWidth = 1.5 / e);
        if (pousse > 0) c..scale(pousse)..drawPath(_boucle, plein);
        c.restore();
        if (pousse > 0) c.drawLine(const Offset(0, -12), Offset(0, -12 - 28 * pousse), Paint()..color = Ruban.clair..strokeWidth = 1.6..strokeCap = StrokeCap.round);
        c.restore();
      }
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 14, height: 14), const Radius.circular(4)), Paint()..color = Ruban.clair);
    } else if (unite == 'POINTS') {
      Path spirale(double p) {
        final chemin = Path();
        for (var i = 0; i <= 120 * p; i++) {
          final a = i / 120, angle = a * 6 * pi - pi / 2, rayon = 8 + 42 * a;
          i == 0 ? chemin.moveTo(cos(angle) * rayon, sin(angle) * rayon) : chemin.lineTo(cos(angle) * rayon, sin(angle) * rayon);
        }
        return chemin;
      }

      final trait = Paint()..style = PaintingStyle.stroke..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
      c.drawPath(spirale(1), trait..color = palette.clair.withValues(alpha: .3)..strokeWidth = 2);
      if (part > 0) c.drawPath(spirale(part), trait..color = Couleurs.orange..strokeWidth = 8.5);
    } else {
      c.translate(0, 24);
      for (var i = 0; i < 10; i++) {
        final pousse = (part * 10 - i).clamp(0.0, 1.0);
        Path lame(double r1) => Path()..arcTo(Rect.fromCircle(center: Offset.zero, radius: r1), pi + i * pi / 10 + .02, pi / 10 - .04, true)..arcTo(Rect.fromCircle(center: Offset.zero, radius: 14), pi + (i + 1) * pi / 10 - .02, -pi / 10 + .04, false)..close();
        c.drawPath(lame(52), Paint()..color = palette.clair.withValues(alpha: .6)..style = PaintingStyle.stroke..strokeWidth = 1.2);
        if (pousse > 0) c.drawPath(lame(14 + 38 * pousse), Paint()..color = i.isEven ? Couleurs.orange : const Color(0xFFD98A00));
      }
      c.drawCircle(Offset.zero, 8, Paint()..color = Ruban.clair);
    }
  }

  @override
  bool shouldRepaint(PeintreProgression a) => a.valeur != valeur || a.sur != sur || a.palette.base != palette.base || a.unite != unite;
}

/// L'étiquette posée sur le papier, avec son coin coupé et sa marge nue.
class PeintreEtiquette extends CustomPainter {
  const PeintreEtiquette(this.palette);
  final Palette palette;
  @override
  void paint(Canvas c, Size t) {
    final forme = Path()
      ..moveTo(18, 0)..lineTo(t.width - 10, 0)..quadraticBezierTo(t.width, 0, t.width, 10)..lineTo(t.width, t.height - 10)..quadraticBezierTo(t.width, t.height, t.width - 10, t.height)
      ..lineTo(10, t.height)..quadraticBezierTo(0, t.height, 0, t.height - 10)..lineTo(0, 18)..close();
    c.drawPath(forme, Paint()..color = palette.base..style = PaintingStyle.stroke..strokeWidth = 8..strokeJoin = StrokeJoin.round);
    c.drawPath(forme, Paint()..color = palette.fonce);
  }

  @override
  bool shouldRepaint(PeintreEtiquette a) => a.palette.base != palette.base;
}
