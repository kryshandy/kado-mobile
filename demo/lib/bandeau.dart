/// Commandes de la présentation : changer de personne, couper le réseau, montrer un rappel, tout remettre à zéro.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../coeur/session.dart';
import '../interface/communs.dart';
import '../interface/marque.dart';
import 'serveur.dart';

final reseauCoupe = ValueNotifier(false);

/// Le code attendu à la connexion, affiché dans le bandeau : il ne cache ni le champ ni le clavier.
final codeAttendu = ValueNotifier(false);

/// Toujours visible : personne ne peut prendre cette version pour la vraie.
class Bandeau extends StatelessWidget {
  const Bandeau({super.key, required this.pages, required this.child});
  final GlobalKey<NavigatorState> pages;
  final Widget child;
  static bool _ouvert = false;

  Future<void> _ouvrir() async {
    if (_ouvert) return;
    _ouvert = true;
    await pages.currentState?.push(MaterialPageRoute<void>(builder: (_) => const Commandes()));
    _ouvert = false;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([reseauCoupe, codeAttendu]),
        // De bas en haut : le bandeau est dessiné en dernier, sinon les lecteurs d'écran ne le voient pas.
        builder: (context, _) => Column(verticalDirection: VerticalDirection.up, children: [
          Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: child)),
          AnnotatedRegion<SystemUiOverlayStyle>(value: SystemUiOverlayStyle.light, child: Semantics(container: true, button: true, child: Material(
            color: reseauCoupe.value ? Couleurs.rouge : Couleurs.nuit,
            child: SafeArea(
              bottom: false,
              child: InkWell(
                onTap: _ouvrir,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Row(spacing: 10, children: [
                      Icon(reseauCoupe.value ? Icons.cloud_off_outlined : Icons.tune, color: Colors.white, size: 20),
                      Expanded(child: Text(reseauCoupe.value ? 'Démo, réseau coupé' : codeAttendu.value ? 'Démo, votre code : $codeDemo' : 'Démo, données fictives', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500))),
                      const Icon(Icons.expand_more, color: Colors.white, size: 20),
                    ]),
                  ),
                ),
              ),
            ),
          ))),
        ]),
      );
}

class Commandes extends StatefulWidget {
  const Commandes({super.key});
  @override
  State<Commandes> createState() => _CommandesState();
}

class _CommandesState extends State<Commandes> {
  late final Session _session = context.getInheritedWidgetOfExactType<Kado>()!.notifier!;
  ServeurDemo get _serveur => ServeurDemo.instance;

  void _reseau(bool coupe) {
    _serveur.coupe = coupe;
    reseauCoupe.value = coupe;
  }

  Future<void> _entrer(Compte c) async {
    _reseau(false);
    final pages = Navigator.of(context);
    if (_session.moi != null) await _session.quitter();
    pages.popUntil((r) => r.isFirst);
    await _session.connecter(c.telephone, codeDemo);
  }

  Future<void> _aZero() async {
    final oui = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tout remettre à zéro ?'),
        content: const Text('Les cartes, les cadeaux, les caisses et les comptes créés pendant la démonstration reviennent à leur état de départ.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remettre à zéro')),
        ],
      ),
    );
    if (oui != true || !mounted) return;
    final pages = Navigator.of(context);
    _reseau(false);
    if (_session.moi != null) await _session.quitter();
    for (final debut in const ['caisse|', 'telephone|', 'tickets|', 'activite|', 'veille|', 'copie|', 'consentement|', 'cartes_connues']) {
      await _session.api.coffre.retirerDebut(debut);
    }
    await _serveur.remettreAZero();
    pages.popUntil((r) => r.isFirst);
  }

  Future<void> _rappel() async {
    final systeme = _session.veille.systeme;
    if (systeme == null || !await systeme.autoriserNotifications()) {
      if (mounted) annoncer(context, 'Autorisez les notifications de Kado Démo dans les réglages du téléphone.');
      return;
    }
    if (mounted) annoncer(context, 'Le rappel arrive dans 5 secondes. Revenez à l’écran d’accueil du téléphone pour le voir.');
    Future<void>.delayed(const Duration(seconds: 5), systeme.montrerDemo);
  }

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    final moi = _session.moi;
    return Scaffold(
      appBar: AppBar(title: const Text('Démonstration')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 14, children: [
          const Text('Cette version marche sans Internet et sans serveur. Les personnes, les boutiques et les achats sont inventés.', style: TextStyle(color: Couleurs.gris)),
          Panneau(enfants: [
            Text('Entrer comme', style: texte.titleMedium),
            for (final c in comptes)
              Rangee(
                debut: CircleAvatar(backgroundColor: Couleurs.vert, foregroundColor: Colors.white, child: Text(c.prenom[0])),
                titre: '${c.prenom}, ${c.role.toLowerCase()}', sous: c.aide,
                fin: moi?['id'] == c.id ? const Text('Ici', style: TextStyle(color: Couleurs.vertActif, fontWeight: FontWeight.w600)) : null,
                toucher: moi?['id'] == c.id ? null : () => _entrer(c),
              ),
            const Text('Pour montrer une inscription : déconnectez-vous, tapez un autre numéro, puis le code $codeDemo.', style: TextStyle(color: Couleurs.gris, fontSize: 13)),
          ]),
          ValueListenableBuilder(
            valueListenable: reseauCoupe,
            builder: (context, coupe, _) => Panneau(enfants: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero, value: coupe,
                title: const Text('Couper le réseau', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                subtitle: const Text('Kado se comporte comme pendant une coupure. Le mode avion n’a aucun effet ici.', style: TextStyle(color: Couleurs.gris, fontSize: 13)),
                onChanged: (v) {
                  _reseau(v);
                  if (!v) _session.actualiser();
                },
              ),
            ]),
          ),
          if (moi != null) Bouton('Montrer un rappel dans 5 secondes', genre: Genre.second, icone: Icons.notifications_none, action: _rappel),
          Bouton('Tout remettre à zéro', genre: Genre.danger, action: _aZero),
        ]),
      ]),
    );
  }
}

/// Sous l'appareil photo : la même lecture, sans deuxième téléphone.
class SansCamera extends StatelessWidget {
  const SansCamera({super.key, required this.types, required this.lu});
  final String types;
  final void Function(String) lu;

  Future<void> _choisir(BuildContext context) async {
    final commerce = context.getInheritedWidgetOfExactType<Kado>()!.notifier!.api.commerce;
    final choix = await ServeurDemo.instance.choix(types, commerce);
    if (!context.mounted) return;
    final jeton = await showModalBottomSheet<String>(
      context: context, isScrollControlled: true, showDragHandle: true, backgroundColor: Colors.white,
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 16), children: [
          Text('Que voulez-vous scanner ?', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          if (choix.isEmpty) const Text('Aucun cadeau à remettre ici. Faites d’abord gagner un cadeau à Awa.'),
          for (final c in choix) Rangee(debut: const Icon(Icons.qr_code_2), titre: c.titre, sous: c.sous, toucher: () => Navigator.pop(context, c.jeton)),
        ]),
      ),
    );
    if (jeton != null) lu(jeton);
  }

  @override
  Widget build(BuildContext context) => Bouton('Démo : scanner sans appareil photo', genre: Genre.accent, icone: Icons.touch_app_outlined, action: () => _choisir(context));
}
