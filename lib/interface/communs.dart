import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../coeur/api.dart';
import '../coeur/session.dart';
import 'marque.dart';

/// Donne la session à tous les écrans et les redessine quand elle change.
class Kado extends InheritedNotifier<Session> {
  const Kado({super.key, required Session session, required super.child}) : super(notifier: session);
  static Session de(BuildContext context) => context.dependOnInheritedWidgetOfExactType<Kado>()!.notifier!;
}

void annoncer(BuildContext context, String texte) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(texte)));

void ouvrirPage(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

enum Genre { plein, accent, second, danger }

/// Se bloque pendant l'envoi : deux touchers ne font jamais deux envois. Montre l'erreur du serveur telle quelle.
class Bouton extends StatefulWidget {
  const Bouton(this.texte, {super.key, required this.action, this.genre = Genre.plein, this.icone});
  final String texte;
  final FutureOr<void> Function()? action;
  final Genre genre;
  final IconData? icone;
  @override
  State<Bouton> createState() => _BoutonState();
}

class _BoutonState extends State<Bouton> {
  bool _occupe = false;

  Future<void> _agir() async {
    setState(() => _occupe = true);
    try {
      await widget.action!();
    } on ErreurKado catch (e) {
      if (mounted) annoncer(context, e.message);
    } finally {
      if (mounted) setState(() => _occupe = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final action = _occupe || widget.action == null ? null : _agir;
    final contenu = Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
      if (_occupe) const Padding(padding: EdgeInsets.only(right: 10), child: SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)))
      else if (widget.icone != null) Padding(padding: const EdgeInsets.only(right: 10), child: Icon(widget.icone, size: 22)),
      Flexible(child: Text(widget.texte, textAlign: TextAlign.center)),
    ]);
    return switch (widget.genre) {
      Genre.second => OutlinedButton(onPressed: action, child: contenu),
      Genre.danger => FilledButton(style: FilledButton.styleFrom(backgroundColor: Couleurs.rose, foregroundColor: Couleurs.rouge), onPressed: action, child: contenu),
      Genre.accent => FilledButton(style: FilledButton.styleFrom(backgroundColor: Couleurs.orange, foregroundColor: Couleurs.surOrange), onPressed: action, child: contenu),
      Genre.plein => FilledButton(onPressed: action, child: contenu),
    };
  }
}

class Panneau extends StatelessWidget {
  const Panneau({super.key, required this.enfants, this.couleur = Colors.white, this.toucher});
  final List<Widget> enfants;
  final Color couleur;
  final VoidCallback? toucher;
  @override
  Widget build(BuildContext context) => Semantics(
        container: true, // sinon un lecteur d'écran confond deux panneaux voisins
        button: toucher != null,
        child: Material(
          color: couleur,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: toucher,
            child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: enfants)),
          ),
        ),
      );
}

class Rangee extends StatelessWidget {
  const Rangee({super.key, required this.titre, this.sous, this.debut, this.fin, this.toucher});
  final String titre;
  final String? sous;
  final Widget? debut, fin;
  final VoidCallback? toucher;
  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero,
        minVerticalPadding: 2,
        minTileHeight: 44,
        leading: debut,
        title: Text(souder(titre), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
        subtitle: sous == null ? null : Text(souder(sous!), style: const TextStyle(color: Couleurs.gris, fontSize: 13)),
        trailing: fin ?? (toucher == null ? null : const Icon(Icons.chevron_right)),
        onTap: toucher,
      );
}

class Pastille extends StatelessWidget {
  const Pastille(this.commerce, {super.key, this.icone});
  final Map commerce;
  final IconData? icone;
  @override
  Widget build(BuildContext context) => CircleAvatar(
        backgroundColor: Couleurs.lire(commerce['color']),
        foregroundColor: Colors.white,
        child: icone == null ? Text((commerce['name'] as String)[0], style: titre(16)) : Icon(icone, size: 20),
      );
}

/// Toujours sur fond blanc et avec sa marge : sinon les lecteurs peinent.
class Qr extends StatelessWidget {
  const Qr(this.contenu, {super.key, required this.sens});
  final String contenu, sens;
  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
          child: QrImageView(
            data: contenu, padding: const EdgeInsets.all(20), semanticsLabel: sens, errorCorrectionLevel: QrErrorCorrectLevel.L,
            eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Couleurs.encre),
            dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Couleurs.encre),
          ),
        ),
      );
}

/// Charge une adresse, garde la dernière copie pour le hors-ligne, et se tire vers le bas pour actualiser.
class Lecture extends StatefulWidget {
  const Lecture(this.chemin, {super.key, required this.montrer, this.toutes});
  final String chemin;
  final List<Widget> Function(BuildContext context, dynamic donnees, Future<void> Function() recharger) montrer;
  final Duration? toutes;
  @override
  State<Lecture> createState() => _LectureState();
}

class _LectureState extends State<Lecture> {
  dynamic _donnees;
  DateTime? _date;
  String? _erreur;
  late final Timer _minuterie;
  late final ValueNotifier<int> _aRelire = context.getInheritedWidgetOfExactType<Kado>()!.notifier!.aRelire;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _charger());
    _aRelire.addListener(_charger);
    // Sinon, on n'insiste que si l'écran montre une vieille copie ou une erreur : le bandeau disparaît avec le retour du réseau.
    _minuterie = Timer.periodic(widget.toutes ?? const Duration(seconds: 15), (_) {
      if (widget.toutes != null || _date != null || _erreur != null) _charger();
    });
  }

  @override
  void dispose() {
    _minuterie.cancel();
    _aRelire.removeListener(_charger);
    super.dispose();
  }

  Future<void> _charger() async {
    if (!mounted) return;
    final session = context.getInheritedWidgetOfExactType<Kado>()!.notifier!;
    try {
      final r = await session.api.lireAvecCopie(widget.chemin);
      if (mounted) setState(() { _donnees = r.donnees; _date = r.date; _erreur = null; });
    } on ErreurKado catch (e) {
      if (mounted) setState(() => _erreur = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_donnees == null && _erreur == null) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _charger,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        if (_date != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Avis(Icons.cloud_off_outlined, 'Sans réseau. Données du ${quand(_date!.toIso8601String())}.')),
        if (_donnees == null) Panneau(enfants: [Text(_erreur!), Bouton('Réessayer', genre: Genre.second, action: _charger)])
        else for (final e in widget.montrer(context, _donnees, _charger)) Padding(padding: const EdgeInsets.only(bottom: 14), child: e),
      ]),
    );
  }
}

class Avis extends StatelessWidget {
  const Avis(this.icone, this.texte, {super.key, this.toucher});
  final IconData icone;
  final String texte;
  final VoidCallback? toucher;
  @override
  Widget build(BuildContext context) => Panneau(couleur: Couleurs.sable, toucher: toucher, enfants: [
        Row(spacing: 12, children: [
          Icon(icone, color: Couleurs.ambre),
          Expanded(child: Text(souder(texte), style: const TextStyle(color: Couleurs.ambre, fontWeight: FontWeight.w500))),
          if (toucher != null) const Icon(Icons.chevron_right, color: Couleurs.ambre),
        ]),
      ]);
}
