import 'dart:async';
import 'dart:math';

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

/// Largeur de l'écran, ramenée à un texte de taille normale. Sous 300, deux textes côte à côte ne tiennent plus.
double place(BuildContext context) => MediaQuery.sizeOf(context).width / MediaQuery.textScalerOf(context).scale(1);

/// Marges d'une page : rien ne passe sous les boutons du téléphone ni sous l'encoche, et les lignes restent lisibles sur une tablette.
EdgeInsets marges(BuildContext context, {double cote = 16, double haut = 16, double bas = 24}) {
  final systeme = MediaQuery.paddingOf(context);
  final centre = max(cote, (MediaQuery.sizeOf(context).width - 640) / 2);
  return EdgeInsets.fromLTRB(max(centre, systeme.left + cote), haut, max(centre, systeme.right + cote), bas + systeme.bottom);
}

/// Le champ d'une liste à choix. Avec [isDense] à faux, sa hauteur suit le texte agrandi.
InputDecoration champChoix(String nom) => InputDecoration(labelText: nom, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4));

/// Titre de page, jamais coupé : il passe à la ligne, puis rétrécit s'il dépasse encore la hauteur de la barre.
class Titre extends StatelessWidget {
  const Titre(this.texte, {super.key});
  final String texte;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, limites) => ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: kToolbarHeight), // la barre de Flutter laisse au titre une hauteur illimitée, puis coupe
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Container(
              constraints: BoxConstraints(maxWidth: limites.maxWidth), padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(texte, softWrap: true, overflow: TextOverflow.visible),
            ),
          ),
        ),
      );
}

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
  Timer? _lent;

  @override
  void dispose() {
    _lent?.cancel();
    super.dispose();
  }

  Future<void> _agir() async {
    setState(() => _occupe = true);
    _lent = Timer(const Duration(seconds: 5), () { if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) annoncer(context, 'Kado se réveille. Cela peut prendre une minute.'); });
    try {
      await widget.action!();
    } on ErreurKado catch (e) {
      if (mounted) annoncer(context, e.message);
    } finally {
      _lent?.cancel();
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
  Widget build(BuildContext context) {
    final dessous = fin != null && fin is! Icon && place(context) < 300; // sinon le texte de droite écrase celui de gauche
    return ListTile(
      contentPadding: EdgeInsets.zero,
      minVerticalPadding: 2,
      minTileHeight: 44,
      leading: debut,
      title: Text(souder(titre), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
      subtitle: sous == null && !dessous
          ? null
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (sous != null) Text(souder(sous!), style: const TextStyle(color: Couleurs.gris, fontSize: 13)),
              if (dessous) fin!,
            ]),
      trailing: dessous ? null : fin ?? (toucher == null ? null : const Icon(Icons.chevron_right)),
      onTap: toucher,
    );
  }
}

/// Un message bref qui répond à un geste, avec le nom de ce qu'on regarde.
class Feuille extends StatelessWidget {
  const Feuille({super.key, required this.enfants});
  final List<Widget> enfants;
  static Future<T?> montrer<T>(BuildContext context, WidgetBuilder contenu) => showModalBottomSheet<T>(
        context: context, isScrollControlled: true, useSafeArea: true, showDragHandle: true, backgroundColor: Colors.white,
        constraints: const BoxConstraints(maxWidth: 560), builder: contenu,
      );
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.paddingOf(context).bottom + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, spacing: 14, children: enfants),
      );
}

/// Toujours sur fond blanc, avec sa marge et entier à l'écran, même téléphone couché : sinon les lecteurs peinent.
class Qr extends StatelessWidget {
  const Qr(this.contenu, {super.key, required this.sens});
  final String contenu, sens;
  @override
  Widget build(BuildContext context) {
    final ecran = MediaQueryData.fromView(View.of(context)); // dans une page, la barre du haut est déjà retirée des marges
    final cote = min(320.0, ecran.size.height - ecran.viewPadding.vertical - kToolbarHeight);
    return Center(
      child: Container(
        constraints: BoxConstraints(maxWidth: cote),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
        child: QrImageView(
          data: contenu, padding: EdgeInsets.all(cote / 16), semanticsLabel: sens, errorCorrectionLevel: QrErrorCorrectLevel.L,
          eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Couleurs.encre),
          dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Couleurs.encre),
        ),
      ),
    );
  }
}

/// Écran éteint ou application derrière une autre : rien ne sert d'interroger le serveur. En écran partagé, on continue.
bool get auPremierPlan => switch (WidgetsBinding.instance.lifecycleState) { AppLifecycleState.hidden || AppLifecycleState.paused || AppLifecycleState.detached => false, _ => true };

/// Charge une adresse, garde la dernière copie pour le hors-ligne, et se tire vers le bas pour actualiser.
class Lecture extends StatefulWidget {
  const Lecture(this.chemin, {super.key, required this.montrer, this.toutes, this.entete, this.pied, this.depart});
  final String chemin;
  final Widget? pied; // reste utilisable même si les données manquent
  final dynamic depart; // ce que l'écran précédent connaît déjà : pas d'attente à l'ouverture
  final Widget? entete; // reste en place pendant que les données se chargent
  final List<Widget> Function(BuildContext context, dynamic donnees, Future<void> Function() recharger) montrer;
  final Duration? toutes;
  @override
  State<Lecture> createState() => _LectureState();
}

class _LectureState extends State<Lecture> {
  late dynamic _donnees = widget.depart;
  DateTime? _date;
  String? _erreur;
  late Timer _minuterie;
  bool _enCours = false, _encore = false;
  late final ValueNotifier<int> _aRelire = context.getInheritedWidgetOfExactType<Kado>()!.notifier!.aRelire;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _charger());
    _aRelire.addListener(_charger);
    _surveiller();
  }

  @override
  void didUpdateWidget(Lecture ancien) {
    super.didUpdateWidget(ancien);
    if (ancien.toutes == widget.toutes) return;
    _minuterie.cancel();
    _surveiller();
  }

  void _surveiller() {
    // Sinon, on n'insiste que si l'écran montre une vieille copie ou une erreur : le bandeau disparaît avec le retour du réseau.
    _minuterie = Timer.periodic(widget.toutes ?? const Duration(seconds: 15), (_) {
      if (!auPremierPlan) return;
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
    // Une seule lecture à la fois : sur un réseau lent, une vieille réponse ne doit pas remplacer une plus récente.
    if (_enCours) { _encore = true; return; }
    _enCours = true;
    final session = context.getInheritedWidgetOfExactType<Kado>()!.notifier!;
    // Le serveur peut dormir : si rien n'arrive en une seconde, on montre la dernière copie en attendant.
    final secours = Timer(const Duration(seconds: 1), () async {
      if (_donnees != null) return;
      final copie = await session.api.copieDe(widget.chemin);
      if (mounted && _enCours && _donnees == null && copie != null) setState(() { _donnees = copie.donnees; _date = copie.date; });
    });
    try {
      final r = await session.api.lireAvecCopie(widget.chemin);
      if (mounted) setState(() { _donnees = r.donnees; _date = r.date; _erreur = null; });
    } on ErreurKado catch (e) {
      if (mounted) setState(() => _erreur = e.message);
    } finally {
      secours.cancel();
      _enCours = false;
    }
    if (_encore) {
      _encore = false;
      await _charger();
    }
  }

  @override
  Widget build(BuildContext context) {
    final attente = _donnees == null && _erreur == null;
    if (attente && widget.entete == null) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _charger,
      child: ListView(padding: marges(context, haut: 8, bas: 32), children: [
        if (widget.entete != null) Padding(padding: const EdgeInsets.only(bottom: 14), child: widget.entete),
        if (_date != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Avis(Icons.cloud_off_outlined, 'Sans réseau. Données du ${quand(_date!.toIso8601String())}.')),
        if (attente) const Center(child: CircularProgressIndicator())
        else if (_donnees == null) Panneau(enfants: [Text(_erreur!), Bouton('Réessayer', genre: Genre.second, action: _charger)])
        else for (final e in widget.montrer(context, _donnees, _charger)) Padding(padding: const EdgeInsets.only(bottom: 14), child: e),
        ?widget.pied,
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
