/// Les mouvements de l'application. Chacun répond à un geste ou à un gain, et s'efface si le téléphone demande moins d'animations.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import 'marque.dart';
import 'papier.dart';

const pose = Cubic(.2, .8, .2, 1), ressort = Cubic(.34, 1.56, .64, 1), souple = Cubic(.4, 0, .2, 1);
/// Android coupe les animations, iOS demande de les réduire : deux réglages différents.
bool calme(BuildContext context) => MediaQuery.disableAnimationsOf(context) || View.of(context).platformDispatcher.accessibilityFeatures.reduceMotion;
Duration duree(BuildContext context, int ms) => calme(context) ? Duration.zero : Duration(milliseconds: ms);

/// Une carte qui monte se poser sur la pile, l'une après l'autre. Une seule fois par ouverture.
class Montee extends StatelessWidget {
  const Montee({super.key, required this.rang, required this.child});
  final int rang;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (calme(context)) return child;
    final attente = min(rang, 6) * 70, total = 520 + attente;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1), duration: Duration(milliseconds: total), curve: Interval(attente / total, 1, curve: pose),
      builder: (_, t, enfant) => Transform.translate(offset: Offset(0, (1 - t) * 260), child: enfant),
      child: child,
    );
  }
}

/// S'enfonce un peu sous le doigt.
class Appui extends StatefulWidget {
  const Appui({super.key, required this.child});
  final Widget child;
  @override
  State<Appui> createState() => _AppuiState();
}

class _AppuiState extends State<Appui> {
  bool _bas = false;
  void _changer(bool bas) { if (mounted && _bas != bas) setState(() => _bas = bas); }
  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _changer(true), onPointerUp: (_) => _changer(false), onPointerCancel: (_) => _changer(false),
        child: AnimatedScale(scale: _bas ? .975 : 1, duration: duree(context, 140), curve: souple, child: widget.child),
      );
}

/// Deux faces, comme une vraie carte.
class Retournable extends StatefulWidget {
  const Retournable({super.key, required this.recto, required this.verso});
  final Widget Function(VoidCallback retourner) recto, verso;
  @override
  State<Retournable> createState() => _RetournableState();
}

class _RetournableState extends State<Retournable> {
  bool _dos = false;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: _dos ? 1 : 0), duration: duree(context, 480), curve: souple,
        builder: (context, t, _) {
          final arriere = t > .5;
          void retourner() => setState(() => _dos = !_dos);
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()..setEntry(3, 2, .0012)..rotateY(pi * t),
            child: arriere ? Transform(alignment: Alignment.center, transform: Matrix4.rotationY(pi), child: widget.verso(retourner)) : widget.recto(retourner),
          );
        },
      );
}

/// Le paquet s'ouvre : le nœud se défait, le ruban glisse, le papier s'écarte. Un geste, 1,5 seconde, jamais en boucle.
class Deballage extends StatefulWidget {
  const Deballage({super.key, required this.commerce, required this.contenu});
  final Map commerce;
  final Widget contenu;
  @override
  State<Deballage> createState() => _DeballageState();
}

class _DeballageState extends State<Deballage> with SingleTickerProviderStateMixin {
  late final _temps = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (calme(context)) _temps.value = 1;
  }

  @override
  void dispose() {
    _temps.dispose();
    super.dispose();
  }

  double _de(double debut, double fin, Curve courbe) => courbe.transform(((_temps.value - debut) / (fin - debut)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final palette = Palette.de(widget.commerce);
    return AnimatedBuilder(
      animation: _temps,
      builder: (context, _) {
        final noue = 1 - _de(0, .22, Curves.easeInCubic), glisse = _de(.16, .46, Curves.easeInCubic), ecart = _de(.4, 1, Curves.easeInOutCubic);
        return Stack(fit: StackFit.expand, children: [
          // Masqué aux lecteurs d'écran tant que le paquet est fermé.
          ExcludeSemantics(excluding: _temps.value == 0, child: widget.contenu),
          if (_temps.value < 1)
            Semantics(
              button: true, label: 'Ouvrir mon cadeau',
              child: GestureDetector(
                onTap: () => _temps.isAnimating ? _temps.value = 1 : _temps.forward(), // un second toucher passe l'animation
                child: LayoutBuilder(builder: (_, place) {
                  final l = place.maxWidth, h = place.maxHeight;
                  Widget moitie(double sens) => Positioned(
                        left: sens < 0 ? 0 : l / 2, top: 0, width: l / 2, height: h,
                        child: Transform.translate(
                          offset: Offset(sens * ecart * (l / 2 + 20), 0),
                          child: ClipRect(child: OverflowBox(
                            alignment: sens < 0 ? Alignment.centerLeft : Alignment.centerRight, maxWidth: l, minWidth: l,
                            child: Papier(widget.commerce, echelle: 1.7, child: const SizedBox.expand()),
                          )),
                        ),
                      );
                  return Stack(clipBehavior: Clip.hardEdge, children: [
                    moitie(-1), moitie(1),
                    Positioned(left: l / 2 - 14, width: 28, top: 0, height: h, child: Transform.translate(offset: Offset(0, glisse * h * 1.1), child: const ColoredBox(color: Couleurs.orange))),
                    Positioned(top: h * .42 - 14, height: 28, left: 0, width: l, child: Transform.translate(offset: Offset(glisse * l * 1.1, 0), child: const ColoredBox(color: Couleurs.orange))),
                    Positioned(left: l / 2 - 110, top: h * .42 - 64, child: Noeud(palette.fonce, taille: 220, noue: noue)),
                    if (_temps.value == 0)
                      Positioned(left: 24, right: 24, bottom: 48 + MediaQuery.paddingOf(context).bottom, child: Center(child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
                        decoration: const ShapeDecoration(color: Couleurs.surOrange, shape: StadiumBorder()),
                        child: const ExcludeSemantics(child: Text('Touchez pour ouvrir', textAlign: TextAlign.center, style: TextStyle(color: Couleurs.sable, fontSize: 16, fontWeight: FontWeight.w600))),
                      ))),
                  ]);
                }),
              ),
            ),
        ]);
      },
    );
  }
}
