import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../coeur/api.dart';
import '../interface/communs.dart';
import '../interface/marque.dart';
import '../interface/mouvement.dart';
import '../interface/papier.dart';

class Connexion extends StatefulWidget {
  const Connexion({super.key});
  @override
  State<Connexion> createState() => _ConnexionState();
}

class _ConnexionState extends State<Connexion> {
  static const _sousLeChamp = EdgeInsets.fromLTRB(20, 20, 20, 110); // le bouton reste visible au-dessus du clavier
  final _numero = TextEditingController(), _code = TextEditingController();
  bool _envoye = false;
  Timer? _minuterie;
  int _attente = 0; // secondes avant de pouvoir redemander un SMS

  Future<void> _demander() async {
    await context.getInheritedWidgetOfExactType<Kado>()!.notifier!.api.appeler('POST', '/auth/code', {'phone': _numero.text});
    if (!mounted) return;
    setState(() { _envoye = true; _attente = 45; });
    _minuterie?.cancel();
    _minuterie = Timer.periodic(const Duration(seconds: 1), (m) {
      setState(() => _attente--);
      if (_attente <= 0) m.cancel();
    });
  }

  @override
  void dispose() {
    _minuterie?.cancel();
    _numero.dispose();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = Kado.de(context);
    final texte = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 18, children: [
                const Align(alignment: Alignment.centerLeft, child: Logo(taille: 40)),
                if (!_envoye && MediaQuery.viewInsetsOf(context).bottom == 0 && MediaQuery.sizeOf(context).height >= 700 && place(context) >= 320) ...[
                  const _Bouquet(),
                  Text('Vos cartes de fidélité, au même endroit', style: titre(26, couleur: Couleurs.encre)),
                ] else const SizedBox(height: 4),
                Text(_envoye ? 'Entrez le code reçu par SMS' : 'Votre numéro de téléphone', style: _envoye ? texte.headlineMedium : texte.titleMedium),
                Text(_envoye ? 'Envoyé au ${_numero.text}.' : 'Nous vous envoyons un code par SMS. Pas de mot de passe à retenir.', style: const TextStyle(color: Couleurs.gris)),
                if (_envoye)
                  TextField(
                    key: const ValueKey('code'), scrollPadding: _sousLeChamp, controller: _code, autofocus: true, maxLength: 6, keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly], autofillHints: const [AutofillHints.oneTimeCode],
                    style: titre(24).copyWith(letterSpacing: 6), decoration: const InputDecoration(labelText: 'Code à 6 chiffres', counterText: ''),
                  )
                else
                  TextField(
                    key: const ValueKey('numero'), scrollPadding: _sousLeChamp, controller: _numero, keyboardType: TextInputType.phone, autofillHints: const [AutofillHints.telephoneNumber],
                    decoration: const InputDecoration(labelText: 'Numéro', hintText: '6 91 23 45 67'),
                  ),
                if (_envoye) ...[
                  Bouton('Me connecter', action: () => session.connecter(_numero.text, _code.text)),
                  TextButton(
                    style: TextButton.styleFrom(minimumSize: const Size(64, 48)), onPressed: _attente > 0 ? null : () async {
                      try {
                        await _demander();
                        if (context.mounted) annoncer(context, 'Un nouveau code est parti.');
                      } on ErreurKado catch (e) {
                        if (context.mounted) annoncer(context, e.message);
                      }
                    },
                    child: Text(_attente > 0 ? 'Rien reçu ? Nouveau code dans $_attente s' : 'Recevoir un nouveau code', textAlign: TextAlign.center),
                  ),
                  Bouton('Modifier le numéro', genre: Genre.second, action: () => setState(() { _envoye = false; _code.clear(); })),
                ] else ...[
                  Bouton('Recevoir le code', action: _demander),
                  const Text(
                    'En continuant, vous créez un compte si vous n’en avez pas. Les boutiques ne voient ni votre nom ni votre numéro, sauf si vous le décidez.',
                    style: TextStyle(color: Couleurs.gris, fontSize: 13),
                  ),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Quatre papiers de commerces, noués ensemble. Ils s'ouvrent en éventail à l'arrivée.
class _Bouquet extends StatelessWidget {
  const _Bouquet();
  static const _papiers = [('restaurant', '#8A2B20', -.3), ('supermarché', '#016146', -.1), ('boissons', '#B8480F', .1), ('coiffure', '#7B2D5F', .3)];
  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: SizedBox(height: 210, child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1), duration: duree(context, 900), curve: ressort,
        builder: (_, t, _) => Stack(alignment: Alignment.bottomCenter, children: [
          for (final (metier, couleur, angle) in _papiers)
            Positioned(bottom: 26, child: Transform.rotate(angle: angle * t * pi / 1.6, alignment: Alignment.bottomCenter, child: ClipRRect(
              borderRadius: BorderRadius.circular(14), child: SizedBox(width: 92, height: 150, child: Papier({'sector': metier, 'color': couleur}))))),
          const Positioned(bottom: 0, child: Noeud(Couleurs.surOrange, taille: 116)),
        ]),
      )));
}
