import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'coeur/api.dart';
import 'coeur/coffre.dart';
import 'coeur/session.dart';
import 'coeur/systeme.dart';
import 'ecrans/caisse.dart';
import 'ecrans/client.dart';
import 'ecrans/connexion.dart';
import 'interface/communs.dart';
import 'interface/marque.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(Application(session: Session(Api(Coffre()), Systeme())..demarrer()));
}

class Application extends StatefulWidget {
  const Application({super.key, required this.session});
  final Session session;
  @override
  State<Application> createState() => _ApplicationState();
}

class _ApplicationState extends State<Application> with WidgetsBindingObserver {
  final _messages = GlobalKey<ScaffoldMessengerState>();
  final _pages = GlobalKey<NavigatorState>();
  late final Timer _minuterie;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _minuterie = Timer.periodic(const Duration(seconds: 30), (_) => widget.session.synchroniser());
    widget.session.annonces.stream.listen((t) => _messages.currentState?.showSnackBar(SnackBar(content: Text(t))));
    widget.session.addListener(_ouvrirRappel);
    widget.session.veille.ouverture.addListener(_ouvrirRappel);
  }

  /// Notification touchée : on attend que la session soit lue, puis on montre la bonne page.
  void _ouvrirRappel() {
    final ouverture = widget.session.veille.ouverture;
    if (ouverture.value == null || !widget.session.pret || widget.session.moi == null) return;
    final page = pageDeRappel(ouverture.value!);
    ouverture.value = null;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _pages.currentState?.push(MaterialPageRoute<void>(builder: (_) => page)))
      ..scheduleFrame();
  }

  @override
  void dispose() {
    widget.session.removeListener(_ouvrirRappel);
    widget.session.veille.ouverture.removeListener(_ouvrirRappel);
    _minuterie.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.session.moi != null) widget.session.actualiser();
  }

  @override
  Widget build(BuildContext context) => Kado(
        session: widget.session,
        child: MaterialApp(
          title: 'Kado',
          theme: themeKado,
          scaffoldMessengerKey: _messages,
          navigatorKey: _pages,
          debugShowCheckedModeBanner: false,
          locale: const Locale('fr'),
          supportedLocales: const [Locale('fr')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          // Texte agrandi dans les réglages du téléphone : suivi jusqu'au double, moins sur un petit écran pour ne pas casser les mots.
          builder: (context, page) => MediaQuery.withClampedTextScaling(maxScaleFactor: ((MediaQuery.sizeOf(context).shortestSide - 180) / 100).clamp(1, 2), child: page!),
          home: const _Entree(),
        ),
      );
}

class _Entree extends StatefulWidget {
  const _Entree();
  @override
  State<_Entree> createState() => _EntreeState();
}

class _EntreeState extends State<_Entree> {
  bool? _caisse;

  @override
  Widget build(BuildContext context) {
    final session = Kado.de(context);
    if (!session.pret) return const Scaffold(body: Center(child: Logo(taille: 56)));
    if (session.moi == null) {
      _caisse = null;
      return const Connexion();
    }
    // Un employé arrive sur la caisse, un client sur ses cartes. Le bouton en haut fait passer de l'un à l'autre.
    final enCaisse = session.emploi != null && (_caisse ?? true);
    void changer() => setState(() => _caisse = !enCaisse);
    return enCaisse ? Caisse(key: ValueKey(session.emploi!['merchantId']), versCartes: changer) : Client(versCaisse: session.emploi == null ? null : changer);
  }
}
