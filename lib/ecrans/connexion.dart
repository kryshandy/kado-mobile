import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../interface/communs.dart';
import '../interface/marque.dart';

class Connexion extends StatefulWidget {
  const Connexion({super.key});
  @override
  State<Connexion> createState() => _ConnexionState();
}

class _ConnexionState extends State<Connexion> {
  final _numero = TextEditingController(), _code = TextEditingController();
  bool _envoye = false;

  @override
  void dispose() {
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
                const SizedBox(height: 4),
                Text(_envoye ? 'Entrez le code reçu par SMS' : 'Votre numéro de téléphone', style: texte.headlineMedium),
                Text(_envoye ? 'Envoyé au ${_numero.text}.' : 'Nous vous envoyons un code par SMS. Pas de mot de passe à retenir.', style: const TextStyle(color: Couleurs.gris)),
                if (_envoye)
                  TextField(
                    key: const ValueKey('code'), controller: _code, autofocus: true, maxLength: 6, keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly], autofillHints: const [AutofillHints.oneTimeCode],
                    style: titre(24), decoration: const InputDecoration(labelText: 'Code à 6 chiffres', counterText: ''),
                  )
                else
                  TextField(
                    key: const ValueKey('numero'), controller: _numero, autofocus: true, keyboardType: TextInputType.phone, autofillHints: const [AutofillHints.telephoneNumber],
                    decoration: const InputDecoration(labelText: 'Numéro', hintText: '6 91 23 45 67'),
                  ),
                if (_envoye) ...[
                  Bouton('Me connecter', action: () => session.connecter(_numero.text, _code.text)),
                  Bouton('Modifier le numéro', genre: Genre.second, action: () => setState(() { _envoye = false; _code.clear(); })),
                ] else ...[
                  Bouton('Recevoir le code', action: () async {
                    await session.api.appeler('POST', '/auth/code', {'phone': _numero.text});
                    if (mounted) setState(() => _envoye = true);
                  }),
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
